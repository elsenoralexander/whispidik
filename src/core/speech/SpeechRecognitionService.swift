import Foundation
import AVFoundation
import WhisperKit

// MARK: - SpeechRecognitionError

public enum SpeechRecognitionError: Error, LocalizedError {
    case serviceNotReady(String)
    case transcriptionFailed(String)
    case audioDataInvalid(String)
    case modelNotLoaded

    public var errorDescription: String? {
        switch self {
        case let .serviceNotReady(detail):
            return "Speech recognition service is not ready: \(detail)"
        case let .transcriptionFailed(detail):
            return "Transcription failed: \(detail)"
        case let .audioDataInvalid(detail):
            return "Audio data is invalid: \(detail)"
        case .modelNotLoaded:
            return "WhisperKit model has not been loaded yet."
        }
    }
}

// MARK: - SpeechRecognitionServiceProtocol

/// Contract that all speech recognition backends must satisfy.
public protocol SpeechRecognitionServiceProtocol: Sendable {

    /// Transcribes the supplied raw PCM audio data.
    ///
    /// - Parameter audioData: Raw Float32 samples at 16 kHz, mono (Whisper's required format).
    ///                        You can produce this using ``AudioFormatConverter``.
    /// - Parameter languageHint: Optional BCP-47 language tag (e.g. "es", "en").
    ///                           Pass `nil` to let Whisper detect the language automatically.
    /// - Returns: A structured ``TranscriptionResult``.
    /// - Throws: ``SpeechRecognitionError`` or a WhisperKit-originating error.
    func transcribe(
        audioData: Data,
        languageHint: String?
    ) async throws -> TranscriptionResult
}

// Default argument — keeps callers tidy when they don't need a language hint
public extension SpeechRecognitionServiceProtocol {
    func transcribe(audioData: Data) async throws -> TranscriptionResult {
        try await transcribe(audioData: audioData, languageHint: nil)
    }
}

// MARK: - WhisperKitSpeechService

