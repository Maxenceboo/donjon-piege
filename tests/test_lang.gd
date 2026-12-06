extends RefCounted
## Tests de l'interpréteur.

class FakeHost:
	var last_error := ""
	var sensors := {"valeur": 7}
	func host_has(n): return n in ["agir", "valeur"]
	func host_is_action(n): return n == "agir"
	func host_call(n, _a): return sensors[n]


static func run_actions(src: String, turns: int = 50) -> Dictionary:
	var p := DPProgram.compile(src)
	if not p.ok:
		return {"compile_error": p.error, "line": p.error_line}
	var vm := p.make_vm(FakeHost.new())
	var acts := []
	for t in turns:
		var r := vm.run_turn()
		if vm.error != "":
			return {"error": vm.error, "line": vm.error_line, "acts": acts}
		if r.is_empty():
			if vm.halted:
				break
			acts.append("wait")
		else:
			acts.append([r.action, r.args])
	return {"acts": acts, "size": p.size, "globals": vm.globals}


static func tests() -> Array:
	return [
		["affectation et calcul", func():
			var r := run_actions("x = 2 + 3 * 4\ny = (x - 4) // 3\nz = x % 5")
			return r.globals.x == 14 and r.globals.y == 3 and r.globals.z == 4],
		["boucle while + action", func():
			var r := run_actions("i = 0\nwhile i < 3:\n    agir(i)\n    i += 1")
			return r.acts == [["agir", [0]], ["agir", [1]], ["agir", [2]]]],
		["for range + break/continue", func():
			var r := run_actions("for i in range(10):\n    if i == 1:\n        continue\n    if i == 4:\n        break\n    agir(i)")
			return r.acts == [["agir", [0]], ["agir", [2]], ["agir", [3]]]],
		["if/elif/else", func():
			var r := run_actions("v = valeur()\nif v < 5:\n    agir('a')\nelif v < 10:\n    agir('b')\nelse:\n    agir('c')")
			return r.acts == [["agir", ["b"]]]],
		["fonctions et return", func():
			var r := run_actions("def carre(n):\n    return n * n\n\ndef f(a, b):\n    agir(carre(a) + b)\n\nf(3, 1)\nf(2, 0)")
			return r.acts == [["agir", [10]], ["agir", [4]]]],
		["récursion", func():
			var r := run_actions("def fact(n):\n    if n <= 1:\n        return 1\n    return n * fact(n - 1)\nx = fact(5)")
			return r.globals.x == 120],
		["return dans une boucle for", func():
			var r := run_actions("def premier_pair(l):\n    for x in l:\n        if x % 2 == 0:\n            return x\n    return None\na = premier_pair([3, 5, 8, 10])\nb = premier_pair([1])")
			return r.globals.a == 8 and r.globals.b == null],
		["listes", func():
			var r := run_actions("l = [1, 2]\nl.append(5)\nl[0] = 9\nl[1] += 10\nn = len(l)\nd = l[-1]\nm = max(l)\nt = 5 in l")
			return r.globals.l == [9, 12, 5] and r.globals.n == 3 and r.globals.d == 5 and r.globals.m == 12 and r.globals.t == true],
		["and / or court-circuit", func():
			var r := run_actions("a = False and agir(1)\nb = True or agir(2)\nc = 0 or 'x'\nd = not 0")
			return r.acts.is_empty() and r.globals.a == false and r.globals.b == true and r.globals.c == "x" and r.globals.d == true],
		["boucle infinie sans action = attente", func():
			var r := run_actions("while True:\n    x = 1", 3)
			return r.acts == ["wait", "wait", "wait"]],
		["boucle infinie avec action", func():
			var r := run_actions("while True:\n    agir()", 4)
			return r.acts.size() == 4],
		["compte des instructions", func():
			var r := run_actions("while True:\n    if valeur() > 3:\n        agir()\n    else:\n        pass")
			return r.size == 4],
		["commentaires et lignes vides", func():
			var r := run_actions("# début\n\nx = 1  # un\n\n# fin\n")
			return r.globals.x == 1 and r.size == 1],
		["erreur : variable inconnue", func():
			var r := run_actions("x = 1\ny = z + 1")
			return r.get("error", "").contains("z") and r.line == 2],
		["erreur : indentation", func():
			var r := run_actions("if True:\nagir()")
			return r.has("compile_error")],
		["erreur : deux-points manquants", func():
			var r := run_actions("while True\n    agir()")
			return r.has("compile_error") and r.line == 1],
		["erreur : fonction inconnue", func():
			var r := run_actions("voler()")
			return r.get("error", "").contains("voler")],
		["erreur : division par zéro", func():
			var r := run_actions("x = 1 / 0")
			return r.get("error", "").contains("zéro")],
		["récursion infinie arrêtée", func():
			var r := run_actions("def f():\n    return f()\nf()")
			return r.get("error", "") != ""],
	]
