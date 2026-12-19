"""Vérifie docs/data/rythmes.json et en fait des fichiers MIDI (batterie General MIDI, canal 10),
à importer dans l'éditeur web de SLOOP (Sequencer > piste 4 > Import MIDI).
Usage : python3 scripts/rythmes_midi.py"""
import json, pathlib, struct

RACINE = pathlib.Path(__file__).parent.parent
data = json.loads((RACINE / "docs/data/rythmes.json").read_text())
SONS = data["sons"]
GM = [36, 35, 38, 39, 42, 46, 44, 37, 40, 43, 48, 49, 51, 70, 63, 56]  # même ordre que les 16 sons de SLOOP
VEL = {"x": 100, "h": 127, "s": 70, "g": 40, "2": 100, "3": 100, "4": 100}
PPQ, PAS = 96, 24  # un pas = une double croche

def varlen(n):
    out = [n & 0x7F]
    while n > 127:
        n >>= 7
        out.insert(0, (n & 0x7F) | 0x80)
    return bytes(out)

for r in data["rythmes"]:
    evts = []  # (tick, ordre, octets)
    for son, motif in r["pistes"].items():
        assert son in SONS, f"{r['id']}: son inconnu {son}"
        assert len(motif) == 16 and set(motif) <= set(VEL) | {"."}, f"{r['id']}/{son}: motif invalide"
        note = GM[SONS.index(son)]
        for i, c in enumerate(motif):
            if c == ".":
                continue
            n = int(c) if c.isdigit() else 1
            for k in range(n):
                t = i * PAS + k * PAS // n
                evts.append((t, 1, bytes([0x99, note, VEL[c]])))
                evts.append((t + PAS // n // 2, 0, bytes([0x89, note, 0])))
    evts.sort(key=lambda e: (e[0], e[1]))
    tempo = 60_000_000 // r["bpm"]
    piste = b"\x00\xff\x51\x03" + tempo.to_bytes(3, "big")
    piste += b"\x00\xff\x03" + bytes([len(r["nom"].encode())]) + r["nom"].encode()
    t0 = 0
    for t, _, o in evts:
        piste += varlen(t - t0) + o
        t0 = t
    piste += varlen(16 * PAS - t0) + b"\xff\x2f\x00"
    fichier = RACINE / "rythmes" / f"{r['id']}-{r['bpm']}bpm.mid"
    fichier.write_bytes(b"MThd" + struct.pack(">IHHH", 6, 0, 1, PPQ) + b"MTrk" + struct.pack(">I", len(piste)) + piste)
    print("ok", fichier.name)
