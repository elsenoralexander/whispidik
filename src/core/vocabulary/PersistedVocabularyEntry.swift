import Foundation
#if canImport(SwiftData)
import SwiftData
#endif

// MARK: - VocabularyCategory

/// Classifies a vocabulary entry by the type of term it represents.
public enum VocabularyCategory: String, Codable, CaseIterable, Sendable {
    /// A person's name, place, or other proper noun.
    case name
    /// A domain-specific technical term or abbreviation.
    case technical
    /// Informal or colloquial language.
    case slang
    /// A term added manually by the user.
    case custom
}

#if canImport(SwiftData)
// MARK: - PersistedVocabularyEntry

/// A persistent SwiftData record of a word the app has learned from the user's speech.
///
/// Each entry tracks how often the word appears, the user's confidence that it
/// is correctly recognised, known mis-recognitions produced by the speech
/// engine, and the category that best describes the term.
///
/// The type is named `PersistedVocabularyEntry` to distinguish it from the
/// lightweight `VocabularyEntry` struct used inside the text-processing
/// pipeline (`TextProcessor.swift`).  Both types model the same concept but
/// at different layers: this class owns the database record, while the struct
/// is a value-type snapshot used during in-memory pipeline runs.
@Model
public final class PersistedVocabularyEntry {

    // MARK: Stored properties

    /// The canonical spelling of the word as the user intends it.
    ///
    /// Stored in lowercase so lookups and comparisons are case-insensitive by
    /// default.
    public var word: String

    /// Common misrecognitions the speech engine produces for this word.
    ///
    /// For example, a user named "Saoirse" might teach the app that
    /// "Seersha" or "Searsha" should be mapped back to the correct spelling.
    public var alternatives: [String]

    /// Number of times this word has been seen in transcribed text.
    public var frequency: Int

    /// How confident the system is that this entry is a genuine user term.
    ///
    /// Value is clamped to `[0, 1]` on assignment via the initialiser and
    /// update helpers; SwiftData does not synthesise property observers on
    /// `@Model` stored properties.
    public var confidence: Double

    /// Raw backing value for ``category``.
    ///
    /// SwiftData cannot store a custom `Codable` enum directly in some
    /// versions of the macro; storing the `rawValue` and surfacing a computed
    /// property is the safest cross-version approach.
    public var categoryRawValue: String

    /// The semantic category of this vocabulary term.
    public var category: VocabularyCategory {
        get { VocabularyCategory(rawValue: categoryRawValue) ?? .custom }
        set { categoryRawValue = newValue.rawValue }
    }

    /// When this entry was first created.
    public var createdAt: Date

    /// When this entry was most recently referenced.
    public var lastUsedAt: Date

    // MARK: Init

    public init(
        word: String,
        alternatives: [String] = [],
        frequency: Int = 1,
        confidence: Double = 0.5,
        category: VocabularyCategory = .custom,
        createdAt: Date = .now,
        lastUsedAt: Date = .now
    ) {
        self.word = word.lowercased()
        self.alternatives = alternatives
        self.frequency = max(0, frequency)
        self.confidence = min(max(confidence, 0), 1)
        self.categoryRawValue = category.rawValue
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
    }

    // MARK: Helpers

    /// Clamps `confidence` to `[0, 1]` and sets `lastUsedAt` to now.
    public func touch(confidenceDelta: Double = 0) {
        confidence = min(max(confidence + confidenceDelta, 0), 1)
        lastUsedAt = .now
    }
}

// MARK: - Pipeline projection

extension PersistedVocabularyEntry {

    /// Returns a lightweight `VocabularyEntry` value suitable for use in the
    /// text-processing pipeline without carrying a SwiftData managed-object
    /// reference into pure-value territory.
    public func pipelineEntry() -> VocabularyEntry {
        VocabularyEntry(
            word: word,
            alternatives: alternatives,
            frequency: frequency,
            confidence: confidence
        )
    }
}

// MARK: - CustomStringConvertible

extension PersistedVocabularyEntry: CustomStringConvertible {
    public var description: String {
        "PersistedVocabularyEntry(word: \"\(word)\", category: \(category.rawValue), "
            + "frequency: \(frequency), confidence: \(String(format: "%.2f", confidence)))"
    }
}
#endif // canImport(SwiftData)
