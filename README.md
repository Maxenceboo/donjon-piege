# Donjon piégé

Jeu de programmation en 3D isométrique : tu programmes les pièges et les monstres de ton donjon
pour arrêter des vagues d'aventuriers. Chaque niveau se classe sur le code le plus court, le plus
rapide et le moins cher.

![Niveau 2-5, Le siège](docs/capture-siege.png)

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
| Squelette | `attaquer(h)`, `deplacer(dir)`, `attendre()` | `proche_heros()`, `distance(h)`, `position()`, `heros_proches()` |

## Organisation

| Dossier | Contenu |
| --- | --- |
| `scripts/lang/` | Lexer, parser, compilateur en bytecode et machine virtuelle tour par tour |
| `scripts/sim/` | Simulation déterministe d'une vague (aucun rendu, rejouable sur un serveur) |
| `scripts/main.gd` | Écran de jeu : éditeur de code + donjon 3D isométrique |
| `levels/` | Niveaux en JSON (grille, unités, vagues de héros, commandes autorisées) |
| `assets/kaykit/` | Modèles 3D faits à la main : packs [KayKit](https://github.com/KayKit-Game-Assets) de Kay Lousberg, licence CC0 (aucun contenu généré par IA) |
| `tests/` | Tests automatiques de l'interpréteur et de la simulation |
| `.claude/skills/` | Skills gamedev pour les agents IA (awesome-gamedev-agent-skills, Apache-2.0) |

## Commandes utiles

```bash
# Tests (sans écran)
godot --headless --path . --script res://tests/run_tests.gd

# Capture d'écran automatique d'un niveau après N tours
godot --path . --script res://tools/screenshot.gd -- <index_niveau> <tours> <sortie.png>
```

## Crédits

Modèles 3D : [KayKit](https://kaylousberg.com) par Kay Lousberg (Dungeon Remastered, Adventurers, Skeletons), licence CC0.
