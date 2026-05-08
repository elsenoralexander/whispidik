import Foundation

// MARK: - TranscriptionSegment

/// A time-stamped segment of a transcription result.
public struct TranscriptionSegment: Sendable, Equatable {
    /// The transcribed text for this segment.
    public let text: String

    /// Start time of the segment relative to the beginning of the audio, in seconds.
    public let startTime: TimeInterval

    /// End time of the segment relative to the beginning of the audio, in seconds.
    public let endTime: TimeInterval

    /// Per-segment confidence score in the range [0, 1].
    public let confidence: Double

    public init(
        text: String,
        startTime: TimeInterval,
        endTime: TimeInterval,
        confidence: Double
    ) {
        self.text = text
        self.startTime = startTime
        self.endTime = endTime
        self.confidence = confidence.clamped(to: 0...1)
    }
}

// MARK: - TranscriptionResult

/// The complete result returned after transcribing an audio buffer.
public struct TranscriptionResult: Sendable, Equatable {

    // MARK: Properties

    /// Full concatenated transcript text.
    public let text: String

    /// BCP-47 language tag detected or supplied during transcription (e.g. "es", "en").
    public let language: String?

    /// Ordered list of time-stamped segments that make up the transcript.
    public let segments: [TranscriptionSegment]

    /// Overall confidence score for the transcription in the range [0, 1].
    /// Computed as the mean confidence across all segments when available.
    public let confidence: Double

    /// Total audio duration that was transcribed, in seconds.
    public let duration: TimeInterval

    // MARK: Init

    public init(
        text: String,
        language: String? = nil,
        segments: [TranscriptionSegment] = [],
        confidence: Double,
        duration: TimeInterval
    ) {
        self.text = text
        self.language = language
        self.segments = segments
        self.confidence = confidence.clamped(to: 0...1)
        self.duration = max(0, duration)
    }

    // MARK: Computed helpers

    /// `true` when the transcript is non-empty and confidence exceeds a safe threshold.
    public var isReliable: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && confidence >= 0.6
    }

    /// Returns a result that represents an empty / no-speech outcome.
    public static var empty: TranscriptionResult {
        TranscriptionResult(text: "", segments: [], confidence: 0, duration: 0)
    }
}

// MARK: - CustomStringConvertible

extension TranscriptionResult: CustomStringConvertible {
    public var description: String {
        "TranscriptionResult(text: \"\(text)\", language: \(language ?? "nil"), "
            + "segments: \(segments.count), confidence: \(String(format: "%.2f", confidence)), "
            + "duration: \(String(format: "%.2f", duration))s)"
    }
}

// MARK: - Comparable helper

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
