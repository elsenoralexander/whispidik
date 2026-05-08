import SwiftUI
import SwiftData

// MARK: - VocabularyView

/// Displays the user's personal vocabulary learned by Whispidik.
///
/// Features:
///   - Live search / filter by word or category
///   - Swipe-to-delete individual entries
///   - Add a new word manually via sheet
///   - Shows word, category, frequency, and confidence per row
struct VocabularyView: View {

    // MARK: SwiftData

    @Query(sort: \PersistedVocabularyEntry.lastUsedAt, order: .reverse)
    private var entries: [PersistedVocabularyEntry]

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    // MARK: State

    @State private var searchText = ""
    @State private var selectedCategory: VocabCategory? = nil
    @State private var showAddSheet = false
    @State private var newWord = ""
    @State private var newCategory = VocabCategory.custom

    // MARK: Body

    var body: some View {
        NavigationStack {
            Group {
                if filteredEntries.isEmpty {
                    EmptyVocabularyPlaceholder(isFiltered: !searchText.isEmpty || selectedCategory != nil)
                } else {
                    List {
                        ForEach(filteredEntries) { entry in
                            VocabularyRow(entry: entry)
                        }
                        .onDelete(perform: deleteEntries)
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .searchable(text: $searchText, prompt: "Buscar palabra…")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
                ToolbarItem(placement: .bottomBar) {
                    CategoryFilterBar(
                        selected: $selectedCategory,
                        categories: VocabCategory.allCases
                    )
                }
            }
            .navigationTitle("Vocabulario")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showAddSheet) {
                AddWordSheet(
                    word: $newWord,
                    category: $newCategory,
                    onSave: addEntry,
                    onCancel: { showAddSheet = false }
                )
            }
        }
    }

    // MARK: Filtered data

    private var filteredEntries: [PersistedVocabularyEntry] {
        entries.filter { entry in
            let matchesSearch = searchText.isEmpty
                || entry.word.localizedCaseInsensitiveContains(searchText)
            let matchesCategory = selectedCategory == nil
                || entry.category == selectedCategory?.rawValue
            return matchesSearch && matchesCategory
        }
    }

    // MARK: Actions

    private func deleteEntries(at offsets: IndexSet) {
        for offset in offsets {
            modelContext.delete(filteredEntries[offset])
        }
    }

    private func addEntry() {
        guard !newWord.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let entry = PersistedVocabularyEntry(
            word: newWord.trimmingCharacters(in: .whitespaces),
            category: newCategory.rawValue
        )
        modelContext.insert(entry)
        newWord = ""
        newCategory = .custom
        showAddSheet = false
    }
}

// MARK: - VocabularyRow

private struct VocabularyRow: View {

    let entry: PersistedVocabularyEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(entry.word)
                    .font(.system(size: 16, weight: .medium))

                Spacer()

                CategoryBadge(category: entry.category)
            }

            HStack(spacing: 16) {
                Label("\(entry.frequency)x", systemImage: "arrow.trianglehead.counterclockwise")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ConfidenceBar(confidence: entry.confidence)

                Spacer()

                Text(entry.lastUsedAt, style: .relative)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - ConfidenceBar

private struct ConfidenceBar: View {

    let confidence: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.secondary.opacity(0.2))
                RoundedRectangle(cornerRadius: 2)
                    .fill(confidenceColor)
                    .frame(width: geo.size.width * confidence)
            }
        }
        .frame(width: 60, height: 5)
    }

    private var confidenceColor: Color {
        switch confidence {
        case 0.8...: return .green
        case 0.5..<0.8: return .orange
        default: return .red
        }
    }
}

// MARK: - CategoryBadge

private struct CategoryBadge: View {

    let category: String

    var color: Color {
        VocabCategory(rawValue: category)?.color ?? .gray
    }

    var body: some View {
        Text(category)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(color.opacity(0.15))
            )
    }
}

// MARK: - CategoryFilterBar

private struct CategoryFilterBar: View {

    @Binding var selected: VocabCategory?
    let categories: [VocabCategory]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(title: "Todas", isSelected: selected == nil) {
                    selected = nil
                }
                ForEach(categories, id: \.rawValue) { cat in
                    FilterChip(title: cat.displayName, isSelected: selected == cat) {
                        selected = selected == cat ? nil : cat
                    }
                }
            }
            .padding(.horizontal, 4)
        }
    }
}

private struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? .white : .primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(isSelected ? Color.accentColor : Color.secondary.opacity(0.15))
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - AddWordSheet

private struct AddWordSheet: View {

    @Binding var word: String
    @Binding var category: VocabCategory
    let onSave: () -> Void
    let onCancel: () -> Void

    @FocusState private var wordFieldFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("Palabra o frase") {
                    TextField("Ej. Xochimilco", text: $word)
                        .focused($wordFieldFocused)
                        .autocorrectionDisabled()
                }

                Section("Categoría") {
                    Picker("Categoría", selection: $category) {
                        ForEach(VocabCategory.allCases, id: \.rawValue) { cat in
                            Text(cat.displayName).tag(cat)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
            .navigationTitle("Nueva palabra")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { onSave() }
                        .disabled(word.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { wordFieldFocused = true }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - EmptyVocabularyPlaceholder

private struct EmptyVocabularyPlaceholder: View {

    let isFiltered: Bool

    var body: some View {
        ContentUnavailableView(
            isFiltered ? "Sin resultados" : "Sin vocabulario",
            systemImage: isFiltered ? "magnifyingglass" : "book.closed",
            description: Text(
                isFiltered
                    ? "Prueba con otra palabra o categoría."
                    : "Las palabras aprendidas durante el dictado aparecerán aquí."
            )
        )
    }
}

// MARK: - VocabCategory

enum VocabCategory: String, CaseIterable {
    case name       = "name"
    case technical  = "technical"
    case slang      = "slang"
    case custom     = "custom"

    var displayName: String {
        switch self {
        case .name:      return "Nombre"
        case .technical: return "Técnico"
        case .slang:     return "Coloquial"
        case .custom:    return "Personal"
        }
    }

    var color: Color {
        switch self {
        case .name:      return .blue
        case .technical: return .purple
        case .slang:     return .orange
        case .custom:    return .green
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    VocabularyView()
        .modelContainer(for: PersistedVocabularyEntry.self, inMemory: true)
}
#endif
