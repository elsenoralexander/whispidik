import Foundation
import Observation

// MARK: - ModelSize

/// The size variant of the WhisperKit transcription model to load.
///
/// Smaller models load faster and consume less memory; larger models produce
/// higher-quality transcriptions at the cost of additional latency and RAM.
public enum ModelSize: String, CaseIterable, Codable, Sendable {
    /// ~39 MB — fastest inference, lowest accuracy. Good for constrained devices.
    case tiny
    /// ~244 MB — a balanced trade-off between speed and accuracy.
    case small
    /// ~1.5 GB — highest accuracy; recommended when latency is not critical.
    case large
}

// MARK: - AppSettings

/// Observable container for all user-facing application preferences.
///
/// Settings are persisted to the shared App Group `UserDefaults` suite so that
/// both the host application and the keyboard extension always read the same
/// values.  Changes propagate automatically to any `@Observable`-compatible
/// SwiftUI views that reference this object.
@Observable
public final class AppSettings {

    // MARK: UserDefaults keys

    private enum Keys {
        static let selectedLanguage   = "settings.selectedLanguage"
        static let modelSize          = "settings.modelSize"
        static let autoLearnVocab     = "settings.autoLearnVocabulary"
        static let hapticFeedback     = "settings.hapticFeedback"
        static let showPartialResults = "settings.showPartialResults"
        static let formatPunctuation  = "settings.formatPunctuation"
    }

    // MARK: Backing store

    private let defaults: UserDefaults

    // MARK: Persisted properties

    /// BCP-47 language tag used for transcription (e.g. `"es"`, `"en"`).
    ///
    /// Defaults to the device's preferred language when available; falls back
    /// to `"en"`.
    public var selectedLanguage: String {
        didSet {
            defaults.set(selectedLanguage, forKey: Keys.selectedLanguage)
        }
    }

    /// The WhisperKit model variant to load at startup.
    ///
    /// Defaults to `.small` to balance speed and accuracy out of the box.
    public var modelSize: ModelSize {
        didSet {
            defaults.set(modelSize.rawValue, forKey: Keys.modelSize)
        }
    }

    /// When `true` the app automatically analyses transcriptions and promotes
    /// new vocabulary candidates into the `VocabularyStore`.
    ///
    /// Defaults to `true`; users who want full manual control can disable this.
    public var autoLearnVocabulary: Bool {
        didSet {
            defaults.set(autoLearnVocabulary, forKey: Keys.autoLearnVocab)
        }
    }

    /// When `true` the keyboard extension delivers haptic feedback on key press
    /// and on successful transcription.
    ///
    /// Defaults to `true`.
    public var hapticFeedback: Bool {
        didSet {
            defaults.set(hapticFeedback, forKey: Keys.hapticFeedback)
        }
    }

    /// When `true` the transcription view renders partial (streaming) results
    /// as the speech engine processes audio, rather than waiting for the final
    /// result.
    ///
    /// Defaults to `true` for a responsive feel.
    public var showPartialResults: Bool {
        didSet {
            defaults.set(showPartialResults, forKey: Keys.showPartialResults)
        }
    }

    /// When `true` the post-processing pipeline inserts punctuation marks and
    /// capitalises sentences automatically.
    ///
    /// Defaults to `true`.
    public var formatPunctuation: Bool {
        didSet {
            defaults.set(formatPunctuation, forKey: Keys.formatPunctuation)
        }
    }

    // MARK: Init

    /// Creates an `AppSettings` instance backed by `defaults`.
    ///
    /// In production, pass the `UserDefaults` suite from the shared App Group
    /// container (e.g. `SharedContainerService.sharedDefaults`) so that both
    /// the host app and the keyboard extension share the same preferences.
    /// Pass a temporary in-memory suite in unit tests.
    ///
    /// - Parameter defaults: The `UserDefaults` suite to use for persistence.
    ///   Defaults to `UserDefaults.standard` so the type can be instantiated
    ///   without depending on `SharedContainerService` from within the core
    ///   module; callers should override this with the App Group suite.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        // Resolve initial language: stored value → device preference → "en".
        let storedLanguage = defaults.string(forKey: Keys.selectedLanguage)
        let deviceLanguage = Locale.preferredLanguages.first.flatMap {
            Locale(identifier: $0).language.languageCode?.identifier
        }
        self.selectedLanguage = storedLanguage ?? deviceLanguage ?? "en"

        // Model size.
        if let rawSize = defaults.string(forKey: Keys.modelSize),
           let size = ModelSize(rawValue: rawSize) {
            self.modelSize = size
        } else {
            self.modelSize = .small
        }

        // Boolean settings — use `object(forKey:)` to distinguish "not set"
        // from an explicit `false` so that we can apply defaults on first run.
        self.autoLearnVocabulary = defaults.object(forKey: Keys.autoLearnVocab)
            .flatMap { $0 as? Bool } ?? true

        self.hapticFeedback = defaults.object(forKey: Keys.hapticFeedback)
            .flatMap { $0 as? Bool } ?? true

        self.showPartialResults = defaults.object(forKey: Keys.showPartialResults)
            .flatMap { $0 as? Bool } ?? true

        self.formatPunctuation = defaults.object(forKey: Keys.formatPunctuation)
            .flatMap { $0 as? Bool } ?? true
    }

    // MARK: Reset

    /// Resets all settings to their default values and removes the persisted
    /// entries from `UserDefaults`.
    public func resetToDefaults() {
        [
            Keys.selectedLanguage,
            Keys.modelSize,
            Keys.autoLearnVocab,
            Keys.hapticFeedback,
            Keys.showPartialResults,
            Keys.formatPunctuation,
        ].forEach { defaults.removeObject(forKey: $0) }

        let deviceLanguage = Locale.preferredLanguages.first.flatMap {
            Locale(identifier: $0).language.languageCode?.identifier
        }
        selectedLanguage    = deviceLanguage ?? "en"
        modelSize           = .small
        autoLearnVocabulary = true
        hapticFeedback      = true
        showPartialResults  = true
        formatPunctuation   = true
    }
}
