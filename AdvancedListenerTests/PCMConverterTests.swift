import AVFAudio
import XCTest
@testable import AdvancedListener

final class PCMConverterTests: XCTestCase {
    func testLivePlayerBridgesPacketJitterAndRebuffersAfterStall() {
        var clock = LivePlayoutClock()
        var dedicated = LivePlayoutClock()
        XCTAssertEqual(dedicated.append(at: 0, duration: 0.4, quiet: true).paddingFrames, 19200)
        let first = clock.append(at: 0, duration: 0.1, quiet: false)
        XCTAssertEqual(first.paddingFrames, 7680)
        let late = clock.append(at: 0.26, duration: 0.1, quiet: false)
        XCTAssertEqual(late.speechGap, 0)
        XCTAssertEqual(late.paddingFrames, 0)
        let silence = clock.append(at: 0.48, duration: 0.1, quiet: true)
        XCTAssertGreaterThan(silence.paddingFrames, 0)
        let stalled = clock.append(at: 1.3, duration: 0.1, quiet: false)
        XCTAssertGreaterThan(stalled.speechGap, 0.3)
        XCTAssertGreaterThan(clock.reserve, 0.32)
    }

    func testConvertsFloatBufferToPCM16() throws {
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 1, interleaved: false)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480)!
        buffer.frameLength = 480

        let channel = buffer.floatChannelData![0]
        for index in 0..<Int(buffer.frameLength) {
            channel[index] = sin(Float(index) / 10.0) * 0.25
        }

        let data = try PCMConverter.pcm16Data(from: buffer)
        XCTAssertFalse(data.isEmpty)
        XCTAssertEqual(data.count % MemoryLayout<Int16>.size, 0)
    }

    func testPCMLevelDetectsSilenceAndTone() {
        let silence = Data(repeating: 0, count: 400)
        XCTAssertEqual(PCMConverter.normalizedRMSLevel(fromPCM16: silence), 0)

        var samples = [Int16](repeating: 0, count: 200)
        for index in samples.indices {
            samples[index] = index.isMultiple(of: 2) ? 8_000 : -8_000
        }
        let tone = samples.withUnsafeBytes { Data($0) }
        XCTAssertGreaterThan(PCMConverter.normalizedRMSLevel(fromPCM16: tone), 0.5)
    }

    func testPCMPlayerAppliesGainWithClamping() {
        let quiet = PCMPlayer.amplifiedFloatSample(from: 4_000, gain: 3)
        XCTAssertGreaterThan(quiet, 0.35)

        let clipped = PCMPlayer.amplifiedFloatSample(from: Int16.max, gain: 5)
        XCTAssertEqual(clipped, 1)

        let negativeClipped = PCMPlayer.amplifiedFloatSample(from: Int16.min, gain: 5)
        XCTAssertEqual(negativeClipped, -1)
    }

    func testPCMPlayerAnalysisBoostsQuietSpeech() {
        var samples = [Int16](repeating: 0, count: 800)
        for index in samples.indices {
            samples[index] = index.isMultiple(of: 2) ? 600 : -600
        }

        let data = samples.withUnsafeBytes { Data($0) }
        let analysis = PCMPlayer.playbackAnalysis(forPCM16: data, requestedGain: 1)

        XCTAssertEqual(analysis.frameCount, samples.count)
        XCTAssertGreaterThan(analysis.normalizationGain, 7)
        XCTAssertGreaterThan(analysis.effectiveGain, 7)
        XCTAssertGreaterThan(analysis.peak, 0)
        XCTAssertGreaterThan(analysis.activeRMS, 0)
    }

    func testPCMPlayerAnalysisKeepsAlreadyLoudRequestedGain() {
        var samples = [Int16](repeating: 0, count: 800)
        for index in samples.indices {
            samples[index] = index.isMultiple(of: 2) ? 12_000 : -12_000
        }

        let data = samples.withUnsafeBytes { Data($0) }
        let analysis = PCMPlayer.playbackAnalysis(forPCM16: data, requestedGain: 3)

        XCTAssertEqual(analysis.normalizationGain, 1)
        XCTAssertEqual(analysis.effectiveGain, 3)
    }

    func testPCMPlayerWritesWAVHeader() {
        let samples: [Int16] = [1_000, -1_000]
        let data = samples.withUnsafeBytes { Data($0) }
        let boosted = PCMPlayer.processedPCM16Data(fromPCM16: data, gain: 2)
        let boostedSamples = boosted.withUnsafeBytes { rawBuffer in
            Array(rawBuffer.bindMemory(to: Int16.self))
        }

        XCTAssertEqual(boostedSamples, [2_000, -2_000])

        let wav = PCMPlayer.wavData(fromPCM16: boosted)
        XCTAssertEqual(String(data: wav.prefix(4), encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: wav.dropFirst(8).prefix(4), encoding: .ascii), "WAVE")
        XCTAssertEqual(String(data: wav.dropFirst(36).prefix(4), encoding: .ascii), "data")
        XCTAssertEqual(wav.count, 44 + boosted.count)
    }

    @MainActor
    func testFileAudioChunkSourceEmitsPCMChunks() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("advanced-listener-\(UUID().uuidString)")
            .appendingPathExtension("wav")
        defer {
            try? FileManager.default.removeItem(at: url)
        }

        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 1, interleaved: false)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_800)!
        buffer.frameLength = 4_800

        let channel = buffer.floatChannelData![0]
        for index in 0..<Int(buffer.frameLength) {
            channel[index] = sin(Float(index) / 12.0) * 0.2
        }

        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            try file.write(from: buffer)
        }

        let chunkExpectation = expectation(description: "File audio emits a chunk")
        chunkExpectation.assertForOverFulfill = false
        let completionExpectation = expectation(description: "File audio completes")
        let source = FileAudioChunkSource(fileURL: url, chunkDuration: 0.02)
        try source.start(
            handler: { data in
                if !data.isEmpty {
                    chunkExpectation.fulfill()
                }
            },
            completion: {
                completionExpectation.fulfill()
            }
        )

        await fulfillment(of: [chunkExpectation, completionExpectation], timeout: 1.0)
        source.stop()
    }
}
