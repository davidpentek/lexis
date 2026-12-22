import Foundation
import SwiftData

/// Kezdő pakli: választékos szavak, fogalmak és folyékonysági feladatok.
/// Mind szerkeszthető vagy törölhető a Könyvtárban.
enum Seed {

    struct Entry {
        let kind: ItemKind
        let term: String
        let definition: String
        let synonyms: [String]
        let example: String
        let plain: String
    }

    static let fluencyPrompts: [String] = [
        "„sz” betűvel kezdődő szavak",
        "„k” betűvel kezdődő igék",
        "„m” betűvel kezdődő melléknevek",
        "Érzelmet kifejező igék",
        "Dicsérő melléknevek",
        "A „mond” rokon értelmű szavai",
        "A „megy” rokon értelmű szavai",
        "Mozgást jelentő igék",
        "Színárnyalatok",
        "Foglalkozások",
        "Konyhai eszközök",
        "Hangot jelentő igék (pl. csörög)"
    ]

    /// Mit lehet egy sprint-feladatnál gépiesen ellenőrizni.
    struct FluencyRule {
        /// Kötelező kezdőbetű (vagy kettős betű, pl. "sz"), ha a feladat ilyen.
        let letter: String?
    }

    static func fluencyRule(for prompt: String) -> FluencyRule {
        guard prompt.contains("betűvel kezdődő"),
              let open = prompt.firstIndex(of: "„"),
              let close = prompt.firstIndex(of: "”"), open < close else {
            return FluencyRule(letter: nil)
        }
        let letter = prompt[prompt.index(after: open)..<close].lowercased()
        return FluencyRule(letter: letter.isEmpty ? nil : letter)
    }

