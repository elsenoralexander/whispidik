import Foundation
import WhisperKit

// NOTE: WhisperKitManager lives in the WhispidikCore module (src/core).
// SharedContainerService lives in src/services and is compiled into the app/extension
// targets separately. We duplicate only the constant we need here so the SPM target
// (which covers src/core only) stays self-contained. The Xcode build will resolve
// the full SharedContainerService; in SPM tests we rely on the inline constant.
public let kAppGroupIdentifier = "group.com.whispidik.shared"
private let kWhisperKitModelsSubpath = "WhisperKitModels"

// MARK: - WhisperKitManagerStatus

/// Lifecycle status broadcast by ``WhisperKitManager``.
public enum WhisperKitManagerStatus: Sendable, Equatable {

    /// No model has been requested yet.
    case idle

    /// Model files are being fetched from the network / cache.
    ///
    /// - Parameter progress: Download completion fraction in [0, 1].
    case downloading(progress: Double)

    /// Model is being loaded from disk into memory.
    case loading

    /// Model is loaded and ``WhisperKitManager/transcribe(audioData:languageHint:)`` can be called.
    case ready

    /// An unrecoverable error occurred.
    ///
    /// - Parameter message: Human-readable description.
    case error(message: String)

    // MARK: Equatable

    public static func == (lhs: WhisperKitManagerStatus, rhs: WhisperKitManagerStatus) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle), (.loading, .loading), (.ready, .ready):
            return true
        case let (.downloading(l), .downloading(r)):
            return l == r
        case let (.error(l), .error(r)):
            return l == r
        default:
            return false
        }
    }
}

// MARK: - WhisperKitManagerDelegate

/// Optional delegate for status updates (useful in UIKit contexts; prefer `statusStream` in SwiftUI).
public protocol WhisperKitManagerDelegate: AnyObject, Sendable {
    func whisperKitManager(_ manager: WhisperKitManager, didChangeStatus status: WhisperKitManagerStatus)
}

// MARK: - WhisperKitManager

/// Singleton that manages the WhisperKit model lifecycle.
///
/// Responsibilities:
/// - Selects the appropriate model for the current device via ``DeviceCapability``.
/// - Downloads and caches model files in the shared App Group container.
/// - Provides lazy initialisation — the model is not loaded until first needed.
/// - Broadcasts status changes through ``statusStream`` (AsyncStream) and an optional delegate.
///
/// Usage:
/// ```swift
/// // Observe status changes in SwiftUI
/// for await status in WhisperKitManager.shared.statusStream {
///     updateUI(status)
/// }
///
/// // Request transcription (loads model lazily on first call)
/// let result = try await WhisperKitManager.shared.transcribe(audioData: pcmData)
/// ```
public final class WhisperKitManager: @unchecked Sendable {

    // MARK: - Singleton

    public static let shared = WhisperKitManager()

    // MARK: - Public properties

    /// Weak delegate for status callbacks.
    public weak var delegate: WhisperKitManagerDelegate?

    /// Current status — read from any thread.
    public private(set) var status: WhisperKitManagerStatus = .idle {
        didSet {
            statusContinuation?.yield(status)
            delegate?.whisperKitManager(self, didChangeStatus: status)
        }
    }

    /// AsyncStream that emits every status change.
    public lazy var statusStream: AsyncStream<WhisperKitManagerStatus> = {
        AsyncStream { [weak self] continuation in
            self?.statusContinuation = continuation
        }
    }()

    // MARK: - Private properties

    private var statusContinuation: AsyncStream<WhisperKitManagerStatus>.Continuation?

    /// The underlying speech service. Lazily populated on first use.
    private var speechService: WhisperKitSpeechService?

    /// Serialises model initialisation to prevent concurrent download/load races.
    private let initLock = NSLock()
    private var initTask: Task<WhisperKitSpeechService, Error>?

    /// The App Group container URL used for model caching, if configured.
    private let appGroupIdentifier: String?

    // MARK: - Init

    /// Use ``shared`` in production. The `appGroupIdentifier` is exposed for testing.
    ///
    /// - Parameter appGroupIdentifier: App Group ID used for shared model caching between
    ///   the host app and the keyboard extension. Defaults to `"group.com.whispidik.shared"`.
    ///   Pass `nil` to fall back to WhisperKit's default cache location.
    public init(appGroupIdentifier: String? = kAppGroupIdentifier) {
        self.appGroupIdentifier = appGroupIdentifier
    }

