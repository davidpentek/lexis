import SwiftUI
import SwiftData

struct MemoryResult {
    let pairs: Int
    let moves: Int
    let seconds: Int
    let points: Int
}

/// Párkereső memóriajáték. Szópárok: egy szó és a rokon értelmű párja; Képek: két egyforma ikon.
struct MemoryGameView: View {
    let mode: MemoryMode
    /// nil = kihagyva
    let onFinish: (MemoryResult?) -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: \Item.createdAt) private var items: [Item]
    @Query private var runs: [GameRun]

    @State private var tiles: [Tile] = []
    @State private var faceUp: Set<Int> = []
    @State private var matched: Set<Int> = []
    @State private var moves = 0
    @State private var locked = false
    @State private var startedAt: Date?
    @State private var elapsed = 0
    @State private var result: MemoryResult?

    struct Tile: Identifiable {
        let id: Int
        let pairID: Int
        let text: String?
        let symbol: String?
        let color: Color
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if let result {
                finished(result)
            } else {
                grid
                Spacer(minLength: 0)
                Button("Kihagyás") { onFinish(nil) }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(Theme.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { if tiles.isEmpty { tiles = makeTiles() } }
        .task(id: startedAt) {
            guard startedAt != nil else { return }
            while result == nil && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if let startedAt, result == nil { elapsed = Int(Date().timeIntervalSince(startedAt)) }
            }
        }
    }

    // MARK: Részek

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(mode == .words ? "Keresd a rokon értelmű párokat" : "Keresd a párokat")
                .padding(.top, 20)
            HStack(alignment: .firstTextBaseline) {
                Text(mode.label).font(Theme.word(30))
                Spacer()
                Text("\(matched.count / 2)/\(tiles.count / 2) pár · \(moves) lépés · \(elapsed) mp")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10), count: mode == .words ? 3 : 4)
    }

    private var grid: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(tiles) { tile in
                TileView(tile: tile,
                         isFaceUp: faceUp.contains(tile.id) || matched.contains(tile.id),
                         isMatched: matched.contains(tile.id),
                         isWords: mode == .words)
                    .aspectRatio(mode == .words ? 0.8 : 0.75, contentMode: .fit)
                    .onTapGesture { flip(tile) }
            }
        }
    }

    private func finished(_ result: MemoryResult) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(result.points)").font(Theme.word(56))
                Text("pont").font(Theme.body(20)).foregroundStyle(.secondary)
                Spacer()
            }
            Text("\(result.pairs) pár · \(result.moves) lépés · \(result.seconds) mp")
                .font(Theme.body(18))
            if let best = bestPoints, result.points > best {
                Label("Új egyéni csúcs!", systemImage: "star.fill").foregroundStyle(.orange)
            } else if let best = bestPoints {
                Text("Eddigi legjobb: \(best) pont").foregroundStyle(.secondary)
            }
            Text("A tökéletes játék \(result.pairs) lépés; minden további lépés −2 pont.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            if mode == .words {
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel("A párok")
                    ForEach(pairTexts, id: \.self) { Text($0).font(Theme.body(17)) }
                }
                .padding(.top, 6)
            }
            Spacer()
            PrimaryButton(title: "Tovább") { onFinish(result) }
        }
    }

    private var pairTexts: [String] {
        Dictionary(grouping: tiles, by: \.pairID).values
            .compactMap { group -> String? in
                let texts = group.compactMap(\.text)
                return texts.count == 2 ? "\(texts[0]) ≈ \(texts[1])" : nil
            }
            .sorted()
    }

    private var bestPoints: Int? {
        runs.filter { $0.mode == mode && $0.id != savedRunID }.map(\.points).max()
    }

    @State private var savedRunID: UUID?

    // MARK: Játéklogika

    private func flip(_ tile: Tile) {
        guard !locked, result == nil, !matched.contains(tile.id), !faceUp.contains(tile.id) else { return }
        if startedAt == nil { startedAt = Date() }

        withAnimation(.easeInOut(duration: 0.25)) { _ = faceUp.insert(tile.id) }
        guard faceUp.count == 2 else { return }

        moves += 1
        let open = tiles.filter { faceUp.contains($0.id) }
        if open.count == 2 && open[0].pairID == open[1].pairID {
            withAnimation(.easeInOut(duration: 0.25)) {
                matched.formUnion(faceUp)
                faceUp.removeAll()
            }
            if matched.count == tiles.count { finish() }
        } else {
            locked = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                withAnimation(.easeInOut(duration: 0.25)) { faceUp.removeAll() }
                locked = false
            }
        }
    }

    private func finish() {
        let pairs = tiles.count / 2
        let seconds = startedAt.map { Int(Date().timeIntervalSince($0)) } ?? 0
        let points = Scoring.memory(pairs: pairs, moves: moves)
        let run = GameRun(mode: mode, pairs: pairs, moves: moves, seconds: seconds, points: points)
        context.insert(run)
        try? context.save()
        savedRunID = run.id
        elapsed = seconds
        withAnimation { result = MemoryResult(pairs: pairs, moves: moves, seconds: seconds, points: points) }
    }

    // MARK: Kártyák előállítása

    private func makeTiles() -> [Tile] {
        var result: [Tile] = []
        switch mode {
        case .words:
            for (index, pair) in wordPairs().enumerated() {
                result.append(Tile(id: index * 2, pairID: index, text: pair.0, symbol: nil, color: .primary))
                result.append(Tile(id: index * 2 + 1, pairID: index, text: pair.1, symbol: nil, color: .primary))
            }
        case .images:
            let colors: [Color] = [.red, .orange, .yellow, .green, .mint, .teal, .blue, .indigo, .purple, .pink, .brown]
            let symbols = Array(Self.symbols.shuffled().prefix(mode.pairs))
            for (index, symbol) in symbols.enumerated() {
                let color = colors[index % colors.count]
                result.append(Tile(id: index * 2, pairID: index, text: nil, symbol: symbol, color: color))
                result.append(Tile(id: index * 2 + 1, pairID: index, text: nil, symbol: symbol, color: color))
            }
        }
        return result.shuffled()
    }

    /// Szó ≈ szinonima párok: előbb a saját, már tanult szavakból, aztán a szótárból pótolva.
    private func wordPairs() -> [(String, String)] {
        var pairs: [(String, String)] = []
        var used = Set<String>()

        func add(_ a: String, _ b: String) {
            let ka = Thesaurus.clean(a), kb = Thesaurus.clean(b)
            guard !ka.isEmpty, !kb.isEmpty, ka != kb, ka.count <= 16, kb.count <= 16,
                  !used.contains(ka), !used.contains(kb) else { return }
            used.insert(ka)
            used.insert(kb)
            pairs.append((ka, kb))
        }

        let learned = items.filter { $0.kind == .word && $0.cards.contains { $0.reps > 0 } }.shuffled()
        for item in learned where pairs.count < mode.pairs / 2 {
            if let synonym = (item.synonyms + Thesaurus.shared.allSynonyms(for: item.term)).first {
                add(item.term, synonym)
            }
        }
        for head in Thesaurus.shared.randomHeadwords(60) where pairs.count < mode.pairs {
            if let synonym = Thesaurus.shared.senses(for: head).first?.first(where: { !$0.contains(" ") }) {
                add(head, synonym)
            }
        }
        return pairs
    }

    static let symbols = [
        "leaf.fill", "flame.fill", "drop.fill", "bolt.fill", "star.fill", "moon.fill",
        "sun.max.fill", "cloud.fill", "snowflake", "heart.fill", "bell.fill", "key.fill",
        "camera.fill", "bicycle", "car.fill", "airplane", "house.fill", "umbrella.fill",
        "gift.fill", "music.note", "paintbrush.fill", "scissors", "cup.and.saucer.fill",
        "pawprint.fill", "hare.fill", "tortoise.fill", "ant.fill", "ladybug.fill",
        "globe.europe.africa.fill", "crown.fill", "anchor", "lightbulb.fill"
    ]
}

