import UIKit
import SwiftUI
import WhispidikCore

// MARK: - DictationViewModel

/// Observable state shared between KeyboardViewController and its SwiftUI views.
@Observable
final class DictationViewModel {

    var audioState: AudioState = .idle
    var partialText: String = ""
    var selectedLanguage: String = "es"
    var lastInsertedText: String = ""
    var errorMessage: String? = nil

    var isRecording: Bool  { audioState.isRecording }
    var isProcessing: Bool { audioState.isProcessing }

    var audioLevel: Float  { audioState.audioLevel ?? 0 }

    var displayStatus: String {
        switch audioState {
        case .idle:         return partialText.isEmpty ? "Toca el micrófono para dictar" : lastInsertedText
        case .recording:    return "Escuchando…"
        case .processing:   return "Transcribiendo…"
        case .completed:    return "Texto insertado"
        case .error:        return errorMessage ?? "Error desconocido"
        }
    }
}

// MARK: - KeyboardViewController

/// `UIInputViewController` that presents the Whispidik dictation keyboard.
///
/// Dictation lifecycle:
///   1. User taps mic → `startRecording()` → `AudioCaptureEngine.start()`
///   2. Live RMS values are forwarded to `DictationViewModel.audioState`
///   3. User taps mic again → `stopRecording()` → `AudioCaptureEngine.stop()`
///   4. Captured PCM data → `WhisperKitSpeechService.transcribe()`
///   5. `TextProcessor` formats the result
///   6. `textDocumentProxy.insertText()` writes to the target app
final class KeyboardViewController: UIInputViewController {

    // MARK: Constants

    private enum Layout {
        static let keyboardHeight: CGFloat = 200
    }

    // MARK: Dependencies

    private let viewModel = DictationViewModel()
    private let textProcessor = TextProcessor()

    // Audio + speech services are created lazily so AVAudioEngine is not
    // instantiated until the keyboard is first shown.
    @MainActor private lazy var audioCaptureEngine = AudioCaptureEngine()
    private lazy var speechService = WhisperKitSpeechService()

    // MARK: UIInputViewController

    override var needsInputModeSwitchKey: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        embedSwiftUI()
        constrainHeight()
        loadSavedLanguage()
        Task { try? await speechService.prepare() }
    }

    // MARK: Private – Setup

    private func embedSwiftUI() {
        let dictationView = DictationView(
            viewModel: viewModel,
            onMicTap: { [weak self] in self?.handleMicTap() },
            onClear: { [weak self] in self?.handleClear() },
            onNextKeyboard: { [weak self] in self?.advanceToNextInputMode() },
            onLanguageToggle: { [weak self] in self?.handleLanguageToggle() }
        )

        let hc = UIHostingController(rootView: dictationView)
        hc.view.backgroundColor = .clear
        hc.view.translatesAutoresizingMaskIntoConstraints = false

        addChild(hc)
        view.addSubview(hc.view)
        hc.didMove(toParent: self)

        NSLayoutConstraint.activate([
            hc.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hc.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hc.view.topAnchor.constraint(equalTo: view.topAnchor),
            hc.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func constrainHeight() {
        let c = view.heightAnchor.constraint(equalToConstant: Layout.keyboardHeight)
        c.priority = .required
        c.isActive = true
    }

    private func loadSavedLanguage() {
        if let saved = SharedContainerService.sharedDefaults.string(forKey: "preferredLanguage") {
            viewModel.selectedLanguage = saved
        }
    }

    // MARK: Private – User actions

    private func handleMicTap() {
        switch viewModel.audioState {
        case .idle, .completed, .error:
            startRecording()
        case .recording:
            stopRecording()
        case .processing:
            break
        }
    }

    private func handleClear() {
        guard !viewModel.lastInsertedText.isEmpty else { return }
        for _ in viewModel.lastInsertedText {
            textDocumentProxy.deleteBackward()
        }
        viewModel.lastInsertedText = ""
        viewModel.partialText = ""
        viewModel.audioState = .idle
    }

    private func handleLanguageToggle() {
        viewModel.selectedLanguage = viewModel.selectedLanguage == "es" ? "en" : "es"
        SharedContainerService.sharedDefaults.set(
            viewModel.selectedLanguage,
            forKey: "preferredLanguage"
        )
    }

    // MARK: Private – Recording lifecycle

    private func startRecording() {
        viewModel.partialText = ""
        viewModel.errorMessage = nil
        viewModel.audioState = .recording(level: 0)

        // Forward RMS updates to the view model while recording.
        audioCaptureEngine.onLevelUpdate = { [weak self] level in
            // onLevelUpdate is already dispatched to the main actor by
            // AudioCaptureEngine, so we can mutate viewModel directly.
            if case .recording = self?.viewModel.audioState {
                self?.viewModel.audioState = .recording(level: level)
            }
        }

        Task {
            do {
                try await audioCaptureEngine.start()
            } catch {
                await MainActor.run { [weak self] in
                    self?.viewModel.errorMessage = error.localizedDescription
                    self?.viewModel.audioState = .error(error)
                }
            }
        }
    }

    private func stopRecording() {
        viewModel.audioState = .processing

        Task {
            do {
                let audioData = try await audioCaptureEngine.stop()

                let result = try await speechService.transcribe(
                    audioData: audioData,
                    languageHint: viewModel.selectedLanguage
                )

                let context = ProcessingContext(
                    language: viewModel.selectedLanguage,
                    previousText: textDocumentProxy.documentContextBeforeInput ?? ""
                )
                let formatted = textProcessor.process(result.text, context: context)

                await MainActor.run { [weak self] in
                    self?.insertText(formatted, from: result)
                }
            } catch {
                await MainActor.run { [weak self] in
                    self?.viewModel.errorMessage = error.localizedDescription
                    self?.viewModel.audioState = .error(error)
                }
            }
        }
    }

    // MARK: Private – Text insertion

    private func insertText(_ text: String, from result: TranscriptionResult) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            viewModel.audioState = .idle
            return
        }

        // Add a leading space when the preceding context ends without whitespace.
        let preceding = textDocumentProxy.documentContextBeforeInput ?? ""
        let needsSpace = !preceding.isEmpty && preceding.last?.isWhitespace == false
        let insertion = needsSpace ? " \(text)" : text

        textDocumentProxy.insertText(insertion)
        viewModel.lastInsertedText = insertion
        viewModel.audioState = .completed(result)

        // Return to idle after a brief "success" display.
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            await MainActor.run { [weak self] in
                if case .completed = self?.viewModel.audioState {
                    self?.viewModel.audioState = .idle
                }
            }
        }
    }
}
