import Foundation

/// A bemelegítő feladat típusa; a típusok naponta váltakoznak.
enum WarmupKind: String, CaseIterable {
    case letter, category, synonyms, ending, oddOneOut

    var label: String {
        switch self {
        case .letter: return "betűs feladat"
        case .category: return "kategória"
        case .synonyms: return "rokon értelmű szavak"
        case .ending: return "végződéses feladat"
        case .oddOneOut: return "kakukktojás"
        }
    }
}

/// Egy bemelegítő feladat és a gépiesen ellenőrizhető szabálya.
struct WarmupTask {
    let prompt: String
    let kind: WarmupKind
    /// Kötelező kezdőbetű (vagy kettős betű).
    var letter: String? = nil
    /// Elfogadott végződések (bármelyik).
    var endings: [String] = []
    /// Ennek a szónak a rokon értelmű szavait kell gyűjteni.
    var synonymOf: String? = nil
    /// Kakukktojásnál a körök.
    var oddRounds: [OddOneOutRound] = []
}

/// Egy kakukktojás-kör: 3 rokon értelmű szó és 1 kakukktojás, összekeverve.
struct OddOneOutRound: Equatable {
    /// Amelyiknek a rokon értelmű szavai a "jó" szavak.
    let base: String
    let words: [String]
    let odd: String
}

/// Soha nem ismétlődő bemelegítő feladatok: betű + szófaj, végződés + szófaj, kategória, egy szó szinonimái.
/// A már kapott feladatokat (FluencyRun.prompt) kizárja.
enum WarmupGenerator {

    private static let letters = ["a", "á", "b", "c", "cs", "d", "e", "é", "f", "g", "gy", "h", "i", "j", "k",
                                  "l", "m", "n", "ny", "o", "ö", "p", "r", "s", "sz", "t", "u", "ü", "v", "z", "zs"]

    /// (többes szám a feladatban, szófaj az AI-nak; nil = bármilyen szó)
    private static let partsOfSpeech: [(plural: String, pos: String?)] = [
        ("igék", "ige"), ("főnevek", "főnév"), ("melléknevek", "melléknév"), ("szavak", nil)
    ]

    private static let endings: [(label: String, suffixes: [String], plural: String)] = [
        ("-talan/-telen", ["talan", "telen"], "melléknevek"),
        ("-ás/-és", ["ás", "és"], "főnevek"),
        ("-ság/-ség", ["ság", "ség"], "főnevek"),
        ("-kodik/-kedik/-ködik", ["kodik", "kedik", "ködik"], "igék"),
        ("-gat/-get", ["gat", "get"], "igék"),
        ("-ász/-ész", ["ász", "ész"], "főnevek (foglalkozások)"),
        ("-os/-es/-ös", ["os", "es", "ös"], "melléknevek"),
        ("-ul/-ül", ["ul", "ül"], "igék"),
        ("-odik/-edik/-ödik", ["odik", "edik", "ödik"], "igék"),
        ("-zat/-zet", ["zat", "zet"], "főnevek"),
        ("-ít", ["ít"], "igék"),
        ("-ó/-ő", ["ó", "ő"], "főnevek (eszközök, foglalkozások)"),
        ("-ka/-ke", ["ka", "ke"], "főnevek (kicsinyítők)"),
        ("-tlan/-tlen", ["tlan", "tlen"], "melléknevek"),
        ("-ható/-hető", ["ható", "hető"], "melléknevek"),
        ("-ékony/-ékeny", ["ékony", "ékeny"], "melléknevek"),
        ("-mány/-mény", ["mány", "mény"], "főnevek"),
        ("-szerű", ["szerű"], "melléknevek")
    ]

