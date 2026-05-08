import Foundation

// MARK: - CapitalizationEngine

/// Applies capitalisation rules to transcription text without altering meaning.
///
/// Rules applied (in priority order):
/// 1. **Sentence start**: the first non-whitespace character after `.`, `!`, `?`,
///    `¡` or `¿` (and at the very beginning of the text) is uppercased.
/// 2. **Standalone "I"**: in English, the pronoun `i` surrounded by word
///    boundaries is uppercased to `I`.
/// 3. **Proper nouns from vocabulary**: words that match a vocabulary entry whose
///    canonical form is title-cased are capitalised wherever they appear.
/// 4. **Acronym preservation**: tokens that appear in vocabulary in all-caps are
///    never lowercased by this engine (they are left as-is or uppercased when a
///    vocabulary entry confirms they are an acronym).
///
/// The engine deliberately does NOT capitalise arbitrary words — it only applies
/// the structural and vocabulary-backed rules above.
public final class CapitalizationEngine: TextProcessingStep {

    public let name = "CapitalizationEngine"

    // MARK: - Characters that signal a sentence boundary

    /// A character after which the next letter should be capitalised.
    private static let sentenceTerminators: Set<Character> = [".", "!", "?"]

    /// Opening punctuation marks that should themselves trigger capitalisation of
    /// the character that follows (e.g. "¡Hola" → the H should be capital).
    private static let openingPunctuation: Set<Character> = ["¡", "¿"]

    // MARK: - TextProcessingStep

    public func process(_ text: String, context: ProcessingContext) -> String {
        guard !text.isEmpty else { return text }

        var result = text

        // Apply rules in order of increasing specificity so that later passes
        // can refine (but never undo) what earlier passes did.
        result = capitalizeSentenceStarts(result)
        if context.isEnglish {
            result = capitalizeStandaloneI(result)
        }
        result = applyVocabularyCapitalization(result, context: context)

        return result
    }

    // MARK: - Rule 1: Sentence-start capitalisation

    private func capitalizeSentenceStarts(_ text: String) -> String {
        var chars = Array(text)
        var capitalizeNext = true   // Always capitalise the very first letter.

        for index in chars.indices {
            let char = chars[index]

            if capitalizeNext {
                if char.isLetter {
                    chars[index] = Character(char.uppercased())
                    capitalizeNext = false
                }
                // If we hit whitespace or punctuation, keep waiting for the next letter.
            }

            // Decide whether the character we just processed triggers a capitalisation
            // of whatever follows it.
            if Self.sentenceTerminators.contains(char) {
                capitalizeNext = true
            } else if Self.openingPunctuation.contains(char) {
                // ¡ and ¿ open exclamations/questions — capitalise what follows.
                capitalizeNext = true
            }
        }

        return String(chars)
    }

    // MARK: - Rule 2: Standalone English "I"

    /// Replaces standalone ` i ` (word boundary on both sides) with ` I `.
    /// Also handles the edge cases `i ` at sentence start and ` i` at end.
    private func capitalizeStandaloneI(_ text: String) -> String {
        // Pattern: word boundary + "i" + word boundary, case-sensitive.
        // We match lowercase "i" only to avoid re-processing already-capitalised tokens.
        guard let regex = try? NSRegularExpression(pattern: #"\bi\b"#, options: []) else {
            return text
        }

        var result = text
        let range = NSRange(result.startIndex..., in: result)

        // We need to replace only the exact character, preserving surrounding text.
        let matches = regex.matches(in: result, range: range)

        // Process in reverse to preserve valid string ranges.
        for match in matches.reversed() {
            guard let swiftRange = Range(match.range, in: result) else { continue }
            let token = result[swiftRange]
            // Extra safety: confirm it really is lowercase "i" and nothing else.
            if token == "i" {
                result.replaceSubrange(swiftRange, with: "I")
            }
        }

        return result
    }

    // MARK: - Rule 3 & 4: Vocabulary-backed capitalisation

    /// Capitalises words that appear in the user vocabulary in a title-cased
    /// or all-caps form.  Acronyms (all-caps vocabulary entries) are uppercased
    /// wherever a case-insensitive match is found in the text.
    private func applyVocabularyCapitalization(
        _ text: String,
        context: ProcessingContext
    ) -> String {
        guard !context.userVocabulary.isEmpty else { return text }

        // Separate acronyms from proper nouns in the vocabulary.
        let acronyms = context.userVocabulary.values
            .filter { isAcronym($0.word) }
            .map { $0.word }

        let properNouns = context.userVocabulary.values
            .filter { isProperNoun($0.word) }
            .map { $0.word }

        var result = text

        // Replace acronym occurrences with their uppercased canonical form.
        for acronym in acronyms {
            result = replaceWordCaseInsensitive(result, word: acronym, replacement: acronym.uppercased())
        }

        // Replace proper noun occurrences with their title-cased canonical form.
        for noun in properNouns {
            result = replaceWordCaseInsensitive(result, word: noun, replacement: noun)
        }

        return result
    }

    // MARK: - Helpers

    /// Returns `true` when a vocabulary word consists entirely of uppercase
    /// letters (and optionally digits/dots), indicating it is an acronym.
    private func isAcronym(_ word: String) -> Bool {
        guard !word.isEmpty else { return false }
        let letters = word.filter { $0.isLetter }
        guard !letters.isEmpty else { return false }
        return letters.allSatisfy { $0.isUppercase }
    }

    /// Returns `true` when a vocabulary word starts with an uppercase letter,
    /// indicating it is a proper noun.
    private func isProperNoun(_ word: String) -> Bool {
        guard let first = word.first else { return false }
        return first.isUppercase && !isAcronym(word)
    }

    /// Replaces whole-word, case-insensitive occurrences of `word` in `text`
    /// with `replacement`, preserving surrounding characters.
    private func replaceWordCaseInsensitive(
        _ text: String,
        word: String,
        replacement: String
    ) -> String {
        let escapedWord = NSRegularExpression.escapedPattern(for: word)
        let pattern = #"\b"# + escapedWord + #"\b"#
        guard let regex = try? NSRegularExpression(
            pattern: pattern,
            options: .caseInsensitive
        ) else { return text }

        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(
            in: text,
            range: range,
            withTemplate: replacement
        )
    }
}
