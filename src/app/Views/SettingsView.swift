import SwiftUI
import WhispidikCore

// MARK: - SettingsView

/// Main settings screen of the Whispidik host app.
///
/// Sections:
///   - Dictation: language, model size
///   - Behaviour: auto-learn, haptics, smart formatting
///   - Vocabulary: link to VocabularyView
///   - Model: link to ModelManagerView
///   - About: version, privacy policy, onboarding replay
struct SettingsView: View {

    // MARK: Persistent preferences

    @AppStorage("preferredLanguage")     private var preferredLanguage = "es"
    @AppStorage("modelSize")             private var modelSize = ModelSize.small.rawValue
    @AppStorage("autoLearnEnabled")      private var autoLearnEnabled = true
    @AppStorage("hapticsEnabled")        private var hapticsEnabled = true
    @AppStorage("smartFormattingEnabled") private var smartFormattingEnabled = true
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = true

    // MARK: Navigation

    @State private var showVocabulary = false
    @State private var showModelManager = false
    @State private var showOnboarding = false

    // MARK: Body

    var body: some View {
        NavigationStack {
            List {
                dictationSection
                behaviourSection
                toolsSection
                aboutSection
            }
            .navigationTitle("Whispidik")
            .navigationBarTitleDisplayMode(.large)
            .listStyle(.insetGrouped)
            .sheet(isPresented: $showVocabulary) {
                VocabularyView()
            }
            .sheet(isPresented: $showModelManager) {
                ModelManagerView()
            }
            .fullScreenCover(isPresented: $showOnboarding) {
                OnboardingView(onComplete: { showOnboarding = false })
            }
        }
    }

    // MARK: Sections

    private var dictationSection: some View {
        Section {
            // Language picker
            Picker("Idioma", selection: $preferredLanguage) {
                Label("Español", systemImage: "globe").tag("es")
                Label("English", systemImage: "globe").tag("en")
            }
            .onChange(of: preferredLanguage) { _, newValue in
                SharedContainerService.sharedDefaults.set(newValue, forKey: "preferredLanguage")
            }

            // Model size picker
            Picker("Tamaño del modelo", selection: $modelSize) {
                ForEach(ModelSize.allCases) { size in
                    VStack(alignment: .leading) {
                        Text(size.displayName)
                        Text(size.description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .tag(size.rawValue)
                }
            }
            .pickerStyle(.menu)

        } header: {
            Text("Dictado")
        } footer: {
            Text("El modelo se selecciona automáticamente según tu dispositivo. Cambia aquí si deseas más velocidad o precisión.")
                .font(.caption)
        }
    }

    private var behaviourSection: some View {
        Section("Comportamiento") {
            Toggle(isOn: $autoLearnEnabled) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Aprendizaje automático")
                        Text("Aprende tu vocabulario con el uso")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "brain")
                        .foregroundStyle(.purple)
                }
            }

            Toggle(isOn: $hapticsEnabled) {
                Label {
                    Text("Respuesta háptica")
                } icon: {
                    Image(systemName: "hand.tap")
                        .foregroundStyle(.orange)
                }
            }

            Toggle(isOn: $smartFormattingEnabled) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Formato inteligente")
                        Text("Añade puntuación y mayúsculas automáticamente")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "textformat.abc")
                        .foregroundStyle(.blue)
                }
            }
        }
    }

    private var toolsSection: some View {
        Section("Herramientas") {
            Button {
                showVocabulary = true
            } label: {
                Label("Vocabulario", systemImage: "book.closed")
                    .foregroundStyle(.primary)
            }

            Button {
                showModelManager = true
            } label: {
                Label("Gestión de modelos", systemImage: "square.and.arrow.down")
                    .foregroundStyle(.primary)
            }
        }
    }

    private var aboutSection: some View {
        Section("Acerca de") {
            LabeledContent("Versión", value: appVersion)

            Link(destination: URL(string: "https://github.com/ruvnet/whispidik")!) {
                Label("Código fuente", systemImage: "chevron.left.forwardslash.chevron.right")
            }

            Button {
                showOnboarding = true
            } label: {
                Label("Ver tutorial de inicio", systemImage: "arrow.counterclockwise")
                    .foregroundStyle(.primary)
            }
        }
    }

    // MARK: Computed

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build   = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

// MARK: - ModelSize

enum ModelSize: String, CaseIterable, Identifiable {
    case tiny   = "tiny"
    case small  = "small"
    case base   = "base"
    case large  = "large-v3"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .tiny:  return "Tiny"
        case .small: return "Small"
        case .base:  return "Base"
        case .large: return "Large v3"
        }
    }

    var description: String {
        switch self {
        case .tiny:  return "~75 MB — más rápido, menos preciso"
        case .small: return "~466 MB — equilibrado (recomendado)"
        case .base:  return "~142 MB — buen equilibrio"
        case .large: return "~626 MB — máxima precisión"
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    SettingsView()
}
#endif
