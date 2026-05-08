import Foundation

// MARK: - VocabularyCorrector

/// Corrects likely speech-recognition errors by comparing each word in the
/// transcription against the user's vocabulary using Levenshtein edit distance.
///
/// Correction policy (conservative by design):
/// - A word is only replaced when **both** of the following hold:
///   1. The Levenshtein distance between the candidate and the vocabulary entry
///      is `<= maxEditDistance` (default 2).
///   2. The vocabulary entry's `frequency` exceeds `minimumFrequency` (default 3),
///      ensuring we only trust words the user has confirmed multiple times.
/// - Very short words (length <= `shortWordLengthThreshold`, default 3) are
///   skipped because false positives are too common at that length.
/// - Words that already appear verbatim in the vocabulary (distance == 0) are
///   left untouched — they are already correct.
/// - The engine also checks the `alternatives` list of each vocabulary entry.
///   If an input token exactly matches a known alternative, it is replaced with
///   the canonical form regardless of frequency (the user explicitly taught that
///   pairing).
///
/// The corrector runs **after** punctuation and capitalisation so that it
/// operates on clean tokens and does not accidentally strip trailing punctuation.
public final class VocabularyCorrector: TextProcessingStep {

    public let name = "VocabularyCorrector"

    // MARK: - Configuration

    /// Maximum Levenshtein distance for a correction to be applied.
    /// A value of 2 catches single-character insertions, deletions, or
    /// substitutions, as well as some transpositions.
    public let maxEditDistance: Int

    /// Minimum usage count an entry must have before the engine trusts it enough
    /// to auto-correct.
    public let minimumFrequency: Int

    /// Words with length <= this threshold are never auto-corrected to avoid
    /// false positives on short function words.
    public let shortWordLengthThreshold: Int

    public init(
        maxEditDistance: Int = 2,
        minimumFrequency: Int = 3,
        shortWordLengthThreshold: Int = 3
    ) {
        self.maxEditDistance = maxEditDistance
        self.minimumFrequency = minimumFrequency
        self.shortWordLengthThreshold = shortWordLengthThreshold
    }

    // MARK: - TextProcessingStep

    public func process(_ text: String, context: ProcessingContext) -> String {
        guard !context.userVocabulary.isEmpty else { return text }
        guard !text.isEmpty else { return text }

        // Tokenise, preserving punctuation attached to words so we can
        // re-attach it after correction.
        let tokens = tokenize(text)
        let corrected = tokens.map { correctToken($0, vocabulary: context.userVocabulary) }
        return corrected.joined()
    }

    // MARK: - Tokenisation

    /// Splits the text into an alternating array of word tokens and non-word
    /// separator tokens (spaces, punctuation). This approach preserves the
    /// original structure so the output is a lossless reconstruction.
    private func tokenize(_ text: String) -> [Token] {
        var tokens: [Token] = []
        var currentWord = ""
        var currentSeparator = ""

        func flushWord() {
            if !currentWord.isEmpty {
                tokens.append(Token(value: currentWord, isWord: true))
                currentWord = ""
            }
        }

        func flushSeparator() {
            if !currentSeparator.isEmpty {
                tokens.append(Token(value: currentSeparator, isWord: false))
                currentSeparator = ""
            }
        }

        for char in text {
            if char.isLetter || char.isNumber || char == "'" || char == "-" {
                flushSeparator()
                currentWord.append(char)
            } else {
                flushWord()
                currentSeparator.append(char)
            }
        }
        flushWord()
        flushSeparator()

        return tokens
    }

    // MARK: - Token correction

