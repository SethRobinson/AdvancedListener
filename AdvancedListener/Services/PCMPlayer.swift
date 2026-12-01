import AVFAudio
import Foundation

struct PCMPlaybackAnalysis: Equatable {
    let frameCount: Int
    let peak: Float
    let rms: Float
    let activeRMS: Float
    let activeSampleFraction: Float
    let requestedGain: Float
    let normalizationGain: Float

    var effectiveGain: Float {
        requestedGain * normalizationGain
    }

    var diagnosticFields: [String: String] {
        [
            "active_rms": Self.format(activeRMS),
            "active_sample_fraction": Self.format(activeSampleFraction),
            "effective_gain": Self.format(effectiveGain),
            "frames": "\(frameCount)",
            "normalization_gain": Self.format(normalizationGain),
            "peak": Self.format(peak),
            "requested_gain": Self.format(requestedGain),
            "rms": Self.format(rms)
        ]
    }

    private static func format(_ value: Float) -> String {
        String(format: "%.4f", value)
    }
}

struct PCMStreamPlaybackResult: Equatable {
    let pcmData: Data
    let analysis: PCMPlaybackAnalysis
}

// Audio deltas arrive in bursts. Maintain a short reserve, replenishing it in
// silence so that a late packet need not interrupt a word.
struct LivePlayoutClock {
    private(set) var queuedUntil: TimeInterval?
    private(set) var reserve: TimeInterval = 0.32
    private var previousVoiced = false

    mutating func append(at now: TimeInterval, duration: TimeInterval, quiet: Bool)
        -> (paddingFrames: Int, speechGap: TimeInterval) {
        // The dedicated interpreter often sends 400 ms packets; GPT-Live sends 100 ms.
        // Keep two packets in reserve when packetization is coarse.
        reserve = max(reserve, min(0.8, 2 * duration))
        let remaining = (queuedUntil ?? now) - now
        let gap = queuedUntil != nil && (previousVoiced || !quiet) ? max(0, -remaining) : 0
        if gap > 0.015 { reserve = min(1.2, reserve + 0.12) }
        let refill = remaining <= 0 || (quiet && remaining < reserve / 2)
        let padding = refill ? max(0, reserve - max(0, remaining)) : 0
        let frames = Int((padding * 24_000).rounded())
        queuedUntil = max(now, queuedUntil ?? now) + Double(frames) / 24_000 + duration
        previousVoiced = !quiet
        return (frames, gap)
    }
}

