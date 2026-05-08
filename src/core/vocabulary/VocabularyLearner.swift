import Foundation
#if canImport(SwiftData)

// MARK: - VocabularyLearner

/// Automatic learning engine that analyses transcribed text and builds up a
/// personalised vocabulary over time.
///
/// `VocabularyLearner` is actor-isolated so it can be called safely from
/// concurrent contexts (e.g. from a background transcription pipeline).  It
/// delegates persistence to a `VocabularyStore` and relies on a built-in
/// dictionary of common Spanish and English words to avoid promoting everyday
/// vocabulary as user-specific terms.
public actor VocabularyLearner {

    // MARK: Dependencies

    private let store: VocabularyStore

    // MARK: State

    /// A rolling history of manual corrections the user has applied.
    ///
    /// Key: the original speech-engine token (lowercased).
    /// Value: list of replacements the user has typed, most recent last.
    private var correctionHistory: [String: [String]] = [:]

    /// Minimum number of times a correction must be observed before the learner
    /// promotes it into the vocabulary store.
    private let correctionThreshold: Int = 3

    // MARK: Init

    public init(store: VocabularyStore) {
        self.store = store
    }

    // MARK: - Learning from transcription

    /// Analyses `transcription` and promotes any novel vocabulary candidates
    /// (proper nouns, technical terms) into the store.
    ///
    /// The method tokenises the text, skips common words and sentence-initial
    /// tokens, and applies lightweight heuristics to detect candidates worth
    /// learning.
    ///
    /// - Parameter transcription: A complete transcribed utterance.
    public func learn(from transcription: String) async {
        let candidates = extractCandidates(from: transcription)
        for candidate in candidates {
            let category = classify(candidate)
            let entry = PersistedVocabularyEntry(
                word: candidate,
                frequency: 1,
                confidence: 0.4,
                category: category
            )
            try? await store.add(entry)
        }
    }

    // MARK: - Correction recording

    /// Records that the user replaced `original` with `correction` in the
    /// transcription editor.
    ///
    /// When the same correction has been observed at least `correctionThreshold`
    /// times the mapping is persisted: `correction` becomes the canonical word
    /// and `original` is added to its `alternatives` list.
    ///
    /// - Parameters:
    ///   - original: The raw token emitted by the speech engine.
    ///   - correction: The spelling the user typed instead.
    public func recordCorrection(original: String, correction: String) async {
        let key = original.lowercased()
        var history = correctionHistory[key, default: []]
        history.append(correction.lowercased())
        correctionHistory[key] = history

        // Count occurrences of the most frequent correction.
        let counts = history.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        guard
            let (dominantCorrection, count) = counts.max(by: { $0.value < $1.value }),
            count >= correctionThreshold
        else { return }

        // Promote the correction into the store.
        if let existing = try? await store.fetchEntry(for: dominantCorrection) {
            if !existing.alternatives.contains(key) {
                existing.alternatives.append(key)
            }
            existing.frequency += 1
            existing.touch(confidenceDelta: 0.1)
            try? await store.update(existing)
        } else {
            let entry = PersistedVocabularyEntry(
                word: dominantCorrection,
                alternatives: [key],
                frequency: count,
                confidence: 0.6,
                category: .custom
            )
            try? await store.add(entry)
        }

        // Clear the history for this pair once promoted to avoid re-triggering.
        correctionHistory.removeValue(forKey: key)
    }

    // MARK: - Correction suggestion

    /// Returns a suggested correction for `word` based on learned mappings, or
    /// `nil` if no mapping is known.
    ///
    /// First checks whether `word` is a known alternative (i.e. a
    /// mis-recognition) for a canonical entry, then falls back to a
    /// Levenshtein-based fuzzy match against high-confidence entries.
    ///
    /// - Parameter word: A raw token from the speech engine.
    /// - Returns: The canonical spelling to substitute, or `nil`.
    public func suggestCorrection(for word: String) async -> String? {
        // Exact alternative lookup.
        if let entry = try? await store.getAlternatives(for: word) {
            return entry.word
        }

        // Fuzzy fallback: find the closest high-confidence entry.
        guard let all = try? await store.fetchAll() else { return nil }
        let lowWord = word.lowercased()
        let candidates = all.filter { $0.confidence >= 0.6 }

        let best = candidates.min {
            levenshtein(lowWord, $0.word) < levenshtein(lowWord, $1.word)
        }

        guard let best else { return nil }
        let distance = levenshtein(lowWord, best.word)
        // Only suggest if the edit distance is small relative to word length.
        let maxDistance = max(1, best.word.count / 4)
        return distance <= maxDistance ? best.word : nil
    }

    // MARK: - Private helpers

    /// Tokenises `text` and returns words that look like vocabulary candidates.
    private func extractCandidates(from text: String) -> [String] {
        let tokens = tokenise(text)
        guard !tokens.isEmpty else { return [] }

        var candidates: [String] = []

        for (index, token) in tokens.enumerated() {
            // Skip single-character tokens.
            guard token.count >= 2 else { continue }

            // Skip if it appears in the common word list.
            guard !Self.commonWords.contains(token.lowercased()) else { continue }

            // Keep camelCase / acronym tokens regardless of position.
            if isTechnicalTerm(token) {
                candidates.append(token)
                continue
            }

            // Keep capitalised words that are not sentence-initial.
            if index > 0, token.first?.isUppercase == true {
                candidates.append(token)
                continue
            }
        }

        return candidates
    }

    /// Splits a transcription string into word tokens, stripping punctuation.
    private func tokenise(_ text: String) -> [String] {
        text.components(separatedBy: .whitespacesAndNewlines)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }
    }

    /// Returns the semantic category best matching `word`.
    private func classify(_ word: String) -> VocabularyCategory {
        if isTechnicalTerm(word) { return .technical }
        if word.first?.isUppercase == true { return .name }
        return .custom
    }

    /// Heuristically identifies technical terms: camelCase, ALL_CAPS acronyms,
    /// or tokens containing digits mixed with letters.
    private func isTechnicalTerm(_ word: String) -> Bool {
        // Contains digit(s) mixed with letters — e.g. "iPhone14".
        let hasDigit = word.contains(where: \.isNumber)
        let hasLetter = word.contains(where: \.isLetter)
        if hasDigit && hasLetter { return true }

        // ALL_CAPS acronym of two or more letters.
        if word.count >= 2 && word == word.uppercased() && word.allSatisfy(\.isLetter) {
            return true
        }

        // camelCase: at least one interior uppercase letter.
        let interior = word.dropFirst()
        if interior.contains(where: \.isUppercase) { return true }

        return false
    }

    // MARK: - Levenshtein distance

    /// Computes the edit distance between two strings.
    private func levenshtein(_ a: String, _ b: String) -> Int {
        let aChars = Array(a)
        let bChars = Array(b)
        let aLen = aChars.count
        let bLen = bChars.count

        if aLen == 0 { return bLen }
        if bLen == 0 { return aLen }

        var matrix = Array(repeating: Array(repeating: 0, count: bLen + 1), count: aLen + 1)

        for i in 0...aLen { matrix[i][0] = i }
        for j in 0...bLen { matrix[0][j] = j }

        for i in 1...aLen {
            for j in 1...bLen {
                let cost = aChars[i - 1] == bChars[j - 1] ? 0 : 1
                matrix[i][j] = Swift.min(
                    matrix[i - 1][j] + 1,
                    matrix[i][j - 1] + 1,
                    matrix[i - 1][j - 1] + cost
                )
            }
        }

        return matrix[aLen][bLen]
    }

    // MARK: - Common word dictionary

    /// A curated set of common English and Spanish words that should not be
    /// promoted to personalised vocabulary entries.
    ///
    /// The list is intentionally conservative: better to miss a common word
    /// than to suppress a legitimate user-specific term.
    private static let commonWords: Set<String> = [
        // English — articles, pronouns, prepositions, conjunctions, auxiliaries
        "a", "an", "the", "and", "but", "or", "nor", "for", "so", "yet",
        "i", "me", "my", "myself", "we", "our", "ours", "ourselves",
        "you", "your", "yours", "yourself", "yourselves",
        "he", "him", "his", "himself", "she", "her", "hers", "herself",
        "it", "its", "itself", "they", "them", "their", "theirs", "themselves",
        "what", "which", "who", "whom", "this", "that", "these", "those",
        "am", "is", "are", "was", "were", "be", "been", "being",
        "have", "has", "had", "do", "does", "did", "will", "would",
        "should", "could", "may", "might", "must", "shall", "can",
        "to", "of", "in", "on", "at", "by", "from", "up", "about",
        "into", "through", "during", "before", "after", "above", "below",
        "between", "out", "off", "over", "under", "again", "then",
        "here", "there", "when", "where", "why", "how", "all", "both",
        "each", "few", "more", "most", "other", "some", "such",
        "no", "not", "only", "own", "same", "than", "too", "very",
        "just", "because", "as", "with", "if", "while", "although",
        "though", "even", "also", "yes", "ok", "okay",
        // Common English verbs
        "get", "go", "come", "say", "see", "know", "think", "look",
        "want", "give", "use", "find", "tell", "ask", "seem", "feel",
        "try", "leave", "call", "keep", "let", "begin", "show", "hear",
        "play", "run", "move", "work", "open", "stand", "start", "turn",
        // Spanish — articles, pronouns, prepositions, conjunctions, auxiliaries
        "el", "la", "los", "las", "un", "una", "unos", "unas",
        "de", "del", "al", "en", "con", "por", "para", "sin",
        "sobre", "entre", "hasta", "desde", "hacia", "según",
        "yo", "tú", "él", "ella", "nosotros", "vosotros", "ellos", "ellas",
        "me", "te", "se", "nos", "os", "le", "les", "lo", "li",
        "mi", "tu", "su", "nuestro", "vuestro",
        "este", "esta", "estos", "estas", "ese", "esa", "esos", "esas",
        "aquel", "aquella", "aquellos", "aquellas",
        "que", "quien", "donde", "cuando", "como", "cual", "cuales",
        "y", "e", "o", "u", "ni", "pero", "sino", "aunque", "porque",
        "si", "ya", "no", "también", "tampoco", "más", "menos",
        "muy", "mucho", "poco", "todo", "todos", "nada", "algo",
        "ser", "estar", "haber", "tener", "hacer", "ir", "venir",
        "poder", "querer", "saber", "ver", "dar", "decir", "poner",
        "llevar", "pasar", "seguir", "encontrar", "llamar", "volver",
        "sí", "ok", "bueno", "bien", "aquí", "allí", "ahí",
    ]
}
#endif // canImport(SwiftData)
