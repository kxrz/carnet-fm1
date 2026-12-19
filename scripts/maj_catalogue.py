"""Télécharge le catalogue de The Firmware Hub et garde les firmwares FM-1
qui sauvegardent sur la nouvelle puce (chip new/any), hors bêta.
Usage : python3 scripts/maj_catalogue.py"""
import json, urllib.request, pathlib

URL = "https://thefirmwarehub.com/catalog.json"
OUT = pathlib.Path(__file__).parent.parent / "docs/data/catalogue.json"

req = urllib.request.Request(URL, headers={"User-Agent": "Mozilla/5.0 (catalogue-reader)"})
with urllib.request.urlopen(req, timeout=30) as r:
    cat = json.load(r)

def kinds(f):
    return f["kind"] if isinstance(f["kind"], list) else [f["kind"]]

garde = []
for f in cat["firmwares"]:
    if "m-vave-fm-1" not in f["devices"] or f["chip"] not in ("new", "any") or f["beta"]:
        continue
    garde.append({
        "id": f["id"], "nom": f["name"], "auteur": f["author"], "genres": kinds(f),
        "quoi": f["what"], "version": f["version"], "date": f["date"],
        "installs": f.get("installs") or 0,
        "essai": f["play"], "site": f["site"] or f["source"], "editeur": f["editor"],
        "aide": f["cheat"], "install": f["install"] if f.get("externalInstall") else None,
    })
garde.sort(key=lambda f: -f["installs"])
OUT.write_text(json.dumps({"maj": cat["updated"], "firmwares": garde}, ensure_ascii=False, indent=1))
print(f"{len(garde)} firmwares compatibles -> {OUT}")
