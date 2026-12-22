import SwiftUI
import SwiftData

/// Kifejezések: gyors felírás a hétköznapokból, később (vagy AI-val azonnal) kiegészítve.
struct ExpressionsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Item.createdAt, order: .reverse) private var items: [Item]

    @State private var newTerm = ""
    @State private var newHeardIn = ""
    @State private var editing: Item?
    @State private var filling: Set<UUID> = []
    @State private var notFound: Set<UUID> = []
    @State private var triedPending = false
    @State private var search = ""
    @FocusState private var focused: Bool

    private var expressions: [Item] {
        items.filter { $0.kind == .expression }
            .filter { search.isEmpty || $0.term.localizedCaseInsensitiveContains(search)
                || $0.definition.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    quickAdd
                } footer: {
                    Text(Keychain.hasKey
                         ? "A jelentést és a példamondatot rögtön kitölti az AI (ha nem sikerül, a Wikiszótár). Utána átnézheted."
                         : "A jelentést rögtön kikeresi a Wikiszótárból. Ha nem talál, koppints rá, és írd be magad.")
                }

                let pending = expressions.filter { !$0.isComplete }
                if !pending.isEmpty {
                    Section {
                        ForEach(pending) { row($0) }
                            .onDelete { delete(pending, at: $0) }
                    } header: {
                        HStack {
                            Text("Kiegészítésre vár")
                            Spacer()
                            Button("Jelentés keresése") {
                                Task { for item in pending { await autoFill(item) } }
                            }
                            .font(.caption.weight(.semibold))
                            .disabled(!filling.isEmpty)
                        }
                    }
                }

                let ready = expressions.filter { $0.isComplete }
                Section(ready.isEmpty ? "" : "Gyakorlásban (\(ready.count))") {
                    if ready.isEmpty && pending.isEmpty {
                        Text("Még nincs felírt kifejezés. Ha hallasz egy szép fordulatot, amit nehezen hívnál elő, írd fel ide.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(ready) { row($0) }
                        .onDelete { delete(ready, at: $0) }
                }
            }
            .searchable(text: $search, prompt: "Keresés")
            .navigationTitle("Kifejezések")
            .sheet(item: $editing) { ItemEditView(item: $0, defaultKind: .expression) }
            .task {
                // Induláskor egyszer megpróbálja kitölteni a korábban jelentés nélkül felírtakat.
                guard !triedPending else { return }
                triedPending = true
                for item in items where item.kind == .expression && !item.isComplete {
                    await autoFill(item)
                }
            }
        }
    }

    // MARK: Gyors felírás

    private var quickAdd: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Új kifejezés, amit hallottál…", text: $newTerm, axis: .vertical)
                .font(Theme.body(20))
                .focused($focused)
                .submitLabel(.done)
            TextField("Hol hallottad? (nem kötelező)", text: $newHeardIn)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button {
                    addExpression()
                } label: {
                    Label("Felírás", systemImage: "plus.circle.fill")
                        .font(.headline)
                }
                .buttonStyle(.borderedProminent)
                .disabled(newTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.vertical, 6)
    }

    private func row(_ item: Item) -> some View {
        Button {
            editing = item
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.term).font(Theme.word(19))
                    Spacer()
                    if filling.contains(item.id) {
                        ProgressView()
                    } else if !item.isComplete {
                        Text(notFound.contains(item.id) ? "nem találtam jelentést" : "jelentés hiányzik")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                    } else if let recall = item.cards.first(where: { $0.kind == .recall }) {
                        Text(recall.reps == 0 ? "új" : recall.due.relativeDue)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if item.isComplete {
                    Text(item.definition)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if !item.heardIn.isEmpty {
                    Label(item.heardIn, systemImage: "ear")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
        }
        .foregroundStyle(.primary)
    }

    // MARK: Műveletek

    private func addExpression() {
        let term = newTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        let item = Item(kind: .expression, term: term, source: "hallott")
        item.heardIn = newHeardIn.trimmingCharacters(in: .whitespacesAndNewlines)
        context.insert(item)
        try? context.save()
        newTerm = ""
        newHeardIn = ""
        focused = false
        Task { await autoFill(item) }
    }

    @MainActor
    private func autoFill(_ item: Item) async {
        guard !item.isComplete, !filling.contains(item.id) else { return }
        filling.insert(item.id)
        defer { filling.remove(item.id) }
        guard let found = await MeaningFinder.find(term: item.term, kind: .expression) else {
            notFound.insert(item.id)
            return
        }
        notFound.remove(item.id)
        item.definition = found.definition
        if item.synonyms.isEmpty { item.synonyms = found.synonyms }
        if item.example.isEmpty { item.example = found.example }
        if item.plainSentence.isEmpty { item.plainSentence = found.plainSentence }
        item.ensureCards(in: context)
        try? context.save()
    }

    private func delete(_ list: [Item], at offsets: IndexSet) {
        for index in offsets { context.delete(list[index]) }
        try? context.save()
    }
}