// MARK: - Egy kártya

private struct TileView: View {
    let tile: MemoryGameView.Tile
    let isFaceUp: Bool
    let isMatched: Bool
    let isWords: Bool

    var body: some View {
        ZStack {
            // Hátlap
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.accentColor.opacity(0.85))
                .overlay(
                    Text("λ")
                        .font(.system(size: 26, weight: .bold, design: .serif))
                        .foregroundStyle(Color.white.opacity(0.5))
                )
                .opacity(isFaceUp ? 0 : 1)

            // Előlap
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(.secondarySystemBackground))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(isMatched ? Color.green.opacity(0.6) : Color.clear, lineWidth: 2)
                )
                .overlay(face.padding(6))
                .opacity(isFaceUp ? 1 : 0)
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
        }
        .rotation3DEffect(.degrees(isFaceUp ? 180 : 0), axis: (x: 0, y: 1, z: 0))
        .opacity(isMatched ? 0.55 : 1)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var face: some View {
        if let text = tile.text {
            Text(text)
                .font(.system(size: 16, weight: .semibold, design: .serif))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.6)
                .lineLimit(2)
                .foregroundStyle(Color.primary)
        } else if let symbol = tile.symbol {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(tile.color)
        }
    }
}

/// Önálló memóriajáték a "Ma" képernyőről.
struct StandaloneMemoryGame: View {
    let mode: MemoryMode
    @Environment(\.dismiss) private var dismiss
    @State private var round = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 36, height: 36)
                }
                .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            MemoryGameView(mode: mode) { result in
                if result == nil { dismiss() } else { round += 1 }
            }
            .id(round)
        }
    }
}
