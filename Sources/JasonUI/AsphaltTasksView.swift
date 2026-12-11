import AppKit
import SwiftUI

struct AsphaltTasksView: View {
    @Environment(AppModel.self) private var model
    @State private var pendingTask: AsphaltTaskType?
    @State private var showConfirmation = false
    @State private var showRepeatConfirmation = false
    @State private var isSending = false
    @State private var isStopping = false
    @State private var response: AsphaltTaskResponse?
    @State private var responseIsExpanded = false
    @State private var errorMessage: String?
    private struct Tracking {
        let id: UUID
        let client: APIClient
    }

    @State private var tracking: [AsphaltTaskType: Tracking] = [:]
    @State private var statusText: [AsphaltTaskType: String] = [:]
    @State private var history: [AsphaltTaskHistoryEntry] = []
    @State private var historyRevision = 0
    @State private var historyError: String?
    @State private var sequenceJobID: UUID?
    @State private var uncertainSequence: (id: UUID, expression: String)?
    @State private var sequenceStatus: String?
    @State private var refillRepeat = ""
    @State private var confirmationSecondsRemaining = 3
    @State private var confirmationSequence = 0
    @State private var showSaveSequence = false
    @State private var sequenceName = ""
    @State private var saveJobError: String?
    @AppStorage("asphaltCustomActionExpression") private var customActionExpression = "(event x 10 + ad x 10) x2"
    @State private var savedJobs: [AsphaltJobPreset] = []
    @State private var isSavingJob = false
    @State private var presetListRevision = 0
    @State private var presetListError: String?

