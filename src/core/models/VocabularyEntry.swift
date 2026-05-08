import Foundation

// MARK: - VocabularyEntry

/// Lightweight value-type snapshot of a vocabulary entry used inside the
/// text-processing pipeline.
///
/// This struct mirrors the stored properties of `PersistedVocabularyEntry`
/// but carries no SwiftData managed-object overhead, making it safe to pass
/// through pure-value processing steps.
public struct VocabularyEntry: Sendable, Equatable {

    /// The canonical spelling of the word.
    public let word: String

    /// Known misrecognitions that should map to ``word``.
    public let alternatives: [String]

    /// Number of times this word has been seen.
    public let frequency: Int

    /// Recognition confidence in [0, 1].
    public let confidence: Double

    public init(
        word: String,
        alternatives: [String] = [],
        frequency: Int = 1,
        confidence: Double = 0.5
    ) {
        self.word = word
        self.alternatives = alternatives
        self.frequency = frequency
        self.confidence = confidence
    }
}
