import Foundation
#if canImport(UIKit)
import UIKit
#endif

// MARK: - WhisperModelSize

/// The size variant of a WhisperKit model, ordered from smallest to largest.
public enum WhisperModelSize: String, CaseIterable, Comparable, Sendable {
    case tiny    = "openai/whisper-tiny"
    case base    = "openai/whisper-base"
    case small   = "openai/whisper-small"
    case medium  = "openai/whisper-medium"
    case largev2 = "openai/whisper-large-v2"
    case largev3 = "openai/whisper-large-v3"

    // MARK: Comparable (ordering by capability tier)

    private var tier: Int {
        switch self {
        case .tiny:    return 0
        case .base:    return 1
        case .small:   return 2
        case .medium:  return 3
        case .largev2: return 4
        case .largev3: return 5
        }
    }

    public static func < (lhs: WhisperModelSize, rhs: WhisperModelSize) -> Bool {
        lhs.tier < rhs.tier
    }
}

// MARK: - DeviceChip

/// Represents the Apple Silicon / A-series chip generation.
public enum DeviceChip: Sendable {
    case a14
    case a15
    case a16
    case a17Pro
    case m1
    case m2
    case m3
    case m4
    case unknown(identifier: String)

    /// Human-readable chip name for logging.
    public var displayName: String {
        switch self {
        case .a14:            return "A14 Bionic"
        case .a15:            return "A15 Bionic"
        case .a16:            return "A16 Bionic"
        case .a17Pro:         return "A17 Pro"
        case .m1:             return "Apple M1"
        case .m2:             return "Apple M2"
        case .m3:             return "Apple M3"
        case .m4:             return "Apple M4"
        case let .unknown(id): return "Unknown (\(id))"
        }
    }
}

// MARK: - DeviceCapability

/// Queries device hardware to select the most appropriate WhisperKit model.
public enum DeviceCapability {

    // MARK: Public API

    /// The model size recommended for the current device.
    public static var recommendedModelSize: WhisperModelSize {
        recommendedModel(for: currentChip)
    }

    /// The detected chip generation of the current device.
    public static var currentChip: DeviceChip {
        detectChip()
    }

    /// Available RAM in bytes as reported by the OS.
    public static var physicalMemory: UInt64 {
        ProcessInfo.processInfo.physicalMemory
    }

    // MARK: - Model recommendation logic

    /// Maps a chip to a recommended WhisperKit model variant.
    public static func recommendedModel(for chip: DeviceChip) -> WhisperModelSize {
        let ram = physicalMemory

        switch chip {
        // M-series: always use the largest available model
        case .m4, .m3, .m2, .m1:
            return .largev3

        // A17 Pro has a 16-core Neural Engine — large-v3 fits comfortably
        case .a17Pro:
            return ram >= 6_000_000_000 ? .largev3 : .largev2

        // A16 can run large-v2 well; large-v3 only if RAM >= 6 GB
        case .a16:
            return ram >= 6_000_000_000 ? .largev2 : .medium

        // A15 — medium is the sweet spot; large-v2 possible with ≥ 6 GB
        case .a15:
            return ram >= 6_000_000_000 ? .largev2 : .medium

        // A14 — small model for comfortable real-time performance
        case .a14:
            return .small

        // Unknown / older — fall back to base for widest compatibility
        case .unknown:
            return ram >= 4_000_000_000 ? .small : .base
        }
    }

    // MARK: - Private chip detection

    private static func detectChip() -> DeviceChip {
        let identifier = machineIdentifier()
        return chip(from: identifier)
    }

    /// Returns the `hw.machine` sysctl identifier (e.g. "iPhone14,2").
    private static func machineIdentifier() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)

        // utsname.machine is a fixed-size C char array stored in a tuple.
        // Mirror trick converts it to a sequence of Int8 values.
        let mirror = Mirror(reflecting: systemInfo.machine)
        let bytes: [Int8] = mirror.children.compactMap { $0.value as? Int8 }
        let identifier = String(bytes: bytes.map { UInt8(bitPattern: $0) }, encoding: .utf8)?
            .trimmingCharacters(in: .controlCharacters) ?? ""

        return identifier
    }

    // swiftlint:disable cyclomatic_complexity
    /// Maps a hardware identifier string to a ``DeviceChip`` case.
    private static func chip(from identifier: String) -> DeviceChip {
        // iPhone models with known chip mappings
        // Source: https://www.theiphonewiki.com/wiki/Models
        switch identifier {
        // iPhone 12 series → A14
        case "iPhone13,1", "iPhone13,2", "iPhone13,3", "iPhone13,4":
            return .a14

        // iPhone 13 series → A15
        case "iPhone14,4", "iPhone14,5", "iPhone14,2", "iPhone14,3":
            return .a15

        // iPhone SE 3 → A15
        case "iPhone14,6":
            return .a15

        // iPhone 14 (non-Pro) → A15
        case "iPhone14,7", "iPhone14,8":
            return .a15

        // iPhone 14 Pro / Pro Max → A16
        case "iPhone15,2", "iPhone15,3":
            return .a16

        // iPhone 15 / 15 Plus → A16
        case "iPhone15,4", "iPhone15,5":
            return .a16

        // iPhone 15 Pro / Pro Max → A17 Pro
        case "iPhone16,1", "iPhone16,2":
            return .a17Pro

        // iPhone 16 series → A18
        // Treat as equivalent to A17 Pro for model selection purposes
        case "iPhone17,1", "iPhone17,2", "iPhone17,3", "iPhone17,4":
            return .a17Pro

        // iPad Pro M1 (2021)
        case "iPad13,4", "iPad13,5", "iPad13,6", "iPad13,7",
             "iPad13,8", "iPad13,9", "iPad13,10", "iPad13,11":
            return .m1

        // iPad Pro M2 (2022)
        case "iPad14,3", "iPad14,4", "iPad14,5", "iPad14,6":
            return .m2

        // iPad Pro M4 (2024)
        case "iPad16,3", "iPad16,4", "iPad16,5", "iPad16,6":
            return .m4

        // Mac with Apple Silicon — ProcessInfo check
        default:
            return chipFromProcessInfo(fallback: identifier)
        }
    }
    // swiftlint:enable cyclomatic_complexity

    private static func chipFromProcessInfo(fallback identifier: String) -> DeviceChip {
        // On macOS / Catalyst we can inspect the CPU brand string
        #if targetEnvironment(macCatalyst) || os(macOS)
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var brand = [CChar](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &brand, &size, nil, 0)
        let brandString = String(cString: brand)

        if brandString.contains("M4") { return .m4 }
        if brandString.contains("M3") { return .m3 }
        if brandString.contains("M2") { return .m2 }
        if brandString.contains("M1") { return .m1 }
        #endif

        // Simulator – use host machine info from ProcessInfo
        #if targetEnvironment(simulator)
        let env = ProcessInfo.processInfo.environment
        if let simModel = env["SIMULATOR_MODEL_IDENTIFIER"] {
            return chip(from: simModel)
        }
        #endif

        return .unknown(identifier: identifier)
    }
}
