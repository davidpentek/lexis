import SwiftUI

/// Kakukktojás bemelegítés: minden körben 4 szó, ebből 3 rokon értelmű, 1 nem illik közéjük.
struct OddOneOutView: View {
    let task: WarmupTask
    /// A helyesen megtalált kakukktojások.
    let onFinish: ([String]) -> Void

    @State private var started = false
    @State private var roundIndex = 0
    @State private var picked: String?
    @State private var correct: [String] = []

    private var rounds: [OddOneOutRound] { task.oddRounds }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionLabel("Kakukktojás").padding(.top, 24)

            if !started {
                intro
            } else if roundIndex < rounds.count {
                roundView(rounds[roundIndex])
            } else {
                done
            }
        }
        .padding(Theme.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Bevezető

    private var intro: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Melyik nem illik a sorba?")
                .font(Theme.word(30))
            Text("\(rounds.count) kör. Minden körben 4 szó van: 3 rokon értelmű, 1 kakukktojás. Koppints arra, amelyik kilóg.")
                .font(Theme.body(18))
                .foregroundStyle(.secondary)
            Spacer()
            PrimaryButton(title: "Start", systemImage: "play.fill") {
                withAnimation { started = true }
            }
            Button("Kihagyás") { onFinish([]) }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: Kör

    private func roundView(_ round: OddOneOutRound) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("\(roundIndex + 1) / \(rounds.count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(correct.count * Scoring.oddOneOutHit) p")
                    .font(Theme.word(22))
                    .contentTransition(.numericText())
            }

            VStack(spacing: 12) {
                ForEach(round.words, id: \.self) { word in
                    wordButton(word, round: round)
                }
            }

            if let picked {
                VStack(alignment: .leading, spacing: 6) {
                    Text(picked == round.odd ? "Eltaláltad!" : "A kakukktojás: \(round.odd)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(picked == round.odd ? Color.green : Color.red)
                    Text("A többi a „\(round.base)” rokon értelmű szava.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                PrimaryButton(title: roundIndex + 1 < rounds.count ? "Következő" : "Eredmény") {
                    withAnimation {
                        self.picked = nil
                        roundIndex += 1
                    }
                }
                .padding(.top, 4)
            }
        }
        .id(roundIndex)
    }

    private func wordButton(_ word: String, round: OddOneOutRound) -> some View {
        let answered = picked != nil
        let isOdd = word == round.odd
        let isPicked = word == picked
        let fill: Color = !answered ? Color(.secondarySystemBackground)
            : isOdd ? Color.green.opacity(0.15)
            : isPicked ? Color.red.opacity(0.12) : Color(.secondarySystemBackground)
        return Button {
            guard picked == nil else { return }
            withAnimation {
                picked = word
                if isOdd { correct.append(word) }
            }
        } label: {
            HStack {
                Text(word)
                    .font(Theme.word(24))
                    .foregroundStyle(answered && !isOdd && !isPicked ? Color.secondary : Color.primary)
                Spacer()
                if answered && isOdd {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else if answered && isPicked {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 12).fill(fill))
        }
        .buttonStyle(.plain)
    }

    // MARK: Eredmény

    private var done: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(correct.count)").font(Theme.word(56))
                Text("/ \(rounds.count) kakukktojás")
                    .font(Theme.body(20))
                    .foregroundStyle(.secondary)
                Spacer()
                PointsBadge(points: correct.count * Scoring.oddOneOutHit,
                            max: rounds.count * Scoring.oddOneOutHit)
            }
            Spacer()
            PrimaryButton(title: "Tovább") { onFinish(correct) }
        }
    }
}
