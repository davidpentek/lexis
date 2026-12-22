import SwiftUI
import SwiftData

/// 60 másodperces folyékonysági sprint. A végén nemcsak megszámolja a szavakat:
/// ellenőrzi a szabályt (betű, végződés, szinonima) és hogy létező szó-e; AI-kulccsal a szófajt és a kategóriát is.
struct FluencySprintView: View {
    let task: WarmupTask
    /// A feladatnak megfelelő (elfogadott) szavak.
    let onFinish: ([String]) -> Void

    @Query private var runs: [FluencyRun]

    private enum Phase { case ready, running, checking, done }

    enum Verdict: Equatable {
        case valid
        /// Nem a kért betűvel kezdődik / nem a kért végződésű.
        case wrongForm
        /// Nincs a szótárban (AI nélkül nem számoljuk; lehet ragozott alak is).
        case unknown
        /// Az AI szerint nem felel meg a feladatnak.
        case rejected
    }

    struct Entry: Identifiable {
        let id = UUID()
        let text: String
        var verdict: Verdict
        var note: String?
    }

    @State private var phase: Phase = .ready
    @State private var remaining = 60
    @State private var entries: [Entry] = []
    @State private var input = ""
    @State private var aiChecked = false
    @FocusState private var focused: Bool

    private var prompt: String { task.prompt }
    private var validWords: [String] { entries.filter { $0.verdict == .valid }.map(\.text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionLabel("60 másodperc").padding(.top, 24)
            Text(prompt)
                .font(Theme.word(30))
                .fixedSize(horizontal: false, vertical: true)

            switch phase {
            case .ready: ready
            case .running: running
            case .checking:
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Ellenőrzöm a szavakat…").foregroundStyle(.secondary)
                }
            case .done: done
            }
        }
        .padding(Theme.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task(id: phase) {
            guard phase == .running else { return }
            while remaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                remaining -= 1
            }
            // Külön Task, hogy a fázisváltás ne szakítsa meg az ellenőrzést.
            Task { await finish() }
        }
    }

    // MARK: Fázisok

    private var ready: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Írj minél több szót. Minden szó után nyomj Entert. Csak a feladatnak megfelelő szavak számítanak.")
                .font(Theme.body(18))
                .foregroundStyle(.secondary)
            if let average {
                Text("Hasonló feladatoknál (\(task.kind.label)) eddig átlagosan \(average) szó.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            PrimaryButton(title: "Start", systemImage: "timer") {
                phase = .running
                focused = true
            }
            Button("Kihagyás") { onFinish([]) }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    private var running: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(remaining)")
                    .font(.system(size: 44, weight: .semibold, design: .serif).monospacedDigit())
                    .foregroundStyle(remaining <= 10 ? Color.red : Color.primary)
                Text("mp").foregroundStyle(.secondary)
                Spacer()
                Text("\(validWords.count) szó")
                    .font(Theme.word(24))
                    .contentTransition(.numericText())
            }
            TextField("Következő szó…", text: $input)
                .font(Theme.body(22))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .submitLabel(.next)
                .onSubmit(add)
            Divider()
            ScrollView {
                FlowList(entries.map { chip($0) })
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            PrimaryButton(title: "Kész") {
                Task { await finish() }
            }
        }
    }

    private var done: some View {
        let rejected = entries.filter { $0.verdict != .valid }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(validWords.count)").font(Theme.word(56))
                    Text(entries.count == validWords.count ? "szó" : "/ \(entries.count) szó elfogadva")
                        .font(Theme.body(20))
                        .foregroundStyle(.secondary)
                    Spacer()
                    PointsBadge(points: validWords.count, max: 0)
                }
                if let average, validWords.count > average {
                    Label("Átlag felett: a hasonló feladatoknál eddig átlagosan \(average) szó.", systemImage: "arrow.up.right")
                        .foregroundStyle(.orange)
                } else if let average {
                    Text("Hasonló feladatoknál eddig átlagosan \(average) szó.").foregroundStyle(.secondary)
                }

                Text(checkNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if !validWords.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Elfogadva")
                        FlowList(entries.filter { $0.verdict == .valid }.map { chip($0) })
                    }
                }

                if !rejected.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Nem számolt szavak")
                        ForEach(rejected) { entry in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: Self.style(for: entry.verdict).icon)
                                    .foregroundStyle(Self.style(for: entry.verdict).color)
                                Text(entry.text).font(.subheadline.weight(.medium))
                                Text(reason(for: entry))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                PrimaryButton(title: "Tovább") { onFinish(validWords) }
                    .padding(.top, 8)
            }
        }
    }

    private var checkNote: String {
        if aiChecked {
            return "Az AI ellenőrizte, hogy a szavak megfelelnek-e a feladatnak (betű, szófaj, kategória)."
        }
        switch task.kind {
        case .letter:
            return "A kezdőbetűt és azt ellenőriztem, hogy a szó szerepel-e a szótárban. A szófajt csak AI-kulccsal tudom nézni."
        case .ending:
            return "A végződést és azt ellenőriztem, hogy a szó szerepel-e a szótárban. A szófajt csak AI-kulccsal tudom nézni."
        case .synonyms:
            return "A szinonimaszótár alapján ellenőriztem. Ami nincs benne, attól még lehet jó: azt csak AI-kulccsal tudom elfogadni."
        case .category:
            return "Azt ellenőriztem, hogy a szó szerepel-e a szótárban. Azt, hogy a kategóriába illik-e, csak AI-kulccsal tudom nézni."
        case .oddOneOut:
            return ""
        }
    }

    private func chip(_ entry: Entry) -> AnyView {
        let style = Self.style(for: entry.verdict)
        return AnyView(
            Label(entry.text, systemImage: style.icon)
                .font(.subheadline)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(style.color.opacity(0.12)))
                .foregroundStyle(style.color)
        )
    }

    private static func style(for verdict: Verdict) -> (icon: String, color: Color) {
        switch verdict {
        case .valid: return ("checkmark", .green)
        case .wrongForm: return ("textformat.abc", .red)
        case .unknown: return ("questionmark", .secondary)
        case .rejected: return ("xmark", .red)
        }
    }

    private func reason(for entry: Entry) -> String {
        if let note = entry.note, !note.isEmpty { return note }
        switch entry.verdict {
        case .wrongForm:
            if let letter = task.letter { return "nem „\(letter)” betűvel kezdődik" }
            return "nem " + task.endings.map { "-\($0)" }.joined(separator: "/") + " végű"
        case .unknown: return "nincs a szótárban (lehet ragozott alak vagy elírás)"
        case .rejected: return "nem felel meg a feladatnak"
        case .valid: return ""
        }
    }

    // MARK: Logika

    private func add() {
        let word = TextTools.normalize(input)
        input = ""
        focused = true
        guard !word.isEmpty, !entries.contains(where: { $0.text == word }) else { return }
        withAnimation {
            entries.insert(Entry(text: word, verdict: localVerdict(for: word)), at: 0)
        }
    }

    /// Gépies ellenőrzés: kezdőbetű / végződés, szótár, illetve a szinonimaszótár.
    private func localVerdict(for word: String) -> Verdict {
        if let letter = task.letter, !startsWith(word, letter: letter) { return .wrongForm }
        if !task.endings.isEmpty, !task.endings.contains(where: { word.hasSuffix($0) }) { return .wrongForm }
        if let base = task.synonymOf {
            let related = Set((Thesaurus.shared.allSynonyms(for: base) + Thesaurus.shared.appearsIn(base))
                .map(Thesaurus.clean))
            if related.contains(where: { TextTools.match(answer: word, expected: $0) != .wrong }) { return .valid }
            return .unknown
        }
        return Thesaurus.shared.isKnownWord(word) ? .valid : .unknown
    }

    /// A magyar kettős betűk önálló betűk: az „s” betűs feladatba nem számít az „sz”, és fordítva.
    private func startsWith(_ word: String, letter: String) -> Bool {
        guard word.hasPrefix(letter) else { return false }
        let digraphs = ["cs", "dz", "gy", "ly", "ny", "sz", "ty", "zs"]
        if letter.count == 1 {
            return !digraphs.contains { $0.hasPrefix(letter) && word.hasPrefix($0) }
        }
        return true
    }

    @MainActor
    private func finish() async {
        guard phase == .running else { return }
        focused = false

        if !entries.isEmpty, let client = try? AIClient.fromSettings() {
            withAnimation { phase = .checking }
            let judgements = try? await client.judgeFluency(prompt: prompt, words: entries.map(\.text))
            if let judgements {
                for index in entries.indices {
                    let word = entries[index].text
                    guard let judgement = judgements.first(where: { TextTools.normalize($0.word) == word }) else { continue }
                    // A kezdőbetű szabálya gépiesen is biztos; azt az AI nem bírálhatja felül.
                    if entries[index].verdict == .wrongForm { continue }
                    entries[index].verdict = judgement.fits ? .valid : .rejected
                    entries[index].note = judgement.fits ? nil : judgement.note
                }
                aiChecked = true
            }
        }
        withAnimation { phase = .done }
    }

    /// Átlagos szószám az azonos típusú, nem kihagyott feladatoknál.
    private var average: Int? {
        let same = runs.filter { $0.kindRaw == task.kind.rawValue && $0.prompt != prompt && $0.count > 0 }
        guard !same.isEmpty else { return nil }
        return Int((Double(same.reduce(0) { $0 + $1.count }) / Double(same.count)).rounded())
    }
}
