# Lexis – memória- és szókincsfejlesztő iOS app

Az MVP terv első verziója: SwiftUI + SwiftData, FSRS-5 ütemező, Claude API a Mondd másképp értékeléshez.
A projekt és a mappák belső neve Elme maradt (a bundle ID miatt, hogy az adatok megmaradjanak); a telefonon Lexis néven jelenik meg.

## Futtatás a saját iPhone-odon

1. Nyisd meg az `Elme.xcodeproj` fájlt **Xcode 16 vagy újabb** verzióval. Régebbi Xcode-hoz lásd lent az XcodeGen-es részt.
2. Bal oldalt kattints az **Elme** projektre, majd: *Signing & Capabilities* → *Team* → válaszd a Personal Team-edet (ugyanaz, mint a Suhinál).
3. Ha a bundle ID foglalt, írd át a `com.zeptralab.elme` azonosítót bármi egyedire.
4. Csatlakoztasd az iPhone-t, válaszd ki célnak, és nyomj ⌘R-t.
5. Az első telepítés után: iPhone *Beállítások → Általános → VPN és eszközkezelés* → bízz meg a fejlesztői profilban.

Ingyenes fiókkal a telepítés 7 napig él, utána Xcode-ból újra kell futtatni. Az adatok megmaradnak.

## AI-ellenőrzés (v0.5)

A Beállítások → AI-ellenőrzés résznél választható szolgáltató:
- **Google Gemini** (alapértelmezett): ingyenes kulcs a https://aistudio.google.com/apikey oldalon, bankkártya nélkül.
  Az ingyenes keretben a Google felhasználhatja a beküldött gyakorló szavakat a modelljei fejlesztésére.
- **Claude** (Anthropic API): használat alapján fizetős, a claude.ai-előfizetéstől független.

Mire használja az app: szinonimák és bemelegítő szavak ellenőrzése, Mondd másképp értékelése,
jelentés és példamondat kitöltése, valamint **új szavak generálása**, ha fogy a gyakorolatlan készlet.
Kulcs nélkül is működik, akkor szótár alapú ellenőrzéssel és önértékeléssel (új szó viszont nem jön magától).

## Napi menet (v0.5)

- A kártyás rész aránya fix: **65% ismétlés, 35% teljesen új szó** (10 percnél 13 + 7). Ha több ismétlés
  esedékes, a legsürgősebbek jönnek, a többi kivár; az új szavak száma nem csökken.
- Minden szónak **egy ütemezése** van; ismétléskor a feladat váltakozik: meghatározás → szinonimák → Mondd másképp.
- Felidézési cél 85% (korábban 90%), így a jól menő szavak ritkábban jönnek vissza.

## Újdonságok (v0.6)

- **Új szavak a beépített szinonimaszótárból**, véletlenszerűen (egyszavas, 5–14 betűs, legalább 3 szinonimával,
  ami még nincs meg). Az AI csak a jelentést és a mondatokat írja hozzá, és kiszűri a túl köznapi, elavult vagy
  szakmai szavakat; AI nélkül a jelentés a Wikiszótárból jön.
- **A bemelegítés soha nem ismétlődik**: betű + szófaj, végződés + szófaj, kb. 85 kategória és egy szó rokon
  értelmű szavai; a már kapott (kihagyott) feladatok is kimaradnak, a típusok váltakoznak. Az eredményt az azonos
  típusú feladatok átlagához méri.
- **Megbízhatóbb AI**: alapból `gemini-3.1-flash-lite`; túlterheléskor (503/429) kétszer újrapróbál, majd tartalék
  modellre vált; a modell a Google-tól lekért listából választható; magyar hibaüzenetek.

## Képernyők

| Képernyő | Tartalom |
| --- | --- |
| Ma | Mai pontszám, a nap szava, Tréning / Gyors mód, memóriajáték; fogaskerék: Beállítások |
| Tréning | Bemelegítés → memóriajáték → ismétlések és szinonimagyűjtés → új anyag → Mondd másképp → pontösszesítő |
| Kifejezések | Hétköznapokban hallott kifejezések gyors felírása; AI-kulccsal a jelentés automatikusan kitöltődik |
| Szótár | Bármely magyar szó: offline szólista és szinonimaszótár, meghatározás a Wikiszótárból vagy AI-val, hozzáadás a gyakorláshoz |
| Könyvtár | Szavak és fogalmak, keresés, szerkesztés |
| Haladás | Napi pontok (14 nap), szinonima-arány, modulok, memóriajáték és bemelegítés eredményei |

Pontozás: előhívás 10 pont (segítségenként −2), szinonima 5 pont (a listán kívüli helyes szinonima +3),
Mondd másképp 5/10/15 pont, memóriajáték páronként 10 (felesleges lépésenként −2), bemelegítés szavanként 1 pont.

Első indításkor az app betölt egy kezdő paklit (22 választékos szó és 10 fogalom). Ezek szerkeszthetők és törölhetők.
A szótáradatok forrása és licence: `Elme/Resources/LICENSES.txt`.

## Felépítés

```
Elme/
  ElmeApp.swift            belépési pont, fülek, kezdő pakli
  Model/
    Models.swift           Item, Card, ReviewLog, FluencyRun (SwiftData)
    FSRS.swift             FSRS-5 ütemező, alapértelmezett paraméterekkel
    SessionPlanner.swift   a napi menet összeállítása az időkeretből
    Seed.swift             kezdő szavak, fogalmak, sprint-feladatok
  Services/
    ClaudeClient.swift     Messages API: értékelés, kitöltés, asszociáció
    Keychain.swift, Settings.swift, TextTools.swift
  Views/                   a képernyők és a feladattípusok
```

Minden elemhez kártyák tartoznak, mindegyik saját FSRS-állapottal:
- szó → *meghatározás → szó* + *szinonimagyűjtés* + *Mondd másképp*
- kifejezés → *jelentés → kifejezés* + *Mondd másképp*
- fogalom → *meghatározás → fogalom*

Az időkeret szerinti adagolás a `SessionPlan.forMinutes` függvényben van, ott hangolható.

## Ha a projekt nem nyílik meg (régebbi Xcode)

A projektfájl az Xcode 16-os mappaszinkronizált formátumot használja. Régebbi verzióhoz:

```
brew install xcodegen
cd Elme
rm -rf Elme.xcodeproj
xcodegen
```

Ez a mellékelt `project.yml` alapján újragenerálja a projektet.

## Következő lépések (v1)

- nap szava widget (WidgetKit + App Group; ingyenes fiókkal ki kell próbálni)
- árnyalat-választás és szókapcsolat feladatok
- tezaurusz-import (pl. a LibreOffice magyar szinonimaszótára, a licencet ellenőrizni kell)
- FSRS-paraméterek újrahangolása a saját ReviewLog alapján

## Build Mac nélkül (GitHub Actions)

Minden push a `main` ágra lefordítja az appot a GitHub felhős Macjén (aláírás nélkül), és kiadásként feltölti:

- IPA: https://github.com/davidpentek/lexis/releases/latest/download/Lexis.ipa
- SideStore-forrás: https://github.com/davidpentek/lexis/releases/latest/download/source.json

SideStore → Sources → + → a fenti forrás-URL. Új verziónál a Lexis frissítésként jelenik meg.
