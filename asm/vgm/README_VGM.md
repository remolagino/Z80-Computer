# Lecteur VGM (Video Game Music) pour Ordinateur Z80

Ce dossier contient l'implémentation complète d'un **lecteur de fichiers VGM** adapté à l'architecture matérielle de l'ordinateur Z80 Homebrew.

---

## 1. Vue d'Ensemble & Architecture

Le format **VGM** (Video Game Music) enregistre les commandes d'écriture de registres de puces sonores synchronisées par des temporisations en nombre d'échantillons (à 44,1 kHz).

### Puces Sonores Prises en Charge

| Puce Sonore | Port Registre | Port Données | Opcode VGM | Fréquence Horloge | Description |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **Yamaha YM3812 (OPL2)** | `0x50` | `0x51` | `0x5A aa dd` | 3.579545 MHz | 9 canaux FM polyphoniques, 2 opérateurs par canal. |
| **Philips SAA1099** | `0x31` | `0x30` | `0xD1 aa dd` | 8.000 MHz | 6 canaux stéréo PSG, bruit et générateurs d'enveloppe. |

### Décodage des Opcodes VGM

Le moteur dans [`vgm_core.inc`](file:///c:/Users/remol/Documents/Z80-Computer/asm/vgm/vgm_core.inc) gère les opcodes suivants :
- **`0x5A aa dd`** : Écriture sur le YM3812 (registre `aa`, valeur `dd`) avec respect des délais matériels (3.3 µs d'adresse et 23 µs de données).
- **`0xD1 aa dd`** : Écriture sur le Philips SAA1099 (registre `aa`, valeur `dd`).
- **`0x62`** : Attente de 735 échantillons (1/60s = 1 trame NTSC à 60 Hz).
- **`0x63`** : Attente de 882 échantillons (1/50s = 1 trame PAL à 50 Hz).
- **`0x61 nn nn`** : Attente de `nnnn` échantillons à 44.1 kHz. Un accumulateur d'échantillons (`VGM_SAMPLE_ACCUM`) additionne les délais et déclenche une trame dès qu'il atteint 735 ou 882 échantillons.
- **`0x70 .. 0x7F`** : Micro-attente de 1 à 16 échantillons.
- **`0x66`** : Fin des données audio. Si le bouclage est activé et que l'offset de boucle est défini, le pointeur saute à l'adresse de boucle ; sinon la lecture s'arrête proprement.
- **`0x67`** : Bloc de données (sauté automatiquement).
- **Opcodes d'autres puces** : Ignorés proprement selon leur longueur (1 à 4 octets) afin de ne pas désynchroniser le flux.

---

## 2. Synchronisation Précise sans Conflit d'Interruption

Plutôt que d'utiliser des interruptions CTC complexes qui risqueraient d'entrer en conflit avec le moniteur ou les transferts série, le lecteur utilise le **signal de synchronisation verticale (VBLANK) du Yamaha V9938** :
- Le port `0x41` lit le registre de statut 0 (S#0) du VDP.
- Le bit 7 (Frame Flag `F`) passe à 1 au début de chaque balayage vertical et se remet à 0 automatiquement à la lecture.
- La routine `VGM_WAIT_VBLANK` synchronise ainsi parfaitement la cadence musicale à 50 Hz (PAL) ou 60 Hz (NTSC) avec **0 % de gigue (jitter)** et sans interruption.

---

## 3. Structure des Fichiers

- [`vgm_player.asm`](file:///c:/Users/remol/Documents/Z80-Computer/asm/vgm/vgm_player.asm) : Programme principal exécutable (adresse `$4000`, Page 1 de RAM). Affiche l'interface V9938 (mode texte 80x24), gère les touches clavier en temps réel, affiche le chronomètre `MM:SS` et la boucle.
- [`vgm_core.inc`](file:///c:/Users/remol/Documents/Z80-Computer/asm/vgm/vgm_core.inc) : Analyseur de header VGM, gestionnaire d'état et interpréteur d'opcodes.
- [`vgm_chips.inc`](file:///c:/Users/remol/Documents/Z80-Computer/asm/vgm/vgm_chips.inc) : Pilotes matériels I/O pour YM3812 et SAA1099, mise en miroir des registres en RAM (shadow registers) pour une mise en pause/reprise propre (`VGM_PAUSE_AUDIO` / `VGM_RESUME_AUDIO`) sans altérer les timbres/instruments, et routine de silence total `VGM_SILENCE_ALL`.
- [`test_tune.inc`](file:///c:/Users/remol/Documents/Z80-Computer/asm/vgm/test_tune.inc) : Morceau de démonstration OPL2 complet intégré pour tester immédiatement.
- [`tools/vgm_tool.py`](file:///c:/Users/remol/Documents/Z80-Computer/tools/vgm_tool.py) : Utilitaire Python pour inspecter les fichiers `.vgm` / `.vgz`, extraire les métadonnées GD3 et convertir n'importe quel morceau en fichier `.inc` ou `.bin`.

---

## 4. Compilation et Exécution

### Compilation avec sjmasmplus

```bash
c:/sjasmplus-1.21.0.win/sjasmplus.exe asm/vgm/vgm_player.asm --raw=asm/vgm/vgm_player.bin --lst=asm/vgm/vgm_player.lst
```

### Téléversement et Exécution sur la Carte

1. **Par le port série USB (CH340N)** :
   ```bash
   python uploadFile.py asm/vgm/vgm_player.bin
   ```
2. **Depuis le Moniteur v2** :
   Le binaire résidant à l'adresse `$4000`, tapez simplement :
   ```
   > exec 4000
   ```

---

## 5. Contrôles en Cours de Lecture

| Touche | Action |
| :---: | :--- |
| **`ESPACE`** | Met en pause / reprend la lecture (coupe les notes actives pendant la pause). |
| **`L`** | Active ou désactive la boucle infinie. |
| **`Q`** ou **`ECHAP`** | Arrête la musique, coupe toutes les puces sonores et retourne au moniteur. |

---

## 6. Convertir et Jouer Vos Propres Morceaux VGM

Vous pouvez télécharger des morceaux OPL2 (jeux DOS / AdLib, Sound Blaster, bornes d'arcade, MSX) ou SAA1099 (SAM Coupé) sur [vgmrips.net](https://vgmrips.net) ou [Modland](https://ftp.modland.com).

### 1. Inspecter un fichier VGM ou VGZ
```bash
python tools/vgm_tool.py info doom_e1m1.vgz
```
Affiche le titre, le compositeur, la durée, le taux d'échantillonnage et vérifie la présence du YM3812 ou SAA1099.

### 2. Convertir pour l'intégrer au lecteur
```bash
python tools/vgm_tool.py to-inc mon_morceau.vgz asm/vgm/custom_tune.inc --label=CUSTOM_VGM_DATA
```
Puis dans `vgm_player.asm`, remplacez :
```assembly
    INCLUDE "test_tune.inc"
```
par :
```assembly
    INCLUDE "custom_tune.inc"
```
et dans `PLAYER_MAIN` :
```assembly
    LD HL, CUSTOM_VGM_DATA
    CALL VGM_INIT
```

### 3. Gestion des Fichiers Volumineux via la MMU
L'ordinateur dispose de **512 Ko de SRAM** découpée en banques de 16 Ko par la MMU (ports `$70-$74`).
Pour les fichiers VGM de plus de 16 Ko :
- Page 1 (`$4000-$7FFF`) contient le code du lecteur.
- Page 2 (`$8000-$BFFF`) peut être commutée dynamiquement vers n'importe quelle banque de RAM (banques 0 à 31) au fur et à mesure que le pointeur `VGM_STREAM_PTR` dépasse `$BFFF` !
- Vous pouvez également charger et lire les secteurs directement depuis la carte MicroSD (FAT16) via un double buffer de 512 octets.