    static let entries: [Entry] = [
        Entry(kind: .word, term: "sarkalatos",
              definition: "Alapvető fontosságú, döntő jelentőségű.",
              synonyms: ["kulcsfontosságú", "lényegbevágó", "alapvető"],
              example: "A tárgyalás sarkalatos pontja a határidő volt.",
              plain: "Ez egy nagyon fontos kérdés a tárgyaláson."),
        Entry(kind: .word, term: "hajthatatlan",
              definition: "Akit semmilyen kérés vagy érv nem tud eltéríteni a szándékától.",
              synonyms: ["kérlelhetetlen", "rendíthetetlen", "makacs"],
              example: "Az ügyfél hajthatatlan maradt a határidőt illetően.",
              plain: "Az ügyfél semmiképp nem akart engedni a határidőből."),
        Entry(kind: .word, term: "mérvadó",
              definition: "Olyan, amihez igazodni lehet, ami irányt mutat.",
              synonyms: ["irányadó", "hiteles", "meghatározó"],
              example: "Ebben a kérdésben az ő véleménye a mérvadó.",
              plain: "Ebben a témában az ő véleménye számít a legtöbbet."),
        Entry(kind: .word, term: "körültekintő",
              definition: "Mindenre kiterjedő figyelemmel, gondosan eljáró.",
              synonyms: ["gondos", "alapos", "megfontolt"],
              example: "Körültekintő tervezéssel elkerülték a csúszást.",
              plain: "Nagyon figyelmesen tervezte meg az egész utat."),
        Entry(kind: .word, term: "elodáz",
              definition: "Egy döntést vagy teendőt későbbre tol, halogat.",
              synonyms: ["halogat", "elhalaszt", "kitol"],
              example: "Hetek óta elodázza a döntést.",
              plain: "Hetek óta halogatja a döntést."),
        Entry(kind: .word, term: "szűkszavú",
              definition: "Kevés szóval, tömören fogalmazó.",
              synonyms: ["tömör", "lakonikus", "hallgatag"],
              example: "Szűkszavú e-mailben válaszolt.",
              plain: "Nagyon rövid e-mailben válaszolt, alig írt valamit."),
        Entry(kind: .word, term: "ékesszóló",
              definition: "Szépen, meggyőzően és hatásosan beszélő.",
              synonyms: ["választékos", "szónoki", "meggyőző"],
              example: "Ékesszóló beszéddel nyitotta meg a konferenciát.",
              plain: "Nagyon szépen és meggyőzően beszélt a konferencián."),
        Entry(kind: .word, term: "tetemes",
              definition: "Jelentős mennyiségű vagy mértékű.",
              synonyms: ["jelentős", "számottevő", "komoly"],
              example: "Tetemes összeget költöttek a felújításra.",
              plain: "Nagyon sok pénzt költöttek a felújításra."),
        Entry(kind: .word, term: "elenyésző",
              definition: "Olyan csekély, hogy szinte figyelembe sem vehető.",
              synonyms: ["csekély", "jelentéktelen", "minimális"],
              example: "A két változat között elenyésző a különbség.",
              plain: "A két változat között nagyon kicsi a különbség."),
        Entry(kind: .word, term: "rátermett",
              definition: "Valamire kiválóan alkalmas, ügyes.",
              synonyms: ["alkalmas", "talpraesett", "tehetséges"],
              example: "Rátermett vezetőnek bizonyult.",
              plain: "Nagyon ügyes vezetőnek bizonyult."),
        Entry(kind: .word, term: "fennkölt",
              definition: "Emelkedett, ünnepélyes, néha túlzottan magasztos hangvételű.",
              synonyms: ["emelkedett", "magasztos", "ünnepélyes"],
              example: "Fennkölt hangon beszélt egy egyszerű termékről.",
              plain: "Túl ünnepélyes hangon beszélt egy egyszerű termékről."),
        Entry(kind: .word, term: "mélabús",
              definition: "Szomorkás, borongós hangulatú.",
              synonyms: ["melankolikus", "búskomor", "borongós"],
              example: "Mélabús dalokat írt a költözés után.",
              plain: "Szomorú hangulatú dalokat írt a költözés után."),
        Entry(kind: .word, term: "kiapadhatatlan",
              definition: "Olyan, ami sosem fogy el.",
              synonyms: ["kimeríthetetlen", "végtelen", "bőséges"],
              example: "Kiapadhatatlan ötletei vannak.",
              plain: "Az ötletei soha nem fogynak el."),
        Entry(kind: .word, term: "nyakatekert",
              definition: "Erőltetetten bonyolult, nehezen követhető.",
              synonyms: ["körülményes", "tekervényes", "bonyolult"],
              example: "A szerződés nyakatekert mondatai mindenkit összezavartak.",
              plain: "A szerződés túl bonyolult mondatai mindenkit összezavartak."),
        Entry(kind: .word, term: "hevenyészett",
              definition: "Sietve, alaposság nélkül összeállított.",
              synonyms: ["rögtönzött", "összecsapott", "vázlatos"],
              example: "Csak egy hevenyészett vázlatot mutatott be.",
              plain: "Csak egy gyorsan összedobott vázlatot mutatott be."),
        Entry(kind: .word, term: "szavatol",
              definition: "Jótáll valamiért, garantálja.",
              synonyms: ["garantál", "jótáll", "kezeskedik"],
              example: "A gyártó szavatolja a minőséget.",
              plain: "A gyártó garantálja a minőséget."),
        Entry(kind: .word, term: "mérlegel",
              definition: "Több szempontot összevetve fontolgat.",
              synonyms: ["fontolgat", "latolgat", "megfontol"],
              example: "Még mérlegeli az ajánlatot.",
              plain: "Még gondolkodik az ajánlaton."),
        Entry(kind: .word, term: "csüggedt",
              definition: "Reményét vesztett, elkedvetlenedett.",
              synonyms: ["levert", "lehangolt", "elkeseredett"],
              example: "A sikertelen pitch után csüggedten ült le.",
              plain: "A sikertelen pitch után szomorúan és reménytelenül ült le."),
        Entry(kind: .word, term: "eltökélt",
              definition: "Szilárdan elhatározott, elszánt.",
              synonyms: ["elszánt", "határozott", "céltudatos"],
              example: "Eltökélt szándéka, hogy lefusson egy maratont.",
              plain: "Nagyon határozottan szeretne lefutni egy maratont."),
        Entry(kind: .word, term: "tüneményes",
              definition: "Elbűvölően szép, csodálatos.",
              synonyms: ["elbűvölő", "bámulatos", "pompás"],
              example: "Tüneményes volt a naplemente a Dunán.",
              plain: "Nagyon szép volt a naplemente a Dunán."),
        Entry(kind: .word, term: "kacskaringós",
              definition: "Sok kanyarral tekergő.",
              synonyms: ["kanyargós", "tekervényes", "girbegurba"],
              example: "Kacskaringós úton értünk fel a hegyre.",
              plain: "Egy nagyon kanyargós úton értünk fel a hegyre."),
        Entry(kind: .word, term: "szemérmes",
              definition: "Tartózkodó, nem szívesen mutatja ki az érzéseit vagy az érdemeit.",
              synonyms: ["tartózkodó", "szégyenlős", "félénk"],
              example: "Szemérmesen beszélt a saját sikereiről.",
              plain: "Félénken beszélt a saját sikereiről."),

        Entry(kind: .concept, term: "paradoxon",
              definition: "Önmagának ellentmondónak látszó, mégis igaz vagy elgondolkodtató állítás.",
              synonyms: ["látszólagos ellentmondás"],
              example: "Paradoxon, hogy minél több a választás, annál nehezebb dönteni.", plain: ""),
        Entry(kind: .concept, term: "anakronizmus",
              definition: "Egy adott korba nem illő, időben oda nem való elem vagy jelenség.",
              synonyms: ["korszerűtlenség", "kortévesztés"],
              example: "Egy okostelefon egy lovagkori filmben anakronizmus.", plain: ""),
        Entry(kind: .concept, term: "eufemizmus",
              definition: "Kellemetlen vagy durva dolog finomabb, szépítő megnevezése.",
              synonyms: ["szépítő kifejezés"],
              example: "Az „elbocsátás” helyett a „leépítés” eufemizmus.", plain: ""),
        Entry(kind: .concept, term: "szinesztézia",
              definition: "Különböző érzékszervi benyomások összekapcsolódása, pl. színes hangok.",
              synonyms: ["érzékelés-keveredés"],
              example: "A „meleg szín” kifejezés a szinesztéziára épül.", plain: ""),
        Entry(kind: .concept, term: "dilemma",
              definition: "Két, egyformán nehéz vagy kedvezőtlen lehetőség közötti választás kényszere.",
              synonyms: ["kétely", "választási kényszer"],
              example: "Dilemma elé került: pénz vagy szabadidő.", plain: ""),
        Entry(kind: .concept, term: "katarzis",
              definition: "Erős érzelmi megrendülés, amely után megtisztulás, feloldódás következik.",
              synonyms: ["megtisztulás", "feloldódás"],
              example: "A film utolsó jelenete valódi katarzis volt.", plain: ""),
        Entry(kind: .concept, term: "pleonazmus",
              definition: "Felesleges szóhalmozás: ugyanaz a jelentés kétszer kifejezve.",
              synonyms: ["szóhalmozás", "tautológia"],
              example: "A „közös együttműködés” pleonazmus.", plain: ""),
        Entry(kind: .concept, term: "ambivalencia",
              definition: "Egyszerre jelen lévő, ellentétes érzések vagy vélemények ugyanazzal a dologgal szemben.",
              synonyms: ["kettősség", "vegyes érzelmek"],
              example: "Ambivalenciát érzett az új munka iránt.", plain: ""),
        Entry(kind: .concept, term: "konszenzus",
              definition: "Az érintettek közös egyetértése egy kérdésben.",
              synonyms: ["egyetértés", "közmegegyezés"],
              example: "Hosszú vita után konszenzusra jutottak.", plain: ""),
        Entry(kind: .concept, term: "prokrasztináció",
              definition: "A teendők indokolatlan, ismétlődő halogatása.",
              synonyms: ["halogatás"],
              example: "A prokrasztináció ellen a kis lépések segítenek.", plain: "")
    ]

