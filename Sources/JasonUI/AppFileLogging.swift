import Darwin
import Foundation

enum AppFileLogging {
    static var directoryURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("JasonApp", isDirectory: true)
    }

    static var frontendLogURL: URL {
        directoryURL.appendingPathComponent("frontend.log")
    }

    static var backendLogURL: URL {
        directoryURL.appendingPathComponent("backend.log")
    }

    private static var legacyBackendLogURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/JasonApp/services.log")
    }

    static var cloudEnabled: Bool {
        !(ProcessInfo.processInfo.environment["JASON_LOG_STORAGE_BUCKET"] ?? "jasonapp_logs").isEmpty
    }

    @MainActor
    private static var uploader: Process?

    @MainActor
    static func redirectFrontendOutput() {
        if cloudEnabled {
            do {
                try redirectFrontendToCloud()
            } catch {
                fputs("Could not start JasonUI Cloud Storage logging: \(error)\n", stderr)
            }
            return
        }
        do {
            let fileManager = FileManager.default
            try fileManager.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true
            )
            if !fileManager.fileExists(atPath: backendLogURL.path),
               fileManager.fileExists(atPath: legacyBackendLogURL.path) {
                try fileManager.copyItem(at: legacyBackendLogURL, to: backendLogURL)
            }
            if !fileManager.fileExists(atPath: frontendLogURL.path) {
                guard fileManager.createFile(
                    atPath: frontendLogURL.path,
                    contents: nil
                ) else {
                    throw CocoaError(.fileWriteUnknown)
                }
            }

            let handle = try FileHandle(forWritingTo: frontendLogURL)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data("\n--- JasonApp launch \(Date()) ---\n".utf8))
            try handle.synchronize()

            guard dup2(handle.fileDescriptor, STDOUT_FILENO) != -1,
                  dup2(handle.fileDescriptor, STDERR_FILENO) != -1 else {
                throw POSIXError(.EBADF)
            }
            setvbuf(stdout, nil, _IOLBF, 0)
            setvbuf(stderr, nil, _IONBF, 0)
        } catch {
            fputs("Could not configure JasonApp file logging: \(error)\n", stderr)
        }
    }

    @MainActor
    private static func redirectFrontendToCloud() throws {
        let manager = FileManager.default
        guard let backend = AppModel.backendCandidates().first(where: {
            manager.isExecutableFile(atPath: $0.appendingPathComponent(".venv/bin/python").path)
                && manager.fileExists(atPath: $0.appendingPathComponent("scripts/cloud_logs.py").path)
        }) else {
            throw CocoaError(.fileNoSuchFile)
        }

        let pipe = Pipe()
        let process = Process()
        process.executableURL = backend.appendingPathComponent(".venv/bin/python")
        process.arguments = [backend.appendingPathComponent("scripts/cloud_logs.py").path, "jasonui"]
        process.standardInput = pipe
        process.standardOutput = FileHandle.standardOutput
        process.standardError = FileHandle.standardError
        try process.run()

        let writer = pipe.fileHandleForWriting
        guard dup2(writer.fileDescriptor, STDOUT_FILENO) != -1,
              dup2(writer.fileDescriptor, STDERR_FILENO) != -1 else {
            throw POSIXError(.EBADF)
        }
        try writer.close()
        uploader = process
        setvbuf(stdout, nil, _IOLBF, 0)
        setvbuf(stderr, nil, _IONBF, 0)
        print("JasonUI launched")
    }
}