    static let categories = [
        "Konyhai eszközök", "Hangszerek", "Foglalkozások", "Színárnyalatok", "Érzelmek", "Időjárással kapcsolatos szavak",
        "Ruhadarabok", "Fafajták", "Virágok", "Gyümölcsök", "Zöldségek", "Fűszerek", "Madarak", "Halak", "Rovarok",
        "Vadon élő állatok", "Háziállatok", "Testrészek", "Betegségek és tünetek", "Sportágak", "Sporteszközök",
        "Közlekedési eszközök", "Szerszámok", "Bútorok", "Épülettípusok", "Városi helyszínek", "Tájformák",
        "Vízzel kapcsolatos szavak", "Tűzzel kapcsolatos szavak", "Hangot jelentő igék", "Mozgást jelentő igék",
        "Beszédet jelentő igék (pl. suttog)", "Nézést jelentő igék (pl. bámul)", "Evéssel kapcsolatos igék",
        "Jellemvonások (pozitív)", "Jellemvonások (negatív)", "Dicsérő melléknevek", "Elmarasztaló melléknevek",
        "Méretet kifejező melléknevek", "Ízeket kifejező szavak", "Illatokat, szagokat kifejező szavak",
        "Tapintással kapcsolatos melléknevek", "Fényt jelentő szavak", "Sötétséggel kapcsolatos szavak",
        "Pénzzel kapcsolatos szavak", "Munkahelyi szavak", "Irodaszerek", "Számítógépes szavak", "Filmes szavak",
        "Zenei kifejezések", "Építészeti szavak", "Divattal kapcsolatos szavak", "Utazással kapcsolatos szavak",
        "Repüléssel kapcsolatos szavak", "Tengerrel kapcsolatos szavak", "Erdővel kapcsolatos szavak",
        "Mezőgazdasági szavak", "Ünnepekkel kapcsolatos szavak", "Családtagok és rokoni elnevezések",
        "Iskolával kapcsolatos szavak", "Jogi szavak", "Orvosi szavak", "Tudományágak", "Művészeti ágak",
        "Irodalmi műfajok", "Anyagok (pl. fa, üveg)", "Fémek és ásványok", "Geometriai formák", "Mértékegységek",
        "Időt kifejező szavak", "Gyorsaságot kifejező szavak", "Lassúságot kifejező szavak", "Nevetéssel kapcsolatos szavak",
        "Sírással, szomorúsággal kapcsolatos szavak", "Haraggal kapcsolatos szavak", "Félelemmel kapcsolatos szavak",
        "Barátsággal kapcsolatos szavak", "Szerelemmel kapcsolatos szavak", "Konfliktussal kapcsolatos szavak",
        "Sikerrel kapcsolatos szavak", "Kudarccal kapcsolatos szavak", "Kreativitással kapcsolatos szavak",
        "Tervezéssel kapcsolatos szavak", "Kommunikációs eszközök", "Fotózással kapcsolatos szavak",
        "Tipográfiai szavak", "Reklámmal, marketinggel kapcsolatos szavak"
    ]

    // MARK: Választás

    /// `count` új feladat; a típus az előző feladat(ok) után sorban váltakozik, a már kapott feladatok kimaradnak.
    static func next(count: Int, history: [FluencyRun]) -> [WarmupTask] {
        guard count > 0 else { return [] }
        let used = Set(history.map(\.prompt))
        let lastKind = history.max { $0.date < $1.date }.flatMap { WarmupKind(rawValue: $0.kindRaw) }
        let order = WarmupKind.allCases
        var kindIndex = ((lastKind.flatMap { order.firstIndex(of: $0) }) ?? -1) + 1

        var tasks: [WarmupTask] = []
        var taken = used
        var attempts = 0
        while tasks.count < count && attempts < order.count * 2 {
            let kind = order[kindIndex % order.count]
            kindIndex += 1
            attempts += 1
            if let task = candidate(of: kind, excluding: taken) {
                tasks.append(task)
                taken.insert(task.prompt)
            }
        }
        return tasks
    }

