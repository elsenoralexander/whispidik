import Foundation

// MARK: - PunctuationEngine

/// Adds punctuation to raw Whisper transcription output without changing meaning.
///
/// The engine applies three categories of transformation:
/// - **Sentence-ending punctuation**: appends `.` when a sentence has none.
/// - **Question detection**: wraps interrogative sentences in `¿...?` (Spanish)
///   or appends `?` (English).
/// - **Exclamation detection**: wraps exclamatory sentences in `¡...!` (Spanish)
///   or appends `!` (English).
/// - **Comma insertion**: inserts `,` before coordinating and adversative
///   conjunctions at natural clause boundaries.
///
/// All rules are conservative — when in doubt the engine leaves the text unchanged.
public final class PunctuationEngine: TextProcessingStep {

    public let name = "PunctuationEngine"

    // MARK: - Rule tables

    /// Spanish interrogative openers (lower-cased, without accent marks for
    /// accent-insensitive matching).
    private static let spanishInterrogativeWords: Set<String> = [
        "qué", "que", "cómo", "como", "cuándo", "cuando",
        "dónde", "donde", "por qué", "por que", "cuál", "cual",
        "cuáles", "cuales", "quién", "quien", "quiénes", "quienes",
        "cuánto", "cuanto", "cuánta", "cuanta", "cuántos", "cuantos",
        "cuántas", "cuantas"
    ]

    /// English interrogative openers (lower-cased).
    private static let englishInterrogativeWords: Set<String> = [
        "who", "what", "where", "when", "why", "how",
        "which", "whose", "whom",
        "is", "are", "was", "were", "will", "would", "can", "could",
        "should", "shall", "may", "might", "do", "does", "did", "have",
        "has", "had"
    ]

    /// Words/phrases that signal an exclamatory sentence.
    private static let exclamationKeywords: [String] = [
        // Spanish
        "wow", "increíble", "increible", "qué bien", "que bien",
        "fantástico", "fantastico", "genial", "excelente", "perfecto",
        "bravo", "viva", "hurra", "ay", "uy", "oye", "oiga",
        "qué horror", "que horror", "qué asco", "que asco",
        "qué bueno", "que bueno", "qué malo", "que malo",
        "qué lástima", "que lastima", "caramba", "dios mío", "dios mio",
        // English
        "amazing", "awesome", "incredible", "unbelievable", "oh no",
        "oh my", "oh wow", "great job", "well done", "congratulations",
        "hooray", "hurray", "yes", "no way", "what a", "how great",
        "how amazing", "holy"
    ]

    /// Conjunctions and adverbs before which a comma should be inserted
    /// when they appear mid-sentence without existing punctuation.
    private static let commaConjunctions: [String] = [
        // Spanish
        "pero", "aunque", "sin embargo", "no obstante", "además",
        "asimismo", "por lo tanto", "por consiguiente", "es decir",
        "o sea", "sin embargo", "a pesar de", "a pesar de que",
        "mientras que", "mientras", "si bien", "ya que", "puesto que",
        "dado que", "por otro lado", "en cambio",
        // English
        "but", "however", "although", "though", "even though",
        "nevertheless", "nonetheless", "yet", "while", "whereas",
        "despite", "in contrast", "on the other hand", "that said",
        "even so", "still", "and yet"
    ]

    // MARK: - TextProcessingStep

    public func process(_ text: String, context: ProcessingContext) -> String {
        // Split on sentence-like boundaries first, so multi-sentence input
        // (common in longer Whisper segments) is handled correctly.
        let sentences = splitIntoSentences(text)
        let processed = sentences.map { processSentence($0, context: context) }
        return processed.joined(separator: " ")
    }

    // MARK: - Private helpers

