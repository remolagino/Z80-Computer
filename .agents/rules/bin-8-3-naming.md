---
description: Nommage au format FAT16 8.3 pour tous les fichiers binaires (.bin) générés
---

# Convention de nommage 8.3 pour les fichiers `.bin`

- Tous les fichiers binaires `.bin` générés pour le Z80 (et leurs fichiers sources d'entrée `.asm` associés afin que la tâche de build VS Code produise directement le bon nom) **doivent respecter le format FAT16 8.3** :
  - **Nom de base** : 8 caractères maximum (lettres ASCII, chiffres, `_` ou `-`, sans espaces ni caractères spéciaux).
  - **Extension** : 3 caractères (`.bin`).
- Exemple : `smb2.bin`, `tetris.bin`, `cracktro.bin`, `vdp_demo.bin` (et non `smb2_demo.bin` qui fait 9 caractères).
