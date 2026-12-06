extends RefCounted
## Tests de la simulation et des niveaux.

const TRAP_SIMPLE := "while True:\n    if heros_sur_case():\n        activer()\n    else:\n        attendre()\n"
const GOLEM_STATIQUE := "while True:\n    h = proche_heros()\n    if h != None and distance(h) <= 1:\n        attaquer(h)\n    else:\n        attendre()\n"
const GOLEM_CHASSEUR := """while True:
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

const GOLEM_PORTE := "for i in range(2):\n    deplacer('bas')\nfor i in range(3):\n    deplacer('droite')\n" + GOLEM_STATIQUE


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
		["1-3 : golem immobile perd", func():
			var sim := play("1-3", {"golem": GOLEM_STATIQUE})
			return sim.result == "defaite"],
		["1-3 : golem qui garde le passage gagne", func():
			var sim := play("1-3", {"golem": GOLEM_PORTE})
			return sim.result == "victoire"],
		["déterminisme : même code = mêmes scores", func():
			var a := play("1-3", {"golem": GOLEM_PORTE})
			var b := play("1-3", {"golem": GOLEM_PORTE})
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
	]
