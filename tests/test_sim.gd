extends RefCounted
## Tests de la simulation et des niveaux.

const TRAP_SIMPLE := "while True:\n    if heros_sur_case():\n        activer()\n    else:\n        attendre()\n"
const SQUELETTE_STATIQUE := "while True:\n    h = proche_heros()\n    if h != None and distance(h) <= 1:\n        attaquer(h)\n    else:\n        attendre()\n"
const SQUELETTE_CHASSEUR := """while True:
    h = proche_heros()
    if h == None:
        attendre()
    elif distance(h) <= 1:
        attaquer(h)
    else:
        p = position()
        if h.y < p[1]:
            deplacer("haut")
        elif h.y > p[1]:
            deplacer("bas")
        elif h.x < p[0]:
            deplacer("gauche")
        else:
            deplacer("droite")
"""

const SQUELETTE_PORTE := "for i in range(2):\n    deplacer('bas')\nfor i in range(3):\n    deplacer('droite')\n" + SQUELETTE_STATIQUE


const SPAM := "while True:\n    activer()\n"
const SPAM_DECALE := "attendre()\nwhile True:\n    activer()\n"
const W := "while True:\n    attendre()\n"
const ALLER := "def aller(d, n):\n    for i in range(n):\n        deplacer(d)\naller('droite', 6)\naller('haut', 2)\naller('droite', 2)\naller('haut', 2)\n"


static func load_level(id: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://levels/%s.json" % id))


static func play(id: String, sources: Dictionary) -> DPSimulation:
	var sim := DPSimulation.new(load_level(id), sources)
	sim.run_to_end()
	return sim


static func tests() -> Array:
	return [
		["1-1 : le code de départ perd", func():
			var lv := load_level("1-1")
			var sim := play("1-1", lv.code_initial)
			return sim.result == "defaite"],
		["1-1 : piège conditionnel gagne", func():
			var sim := play("1-1", {"piques": TRAP_SIMPLE})
			return sim.result == "victoire" and sim.scores().taille == 4],
		["1-2 : un seul piège programmé perd", func():
			var sim := play("1-2", {"piques_a": TRAP_SIMPLE, "piques_b": "while True:\n    attendre()\n"})
			return sim.result == "defaite"],
		["1-2 : deux pièges programmés gagnent", func():
			var sim := play("1-2", {"piques_a": TRAP_SIMPLE, "piques_b": TRAP_SIMPLE})
			return sim.result == "victoire"],
		["1-3 : squelette immobile perd", func():
			var sim := play("1-3", {"squelette": SQUELETTE_STATIQUE})
			return sim.result == "defaite"],
		["1-3 : squelette qui garde le passage gagne", func():
			var sim := play("1-3", {"squelette": SQUELETTE_PORTE})
			return sim.result == "victoire"],
		["déterminisme : même code = mêmes scores", func():
			var a := play("1-3", {"squelette": SQUELETTE_PORTE})
			var b := play("1-3", {"squelette": SQUELETTE_PORTE})
			return a.scores() == b.scores() and a.tick == b.tick],
		["erreur de compilation = défaite signalée", func():
			var sim := play("1-1", {"piques": "while True\n    activer()"})
			return sim.result == "defaite" and sim.compile_errors.has("piques")],
		["commande non autorisée refusée", func():
			var sim := play("1-1", {"piques": "deplacer('haut')"})
			return sim.result == "defaite" and sim.runtime_error.get("msg", "").contains("deplacer")],
		["piège déclenché trop tôt : rechargement respecté", func():
			var sim := DPSimulation.new(load_level("1-1"), {"piques": "while True:\n    activer()\n"})
			var rates := 0
			for i in 6:
				for e in sim.step():
					if e.type == "rate":
						rates += 1
			return rates == 3],
			["2-1 : pièges conditionnels gagnent", func():
			return play("2-1", {"piques_1": TRAP_SIMPLE, "piques_2": TRAP_SIMPLE, "piques_3": TRAP_SIMPLE}).result == "victoire"],
		["2-1 : activer en boucle sans décalage perd", func():
			return play("2-1", {"piques_1": SPAM, "piques_2": SPAM, "piques_3": SPAM}).result == "defaite"],
		["2-1 : solution courte avec décalage gagne", func():
			var sim := play("2-1", {"piques_1": SPAM, "piques_2": SPAM_DECALE, "piques_3": SPAM_DECALE})
			return sim.result == "victoire" and sim.scores().taille == 8],
		["2-2 : le voleur contourne le piège", func():
			return play("2-2", {"piques": TRAP_SIMPLE, "squelette": W}).result == "defaite"],
		["2-2 : squelette qui coupe la route gagne", func():
			return play("2-2", {"piques": TRAP_SIMPLE, "squelette": "deplacer('haut')\ndeplacer('droite')\ndeplacer('droite')\n" + W}).result == "victoire"],
		["2-3 : squelette immobile perd", func():
			return play("2-3", {"piques_a": TRAP_SIMPLE, "piques_b": TRAP_SIMPLE, "squelette": SQUELETTE_STATIQUE}).result == "defaite"],
		["2-3 : squelette devant la porte gagne", func():
			return play("2-3", {"piques_a": TRAP_SIMPLE, "piques_b": TRAP_SIMPLE, "squelette": "deplacer('haut')\ndeplacer('droite')\n" + SQUELETTE_STATIQUE}).result == "victoire"],
		["2-4 : sans déplacement, perdu", func():
			return play("2-4", {"squelette": SQUELETTE_STATIQUE}).result == "defaite"],
		["2-4 : fonction aller() gagne", func():
			return play("2-4", {"squelette": ALLER + SQUELETTE_STATIQUE}).result == "victoire"],
		["2-5 : sans squelette, perdu", func():
			return play("2-5", {"piques_haut": TRAP_SIMPLE, "piques_milieu": TRAP_SIMPLE, "piques_bas": TRAP_SIMPLE, "squelette": W}).result == "defaite"],
		["2-5 : tout coordonné gagne", func():
			return play("2-5", {"piques_haut": TRAP_SIMPLE, "piques_milieu": TRAP_SIMPLE, "piques_bas": TRAP_SIMPLE, "squelette": SQUELETTE_STATIQUE}).result == "victoire"],
		["tous les niveaux se chargent", func():
			for id in ["1-1", "1-2", "1-3", "2-1", "2-2", "2-3", "2-4", "2-5"]:
				var lv := load_level(id)
				var sim := DPSimulation.new(lv, lv.code_initial)
				if not sim.is_valid():
					return false
			return true],
	]
