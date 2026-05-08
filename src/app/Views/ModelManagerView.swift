import SwiftUI

// MARK: - ModelManagerView

/// Shows available WhisperKit models, lets the user download or delete them,
/// and displays a progress indicator while a download is in flight.
struct ModelManagerView: View {

    // MARK: State

    @State private var viewModel = ModelManagerViewModel()
    @Environment(\.dismiss) private var dismiss

    // MARK: Body

    var body: some View {
        NavigationStack {
            List {
                activeModelSection
                availableModelsSection
                storageSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Modelos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .task {
                await viewModel.loadModels()
            }
            .alert("Error", isPresented: $viewModel.showError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(viewModel.errorMessage ?? "Ha ocurrido un error desconocido.")
            }
        }
    }

    // MARK: Sections

    private var activeModelSection: some View {
        Section {
            if let active = viewModel.activeModel {
                ModelRow(
                    model: active,
                    isActive: true,
                    downloadState: viewModel.downloadState(for: active.id),
                    onDownload: { await viewModel.download(active) },
                    onDelete: { await viewModel.delete(active) }
                )
            } else {
                HStack {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    Text("No hay modelo activo. Descarga uno.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Modelo activo")
        }
    }

    private var availableModelsSection: some View {
        Section {
            ForEach(viewModel.availableModels) { model in
                ModelRow(
                    model: model,
                    isActive: viewModel.activeModel?.id == model.id,
                    downloadState: viewModel.downloadState(for: model.id),
                    onDownload: { await viewModel.download(model) },
                    onDelete: { await viewModel.delete(model) }
                )
            }
        } header: {
            Text("Disponibles")
        } footer: {
            Text("Los modelos más grandes ofrecen mayor precisión pero requieren más espacio y pueden ser más lentos en dispositivos antiguos.")
        }
    }

    private var storageSection: some View {
        Section("Almacenamiento") {
            LabeledContent(
                "Espacio utilizado",
                value: viewModel.totalStorageUsed
            )
            LabeledContent(
                "Espacio libre",
                value: viewModel.freeStorage
            )
        }
    }
}

// MARK: - ModelRow

private struct ModelRow: View {

    let model: WhisperModel
    let isActive: Bool
    let downloadState: DownloadState
    let onDownload: () async -> Void
    let onDelete: () async -> Void

    var body: some View {
        HStack(spacing: 14) {
            // Model icon
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(isActive ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.1))
                    .frame(width: 42, height: 42)

                Image(systemName: isActive ? "waveform.circle.fill" : "waveform.circle")
                    .font(.system(size: 22))
                    .foregroundStyle(isActive ? Color.accentColor : .secondary)
            }

            // Name + meta
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(model.displayName)
                        .font(.system(size: 15, weight: .medium))
                    if isActive {
                        Text("Activo")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.accentColor))
                    }
                }

                HStack(spacing: 8) {
                    Text(model.sizeDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text("·")
                        .foregroundStyle(.tertiary)

                    Text(model.accuracyDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            // Action button / progress
            actionView
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var actionView: some View {
        switch downloadState {
        case .notDownloaded:
            Button {
                Task { await onDownload() }
            } label: {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)

        case .downloading(let progress):
            VStack(spacing: 4) {
                CircularProgress(progress: progress)
                    .frame(width: 28, height: 28)
                Text("\(Int(progress * 100))%")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }

        case .downloaded:
            if !isActive {
                Button(role: .destructive) {
                    Task { await onDelete() }
                } label: {
                    Image(systemName: "trash.circle")
                        .font(.system(size: 22))
                        .foregroundStyle(.red.opacity(0.8))
                }
                .buttonStyle(.plain)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.green)
            }
        }
    }
}

// MARK: - CircularProgress

private struct CircularProgress: View {

    let progress: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.2), lineWidth: 3)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut, value: progress)
        }
    }
}

// MARK: - DownloadState

