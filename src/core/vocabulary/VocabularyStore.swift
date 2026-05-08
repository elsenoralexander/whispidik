import Foundation
#if canImport(SwiftData)
import SwiftData
#endif

#if canImport(SwiftData)
// MARK: - VocabularyStore

/// Thread-safe, actor-isolated store for persisted vocabulary entries.
///
/// `VocabularyStore` wraps a SwiftData `ModelContext` that is configured to
/// write its database into the App Group shared container, making entries
/// accessible to both the host application and the keyboard extension.
///
/// All mutating operations are `async` and run on the actor's executor, so
/// callers never need to manually synchronise access.
public actor VocabularyStore {

    // MARK: Private state

    private let container: ModelContainer
    private let context: ModelContext

    // MARK: Init

    /// Creates a `VocabularyStore` backed by a persistent SQLite database.
    ///
    /// Pass the URL from `SharedContainerService.vocabularyDatabaseURL()` in
    /// production so both the host app and the keyboard extension share the
    /// same database file via the App Group container.
    ///
    /// - Parameter storeURL: The file URL at which SwiftData should create or
    ///   open the SQLite database.
    /// - Throws: SwiftData errors (schema migration failures, disk errors).
    public init(storeURL: URL) throws {
        let schema = Schema([PersistedVocabularyEntry.self])
        let configuration = ModelConfiguration(schema: schema, url: storeURL)
        let modelContainer = try ModelContainer(for: schema, configurations: [configuration])
        self.container = modelContainer
        self.context = ModelContext(modelContainer)
        self.context.autosaveEnabled = false
    }

    /// Creates a `VocabularyStore` backed by an in-memory (ephemeral) database.
    ///
    /// All data is discarded when the store is deallocated.  Use this for unit
    /// tests and SwiftUI previews.
    ///
    /// - Throws: SwiftData initialisation errors.
    public init(inMemory: Bool) throws {
        precondition(inMemory, "Use init(storeURL:) for a persistent store.")
        let schema = Schema([PersistedVocabularyEntry.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let modelContainer = try ModelContainer(for: schema, configurations: [configuration])
        self.container = modelContainer
        self.context = ModelContext(modelContainer)
        self.context.autosaveEnabled = false
    }

    // MARK: - Create / Update

    /// Inserts a new entry or updates an existing one for the same word.
    ///
    /// If an entry already exists with a matching `word` (stored lowercase),
    /// its `alternatives`, `frequency`, and `confidence` are merged rather than
    /// replaced, and `lastUsedAt` is refreshed.
    ///
    /// - Parameter entry: The entry to persist.
    public func add(_ entry: PersistedVocabularyEntry) throws {
        if let existing = try fetchEntry(for: entry.word) {
            let combined = Set(existing.alternatives).union(entry.alternatives)
            existing.alternatives = Array(combined)
            existing.frequency += entry.frequency
            existing.confidence = min(max(existing.confidence, entry.confidence), 1)
            existing.lastUsedAt = .now
        } else {
            context.insert(entry)
        }
        try context.save()
    }

    /// Persists changes made directly to a managed `PersistedVocabularyEntry` object.
    public func update(_ entry: PersistedVocabularyEntry) throws {
        entry.lastUsedAt = .now
        try context.save()
    }

    // MARK: - Delete

    /// Removes a single entry from the store.
    ///
    /// - Parameter entry: The managed object to delete.
    public func delete(_ entry: PersistedVocabularyEntry) throws {
        context.delete(entry)
        try context.save()
    }

    /// Removes the entry matching `word` (case-insensitive), if present.
    ///
    /// - Parameter word: The canonical word spelling to remove.
    public func delete(word: String) throws {
        guard let entry = try fetchEntry(for: word) else { return }
        context.delete(entry)
        try context.save()
    }

    // MARK: - Fetch

    /// Returns all stored vocabulary entries sorted by descending frequency.
    public func fetchAll() throws -> [PersistedVocabularyEntry] {
        var descriptor = FetchDescriptor<PersistedVocabularyEntry>(
            sortBy: [SortDescriptor(\.frequency, order: .reverse)]
        )
        descriptor.fetchLimit = 5_000
        return try context.fetch(descriptor)
    }

    /// Returns the entry whose `word` matches exactly (case-insensitive),
    /// or `nil` if no such entry exists.
    ///
    /// - Parameter word: The canonical spelling to look up.
    public func fetchEntry(for word: String) throws -> PersistedVocabularyEntry? {
        let lowercased = word.lowercased()
        let predicate = #Predicate<PersistedVocabularyEntry> { $0.word == lowercased }
        var descriptor = FetchDescriptor<PersistedVocabularyEntry>(predicate: predicate)
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    // MARK: - Search

    /// Returns entries whose `word` contains `query` as a substring,
    /// case-insensitively, sorted by descending frequency.
    ///
    /// The search performs an in-memory filter after loading all entries, which
    /// is acceptable given the bounded vocabulary size (at most a few thousand
    /// entries).  For a richer fuzzy match the caller can post-filter the
    /// returned array using edit-distance heuristics.
    ///
    /// - Parameter query: The search string.
    /// - Returns: Matching entries, up to a maximum of 50 results.
    public func search(query: String) throws -> [PersistedVocabularyEntry] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            return try fetchAll()
        }
        let all = try fetchAll()
        let lowQuery = query.lowercased()
        return all
            .filter { entry in
                entry.word.contains(lowQuery)
                    || entry.alternatives.contains { $0.lowercased().contains(lowQuery) }
            }
            .prefix(50)
            .sorted { $0.frequency > $1.frequency }
    }

    // MARK: - Frequency

    /// Increments the `frequency` counter for the entry matching `word` by 1
    /// and updates `lastUsedAt`.  Creates a new entry with `frequency = 1` if
    /// no matching entry exists yet.
    ///
    /// - Parameter word: The canonical spelling of the word to bump.
    public func incrementFrequency(for word: String) throws {
        if let entry = try fetchEntry(for: word) {
            entry.frequency += 1
            entry.lastUsedAt = .now
        } else {
            let newEntry = PersistedVocabularyEntry(
                word: word,
                frequency: 1,
                confidence: 0.3
            )
            context.insert(newEntry)
        }
        try context.save()
    }

    // MARK: - Alternatives lookup

    /// Finds the vocabulary entry for which `word` is listed as an alternative
    /// misrecognition, returning `nil` if no such mapping exists.
    ///
    /// Use this to correct a raw speech-engine output token: if the engine
    /// emits "Seersha" and there is an entry whose `alternatives` contains that
    /// string, you know the intended word is the entry's `word`.
    ///
    /// - Parameter word: The potentially mis-recognised token to look up.
    /// - Returns: The entry that maps this alternative to its canonical form, or `nil`.
    public func getAlternatives(for word: String) throws -> PersistedVocabularyEntry? {
        let all = try fetchAll()
        let lowercased = word.lowercased()
        return all.first { entry in
            entry.alternatives.contains { $0.lowercased() == lowercased }
        }
    }

    // MARK: - Pipeline snapshot

    /// Returns the full vocabulary as a dictionary keyed by canonical word,
    /// with lightweight pipeline-compatible values, ready for injection into
    /// a `ProcessingContext`.
    public func pipelineSnapshot() throws -> [String: VocabularyEntry] {
        let all = try fetchAll()
        return Dictionary(
            uniqueKeysWithValues: all.map { ($0.word, $0.pipelineEntry()) }
        )
    }
}
#endif // canImport(SwiftData)
