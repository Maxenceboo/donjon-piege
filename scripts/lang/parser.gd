class_name DPParser
extends RefCounted
## Transforme les jetons en arbre syntaxique (dictionnaires).
## Compte aussi les instructions, qui servent au score « Taille ».

var tokens: Array = []
var pos: int = 0
var error: String = ""
var error_line: int = 0
var statement_count: int = 0


class ParseError:
	var msg: String
	var line: int
	func _init(m: String, l: int) -> void:
		msg = m
		line = l


var _err: ParseError = null


## Renvoie la liste des instructions du programme, ou null en cas d'erreur.
func parse(toks: Array):
	tokens = toks
	pos = 0
	statement_count = 0
	_err = null
	var body := []
	while not _check("EOF"):
		if _check("NEWLINE"):
			_advance()
			continue
		var s = _statement()
		if _err:
			break
		body.append(s)
	if _err:
		error = _err.msg
		error_line = _err.line
		return null
	return body


# --- utilitaires ---

func _peek() -> Dictionary:
	return tokens[pos]


func _advance() -> Dictionary:
	var t: Dictionary = tokens[pos]
	if pos < tokens.size() - 1:
		pos += 1
	return t


func _check(t: String, v = null) -> bool:
	var tok: Dictionary = tokens[pos]
	if tok.t != t:
		return false
	return v == null or tok.v == v


func _match(t: String, v = null) -> bool:
	if _check(t, v):
		_advance()
		return true
	return false


func _expect(t: String, v, msg: String) -> Dictionary:
	if _check(t, v):
		return _advance()
	_fail(msg)
	return {}


func _fail(msg: String) -> void:
	if _err == null:
		_err = ParseError.new(msg, _peek().line)


# --- instructions ---

func _statement():
	if _err:
		return null
	var tok := _peek()
	var line: int = tok.line
	if tok.t == "KW":
		match tok.v:
			"if":
				return _if_stmt()
			"while":
				_advance()
				statement_count += 1
				var cond = _expr()
				var body = _block()
				return {"k": "while", "cond": cond, "body": body, "line": line}
			"for":
				_advance()
				statement_count += 1
				var name_tok := _expect("NAME", null, "Il faut un nom de variable après « for »")
				_expect("KW", "in", "Il manque « in » dans la boucle for")
				var iter = _expr()
				var body = _block()
				return {"k": "for", "var": name_tok.get("v", ""), "iter": iter, "body": body, "line": line}
			"def":
				_advance()
				statement_count += 1
				var name_tok := _expect("NAME", null, "Il faut un nom de fonction après « def »")
				_expect("OP", "(", "Il manque « ( » après le nom de la fonction")
				var params := []
				if not _check("OP", ")"):
					while true:
						var p := _expect("NAME", null, "Paramètre invalide")
						params.append(p.get("v", ""))
						if not _match("OP", ","):
							break
				_expect("OP", ")", "Il manque « ) »")
				var body = _block()
				return {"k": "def", "name": name_tok.get("v", ""), "params": params, "body": body, "line": line}
			"return":
				_advance()
				statement_count += 1
				var e = null
				if not _check("NEWLINE"):
					e = _expr()
				_end_simple()
				return {"k": "return", "e": e, "line": line}
			"break", "continue", "pass":
				_advance()
				statement_count += 1
				_end_simple()
				return {"k": tok.v, "line": line}
	# instruction simple : expression ou affectation
	statement_count += 1
	var e = _expr()
	if _check("OP") and _peek().v in ["=", "+=", "-=", "*=", "/=", "//=", "%="]:
		var op: String = _advance().v
		if e == null or not (e.k == "name" or e.k == "index"):
			_fail("On ne peut affecter une valeur qu'à une variable ou un élément de liste")
			return null
		var value = _expr()
		_end_simple()
		return {"k": "assign", "target": e, "op": op, "e": value, "line": line}
	_end_simple()
	return {"k": "expr", "e": e, "line": line}


func _end_simple() -> void:
	if _check("EOF") or _check("DEDENT"):
		return
	_expect("NEWLINE", null, "Fin de ligne attendue")


func _if_stmt():
	var line: int = _peek().line
	_advance()
	statement_count += 1
	var branches := []
	var cond = _expr()
	branches.append([cond, _block()])
	var else_body = null
	while _check("KW", "elif"):
		_advance()
		statement_count += 1
		var c = _expr()
		branches.append([c, _block()])
	if _check("KW", "else"):
		_advance()
		else_body = _block()
	return {"k": "if", "branches": branches, "else": else_body, "line": line}


