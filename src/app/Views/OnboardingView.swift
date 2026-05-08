import SwiftUI

// MARK: - OnboardingView

/// Four-step onboarding flow shown on first launch.
///
/// Steps:
///   0 – Welcome (what Whispidik does)
///   1 – Add keyboard in Settings
///   2 – Enable Full Access
///   3 – Test dictation
struct OnboardingView: View {

    // MARK: Input

    let onComplete: () -> Void

    // MARK: State

    @State private var currentStep = 0

    private let steps: [OnboardingStep] = OnboardingStep.allSteps

    // MARK: Body

    var body: some View {
        ZStack {
            OnboardingBackground()

            VStack(spacing: 0) {
                // Progress dots
                StepProgressIndicator(currentStep: currentStep, totalSteps: steps.count)
                    .padding(.top, 56)
                    .padding(.bottom, 8)

                // Page content
                TabView(selection: $currentStep) {
                    ForEach(steps.indices, id: \.self) { index in
                        OnboardingPageView(step: steps[index])
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.easeInOut(duration: 0.3), value: currentStep)

                // CTA button
                PrimaryButton(
                    title: isLastStep ? "Empezar" : "Continuar",
                    action: advance
                )
                .padding(.horizontal, 32)
                .padding(.bottom, 48)
            }
        }
    }

    // MARK: Computed

    private var isLastStep: Bool { currentStep == steps.count - 1 }

    // MARK: Actions

    private func advance() {
        if isLastStep {
            onComplete()
        } else {
            withAnimation { currentStep += 1 }
        }
    }
}

// MARK: - OnboardingBackground

private struct OnboardingBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.07, green: 0.07, blue: 0.12),
                Color(red: 0.12, green: 0.08, blue: 0.20)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
}

// MARK: - StepProgressIndicator

private struct StepProgressIndicator: View {

    let currentStep: Int
    let totalSteps: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<totalSteps, id: \.self) { i in
                Capsule()
                    .fill(i == currentStep ? Color.white : Color.white.opacity(0.25))
                    .frame(width: i == currentStep ? 22 : 8, height: 8)
                    .animation(.spring(duration: 0.3), value: currentStep)
            }
        }
    }
}

// MARK: - OnboardingPageView

private struct OnboardingPageView: View {

    let step: OnboardingStep

    var body: some View {
        VStack(spacing: 28) {
            Spacer()

            // Icon
            ZStack {
                Circle()
                    .fill(step.iconBackgroundColor.opacity(0.18))
                    .frame(width: 100, height: 100)

                Image(systemName: step.iconName)
                    .font(.system(size: 44, weight: .regular))
                    .foregroundStyle(step.iconBackgroundColor)
            }

            // Title
            Text(step.title)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            // Body
            VStack(alignment: .leading, spacing: 14) {
                ForEach(step.bullets, id: \.self) { bullet in
                    BulletRow(text: bullet)
                }
            }
            .padding(.horizontal, 32)

            Spacer()
            Spacer()
        }
    }
}

// MARK: - BulletRow

private struct BulletRow: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(Color.green.opacity(0.85))
                .padding(.top, 2)

            Text(text)
                .font(.system(size: 15))
                .foregroundStyle(Color.white.opacity(0.82))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - PrimaryButton

private struct PrimaryButton: View {

    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.45, green: 0.27, blue: 0.90),
                                    Color(red: 0.28, green: 0.18, blue: 0.72)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - OnboardingStep model

private struct OnboardingStep {
    let iconName: String
    let iconBackgroundColor: Color
    let title: String
    let bullets: [String]

    static let allSteps: [OnboardingStep] = [
        OnboardingStep(
            iconName: "mic.circle.fill",
            iconBackgroundColor: Color(red: 0.55, green: 0.35, blue: 1.0),
            title: "Bienvenido a Whispidik",
            bullets: [
                "Dicta texto en cualquier app: WhatsApp, Mail, Twitter, Slack…",
                "Todo se procesa en tu iPhone — sin servidores, sin privacidad comprometida.",
                "Soporta español e inglés con puntuación automática inteligente."
            ]
        ),
        OnboardingStep(
            iconName: "keyboard.fill",
            iconBackgroundColor: Color(red: 0.25, green: 0.65, blue: 1.0),
            title: "Añadir el teclado",
            bullets: [
                "Ve a Ajustes → General → Teclado.",
                "Toca «Teclados» → «Añadir nuevo teclado».",
                "Selecciona «Whispidik» en la lista de teclados de terceros."
            ]
        ),
        OnboardingStep(
            iconName: "lock.open.fill",
            iconBackgroundColor: Color(red: 0.25, green: 0.85, blue: 0.55),
            title: "Activar acceso completo",
            bullets: [
                "En Ajustes → General → Teclado → Whispidik…",
                "Activa «Permitir acceso completo».",
                "Esto es necesario para que el teclado use el micrófono."
            ]
        ),
        OnboardingStep(
            iconName: "waveform.circle.fill",
            iconBackgroundColor: Color(red: 1.0, green: 0.55, blue: 0.25),
            title: "¡Listo para dictar!",
            bullets: [
                "Abre cualquier app con campo de texto.",
                "Cambia al teclado Whispidik con el botón de globo 🌐.",
                "Toca el micrófono, habla, y el texto aparecerá al instante."
            ]
        )
    ]
}

// MARK: - Preview

#if DEBUG
#Preview {
    OnboardingView(onComplete: {})
}
#endif
