import AVFAudio
import Foundation

enum SystemSpeechSynthesizerError: LocalizedError {
    case voiceUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .voiceUnavailable(let languageID):
            "No installed system voice is available for \(languageID)."
        }
    }
}

struct SystemSpeechVoiceSelection: Equatable {
    let identifier: String
    let name: String
    let language: String
    let quality: Int
}

@MainActor
final class SystemSpeechSynthesizer: NSObject, @preconcurrency AVSpeechSynthesizerDelegate {
    private var synthesizer: AVSpeechSynthesizer?
    private var currentUtterance: AVSpeechUtterance?
    private var playbackContinuation: CheckedContinuation<Void, Error>?

    override init() {
        super.init()
    }

    func speak(text: String, language: LanguageOption, speed: Double) async throws -> SystemSpeechVoiceSelection {
        stop()
        try Task.checkCancellation()

        guard let voice = Self.bestInstalledVoice(for: language) else {
            throw SystemSpeechSynthesizerError.voiceUnavailable(language.displayName)
        }

        try Self.configureAudioSessionForPlayback()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = Self.utteranceRate(for: speed)
        utterance.volume = 1

        // AVSpeechSynthesizer retains audio-rendering state across utterances. That
        // state becomes stale when live capture switches the shared audio session
        // between playAndRecord and playback. A fresh synthesizer per utterance
        // avoids truncated or garbled playback after the first Speak action.
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = self
        #if os(iOS)
        synthesizer.usesApplicationAudioSession = true
        #endif
        self.synthesizer = synthesizer
        currentUtterance = utterance

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                playbackContinuation = continuation
                synthesizer.speak(utterance)
            }
        } onCancel: { [weak self] in
            Task { @MainActor [weak self] in
                self?.stop()
            }
        }
        try Task.checkCancellation()

        return SystemSpeechVoiceSelection(
            identifier: voice.identifier,
            name: voice.name,
            language: voice.language,
            quality: voice.quality.rawValue
        )
    }

    func stop() {
        let activeSynthesizer = synthesizer
        activeSynthesizer?.delegate = nil
        synthesizer = nil
        currentUtterance = nil
        if activeSynthesizer?.isSpeaking == true || activeSynthesizer?.isPaused == true {
            activeSynthesizer?.stopSpeaking(at: .immediate)
        }
        finishPlayback(with: .failure(CancellationError()))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finishPlaybackIfCurrent(
            synthesizer: synthesizer,
            utterance: utterance,
            result: .success(())
        )
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finishPlaybackIfCurrent(
            synthesizer: synthesizer,
            utterance: utterance,
            result: .failure(CancellationError())
        )
    }

    static func bestInstalledVoice(for language: LanguageOption) -> AVSpeechSynthesisVoice? {
        let preferredLocale = language.speechLocaleIdentifier
        let preferredVoiceID = AVSpeechSynthesisVoice(language: preferredLocale)?.identifier
        let candidates = AVSpeechSynthesisVoice.speechVoices().filter { voice in
            voice.language
                .split(separator: "-", maxSplits: 1)
                .first?
                .lowercased() == language.id.lowercased()
        }

        return candidates.sorted { lhs, rhs in
            if lhs.quality.rawValue != rhs.quality.rawValue {
                return lhs.quality.rawValue > rhs.quality.rawValue
            }

            let lhsExactLocale = lhs.language.caseInsensitiveCompare(preferredLocale) == .orderedSame
            let rhsExactLocale = rhs.language.caseInsensitiveCompare(preferredLocale) == .orderedSame
            if lhsExactLocale != rhsExactLocale {
                return lhsExactLocale
            }

            let lhsIsPreferred = lhs.identifier == preferredVoiceID
            let rhsIsPreferred = rhs.identifier == preferredVoiceID
            if lhsIsPreferred != rhsIsPreferred {
                return lhsIsPreferred
            }

            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }.first ?? AVSpeechSynthesisVoice(language: preferredLocale)
    }

    static func utteranceRate(for speed: Double) -> Float {
        let requestedRate = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
        return min(
            max(requestedRate, AVSpeechUtteranceMinimumSpeechRate),
            AVSpeechUtteranceMaximumSpeechRate
        )
    }

    private func finishPlayback(with result: Result<Void, Error>) {
        let continuation = playbackContinuation
        playbackContinuation = nil
        continuation?.resume(with: result)
    }

    private func finishPlaybackIfCurrent(
        synthesizer completedSynthesizer: AVSpeechSynthesizer,
        utterance completedUtterance: AVSpeechUtterance,
        result: Result<Void, Error>
    ) {
        guard synthesizer === completedSynthesizer,
              currentUtterance === completedUtterance
        else { return }

        completedSynthesizer.delegate = nil
        synthesizer = nil
        currentUtterance = nil
        finishPlayback(with: result)
    }

    private static func configureAudioSessionForPlayback() throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playback,
                mode: .spokenAudio,
                options: [.allowBluetoothA2DP]
            )
        } catch {
            try session.setCategory(.playback, mode: .default, options: [])
        }
        try session.setActive(true)
        #endif
    }
}