@MainActor
final class PCMPlayer {
    private let engine: AVAudioEngine
    private let sharesCaptureEngine: Bool
    private var liveQueuedFrames = 0
    private var liveGeneration = 0
    private var reportedAudibleBuffer = false
    private var liveClock = LivePlayoutClock()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24_000, channels: 1, interleaved: false)!
    private let captureProfile: AudioCaptureProfile
    private var isConfigured = false
    private var playbackContinuation: CheckedContinuation<Void, Never>?
    private var playbackToken: UUID?

    init(captureProfile: AudioCaptureProfile = .voiceChat, captureEngine: AVAudioEngine? = nil) {
        engine = captureEngine ?? AVAudioEngine()
        sharesCaptureEngine = captureEngine != nil
        self.captureProfile = captureProfile
    }

    @discardableResult
    func playPCM16(
        _ data: Data,
        gain: Float = 1.0,
        keepsInputActive: Bool = false
    ) async throws -> PCMPlaybackAnalysis {
        let analysis = Self.playbackAnalysis(forPCM16: data, requestedGain: gain)
        guard !data.isEmpty else { return analysis }
        try Self.configureAudioSessionForPlayback(
            keepsInputActive: keepsInputActive,
            captureProfile: captureProfile
        )
        configureIfNeeded()

        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(analysis.frameCount)),
              let channel = buffer.floatChannelData?[0]
        else {
            return analysis
        }

        buffer.frameLength = AVAudioFrameCount(analysis.frameCount)
        data.withUnsafeBytes { rawBuffer in
            for index in 0..<analysis.frameCount {
                channel[index] = Self.amplifiedFloatSample(
                    from: Self.pcm16Sample(at: index, in: rawBuffer),
                    gain: analysis.effectiveGain
                )
            }
        }

        if !engine.isRunning {
            try engine.start()
        }

        try Task.checkCancellation()
        stop()
        let token = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                playbackToken = token
                playbackContinuation = continuation
                player.scheduleBuffer(
                    buffer,
                    at: nil,
                    options: [],
                    completionCallbackType: .dataPlayedBack
                ) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.completePlaybackIfCurrent(token: token)
                    }
                }
                player.play()
            }
        } onCancel: { [weak self] in
            Task { @MainActor [weak self] in
                self?.stop()
            }
        }
        try Task.checkCancellation()

        return analysis
    }

    @discardableResult
    func playPCM16Stream(
        _ chunks: AsyncThrowingStream<Data, Error>,
        gain: Float = 1.0,
        keepsInputActive: Bool = false,
        onPlaybackStarted: (() -> Void)? = nil
    ) async throws -> PCMStreamPlaybackResult {
        try Self.configureAudioSessionForPlayback(
            keepsInputActive: keepsInputActive,
            captureProfile: captureProfile
        )
        configureIfNeeded()
        if !engine.isRunning {
            try engine.start()
        }

        try Task.checkCancellation()
        stop()

        return try await withTaskCancellationHandler {
            do {
                return try await consumePCM16Stream(
                    chunks,
                    gain: max(gain, 0),
                    onPlaybackStarted: onPlaybackStarted
                )
            } catch {
                stop()
                throw error
            }
        } onCancel: { [weak self] in
            Task { @MainActor [weak self] in
                self?.stop()
            }
        }
    }

    // Live output uses the capture graph so iOS voice processing has a playback reference.
    // File replay has no capture graph and owns its output engine.
    func enqueueLive(_ data: Data, diagnostics: DiagnosticLogger, onFirstPlayed: @escaping @MainActor () -> Void) throws {
        guard !data.isEmpty, data.count.isMultiple(of: 2),
              let buffer = makePCMBuffer(fromPCM16: data, gain: 1) else { return }
        if sharesCaptureEngine && !engine.isRunning { return }
        if !sharesCaptureEngine && !engine.isRunning {
            try Self.configureAudioSessionForPlayback(keepsInputActive: false, captureProfile: captureProfile)
        }
        configureIfNeeded()
        if !engine.isRunning { try engine.start() }
        // Bursts after an interruption must not leave several seconds of stale speech queued.
        let level = PCMConverter.normalizedRMSLevel(fromPCM16: data)
        let quiet = level < 0.012
        if quiet && liveQueuedFrames > 24_000 * 2 { return }
        if liveQueuedFrames > 24_000 * 12 {
            diagnostics.event("live.speech.excess_backlog")
            stop()
        }
        let generation = liveGeneration
        let first = !player.isPlaying
        let timing = liveClock.append(at: ProcessInfo.processInfo.systemUptime,
                                      duration: Double(buffer.frameLength) / format.sampleRate, quiet: quiet)
        if timing.speechGap > 0.015 {
            diagnostics.event("live.speech.underrun", fields: ["gap_ms": "\(Int(timing.speechGap * 1000))"])
        }
        if timing.paddingFrames > 0,
           let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(timing.paddingFrames)) {
            silence.frameLength = silence.frameCapacity
            silence.floatChannelData?[0].update(repeating: 0, count: timing.paddingFrames)
            player.scheduleBuffer(silence)
            // Smooth the transition back from digital silence, only at a new boundary.
            if let samples = buffer.floatChannelData?[0] {
                let ramp = min(96, Int(buffer.frameLength))
                for i in 0..<ramp { samples[i] *= Float(i) / Float(ramp) }
            }
        }
        let reportPlayback = !reportedAudibleBuffer && level > 0.025
        if reportPlayback { reportedAudibleBuffer = true }
        let frames = Int(buffer.frameLength)
        liveQueuedFrames += frames
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.liveGeneration == generation else { return }
                self.liveQueuedFrames -= frames
                if reportPlayback { onFirstPlayed() }
            }
        }
        if first { player.play() }
    }

    func stopLive() {
        stop()
        if !sharesCaptureEngine { engine.stop() }
    }

    func stop() {
        reportedAudibleBuffer = false
        liveClock = LivePlayoutClock()
        liveGeneration += 1
        liveQueuedFrames = 0
        player.stop()
        completePlayback()
    }

    static func audioSessionDiagnosticFields() -> [String: String] {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        return [
            "audio_session_category": session.category.rawValue,
            "audio_session_inputs": session.currentRoute.inputs
                .map { "\($0.portType.rawValue):\($0.portName)" }
                .joined(separator: ","),
            "audio_session_mode": session.mode.rawValue,
            "audio_session_outputs": session.currentRoute.outputs
                .map { "\($0.portType.rawValue):\($0.portName)" }
                .joined(separator: ",")
        ]
        #else
        return [:]
        #endif
    }

    nonisolated static func amplifiedFloatSample(from sample: Int16, gain: Float) -> Float {
        let normalized = Float(sample) / 32_768.0
        return min(max(normalized * max(gain, 0), -1), 1)
    }

    nonisolated static func playbackAnalysis(forPCM16 data: Data, requestedGain: Float = 1.0) -> PCMPlaybackAnalysis {
        let frameCount = data.count / MemoryLayout<Int16>.size
        let sanitizedGain = max(requestedGain, 0)
        guard frameCount > 0 else {
            return PCMPlaybackAnalysis(
                frameCount: 0,
                peak: 0,
                rms: 0,
                activeRMS: 0,
                activeSampleFraction: 0,
                requestedGain: sanitizedGain,
                normalizationGain: 1
            )
        }

        var peak: Float = 0
        var sumSquares = 0.0
        var activeSumSquares = 0.0
        var activeSampleCount = 0

        data.withUnsafeBytes { rawBuffer in
            for index in 0..<frameCount {
                let magnitude = abs(Float(Self.pcm16Sample(at: index, in: rawBuffer)) / 32_768.0)
                peak = max(peak, magnitude)
                sumSquares += Double(magnitude * magnitude)

                if magnitude >= activeSampleThreshold {
                    activeSumSquares += Double(magnitude * magnitude)
                    activeSampleCount += 1
                }
            }
        }

        let rms = Float(sqrt(sumSquares / Double(frameCount)))
        let activeRMS = activeSampleCount > 0
            ? Float(sqrt(activeSumSquares / Double(activeSampleCount)))
            : rms
        let activeSampleFraction = Float(activeSampleCount) / Float(frameCount)
        let normalizationGain = Self.normalizationGain(
            peak: peak,
            activeRMS: activeRMS,
            requestedGain: sanitizedGain
        )

        return PCMPlaybackAnalysis(
            frameCount: frameCount,
            peak: peak,
            rms: rms,
            activeRMS: activeRMS,
            activeSampleFraction: activeSampleFraction,
            requestedGain: sanitizedGain,
            normalizationGain: normalizationGain
        )
    }

    nonisolated static func processedPCM16Data(fromPCM16 data: Data, gain: Float) -> Data {
        let frameCount = data.count / MemoryLayout<Int16>.size
        guard frameCount > 0 else { return Data() }

        var output = Data()
        output.reserveCapacity(frameCount * MemoryLayout<Int16>.size)
        let safeGain = max(gain, 0)

        data.withUnsafeBytes { rawBuffer in
            for index in 0..<frameCount {
                let amplified = Float(Self.pcm16Sample(at: index, in: rawBuffer)) * safeGain
                let clamped = Int16(
                    min(
                        max(Int(amplified.rounded()), Int(Int16.min)),
                        Int(Int16.max)
                    )
                )
                output.appendLittleEndian(clamped)
            }
        }

        return output
    }

    nonisolated static func wavData(
        fromPCM16 pcmData: Data,
        sampleRate: UInt32 = UInt32(PCMConverter.targetSampleRate),
        channelCount: UInt16 = 1
    ) -> Data {
        let bitsPerSample: UInt16 = 16
        let byteRate = sampleRate * UInt32(channelCount) * UInt32(bitsPerSample / 8)
        let blockAlign = channelCount * (bitsPerSample / 8)
        let dataSize = UInt32(pcmData.count)
        let riffSize = UInt32(36) + dataSize

        var wav = Data()
        wav.reserveCapacity(44 + pcmData.count)
        wav.append(Data("RIFF".utf8))
        wav.appendLittleEndian(riffSize)
        wav.append(Data("WAVE".utf8))
        wav.append(Data("fmt ".utf8))
        wav.appendLittleEndian(UInt32(16))
        wav.appendLittleEndian(UInt16(1))
        wav.appendLittleEndian(channelCount)
        wav.appendLittleEndian(sampleRate)
        wav.appendLittleEndian(byteRate)
        wav.appendLittleEndian(blockAlign)
        wav.appendLittleEndian(bitsPerSample)
        wav.append(Data("data".utf8))
        wav.appendLittleEndian(dataSize)
        wav.append(pcmData)
        return wav
    }

    nonisolated private static let targetActiveRMS: Float = 0.18
    nonisolated private static let peakCeiling: Float = 0.98
    nonisolated private static let maxAutomaticGain: Float = 8.0
    nonisolated private static let activeSampleThreshold: Float = 0.01
    nonisolated private static let silenceThreshold: Float = 0.0001

    func configureIfNeeded() {
        guard !isConfigured else { return }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        if !engine.isRunning { engine.prepare() }
        isConfigured = true
    }

    private func consumePCM16Stream(
        _ chunks: AsyncThrowingStream<Data, Error>,
        gain: Float,
        onPlaybackStarted: (() -> Void)?
    ) async throws -> PCMStreamPlaybackResult {
        var completePCM = Data()
        var remainder = Data()
        var pendingChunk: Data?
        var didStartPlayback = false

        for try await incomingChunk in chunks {
            try Task.checkCancellation()
            guard !incomingChunk.isEmpty else { continue }
            remainder.append(incomingChunk)
            let playableByteCount = remainder.count - remainder.count % MemoryLayout<Int16>.size
            guard playableByteCount > 0 else { continue }

            let playableChunk = Data(remainder.prefix(playableByteCount))
            remainder = Data(remainder.dropFirst(playableByteCount))
            completePCM.append(playableChunk)

            if let pendingChunk,
               let buffer = makePCMBuffer(fromPCM16: pendingChunk, gain: gain) {
                player.scheduleBuffer(
                    buffer,
                    at: nil,
                    options: [],
                    completionCallbackType: .dataConsumed
                ) { _ in }
                if !didStartPlayback {
                    player.play()
                    didStartPlayback = true
                    onPlaybackStarted?()
                }
            }
            pendingChunk = playableChunk
        }

        try Task.checkCancellation()
        guard let finalChunk = pendingChunk,
              let finalBuffer = makePCMBuffer(fromPCM16: finalChunk, gain: gain)
        else {
            let emptyAnalysis = Self.playbackAnalysis(forPCM16: Data(), requestedGain: gain)
            return PCMStreamPlaybackResult(pcmData: Data(), analysis: emptyAnalysis)
        }

        let token = UUID()
        await withCheckedContinuation { continuation in
            playbackToken = token
            playbackContinuation = continuation
            player.scheduleBuffer(
                finalBuffer,
                at: nil,
                options: [],
                completionCallbackType: .dataPlayedBack
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.completePlaybackIfCurrent(token: token)
                }
            }
            if !didStartPlayback {
                player.play()
                onPlaybackStarted?()
            }
        }
        try Task.checkCancellation()

        let measured = Self.playbackAnalysis(forPCM16: completePCM, requestedGain: gain)
        let analysis = PCMPlaybackAnalysis(
            frameCount: measured.frameCount,
            peak: measured.peak,
            rms: measured.rms,
            activeRMS: measured.activeRMS,
            activeSampleFraction: measured.activeSampleFraction,
            requestedGain: gain,
            normalizationGain: 1
        )
        return PCMStreamPlaybackResult(pcmData: completePCM, analysis: analysis)
    }

    private func makePCMBuffer(fromPCM16 data: Data, gain: Float) -> AVAudioPCMBuffer? {
        let frameCount = data.count / MemoryLayout<Int16>.size
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)),
              let channel = buffer.floatChannelData?[0]
        else {
            return nil
        }

        buffer.frameLength = AVAudioFrameCount(frameCount)
        data.withUnsafeBytes { rawBuffer in
            for index in 0..<frameCount {
                channel[index] = Self.amplifiedFloatSample(
                    from: Self.pcm16Sample(at: index, in: rawBuffer),
                    gain: gain
                )
            }
        }
        return buffer
    }

    private func completePlaybackIfCurrent(token: UUID) {
        guard playbackToken == token else { return }
        completePlayback()
    }

    private func completePlayback() {
        let continuation = playbackContinuation
        playbackContinuation = nil
        playbackToken = nil
        continuation?.resume()
    }

    nonisolated private static func normalizationGain(peak: Float, activeRMS: Float, requestedGain: Float) -> Float {
        guard peak > silenceThreshold, activeRMS > silenceThreshold, requestedGain > 0 else {
            return 1
        }

        let loudnessGain = targetActiveRMS / (activeRMS * requestedGain)
        let peakLimitedGain = peakCeiling / (peak * requestedGain)
        return max(1, min(loudnessGain, peakLimitedGain, maxAutomaticGain))
    }

    nonisolated private static func pcm16Sample(at index: Int, in rawBuffer: UnsafeRawBufferPointer) -> Int16 {
        let byteIndex = index * MemoryLayout<Int16>.size
        guard byteIndex + 1 < rawBuffer.count else { return 0 }

        let lowerByte = UInt16(rawBuffer[byteIndex])
        let upperByte = UInt16(rawBuffer[byteIndex + 1]) << 8
        return Int16(bitPattern: upperByte | lowerByte)
    }

    private static func configureAudioSessionForPlayback(
        keepsInputActive: Bool,
        captureProfile: AudioCaptureProfile
    ) throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        do {
            if keepsInputActive {
                try session.setCategory(
                    .playAndRecord,
                    mode: captureProfile.sessionMode,
                    options: [.defaultToSpeaker, .allowBluetoothHFP]
                )
            } else {
                try session.setCategory(
                    .playback,
                    mode: .spokenAudio,
                    options: [.allowBluetoothA2DP]
                )
            }
        } catch {
            if keepsInputActive {
                try session.setCategory(
                    .playAndRecord,
                    mode: captureProfile.sessionMode,
                    options: [.defaultToSpeaker]
                )
            } else {
                try session.setCategory(
                    .playback,
                    mode: .default,
                    options: []
                )
            }
        }
        try session.setActive(true)
        #endif
    }
}

private extension Data {
    mutating func appendLittleEndian(_ value: Int16) {
        appendLittleEndian(UInt16(bitPattern: value))
    }

    mutating func appendLittleEndian(_ value: UInt16) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { bytes in
            append(contentsOf: bytes)
        }
    }

    mutating func appendLittleEndian(_ value: UInt32) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { bytes in
            append(contentsOf: bytes)
        }
    }
}
