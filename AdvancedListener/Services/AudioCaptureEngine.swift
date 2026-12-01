@preconcurrency import AVFAudio
import Foundation

typealias AudioChunkHandler = @Sendable (Data) -> Void
typealias AudioCompletionHandler = @Sendable () -> Void
typealias AudioFailureHandler = @Sendable (String) -> Void

@MainActor
protocol AudioChunkSource: AnyObject {
    var isRunning: Bool { get }

    func start(
        handler: @escaping AudioChunkHandler,
        completion: AudioCompletionHandler?,
        failure: AudioFailureHandler?
    ) throws
    func stop()
}

extension AudioChunkSource {
    func start(
        handler: @escaping AudioChunkHandler,
        completion: AudioCompletionHandler?
    ) throws {
        try start(handler: handler, completion: completion, failure: nil)
    }

    func start(handler: @escaping AudioChunkHandler) throws {
        try start(handler: handler, completion: nil, failure: nil)
    }
}

enum AudioCaptureError: LocalizedError {
    case invalidInputFormat(sampleRate: Double, channels: AVAudioChannelCount)
    case audioFileNotFound(String)
    case audioFileIsEmpty(URL)
    case cannotReadAudioFile(URL)

    var errorDescription: String? {
        switch self {
        case .invalidInputFormat(let sampleRate, let channels):
            "No usable microphone input is available. The simulator reported \(Int(sampleRate)) Hz / \(channels) channel(s). Use a real device or launch with ADVANCED_LISTENER_AUDIO_FILE for smoke testing."
        case .audioFileNotFound(let path):
            "Audio smoke file not found: \(path)"
        case .audioFileIsEmpty(let url):
            "Audio smoke file is empty: \(url.lastPathComponent)"
        case .cannotReadAudioFile(let url):
            "Could not read audio smoke file: \(url.lastPathComponent)"
        }
    }
}

@MainActor
final class AudioCaptureEngine: AudioChunkSource {
    private let engine = AVAudioEngine()
    lazy var liveOutput = PCMPlayer(captureProfile: profile, captureEngine: engine)
    private let profile: AudioCaptureProfile
    private let diagnostics: DiagnosticLogger
    private var handler: AudioChunkHandler?
    private var failureHandler: AudioFailureHandler?
    #if os(iOS)
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var mediaServicesLostObserver: NSObjectProtocol?
    private var mediaServicesResetObserver: NSObjectProtocol?
    private var isAudioSessionInterrupted = false
    private var isRestartingEngine = false
    #endif

    init(
        profile: AudioCaptureProfile = .voiceChat,
        diagnostics: DiagnosticLogger = .disabled
    ) {
        self.profile = profile
        self.diagnostics = diagnostics
    }

    var isRunning: Bool {
        engine.isRunning
    }

    func start(
        handler: @escaping AudioChunkHandler,
        completion: AudioCompletionHandler? = nil,
        failure: AudioFailureHandler? = nil
    ) throws {
        self.handler = handler
        self.failureHandler = failure

        #if os(iOS)
        try activateAudioSession()
        installAudioSessionObservers()
        diagnostics.event("audio.session.active", fields: audioSessionDiagnosticFields())
        #endif

        try configureAndStartEngine(handler: handler)
    }

    private func configureAndStartEngine(handler: @escaping AudioChunkHandler) throws {
        let inputNode = engine.inputNode
        inputNode.removeTap(onBus: 0)
        #if os(iOS)
        configureVoiceProcessing(on: inputNode)
        #endif
        let format = inputNode.outputFormat(forBus: 0)
        let description = format.streamDescription.pointee
        guard description.mSampleRate > 0, description.mChannelsPerFrame > 0 else {
            throw AudioCaptureError.invalidInputFormat(
                sampleRate: description.mSampleRate,
                channels: description.mChannelsPerFrame
            )
        }

        liveOutput.configureIfNeeded()
        let tapHandler = Self.makeTapHandler(handler)
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: format, block: tapHandler)

