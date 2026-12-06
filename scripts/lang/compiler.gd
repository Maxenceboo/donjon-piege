class_name DPCompiler
extends RefCounted
## Compile l'arbre syntaxique en une suite d'instructions simples (bytecode).
## Une instruction = [opération, argument, ligne].

var code: Array = []
var functions: Dictionary = {}  # nom -> {"pc": int, "params": Array}
var error: String = ""
var error_line: int = 0
var _loops: Array = []
var _pending_defs: Array = []


func compile(body: Array) -> bool:
	code = []
	functions = {}
	_loops = []
	_pending_defs = []
	_collect_defs(body)
	_block(body)
	_emit("HALT", null, 0)
	for d in _pending_defs:
		functions[d.name].pc = code.size()
		var saved := _loops
		_loops = []
		_block(d.body)
		_loops = saved
		_emit("CONST", null, d.line)
		_emit("RET", null, d.line)
	return error == ""


func _collect_defs(body: Array) -> void:
	for s in body:
		if s.k == "def":
			if functions.has(s.name):
				_fail("La fonction « %s » est définie deux fois" % s.name, s.line)
			functions[s.name] = {"pc": -1, "params": s.params}
			_pending_defs.append(s)


func _emit(op: String, arg, line: int) -> int:
	code.append([op, arg, line])
	return code.size() - 1


func _patch(at: int, target: int) -> void:
	code[at][1] = target


func _fail(msg: String, line: int) -> void:
	if error == "":
		error = msg
		error_line = line


func _block(body: Array) -> void:
	for s in body:
		_stmt(s)


func _stmt(s: Dictionary) -> void:
	match s.k:
		"expr":
			_expr(s.e)
			_emit("POP", null, s.line)
		"assign":
			var t: Dictionary = s.target
			if t.k == "name":
				if s.op != "=":
					_emit("LOAD", t.v, s.line)
					_expr(s.e)
					_emit("BIN", s.op.substr(0, s.op.length() - 1), s.line)
				else:
					_expr(s.e)
				_emit("STORE", t.v, s.line)
			else:  # élément de liste
				_expr(t.obj)
				_expr(t.idx)
				if s.op != "=":
					_expr(t.obj)
					_expr(t.idx)
					_emit("INDEX", null, s.line)
					_expr(s.e)
					_emit("BIN", s.op.substr(0, s.op.length() - 1), s.line)
				else:
					_expr(s.e)
				_emit("SETINDEX", null, s.line)
		"if":
			var ends := []
			for br in s.branches:
				_expr(br[0])
				var jf := _emit("JF", -1, s.line)
				_block(br[1])
				ends.append(_emit("JMP", -1, s.line))
				_patch(jf, code.size())
			if s.else != null:
				_block(s.else)
			for e in ends:
				_patch(e, code.size())
		"while":
			var top := code.size()
			_expr(s.cond)
			var jf := _emit("JF", -1, s.line)
			_loops.append({"for": false, "breaks": [], "top": top})
			_block(s.body)
			_emit("JMP", top, s.line)
			var loop: Dictionary = _loops.pop_back()
			_patch(jf, code.size())
			for b in loop.breaks:
				_patch(b, code.size())
		"for":
			_expr(s.iter)
			_emit("GETITER", null, s.line)
			var top := code.size()
			var fn := _emit("FORNEXT", -1, s.line)
			_emit("STORE", s.var, s.line)
			_loops.append({"for": true, "breaks": [], "top": top})
			_block(s.body)
			_emit("JMP", top, s.line)
			var loop: Dictionary = _loops.pop_back()
			_patch(fn, code.size())
			for b in loop.breaks:
				_patch(b, code.size())
		"break":
			if _loops.is_empty():
				_fail("« break » en dehors d'une boucle", s.line)
				return
			var loop: Dictionary = _loops[-1]
			if loop.for:
				_emit("POP", null, s.line)  # retire l'itérateur
			loop.breaks.append(_emit("JMP", -1, s.line))
		"continue":
			if _loops.is_empty():
				_fail("« continue » en dehors d'une boucle", s.line)
				return
			_emit("JMP", _loops[-1].top, s.line)
		"pass":
			pass
		"def":
			pass  # compilée après le programme principal
		"return":
			if s.e == null:
				_emit("CONST", null, s.line)
			else:
				_expr(s.e)
			_emit("RET", null, s.line)
		_:
			_fail("Instruction inconnue", s.get("line", 0))


func _expr(e) -> void:
	if e == null:
		_emit("CONST", null, 0)
		return
	match e.k:
		"const":
			_emit("CONST", e.v, e.line)
		"name":
			_emit("LOAD", e.v, e.line)
		"bin":
			_expr(e.a)
			_expr(e.b)
			_emit("BIN", e.op, e.line)
		"un":
			_expr(e.a)
			_emit("NOT" if e.op == "not" else "NEG", null, e.line)
		"and", "or":
			_expr(e.a)
			_emit("DUP", null, e.line)
			var j := _emit("JF" if e.k == "and" else "JT", -1, e.line)
			_emit("POP", null, e.line)
			_expr(e.b)
			_patch(j, code.size())
		"list":
			for it in e.items:
				_expr(it)
			_emit("LIST", e.items.size(), e.line)
		"index":
			_expr(e.obj)
			_expr(e.idx)
			_emit("INDEX", null, e.line)
		"attr":
			_expr(e.obj)
			_emit("ATTR", e.name, e.line)
		"call":
			for a in e.args:
				_expr(a)
			_emit("CALL", [e.f, e.args.size()], e.line)
		"mcall":
			_expr(e.obj)
			for a in e.args:
				_expr(a)
			_emit("MCALL", [e.name, e.args.size()], e.line)
		_:
			_fail("Expression inconnue", e.get("line", 0))
