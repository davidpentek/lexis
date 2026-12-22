import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @AppStorage(SettingsKey.dailyMinutes) private var dailyMinutes = DailyBudget.defaultMinutes
    @AppStorage(SettingsKey.reminderEnabled) private var reminderEnabled = false
    @AppStorage(SettingsKey.reminderTime) private var reminderTime = Reminder.defaultTime
    @AppStorage(SettingsKey.aiProvider) private var providerRaw = AIProvider.gemini.rawValue
    @AppStorage(SettingsKey.geminiModel) private var geminiModel = AIProvider.gemini.defaultModel
    @AppStorage(SettingsKey.claudeModel) private var claudeModel = AIProvider.claude.defaultModel

    @State private var apiKey = ""
    @State private var keyVersion = 0
    @State private var testResult: String?
    @State private var testing = false
    @State private var reminderDenied = false
    @State private var seedAdded = false
    @State private var generating = false
    @State private var generationResult: String?
    @State private var modelList: [String] = GeminiModels.cached
    @State private var loadingModels = false

    private var provider: AIProvider { AIProvider(rawValue: providerRaw) ?? .gemini }

    /// A keyVersion csak arra kell, hogy mentés/törlés után újrarajzoljon.
    private var keySaved: Bool {
        _ = keyVersion
        return Keychain.load(account: provider.keyAccount) != nil
    }

    private var modelBinding: Binding<String> {
        provider == .gemini ? $geminiModel : $claudeModel
    }

    private var reminderDate: Binding<Date> {
        Binding(
            get: { Date(timeIntervalSinceReferenceDate: reminderTime) },
            set: { reminderTime = $0.timeIntervalSinceReferenceDate }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                trainingSection
                reminderSection
                aiSection
                dataSection
            }
            .navigationTitle("Beállítások")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kész") { dismiss() }
                }
            }
        }
    }

    // MARK: Napi tréning

    private var trainingSection: some View {
        Section {
            Picker("Napi időkeret", selection: $dailyMinutes) {
                ForEach(DailyBudget.options, id: \.self) { Text("\($0) perc").tag($0) }
            }
            .pickerStyle(.segmented)

            let plan = SessionPlan.forMinutes(dailyMinutes)
            VStack(alignment: .leading, spacing: 6) {
                planRow("Bemelegítés", "\(plan.warmupRounds) × 60 mp")
                planRow("Memóriajáték", "\(plan.memoryRounds) kör")
                planRow("Ismétlés (65%)", "\(plan.reviewCap) feladat")
                planRow("Új szó (35%)", "\(plan.newCap) szó")
            }
            .font(.subheadline)
            .padding(.vertical, 4)
        } header: {
            Text("Napi tréning")
        } footer: {
            Text("Az arány fix: ha több ismétlés esedékes, a legsürgősebbek jönnek, a többi kivár. Egy szó ismétlésekor váltakozik a feladat: meghatározás, szinonimák, Mondd másképp.")
        }
    }

    private func planRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value)
        }
    }

    // MARK: Emlékeztető

    private var reminderSection: some View {
        Section {
            Toggle("Napi emlékeztető", isOn: $reminderEnabled)
            if reminderEnabled {
                DatePicker("Időpont", selection: reminderDate, displayedComponents: .hourAndMinute)
            }
            if reminderDenied {
                Text("Az értesítések le vannak tiltva. A Beállítások appban engedélyezheted őket.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Emlékeztető")
        }
        .onChange(of: reminderEnabled) { _, _ in Task { await updateReminder() } }
        .onChange(of: reminderTime) { _, _ in Task { await updateReminder() } }
    }

    @MainActor
    private func updateReminder() async {
        guard reminderEnabled else {
            Reminder.cancel()
            reminderDenied = false
            return
        }
        let ok = await Reminder.schedule(at: Date(timeIntervalSinceReferenceDate: reminderTime))
        reminderDenied = !ok
        if !ok { reminderEnabled = false }
    }

    // MARK: AI

    private var aiSection: some View {
        Section {
            Picker("Szolgáltató", selection: $providerRaw) {
                ForEach(AIProvider.allCases) { Text($0.label).tag($0.rawValue) }
            }
            .onChange(of: providerRaw) { _, _ in
                testResult = nil
                apiKey = ""
            }

            if keySaved {
                HStack {
                    Label("\(provider.shortLabel)-kulcs mentve", systemImage: "checkmark.seal")
                    Spacer()
                    Button("Törlés", role: .destructive) {
                        Keychain.delete(account: provider.keyAccount)
                        keyVersion += 1
                        testResult = nil
                    }
                }
            } else {
                SecureField(provider.keyPlaceholder, text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Kulcs mentése") {
                    Keychain.save(apiKey, account: provider.keyAccount)
                    apiKey = ""
                    keyVersion += 1
                    if provider == .gemini { Task { await loadModels() } }
                }
                .disabled(apiKey.trimmingCharacters(in: .whitespaces).isEmpty)
                Link(destination: provider.keyHelpURL) {
                    Label(provider == .gemini ? "Ingyenes kulcs: Google AI Studio" : "Kulcs: Anthropic Console",
                          systemImage: "arrow.up.right.square")
                        .font(.subheadline)
                }
            }

            if provider == .gemini && !modelList.isEmpty {
                Picker("Modell", selection: $geminiModel) {
                    ForEach(modelOptions, id: \.self) { name in
                        Text(name).font(.system(.subheadline, design: .monospaced)).tag(name)
                    }
                }
                .pickerStyle(.navigationLink)
            } else {
                HStack {
                    Text("Modell").foregroundStyle(.secondary)
                    TextField(provider.defaultModel, text: modelBinding)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                        .font(.system(.subheadline, design: .monospaced))
                }
            }
            if provider == .gemini && keySaved {
                Button {
                    Task { await loadModels() }
                } label: {
                    HStack {
                        Text(modelList.isEmpty ? "Elérhető modellek lekérése" : "Modellek listájának frissítése")
                        if loadingModels { Spacer(); ProgressView() }
                    }
                }
                .disabled(loadingModels)
            }

            if keySaved {
                Button {
                    Task { await test() }
                } label: {
                    HStack {
                        Text("Kapcsolat tesztelése")
                        if testing { Spacer(); ProgressView() }
                    }
                }
                .disabled(testing)
            }
            if let testResult {
                Text(testResult).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("AI-ellenőrzés")
        } footer: {
            Text(provider == .gemini
                 ? "A Gemini ingyenes kerete napi több száz ellenőrzésre elég, bankkártya nélkül. Az ingyenes keretben a Google felhasználhatja a beküldött gyakorló szavakat és mondatokat a modelljei fejlesztésére. A kulcs a Keychainben tárolódik."
                 : "A Claude API használat alapján fizetős, a claude.ai-előfizetéstől függetlenül. A kulcs a Keychainben tárolódik.")
        }
    }

    /// A lista mindig tartalmazza az épp beállított modellt is.
    private var modelOptions: [String] {
        modelList.contains(geminiModel) ? modelList : [geminiModel] + modelList
    }

    @MainActor
    private func loadModels() async {
        guard let key = Keychain.load(account: AIProvider.gemini.keyAccount) else { return }
        loadingModels = true
        defer { loadingModels = false }
        do {
            modelList = try await GeminiModels.fetch(apiKey: key)
            if !modelList.contains(geminiModel), let first = modelList.first {
                geminiModel = first
            }
        } catch {
            testResult = error.localizedDescription
        }
    }

    @MainActor
    private func test() async {
        testing = true
        defer { testing = false }
        do {
            let client = try AIClient.fromSettings()
            let reply = try await client.ping()
            let used = AIClient.lastUsedModel ?? client.model
            testResult = used == client.model
                ? "Működik (\(client.provider.shortLabel), \(used))."
                : "A(z) \(client.model) most nem válaszolt, a tartalék \(used) működik. Az app ilyenkor magától vált."
            _ = reply
        } catch {
            testResult = error.localizedDescription
        }
    }

    // MARK: Adatok

    private var dataSection: some View {
        Section {
            Button {
                Task { await generateWords() }
            } label: {
                HStack {
                    Text("Új szavak generálása most")
                    if generating { Spacer(); ProgressView() }
                }
            }
            .disabled(generating)
            if let generationResult {
                Text(generationResult).font(.footnote).foregroundStyle(.secondary)
            }

            Button("Kezdő szólista visszatöltése") {
                Seed.install(in: context)
                seedAdded = true
            }
            if seedAdded {
                Text("A hiányzó kezdő elemek visszakerültek.").font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Szavak és adatok")
        } footer: {
            Text("Ha fogy a gyakorolatlan szó, az app magától választ újakat a beépített szinonimaszótárból; a jelentést az AI írja hozzá (kulcs nélkül a Wikiszótárból jön). Minden adat csak ezen a telefonon van tárolva.")
        }
    }

    @MainActor
    private func generateWords() async {
        generating = true
        defer { generating = false }
        let report = await WordSupply.generate(count: WordSupply.batchSize, in: context)
        generationResult = report.message
    }
}
