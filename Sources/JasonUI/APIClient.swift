import Foundation

struct HealthResponse: Decodable, Equatable {
    let status: String
    let redis: String
}

struct WorkflowResponse: Decodable, Equatable {
    let workflowID: String
    let result: String

    enum CodingKeys: String, CodingKey {
        case workflowID = "workflow_id"
        case result
    }
}

struct OrderResponse: Decodable, Equatable {
    let id: String
    let userID: String
    let created: String
    let workflowID: String

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case created
        case workflowID = "workflow_id"
    }
}

private struct OrderSuccessStatusPayload: Codable, Equatable {
    let id: String
    let status: String
}

private struct OrderSuccessMessageRequest: Encodable {
    let eventType = "ORDER"
    let detailedPayload: OrderSuccessStatusPayload

    enum CodingKeys: String, CodingKey {
        case eventType = "EventType"
        case detailedPayload = "detailed_payload"
    }
}

private struct SchedulingPayload: Codable, Equatable {
    let action: String
}

private struct SchedulingMessageRequest: Encodable {
    let eventType = "SCHEDULING"
    let detailedPayload: SchedulingPayload

    enum CodingKeys: String, CodingKey {
        case eventType = "EventType"
        case detailedPayload = "detailed_payload"
    }
}

struct OrderSuccessResponse: Decodable, Equatable {
    let eventType: String
    private let detailedPayload: OrderSuccessStatusPayload
    let topic: String
    let messageID: String

    var id: String { detailedPayload.id }
    var status: String { detailedPayload.status }

    enum CodingKeys: String, CodingKey {
        case eventType = "EventType"
        case detailedPayload = "detailed_payload"
        case topic
        case messageID = "message_id"
    }
}

struct SchedulingResponse: Decodable, Equatable {
    let eventType: String
    private let detailedPayload: SchedulingPayload

    var action: String { detailedPayload.action }

    enum CodingKeys: String, CodingKey {
        case eventType = "EventType"
        case detailedPayload = "detailed_payload"
    }
}

enum AsphaltTaskType: String, Codable, Equatable, CaseIterable, Identifiable {
    case reset = "RESET"
    case refillAds = "REFILL_ADS"
    case packs = "PACKS"
    case startGame = "START_GAME"
    case closeGame = "CLOSE_GAME"
    case window = "WINDOW"
    case event = "EVENT"
    case gameMode = "GAME_MODE"
    case route = "ROUTE"
    case stop = "STOP"
    case job = "JOB"

    // Sequence is a history entry submitted through its own endpoint.
    static let allCases: [Self] = [
        .reset, .refillAds, .packs, .startGame, .closeGame, .window, .event, .gameMode, .route, .stop
    ]

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        guard let type = Self(rawValue: value == "MUTE" ? "GAME_MODE" : value) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown Asphalt task type: \(value)")
        }
        self = type
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reset: "Reset"
        case .refillAds: "Refill"
        case .packs: "Packs"
        case .startGame: "Start"
        case .closeGame: "Close"
        case .window: "Window"
        case .event: "Event"
        case .gameMode: "Game Mode"
        case .route: "Route"
        case .stop: "Stop"
        case .job: "Job"
        }
    }

    var confirmationMessage: String {
        switch self {
        case .reset:
            "This will send a reset task to the Asphalt worker."
        case .refillAds:
            "This will send a refill ads task to the Asphalt worker."
        case .packs:
            "This will send a packs task to the Asphalt worker."
        case .startGame:
            "This will start Asphalt Legends on the Windows PC."
        case .closeGame:
            "This will close Asphalt Legends on the Windows PC."
        case .window:
            "This will send a window task to the Windows PC."
        case .event:
            "This will send an event task to the Windows PC."
        case .route:
            "This will run the route executable on the Windows PC."
        case .stop:
            "This will stop the active Windows game task."
        case .job:
            "This will send the whole sequence to Windows."
        case .gameMode:
            "This will switch the Windows display and volume between game and normal settings."
        }
    }
}