    /// Egy még nem használt feladat az adott típusból (nil, ha a típus kifogyott).
    static func candidate(of kind: WarmupKind, excluding used: Set<String>) -> WarmupTask? {
        switch kind {
        case .letter:
            var options: [WarmupTask] = []
            for letter in letters {
                for pos in partsOfSpeech {
                    let prompt = "„\(letter)” betűvel kezdődő \(pos.plural)"
                    if !used.contains(prompt) {
                        options.append(WarmupTask(prompt: prompt, kind: .letter, letter: letter))
                    }
                }
            }
            return options.randomElement()

        case .ending:
            let options = endings
                .map { WarmupTask(prompt: "\($0.label) végű \($0.plural)", kind: .ending, endings: $0.suffixes) }
                .filter { !used.contains($0.prompt) }
            return options.randomElement()

        case .category:
            return categories.filter { !used.contains($0) }.randomElement()
                .map { WarmupTask(prompt: $0, kind: .category) }

        case .synonyms:
            // Olyan szó, amelynek legalább 6 rokon értelmű szava van a szótárban.
            for word in Thesaurus.shared.practiceCandidates(count: 40, excluding: [], minLength: 4,
                                                             maxLength: 10, minSynonyms: 6) {
                let prompt = "A „\(word)” rokon értelmű szavai"
                if !used.contains(prompt) {
                    return WarmupTask(prompt: prompt, kind: .synonyms, synonymOf: word)
                }
            }
            return nil

        case .oddOneOut:
            let rounds = OddOneOut.rounds(count: OddOneOut.roundsPerTask)
            guard rounds.count >= 4 else { return nil }
            let prompt = "Kakukktojás: " + rounds.map(\.base).joined(separator: ", ")
            guard !used.contains(prompt) else { return nil }
            return WarmupTask(prompt: prompt, kind: .oddOneOut, oddRounds: rounds)
        }
    }
}

/// Kakukktojás-körök a beépített szinonimaszótárból (offline).
enum OddOneOut {
    static let roundsPerTask = 8

    static func rounds(count: Int) -> [OddOneOutRound] {
        let thesaurus = Thesaurus.shared
        let bases = thesaurus.practiceCandidates(count: count * 3, excluding: [], minLength: 4,
                                                 maxLength: 12, minSynonyms: 4)
        var used = Set<String>()
        var result: [OddOneOutRound] = []
        for base in bases where result.count < count {
            guard let round = round(for: base, excluding: used) else { continue }
            used.formUnion(round.words)
            used.insert(round.base)
            result.append(round)
        }
        return result
    }

    private static func plainSynonyms(_ word: String) -> [String] {
        Thesaurus.shared.allSynonyms(for: word)
            .map(Thesaurus.clean)
            .filter { Thesaurus.isPlainWord($0) && $0 != word && $0.count >= 3 && $0.count <= 14 }
    }

    /// Egy kör: a szó egyik jelentésének 3 rokon értelmű szava + egy semmiben sem kapcsolódó szó.
    static func round(for base: String, excluding used: Set<String>) -> OddOneOutRound? {
        let thesaurus = Thesaurus.shared
        // A leggazdagabb jelentés, hogy a 3 szó tényleg egymás rokona legyen.
        let cleanedSenses: [[String]] = thesaurus.senses(for: base).map { sense in
            sense.map { Thesaurus.clean($0) }.filter { word in
                Thesaurus.isPlainWord(word) && word != base && word.count >= 3 && word.count <= 14
            }
        }
        let sense: [String] = cleanedSenses.max { $0.count < $1.count } ?? []
        let group = Array(Set(sense).subtracting(used).shuffled().prefix(3))
        guard group.count == 3 else { return nil }

        var related = Set<String>(plainSynonyms(base))
        related.formUnion(thesaurus.appearsIn(base).map { Thesaurus.clean($0) })
        related.formUnion(group.flatMap { plainSynonyms($0) })
        related.formUnion(group)
        let foldedRelated = Set<String>(related.map { TextTools.stripAccents($0) })
        for odd in thesaurus.practiceCandidates(count: 20, excluding: used.union(related), minLength: 4,
                                                maxLength: 12, minSynonyms: 3) {
            guard odd != base, !foldedRelated.contains(TextTools.stripAccents(odd)) else { continue }
            let oddRelated = Set(plainSynonyms(odd))
            guard oddRelated.isDisjoint(with: related), !oddRelated.contains(base) else { continue }
            // Ne legyen közös szótöve egyikkel sem (pl. "szép" – "szépség").
            let prefixes = (group + [base]).map { String(TextTools.stripAccents($0).prefix(4)) }
            guard !prefixes.contains(String(TextTools.stripAccents(odd).prefix(4))) else { continue }
            return OddOneOutRound(base: base, words: (group + [odd]).shuffled(), odd: odd)
        }
        return nil
    }
}