enum DownloadState: Equatable {
    case notDownloaded
    case downloading(Double)  // progress 0–1
    case downloaded
}

// MARK: - WhisperModel

struct WhisperModel: Identifiable, Sendable {
    let id: String
    let displayName: String
    let sizeDescription: String
    let accuracyDescription: String
    let fileSizeBytes: Int64

    static let all: [WhisperModel] = [
        WhisperModel(
            id: "openai_whisper-tiny",
            displayName: "Tiny",
            sizeDescription: "~75 MB",
            accuracyDescription: "Rápido",
            fileSizeBytes: 75_000_000
        ),
        WhisperModel(
            id: "openai_whisper-base",
            displayName: "Base",
            sizeDescription: "~142 MB",
            accuracyDescription: "Equilibrado",
            fileSizeBytes: 142_000_000
        ),
        WhisperModel(
            id: "openai_whisper-small",
            displayName: "Small",
            sizeDescription: "~466 MB",
            accuracyDescription: "Buena precisión",
            fileSizeBytes: 466_000_000
        ),
        WhisperModel(
            id: "openai_whisper-large-v3",
            displayName: "Large v3",
            sizeDescription: "~626 MB",
            accuracyDescription: "Máxima precisión",
            fileSizeBytes: 626_000_000
        )
    ]
}

// MARK: - ModelManagerViewModel

@Observable
final class ModelManagerViewModel {

    // MARK: Exposed state

    var availableModels: [WhisperModel] = WhisperModel.all
    var activeModel: WhisperModel? = nil
    var showError = false
    var errorMessage: String? = nil

    private var downloadStates: [String: DownloadState] = [:]

    // MARK: Computed

    var totalStorageUsed: String {
        let usedBytes = availableModels
            .filter { downloadState(for: $0.id) == .downloaded }
            .reduce(0) { $0 + $1.fileSizeBytes }
        return ByteCountFormatter.string(fromByteCount: usedBytes, countStyle: .file)
    }

    var freeStorage: String {
        let free = (try? URL.applicationSupportDirectory
            .resourceValues(forKeys: [.volumeAvailableCapacityKey])
            .volumeAvailableCapacity) ?? 0
        return ByteCountFormatter.string(
            fromByteCount: Int64(free ?? 0),
            countStyle: .file
        )
    }

    // MARK: Actions

    @MainActor
    func loadModels() async {
        // Determine which models are already downloaded from WhisperKit's cache.
        // In production this would query WhisperKit.modelExists().
        // For now we set the "small" model as the default active model.
        activeModel = availableModels.first { $0.id == "openai_whisper-small" }

        for model in availableModels {
            let isDownloaded = model.id == activeModel?.id
            downloadStates[model.id] = isDownloaded ? .downloaded : .notDownloaded
        }
    }

    @MainActor
    func download(_ model: WhisperModel) async {
        downloadStates[model.id] = .downloading(0)

        do {
            // Simulate a progressive download for demonstration.
            // In production this integrates with WhisperKit.download().
            try await simulateDownload(modelId: model.id)
            downloadStates[model.id] = .downloaded
            activeModel = model
        } catch {
            downloadStates[model.id] = .notDownloaded
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    @MainActor
    func delete(_ model: WhisperModel) async {
        guard activeModel?.id != model.id else { return }
        // In production this removes cached CoreML artefacts.
        downloadStates[model.id] = .notDownloaded
    }

    func downloadState(for modelId: String) -> DownloadState {
        downloadStates[modelId] ?? .notDownloaded
    }

    // MARK: Private

    private func simulateDownload(modelId: String) async throws {
        let steps = 20
        for step in 1...steps {
            try await Task.sleep(for: .milliseconds(80))
            let progress = Double(step) / Double(steps)
            await MainActor.run { [weak self] in
                self?.downloadStates[modelId] = .downloading(progress)
            }
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    ModelManagerView()
}
#endif
