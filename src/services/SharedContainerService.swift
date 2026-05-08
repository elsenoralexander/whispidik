import Foundation

// MARK: - SharedContainerService

/// Provides well-known file-system paths inside the App Group shared container.
///
/// Both the host application and the keyboard extension must use the same App
/// Group identifier so they can read and write the same database, model files,
/// and settings store without crossing sandbox boundaries.
public enum SharedContainerService {

    // MARK: Constants

    /// The App Group identifier registered in both targets' entitlements.
    public static let appGroupIdentifier = "group.com.whispidik.shared"

    // MARK: Container root

    /// Returns the root URL of the shared App Group container.
    ///
    /// - Throws: `SharedContainerError.containerUnavailable` if the system
    ///   cannot resolve the App Group — this usually means the entitlements are
    ///   misconfigured or the app is running in an unsupported environment.
    public static func containerURL() throws -> URL {
        guard
            let url = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: appGroupIdentifier
            )
        else {
            throw SharedContainerError.containerUnavailable(appGroupIdentifier)
        }
        return url
    }

    // MARK: Sub-paths

    /// URL for the SwiftData vocabulary SQLite database.
    ///
    /// The file is placed in a `Database/` subdirectory so it does not clutter
    /// the container root and can be excluded from iCloud backup independently.
    public static func vocabularyDatabaseURL() throws -> URL {
        let dbDir = try containerURL().appending(path: "Database", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        return dbDir.appending(path: "vocabulary.sqlite", directoryHint: .notDirectory)
    }

    /// URL of the directory where WhisperKit model bundles are stored.
    ///
    /// Models can be large; storing them in the shared container means the
    /// keyboard extension can use whichever model the host app has already
    /// downloaded without re-downloading it.
    public static func whisperKitModelsURL() throws -> URL {
        let modelsDir = try containerURL().appending(path: "WhisperKitModels", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: modelsDir, withIntermediateDirectories: true)
        return modelsDir
    }

    /// The `UserDefaults` suite backed by the shared App Group container.
    ///
    /// Both the host app and the keyboard extension must read/write settings
    /// through this suite so that changes made in one target are immediately
    /// visible in the other.
    public static var sharedDefaults: UserDefaults {
        // `UserDefaults(suiteName:)` never returns nil for a valid app-group
        // identifier in production; the fallback keeps unit tests from crashing
        // when the entitlement is absent.
        UserDefaults(suiteName: appGroupIdentifier) ?? .standard
    }
}

// MARK: - SharedContainerError

public enum SharedContainerError: LocalizedError {
    case containerUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case let .containerUnavailable(identifier):
            return "App Group container '\(identifier)' is unavailable. "
                + "Verify the entitlement is present in both targets and that "
                + "the App Group has been created in the Apple Developer portal."
        }
    }
}