/// `SpeechRecognitionServiceProtocol` implementation backed by WhisperKit.
///
/// Create an instance and call ``prepare()`` before transcribing. For app-wide
/// usage prefer ``WhisperKitManager/shared`` which wraps this service with
/// lifecycle management and model caching.
public actor WhisperKitSpeechService: SpeechRecognitionServiceProtocol {

    // MARK: - Properties

    private var whisperKit: WhisperKit?
    private let modelName: String

    // MARK: - Init

    /// - Parameter modelName: The WhisperKit model repository identifier,
    ///   e.g. `"openai/whisper-small"`. Defaults to the device-recommended model.
    public init(modelName: String = DeviceCapability.recommendedModelSize.rawValue) {
        self.modelName = modelName
    }

    // MARK: - Setup

    /// Loads the WhisperKit model into memory. Call this once before transcribing.
    ///
    /// - Throws: ``SpeechRecognitionError`` or a WhisperKit error.
    public func prepare() async throws {
        guard whisperKit == nil else { return }

        do {
            let kit = try await WhisperKit(model: modelName)
            self.whisperKit = kit
        } catch {
            throw SpeechRecognitionError.serviceNotReady(
                "WhisperKit init failed for model '\(modelName)': \(error.localizedDescription)"
            )
        }
    }

    // MARK: - SpeechRecognitionServiceProtocol

    public func transcribe(
        audioData: Data,
        languageHint: String? = nil
    ) async throws -> TranscriptionResult {
        guard let kit = whisperKit else {
            throw SpeechRecognitionError.modelNotLoaded
        }

        guard !audioData.isEmpty else {
            throw SpeechRecognitionError.audioDataInvalid("Audio data is empty.")
        }

        // Convert raw Data → [Float] that WhisperKit expects
        let floatSamples: [Float] = audioData.withUnsafeBytes { rawBytes -> [Float] in
            let floatBuffer = rawBytes.bindMemory(to: Float.self)
            return Array(floatBuffer)
        }

        guard !floatSamples.isEmpty else {
            throw SpeechRecognitionError.audioDataInvalid("Could not decode Float32 samples from data.")
        }

        // Build transcription options
        var decodingOptions = DecodingOptions()
        if let lang = languageHint {
            decodingOptions.language = lang
        }
        // Enable timestamps so we can populate segments
        decodingOptions.withoutTimestamps = false

        do {
            // `kit.transcribe(audioArray:decodeOptions:)` returns `[WhisperKit.TranscriptionResult]`.
            // We deliberately avoid annotating the type here — naming `WhisperKit.TranscriptionResult`
            // anywhere in this file causes a compiler error because Swift resolves `WhisperKit` as the
            // class (not the module) when looking up member types.  Type inference handles it correctly.
            let whisperResults = try await kit.transcribe(
                audioArray: floatSamples,
                decodeOptions: decodingOptions
            )

            // ── Guard: no results ──────────────────────────────────────────────────────────
            guard !whisperResults.isEmpty else {
                return .empty
            }

            // ── Full text ──────────────────────────────────────────────────────────────────
            // Split into intermediate lets so the compiler can type-check each step cheaply.
            let rawTexts = whisperResults.map { $0.text }
            let joinedText = rawTexts.joined(separator: " ")
            let fullText = joinedText.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)

            // ── Language ───────────────────────────────────────────────────────────────────
            // WhisperKit 0.18.0: `language` is a non-optional String on TranscriptionResult.
            let detectedLanguage: String? = whisperResults.first?.language

            // ── Segments ───────────────────────────────────────────────────────────────────
            // Step 1: gather all WhisperKit segments (type inferred — avoids naming the type)
            let rawSegments = whisperResults.flatMap { $0.segments }

            // Step 2: map each WhisperKit segment to our domain TranscriptionSegment.
            // Both modules export a type named `TranscriptionSegment`.  We drive disambiguation
            // entirely from the initializer call: `TranscriptionSegment(text:startTime:endTime:confidence:)`
            // matches only our domain type — WhisperKit's initializer uses `id:seek:start:end:text:...`.
            // We then explicitly cast the result array to our domain type to pin the annotation.
            let domainSegments: [TranscriptionSegment] = rawSegments.map { seg -> TranscriptionSegment in
                let segText = seg.text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
                let segConfidence = Double(exp(seg.avgLogprob))
                return TranscriptionSegment(
                    text: segText,
                    startTime: TimeInterval(seg.start),
                    endTime: TimeInterval(seg.end),
                    confidence: segConfidence
                )
            }

            // ── Confidence ─────────────────────────────────────────────────────────────────
            let confidence: Double
            if domainSegments.isEmpty {
                var fallback: [Double] = []
                for r in whisperResults {
                    let logprob = r.segments.first?.avgLogprob ?? 0
                    fallback.append(Double(exp(logprob)))
                }
                confidence = fallback.average ?? 0.5
            } else {
                confidence = domainSegments.map(\.confidence).average ?? 0.5
            }

            let duration = TimeInterval(floatSamples.count) / AudioFormatConverter.whisperSampleRate

            return TranscriptionResult(
                text: fullText,
                language: detectedLanguage,
                segments: domainSegments,
                confidence: confidence,
                duration: duration
            )
        } catch {
            throw SpeechRecognitionError.transcriptionFailed(error.localizedDescription)
        }
    }
}

// MARK: - Collection average helper

private extension Collection where Element == Double {
    var average: Double? {
        guard !isEmpty else { return nil }
        return reduce(0, +) / Double(count)
    }
}

// MARK: - WhisperKit 0.18.0 compatibility note
//
// `TranscriptionResult` is a top-level open class in the WhisperKit module (not nested under
// the `WhisperKit` class).  Annotating any variable as `WhisperKit.TranscriptionResult` fails
// at compile time because Swift resolves the `WhisperKit` prefix as the class type, then looks
// for `TranscriptionResult` as a nested member — which doesn't exist.
//
// Fix: rely on type inference for all WhisperKit-typed variables.  The concrete type is still
// resolved correctly at the call site of `kit.transcribe(audioArray:decodeOptions:)`.
