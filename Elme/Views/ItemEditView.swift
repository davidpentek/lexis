import SwiftUI
import SwiftData

/// Szó, fogalom vagy kifejezés szerkesztése / felvétele.
struct ItemEditView: View {
    let item: Item?
    let defaultKind: ItemKind
    var prefillTerm: String = ""
    var prefillSynonyms: [String] = []
    var prefillDefinition: String = ""

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var kind: ItemKind = .word
    @State private var term = ""
    @State private var definition = ""
    @State private var synonyms = ""
    @State private var example = ""
    @State private var plainSentence = ""
    @State private var heardIn = ""
    @State private var filling = false
    @State private var errorText: String?
    @State private var loaded = false

    private var canSave: Bool {
        let hasTerm = !term.trimmingCharacters(in: .whitespaces).isEmpty
        // Kifejezés jelentés nélkül is menthető (később kiegészíthető).
        if kind == .expression { return hasTerm }
        return hasTerm && !definition.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if kind != .expression {
                        Picker("Típus", selection: $kind) {
                            Text("Szó").tag(ItemKind.word)
                            Text("Fogalom").tag(ItemKind.concept)
                        }
                        .pickerStyle(.segmented)
                    }
                    TextField(kind.label, text: $term, axis: .vertical)
                        .font(Theme.word(22))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                if kind != .concept || Keychain.hasKey {
                    Section {
                        Button {
                            Task { await fill() }
                        } label: {
                            HStack {
                                Label(Keychain.hasKey ? "Kitöltés AI-val" : "Jelentés a Wikiszótárból",
                                      systemImage: Keychain.hasKey ? "sparkles" : "globe")
                                if filling { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(term.trimmingCharacters(in: .whitespaces).isEmpty || filling)
                        if let errorText {
                            Text(errorText).font(.footnote).foregroundStyle(.orange)
                        }
                    } footer: {
                        Text("A generált mezőket mentés előtt nézd át és javítsd, ha kell.")
                    }
                }

                Section("Jelentés") {
                    TextField("A szó nélkül, 1 mondatban", text: $definition, axis: .vertical)
                        .lineLimit(2...5)
                }

                if kind == .expression {
                    Section("Hol hallottad?") {
                        TextField("Pl. meeting, podcast, egy könyvben", text: $heardIn, axis: .vertical)
                    }
                }

                Section {
                    TextField("vesszővel elválasztva", text: $synonyms, axis: .vertical)
                } header: {
                    Text(kind == .expression ? "Hasonló kifejezések" : "Rokon értelmű szavak")
                }

                Section("Példamondat") {
                    TextField("Természetes használat", text: $example, axis: .vertical)
                }

                if kind != .concept {
                    Section {
                        TextField("Második mondat, benne a szóval", text: $plainSentence, axis: .vertical)
                    } header: {
                        Text("Hiányzó szó – gyakorló mondat")
                    } footer: {
                        Text("A Hiányzó szó feladatban ebből (vagy a példamondatból) takarjuk ki a szót. Ha egyikben sincs benne a szó és van API-kulcs, az app generál egyet.")
                    }
                }
            }
            .navigationTitle(item == nil ? "Új \(kind.label.lowercased())" : "Szerkesztés")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Mégse") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Mentés") { save() }.disabled(!canSave)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        kind = defaultKind == .person ? .word : defaultKind
        term = prefillTerm
        synonyms = prefillSynonyms.joined(separator: ", ")
        definition = prefillDefinition
        guard let item else { return }
        kind = item.kind
        term = item.term
        definition = item.definition
        synonyms = item.synonyms.joined(separator: ", ")
        example = item.example
        plainSentence = item.plainSentence
        heardIn = item.heardIn
    }

    @MainActor
    private func fill() async {
        errorText = nil
        filling = true
        defer { filling = false }
        guard let found = await MeaningFinder.find(term: term.trimmingCharacters(in: .whitespaces), kind: kind) else {
            errorText = "Nem találtam jelentést. Írd be magad, vagy ellenőrizd az internetkapcsolatot."
            return
        }
        definition = found.definition
        if synonyms.trimmingCharacters(in: .whitespaces).isEmpty || kind == .expression {
            synonyms = found.synonyms.joined(separator: ", ")
        }
        if !found.example.isEmpty { example = found.example }
        if kind != .concept, !found.plainSentence.isEmpty {
            plainSentence = found.plainSentence
        }
    }

    private func save() {
        let target: Item
        if let item {
            target = item
        } else {
            target = Item(kind: kind, term: "")
            target.source = defaultKind == .expression ? "hallott" : (prefillTerm.isEmpty ? "saját" : "szótár")
            context.insert(target)
        }
        target.kind = kind
        target.term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        target.definition = definition.trimmingCharacters(in: .whitespacesAndNewlines)
        target.synonyms = TextTools.list(from: synonyms)
        target.example = example.trimmingCharacters(in: .whitespacesAndNewlines)
        target.plainSentence = kind == .concept ? "" : plainSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        target.heardIn = heardIn.trimmingCharacters(in: .whitespacesAndNewlines)
        target.ensureCards(in: context)
        // Ami a típus miatt már nem kell (pl. fogalomnál a Mondd másképp), törlődik.
        let required = Set(target.requiredCardKinds.map(\.rawValue))
        for card in target.cards where !required.contains(card.kindRaw) && card.reps == 0 {
            context.delete(card)
        }
        try? context.save()
        dismiss()
    }
}
