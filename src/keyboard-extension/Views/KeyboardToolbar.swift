import SwiftUI

// MARK: - KeyboardToolbar

/// Bottom toolbar of the Whispidik keyboard extension.
///
/// Layout (left → right):
///   [globe]   [flex space]   [ES/EN toggle]   [flex space]   [clear↩]
///
/// Matches the height and visual density of the standard iOS keyboard toolbar.
struct KeyboardToolbar: View {

    // MARK: Input

    let language: String
    let canClear: Bool
    let onNextKeyboard: () -> Void
    let onLanguageToggle: () -> Void
    let onClear: () -> Void

    // MARK: Body

    var body: some View {
        HStack(spacing: 0) {
            // Globe – advance to next keyboard
            ToolbarButton(
                accessibilityLabel: "Cambiar teclado",
                action: onNextKeyboard
            ) {
                Image(systemName: "globe")
                    .font(.system(size: 17, weight: .regular))
            }

            Spacer()

            // Language toggle badge
            LanguageToggleButton(
                language: language,
                action: onLanguageToggle
            )

            Spacer()

            // Clear / undo last insertion
            ToolbarButton(
                accessibilityLabel: "Borrar última inserción",
                action: onClear
            ) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 16, weight: .regular))
                    .opacity(canClear ? 1 : 0.3)
            }
            .disabled(!canClear)
        }
        .padding(.horizontal, 10)
        .frame(height: 44)
        .background(Color.white.opacity(0.03))
        .overlay(
            Divider()
                .background(Color.white.opacity(0.08)),
            alignment: .top
        )
    }
}

// MARK: - ToolbarButton

/// Generic tappable icon button with iOS keyboard hit-target sizing.
private struct ToolbarButton<Label: View>: View {

    let accessibilityLabel: String
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            label()
                .foregroundStyle(Color.white.opacity(0.7))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(accessibilityLabel)
        .buttonStyle(.plain)
    }
}

// MARK: - LanguageToggleButton

/// Pill-shaped language badge; tapping toggles between ES and EN.
private struct LanguageToggleButton: View {

    let language: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(language.uppercased())
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.85))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.1))
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
                        )
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cambiar idioma. Idioma actual: \(language)")
    }
}

// MARK: - Preview

#if DEBUG
#Preview("Toolbar – ES, clearable") {
    KeyboardToolbar(
        language: "es",
        canClear: true,
        onNextKeyboard: {},
        onLanguageToggle: {},
        onClear: {}
    )
    .background(Color(red: 0.17, green: 0.17, blue: 0.18))
}

#Preview("Toolbar – EN, not clearable") {
    KeyboardToolbar(
        language: "en",
        canClear: false,
        onNextKeyboard: {},
        onLanguageToggle: {},
        onClear: {}
    )
    .background(Color(red: 0.17, green: 0.17, blue: 0.18))
}
#endif
