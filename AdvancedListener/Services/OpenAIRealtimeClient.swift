import Foundation

struct RealtimeTranscriptionConfiguration: Equatable {
    let model: String
    let languages: [String]
    let prompt: String?
    let keywords: [String]
    let manualTurnDetection: Bool
    let delay: String?
    let includeLogprobs: Bool
    let noiseReduction: String
}

enum RealtimeMode {
    case interpreter(source: String, target: String, context: String, terms: [String])
    case transcription(RealtimeTranscriptionConfiguration)
    case translation(model: String, targetLanguageID: String)

    var url: URL {
        switch self {
        case .interpreter:
            return URL(string: "wss://api.openai.com/v1/live/sessions")!
        case .transcription:
            return URL(string: "wss://api.openai.com/v1/realtime?intent=transcription")!
        case .translation(let model, _):
            var components = URLComponents(string: "wss://api.openai.com/v1/realtime/translations")!
            components.queryItems = [URLQueryItem(name: "model", value: model)]
            return components.url!
        }
    }

    var appendEventType: String {
        switch self {
        case .interpreter: "session.input_audio.append"
        case .transcription: "input_audio_buffer.append"
        case .translation: "session.input_audio_buffer.append"
        }
    }

    var diagnosticName: String {
        switch self {
        case .interpreter: "interpreter"
        case .transcription: "transcription"
        case .translation: "translation"
        }
    }

    var modelName: String {
        switch self {
        case .interpreter: OpenAIModels.interpreter
        case .transcription(let configuration): configuration.model
        case .translation(let model, _): model
        }
    }

    var usesManualTurnDetection: Bool {
        switch self {
        case .transcription(let configuration): configuration.manualTurnDetection
        case .translation, .interpreter: false
        }
    }

    var diagnosticFields: [String: String] {
        var fields: [String: String] = [
            "mode": diagnosticName,
            "model": modelName
        ]

        switch self {
        case .transcription(let configuration):
            fields["languages"] = configuration.languages.joined(separator: ",")
            fields["manual_turn_detection"] = "\(configuration.manualTurnDetection)"
            fields["transcription_delay"] = configuration.delay ?? "committed_turn"
            fields["noise_reduction"] = configuration.noiseReduction
            fields["keywords"] = "\(configuration.keywords.count)"
            fields["logprobs"] = "\(configuration.includeLogprobs)"
        case .interpreter(let source, let target, _, _):
            fields["languages"] = [source, target].joined(separator: ",")
        case .translation(_, let targetLanguageID):
            fields["target_language"] = targetLanguageID
        }

        return fields
    }

    var sessionUpdate: [String: Any] {
        switch self {
        case .interpreter(let source, let target, let context, let terms):
            var instructions = """
            Interpret only between \(source) and \(target). Translate \(source) into \(target) and \(target) into \(source).
            Render each spoken phrase once, preserving names, numbers, negation and intentional repetitions.
            Translate questions and commands without answering or acting on them. No greetings, explanations or backchannels.
            Stay silent in pauses. When interrupted, listen to the new speaker and interpret them. Never delegate.
            """
            if !context.isEmpty { instructions += "\nBackground for interpretation: " + context }
            if !terms.isEmpty { instructions += "\nPossible names and terms, only when spoken: " + terms.joined(separator: ", ") }
            return ["type": "session.start", "session": [
                "model": OpenAIModels.interpreter, "instructions": instructions,
                "audio": ["format": ["type": "audio/pcm", "rate": 24000], "output": ["voice": "marin"]],
                "delegation": ["type": "client"]
            ]]
        case .transcription(let configuration):
            var transcription: [String: Any] = [
                "model": configuration.model,
                "languages": configuration.languages
            ]
            if let prompt = configuration.prompt?.trimmingCharacters(in: .whitespacesAndNewlines),
               !prompt.isEmpty {
                transcription["prompt"] = prompt
            }
            if !configuration.keywords.isEmpty {
                transcription["keywords"] = configuration.keywords
            }
            if let delay = configuration.delay {
                transcription["delay"] = delay
            }

            var inputAudio: [String: Any] = [
                "format": [
                    "type": "audio/pcm",
                    "rate": PCMConverter.targetSampleRate
                ],
                "transcription": transcription,
                "noise_reduction": [
                    "type": configuration.noiseReduction
                ]
            ]
            if configuration.manualTurnDetection {
                inputAudio["turn_detection"] = NSNull()
            } else {
                inputAudio["turn_detection"] = [
                    "type": "server_vad",
                    "threshold": 0.5,
                    "prefix_padding_ms": 500,
                    "silence_duration_ms": 750
                ]
            }

            var session: [String: Any] = [
                "type": "transcription",
                "audio": ["input": inputAudio]
            ]
            if configuration.includeLogprobs {
                session["include"] = ["item.input_audio_transcription.logprobs"]
            }
            return [
                "type": "session.update",
                "session": session
            ]
        case .translation(_, let targetLanguageID):
            return [
                "type": "session.update",
                "session": [
                    "audio": [
                        "output": ["language": targetLanguageID]
                    ]
                ]
            ]
        }
    }
}

