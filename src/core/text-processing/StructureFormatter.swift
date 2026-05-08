import Foundation

// MARK: - StructureFormatter

/// Adds high-level structure (paragraph breaks, ordered lists) and normalises
/// whitespace in transcription text.
///
/// Transformations applied:
/// - **Voice commands**: explicit "nuevo párrafo" / "new paragraph" tokens are
///   replaced with `\n\n`.
/// - **Long-pause proxy**: Whisper uses sequences of three or more spaces (or
///   ellipsis `…`) to signal long inter-utterance pauses. These are treated as
///   paragraph breaks.
/// - **Numbered lists**: when the text contains sequential number words
///   ("primero … segundo … tercero" or "first … second … third"), each item is
///   placed on its own line with a numeric prefix.
/// - **Whitespace normalisation**: collapses runs of spaces to a single space,
///   strips leading/trailing whitespace from each line, and removes blank lines
///   beyond a single paragraph separator.
public final class StructureFormatter: TextProcessingStep {

    public let name = "StructureFormatter"

    // MARK: - Constants

    /// The paragraph separator inserted for detected breaks.
    private static let paragraphBreak = "\n\n"

    // MARK: - Voice-command triggers

    private static let paragraphCommands: [String] = [
        "nuevo párrafo",
        "nuevo parrafo",
        "nueva línea",
        "nueva linea",
        "new paragraph",
        "new line",
        "line break",
        "paragraph"
    ]

    // MARK: - Ordered-list number words

    /// Pairs of (ordinal word, numeric label). Order matters: detect higher
    /// ordinals first so "undécimo" is not partially matched by "décimo".
    private static let spanishOrdinals: [(word: String, label: String)] = [
        ("décimo primero", "11."), ("décimo segundo", "12."), ("décimo tercero", "13."),
        ("décimo", "10."),
        ("primero", "1."), ("segundo", "2."), ("tercero", "3."),
        ("cuarto", "4."), ("quinto", "5."), ("sexto", "6."),
        ("séptimo", "7."), ("octavo", "8."), ("noveno", "9.")
    ]

    private static let englishOrdinals: [(word: String, label: String)] = [
        ("eleventh", "11."), ("twelfth", "12."), ("thirteenth", "13."),
        ("tenth", "10."),
        ("first", "1."), ("second", "2."), ("third", "3."),
        ("fourth", "4."), ("fifth", "5."), ("sixth", "6."),
        ("seventh", "7."), ("eighth", "8."), ("ninth", "9.")
    ]

    // MARK: - TextProcessingStep

    public func process(_ text: String, context: ProcessingContext) -> String {
        var result = text

        result = applyParagraphCommands(result)
        result = applyLongPauseBreaks(result)
        result = applyListFormatting(result, context: context)
        result = normalizeWhitespace(result)

        return result
    }

    // MARK: - Paragraph from voice commands

    private func applyParagraphCommands(_ text: String) -> String {
        var result = text
        for command in Self.paragraphCommands {
            let escaped = NSRegularExpression.escapedPattern(for: command)
            // Match the command with optional surrounding whitespace / punctuation.
            let pattern = #"\s*"# + escaped + #"\s*"#
            guard let regex = try? NSRegularExpression(
                pattern: pattern,
                options: .caseInsensitive
            ) else { continue }

            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(
                in: result,
                range: range,
                withTemplate: Self.paragraphBreak
            )
        }
        return result
    }

    // MARK: - Long-pause proxy → paragraph break

    /// Treats three or more consecutive spaces, or an ellipsis character, as a
    /// paragraph boundary.  Double-space is left intact because `PunctuationEngine`
    /// uses it as an intra-segment sentence boundary marker.
    private func applyLongPauseBreaks(_ text: String) -> String {
        var result = text

        // Three-or-more spaces → paragraph break.
        if let regex = try? NSRegularExpression(pattern: " {3,}", options: []) {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(
                in: result,
                range: range,
                withTemplate: Self.paragraphBreak
            )
        }

        // Ellipsis at sentence boundary (preceded by a word character) → paragraph break.
        if let regex = try? NSRegularExpression(
            pattern: #"(\w)\s*…\s*"#,
            options: []
        ) {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(
                in: result,
                range: range,
                withTemplate: "$1" + Self.paragraphBreak
            )
        }

        return result
    }

    // MARK: - List formatting

    /// Detects sequences of ordinal words and formats them as a numbered list.
    ///
    /// Detection heuristic: the text must contain at least two sequential ordinals
    /// ("first … second" or "primero … segundo") to be treated as a list.
    /// Single ordinals are common in non-list contexts ("the first thing to know…")
    /// so they are left unchanged.
    private func applyListFormatting(_ text: String, context: ProcessingContext) -> String {
        let ordinals = context.isSpanish ? Self.spanishOrdinals : Self.englishOrdinals

        // Count how many ordinals are present in the text.
        let lowerText = text.lowercased()
        let matchCount = ordinals.filter { lowerText.contains($0.word) }.count

        // Require at least two ordinals to trigger list mode.
        guard matchCount >= 2 else { return text }

        var result = text

        for ordinal in ordinals {
            let escapedWord = NSRegularExpression.escapedPattern(for: ordinal.word)
            // Match the ordinal word (with optional surrounding whitespace/comma/period)
            // and replace with a newline + numeric label.
            let pattern = #"\s*\b"# + escapedWord + #"\b[,.]?\s*"#
            guard let regex = try? NSRegularExpression(
                pattern: pattern,
                options: .caseInsensitive
            ) else { continue }

            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(
                in: result,
                range: range,
                withTemplate: "\n\(ordinal.label) "
            )
        }

        // Remove any leading newline introduced by the first item replacement.
        result = result.trimmingCharacters(in: .newlines)

        return result
    }

    // MARK: - Whitespace normalisation

    private func normalizeWhitespace(_ text: String) -> String {
        var result = text

        // Collapse runs of spaces (but NOT newlines) to a single space,
        // on each individual line.
        let lines = result.components(separatedBy: "\n")
        let trimmedLines = lines.map { line -> String in
            // Collapse internal multiple spaces.
            let parts = line.components(separatedBy: .init(charactersIn: " \t"))
            let filtered = parts.filter { !$0.isEmpty }
            return filtered.joined(separator: " ")
        }
        result = trimmedLines.joined(separator: "\n")

        // Collapse more than two consecutive newlines (more than one blank line)
        // into exactly two newlines.
        if let regex = try? NSRegularExpression(pattern: "\n{3,}", options: []) {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(
                in: result,
                range: range,
                withTemplate: "\n\n"
            )
        }

        // Strip leading/trailing whitespace from the entire string.
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)

        return result
    }
}