struct AsphaltTaskResponse: Decodable, Equatable {
    let type: AsphaltTaskType
    let topic: String
    let messageID: String
    let taskID: UUID?

    enum CodingKeys: String, CodingKey {
        case type, topic
        case messageID = "message_id"
        case taskID = "task_id"
    }
}

struct RefillTaskResult: Decodable {
    enum Status: String, Decodable {
        case queued = "QUEUED"
        case submitted = "SUBMITTED"
        case running = "RUNNING"
        case succeeded = "SUCCEEDED"
        case cancelled = "CANCELLED"
        case failed = "FAILED"
        case unknown = "UNKNOWN"

        var isPending: Bool { self == .queued || self == .submitted || self == .running }
    }

    let status: Status
    let error: String?
    let repeatCount: Int?
    let completedRuns: Int?
    let completedSteps: Int?
    let totalSteps: Int?
    let currentStep: String?

    enum CodingKeys: String, CodingKey {
        case status, error
        case repeatCount = "repeat"
        case completedRuns = "completed_runs"
        case completedSteps = "completed_steps"
        case totalSteps = "total_steps"
        case currentStep = "current_step"
    }
}

struct AsphaltTaskHistoryEntry: Decodable, Identifiable {
    let id: UUID
    let type: AsphaltTaskType
    let status: RefillTaskResult.Status
    let repeatCount: Int?
    let completedRuns: Int?
    let completedSteps: Int?
    let totalSteps: Int?
    let currentStep: String?
    let waitUntil: String?
    let requestedAt: String
    let expression: String?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case id = "task_id"
        case type, status, expression, error
        case repeatCount = "repeat"
        case completedRuns = "completed_runs"
        case completedSteps = "completed_steps"
        case totalSteps = "total_steps"
        case currentStep = "current_step"
        case waitUntil = "wait_until"
        case requestedAt = "requested_at"
    }
}

struct AsphaltRunTiming: Decodable {
    let runID: String
    let number: Int
    let startTime: String?
    let finishTime: String?

    enum CodingKeys: String, CodingKey {
        case number
        case runID = "run_id"
        case startTime = "start_time"
        case finishTime = "finish_time"
    }
}

struct AsphaltJobPreset: Codable {
    let name: String
    let expression: String
    let steps: [CustomTaskSequence.ExecutionStep]
}

private struct AsphaltSequenceRequestBody: Encodable {
    let jobID: UUID
    let expression: String
    let steps: [CustomTaskSequence.ExecutionStep]

    enum CodingKeys: String, CodingKey {
        case jobID = "job_id"
        case expression, steps
    }
}

struct AsphaltSequenceResponse: Decodable {
    let taskID: UUID

    enum CodingKeys: String, CodingKey {
        case taskID = "task_id"
    }
}

private struct AsphaltTaskRequestBody: Encodable {
    let type: String
    let repeatCount: Int?
    let trackCompletion: Bool?

    enum CodingKeys: String, CodingKey {
        case type
        case repeatCount = "repeat"
        case trackCompletion = "track_completion"
    }
}

struct ShortenResponse: Decodable, Equatable {
    let shortUrl: String
}

struct GalaxyLeaderboardTier: Decodable, Equatable, Identifiable {
    let label: String
    let rank: Int
    let time: String?
    let score: Double?

    var id: String { label }
    var displayLabel: String {
        label.hasPrefix("rank:") ? "Top \(label.dropFirst(5))" : label
    }
}

struct GalaxyLeaderboardContext: Decodable, Equatable, Identifiable {
    let id: String
    let name: String
    let endDate: String
    let type: String?
    let subtype: String?

    enum CodingKeys: String, CodingKey {
        case id, name, type, subtype
        case endDate = "end_date"
    }
}