        engine.prepare()
        if !engine.isRunning {
            try engine.start()
        }
        diagnostics.event("audio.engine.started", fields: [
            "input_channels": "\(description.mChannelsPerFrame)",
            "input_sample_rate": "\(Int(description.mSampleRate))"
        ])
    }

    nonisolated private static func makeTapHandler(_ audioHandler: @escaping AudioChunkHandler) -> AVAudioNodeTapBlock {
        { buffer, _ in
            do {
                let data = try PCMConverter.pcm16Data(from: buffer)
                if !data.isEmpty {
                    audioHandler(data)
                }
            } catch {
                // Audio conversion failures are transient; the UI receives network/API errors.
            }
        }
    }

    func stop() {
        liveOutput.stopLive()
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        handler = nil
        failureHandler = nil
        diagnostics.event("audio.engine.stopped")

        #if os(iOS)
        removeAudioSessionObservers()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    #if os(iOS)
    private func activateAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord,
            mode: profile.sessionMode,
            options: [.defaultToSpeaker, .allowBluetoothHFP]
        )
        try? session.setPreferredSampleRate(48_000)
        try? session.setPreferredIOBufferDuration(0.04)
        try session.setActive(true)
        configurePreferredInputAndGain(for: session)
    }

    private func configurePreferredInputAndGain(for session: AVAudioSession) {
        var fields: [String: String] = [:]

        let externalRoute = session.currentRoute.outputs.contains {
            ![AVAudioSession.Port.builtInSpeaker, .builtInReceiver].contains($0.portType)
        }
        if externalRoute {
            // Pinning the built-in microphone can switch a paired headset back to the speaker.
            try? session.setPreferredInput(nil)
            fields["preferred_input_result"] = "system_external_route"
        } else if let builtInInput = session.availableInputs?.first(where: { $0.portType == .builtInMic }) {
            do {
                try session.setPreferredInput(builtInInput)
                fields["preferred_input"] = "\(builtInInput.portType.rawValue):\(builtInInput.portName)"
                fields["preferred_input_result"] = "set"
            } catch {
                fields["preferred_input"] = "\(builtInInput.portType.rawValue):\(builtInInput.portName)"
                fields["preferred_input_result"] = "failed"
                fields["preferred_input_error"] = error.localizedDescription
            }
        } else {
            fields["preferred_input_result"] = "built_in_mic_unavailable"
        }

        fields["input_gain_settable"] = "\(session.isInputGainSettable)"
        if session.isInputGainSettable {
            do {
                try session.setInputGain(1.0)
                fields["input_gain_result"] = "set"
            } catch {
                fields["input_gain_result"] = "failed"
                fields["input_gain_error"] = error.localizedDescription
            }
        } else {
            fields["input_gain_result"] = "not_settable"
        }
        fields["input_gain"] = String(format: "%.3f", session.inputGain)
        fields["profile"] = profile.rawValue

        fields.merge(audioSessionDiagnosticFields()) { current, _ in current }
        diagnostics.event("audio.session.capture_tuned", fields: fields)
    }

    private func configureVoiceProcessing(on inputNode: AVAudioInputNode) {
        var fields: [String: String] = [:]
        do {
            if profile == .voiceChat {
                try inputNode.setVoiceProcessingEnabled(true)
                inputNode.isVoiceProcessingBypassed = false
                inputNode.isVoiceProcessingAGCEnabled = true
                fields["result"] = "enabled"
            } else {
                try inputNode.setVoiceProcessingEnabled(false)
                fields["result"] = "disabled_for_profile"
            }
        } catch {
            fields["result"] = "failed"
            fields["error"] = error.localizedDescription
        }

        fields["agc_enabled"] = "\(inputNode.isVoiceProcessingAGCEnabled)"
        fields["bypassed"] = "\(inputNode.isVoiceProcessingBypassed)"
        fields["enabled"] = "\(inputNode.isVoiceProcessingEnabled)"
        fields["profile"] = profile.rawValue
        diagnostics.event("audio.engine.voice_processing", fields: fields)
    }

    private func installAudioSessionObservers() {
        removeAudioSessionObservers()
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()

        interruptionObserver = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            let typeValue = Self.uintValue(
                from: notification.userInfo?[AVAudioSessionInterruptionTypeKey]
            )
            let optionsValue = Self.uintValue(
                from: notification.userInfo?[AVAudioSessionInterruptionOptionKey]
            )
            Task { @MainActor in
                self?.handleAudioSessionInterruption(typeValue: typeValue, optionsValue: optionsValue)
            }
        }

        routeChangeObserver = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            let reasonValue = Self.uintValue(
                from: notification.userInfo?[AVAudioSessionRouteChangeReasonKey]
            )
            Task { @MainActor in
                self?.handleAudioSessionRouteChange(reasonValue: reasonValue)
            }
        }

        mediaServicesLostObserver = center.addObserver(
            forName: AVAudioSession.mediaServicesWereLostNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.diagnostics.event("audio.session.media_services_lost")
            }
        }

        mediaServicesResetObserver = center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleAudioSessionMediaServicesReset()
            }
        }
    }

    private func removeAudioSessionObservers() {
        let center = NotificationCenter.default
        for observer in [
            interruptionObserver,
            routeChangeObserver,
            mediaServicesLostObserver,
            mediaServicesResetObserver
        ].compactMap({ $0 }) {
            center.removeObserver(observer)
        }
        interruptionObserver = nil
        routeChangeObserver = nil
        mediaServicesLostObserver = nil
        mediaServicesResetObserver = nil
    }

    private nonisolated static func uintValue(from value: Any?) -> UInt {
        if let number = value as? NSNumber {
            return number.uintValue
        }
        return value as? UInt ?? 0
    }

    private func handleAudioSessionInterruption(typeValue: UInt, optionsValue: UInt) {
        let type = AVAudioSession.InterruptionType(rawValue: typeValue)
        let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
        var fields = audioSessionDiagnosticFields()
        fields["engine_running"] = "\(engine.isRunning)"
        fields["should_resume"] = "\(options.contains(.shouldResume))"
        fields["type"] = type?.diagnosticName ?? "unknown_\(typeValue)"
        diagnostics.event("audio.session.interruption", fields: fields)

        switch type {
        case .began:
            isAudioSessionInterrupted = true
        case .ended:
            isAudioSessionInterrupted = false
            restartAudioCaptureIfNeeded(reason: "interruption_ended")
        case nil:
            break
        @unknown default:
            isAudioSessionInterrupted = false
            restartAudioCaptureIfNeeded(reason: "interruption_unknown")
        }
    }

    private func handleAudioSessionRouteChange(reasonValue: UInt) {
        let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue)
        var fields = audioSessionDiagnosticFields()
        fields["engine_running"] = "\(engine.isRunning)"
        fields["reason"] = reason?.diagnosticName ?? "unknown_\(reasonValue)"
        diagnostics.event("audio.session.route_changed", fields: fields)

        if !isAudioSessionInterrupted {
            restartAudioCaptureIfNeeded(reason: "route_\(reason?.diagnosticName ?? "unknown")")
        }
    }

    private func handleAudioSessionMediaServicesReset() {
        diagnostics.event("audio.session.media_services_reset")
        restartAudioCaptureIfNeeded(reason: "media_services_reset")
    }

    private func restartAudioCaptureIfNeeded(reason: String) {
        guard handler != nil else {
            diagnostics.event("audio.engine.restart_skipped", fields: ["reason": reason, "state": "no_handler"])
            return
        }

        guard !engine.isRunning else {
            diagnostics.event("audio.engine.restart_skipped", fields: ["reason": reason, "state": "already_running"])
            return
        }

        guard !isRestartingEngine else {
            diagnostics.event("audio.engine.restart_skipped", fields: ["reason": reason, "state": "already_restarting"])
            return
        }

        isRestartingEngine = true
        defer { isRestartingEngine = false }

        do {
            try activateAudioSession()
            if let handler {
                try configureAndStartEngine(handler: handler)
            }
            var fields = audioSessionDiagnosticFields()
            fields["reason"] = reason
            diagnostics.event("audio.engine.restarted", fields: fields)
        } catch {
            diagnostics.event("audio.engine.restart_failed", fields: [
                "error": error.localizedDescription,
                "reason": reason
            ])
            failureHandler?(error.localizedDescription)
        }
    }

    private func audioSessionDiagnosticFields() -> [String: String] {
        let session = AVAudioSession.sharedInstance()
        return [
            "capture_profile": profile.rawValue,
            "category": session.category.rawValue,
            "input_gain": String(format: "%.3f", session.inputGain),
            "input_gain_settable": "\(session.isInputGainSettable)",
            "input_available": "\(session.isInputAvailable)",
            "input_ports": session.currentRoute.inputs.map(\.portType.rawValue).joined(separator: ","),
            "io_buffer_duration": String(format: "%.4f", session.ioBufferDuration),
            "mode": session.mode.rawValue,
            "output_ports": session.currentRoute.outputs.map(\.portType.rawValue).joined(separator: ","),
            "preferred_input": session.preferredInput.map { "\($0.portType.rawValue):\($0.portName)" } ?? "",
            "sample_rate": "\(Int(session.sampleRate))"
        ]
    }
    #endif
}

