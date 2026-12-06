class_name DPVM
extends RefCounted
## Machine virtuelle qui exécute le bytecode d'une unité (piège ou monstre).
## Elle avance jusqu'à la prochaine ACTION (qui coûte un tour) puis rend la main.
##
## L'hôte (la simulation) fournit :
##   host_has(name) -> bool          la fonction existe-t-elle ?
##   host_is_action(name) -> bool    est-ce une action (fin de tour) ?
##   host_call(name, args) -> Variant  capteurs : renvoie une valeur immédiatement

const MAX_OPS_PER_TURN := 2000
const MAX_DEPTH := 64

var code: Array
var functions: Dictionary
var host: Object

var pc: int = 0
var stack: Array = []
var globals: Dictionary = {}
var frames: Array = []  # {"ret": int, "locals": Dictionary, "base": int}
var halted: bool = false
var error: String = ""
var error_line: int = 0
var current_line: int = 0


func _init(p_code: Array, p_functions: Dictionary, p_host: Object) -> void:
	code = p_code
	functions = p_functions
	host = p_host


## Exécute jusqu'à la prochaine action.
## Renvoie {"action": nom, "args": [...]}, ou {} si le programme est fini,
## en erreur, ou a dépassé son budget d'opérations pour ce tour (il attend).
func run_turn() -> Dictionary:
	if halted or error != "":
		return {}
	var ops := 0
	while ops < MAX_OPS_PER_TURN:
		ops += 1
		var ins: Array = code[pc]
		var op: String = ins[0]
		var arg = ins[1]
		current_line = ins[2]
		pc += 1
		match op:
			"CONST":
				stack.append(arg)
			"LOAD":
				var found := false
				if not frames.is_empty() and frames[-1].locals.has(arg):
					stack.append(frames[-1].locals[arg])
					found = true
				elif globals.has(arg):
					stack.append(globals[arg])
					found = true
				if not found:
					return _fail("Variable inconnue : « %s »" % arg)
			"STORE":
				var v = stack.pop_back()
				if frames.is_empty():
					globals[arg] = v
				else:
					frames[-1].locals[arg] = v
			"POP":
				stack.pop_back()
			"DUP":
				stack.append(stack[-1])
			"BIN":
				var b = stack.pop_back()
				var a = stack.pop_back()
				var r = _binop(arg, a, b)
				if error != "":
					return {}
				stack.append(r)
			"NOT":
				stack.append(not _truthy(stack.pop_back()))
			"NEG":
				var a = stack.pop_back()
				if not (a is int or a is float):
					return _fail("On ne peut pas mettre un signe moins devant ça")
				stack.append(-a)
			"JMP":
				pc = arg
			"JF":
				if not _truthy(stack.pop_back()):
					pc = arg
			"JT":
				if _truthy(stack.pop_back()):
					pc = arg
			"LIST":
				var items := []
				items.resize(arg)
				for i in range(arg - 1, -1, -1):
					items[i] = stack.pop_back()
				stack.append(items)
			"INDEX":
				var idx = stack.pop_back()
				var obj = stack.pop_back()
				var r = _index(obj, idx)
				if error != "":
					return {}
				stack.append(r)
			"SETINDEX":
				var v = stack.pop_back()
				var idx = stack.pop_back()
				var obj = stack.pop_back()
				if not (obj is Array) or not (idx is int):
					return _fail("On ne peut modifier qu'un élément de liste, avec un numéro entier")
				var i: int = idx if idx >= 0 else obj.size() + idx
				if i < 0 or i >= obj.size():
					return _fail("Numéro hors de la liste : %d" % idx)
				obj[i] = v
			"ATTR":
				var obj = stack.pop_back()
				if obj is Dictionary and obj.has(arg):
					stack.append(obj[arg])
				elif obj == null:
					return _fail("Impossible de lire « .%s » : la valeur est None (rien)" % arg)
				else:
					return _fail("Cette valeur n'a pas de propriété « %s »" % arg)
			"GETITER":
				var it = stack.pop_back()
				if not (it is Array):
					return _fail("On ne peut parcourir qu'une liste ou range(...)")
				stack.append({"__iter": it, "i": 0})
			"FORNEXT":
				var iter: Dictionary = stack[-1]
				if iter.i >= iter.__iter.size():
					stack.pop_back()
					pc = arg
				else:
					stack.append(iter.__iter[iter.i])
					iter.i += 1
			"CALL":
				var res := _call(arg[0], arg[1])
				if error != "":
					return {}
				if not res.is_empty():
					return res
			"MCALL":
				_method(arg[0], arg[1])
				if error != "":
					return {}
			"RET":
				var v = stack.pop_back()
				var f: Dictionary = frames.pop_back()
				stack.resize(f.base)
				stack.append(v)
				pc = f.ret
			"HALT":
				halted = true
				pc -= 1
				return {}
			_:
				return _fail("Opération interne inconnue : %s" % op)
	return {}  # budget dépassé : l'unité attend ce tour-ci


