import SwiftUI
import SwiftData

// MARK: - WhispidikApp

@main
struct WhispidikApp: App {

    // MARK: SwiftData

    /// Shared model container used across the whole app.
    /// The persistent store is placed in the App Group container so that
    /// the keyboard extension can share vocabulary data.
    static let modelContainer: ModelContainer = {
        let schema = Schema([
            PersistedVocabularyEntry.self,
            TranscriptionHistoryEntry.self
        ])

        let groupIdentifier = "group.com.whispidik.app"
        let storeURL: URL

        if let containerURL = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier) {
            storeURL = containerURL.appendingPathComponent("Whispidik.sqlite")
        } else {
            // Fallback to default location during development / simulator.
            storeURL = URL.documentsDirectory.appendingPathComponent("Whispidik.sqlite")
        }

        let config = ModelConfiguration(url: storeURL)

        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Failed to create ModelContainer: \(error)")
        }
    }()

    // MARK: State

    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    // MARK: Body

    var body: some Scene {
        WindowGroup {
            if hasCompletedOnboarding {
                SettingsView()
            } else {
                OnboardingView(onComplete: {
                    hasCompletedOnboarding = true
                })
            }
        }
        .modelContainer(WhispidikApp.modelContainer)
    }
}

// MARK: - PersistedVocabularyEntry (SwiftData model)

/// Persistent vocabulary entry stored in the shared App Group container.
@Model
final class PersistedVocabularyEntry {

    // MARK: Stored properties

    var word: String
    var alternatives: [String]
    var frequency: Int
    var confidence: Double
    var category: String       // "name" | "technical" | "slang" | "custom"
    var createdAt: Date
    var lastUsedAt: Date

    // MARK: Init

    init(
        word: String,
        alternatives: [String] = [],
        frequency: Int = 1,
        confidence: Double = 1.0,
        category: String = "custom",
        createdAt: Date = .now,
        lastUsedAt: Date = .now
    ) {
        self.word = word
        self.alternatives = alternatives
        self.frequency = frequency
        self.confidence = confidence
        self.category = category
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
    }
}

// MARK: - TranscriptionHistoryEntry (SwiftData model)

/// Optional transcription history kept in the host app.
@Model
final class TranscriptionHistoryEntry {
    var text: String
    var language: String
    var confidence: Double
    var duration: TimeInterval
    var createdAt: Date

    init(
        text: String,
        language: String = "es",
        confidence: Double = 0,
        duration: TimeInterval = 0,
        createdAt: Date = .now
    ) {
        self.text = text
        self.language = language
        self.confidence = confidence
        self.duration = duration
        self.createdAt = createdAt
    }
}
