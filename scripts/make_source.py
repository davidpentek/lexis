"""SideStore / AltStore forrás (source.json) a legfrissebb kiadáshoz."""
import argparse, json

ap = argparse.ArgumentParser()
for name in ("repo", "version", "build", "size", "date", "notes"):
    ap.add_argument("--" + name, required=True)
a = ap.parse_args()

base = f"https://github.com/{a.repo}"
raw = f"https://raw.githubusercontent.com/{a.repo}/main"
tag = f"v{a.version}-{a.build}"

source = {
    "name": "Lexis",
    "identifier": "com.zeptralab.elme.source",
    "subtitle": "Magyar szókincs, minden nap 10 perc",
    "iconURL": f"{raw}/Elme/Assets.xcassets/AppIcon.appiconset/AppIcon.png",
    "website": base,
    "apps": [{
        "name": "Lexis",
        "bundleIdentifier": "com.zeptralab.elme",
        "developerName": "Zeptra Lab",
        "subtitle": "Szókincs, szinonimák, kifejezések",
        "localizedDescription": "Napi szókincsfejlesztő: ismétlés, szinonimák, hiányzó szó, kakukktojás, memóriajáték.",
        "iconURL": f"{raw}/Elme/Assets.xcassets/AppIcon.appiconset/AppIcon.png",
        "tintColor": "#C4622D",
        "category": "education",
        "versions": [{
            "version": a.version,
            "buildVersion": a.build,
            "date": a.date,
            "localizedDescription": a.notes,
            "downloadURL": f"{base}/releases/download/{tag}/Lexis.ipa",
            "size": int(a.size),
            "minOSVersion": "17.0",
        }],
        "appPermissions": {"entitlements": [], "privacy": {}},
    }],
    "news": [],
}
print(json.dumps(source, ensure_ascii=False, indent=2))
