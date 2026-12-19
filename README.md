# Mon M-VAVE FM-1

Dépôt de suivi : firmwares testés, sauvegardes, journal d'essais.

Le carnet en ligne (parcours d'essais, prochain firmware à tester, catalogue compatible) est dans `docs/`, publié sur GitHub Pages.

## L'appareil

| | |
|---|---|
| Modèle | M-VAVE FM-1 (s'annonce « FM-1 » en USB, pas un clone rebadgé) |
| Puce flash | **à vérifier** : ancienne, ou nouvelle (flash ID `0xB36014`) |
| Firmware d'origine | Officiel **V15** (affiché par un site d'installation, 2026-12-19) |
| Sur le Mac | « FM-1 Audio » (2 in / 2 out, 44,1 kHz) + « FM-1 Midi » |

## ⚠️ Puce flash : règle n°1

Certains FM-1 récents ont une **nouvelle puce** (flash ID `0xB36014`). Tant qu'on ne sait pas laquelle a celui-ci, on la suppose nouvelle. Beaucoup de firmwares ont été écrits pour l'ancienne :
sur celle-ci, ils **n'enregistrent pas** (sons perdus à l'extinction ou « save error »),
et certains **empêchent même d'installer un autre firmware** (il faut alors une procédure de secours USB).

→ N'installer **que** des firmwares marqués **« new »** ou **« any »** sur The Firmware Hub
  (activer le réglage « Newer flash chip » pour masquer les autres).
→ Outils de secours cités par la communauté : FM-1 Transporter (kurogedelic), MvaveFM1Unbricker (Quixotic7).

## Règles avant chaque flash

1. Sauvegarder sons, patterns et réglages dans `backups/AAAA-MM-JJ_<firmware>/`.
2. Utiliser **Chrome ou Edge** (Safari ne gère pas le Web MIDI).
3. Câble branché, onglet ouvert, Mac sur secteur jusqu'à la fin.
4. Noter l'essai dans `journal.md`.

## Revenir au firmware officiel V15

- Outil officiel : https://open.m-vave.com/fm1-workbench
  → Device update > Firmware details > Recovery & force update > « Restore original V15 »
- Depuis Felucca ou Melodee : option « retour au firmware officiel » dans leur app web.

## Où trouver des firmwares

- The Firmware Hub (catalogue communautaire, filtre par puce) : https://thefirmwarehub.com
- Pistes pour débuter : X0X, Sloop, puis Melodee, **à condition qu'ils soient marqués « new » ou « any »** sur le Hub.

## Organisation

- `firmwares/<nom>/<version>/` : fichier du firmware + `source.md` (URL, date, empreinte SHA-256)
- `firmwares/officiel-V15/` : copie vérifiée du firmware officiel M-VAVE V15 (Apache-2.0)
- `backups/` : sauvegardes datées, prises avant chaque flash. **Gardées sur le Mac seulement** (le dépôt est public).
- `journal.md` : une entrée par essai
- `docs/` : le site. Le parcours et les statuts sont dans `docs/data/parcours.json`.
- `rythmes/` : rythmes de batterie en MIDI (General MIDI, canal 10), à importer dans l'éditeur SLOOP
- `scripts/rythmes_midi.py` : refait les fichiers MIDI depuis `docs/data/rythmes.json`
- `outils/sloop.swift` : envoie un rythme sur la piste batterie de SLOOP (sauvegarde d'abord la batterie actuelle)
- `scripts/maj_catalogue.py` : remet à jour `docs/data/catalogue.json` depuis The Firmware Hub

## Envoyer un rythme sur SLOOP

FM-1 branché, SLOOP allumé, éditeur web SLOOP fermé :

```
swift outils/sloop.swift envoyer house      # ou techno, boombap, lofi, trap, breakbeat, dnb, reggaeton
swift outils/sloop.swift restaurer backups/sloop-batterie_<date>.json   # revenir à la batterie d'avant
```

L'outil sauvegarde la batterie actuelle dans `backups/`, écrit les 16 pas, le kit, le tempo et le swing.
Rien n'est écrit en mémoire permanente : SAVE sur le FM-1 pour garder.