struct GalaxyLeaderboard: Decodable, Equatable, Identifiable {
    let id: Int
    let name: String
    let totalParticipants: Int
    let status: String
    let updatedAt: String
    let tiers: [GalaxyLeaderboardTier]
    let event: GalaxyLeaderboardContext?
    let season: GalaxyLeaderboardContext?

    enum CodingKeys: String, CodingKey {
        case id, name, status, tiers, event, season
        case totalParticipants = "total_participants"
        case updatedAt = "updated_at"
    }

    var isTierOne: Bool {
        let eventType = event?.type?.uppercased()
        let eventSubtype = event?.subtype?.lowercased()
        let eventName = event?.name.lowercased() ?? ""
        let leaderboardName = name.lowercased()
        let isBurstOfSpeed = eventSubtype == "bos"
            || eventSubtype?.contains("速度爆发") == true
            || eventName.contains("burst of speed")
            || leaderboardName.contains("速度爆发")
        let isMoslerSpecialEvent = eventType == "SPECIAL_EVENT"
            && (eventName.contains("mosler") || leaderboardName.contains("mosler"))

        if eventType == "GRAND_PRIX" || (isBurstOfSpeed && !isMoslerSpecialEvent) {
            return false
        }

        return eventType == "SPECIAL_EVENT"
            || eventType == "CAR_HUNT"
            || eventSubtype == "spotlight"
    }
}

struct GalaxyLeaderboardListResponse: Decodable, Equatable {
    let source: String
    let leaderboards: [GalaxyLeaderboard]
}

struct SharedFile: Decodable, Equatable, Identifiable {
    let name: String
    let size: Int64

    var id: String { name }
}

struct FileTransferStatus: Decodable, Equatable {
    let running: Bool
    let folder: String
    let port: Int?
    /// The shared .local name this Mac announced, when it owns it.
    let hostName: String?
    let url: String?
    /// The same page by IP address, for devices that cannot resolve .local names.
    let ipURL: String?
    /// Optional so an older backend without these switches still decodes, as off.
    private let uploadsAllowed: Bool?
    private let codeRequired: Bool?
    /// The code devices enter to download or upload; nil unless it is required.
    let accessCode: String?
    /// Optional so an older backend without folder support still decodes.
    private let topFolders: [String]?
    let files: [SharedFile]

    var allowUploads: Bool { uploadsAllowed ?? false }
    var requireCode: Bool { codeRequired ?? false }
    /// Folders directly inside the shared folder; devices browse into them.
    var folders: [String] { topFolders ?? [] }

    enum CodingKeys: String, CodingKey {
        case running, folder, port, url, files
        case hostName = "host_name"
        case ipURL = "ip_url"
        case uploadsAllowed = "allow_uploads"
        case codeRequired = "require_code"
        case accessCode = "access_code"
        case topFolders = "folders"
    }
}

struct RecognizedTextBounds: Decodable, Equatable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double

    var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

struct RecognizedLine: Decodable, Equatable, Identifiable {
    let text: String
    let confidence: Double
    let bounds: RecognizedTextBounds?

    init(text: String, confidence: Double, bounds: RecognizedTextBounds? = nil) {
        self.text = text
        self.confidence = confidence
        self.bounds = bounds
    }

    /// Lines can repeat, so position is the stable identity.
    var id: String { "\(text)#\(confidence)" }
}

struct RecognizedText: Decodable, Equatable {
    let text: String
    let lines: [RecognizedLine]
}

struct CarSummary: Decodable, Equatable, Identifiable, Hashable {
    let id: String
    let name: String
}

struct CarListResponse: Decodable, Equatable {
    let cars: [CarSummary]
}

struct MapSummary: Decodable, Equatable, Identifiable, Hashable {
    let id: String
    let name: String
    /// Optional, so a backend predating the field still decodes.
    let chineseName: String?

    enum CodingKeys: String, CodingKey {
        case id, name
        case chineseName = "chinese_name"
    }