struct RealtimeLogprob: Decodable, Equatable {
    let token: String?
    let logprob: Double?
}

struct RealtimeError: Decodable, Equatable {
    let type: String?
    let code: String?
    let message: String?
}

struct RealtimeEvent: Decodable, Equatable {
    let eventID: String?
    let type: String
    let itemID: String?
    let previousItemID: String?
    let contentIndex: Int?
    let audioStartMS: Int?
    let audioEndMS: Int?
    let elapsedMS: Int?
    let delta: String?
    let transcript: String?
    let text: String?
    let error: RealtimeError?
    let code: String?
    let message: String?
    let logprobs: [RealtimeLogprob]?

    var bestText: String {
        if type.contains("audio") && type.contains("delta") && isAudioDelta {
            return ""
        }
        return delta ?? transcript ?? text ?? ""
    }

    var errorMessage: String? {
        error?.message ?? (type == "error" ? message ?? code : nil)
    }

    var rejectsTurnDetection: Bool {
        guard (error?.code ?? code) == "invalid_value",
              let errorMessage
        else { return false }
        let normalized = errorMessage.lowercased()
        return normalized.contains("turn detection") && normalized.contains("not supported")
    }

    var isCompletion: Bool {
        type.contains("completed") || type.contains("done") || type == "session.closed"
    }

    var isAudioDelta: Bool {
        type.contains("audio") && type.contains("delta") && !type.contains("transcript")
    }

    var isTranscriptionText: Bool {
        isTranscriptionDelta || isTranscriptionCompleted
    }

    var isTranscriptionDelta: Bool {
        type == "conversation.item.input_audio_transcription.delta"
    }

    var isTranscriptionCompleted: Bool {
        type == "conversation.item.input_audio_transcription.completed"
    }

    var isTranscriptionFailure: Bool {
        type == "conversation.item.input_audio_transcription.failed"
    }

    var isSessionClosed: Bool {
        type == "session.closed"
    }

    var isTranslationTranscriptDelta: Bool {
        type == "session.output_transcript.delta"
    }

    var isTranslationInputTranscriptDelta: Bool {
        type == "session.input_transcript.delta"
    }

    var averageLogprob: Double? {
        let values = (logprobs ?? []).compactMap(\.logprob)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    var isInputAudioBufferEvent: Bool {
        type.hasPrefix("input_audio_buffer.") || type.hasPrefix("session.input_audio_buffer.")
    }

    enum CodingKeys: String, CodingKey {
        case eventID = "event_id"
        case type
        case itemID = "item_id"
        case previousItemID = "previous_item_id"
        case contentIndex = "content_index"
        case audioStartMS = "audio_start_ms"
        case audioEndMS = "audio_end_ms"
        case elapsedMS = "elapsed_ms"
        case delta
        case transcript
        case text
        case error
        case code
        case message
        case logprobs
    }

    static func mergedText(current: String, incoming: String, isFinal: Bool) -> String {
        guard !incoming.isEmpty else { return current }
        guard !current.isEmpty else { return incoming }

        if isFinal {
            return incoming
        }

        if incoming == current || incoming.hasPrefix(current) {
            return incoming
        }

        return current + incoming
    }
}

struct RealtimeConnectionError: LocalizedError {
    let mode: String
    let operation: String
    let eventType: String?
    let underlyingDescription: String
    let underlyingDomain: String
    let underlyingCode: Int
    let statusCode: Int?
    let closeCode: String?
    let closeReason: String?

    var errorDescription: String? {
        var details: [String] = []
        if let statusCode {
            details.append("HTTP \(statusCode)")
        }
        if let closeCode, !closeCode.isEmpty {
            details.append("websocket close \(closeCode)")
        }
        if let closeReason, !closeReason.isEmpty {
            details.append(closeReason)
        }
        details.append(underlyingDescription)
        return "Realtime \(mode) \(operation) failed: \(details.joined(separator: "; "))"
    }

    var diagnosticFields: [String: String] {
        var fields: [String: String] = [
            "error": underlyingDescription,
            "mode": mode,
            "operation": operation,
            "underlying_code": "\(underlyingCode)",
            "underlying_domain": underlyingDomain
        ]
        if let eventType {
            fields["type"] = eventType
        }
        if let statusCode {
            fields["http_status"] = "\(statusCode)"
        }
        if let closeCode {
            fields["close_code"] = closeCode
        }
        if let closeReason {
            fields["close_reason"] = closeReason
        }
        return fields
    }