func _call(name: String, argc: int) -> Dictionary:
	var args := []
	args.resize(argc)
	for i in range(argc - 1, -1, -1):
		args[i] = stack.pop_back()
	if functions.has(name):
		var f: Dictionary = functions[name]
		if f.params.size() != argc:
			_fail("« %s » attend %d valeur(s), pas %d" % [name, f.params.size(), argc])
			return {}
		if frames.size() >= MAX_DEPTH:
			_fail("Trop d'appels imbriqués (récursion infinie ?)")
			return {}
		var locals := {}
		for i in argc:
			locals[f.params[i]] = args[i]
		frames.append({"ret": pc, "locals": locals, "base": stack.size()})
		pc = f.pc
		return {}
	match name:
		"range":
			var a := 0
			var b := 0
			var step := 1
			if argc == 1:
				b = int(args[0])
			elif argc >= 2:
				a = int(args[0])
				b = int(args[1])
				if argc == 3:
					step = int(args[2])
			if step == 0 or abs(b - a) / abs(step) > 10000:
				_fail("range() trop grand ou pas nul")
				return {}
			stack.append(range(a, b, step))
			return {}
		"len":
			if argc != 1 or not (args[0] is Array or args[0] is String):
				_fail("len() attend une liste")
				return {}
			stack.append(args[0].size() if args[0] is Array else args[0].length())
			return {}
		"abs":
			stack.append(abs(args[0]))
			return {}
		"min", "max":
			var vals: Array = args[0] if argc == 1 and args[0] is Array else args
			if vals.is_empty():
				_fail("%s() d'une liste vide" % name)
				return {}
			stack.append(vals.min() if name == "min" else vals.max())
			return {}
		"int":
			stack.append(int(args[0]))
			return {}
		"str":
			stack.append(str(args[0]))
			return {}
	if host != null and host.host_has(name):
		if host.host_is_action(name):
			stack.append(null)  # une action ne renvoie rien
			return {"action": name, "args": args}
		var v = host.host_call(name, args)
		if host.get("last_error") != null and host.last_error != "":
			_fail(host.last_error)
			host.last_error = ""
			return {}
		stack.append(v)
		return {}
	_fail("Fonction inconnue : « %s »" % name)
	return {}


func _method(name: String, argc: int) -> void:
	var args := []
	args.resize(argc)
	for i in range(argc - 1, -1, -1):
		args[i] = stack.pop_back()
	var obj = stack.pop_back()
	if obj is Array:
		match name:
			"append":
				obj.append(args[0])
				stack.append(null)
				return
			"pop":
				if obj.is_empty():
					_fail("pop() sur une liste vide")
					return
				stack.append(obj.pop_back() if argc == 0 else obj.pop_at(int(args[0])))
				return
	_fail("Méthode inconnue : « %s »" % name)


func _binop(op: String, a, b):
	if op == "==":
		return _eq(a, b)
	if op == "!=":
		return not _eq(a, b)
	if op == "in":
		if b is Array:
			for x in b:
				if _eq(x, a):
					return true
			return false
		if b is String and a is String:
			return b.contains(a)
		_fail("« in » s'utilise avec une liste")
		return null
	var num_a := a is int or a is float
	var num_b := b is int or b is float
	if op == "+" and a is String and b is String:
		return a + b
	if op == "+" and a is Array and b is Array:
		return a + b
	if not (num_a and num_b):
		_fail("Opération « %s » impossible entre %s et %s" % [op, _type_name(a), _type_name(b)])
		return null
	match op:
		"+": return a + b
		"-": return a - b
		"*": return a * b
		"/":
			if b == 0:
				_fail("Division par zéro")
				return null
			return float(a) / float(b)
		"//":
			if b == 0:
				_fail("Division par zéro")
				return null
			return int(floor(float(a) / float(b)))
		"%":
			if b == 0:
				_fail("Division par zéro")
				return null
			return posmod(int(a), int(b))
		"<": return a < b
		">": return a > b
		"<=": return a <= b
		">=": return a >= b
	_fail("Opérateur inconnu : %s" % op)
	return null


func _eq(a, b) -> bool:
	if (a is int or a is float) and (b is int or b is float):
		return a == b
	if typeof(a) != typeof(b):
		return false
	return a == b


func _index(obj, idx):
	if obj is Array or obj is String:
		if not (idx is int):
			_fail("Le numéro d'un élément doit être un entier")
			return null
		var n: int = obj.size() if obj is Array else obj.length()
		var i: int = idx if idx >= 0 else n + idx
		if i < 0 or i >= n:
			_fail("Numéro hors de la liste : %d" % idx)
			return null
		return obj[i]
	_fail("On ne peut prendre un élément que d'une liste")
	return null


func _truthy(v) -> bool:
	if v == null:
		return false
	if v is bool:
		return v
	if v is int or v is float:
		return v != 0
	if v is String:
		return v != ""
	if v is Array:
		return not v.is_empty()
	return true


func _type_name(v) -> String:
	if v == null: return "None"
	if v is bool: return "un booléen"
	if v is int or v is float: return "un nombre"
	if v is String: return "un texte"
	if v is Array: return "une liste"
	if v is Dictionary: return "un objet"
	return "une valeur"


func _fail(msg: String) -> Dictionary:
	error = msg
	error_line = current_line
	return {}