#if os(iOS)
extension AudioCaptureProfile {
    var sessionMode: AVAudioSession.Mode {
        switch self {
        case .measurement:
            .measurement
        case .voiceChat:
            .voiceChat
        }
    }
}
#endif

@MainActor
final class FileAudioChunkSource: AudioChunkSource {
    private let fileURL: URL
    private let chunkDuration: TimeInterval
    private let repeats: Bool
    private var playbackTask: Task<Void, Never>?

    var isRunning: Bool {
        playbackTask != nil
    }

    init(fileURL: URL, chunkDuration: TimeInterval = 0.1, repeats: Bool = false) {
        self.fileURL = fileURL
        self.chunkDuration = chunkDuration
        self.repeats = repeats
    }

    func start(
        handler: @escaping AudioChunkHandler,
        completion: AudioCompletionHandler? = nil,
        failure: AudioFailureHandler? = nil
    ) throws {
        stop()

        let pcm16 = try Self.loadPCM16(from: fileURL)
        guard !pcm16.isEmpty else {
            throw AudioCaptureError.audioFileIsEmpty(fileURL)
        }

        let bytesPerSecond = Int(PCMConverter.targetSampleRate) * MemoryLayout<Int16>.size
        let chunkByteCount = max(MemoryLayout<Int16>.size, Int(Double(bytesPerSecond) * chunkDuration))
        let sleepNanoseconds = UInt64(chunkDuration * 1_000_000_000)

        playbackTask = Task { [weak self, pcm16, repeats, handler, completion] in
            defer {
                Task { @MainActor [weak self] in
                    self?.playbackTask = nil
                }
            }

            repeat {
                var offset = 0
                while offset < pcm16.count, !Task.isCancelled {
                    let end = min(offset + chunkByteCount, pcm16.count)
                    handler(Data(pcm16[offset..<end]))
                    offset = end
                    try? await Task.sleep(nanoseconds: sleepNanoseconds)
                }
            } while repeats && !Task.isCancelled

            if !Task.isCancelled && !repeats {
                completion?()
            }
        }
    }