    private func correctToken(_ token: Token, vocabulary: [String: VocabularyEntry]) -> String {
        guard token.isWord else { return token.value }

        let word = token.value

        // Skip short words.
        guard word.count > shortWordLengthThreshold else { return word }

        // Strip trailing punctuation for comparison purposes.
        let (core, trailingPunctuation) = stripTrailingPunctuation(from: word)

        // Check for an exact match first — no correction needed.
        if vocabulary[core] != nil || vocabulary[core.lowercased()] != nil {
            return word
        }

        // Check the `alternatives` lists of all entries for an exact match.
        if let entry = findAlternativeMatch(for: core, in: vocabulary) {
            return restoreCase(entry.word, reference: core) + trailingPunctuation
        }

        // Find the closest vocabulary entry by Levenshtein distance.
        if let correction = findClosestEntry(for: core, in: vocabulary) {
            return restoreCase(correction, reference: core) + trailingPunctuation
        }

        return word
    }

    // MARK: - Exact alternative lookup

    private func findAlternativeMatch(
        for word: String,
        in vocabulary: [String: VocabularyEntry]
    ) -> VocabularyEntry? {
        let lowerWord = word.lowercased()
        return vocabulary.values.first { entry in
            entry.alternatives.contains(where: { $0.lowercased() == lowerWord })
        }
    }

    // MARK: - Closest-entry search

    private func findClosestEntry(
        for word: String,
        in vocabulary: [String: VocabularyEntry]
    ) -> String? {
        let lowerWord = word.lowercased()
        var bestCandidate: String?
        var bestDistance = Int.max

        for entry in vocabulary.values {
            // Only trust entries that meet the frequency threshold.
            guard entry.frequency >= minimumFrequency else { continue }

            let lowerEntry = entry.word.lowercased()
            let distance = levenshtein(lowerWord, lowerEntry)

            guard distance > 0 else {
                // Exact match (case-insensitive) — no correction needed.
                return nil
            }

            if distance <= maxEditDistance && distance < bestDistance {
                bestDistance = distance
                bestCandidate = entry.word
            }
        }

        return bestCandidate
    }

    // MARK: - Case restoration

    /// Attempts to preserve the capitalisation pattern of the original word
    /// when applying the corrected form.  If the original was all-caps the
    /// correction is uppercased; if the original started with a capital the
    /// correction is title-cased; otherwise it is lowercased.
    private func restoreCase(_ correction: String, reference: String) -> String {
        guard !correction.isEmpty, !reference.isEmpty else { return correction }

        if reference == reference.uppercased() {
            return correction.uppercased()
        } else if let first = reference.first, first.isUppercase {
            return correction.prefix(1).uppercased() + correction.dropFirst().lowercased()
        } else {
            return correction.lowercased()
        }
    }

    // MARK: - Trailing punctuation helper

    /// Splits a token into its alphabetic core and any trailing punctuation
    /// characters.  E.g. `"word,"` → `("word", ",")`.
    private func stripTrailingPunctuation(from word: String) -> (core: String, suffix: String) {
        var core = word
        var suffix = ""
        while let last = core.last, !last.isLetter && !last.isNumber {
            suffix = String(last) + suffix
            core.removeLast()
        }
        return (core, suffix)
    }

    // MARK: - Levenshtein distance

    /// Classic dynamic-programming implementation of the Levenshtein edit distance.
    ///
    /// Returns the minimum number of single-character insertions, deletions, or
    /// substitutions required to transform `source` into `target`.
    ///
    /// Runs in O(m × n) time and O(min(m, n)) space.
    func levenshtein(_ source: String, _ target: String) -> Int {
        let s = Array(source)
        let t = Array(target)
        let m = s.count
        let n = t.count

        // Short-circuit trivial cases.
        if m == 0 { return n }
        if n == 0 { return m }

        // Use two rows instead of the full matrix to save memory.
        var previousRow = Array(0...n)
        var currentRow = [Int](repeating: 0, count: n + 1)

        for i in 1...m {
            currentRow[0] = i
            for j in 1...n {
                let cost = s[i - 1] == t[j - 1] ? 0 : 1
                currentRow[j] = Swift.min(
                    currentRow[j - 1] + 1,          // Insertion
                    previousRow[j] + 1,              // Deletion
                    previousRow[j - 1] + cost        // Substitution
                )
            }
            previousRow = currentRow
        }

        return previousRow[n]
    }
}

// MARK: - Token (private helper)

private struct Token {
    let value: String
    let isWord: Bool
}