    // MARK: - Public API

    /// Returns `true` when the model is loaded and ready to transcribe.
    public var isReady: Bool { status == .ready }

    /// Loads the WhisperKit model if not already loaded.
    ///
    /// Safe to call multiple times — subsequent calls return immediately if already ready.
    ///
    /// - Throws: ``SpeechRecognitionError`` or a WhisperKit error if loading fails.
    public func prepareIfNeeded() async throws {
        _ = try await loadServiceIfNeeded()
    }

    /// Transcribes the supplied PCM audio data.
    ///
    /// Lazily loads the model on the first call.
    ///
    /// - Parameters:
    ///   - audioData: Raw Float32 samples at 16 kHz, mono.
    ///   - languageHint: BCP-47 language tag (e.g. "es", "en"), or `nil` for auto-detect.
    /// - Returns: Structured ``TranscriptionResult``.
    /// - Throws: ``SpeechRecognitionError`` or a WhisperKit error.
    public func transcribe(
        audioData: Data,
        languageHint: String? = nil
    ) async throws -> TranscriptionResult {
        let service = try await loadServiceIfNeeded()
        return try await service.transcribe(audioData: audioData, languageHint: languageHint)
    }

    /// Unloads the model from memory to free resources.
    ///
    /// The next call to ``transcribe(audioData:languageHint:)`` will reload it.
    public func unload() {
        initLock.lock()
        defer { initLock.unlock() }

        speechService = nil
        initTask = nil
        status = .idle
    }

    // MARK: - Private loading logic

    private func loadServiceIfNeeded() async throws -> WhisperKitSpeechService {
        initLock.lock()
        if let existing = speechService, status == .ready {
            initLock.unlock()
            return existing
        }

        if let pending = initTask {
            initLock.unlock()
            return try await pending.value
        }

        let modelName = selectModelName()

        let task = Task<WhisperKitSpeechService, Error> { [weak self] in
            guard let self else {
                throw SpeechRecognitionError.serviceNotReady("Manager was deallocated.")
            }
            return try await self.doLoad(modelName: modelName)
        }

        initTask = task
        initLock.unlock()

        do {
            let service = try await task.value
            initLock.lock()
            speechService = service
            initTask = nil
            initLock.unlock()
            return service
        } catch {
            initLock.lock()
            initTask = nil
            initLock.unlock()
            throw error
        }
    }

    private func doLoad(modelName: String) async throws -> WhisperKitSpeechService {
        status = .downloading(progress: 0)

        // Configure cache directory in shared App Group container if available.
        // The path mirrors SharedContainerService.whisperKitModelsURL() so that
        // the host app and the keyboard extension share the same model bundle on disk.
        if let groupID = appGroupIdentifier,
           let containerURL = FileManager.default.containerURL(
               forSecurityApplicationGroupIdentifier: groupID
           ) {
            let cacheDir = containerURL
                .appendingPathComponent(kWhisperKitModelsSubpath, isDirectory: true)

            try? FileManager.default.createDirectory(
                at: cacheDir,
                withIntermediateDirectories: true
            )

            // WhisperKit respects the `modelFolder` for caching on supported versions.
            status = .loading
            let service = try await makeService(
                modelName: modelName,
                modelFolder: cacheDir.path
            )
            status = .ready
            return service
        }

        // Default: use WhisperKit's standard cache location
        status = .loading
        let service = try await makeService(modelName: modelName, modelFolder: nil)
        status = .ready
        return service
    }

    private func makeService(
        modelName: String,
        modelFolder: String?
    ) async throws -> WhisperKitSpeechService {
        let service = WhisperKitSpeechService(modelName: modelName)

        do {
            try await service.prepare()
        } catch {
            self.status = .error(message: error.localizedDescription)
            throw error
        }

        return service
    }

    // MARK: - Model selection

    private func selectModelName() -> String {
        DeviceCapability.recommendedModelSize.rawValue
    }
}

// MARK: - Convenience overload without language hint

public extension WhisperKitManager {
    func transcribe(audioData: Data) async throws -> TranscriptionResult {
        try await transcribe(audioData: audioData, languageHint: nil)
    }
}