    /// Két szó, egy fogalom, két szó, egy fogalom… így az új anyagban mindkettő előkerül.
    static func interleaved() -> [Entry] {
        var words = entries.filter { $0.kind == .word }[...]
        var concepts = entries.filter { $0.kind == .concept }[...]
        var result: [Entry] = []
        while !words.isEmpty || !concepts.isEmpty {
            for _ in 0..<2 { if let w = words.popFirst() { result.append(w) } }
            if let c = concepts.popFirst() { result.append(c) }
        }
        return result
    }

    /// Első indításkor feltölti a kezdő paklit. Ismételt hívásnál csak a hiányzó elemeket adja hozzá.
    static func install(in context: ModelContext) {
        let existing = (try? context.fetch(FetchDescriptor<Item>())) ?? []
        let existingTerms = Set(existing.map { TextTools.normalize($0.term) })

        for (index, entry) in interleaved().enumerated() where !existingTerms.contains(TextTools.normalize(entry.term)) {
            let item = Item(kind: entry.kind, term: entry.term, definition: entry.definition,
                            synonyms: entry.synonyms, example: entry.example,
                            plainSentence: entry.plain, source: "kezdő")
            // Sorrend megtartása: az első elemek jönnek először új anyagként.
            item.createdAt = Date().addingTimeInterval(Double(index) - 10_000)
            context.insert(item)
            item.ensureCards(in: context)
        }
        try? context.save()
        UserDefaults.standard.set(true, forKey: SettingsKey.seeded)
    }
}