    func stop() {
        playbackTask?.cancel()
        playbackTask = nil
    }

    static func loadPCM16(from url: URL) throws -> Data {
        let file = try AVAudioFile(forReading: url)
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: file.processingFormat,
            frameCapacity: AVAudioFrameCount(file.length)
        ) else {
            throw AudioCaptureError.cannotReadAudioFile(url)
        }

        try file.read(into: buffer)
        return try PCMConverter.pcm16Data(from: buffer)
    }
}

enum AudioChunkSourceFactory {
    @MainActor
    static func make(
        configuration: LaunchConfiguration,
        diagnostics: DiagnosticLogger = .disabled
    ) -> any AudioChunkSource {
        guard let path = configuration.audioFilePath else {
            return AudioCaptureEngine(
                profile: configuration.audioCaptureProfile,
                diagnostics: diagnostics
            )
        }

        guard let url = configuration.resolvedAudioFileURL() else {
            return MissingAudioFileSource(path: path)
        }

        return FileAudioChunkSource(fileURL: url, repeats: configuration.replayAudioFile)
    }
}

@MainActor
private final class MissingAudioFileSource: AudioChunkSource {
    private let path: String

    var isRunning: Bool {
        false
    }

    init(path: String) {
        self.path = path
    }

    func start(
        handler: @escaping AudioChunkHandler,
        completion: AudioCompletionHandler? = nil,
        failure: AudioFailureHandler? = nil
    ) throws {
        throw AudioCaptureError.audioFileNotFound(path)
    }

    func stop() {
    }
}

#if os(iOS)
private extension AVAudioSession.InterruptionType {
    var diagnosticName: String {
        switch self {
        case .began:
            "began"
        case .ended:
            "ended"
        @unknown default:
            "unknown_\(rawValue)"
        }
    }
}

private extension AVAudioSession.RouteChangeReason {
    var diagnosticName: String {
        switch self {
        case .unknown:
            "unknown"
        case .newDeviceAvailable:
            "new_device_available"
        case .oldDeviceUnavailable:
            "old_device_unavailable"
        case .categoryChange:
            "category_change"
        case .override:
            "override"
        case .wakeFromSleep:
            "wake_from_sleep"
        case .noSuitableRouteForCategory:
            "no_suitable_route_for_category"
        case .routeConfigurationChange:
            "route_configuration_change"
        @unknown default:
            "unknown_\(rawValue)"
        }
    }
}
#endif