    var displayName: String { leaderboardDisplayName(name, chineseName) }
}

/// `Name (中文名)`, or just the name while no translation is recorded.
func leaderboardDisplayName(_ name: String, _ chineseName: String?) -> String {
    guard let chineseName, !chineseName.isEmpty else { return name }
    return "\(name) (\(chineseName))"
}

struct MapListResponse: Decodable, Equatable {
    let maps: [MapSummary]
}

struct LapTimeEntry: Decodable, Equatable, Identifiable {
    let rank: Int
    let car: String
    let seconds: Double

    var id: String { car }

    /// The recorded time as the leaderboard shows it, for example `19.357`.
    ///
    /// Three decimals: lap times are recorded to a thousandth of a second, and
    /// rounding further would make distinct records look identical. The unit
    /// lives in the column heading rather than on every row.
    var displayTime: String { String(format: "%.3f", seconds) }
}

struct TrackLeaderboard: Decodable, Equatable, Identifiable {
    let id: String
    let name: String
    let chineseName: String?
    let times: [LapTimeEntry]

    enum CodingKeys: String, CodingKey {
        case id, name, times
        case chineseName = "chinese_name"
    }

    var displayName: String { leaderboardDisplayName(name, chineseName) }
}

/// A track leaderboard that knows which map it came from, for a line-up whose
/// tracks span several maps.
struct MapTrackLeaderboard: Decodable, Equatable {
    let id: String
    let name: String
    let chineseName: String?
    let times: [LapTimeEntry]
    let mapID: String
    let mapName: String
    let mapChineseName: String?
    /// The name that was looked up, which recognition may have spelled differently.
    let requestedName: String

    enum CodingKeys: String, CodingKey {
        case id, name, times
        case chineseName = "chinese_name"
        case mapID = "map_id"
        case mapName = "map_name"
        case mapChineseName = "map_chinese_name"
        case requestedName = "requested_name"
    }

    /// Unique per slot: the same track id could be asked for twice.
    var slotKey: String { "\(mapID)/\(id)" }
    var displayName: String { leaderboardDisplayName(name, chineseName) }
    var mapDisplayName: String { leaderboardDisplayName(mapName, mapChineseName) }

    func replacingTimes(_ times: [LapTimeEntry]) -> MapTrackLeaderboard {
        MapTrackLeaderboard(
            id: id,
            name: name,
            chineseName: chineseName,
            times: times,
            mapID: mapID,
            mapName: mapName,
            mapChineseName: mapChineseName,
            requestedName: requestedName
        )
    }
}

/// A track in the selector: its name, and the map it belongs to.
struct MapTrackSummary: Decodable, Equatable, Identifiable, Hashable {
    let id: String
    let name: String
    let chineseName: String?
    let mapID: String
    let mapName: String
    let mapChineseName: String?

    enum CodingKeys: String, CodingKey {
        case id, name
        case chineseName = "chinese_name"
        case mapID = "map_id"
        case mapName = "map_name"
        case mapChineseName = "map_chinese_name"
    }

    var slotKey: String { "\(mapID)/\(id)" }
    var displayName: String { leaderboardDisplayName(name, chineseName) }
    var mapDisplayName: String { leaderboardDisplayName(mapName, mapChineseName) }
    /// What a one-line menu row shows: the track, then its map.
    var menuLabel: String { "\(displayName) — \(mapName)" }
}

struct TrackListResponse: Decodable, Equatable {
    let tracks: [MapTrackSummary]
}

struct TrackLookup: Decodable, Equatable {
    let tracks: [MapTrackLeaderboard]
    let unmatched: [String]
}

struct MapLeaderboard: Decodable, Equatable, Identifiable {
    let id: String
    let name: String
    let chineseName: String?
    let tracks: [TrackLeaderboard]

    enum CodingKeys: String, CodingKey {
        case id, name, tracks
        case chineseName = "chinese_name"
    }
}

