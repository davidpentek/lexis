import SwiftUI
import SwiftData

@main
struct ElmeApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(for: [Item.self, Card.self, ReviewLog.self, FluencyRun.self, GameRun.self])
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context

    var body: some View {
        TabView {
            TodayView()
                .tabItem { Label("Ma", systemImage: "sun.max") }
            ExpressionsView()
                .tabItem { Label("Kifejezések", systemImage: "text.quote") }
            DictionaryView()
                .tabItem { Label("Szótár", systemImage: "character.book.closed") }
            LibraryView()
                .tabItem { Label("Könyvtár", systemImage: "books.vertical") }
            StatsView()
                .tabItem { Label("Haladás", systemImage: "chart.bar") }
        }
        .task {
            if !UserDefaults.standard.bool(forKey: SettingsKey.seeded) {
                Seed.install(in: context)
            }
            upgradeCards()
            // A Wikiszótárból felvett (esetleg hibás jelentésű) szavak javítása.
            await WordSupply.repairWiktionaryWords(in: context)
        }
    }

    /// v0.2: a meglévő szavak megkapják a szinonimagyűjtő kártyát.
    private func upgradeCards() {
        guard let items = try? context.fetch(FetchDescriptor<Item>()) else { return }
        for item in items where item.kind != .person {
            item.ensureCards(in: context)
        }
        try? context.save()
    }
}
