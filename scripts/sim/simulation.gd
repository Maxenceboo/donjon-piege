class_name DPSimulation
extends RefCounted
## Simulation déterministe d'une vague, tour par tour, sans aucun rendu.
## Le même niveau + le même code donnent toujours exactement le même résultat :
## c'est ce qui permet de vérifier les scores des classements.

const MAX_TICKS := 400
const DIRS := {"haut": Vector2i(0, -1), "droite": Vector2i(1, 0), "bas": Vector2i(0, 1), "gauche": Vector2i(-1, 0)}
const DIR_ORDER := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

const HERO_STATS := {
	"guerrier": {"pv": 1, "degats": 1},
	"chevalier": {"pv": 3, "degats": 1},
	"voleur": {"pv": 1, "degats": 1, "evite_pieges": true},
}
const UNIT_STATS := {
	"piques": {"cout": 10, "recharge": 2, "degats": 1, "traversable": true},
	"squelette": {"cout": 50, "pv": 10, "degats": 2, "traversable": false},
}
## Commandes de chaque type d'unité. true = action (coûte un tour), false = capteur.
const UNIT_COMMANDS := {
	"piques": {"activer": true, "attendre": true, "heros_sur_case": false, "pret": false, "heros_proches": false},
	"squelette": {"attaquer": true, "deplacer": true, "attendre": true, "proche_heros": false, "heros_proches": false, "distance": false, "position": false},
}

var level: Dictionary
var width: int
var height: int
var walls := {}  # Vector2i -> true
var spawn := Vector2i.ZERO
var treasure := Vector2i.ZERO

var units: Array = []  # Dictionary : id, type, pos, pv, recharge, vm, program, host, line, active
var heroes: Array = []  # Dictionary : id, classe, pos, pv, alive
var waves: Array = []
var tick: int = 0
var finished: bool = false
var result: String = ""  # "victoire" | "defaite"
var reason: String = ""
var compile_errors: Dictionary = {}  # unit id -> {"msg", "line"}
var runtime_error: Dictionary = {}  # {"unit", "msg", "line"}
var _next_hero_id := 1


class UnitHost:
	var _sim: WeakRef
	var unit_id: String
	var last_error := ""

	func _init(p_sim, p_unit: Dictionary) -> void:
		_sim = weakref(p_sim)
		unit_id = p_unit.id

	var sim:
		get: return _sim.get_ref()

	var unit: Dictionary:
		get: return sim._unit_by_id(unit_id)

	func host_has(n: String) -> bool:
		return sim._command_allowed(unit, n)

	func host_is_action(n: String) -> bool:
		return DPSimulation.UNIT_COMMANDS[unit.type][n]

	func host_call(n: String, args: Array):
		var r = sim._sensor(unit, n, args)
		if r is Dictionary and r.has("__error"):
			last_error = r.__error
			return null
		return r


func _init(p_level: Dictionary, sources: Dictionary) -> void:
	level = p_level
	var rows: Array = level.grille
	height = rows.size()
	width = 0
	for y in height:
		var row: String = rows[y]
		width = max(width, row.length())
		for x in row.length():
			var c := row[x]
			var p := Vector2i(x, y)
			if c == "#":
				walls[p] = true
			elif c == "S":
				spawn = p
			elif c == "T":
				treasure = p
	for u in level.unites:
		var unit := {
			"id": u.id, "type": u.type, "pos": Vector2i(u.x, u.y),
			"pv": UNIT_STATS[u.type].get("pv", 0), "recharge": 0,
			"active": false, "line": 0, "alive": true,
		}
		var src: String = sources.get(u.id, "")
		var prog := DPProgram.compile(src)
		if not prog.ok:
			compile_errors[u.id] = {"msg": prog.error, "line": prog.error_line}
		unit.program = prog
		unit.host = UnitHost.new(self, unit)
		unit.vm = prog.make_vm(unit.host) if prog.ok else null
		units.append(unit)
	waves = level.vagues.duplicate(true)


func is_valid() -> bool:
	return compile_errors.is_empty()


## Scores de la solution (valables seulement en cas de victoire).
func scores() -> Dictionary:
	var size := 0
	var cost := 0
	for u in units:
		size += u.program.size
		cost += UNIT_STATS[u.type].cout
	return {"taille": size, "vitesse": tick, "cout": cost}