    /// Splits a raw transcription block into individual sentence candidates.
    /// Whisper sometimes produces multiple sentences as a single string with
    /// no punctuation; we use pause proxies (double spaces, explicit newlines)
    /// and any existing terminal punctuation as split points.
    private func splitIntoSentences(_ text: String) -> [String] {
        // Normalise line endings and collapse triple+ spaces to double.
        var normalised = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        // Replace existing terminal punctuation followed by space as a split
        // marker using a placeholder that survives trimming.
        let splitMarker = "⏎"
        let punctuationPattern = try? NSRegularExpression(
            pattern: #"([.!?¿¡])\s+"#,
            options: []
        )
        normalised = punctuationPattern?.stringByReplacingMatches(
            in: normalised,
            range: NSRange(normalised.startIndex..., in: normalised),
            withTemplate: "$1\(splitMarker)"
        ) ?? normalised

        // Treat double-space as a sentence boundary (Whisper pause heuristic).
        normalised = normalised.replacingOccurrences(of: "  ", with: splitMarker)

        let parts = normalised.components(separatedBy: splitMarker)
        return parts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// Applies all punctuation rules to a single sentence candidate.
    private func processSentence(_ sentence: String, context: ProcessingContext) -> String {
        var result = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { return result }

        // Insert commas before conjunctions.
        result = insertCommas(in: result, context: context)

        // Determine if sentence already ends with terminal punctuation.
        let terminalPunctuation: Set<Character> = [".", "?", "!", "…"]
        let alreadyTerminated = terminalPunctuation.contains(result.last ?? " ")

        if alreadyTerminated {
            return result
        }

        // Detect sentence type and apply the appropriate terminal punctuation.
        if isExclamation(result, context: context) {
            result = applyExclamation(result, context: context)
        } else if isQuestion(result, context: context) {
            result = applyQuestion(result, context: context)
        } else {
            // Default: add period.
            result += "."
        }

        return result
    }

    // MARK: Question detection

    private func isQuestion(_ sentence: String, context: ProcessingContext) -> Bool {
        let lower = sentence.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Already has question marks → treat as question.
        if lower.contains("?") { return true }

        let firstWord = lower.components(separatedBy: .whitespaces).first ?? ""

        if context.isSpanish {
            // Check single-word interrogatives.
            if Self.spanishInterrogativeWords.contains(firstWord) { return true }
            // Check two-word phrases ("por qué", "por que").
            let words = lower.components(separatedBy: .whitespaces)
            if words.count >= 2 {
                let twoWord = "\(words[0]) \(words[1])"
                if Self.spanishInterrogativeWords.contains(twoWord) { return true }
            }
        } else {
            if Self.englishInterrogativeWords.contains(firstWord) { return true }
        }

        return false
    }

    private func applyQuestion(_ sentence: String, context: ProcessingContext) -> String {
        if context.isSpanish {
            // Spanish requires opening ¿ and closing ?.
            // Only add ¿ if the sentence doesn't already start with it.
            let needsOpen = !sentence.hasPrefix("¿")
            return (needsOpen ? "¿" : "") + sentence + "?"
        } else {
            return sentence + "?"
        }
    }

    // MARK: Exclamation detection

    private func isExclamation(_ sentence: String, context: ProcessingContext) -> Bool {
        let lower = sentence.lowercased()
        return Self.exclamationKeywords.contains(where: { lower.hasPrefix($0) || lower == $0 })
    }

    private func applyExclamation(_ sentence: String, context: ProcessingContext) -> String {
        if context.isSpanish {
            let needsOpen = !sentence.hasPrefix("¡")
            return (needsOpen ? "¡" : "") + sentence + "!"
        } else {
            return sentence + "!"
        }
    }

    // MARK: Comma insertion

    /// Inserts a comma before a conjunction when:
    /// 1. The conjunction is not already preceded by punctuation.
    /// 2. There is meaningful text on both sides (i.e. it is mid-sentence).
    private func insertCommas(in text: String, context: ProcessingContext) -> String {
        var result = text

        for conjunction in Self.commaConjunctions {
            // Build pattern: non-punctuation char + space + conjunction + space
            // Use word boundaries and case-insensitive matching.
            let escapedConj = NSRegularExpression.escapedPattern(for: conjunction)
            let pattern = "(?<![,;:.!?])\\s+(\(escapedConj))\\s"
            guard let regex = try? NSRegularExpression(
                pattern: pattern,
                options: .caseInsensitive
            ) else { continue }

            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(
                in: result,
                range: range,
                withTemplate: ", $1 "
            )
        }

        return result
    }
}