    private var newJobName: String {
        sequenceName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func canSaveJob(named name: String) -> Bool {
        return !name.isEmpty && !["1-click-Reset", "1-click-Refill"].contains {
            $0.caseInsensitiveCompare(name) == .orderedSame
        } && !savedJobs.contains {
            $0.name.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    private struct QuickActionButtonStyle: ButtonStyle {
        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.body.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .foregroundStyle(.white)
                .background(
                    Color(red: 0.57, green: 0.16, blue: 0.40)
                        .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.5),
                    in: RoundedRectangle(cornerRadius: 7)
                )
        }
    }

    @State private var isQuickRefillRunning = false
    @State private var quickStatus: String?
    @FocusState private var isRefillRepeatFocused: Bool

    var body: some View {
        Form {
            Section("Task") {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    GridRow {
                        taskButton(.refillAds)
                        taskButton(.startGame)
                        taskButton(.route)
                    }
                    GridRow {
                        taskButton(.packs)
                        taskButton(.closeGame)
                        Color.clear.gridCellUnsizedAxes(.vertical).accessibilityHidden(true)
                    }
                    GridRow {
                        taskButton(.window)
                        taskButton(.reset)
                        Color.clear.gridCellUnsizedAxes(.vertical).accessibilityHidden(true)
                    }
                    GridRow {
                        taskButton(.event)
                        taskButton(.gameMode)
                        Button("Stop") {
                            Task { await stopActiveTask() }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .tint(.red)
                        .disabled(isStopping)
                        .fixedSize()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if isSending {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Sending…")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach([
                    AsphaltTaskType.refillAds, .packs, .startGame, .window, .event, .route, .reset, .closeGame
                ]) { task in
                    if let status = statusText[task] {
                        LabeledContent(task.title, value: status)
                    }
                }
            }

            Section("Job") {
                let isBusy = isQuickRefillRunning || isSending || isSavingJob || pendingTask != nil || !tracking.isEmpty
                let parsed = CustomTaskSequence.parse(customActionExpression)
                HStack {
                    TextField("Sequence", text: $customActionExpression, prompt: Text("(event x 10 + ad x 10) x2"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity)
                    Button("Save") {
                        sequenceName = ""
                        saveJobError = nil
                        showSaveSequence = true
                    }
                    .disabled(parsed.sequence == nil)
                    Button("Run") {
                        guard let steps = parsed.sequence else { return }
                        let expression = customActionExpression
                        Task { await submitSequence(expression, steps: steps.flatMap(\.executionSteps)) }
                    }
                        .disabled(parsed.sequence == nil)
                }
                .buttonStyle(QuickActionButtonStyle())
                .disabled(isBusy)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 122), alignment: .leading)], alignment: .leading) {
                    Button("1-click-Reset") {
                        Task {
                            await submitSequence("reset + wait100 + window", steps: [
                                .task(.reset),
                                .wait(100),
                                .task(.window),
                            ])
                        }
                    }
                    Button("1-click-Refill") { isQuickRefillRunning = true }
                    ForEach(savedJobs, id: \.name) { job in
                        Button(job.name) {
                            Task { await submitSequence(job.expression, steps: job.steps) }
                        }
                        .help(job.expression)
                    }
                }
                .buttonStyle(QuickActionButtonStyle())
                .disabled(isBusy)
                Text("Use + for order, x for repeats, and wait100 for a 100-second gap. Tasks: event, ad, reset, packs, start, route, close, window, gamemode.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error = parsed.error {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let presetListError {
                    Text(presetListError).font(.caption).foregroundStyle(.secondary)
                }
                if let saveJobError {
                    Text(saveJobError).font(.caption).foregroundStyle(.secondary)
                }
                if let sequenceStatus {
                    Text(sequenceStatus).monospacedDigit().foregroundStyle(.secondary)
                }
                if isQuickRefillRunning {
                    ProgressView().controlSize(.small)
                }
                if let quickStatus {
                    Text(quickStatus)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            if let response {
                Section {
                    DisclosureGroup("Response detail", isExpanded: $responseIsExpanded) {
                        LabeledContent("Type", value: response.type.rawValue)
                        LabeledContent("Topic") {
                            Text(response.topic)
                                .textSelection(.enabled)
                        }
                        LabeledContent("Message ID") {
                            Text(response.messageID)
                                .textSelection(.enabled)
                        }
                    }
                }
            }

            ErrorSection(message: errorMessage)
            Section("Task History · Last 10") {
                if !history.isEmpty {
                    Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                        GridRow {
                            Text("Task")
                            Text("Requested")
                            Text("Status")
                        }
                        .font(.headline)

                        ForEach(history) { entry in
                            GridRow {
                                VStack(alignment: .leading) {
                                    Text(entry.repeatCount.map { "\(entry.type.title) × \($0)" } ?? entry.type.title)
                                    if let expression = entry.expression {
                                        Text(expression).font(.caption).textSelection(.enabled)
                                    }
                                    if let total = entry.repeatCount, (1...99).contains(total),
                                       let completed = entry.completedRuns {
                                        if let client = model.client {
                                            AsphaltRunDetails(
                                                taskID: entry.id, count: total, completed: completed,
                                                isPending: entry.status.isPending, client: client
                                            )
                                        }
                                    }
                                }
                                Text(historyDate(entry.requestedAt))
                                if entry.type == .job {
                                    Text(sequenceStatusText(
                                        entry.status, completed: entry.completedSteps, total: entry.totalSteps,
                                        step: entry.currentStep, error: entry.error
                                    ))
                                } else {
                                    Text(historyStatus(entry.status) + repeatProgress(entry.completedRuns, entry.repeatCount))
                                }
                            }
                        }
                    }
                } else if historyError == nil {
                    Text("No recent tasks").foregroundStyle(.secondary)
                }
                if let historyError {
                    Text(historyError).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Task")
        .alert("Save Job", isPresented: $showSaveSequence) {
            TextField("Name", text: Binding(
                get: { sequenceName },
                set: { sequenceName = String($0.prefix(15)) }
            ))
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let expression = customActionExpression
                let name = newJobName
                Task { await saveJob(name: name, expression: expression) }
            }
            .keyboardShortcut(.defaultAction)
        } message: {
            Text("Enter a unique name of up to 15 characters.")
        }
        .alert(
            pendingTask.map { "Confirm \($0.title)?" } ?? "Confirm task?",
            isPresented: $showConfirmation,
            presenting: pendingTask
        ) { task in
            Button("No", role: .cancel) {
                cancelConfirmation()
            }
            Button("Yes", role: task == .reset ? .destructive : nil) {
                confirm(task)
            }
        } message: { task in
            Text(task.confirmationMessage + " " + confirmationCountdown)
        }
        .sheet(isPresented: $showRepeatConfirmation) {
            if let pendingTask { repeatConfirmation(pendingTask) }
        }
        .task(id: confirmationSequence) {
            await autoConfirmPendingTask()
        }
        .task(id: historyRevision) {
            await refreshHistory()
        }
        .task(id: "\(model.serverAddress)#\(presetListRevision)") {
            await refreshSavedJobs()
        }
        .task(id: sequenceJobID) {
            await trackSubmittedSequence()
        }
        .task(id: isQuickRefillRunning) {
            guard isQuickRefillRunning else { return }
            await runQuickRefill()
        }
        .onDisappear {
            if isQuickRefillRunning {
                isQuickRefillRunning = false
                quickStatus = "Stopped. Any task already sent may still finish."
            }
        }
    }

    private func taskButton(_ task: AsphaltTaskType) -> some View {
        Button {
            switch task {
            case .refillAds, .event, .reset:
                pendingTask = task
                confirmationSecondsRemaining = 3
                if task != .reset {
                    refillRepeat = ""
                    showRepeatConfirmation = true
                } else {
                    showConfirmation = true
                }
                confirmationSequence += 1
            case .stop:
                Task { await stopActiveTask() }
            case .job:
                break
            case .packs, .startGame, .closeGame, .window, .gameMode, .route:
                Task { await send(task) }
            }
        } label: {
            Text(task.title)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(isStopping || isSending || tracking[task] != nil || isQuickRefillRunning)
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: tracking[task]?.id) {
            await trackTask(task)
        }
    }

    private func repeatConfirmation(_ task: AsphaltTaskType) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Confirm \(task.title)?")
                .font(.headline)
            HStack {
                Text("Count (1–99, blank uses 8)")
                TextField("", text: $refillRepeat)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 48)
                    .focused($isRefillRepeatFocused)
                    .accessibilityLabel("Refill count")
                    .onChange(of: refillRepeat) { previous, current in
                        if !current.isEmpty, validRefillCount(current) == nil {
                            refillRepeat = previous
                        }
                    }
            }
            Text(confirmationCountdown)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("No", role: .cancel) { cancelConfirmation() }
                    .keyboardShortcut(.cancelAction)
                Button("Yes") { confirm(task) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .defaultFocus($isRefillRepeatFocused, true)
    }

    private var confirmationCountdown: String {
        "Automatically selecting Yes in \(confirmationSecondsRemaining) seconds."
    }

    private func validRefillCount(_ text: String) -> Int? {
        guard let count = Int(text), (1...99).contains(count), String(count) == text else {
            return nil
        }
        return count
    }

    @MainActor
    private func autoConfirmPendingTask() async {
        guard let task = pendingTask else { return }
        let sequence = confirmationSequence

        for seconds in stride(from: 3, through: 1, by: -1) {
            confirmationSecondsRemaining = seconds
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
            guard !Task.isCancelled, confirmationSequence == sequence,
                  pendingTask == task, showConfirmation || showRepeatConfirmation else { return }
        }

        confirm(task)
    }

    @MainActor
    private func cancelConfirmation() {
        showConfirmation = false
        showRepeatConfirmation = false
        pendingTask = nil
    }

    @MainActor
    private func confirm(_ task: AsphaltTaskType) {
        guard pendingTask == task else { return }
        let repeatCount = task != .reset ? validRefillCount(refillRepeat) ?? 8 : nil
        cancelConfirmation()
        Task { await send(task, repeatCount: repeatCount) }
    }

    @MainActor
    private func refreshHistory() async {
        while !Task.isCancelled {
            if let client = model.client {
                do {
                    let entries = try await client.asphaltTaskHistory()
                    guard !Task.isCancelled else { return }
                    history = entries
                    historyError = nil
                } catch {
                    guard !Task.isCancelled else { return }
                    historyError = "Task history is temporarily unavailable."
                }
            }
            do {
                try await Task.sleep(for: .seconds(5))
            } catch {
                return
            }
        }
    }

    private func historyDate(_ value: String) -> String {
        let date = (try? Date(value, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(value, strategy: .iso8601))
        return date?.formatted(date: .abbreviated, time: .shortened) ?? value
    }

    private func historyStatus(_ status: RefillTaskResult.Status) -> String {
        switch status {
        case .queued: "Queued"
        case .submitted: "Submitted"
        case .running: "Running"
        case .succeeded: "Completed"
        case .cancelled: "Cancelled"
        case .failed: "Failed"
        case .unknown: "Outcome unknown"
        }
    }

    private func repeatProgress(_ completed: Int?, _ total: Int?) -> String {
        guard let completed, let total else { return "" }
        return " · \(completed)/\(total)"
    }

    @MainActor
    private func trackTask(_ task: AsphaltTaskType) async {
        guard let job = tracking[task] else { return }
        var deadline = ContinuousClock.now.advanced(by: .seconds(900))
        var completedRuns = 0
        while ContinuousClock.now < deadline {
            do {
                try await Task.sleep(for: .seconds(2))
                let result = try await job.client.refillStatus(taskID: job.id)
                guard !Task.isCancelled, tracking[task]?.id == job.id else { return }
                if let completed = result.completedRuns, completed > completedRuns {
                    completedRuns = completed
                    deadline = ContinuousClock.now.advanced(by: .seconds(900))
                }
                let status = switch result.status {
                case .queued: "Queued"
                case .submitted: "Submitted"
                case .running: task == .refillAds ? "Refilling…" : "Running…"
                case .succeeded: "Completed"
                case .cancelled: "Cancelled"
                case .failed: result.error ?? "Failed"
                case .unknown: result.error ?? "Outcome unknown"
                }
                statusText[task] = status + repeatProgress(result.completedRuns, result.repeatCount)
                if !result.status.isPending {
                    tracking[task] = nil
                    historyRevision += 1
                    if result.status == .succeeded {
                        NSSound(named: "Glass")?.play()
                    }
                    return
                }
            } catch {
                guard !Task.isCancelled, tracking[task]?.id == job.id else { return }
                statusText[task] = "Status temporarily unavailable; checking again…"
            }
        }
        guard !Task.isCancelled, tracking[task]?.id == job.id else { return }
        statusText[task] = "No final result received"
        tracking[task] = nil
    }

    @MainActor
    private func stopActiveTask() async {
        guard !isStopping, let client = model.client else { return }
        isStopping = true
        errorMessage = nil
        if isQuickRefillRunning {
            isQuickRefillRunning = false
            quickStatus = "Sequence stopped."
        }
        defer {
            isStopping = false
            historyRevision += 1
        }
        do {
            _ = try await client.sendAsphaltTask(.stop)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func runQuickRefill() async {
        defer {
            if !Task.isCancelled {
                isQuickRefillRunning = false
            }
        }
        guard let client = model.client else {
            quickStatus = APIError.invalidBaseURL.localizedDescription
            return
        }

        do {
            try await runQuickStep(.startGame, client: client)
            try await runQuickStep(.refillAds, client: client, repeatCount: 8)
            try await runQuickStep(.closeGame, client: client, trackCompletion: true)
            quickStatus = "1-click-Refill completed · 8 ads"
            NSSound(named: "Glass")?.play()
        } catch {
            guard !Task.isCancelled else { return }
            quickStatus = "Stopped. \(error.localizedDescription)"
        }
    }

    private struct QuickStepError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private func sequenceStatusText(
        _ status: RefillTaskResult.Status, completed: Int?, total: Int?, step: String?, error: String?
    ) -> String {
        var text = switch status {
        case .queued: "Queued · waiting for Windows to accept"
        case .submitted: "Accepted by Windows"
        case .running: "Running on Windows"
        default: historyStatus(status)
        }
        text += repeatProgress(completed, total)
        if let step, status != .queued { text += " · " + step }
        if let error { text += " · " + error }
        return text
    }

    @MainActor
    private func refreshSavedJobs() async {
        guard let client = model.client else { return }
        while !Task.isCancelled {
            do {
                let presets = try await client.asphaltJobPresets()
                guard !Task.isCancelled else { return }
                savedJobs = presets
                presetListError = nil
            } catch {
                guard !Task.isCancelled else { return }
                presetListError = "Shared saved jobs are unavailable."
            }
            do {
                try await Task.sleep(for: .seconds(10))
            } catch {
                return
            }
        }
    }

    @MainActor
    private func saveJob(name: String, expression: String) async {
        guard !isSavingJob else { return }
        guard canSaveJob(named: name) else {
            saveJobError = "Enter a new job name of up to 15 characters."
            return
        }
        guard let steps = CustomTaskSequence.parse(expression).sequence else { return }
        guard let client = model.client else {
            saveJobError = APIError.invalidBaseURL.localizedDescription
            return
        }
        isSavingJob = true
        defer { isSavingJob = false }
        do {
            let preset = try await client.saveAsphaltJobPreset(AsphaltJobPreset(
                name: name, expression: expression, steps: steps.flatMap(\.executionSteps)
            ))
            if !savedJobs.contains(where: { $0.name == preset.name }) {
                savedJobs.append(preset)
            }
            presetListRevision += 1
        } catch {
            saveJobError = error.localizedDescription
        }
    }

    @MainActor
    private func submitSequence(_ expression: String, steps: [CustomTaskSequence.ExecutionStep]) async {
        guard !isSending else { return }
        guard let client = model.client else {
            sequenceStatus = APIError.invalidBaseURL.localizedDescription
            return
        }
        let jobID = uncertainSequence?.expression == expression ? uncertainSequence?.id ?? UUID() : UUID()
        isSending = true
        sequenceStatus = "Sending job to Windows…"
        sequenceJobID = nil
        defer {
            isSending = false
            historyRevision += 1
        }
        do {
            let result = try await client.sendAsphaltSequence(
                jobID: jobID, expression: expression, steps: steps
            )
            uncertainSequence = nil
            sequenceStatus = "Queued · waiting for Windows to accept"
            sequenceJobID = result.taskID
        } catch {
            uncertainSequence = (jobID, expression)
            sequenceStatus = error.localizedDescription
        }
    }

    @MainActor
    private func trackSubmittedSequence() async {
        guard let id = sequenceJobID, let client = model.client else { return }
        while !Task.isCancelled {
            do {
                let result = try await client.refillStatus(taskID: id)
                guard !Task.isCancelled, sequenceJobID == id else { return }
                sequenceStatus = sequenceStatusText(
                    result.status, completed: result.completedSteps, total: result.totalSteps,
                    step: result.currentStep, error: result.error
                )
                if !result.status.isPending { return }
            } catch {
                guard !Task.isCancelled, sequenceJobID == id else { return }
                sequenceStatus = "Sequence status temporarily unavailable"
            }
            do {
                try await Task.sleep(for: .seconds(3))
            } catch {
                return
            }
        }
    }

    @MainActor
    private func runQuickStep(
        _ task: AsphaltTaskType,
        client: APIClient,
        repeatCount: Int? = nil,
        trackCompletion: Bool? = nil
    ) async throws {
        try Task.checkCancellation()
        quickStatus = "Sending \(task.title)…"
        let submitted = try await client.sendAsphaltTask(
            task, repeatCount: repeatCount, trackCompletion: trackCompletion
        )
        try Task.checkCancellation()
        historyRevision += 1
        guard let taskID = submitted.taskID else {
            // These tasks can be acknowledged without a completion ID.
            if task == .gameMode || task == .route { return }
            throw QuickStepError(message: "\(task.title) did not return a tracking ID.")
        }

        var deadline = ContinuousClock.now.advanced(by: .seconds(900))
        var completedRuns = 0
        quickStatus = "Waiting for \(task.title)…"
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: .seconds(2))
            let result = try? await client.refillStatus(taskID: taskID)
            try Task.checkCancellation()
            guard let result else { continue }
            if let completed = result.completedRuns, completed > completedRuns {
                completedRuns = completed
                deadline = ContinuousClock.now.advanced(by: .seconds(900))
            }
            let progress = repeatProgress(result.completedRuns, result.repeatCount)
            if result.status.isPending {
                quickStatus = "Waiting for \(task.title)…" + progress
                continue
            }
            historyRevision += 1
            guard result.status == .succeeded else {
                let detail = result.error ?? historyStatus(result.status)
                throw QuickStepError(message: "\(task.title): \(detail)" + progress)
            }
            return
        }
        throw QuickStepError(message: "No final result received for \(task.title).")
    }

    @MainActor
    private func send(_ task: AsphaltTaskType, repeatCount: Int? = nil) async {
        guard let client = model.client else {
            errorMessage = APIError.invalidBaseURL.localizedDescription
            return
        }

        isSending = true
        response = nil
        responseIsExpanded = false
        errorMessage = nil
        defer {
            isSending = false
            historyRevision += 1
        }

        do {
            let submitted = try await client.sendAsphaltTask(
                task,
                repeatCount: repeatCount
            )
            response = submitted
            if let taskID = submitted.taskID {
                statusText[task] = "Queued"
                tracking[task] = Tracking(id: taskID, client: client)
            }
            responseIsExpanded = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}


private struct AsphaltRunDetails: View {
    let taskID: UUID
    let count: Int
    let completed: Int
    let isPending: Bool
    let client: APIClient

    @State private var isExpanded = false
    @State private var timings: [Int: AsphaltRunTiming] = [:]
    @State private var loadFailed = false

    var body: some View {
        DisclosureGroup("Run IDs", isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 8) {
                if loadFailed {
                    Text("Run times unavailable").foregroundStyle(.secondary)
                }
                ForEach(1...count, id: \.self) { run in
                    let timing = timings[run]
                    VStack(alignment: .leading, spacing: 2) {
                        Text(timing?.runID ?? "\(taskID.uuidString.lowercased())-r\(run)")
                            .font(.caption.monospaced())
                            .foregroundStyle(run <= completed ? .primary : .secondary)
                        Text("Start: \(displayTime(timing?.startTime))")
                        Text("Finish: \(displayTime(timing?.finishTime))")
                    }
                    .textSelection(.enabled)
                }
            }
        }
        .font(.caption)
        .task(id: isExpanded ? isPending : nil) {
            guard isExpanded else { return }
            await refresh()
        }
    }

    private func displayTime(_ timestamp: String?) -> String {
        guard let timestamp else { return "—" }
        let date = (try? Date(timestamp, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(timestamp, strategy: .iso8601))
        return date?.formatted(date: .abbreviated, time: .standard) ?? timestamp
    }

    @MainActor
    private func refresh() async {
        while !Task.isCancelled {
            do {
                let updated = try await client.asphaltRunTimings(taskID: taskID)
                guard !Task.isCancelled else { return }
                timings = updated.reduce(into: [:]) { $0[$1.number] = $1 }
                loadFailed = false
            } catch {
                guard !Task.isCancelled else { return }
                loadFailed = true
            }
            guard isPending else { return }
            do {
                try await Task.sleep(for: .seconds(5))
            } catch {
                return
            }
        }
    }
}
