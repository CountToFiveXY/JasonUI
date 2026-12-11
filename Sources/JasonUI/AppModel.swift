import AppKit
import Darwin
import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    enum ServiceState: Equatable {
        case unknown
        case checking
        case running(String? = nil)
        case unavailable(String? = nil)
        case unsupported
    }

    var serverAddress: String {
        didSet { UserDefaults.standard.set(serverAddress, forKey: Self.serverKey) }
    }
    var isChecking = false
    var isActivating = false
    var isRestarting = false
    var isClosing = false
    var health: HealthResponse?
    var backendState = ServiceState.unknown
    var redisState = ServiceState.unknown
    var temporalState = ServiceState.unknown
    var googleCloudState = ServiceState.unknown
    var errorMessage: String?
    /// This Mac's address on the local network, for other devices to reach it.
    var localIPAddress = AppModel.currentLocalIPAddress()

    private static let serverKey = "serverAddress"
    private static let backendDirectoryKey = "backendDirectory"
    @ObservationIgnored private var servicesProcess: Process?
    @ObservationIgnored private var servicesLogHandle: FileHandle?
    @ObservationIgnored private var servicesLogPipe: Pipe?
    @ObservationIgnored private var servicesLogBuffer = ServicesLogBuffer()
    @ObservationIgnored private var activeBackendDirectory: URL?

    init() {
        let savedAddress = UserDefaults.standard.string(forKey: Self.serverKey)
        if savedAddress == nil || savedAddress == "http://127.0.0.1:8080" {
            serverAddress = "http://127.0.0.1:8000"
            UserDefaults.standard.set(serverAddress, forKey: Self.serverKey)
        } else {
            serverAddress = savedAddress!
        }
    }

    var client: APIClient? {
        guard let url = URL(string: serverAddress.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(url.scheme?.lowercased()),
              url.host != nil else { return nil }
        return APIClient(baseURL: url)
    }

    func checkConnection() async {
        localIPAddress = Self.currentLocalIPAddress()
        guard let client else {
            errorMessage = APIError.invalidBaseURL.localizedDescription
            health = nil
            backendState = .unavailable("Invalid server URL")
            redisState = .unknown
            temporalState = .unsupported
            googleCloudState = .unknown
            return
        }
        isChecking = true
        backendState = .checking
        redisState = .checking
        temporalState = .checking
        googleCloudState = .checking
        defer { isChecking = false }

        async let healthCheck = client.health()
        async let temporalCheck = client.temporalIsAvailable()
        async let googleCloudCheck = checkGoogleCloud(using: client)

        do {
            health = try await healthCheck
            backendState = .running()
            redisState = health?.redis.lowercased() == "connected"
                ? .running("Connected")
                : .unavailable(health?.redis)
            errorMessage = nil
        } catch {
            health = nil
            backendState = .unavailable(error.localizedDescription)
            redisState = .unknown
            errorMessage = error.localizedDescription
        }

        // Written as if/else rather than a switch over Bool?: older Swift 6
        // releases do not treat true/false/nil as exhaustive, and CI builds
        // with an older compiler than a current Xcode provides.
        if let isReachable = await temporalCheck {
            temporalState = isReachable
                ? .running("Web UI reachable on port 8233")
                : .unavailable("Web UI not reachable on port 8233")
        } else {
            temporalState = .unsupported
        }
        googleCloudState = await googleCloudCheck
    }

    /// True when the backend and every service it can use are running.
    /// Google Cloud is left out: starting services cannot fix credentials.
    var allServicesRunning: Bool {
        [backendState, redisState, temporalState].allSatisfy {
            if case .running = $0 { true } else { false }
        }
    }

    /// Starts everything: Redis, Temporal, the order success worker and the
    /// backend. A running backend, such as the core one started at launch,
    /// is stopped first so the full startup replaces it.
    func activateAllServices() async {
        if let client, (try? await client.health()) != nil {
            await closeServer()
            guard errorMessage == nil else { return }
        }
        await launchServices(arguments: [], allowSelection: true)
    }

    /// At launch, starts the core services, Redis and the backend, when a
    /// local backend is not already running. Temporal and the order success worker stay off
    /// until Activate All Services.
    func startCoreServicesIfNeeded() async {
        guard !isActivating, !isClosing, backendState != .running(), isLocalServer else { return }
        await launchServices(arguments: ["--core"], allowSelection: false)
    }

    private var isLocalServer: Bool {
        guard let host = client?.baseURL.host?.lowercased() else { return false }
        return ["127.0.0.1", "localhost", "::1"].contains(host)
    }

    private func launchServices(arguments: [String], allowSelection: Bool) async {
        guard let backendDirectory = await resolveBackendDirectory(allowSelection: allowSelection) else {
            return
        }
        let startupScript = backendDirectory.appendingPathComponent("scripts/run_local.sh")

        isActivating = true
        errorMessage = nil
        defer { isActivating = false }

        if servicesProcess?.isRunning != true {
            let process = Process()
            process.executableURL = startupScript
            process.arguments = arguments
            process.currentDirectoryURL = backendDirectory

            var environment = ProcessInfo.processInfo.environment
            let inheritedPath = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
            environment["PATH"] = ["/opt/homebrew/bin", "/usr/local/bin", inheritedPath]
                .joined(separator: ":")
            process.environment = environment

            do {
                if AppFileLogging.cloudEnabled {
                    let pipe = Pipe()
                    let buffer = ServicesLogBuffer()
                    pipe.fileHandleForReading.readabilityHandler = { handle in
                        let data = handle.availableData
                        if data.isEmpty {
                            handle.readabilityHandler = nil
                        } else {
                            buffer.append(data)
                        }
                    }
                    process.standardOutput = pipe
                    process.standardError = pipe
                    try process.run()
                    servicesLogPipe = pipe
                    servicesLogBuffer = buffer
                } else {
                    let logHandle = try makeServicesLogHandle()
                    process.standardOutput = logHandle
                    process.standardError = logHandle
                    try process.run()
                    servicesLogHandle = logHandle
                }
                servicesProcess = process
            } catch {
                errorMessage = "Could not start services: \(error.localizedDescription)"
                return
            }
        }

        for _ in 0..<1_200 {
            try? await Task.sleep(for: .milliseconds(500))
            adoptBackendPort(from: backendDirectory)
            if let client, (try? await client.health()) != nil {
                await checkConnection()
                return
            }
            if servicesProcess?.isRunning == false { break }
        }

        await checkConnection()
        let logPath = AppFileLogging.cloudEnabled
            ? "Google Cloud Storage (jasonpython hourly objects)"
            : servicesLogURL().path
        let logExcerpt = latestServicesLogExcerpt()
        errorMessage = if logExcerpt.isEmpty {
            "Services did not become ready. Review the startup log at \(logPath)"
        } else {
            "Services did not become ready:\n\(logExcerpt)\n\nFull log: \(logPath)"
        }
    }

    /// Shown once everything runs: stops the services and starts them all
    /// again, so the backend checkout's current code is loaded.
    func restartServices() async {
        isRestarting = true
        defer { isRestarting = false }
        await activateAllServices()
    }

    /// Reload updated backend code and wait until it serves requests before relaunching the UI.
    func restartBackendAfterUpdate() async throws {
        guard isLocalServer else {
            throw BackendRestartError(message: "Automatic restart requires a backend running on this Mac. Restart the remote backend on its host.")
        }
        guard !isActivating, !isClosing, !isRestarting else {
            throw BackendRestartError(message: "Services are busy. Wait for the current operation, then try Update again.")
        }
        isRestarting = true
        defer { isRestarting = false }

        await checkConnection()
        // Preserve core mode instead of starting optional services solely for an update.
        let fullStartup: Bool
        if case .running = temporalState { fullStartup = true }
        else { fullStartup = false }

        await closeServer()
        if let errorMessage { throw BackendRestartError(message: errorMessage) }
        if let client, (try? await client.health()) != nil {
            throw BackendRestartError(message: "The previous backend is still running. It could not be safely restarted; review the server log before retrying.")
        }
        await launchServices(arguments: fullStartup ? [] : ["--core"], allowSelection: false)
        if let errorMessage { throw BackendRestartError(message: errorMessage) }
        guard case .running = backendState else {
            throw BackendRestartError(message: "The updated backend did not become ready. Review the server log and try Update again.")
        }
    }

    private struct BackendRestartError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    func closeServer() async {
        isClosing = true
        errorMessage = nil
        defer { isClosing = false }

        if servicesProcess?.isRunning == true {
            servicesProcess?.terminate()
        } else {
            guard let backendDirectory = await resolveBackendDirectory(allowSelection: false) else {
                return
            }
            let startupScript = backendDirectory.appendingPathComponent("scripts/run_local.sh")
            let stopProcess = Process()
            stopProcess.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
            stopProcess.arguments = ["-TERM", "-f", startupScript.path]
            do {
                try stopProcess.run()
                stopProcess.waitUntilExit()
            } catch {
                errorMessage = "Could not close the server: \(error.localizedDescription)"
                return
            }
        }

        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(250))
            guard let client else { break }
            if (try? await client.health()) == nil { break }
        }

        servicesLogHandle?.closeFile()
        servicesLogHandle = nil
        servicesLogPipe = nil
        servicesProcess = nil
        health = nil
        backendState = .unavailable("Stopped")
        redisState = .unknown
        temporalState = .unavailable("Stopped")
        googleCloudState = .unavailable("Stopped")
    }

    private func checkGoogleCloud(using client: APIClient) async -> ServiceState {
        do {
            _ = try await client.tracks()
            return .running("Connected to Firestore")
        } catch {
            return .unavailable(Self.googleCloudFailureDetail(for: error.localizedDescription))
        }
    }

    /// The IPv4 address of this Mac's Wi-Fi or Ethernet connection, if any.
    nonisolated static func currentLocalIPAddress() -> String? {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0 else { return nil }
        defer { freeifaddrs(interfaces) }
        var addresses: [(name: String, ip: String)] = []
        var cursor = interfaces
        while let interface = cursor {
            defer { cursor = interface.pointee.ifa_next }
            let item = interface.pointee
            guard let address = item.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET),
                  item.ifa_flags & UInt32(IFF_UP) != 0,
                  item.ifa_flags & UInt32(IFF_RUNNING) != 0,
                  item.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            let name = String(cString: item.ifa_name)
            // macOS names Wi-Fi and Ethernet en*; bridges cover shared connections.
            // VPN tunnels (utun*) are skipped because LAN devices cannot use them.
            guard name.hasPrefix("en") || name.hasPrefix("bridge") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host,
                              socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            // 169.254.x.x is a self-assigned address with no working network.
            if !ip.hasPrefix("169.254.") { addresses.append((name, ip)) }
        }
        return addresses.sorted { $0.name < $1.name }.first?.ip
    }

    nonisolated static func googleCloudFailureDetail(for message: String) -> String {
        let normalized = message.lowercased()
        if normalized.contains("credential") || normalized.contains("unauthenticated") {
            return "Not authenticated. Run: gcloud auth application-default login"
        }
        return message
    }

    private func resolveBackendDirectory(allowSelection: Bool) async -> URL? {
        if let activeBackendDirectory,
           Self.validBackendDirectory(in: [activeBackendDirectory]) != nil {
            return activeBackendDirectory
        }

        if let detectedDirectory = Self.validBackendDirectory(in: Self.backendCandidates()) {
            rememberBackendDirectory(detectedDirectory)
            return detectedDirectory
        }

        guard allowSelection else {
            errorMessage = "Could not find the JasonPython project folder."
            return nil
        }
        guard let selectedDirectory = await chooseBackendDirectory() else {
            errorMessage = "JasonPython project folder was not selected."
            return nil
        }
        guard let validDirectory = Self.validBackendDirectory(in: [selectedDirectory]) else {
            errorMessage = "The selected folder does not contain an executable scripts/run_local.sh file."
            return nil
        }

        rememberBackendDirectory(validDirectory)
        return validDirectory
    }

    static func backendCandidates() -> [URL] {
        let fileManager = FileManager.default
        let homeDirectory = fileManager.homeDirectoryForCurrentUser
        let currentDirectory = URL(
            fileURLWithPath: fileManager.currentDirectoryPath,
            isDirectory: true
        )
        var candidates: [URL] = []

        if let savedPath = UserDefaults.standard.string(forKey: backendDirectoryKey) {
            candidates.append(URL(fileURLWithPath: savedPath, isDirectory: true))
        }
        if let environmentPath = ProcessInfo.processInfo.environment["JASONPYTHON_PATH"] {
            candidates.append(URL(fileURLWithPath: environmentPath, isDirectory: true))
        }
        candidates += [
            homeDirectory.appendingPathComponent("JasonApp/JasonPython", isDirectory: true),
            homeDirectory.appendingPathComponent("Workspace/JasonPython", isDirectory: true),
            homeDirectory.appendingPathComponent("Developer/JasonPython", isDirectory: true),
            currentDirectory,
            currentDirectory.appendingPathComponent("JasonPython", isDirectory: true),
            currentDirectory.deletingLastPathComponent()
                .appendingPathComponent("JasonPython", isDirectory: true)
        ]

        return candidates
    }

    nonisolated static func validBackendDirectory(in candidates: [URL]) -> URL? {
        let fileManager = FileManager.default
        var visitedPaths = Set<String>()

        for candidate in candidates {
            let directory = candidate.standardizedFileURL.resolvingSymlinksInPath()
            guard visitedPaths.insert(directory.path).inserted else { continue }
            let script = directory.appendingPathComponent("scripts/run_local.sh")
            if fileManager.isExecutableFile(atPath: script.path) {
                return directory
            }
        }
        return nil
    }

    private func rememberBackendDirectory(_ directory: URL) {
        activeBackendDirectory = directory
        UserDefaults.standard.set(directory.path, forKey: Self.backendDirectoryKey)
    }

    private func chooseBackendDirectory() async -> URL? {
        await withCheckedContinuation { continuation in
            let panel = NSOpenPanel()
            panel.title = "Choose the JasonPython Project Folder"
            panel.message = "Select the folder containing scripts/run_local.sh."
            panel.prompt = "Choose"
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.canCreateDirectories = false
            panel.begin { response in
                continuation.resume(returning: response == .OK ? panel.url : nil)
            }
        }
    }

    private func servicesLogURL() -> URL {
        AppFileLogging.backendLogURL
    }

    private func adoptBackendPort(from backendDirectory: URL) {
        let portFile = backendDirectory.appendingPathComponent(".venv/jasonapp-api-port")
        guard let value = try? String(contentsOf: portFile, encoding: .utf8),
              let port = Int(value.trimmingCharacters(in: .whitespacesAndNewlines)),
              (1...65_535).contains(port) else { return }

        let localAddress = "http://127.0.0.1:\(port)"
        if serverAddress != localAddress {
            serverAddress = localAddress
        }
    }

    private func latestServicesLogExcerpt() -> String {
        if AppFileLogging.cloudEnabled { return servicesLogBuffer.excerpt() }
        guard let data = try? Data(contentsOf: servicesLogURL()),
              let contents = String(data: data, encoding: .utf8) else { return "" }
        let latestActivation = contents.components(separatedBy: "--- JasonApp activation").last ?? contents
        return latestActivation
            .split(separator: "\n")
            .suffix(8)
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func makeServicesLogHandle() throws -> FileHandle {
        let logURL = servicesLogURL()
        try FileManager.default.createDirectory(
            at: logURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: logURL)
        try handle.seekToEnd()
        if let marker = "\n--- JasonApp activation \(Date()) ---\n".data(using: .utf8) {
            try handle.write(contentsOf: marker)
        }
        return handle
    }
}


private final class ServicesLogBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var contents = Data()

    func append(_ data: Data) {
        lock.withLock {
            contents.append(data)
            if contents.count > 16_384 {
                contents = Data(contents.suffix(16_384))
            }
        }
    }

    func excerpt() -> String {
        lock.withLock {
            String(decoding: contents, as: UTF8.self)
                .split(whereSeparator: \.isNewline)
                .suffix(8)
                .joined(separator: "\n")
        }
    }
}