enum APIError: LocalizedError, Equatable {
    case invalidBaseURL
    case invalidResponse
    case server(statusCode: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            "Enter a valid HTTP or HTTPS server URL."
        case .invalidResponse:
            "The server returned an unreadable response."
        case let .server(statusCode, message):
            "Server error \(statusCode): \(message)"
        }
    }
}

struct APIClient: Sendable {
    let baseURL: URL
    let session: URLSession

    init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    func expenses() async throws -> [ExpenseRecord] {
        let response: LedgerExpenseList = try await request(path: "v1/ledger/expenses", method: "GET")
        return try response.expenses.map { try $0.record() }
    }

    func createExpense(amount: Decimal, description: String) async throws -> ExpenseRecord {
        struct Body: Encodable { let amount: Decimal; let description: String }
        let response: LedgerExpenseResponse = try await request(
            path: "v1/ledger/expenses", method: "POST",
            body: Body(amount: amount, description: description)
        )
        return try response.record()
    }

    func updateExpense(id: String, amount: Decimal, description: String, expenseDate: Date) async throws -> ExpenseRecord {
        struct Body: Encodable {
            let amount: Decimal
            let description: String
            let expense_date: String
        }
        let response: LedgerExpenseResponse = try await request(
            path: "v1/ledger/expenses/\(id)", method: "PUT",
            body: Body(
                amount: amount,
                description: description,
                expense_date: InvoiceImageRenderer.dateText(for: expenseDate)
            )
        )
        return try response.record()
    }

    func deleteExpense(id: String) async throws {
        _ = try await dataRequest(path: "v1/ledger/expenses/\(id)", method: "DELETE")
    }

    func health() async throws -> HealthResponse {
        try await request(path: "health", method: "GET")
    }

    func temporalIsAvailable() async -> Bool? {
        guard let url = temporalUIURL() else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 3
        do {
            let (_, response) = try await session.data(for: request)
            return response is HTTPURLResponse
        } catch {
            return false
        }
    }

    func fileTransferStatus() async throws -> FileTransferStatus {
        try await request(path: "v1/file-transfer", method: "GET")
    }

    /// Starts sharing, or changes the upload and code switches while sharing.
    func startFileTransfer(allowUploads: Bool = true, requireCode: Bool = false) async throws -> FileTransferStatus {
        try await request(
            path: "v1/file-transfer/start",
            method: "POST",
            body: ["allow_uploads": allowUploads, "require_code": requireCode]
        )
    }

    func stopFileTransfer() async throws -> FileTransferStatus {
        try await request(path: "v1/file-transfer/stop", method: "POST")
    }

    func shorten(url: String) async throws -> ShortenResponse {
        try await request(path: "v1/shorten", method: "POST", body: ["url": url])
    }

    func hello() async throws -> WorkflowResponse {
        try await request(path: "workflows/hello", method: "POST")
    }

    func order(userID: String) async throws -> OrderResponse {
        try await request(path: "v1/order", method: "POST", body: ["user_id": userID])
    }

    func sendOrderSuccess(orderID: String) async throws -> OrderSuccessResponse {
        try await request(
            path: "v1/messages",
            method: "POST",
            body: OrderSuccessMessageRequest(
                detailedPayload: OrderSuccessStatusPayload(
                    id: orderID,
                    status: "SUCCESS"
                )
            )
        )
    }

    func startScheduling() async throws -> SchedulingResponse {
        try await request(
            path: "v1/messages",
            method: "POST",
            body: SchedulingMessageRequest(
                detailedPayload: SchedulingPayload(action: "START")
            )
        )
    }

    func sendAsphaltTask(
        _ type: AsphaltTaskType,
        repeatCount: Int? = nil,
        trackCompletion: Bool? = nil
    ) async throws -> AsphaltTaskResponse {
        return try await request(
            path: "v1/asphalt-tasks",
            method: "POST",
            body: AsphaltTaskRequestBody(
                type: type.rawValue,
                repeatCount: repeatCount,
                trackCompletion: trackCompletion
            )
        )
    }

