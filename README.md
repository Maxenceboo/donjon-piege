# Donjon piégé

Jeu de programmation en 3D isométrique : tu programmes les pièges et les monstres de ton donjon
pour arrêter des vagues d'aventuriers. Chaque niveau se classe sur le code le plus court, le plus
rapide et le moins cher.

![Niveau 1-3](docs/capture-niveau-1-3.png)

## Lancer le jeu

1. Installer [Godot 4.7](https://godotengine.org/download) (version standard).
2. Ouvrir Godot, cliquer sur **Importer**, choisir le fichier `project.godot` de ce dossier.
3. Appuyer sur **F5** (ou le bouton ▶ en haut à droite).

## Le langage du joueur

Un sous-ensemble de Python, interprété par le jeu lui-même (`scripts/lang/`) :
variables, `if/elif/else`, `while`, `for ... in range(...)`, fonctions `def`, listes, `and/or/not`.
Chaque action (`activer()`, `attaquer(h)`, `deplacer("haut")`, `attendre()`) coûte un tour.

| Unité | Actions | Capteurs |
| --- | --- | --- |
| Piques | `activer()`, `attendre()` | `heros_sur_case()`, `pret()`, `heros_proches()` |
| Golem | `attaquer(h)`, `deplacer(dir)`, `attendre()` | `proche_heros()`, `distance(h)`, `position()`, `heros_proches()` |

## Organisation

| Dossier | Contenu |
| --- | --- |
| `scripts/lang/` | Lexer, parser, compilateur en bytecode et machine virtuelle tour par tour |
| `scripts/sim/` | Simulation déterministe d'une vague (aucun rendu, rejouable sur un serveur) |
| `scripts/main.gd` | Écran de jeu : éditeur de code + donjon 3D isométrique |
| `levels/` | Niveaux en JSON (grille, unités, vagues de héros, commandes autorisées) |
| `assets/models/` | Modèles low-poly `.glb`, **générés** par `tools/blender/generate_models.py` |
| `tests/` | Tests automatiques de l'interpréteur et de la simulation |
| `.claude/skills/` | Skills gamedev pour les agents IA (awesome-gamedev-agent-skills, Apache-2.0) |

## Commandes utiles

```bash
# Tests (sans écran)
godot --headless --path . --script res://tests/run_tests.gd

# Régénérer les modèles 3D (Blender 4+/5+ ou module Python bpy)
blender --background --python tools/blender/generate_models.py -- assets/models

# Capture d'écran automatique d'un niveau après N tours
godot --path . --script res://tools/screenshot.gd -- <index_niveau> <tours> <sortie.png>
```