func run_to_end() -> void:
	while not finished:
		step()


## Joue un tour. Renvoie la liste des événements, utile pour l'affichage.
func step() -> Array:
	var ev: Array = []
	if finished:
		return ev
	if not is_valid():
		_finish("defaite", "Le code contient une erreur", ev)
		return ev
	# 1. Arrivée des héros prévus à ce tour
	for w in waves:
		if int(w.tour) == tick:
			var stats: Dictionary = HERO_STATS[w.classe]
			var h := {"id": _next_hero_id, "classe": w.classe, "pos": spawn, "pv": stats.pv, "alive": true}
			_next_hero_id += 1
			heroes.append(h)
			ev.append({"type": "arrivee", "hero": h.id, "pos": spawn})
	# 2. Chaque unité exécute son programme jusqu'à sa prochaine action
	var actions: Array = []
	for u in units:
		if u.recharge > 0:
			u.recharge -= 1
	for u in units:
		u.active = false
		if not u.alive or u.vm == null:
			actions.append({})
			continue
		var a: Dictionary = u.vm.run_turn()
		u.line = u.vm.current_line
		if u.vm.error != "":
			runtime_error = {"unit": u.id, "msg": u.vm.error, "line": u.vm.error_line}
			_finish("defaite", "Erreur dans le code de %s, ligne %d : %s" % [u.id, u.vm.error_line, u.vm.error], ev)
			return ev
		actions.append(a)
	# 3. Résolution des actions, dans l'ordre des unités
	for i in units.size():
		var u: Dictionary = units[i]
		var a: Dictionary = actions[i]
		if a.is_empty():
			continue
		_resolve(u, a, ev)
	_remove_dead(ev)
	# 4. Les héros avancent d'une case vers le trésor
	for h in heroes:
		if not h.alive:
			continue
		var nxt = null
		if HERO_STATS[h.classe].get("evite_pieges", false):
			nxt = _next_step(h.pos, true, true)
		if nxt == null:
			nxt = _next_step(h.pos, true)
		if nxt == null:
			# Chemin bloqué par un monstre : le héros avance quand même vers lui et l'attaque.
			nxt = _next_step(h.pos, false)
			if nxt == null:
				continue
			var blocker = _unit_at(nxt)
			if blocker != null and not UNIT_STATS[blocker.type].traversable:
				_damage_unit(blocker, HERO_STATS[h.classe].degats, h, ev)
				continue
		var old: Vector2i = h.pos
		h.pos = nxt
		ev.append({"type": "deplacement", "hero": h.id, "de": old, "vers": nxt})
		if nxt == treasure:
			ev.append({"type": "tresor", "hero": h.id})
			tick += 1
			_finish("defaite", "Un %s a volé le trésor !" % h.classe, ev)
			return ev
	tick += 1
	# 5. Fin de la vague ?
	var pending := false
	for w in waves:
		if int(w.tour) >= tick:
			pending = true
	var alive := heroes.any(func(h): return h.alive)
	if not pending and not alive:
		_finish("victoire", "Tous les héros ont été arrêtés", ev)
	elif tick >= MAX_TICKS:
		_finish("defaite", "Temps écoulé", ev)
	return ev


func _finish(res: String, why: String, ev: Array) -> void:
	finished = true
	result = res
	reason = why
	ev.append({"type": "fin", "resultat": res, "raison": why})


func _resolve(u: Dictionary, a: Dictionary, ev: Array) -> void:
	var stats: Dictionary = UNIT_STATS[u.type]
	match a.action:
		"attendre":
			pass
		"activer":
			if u.recharge > 0:
				ev.append({"type": "rate", "unite": u.id})
				return
			u.recharge = stats.recharge
			u.active = true
			ev.append({"type": "activation", "unite": u.id})
			for h in heroes:
				if h.alive and h.pos == u.pos:
					_damage_hero(h, stats.degats, u, ev)
		"attaquer":
			var target = a.args[0] if a.args.size() > 0 else null
			var h = _hero_by_id(target.id) if target is Dictionary and target.has("id") else null
			if h == null or not h.alive or _dist(h.pos, u.pos) > 1:
				ev.append({"type": "rate", "unite": u.id})
				return
			ev.append({"type": "attaque", "unite": u.id, "hero": h.id})
			_damage_hero(h, stats.degats, u, ev)
		"deplacer":
			var d = a.args[0] if a.args.size() > 0 else ""
			if not DIRS.has(d):
				ev.append({"type": "rate", "unite": u.id})
				return
			var np: Vector2i = u.pos + DIRS[d]
			if _walkable(np) and _unit_at(np) == null and np != treasure and np != spawn:
				ev.append({"type": "deplacement_unite", "unite": u.id, "de": u.pos, "vers": np})
				u.pos = np
			else:
				ev.append({"type": "rate", "unite": u.id})