func _block() -> Array:
	_expect("OP", ":", "Il manque « : » en fin de ligne")
	_expect("NEWLINE", null, "Le bloc doit commencer à la ligne suivante")
	if not _match("INDENT"):
		_fail("Le bloc doit être indenté (décalé vers la droite)")
		return []
	var body := []
	while not _check("DEDENT") and not _check("EOF") and _err == null:
		if _check("NEWLINE"):
			_advance()
			continue
		body.append(_statement())
	_match("DEDENT")
	return body


# --- expressions (de la priorité la plus faible à la plus forte) ---

func _expr():
	return _or()


func _or():
	var a = _and()
	while _check("KW", "or"):
		var line: int = _advance().line
		a = {"k": "or", "a": a, "b": _and(), "line": line}
	return a


func _and():
	var a = _not()
	while _check("KW", "and"):
		var line: int = _advance().line
		a = {"k": "and", "a": a, "b": _not(), "line": line}
	return a


func _not():
	if _check("KW", "not"):
		var line: int = _advance().line
		return {"k": "un", "op": "not", "a": _not(), "line": line}
	return _comparison()


func _comparison():
	var a = _sum()
	while _check("OP") and _peek().v in ["==", "!=", "<", ">", "<=", ">="]:
		var t := _advance()
		a = {"k": "bin", "op": t.v, "a": a, "b": _sum(), "line": t.line}
	if _check("KW", "in"):
		var t := _advance()
		a = {"k": "bin", "op": "in", "a": a, "b": _sum(), "line": t.line}
	return a


func _sum():
	var a = _term()
	while _check("OP") and _peek().v in ["+", "-"]:
		var t := _advance()
		a = {"k": "bin", "op": t.v, "a": a, "b": _term(), "line": t.line}
	return a


func _term():
	var a = _unary()
	while _check("OP") and _peek().v in ["*", "/", "//", "%"]:
		var t := _advance()
		a = {"k": "bin", "op": t.v, "a": a, "b": _unary(), "line": t.line}
	return a


func _unary():
	if _check("OP", "-"):
		var line: int = _advance().line
		return {"k": "un", "op": "-", "a": _unary(), "line": line}
	return _postfix()


func _postfix():
	var e = _atom()
	while _err == null:
		if _check("OP", "("):
			var line: int = _advance().line
			var args := _args(")")
			if e.k == "name":
				e = {"k": "call", "f": e.v, "args": args, "line": line}
			elif e.k == "attr":
				e = {"k": "mcall", "obj": e.obj, "name": e.name, "args": args, "line": line}
			else:
				_fail("On ne peut appeler que des fonctions")
		elif _check("OP", "."):
			var line: int = _advance().line
			var n := _expect("NAME", null, "Nom attendu après le point")
			e = {"k": "attr", "obj": e, "name": n.get("v", ""), "line": line}
		elif _check("OP", "["):
			var line: int = _advance().line
			var idx = _expr()
			_expect("OP", "]", "Il manque « ] »")
			e = {"k": "index", "obj": e, "idx": idx, "line": line}
		else:
			break
	return e


func _args(close: String) -> Array:
	var args := []
	if not _check("OP", close):
		while _err == null:
			args.append(_expr())
			if not _match("OP", ","):
				break
	_expect("OP", close, "Il manque « %s »" % close)
	return args


func _atom():
	var t := _peek()
	match t.t:
		"NUM":
			_advance()
			return {"k": "const", "v": t.v, "line": t.line}
		"STR":
			_advance()
			return {"k": "const", "v": t.v, "line": t.line}
		"NAME":
			_advance()
			return {"k": "name", "v": t.v, "line": t.line}
		"KW":
			if t.v == "True" or t.v == "False" or t.v == "None":
				_advance()
				var vals := {"True": true, "False": false, "None": null}
				return {"k": "const", "v": vals[t.v], "line": t.line}
		"OP":
			if t.v == "(":
				_advance()
				var e = _expr()
				_expect("OP", ")", "Il manque « ) »")
				return e
			if t.v == "[":
				_advance()
				return {"k": "list", "items": _args("]"), "line": t.line}
	_fail("Expression attendue")
	_advance()
	return {"k": "const", "v": null, "line": t.line}
