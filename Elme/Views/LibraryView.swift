import SwiftUI
import SwiftData

struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Item.term) private var items: [Item]

    @State private var filter: Filter = .all
    @State private var search = ""
    @State private var editing: Item?
    @State private var creating = false

    enum Filter: String, CaseIterable, Identifiable {
        case all = "Mind", words = "Szavak", concepts = "Fogalmak"
        var id: String { rawValue }
    }

    private var visible: [Item] {
        items.filter { item in
            switch filter {
            case .all: return item.kind == .word || item.kind == .concept
            case .words: return item.kind == .word
            case .concepts: return item.kind == .concept
            }
        }
        .filter { search.isEmpty || $0.term.localizedCaseInsensitiveContains(search)
            || $0.definition.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack {
            List {
                Picker("Szűrő", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)

                ForEach(visible) { item in
                    Button {
                        editing = item
                    } label: {
                        row(item)
                    }
                    .foregroundStyle(.primary)
                }
                .onDelete(perform: delete)
            }
            .listStyle(.plain)
            .searchable(text: $search, prompt: "Keresés")
            .navigationTitle("Könyvtár")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { creating = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $creating) {
                ItemEditView(item: nil, defaultKind: filter == .concepts ? .concept : .word)
            }
            .sheet(item: $editing) { ItemEditView(item: $0, defaultKind: $0.kind) }
        }
    }

    private func row(_ item: Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.term).font(Theme.word(20))
                if item.kind == .concept {
                    Text("fogalom")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().stroke(Color.secondary.opacity(0.4)))
                }
                Spacer()
                Text(status(item))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(item.definition)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(.vertical, 4)
    }

    private func status(_ item: Item) -> String {
        guard let recall = item.cards.first(where: { $0.kind == .recall }) else { return "" }
        if recall.reps == 0 { return "új" }
        return recall.due.relativeDue
    }

    private func delete(at offsets: IndexSet) {
        let current = visible
        for index in offsets { context.delete(current[index]) }
        try? context.save()
    }
}

