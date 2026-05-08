import Foundation

// MARK: - AudioState

/// Represents the lifecycle of an audio recording and transcription session.
public enum AudioState: Sendable {

    /// No active recording or processing. Initial state.
    case idle

    /// Microphone is active and capturing audio.
    ///
    /// - Parameter level: Instantaneous RMS amplitude in the range [0, 1].
    ///   Suitable for driving a waveform visualisation.
    case recording(level: Float)

    /// Audio has been captured and is being processed by the speech recognition engine.
    case processing

    /// Transcription finished successfully.
    ///
    /// - Parameter result: The structured transcription result.
    case completed(TranscriptionResult)

    /// An error occurred at any stage of the pipeline.
    ///
    /// - Parameter error: The underlying error that caused the failure.
    case error(Error)
}

// MARK: - Equatable

extension AudioState: Equatable {
    public static func == (lhs: AudioState, rhs: AudioState) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle):
            return true
        case let (.recording(l), .recording(r)):
            return l == r
        case (.processing, .processing):
            return true
        case let (.completed(l), .completed(r)):
            return l == r
        case (.error, .error):
            // Two errors with distinct underlying types are considered equal
            // by state name only; use `underlyingError` for detailed comparison.
            return true
        default:
            return false
        }
    }
}

// MARK: - Computed helpers

public extension AudioState {

    /// `true` while the microphone is active.
    var isRecording: Bool {
        if case .recording = self { return true }
        return false
    }

    /// `true` while the speech engine is busy.
    var isProcessing: Bool {
        if case .processing = self { return true }
        return false
    }

    /// `true` when there is a terminal result (completed or error).
    var isTerminal: Bool {
        switch self {
        case .completed, .error: return true
        default: return false
        }
    }

    /// The transcription result, if available.
    var transcriptionResult: TranscriptionResult? {
        if case let .completed(result) = self { return result }
        return nil
    }

    /// The underlying error, if any.
    var underlyingError: Error? {
        if case let .error(err) = self { return err }
        return nil
    }

    /// Current RMS audio level while recording; `nil` otherwise.
    var audioLevel: Float? {
        if case let .recording(level) = self { return level }
        return nil
    }
}

// MARK: - CustomStringConvertible

extension AudioState: CustomStringConvertible {
    public var description: String {
        switch self {
        case .idle:
            return "AudioState.idle"
        case let .recording(level):
            return "AudioState.recording(level: \(String(format: "%.3f", level)))"
        case .processing:
            return "AudioState.processing"
        case let .completed(result):
            return "AudioState.completed(\(result))"
        case let .error(err):
            return "AudioState.error(\(err.localizedDescription))"
        }
    }
}