func _damage_hero(h: Dictionary, dmg: int, by: Dictionary, ev: Array) -> void:
	h.pv -= dmg
	ev.append({"type": "degats", "hero": h.id, "par": by.id, "pv": h.pv})


func _damage_unit(u: Dictionary, dmg: int, h: Dictionary, ev: Array) -> void:
	u.pv -= dmg
	ev.append({"type": "degats_unite", "unite": u.id, "hero": h.id, "pv": u.pv})
	if u.pv <= 0:
		u.alive = false
		ev.append({"type": "destruction", "unite": u.id})


func _remove_dead(ev: Array) -> void:
	for h in heroes:
		if h.alive and h.pv <= 0:
			h.alive = false
			ev.append({"type": "mort", "hero": h.id, "pos": h.pos})


func _unit_by_id(id: String) -> Dictionary:
	for u in units:
		if u.id == id:
			return u
	return {}


func _hero_by_id(id) -> Variant:
	for h in heroes:
		if h.id == id:
			return h
	return null


func _walkable(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < width and p.y < height and not walls.has(p)


func _unit_at(p: Vector2i) -> Variant:
	for u in units:
		if u.alive and u.pos == p:
			return u
	return null


func _blocks(p: Vector2i) -> bool:
	var u = _unit_at(p)
	return u != null and not UNIT_STATS[u.type].traversable


## Prochaine case d'un héros sur le plus court chemin vers le trésor (BFS déterministe).
func _next_step(from: Vector2i, avoid_units: bool = true, avoid_traps: bool = false) -> Variant:
	var prev := {from: from}
	var queue: Array = [from]
	var found := false
	while not queue.is_empty():
		var p: Vector2i = queue.pop_front()
		if p == treasure:
			found = true
			break
		for d in DIR_ORDER:
			var n: Vector2i = p + d
			if prev.has(n) or not _walkable(n) or (avoid_units and _blocks(n)) or (avoid_traps and _is_trap(n)):
				continue
			prev[n] = p
			queue.append(n)
	if not found:
		return null
	var cur := treasure
	while prev[cur] != from:
		cur = prev[cur]
	return cur


func _is_trap(p: Vector2i) -> bool:
	var u = _unit_at(p)
	return u != null and UNIT_STATS[u.type].traversable


func _dist(a: Vector2i, b: Vector2i) -> int:
	return abs(a.x - b.x) + abs(a.y - b.y)


func _hero_view(h: Dictionary, from: Vector2i) -> Dictionary:
	return {"id": h.id, "classe": h.classe, "pv": h.pv, "x": h.pos.x, "y": h.pos.y, "distance": _dist(h.pos, from)}


func _command_allowed(u: Dictionary, n: String) -> bool:
	if not UNIT_COMMANDS[u.type].has(n):
		return false
	var allowed: Array = level.get("commandes", [])
	return allowed.is_empty() or n in allowed


func _sensor(u: Dictionary, n: String, args: Array):
	match n:
		"heros_sur_case":
			return heroes.any(func(h): return h.alive and h.pos == u.pos)
		"pret":
			return u.recharge == 0
		"heros_proches":
			var list := []
			for h in heroes:
				if h.alive:
					list.append(_hero_view(h, u.pos))
			list.sort_custom(func(a, b): return a.distance < b.distance or (a.distance == b.distance and a.id < b.id))
			return list
		"proche_heros":
			var list: Array = _sensor(u, "heros_proches", [])
			return list[0] if not list.is_empty() else null
		"distance":
			if args.size() != 1 or not (args[0] is Dictionary) or not args[0].has("x"):
				return {"__error": "distance() attend un héros"}
			return _dist(Vector2i(args[0].x, args[0].y), u.pos)
		"position":
			return [u.pos.x, u.pos.y]
	return {"__error": "Commande inconnue : %s" % n}