    func asphaltJobPresets() async throws -> [AsphaltJobPreset] {
        try await request(path: "v1/asphalt-tasks/presets", method: "GET")
    }

    func saveAsphaltJobPreset(_ preset: AsphaltJobPreset) async throws -> AsphaltJobPreset {
        try await request(path: "v1/asphalt-tasks/presets", method: "POST", body: preset)
    }

    func deleteAsphaltJobPreset(named name: String) async throws {
        _ = try await dataRequest(path: "v1/asphalt-tasks/presets", method: "DELETE", body: ["name": name])
    }

    func sendAsphaltSequence(
        jobID: UUID, expression: String, steps: [CustomTaskSequence.ExecutionStep]
    ) async throws -> AsphaltSequenceResponse {
        try await request(
            path: "v1/asphalt-tasks/sequences",
            method: "POST",
            body: AsphaltSequenceRequestBody(jobID: jobID, expression: expression, steps: steps)
        )
    }

    func refillStatus(taskID: UUID) async throws -> RefillTaskResult {
        try await request(path: "v1/asphalt-tasks/\(taskID.uuidString)", method: "GET")
    }

    func asphaltRunTimings(taskID: UUID) async throws -> [AsphaltRunTiming] {
        try await request(path: "v1/asphalt-tasks/\(taskID.uuidString)/runs", method: "GET")
    }

    func asphaltTaskHistory() async throws -> [AsphaltTaskHistoryEntry] {
        try await request(path: "v1/asphalt-tasks", method: "GET")
    }

    func maps() async throws -> [MapSummary] {
        let response: MapListResponse = try await request(
            path: "v1/gauntlet/maps",
            method: "GET"
        )
        return response.maps
    }

    /// Every car holding a time anywhere, for the car selector.
    func cars() async throws -> [CarSummary] {
        let response: CarListResponse = try await request(
            path: "v1/gauntlet/cars",
            method: "GET"
        )
        return response.cars
    }

    func createMap(name: String, tracks: [String]) async throws -> MapLeaderboard {
        struct Body: Encodable { let name: String; let tracks: [String] }
        return try await request(
            path: "v1/gauntlet/maps",
            method: "POST",
            body: Body(name: name, tracks: tracks)
        )
    }

    /// Every track with the map it belongs to, for a track selector.
    func tracks() async throws -> [MapTrackSummary] {
        let response: TrackListResponse = try await request(
            path: "v1/gauntlet/tracks",
            method: "GET"
        )
        return response.tracks
    }

    /// Leaderboards for a list of track names, whatever maps they belong to.
    func lookupTracks(names: [String]) async throws -> TrackLookup {
        struct Body: Encodable { let names: [String] }
        return try await request(
            path: "v1/gauntlet/tracks/lookup",
            method: "POST",
            body: Body(names: names)
        )
    }

    func mapLeaderboard(mapID: String) async throws -> MapLeaderboard {
        try await request(path: "v1/gauntlet/maps/\(mapID)", method: "GET")
    }

    func recordLapTime(
        mapID: String,
        trackID: String,
        car: String,
        seconds: Double
    ) async throws -> TrackLeaderboard {
        struct Body: Encodable { let car: String; let seconds: Double }
        return try await request(
            path: lapTimesPath(mapID: mapID, trackID: trackID),
            method: "PUT",
            body: Body(car: car, seconds: seconds)
        )
    }

    func deleteLapTime(
        mapID: String,
        trackID: String,
        car: String
    ) async throws -> TrackLeaderboard {
        try await request(
            path: lapTimesPath(mapID: mapID, trackID: trackID) + "/" + car,
            method: "DELETE"
        )
    }

