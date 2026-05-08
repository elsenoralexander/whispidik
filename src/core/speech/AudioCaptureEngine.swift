import AVFoundation
import Foundation

// MARK: - AudioCaptureEngineError

public enum AudioCaptureEngineError: Error, LocalizedError {
    case sessionConfigurationFailed(String)
    case engineStartFailed(String)
    case microphonePermissionDenied
    case alreadyRunning
    case notRunning

    public var errorDescription: String? {
        switch self {
        case let .sessionConfigurationFailed(detail):
            return "Audio session configuration failed: \(detail)"
        case let .engineStartFailed(detail):
            return "AVAudioEngine start failed: \(detail)"
        case .microphonePermissionDenied:
            return "Microphone access was denied. Check Privacy settings."
        case .alreadyRunning:
            return "AudioCaptureEngine is already running."
        case .notRunning:
            return "AudioCaptureEngine is not running."
        }
    }
}

// MARK: - AudioCaptureEngine

/// Wraps `AVAudioEngine` to capture microphone audio in the format required by WhisperKit:
/// 16 kHz sample rate, mono, 32-bit float PCM.
///
/// Audio levels suitable for a waveform UI are delivered via `onLevelUpdate` on every buffer
/// callback (approximately every 100 ms at the default buffer size).
///
/// All accumulated samples are stored in `capturedAudioData` and can be retrieved after
/// ``stop()`` returns for batch transcription.
///
/// Usage:
/// ```swift
/// let engine = AudioCaptureEngine()
/// engine.onLevelUpdate = { rms in updateWaveformView(rms) }
/// try await engine.start()
/// // … user records …
/// let audioData = try await engine.stop()
/// ```
@MainActor
public final class AudioCaptureEngine {

    // MARK: - Public callbacks / state

    /// Called on the main actor with the current RMS level [0, 1] after each buffer.
    public var onLevelUpdate: ((Float) -> Void)?

    /// Accumulated raw Float32 audio data captured since the last ``start()`` call.
    private(set) public var capturedAudioData: Data = Data()

    /// `true` when the engine is actively recording.
    private(set) public var isRecording: Bool = false

    // MARK: - Private properties

    private let audioEngine = AVAudioEngine()

