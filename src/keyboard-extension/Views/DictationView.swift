import SwiftUI

// MARK: - DictationView

/// Root SwiftUI view rendered inside the keyboard extension.
///
/// Layout (top → bottom, total ~200 pt):
///   - TranscriptionBanner  (~44 pt): language tag + partial/status text
///   - MicButton area       (~112 pt): large mic button + waveform
///   - KeyboardToolbar      (~44 pt): globe, language toggle, clear
struct DictationView: View {

    // MARK: Dependencies

    @Bindable var viewModel: DictationViewModel

    let onMicTap: () -> Void
    let onClear: () -> Void
    let onNextKeyboard: () -> Void
    let onLanguageToggle: () -> Void

    // MARK: Body

    var body: some View {
        ZStack {
            KeyboardBackground()

            VStack(spacing: 0) {
                TranscriptionBanner(
                    language: viewModel.selectedLanguage,
                    statusText: viewModel.displayStatus,
                    isError: viewModel.audioState.underlyingError != nil
                )

                MicButtonArea(
                    isRecording: viewModel.isRecording,
                    isProcessing: viewModel.isProcessing,
                    audioLevel: viewModel.audioLevel,
                    onMicTap: onMicTap
                )

                KeyboardToolbar(
                    language: viewModel.selectedLanguage,
                    canClear: !viewModel.lastInsertedText.isEmpty,
                    onNextKeyboard: onNextKeyboard,
                    onLanguageToggle: onLanguageToggle,
                    onClear: onClear
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - KeyboardBackground

private struct KeyboardBackground: View {
    var body: some View {
        Color(red: 0.17, green: 0.17, blue: 0.18)   // ~#2B2B2E — iOS dark keyboard
            .ignoresSafeArea()
    }
}

// MARK: - TranscriptionBanner

private struct TranscriptionBanner: View {

    let language: String
    let statusText: String
    let isError: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            // Language badge
            Text(language.uppercased())
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.white.opacity(0.08))
                )

            // Scrollable status / partial text
            ScrollView(.horizontal, showsIndicators: false) {
                Text(statusText)
                    .font(.system(size: 13))
                    .foregroundStyle(isError ? Color.red.opacity(0.9) : Color.white.opacity(0.75))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(height: 36)
        .background(Color.white.opacity(0.04))
    }
}

// MARK: - MicButtonArea

private struct MicButtonArea: View {

    let isRecording: Bool
    let isProcessing: Bool
    let audioLevel: Float
    let onMicTap: () -> Void

    var body: some View {
        ZStack {
            // Waveform behind the button (visible only while recording)
            if isRecording {
                WaveformView(audioLevel: audioLevel)
                    .padding(.horizontal, 24)
                    .transition(.opacity.animation(.easeInOut(duration: 0.25)))
            }

            // Processing spinner
            if isProcessing {
                ProcessingIndicator()
                    .transition(.opacity.animation(.easeInOut(duration: 0.2)))
            }

            // Mic button
            if !isProcessing {
                MicButton(isRecording: isRecording, onTap: onMicTap)
                    .transition(.scale.animation(.spring(duration: 0.25)))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 112)
        .clipped()
    }
}

// MARK: - MicButton

private struct MicButton: View {

    let isRecording: Bool
    let onTap: () -> Void

    @State private var isPressed = false
    @State private var pulseScale: CGFloat = 1.0

    private var buttonColor: Color {
        isRecording ? Color(red: 0.9, green: 0.2, blue: 0.2) : Color.white.opacity(0.15)
    }

    private var iconColor: Color {
        isRecording ? .white : Color.white.opacity(0.85)
    }

    var body: some View {
        Button(action: onTap) {
            ZStack {
                // Pulse ring (recording state only)
                if isRecording {
                    Circle()
                        .strokeBorder(
                            Color.red.opacity(0.35),
                            lineWidth: 2
                        )
                        .scaleEffect(pulseScale)
                        .animation(
                            .easeInOut(duration: 0.85).repeatForever(autoreverses: true),
                            value: pulseScale
                        )
                        .frame(width: 72, height: 72)
                }

                // Button fill
                Circle()
                    .fill(buttonColor)
                    .frame(width: 56, height: 56)
                    .shadow(
                        color: isRecording ? Color.red.opacity(0.45) : Color.black.opacity(0.3),
                        radius: isRecording ? 10 : 4,
                        y: 2
                    )

                // Mic icon
                Image(systemName: isRecording ? "mic.fill" : "mic")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(iconColor)
            }
        }
        .buttonStyle(PressedButtonStyle())
        .onAppear {
            if isRecording { pulseScale = 1.18 }
        }
        .onChange(of: isRecording) { _, recording in
            pulseScale = recording ? 1.18 : 1.0
        }
    }
}

// MARK: - PressedButtonStyle

private struct PressedButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .animation(.spring(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - ProcessingIndicator

private struct ProcessingIndicator: View {

    @State private var isSpinning = false

    var body: some View {
        VStack(spacing: 10) {
            Circle()
                .trim(from: 0, to: 0.7)
                .stroke(Color.white.opacity(0.8), lineWidth: 3)
                .frame(width: 36, height: 36)
                .rotationEffect(.degrees(isSpinning ? 360 : 0))
                .animation(.linear(duration: 0.75).repeatForever(autoreverses: false),
                           value: isSpinning)

            Text("Transcribiendo…")
                .font(.system(size: 12))
                .foregroundStyle(Color.white.opacity(0.6))
        }
        .onAppear { isSpinning = true }
    }
}

// MARK: - Preview

#if DEBUG
import Observation

#Preview("Idle") {
    let vm = DictationViewModel()
    return DictationView(
        viewModel: vm,
        onMicTap: {},
        onClear: {},
        onNextKeyboard: {},
        onLanguageToggle: {}
    )
    .frame(height: 200)
}

#Preview("Recording") {
    let vm = DictationViewModel()
    vm.audioState = .recording(level: 0.65)
    vm.partialText = "Hola, estoy grabando un mensaje de voz…"
    return DictationView(
        viewModel: vm,
        onMicTap: {},
        onClear: {},
        onNextKeyboard: {},
        onLanguageToggle: {}
    )
    .frame(height: 200)
}

#Preview("Processing") {
    let vm = DictationViewModel()
    vm.audioState = .processing
    return DictationView(
        viewModel: vm,
        onMicTap: {},
        onClear: {},
        onNextKeyboard: {},
        onLanguageToggle: {}
    )
    .frame(height: 200)
}
#endif