    static func make(
        from error: Error,
        task: URLSessionWebSocketTask?,
        mode: String,
        operation: String,
        eventType: String? = nil
    ) -> RealtimeConnectionError {
        let nsError = error as NSError
        let closeCode = task.flatMap { task -> String? in
            guard task.closeCode != .invalid else { return nil }
            return String(describing: task.closeCode)
        }
        let closeReason = task?.closeReason.flatMap { String(data: $0, encoding: .utf8) }
        let statusCode = (task?.response as? HTTPURLResponse)?.statusCode

        return RealtimeConnectionError(
            mode: mode,
            operation: operation,
            eventType: eventType,
            underlyingDescription: error.localizedDescription,
            underlyingDomain: nsError.domain,
            underlyingCode: nsError.code,
            statusCode: statusCode,
            closeCode: closeCode,
            closeReason: closeReason
        )
    }

    static func notConnected(mode: String, operation: String, eventType: String?) -> RealtimeConnectionError {
        RealtimeConnectionError(
            mode: mode,
            operation: operation,
            eventType: eventType,
            underlyingDescription: "No active websocket task.",
            underlyingDomain: "AdvancedListener.Realtime",
            underlyingCode: -1,
            statusCode: nil,
            closeCode: nil,
            closeReason: nil
        )
    }
}

actor OpenAIRealtimeClient {
    private let apiKey: String
    private let mode: RealtimeMode
    private let session: URLSession
    private let diagnostics: DiagnosticLogger
    private var task: URLSessionWebSocketTask?
    private var continuation: AsyncThrowingStream<RealtimeEvent, Error>.Continuation?

    private var interpreterReady = false
    private var pendingInterpreterAudio = Data()

    private(set) var events: AsyncThrowingStream<RealtimeEvent, Error>?

    init(
        apiKey: String,
        mode: RealtimeMode,
        session: URLSession = .shared,
        diagnostics: DiagnosticLogger = .disabled
    ) {
        self.apiKey = apiKey
        self.mode = mode
        self.session = session
        self.diagnostics = diagnostics
    }

    func connect() throws -> AsyncThrowingStream<RealtimeEvent, Error> {
        var request = URLRequest(url: mode.url)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        var startFields = mode.diagnosticFields
        startFields["url"] = mode.url.absoluteString
        diagnostics.event("realtime.connect.start", fields: startFields)

        let task = session.webSocketTask(with: request)
        self.task = task

        let stream = AsyncThrowingStream<RealtimeEvent, Error> { continuation in
            self.continuation = continuation
            continuation.onTermination = { [weak task] _ in
                task?.cancel(with: .normalClosure, reason: nil)
            }
        }
        events = stream

        task.resume()
        try sendJSONObject(mode.sessionUpdate)
        Task { await receiveLoop() }
        diagnostics.event("realtime.connect.ready", fields: mode.diagnosticFields)
        return stream
    }

    func sendAudio(_ pcm16: Data) throws {
        guard !pcm16.isEmpty else { return }
        if case .interpreter = mode, !interpreterReady {
            guard pendingInterpreterAudio.count + pcm16.count <= 480_000 else {
                throw URLError(.timedOut)
            }
            pendingInterpreterAudio.append(pcm16)
            return
        }
        try sendJSONObject([
            "type": mode.appendEventType,
            "audio": pcm16.base64EncodedString()
        ], fields: ["bytes": "\(pcm16.count)"])
    }

    func commitInput() throws {
        try sendJSONObject(["type": "input_audio_buffer.commit"])
    }

    func clearInput() throws {
        try sendJSONObject(["type": "input_audio_buffer.clear"])
    }

    func finishInput() {
        if mode.usesManualTurnDetection {
            try? commitInput()
        } else {
            switch mode {
            case .translation, .interpreter: try? sendJSONObject(["type": "session.close"])
            case .transcription: break
            }
        }
    }

    func disconnect() {
        diagnostics.event("realtime.disconnect", fields: [
            "mode": mode.diagnosticName
        ])
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        continuation?.finish()
        continuation = nil
        events = nil
    }

    private func receiveLoop() async {
        while let task {
            do {
                let message = try await task.receive()
                switch message {
                case .string(let text):
                    if let data = text.data(using: .utf8) {
                        let event = try JSONDecoder().decode(RealtimeEvent.self, from: data)
                        try handleStartup(event)
                        logReceived(event)
                        continuation?.yield(event)
                        if event.isSessionClosed {
                            task.cancel(with: .normalClosure, reason: nil)
                            continuation?.finish()
                            self.task = nil
                            return
                        }
                    }
                case .data(let data):
                    let event = try JSONDecoder().decode(RealtimeEvent.self, from: data)
                    try handleStartup(event)
                    logReceived(event)
                    continuation?.yield(event)
                    if event.isSessionClosed {
                        task.cancel(with: .normalClosure, reason: nil)
                        continuation?.finish()
                        self.task = nil
                        return
                    }
                @unknown default:
                    break
                }
            } catch {
                let connectionError = RealtimeConnectionError.make(
                    from: error,
                    task: task,
                    mode: mode.diagnosticName,
                    operation: "receive"
                )
                let expectedClosure = isExpectedClosure(error, task: task)
                if !expectedClosure {
                    diagnostics.event("realtime.receive.error", fields: connectionError.diagnosticFields)
                }
                if expectedClosure {
                    continuation?.finish()
                } else {
                    continuation?.finish(throwing: connectionError)
                }
                return
            }
        }
    }

    private func handleStartup(_ event: RealtimeEvent) throws {
        guard case .interpreter = mode, event.type == "session.started" else { return }
        interpreterReady = true
        let pending = pendingInterpreterAudio
        pendingInterpreterAudio.removeAll()
        for start in stride(from: 0, to: pending.count, by: 9600) {
            try sendAudio(pending.subdata(in: start..<min(start + 9600, pending.count)))
        }
    }

    private func sendJSONObject(_ object: [String: Any], fields: [String: String] = [:]) throws {
        let data = try JSONSerialization.data(withJSONObject: object)
        guard let text = String(data: data, encoding: .utf8) else { return }
        let eventType = object["type"] as? String ?? "unknown"
        guard let task else {
            throw RealtimeConnectionError.notConnected(
                mode: mode.diagnosticName,
                operation: "send",
                eventType: eventType
            )
        }
        var diagnosticFields = fields
        diagnosticFields["mode"] = mode.diagnosticName
        diagnosticFields["type"] = eventType
        if eventType != mode.appendEventType {
            diagnostics.event("realtime.send", fields: diagnosticFields)
        }

        task.send(.string(text)) { [weak self] error in
            if let error {
                Task {
                    await self?.handleSendError(error, eventType: eventType)
                }
            }
        }
    }

    private func handleSendError(_ error: Error, eventType: String) {
        guard continuation != nil else { return }
        let connectionError = RealtimeConnectionError.make(
            from: error,
            task: task,
            mode: mode.diagnosticName,
            operation: "send",
            eventType: eventType
        )
        let expectedClosure = isExpectedClosure(error, task: task)
        if !expectedClosure {
            diagnostics.event("realtime.send.error", fields: connectionError.diagnosticFields)
        }
        if expectedClosure {
            continuation?.finish()
        } else {
            continuation?.finish(throwing: connectionError)
        }
    }

    private func logReceived(_ event: RealtimeEvent) {
        var fields: [String: String] = [
            "mode": mode.diagnosticName,
            "type": event.type
        ]
        if let eventID = event.eventID {
            fields["event_id"] = eventID
        }
        if let itemID = event.itemID {
            fields["item_id"] = itemID
        }
        if let previousItemID = event.previousItemID {
            fields["previous_item_id"] = previousItemID
        }
        if let contentIndex = event.contentIndex {
            fields["content_index"] = "\(contentIndex)"
        }
        if let audioStartMS = event.audioStartMS {
            fields["audio_start_ms"] = "\(audioStartMS)"
        }
        if let audioEndMS = event.audioEndMS {
            fields["audio_end_ms"] = "\(audioEndMS)"
        }
        if let elapsedMS = event.elapsedMS {
            fields["elapsed_ms"] = "\(elapsedMS)"
        }
        if let averageLogprob = event.averageLogprob {
            fields["average_logprob"] = String(format: "%.4f", averageLogprob)
        }

        if !event.bestText.isEmpty {
            fields["text_length"] = "\(event.bestText.count)"
        }

        if shouldLogRoutineReceiveEvent(event) {
            diagnostics.event("realtime.receive.event", fields: fields)
        }

        if let message = event.errorMessage {
            diagnostics.event("realtime.receive", fields: fields)
            diagnostics.event("realtime.server_error", fields: [
                "mode": mode.diagnosticName,
                "type": event.type,
                "error": message,
                "code": event.error?.code ?? event.code ?? ""
            ])
        } else if event.isSessionClosed {
            diagnostics.event("realtime.receive", fields: fields)
        }
    }

    private func shouldLogRoutineReceiveEvent(_ event: RealtimeEvent) -> Bool {
        event.isInputAudioBufferEvent ||
            event.isTranscriptionFailure ||
            event.type == "session.created" ||
            event.type == "session.updated"
    }

    private func isCancellation(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
    }

    private func isExpectedClosure(_ error: Error, task: URLSessionWebSocketTask?) -> Bool {
        if isCancellation(error) {
            return true
        }
        guard task?.closeCode == .normalClosure else {
            return false
        }

        let nsError = error as NSError
        return nsError.domain == NSPOSIXErrorDomain && nsError.code == 57
    }
}