    /// The target format: 16 kHz, mono, Float32, non-interleaved.
    private let targetFormat: AVAudioFormat = {
        guard let fmt = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: AudioFormatConverter.whisperSampleRate,
            channels: AudioFormatConverter.whisperChannelCount,
            interleaved: false
        ) else {
            // This should never fail with valid constants.
            fatalError("Failed to create Whisper AVAudioFormat")
        }
        return fmt
    }()

    /// Dedicated serial queue for buffer accumulation (avoids main-thread data races).
    private let bufferQueue = DispatchQueue(label: "com.whispidik.audio-capture.buffer",
                                            qos: .userInitiated)

    /// Mutex-protected buffer accumulator.
    private var _accumulatedSamples: [Float] = []

    // MARK: - Init

    public init() {}

    // MARK: - Public API

    /// Configures the audio session and starts capturing microphone audio.
    ///
    /// - Throws: ``AudioCaptureEngineError`` or an underlying `AVFoundation` error.
    public func start() async throws {
        guard !isRecording else { throw AudioCaptureEngineError.alreadyRunning }

        try await requestMicrophonePermissionIfNeeded()
        try configureAudioSession()

        // Reset accumulated buffer
        bufferQueue.sync { self._accumulatedSamples = [] }
        capturedAudioData = Data()

        try attachInputTap()

        do {
            try audioEngine.start()
        } catch {
            audioEngine.inputNode.removeTap(onBus: 0)
            throw AudioCaptureEngineError.engineStartFailed(error.localizedDescription)
        }

        isRecording = true
    }

    /// Stops capturing, deactivates the audio session, and returns the accumulated PCM data.
    ///
    /// - Returns: Raw Float32 samples (16 kHz, mono) as `Data`.
    /// - Throws: ``AudioCaptureEngineError`` if the engine was not running.
    @discardableResult
    public func stop() async throws -> Data {
        guard isRecording else { throw AudioCaptureEngineError.notRunning }

        audioEngine.inputNode.removeTap(onBus: 0)
        audioEngine.stop()

        deactivateAudioSession()

        // Serialise the final copy on the buffer queue
        let samples: [Float] = bufferQueue.sync { self._accumulatedSamples }
        capturedAudioData = samples.withUnsafeBytes { Data($0) }

        isRecording = false
        return capturedAudioData
    }

    // MARK: - Audio Session

    private func configureAudioSession() throws {
        #if os(iOS) || os(watchOS) || os(tvOS)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try session.setPreferredSampleRate(AudioFormatConverter.whisperSampleRate)
            try session.setPreferredInputNumberOfChannels(1)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            throw AudioCaptureEngineError.sessionConfigurationFailed(error.localizedDescription)
        }

        // Observe interruptions
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioSessionInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: session
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: session
        )
        #endif
        // On macOS, AVAudioSession is unavailable; AVAudioEngine manages the
        // hardware directly and no session configuration is required.
    }

    private func deactivateAudioSession() {
        #if os(iOS) || os(watchOS) || os(tvOS)
        NotificationCenter.default.removeObserver(self,
            name: AVAudioSession.interruptionNotification,
            object: nil)
        NotificationCenter.default.removeObserver(self,
            name: AVAudioSession.routeChangeNotification,
            object: nil)

        try? AVAudioSession.sharedInstance().setActive(false,
                                                        options: .notifyOthersOnDeactivation)
        #endif
    }

    // MARK: - Input Tap

    private func attachInputTap() throws {
        let inputNode = audioEngine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)

        // Validate that the hardware can provide PCM audio
        guard inputFormat.sampleRate > 0 else {
            throw AudioCaptureEngineError.sessionConfigurationFailed(
                "Hardware input format has zero sample rate — no microphone available?"
            )
        }

        // Install tap on the input node.
        // AVAudioEngine handles the SRC internally when we request a different format.
        inputNode.installTap(
            onBus: 0,
            bufferSize: 4096,
            format: inputFormat
        ) { [weak self] buffer, _ in
            self?.process(buffer: buffer, inputFormat: inputFormat)
        }

        audioEngine.prepare()
    }

    // MARK: - Buffer Processing

    private func process(buffer: AVAudioPCMBuffer, inputFormat: AVAudioFormat) {
        do {
            let converted = try AudioFormatConverter.convert(buffer: buffer, to: targetFormat)
            guard let channelData = converted.floatChannelData else { return }

            let frameLength = Int(converted.frameLength)
            let samples = Array(UnsafeBufferPointer(start: channelData[0], count: frameLength))

            let rms = computeRMS(samples: samples)

            bufferQueue.async { [weak self] in
                self?._accumulatedSamples.append(contentsOf: samples)
            }

            DispatchQueue.main.async { [weak self] in
                self?.onLevelUpdate?(rms)
            }
        } catch {
            // Non-fatal: skip this buffer but keep recording
            #if DEBUG
            print("[AudioCaptureEngine] Buffer conversion error: \(error.localizedDescription)")
            #endif
        }
    }

    // MARK: - Level Computation

    /// Returns the RMS amplitude of `samples`, normalised to [0, 1].
    private func computeRMS(samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let sumOfSquares = samples.reduce(Float(0)) { $0 + $1 * $1 }
        let rms = sqrtf(sumOfSquares / Float(samples.count))
        // Clamp to [0, 1] — theoretical max RMS for normalised Float32 is 1.0
        return min(max(rms, 0), 1)
    }

    // MARK: - Permissions

    private func requestMicrophonePermissionIfNeeded() async throws {
        #if os(iOS) || os(watchOS) || os(tvOS)
        if #available(iOS 17.0, *) {
            let status = AVAudioApplication.shared.recordPermission
            switch status {
            case .granted:
                return
            case .denied:
                throw AudioCaptureEngineError.microphonePermissionDenied
            case .undetermined:
                let granted = await AVAudioApplication.requestRecordPermission()
                if !granted {
                    throw AudioCaptureEngineError.microphonePermissionDenied
                }
            @unknown default:
                throw AudioCaptureEngineError.microphonePermissionDenied
            }
        } else {
            let status = AVAudioSession.sharedInstance().recordPermission
            switch status {
            case .granted:
                return
            case .denied:
                throw AudioCaptureEngineError.microphonePermissionDenied
            case .undetermined:
                let granted: Bool = await withCheckedContinuation { continuation in
                    AVAudioSession.sharedInstance().requestRecordPermission { allowed in
                        continuation.resume(returning: allowed)
                    }
                }
                if !granted {
                    throw AudioCaptureEngineError.microphonePermissionDenied
                }
            @unknown default:
                throw AudioCaptureEngineError.microphonePermissionDenied
            }
        }
        #endif
        // On macOS the OS-level microphone permission prompt is handled
        // automatically by the system when AVAudioEngine starts; no explicit
        // AVAudioSession permission check is available or required.
    }

    // MARK: - Interruption Handling

    #if os(iOS) || os(watchOS) || os(tvOS)
    @objc private func handleAudioSessionInterruption(_ notification: Notification) {
        guard
            let userInfo = notification.userInfo,
            let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
            let type = AVAudioSession.InterruptionType(rawValue: typeValue)
        else { return }

        switch type {
        case .began:
            // Audio was interrupted (e.g. phone call). Stop gracefully.
            if isRecording {
                audioEngine.pause()
            }

        case .ended:
            guard
                let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt,
                AVAudioSession.InterruptionOptions(rawValue: optionsValue).contains(.shouldResume),
                isRecording
            else { return }

            do {
                try AVAudioSession.sharedInstance().setActive(true)
                try audioEngine.start()
            } catch {
                #if DEBUG
                print("[AudioCaptureEngine] Failed to resume after interruption: \(error)")
                #endif
            }

        @unknown default:
            break
        }
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        guard
            let userInfo = notification.userInfo,
            let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
            let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue)
        else { return }

        switch reason {
        case .oldDeviceUnavailable:
            // Input device was disconnected — stop recording to avoid silent capture
            if isRecording {
                audioEngine.stop()
                isRecording = false
            }
        default:
            break
        }
    }
    #endif
}
