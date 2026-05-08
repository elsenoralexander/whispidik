import Foundation
import AVFoundation

// MARK: - AudioFormatConverterError

public enum AudioFormatConverterError: Error, LocalizedError {
    case unsupportedInputFormat(String)
    case conversionSetupFailed(String)
    case conversionFailed(String)
    case emptyInput

    public var errorDescription: String? {
        switch self {
        case let .unsupportedInputFormat(detail):
            return "Unsupported input audio format: \(detail)"
        case let .conversionSetupFailed(detail):
            return "Audio converter setup failed: \(detail)"
        case let .conversionFailed(detail):
            return "Audio conversion failed: \(detail)"
        case .emptyInput:
            return "Input audio data is empty."
        }
    }
}

// MARK: - AudioFormatConverter

/// Converts arbitrary PCM audio buffers to the 16 kHz / mono / Float32 format
/// required by WhisperKit.
///
/// All methods are static and thread-safe.
public enum AudioFormatConverter {

    // MARK: Constants

    /// Target sample rate expected by WhisperKit / Whisper models.
    public static let whisperSampleRate: Double = 16_000

    /// Target channel count for Whisper inference.
    public static let whisperChannelCount: AVAudioChannelCount = 1

    /// Target sample format.
    public static let whisperSampleFormat: AVAudioCommonFormat = .pcmFormatFloat32

    // MARK: - Public API

    /// Converts raw PCM `Data` from `inputFormat` to the Whisper-compatible format.
    ///
    /// - Parameters:
    ///   - data: Raw interleaved PCM bytes in `inputFormat` layout.
    ///   - inputFormat: The `AVAudioFormat` that describes `data`.
    /// - Returns: `AVAudioPCMBuffer` ready for Whisper inference (16 kHz, mono, Float32).
    /// - Throws: ``AudioFormatConverterError``
    public static func convert(
        data: Data,
        inputFormat: AVAudioFormat
    ) throws -> AVAudioPCMBuffer {
        guard !data.isEmpty else { throw AudioFormatConverterError.emptyInput }

        let sourceBuffer = try pcmBuffer(from: data, format: inputFormat)
        return try convert(buffer: sourceBuffer, to: whisperFormat())
    }

    /// Converts an existing `AVAudioPCMBuffer` to the Whisper-compatible format.
    ///
    /// - Parameters:
    ///   - buffer: Source audio buffer in any PCM format.
    ///   - targetFormat: Desired output format. Defaults to Whisper's required format.
    /// - Returns: Converted `AVAudioPCMBuffer`.
    /// - Throws: ``AudioFormatConverterError``
    public static func convert(
        buffer: AVAudioPCMBuffer,
        to targetFormat: AVAudioFormat? = nil
    ) throws -> AVAudioPCMBuffer {
        let target = try targetFormat ?? whisperFormat()

        // Fast path: already in the correct format
        if buffer.format == target {
            return buffer
        }

        guard let converter = AVAudioConverter(from: buffer.format, to: target) else {
            throw AudioFormatConverterError.conversionSetupFailed(
                "Cannot create AVAudioConverter from \(buffer.format) to \(target)"
            )
        }

        let outputFrameCapacity = AVAudioFrameCount(
            Double(buffer.frameLength)
                * (target.sampleRate / buffer.format.sampleRate)
                * 1.1  // 10% headroom for rate conversion rounding
        )

        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: target,
                                                   frameCapacity: outputFrameCapacity) else {
            throw AudioFormatConverterError.conversionSetupFailed(
                "Cannot allocate output buffer with capacity \(outputFrameCapacity)"
            )
        }

        var inputConsumed = false
        var conversionError: NSError?

        let status = converter.convert(to: outputBuffer, error: &conversionError) { _, outStatus in
            guard !inputConsumed else {
                outStatus.pointee = .noDataNow
                return nil
            }
            inputConsumed = true
            outStatus.pointee = .haveData
            return buffer
        }

        if let error = conversionError {
            throw AudioFormatConverterError.conversionFailed(error.localizedDescription)
        }

        guard status != .error else {
            throw AudioFormatConverterError.conversionFailed("AVAudioConverter returned .error status")
        }

        return outputBuffer
    }

    /// Extracts raw interleaved Float32 samples from a Whisper-compatible buffer as `Data`.
    ///
    /// - Parameter buffer: A mono Float32 buffer at 16 kHz.
    /// - Returns: Raw `Data` containing the Float32 samples (little-endian, interleaved).
    public static func rawFloat32Data(from buffer: AVAudioPCMBuffer) -> Data {
        guard let channelData = buffer.floatChannelData else { return Data() }
        let frameLength = Int(buffer.frameLength)
        let sampleCount = frameLength * Int(buffer.format.channelCount)
        return Data(bytes: channelData[0], count: sampleCount * MemoryLayout<Float>.size)
    }

    /// Convenience: converts raw PCM `Data` in `inputFormat` and returns the
    /// Float32 bytes ready to hand directly to WhisperKit.
    ///
    /// - Parameters:
    ///   - data: Raw PCM bytes.
    ///   - inputFormat: Format descriptor for `data`.
    /// - Returns: `Data` containing 16 kHz / mono / Float32 samples.
    /// - Throws: ``AudioFormatConverterError``
    public static func toWhisperFloat32Data(
        data: Data,
        inputFormat: AVAudioFormat
    ) throws -> Data {
        let converted = try convert(data: data, inputFormat: inputFormat)
        return rawFloat32Data(from: converted)
    }

    // MARK: - Helpers

    /// Creates an `AVAudioFormat` matching Whisper's requirements.
    public static func whisperFormat() throws -> AVAudioFormat {
        guard let format = AVAudioFormat(
            commonFormat: whisperSampleFormat,
            sampleRate: whisperSampleRate,
            channels: whisperChannelCount,
            interleaved: false
        ) else {
            throw AudioFormatConverterError.conversionSetupFailed(
                "Unable to construct Whisper AVAudioFormat"
            )
        }
        return format
    }

    /// Wraps raw `Data` into an `AVAudioPCMBuffer` described by `format`.
    ///
    /// - Parameters:
    ///   - data: Interleaved PCM bytes.
    ///   - format: Format descriptor.
    /// - Returns: A populated `AVAudioPCMBuffer`.
    /// - Throws: ``AudioFormatConverterError``
    public static func pcmBuffer(from data: Data, format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        let bytesPerFrame = format.streamDescription.pointee.mBytesPerFrame
        guard bytesPerFrame > 0 else {
            throw AudioFormatConverterError.unsupportedInputFormat(
                "mBytesPerFrame is 0 — compressed formats are not supported"
            )
        }

        let frameCount = AVAudioFrameCount(data.count) / bytesPerFrame

        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            throw AudioFormatConverterError.conversionSetupFailed(
                "Cannot allocate AVAudioPCMBuffer for \(frameCount) frames"
            )
        }

        buffer.frameLength = frameCount

        data.withUnsafeBytes { rawBytes in
            guard let src = rawBytes.baseAddress else { return }
            let dst = buffer.audioBufferList.pointee.mBuffers.mData
            memcpy(dst, src, data.count)
        }

        return buffer
    }
}
