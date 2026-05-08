import Foundation

// MARK: - ProcessingContext

/// Contextual information passed through the text processing pipeline.
/// Each step may inspect this context to make language-aware decisions.
public struct ProcessingContext {
    /// BCP-47 language tag, e.g. "es", "en", "es-MX". Used to switch between
    /// language-specific rules in each processing step.
    public let language: String

    /// The text that was inserted just before the current transcription segment.
    /// Enables engines to avoid re-capitalizing mid-paragraph or duplicating punctuation.
    public let previousText: String

    /// Words and phrases that the user has added to their personal vocabulary,
    /// keyed by the canonical (correctly-spelled) form.
    ///
    /// Callers build this dictionary from `VocabularyStore.fetchAll()` before
    /// constructing a `ProcessingContext`. Keying by word string allows O(1)
    /// exact-match lookup inside each processing step.
    public let userVocabulary: [String: VocabularyEntry]

    public init(
        language: String = "en",
        previousText: String = "",
        userVocabulary: [String: VocabularyEntry] = [:]
    ) {
        self.language = language
        self.previousText = previousText
        self.userVocabulary = userVocabulary
    }

    /// Returns `true` when the language tag indicates Spanish.
    public var isSpanish: Bool {
        language.lowercased().hasPrefix("es")
    }

    /// Returns `true` when the language tag indicates English.
    public var isEnglish: Bool {
        language.lowercased().hasPrefix("en")
    }
}

// MARK: - TextProcessingStep

/// A single, composable step in the text processing pipeline.
///
/// Each step must be stateless with respect to the text it receives — it reads
/// from `context` for any cross-step shared state and returns a new string.
/// Steps must NEVER change the user's intended meaning; they may only add
/// structure (punctuation, capitalisation, whitespace normalisation) or correct
/// clearly misrecognised words backed by the user vocabulary.
public protocol TextProcessingStep: AnyObject {
    /// A human-readable label used in logging and diagnostics.
    var name: String { get }

    /// Process `text` using the provided context and return the result.
    /// - Parameters:
    ///   - text: Raw or partially-processed transcription text.
    ///   - context: Immutable contextual information for this pipeline run.
    /// - Returns: The text after applying this step's transformations.
    func process(_ text: String, context: ProcessingContext) -> String
}

// MARK: - TextProcessor

/// The main text processing pipeline.
///
/// Steps are applied in order; the output of each step becomes the input of
/// the next. The default pipeline order is:
///
/// 1. `PunctuationEngine`   — adds `.`, `,`, `?`, `!`
/// 2. `CapitalizationEngine` — sentence starts, proper nouns, acronyms
/// 3. `StructureFormatter`  — paragraphs, lists, whitespace
/// 4. `VocabularyCorrector` — user-vocabulary-backed word correction
///
/// Callers can inject a custom set of steps for testing or extension.
public final class TextProcessor {

    // MARK: Properties

    /// Ordered pipeline steps. Earlier steps run before later ones.
    public let steps: [TextProcessingStep]

    // MARK: Init

    /// Initialise with a default pipeline containing all four standard steps.
    public convenience init() {
        self.init(steps: [
            PunctuationEngine(),
            CapitalizationEngine(),
            StructureFormatter(),
            VocabularyCorrector()
        ])
    }

    /// Initialise with a custom sequence of steps.
    /// - Parameter steps: Steps to apply, in the order they should run.
    public init(steps: [TextProcessingStep]) {
        self.steps = steps
    }

    // MARK: Public interface

    /// Run all pipeline steps sequentially and return the formatted text.
    /// - Parameters:
    ///   - text: Raw Whisper transcription output.
    ///   - context: Processing context for the current transcription segment.
    /// - Returns: The fully formatted text ready for insertion into the target
    ///   document.
    public func process(_ text: String, context: ProcessingContext) -> String {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return text
        }

        return steps.reduce(text) { currentText, step in
            let result = step.process(currentText, context: context)
            return result
        }
    }
}
