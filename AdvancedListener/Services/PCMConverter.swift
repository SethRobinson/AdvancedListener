@preconcurrency import AVFAudio
import Foundation

enum PCMConverter {
    static let targetSampleRate: Double = 24_000

    static func pcm16Data(from buffer: AVAudioPCMBuffer) throws -> Data {
        guard let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: targetSampleRate,
            channels: 1,
            interleaved: true
        ) else {
            return Data()
        }

        guard let converter = AVAudioConverter(from: buffer.format, to: outputFormat) else {
            return Data()
        }

        let ratio = targetSampleRate / buffer.format.sampleRate
        let outputCapacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: outputCapacity) else {
            return Data()
        }

        let inputProvider = PCMConversionInputProvider(buffer: buffer)
        var conversionError: NSError?
        converter.convert(to: outputBuffer, error: &conversionError) { _, status in
            inputProvider.provideInput(status: status)
        }

        if let conversionError {
            throw conversionError
        }

        let byteCount = Int(outputBuffer.frameLength) * Int(outputFormat.streamDescription.pointee.mBytesPerFrame)
        guard let audioBuffer = outputBuffer.audioBufferList.pointee.mBuffers.mData else {
            return Data()
        }
        return Data(bytes: audioBuffer, count: byteCount)
    }

    static func normalizedRMSLevel(fromPCM16 data: Data) -> Double {
        let sampleCount = data.count / MemoryLayout<Int16>.size
        guard sampleCount > 0 else { return 0 }

        var sumSquares = 0.0
        data.withUnsafeBytes { rawBuffer in
            let samples = rawBuffer.bindMemory(to: Int16.self)
            for index in 0..<sampleCount {
                let normalized = Double(samples[index]) / 32_768.0
                sumSquares += normalized * normalized
            }
        }

        let rms = sqrt(sumSquares / Double(sampleCount))
        return min(max(rms * 4.0, 0), 1)
    }
}

private final class PCMConversionInputProvider: @unchecked Sendable {
    private let buffer: AVAudioPCMBuffer
    private let lock = NSLock()
    private var didProvideInput = false

    init(buffer: AVAudioPCMBuffer) {
        self.buffer = buffer
    }

    func provideInput(status: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
        lock.lock()
        defer { lock.unlock() }

        if didProvideInput {
            status.pointee = .noDataNow
            return nil
        }

        didProvideInput = true
        status.pointee = .haveData
        return buffer
    }
}
