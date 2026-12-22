import SwiftUI
import SwiftData

/// Szótár: bármely magyar szó keresése. Offline szólista és szinonimaszótár,
/// meghatározás a Wikiszótárból (internet) vagy AI-val.
struct DictionaryView: View {
    @State private var query = ""
    @State private var results: [String] = []
    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if query.isEmpty {
                    Section {
                        Text("Írj be egy szót. A szólista (~79 ezer szó) és a szinonimaszótár (~19 ezer címszó) a telefonon van; a meghatározás a Wikiszótárból jön, ha van internet.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else if results.isEmpty {
                    Section {
                        NavigationLink(value: query.trimmingCharacters(in: .whitespaces).lowercased()) {
                            Label("„\(query)” megnyitása", systemImage: "magnifyingglass")
                        }
                    } footer: {
                        Text("Nincs a helyi szólistában, de a Wikiszótárban vagy AI-val még kereshetsz rá.")
                    }
                } else {
                    ForEach(results, id: \.self) { word in
                        NavigationLink(value: word) {
                            HStack {
                                Text(word).font(Theme.body(18))
                                Spacer()
                                if Thesaurus.shared.contains(word) {
                                    Image(systemName: "text.book.closed")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Keresés a szótárban")
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .onChange(of: query) { _, newValue in
                results = Thesaurus.shared.search(newValue)
            }
            .navigationTitle("Szótár")
            .navigationDestination(for: String.self) { word in
                WordDetailView(word: word) { path.append($0) }
            }
        }
    }
}

// MARK: - Szócikk

struct WordDetailView: View {
    let word: String
    let open: (String) -> Void

    @Environment(\.modelContext) private var context
    @Query private var items: [Item]

    @State private var wiki: String?
    @State private var wikiState: LoadState = .idle
    @State private var aiFill: WordFill?
    @State private var aiLoading = false
    @State private var aiError: String?
    @State private var adding = false

    enum LoadState { case idle, loading, done, failed }

    private var senses: [[String]] { Thesaurus.shared.senses(for: word) }
    private var appearsIn: [String] {
        Thesaurus.shared.appearsIn(word).filter { $0 != word }.prefix(30).map { $0 }
    }
    private var existing: Item? {
        items.first { TextTools.normalize($0.term) == TextTools.normalize(word) && $0.kind != .person }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(word).font(Theme.word(36))
                    Text("\(TextTools.syllableCount(word)) szótag")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    addButton
                }
                .padding(.vertical, 6)
            }

            definitionSection

            if !senses.isEmpty {
                Section("Rokon értelmű szavak") {
                    ForEach(senses.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 6) {
                            if senses.count > 1 {
                                Text("\(index + 1). jelentés").font(.caption).foregroundStyle(.secondary)
                            }
                            FlowList(senses[index].map { chip($0) })
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            if !appearsIn.isEmpty {
                Section("Rokon szóként szerepel itt is") {
                    FlowList(appearsIn.map { chip($0) })
                        .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle(word)
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadWiki() }
        .sheet(isPresented: $adding) {
            ItemEditView(item: nil, defaultKind: .word, prefillTerm: word,
                         prefillSynonyms: Array(Thesaurus.shared.allSynonyms(for: word).map(Thesaurus.clean).prefix(6)),
                         prefillDefinition: aiFill?.definition ?? "")
        }
    }

    // MARK: Részek

    @ViewBuilder
    private var addButton: some View {
        if let existing {
            Label(existing.kind == .expression ? "Már a kifejezéseid között van" : "Már gyakorlod",
                  systemImage: "checkmark.circle")
                .font(.subheadline)
                .foregroundStyle(.green)
        } else {
            Button {
                adding = true
            } label: {
                Label("Hozzáadás a gyakorláshoz", systemImage: "plus.circle")
                    .font(.subheadline.weight(.medium))
            }
            .buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    private var definitionSection: some View {
        Section {
            switch wikiState {
            case .idle, .loading:
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Wikiszótár…").foregroundStyle(.secondary)
                }
            case .done:
                if let wiki {
                    Text(wiki)
                        .font(Theme.body(16))
                        .textSelection(.enabled)
                } else {
                    Text("Nincs szócikk a Wikiszótárban.").foregroundStyle(.secondary)
                }
            case .failed:
                Text("A Wikiszótár most nem érhető el.").foregroundStyle(.secondary)
            }

            if let url = Wiktionary.pageURL(for: word) {
                Link(destination: url) {
                    Label("Teljes szócikk a Wikiszótárban", systemImage: "safari")
                        .font(.subheadline)
                }
            }

            if let aiFill {
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel("AI-meghatározás")
                    Text(aiFill.definition).font(Theme.body(17))
                    if !aiFill.example.isEmpty {
                        Text("„\(aiFill.example)”").font(Theme.body(15).italic()).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            } else if Keychain.hasKey {
                Button {
                    Task { await loadAI() }
                } label: {
                    HStack {
                        Label("Meghatározás AI-val", systemImage: "sparkles").font(.subheadline)
                        if aiLoading { Spacer(); ProgressView() }
                    }
                }
                .disabled(aiLoading)
                if let aiError {
                    Text(aiError).font(.footnote).foregroundStyle(.orange)
                }
            }
        } header: {
            Text("Jelentés")
        } footer: {
            Text("Wikiszótár: CC BY-SA 4.0")
        }
    }

    private func chip(_ text: String) -> AnyView {
        let target = Thesaurus.clean(text)
        return AnyView(
            Button {
                open(target)
            } label: {
                Text(text)
                    .font(.subheadline)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.accentColor.opacity(0.1)))
            }
            .buttonStyle(.plain)
        )
    }

    // MARK: Betöltés

    @MainActor
    private func loadWiki() async {
        guard wikiState == .idle else { return }
        wikiState = .loading
        do {
            wiki = try await Wiktionary.extract(for: word)
            wikiState = .done
        } catch {
            wikiState = .failed
        }
    }

    @MainActor
    private func loadAI() async {
        guard let client = try? AIClient.fromSettings() else { return }
        aiLoading = true
        aiError = nil
        defer { aiLoading = false }
        do {
            aiFill = try await client.fill(term: word, kind: .word)
        } catch {
            aiError = error.localizedDescription
        }
    }
}