    /// Read the words out of an image. The bytes are the request body, so
    /// nothing has to be base64-encoded or wrapped in a multipart form.
    func readText(image: Data, contentType: String = "image/png") async throws -> RecognizedText {
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/text-recognition"))
        request.httpMethod = "POST"
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = image
        let data = try await perform(request)
        do {
            return try JSONDecoder().decode(RecognizedText.self, from: data)
        } catch {
            throw APIError.invalidResponse
        }
    }

    func image() async throws -> Data {
        try await dataRequest(path: "display", method: "GET")
    }

    func leaderboards() async throws -> GalaxyLeaderboardListResponse {
        try await request(path: "v1/leaderboard", method: "GET")
    }

    func shortURL(for path: String) -> URL? {
        if let absoluteURL = URL(string: path), absoluteURL.scheme != nil {
            return absoluteURL
        }
        return path.split(separator: "/").reduce(baseURL) { url, component in
            url.appendingPathComponent(String(component))
        }
    }

    func temporalWorkflowURL(workflowID: String, namespace: String) -> URL? {
        guard let uiURL = temporalUIURL(),
              var components = URLComponents(
                  url: uiURL,
                  resolvingAgainstBaseURL: false
              ) else { return nil }
        components.path = "/namespaces/\(namespace)/workflows"
        return components.url?.appendingPathComponent(workflowID)
    }

    /// The Temporal Web UI paired with the configured backend host.
    func temporalUIURL() -> URL? {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
              components.host != nil else { return nil }
        components.scheme = "http"
        components.port = 8233
        components.path = "/"
        components.query = nil
        components.fragment = nil
        return components.url
    }

    /// The default Firestore database in the Firebase console.
    func firestoreURL() -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "console.firebase.google.com"
        components.path = "/project/jasonapp-xm0830/firestore/databases/-default-/data"
        return components.url
    }

    /// The maps collection in the Firebase console.
    func firestoreMapsURL() -> URL? {
        firestoreDocumentURL(path: "maps")
    }

    func firestoreMapURL(mapID: String) -> URL? {
        firestoreDocumentURL(path: "maps/\(mapID)")
    }

    func firestoreOrderURL(orderID: String) -> URL? {
        firestoreDocumentURL(path: "orders/\(orderID)", database: "workflows")
    }

    func firestorePayoutsURL() -> URL? {
        firestoreDocumentURL(path: "payouts", database: "workflows")
    }

    private func firestoreDocumentURL(path: String, database: String = "-default-") -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "console.firebase.google.com"
        let escapedPath = path.split(separator: "/").map { "~2F" + $0 }.joined()
        components.path = "/project/jasonapp-xm0830/firestore/databases/\(database)/data/\(escapedPath)"
        return components.url
    }

    private func lapTimesPath(mapID: String, trackID: String) -> String {
        "v1/gauntlet/maps/\(mapID)/tracks/\(trackID)/times"
    }

    private func request<Response: Decodable, Body: Encodable>(
        path: String,
        method: String,
        body: Body?
    ) async throws -> Response {
        let data = try await dataRequest(path: path, method: method, body: body)
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw APIError.invalidResponse
        }
    }

    private func request<Response: Decodable>(path: String, method: String) async throws -> Response {
        let data = try await dataRequest(path: path, method: method)
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw APIError.invalidResponse
        }
    }

    private func dataRequest<Body: Encodable>(
        path: String,
        method: String,
        body: Body
    ) async throws -> Data {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        return try await perform(request)
    }

    private func dataRequest(path: String, method: String) async throws -> Data {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = method
        return try await perform(request)
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }
        guard (200..<300).contains(response.statusCode) else {
            let detail = (try? JSONDecoder().decode(ErrorEnvelope.self, from: data).detail)
                ?? HTTPURLResponse.localizedString(forStatusCode: response.statusCode)
            throw APIError.server(statusCode: response.statusCode, message: detail)
        }
        return data
    }
}

private struct ErrorEnvelope: Decodable {
    let detail: String
}
