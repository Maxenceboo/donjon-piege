class_name DPProgram
extends RefCounted
## Point d'entrée : compile le code source d'une unité.

var ok: bool = false
var error: String = ""
var error_line: int = 0
var size: int = 0  # nombre d'instructions (score « Taille »)
var code: Array = []
var functions: Dictionary = {}


static func compile(source: String) -> DPProgram:
	var p := DPProgram.new()
	var lx := DPLexer.new()
	var toks := lx.tokenize(source)
	if lx.error != "":
		p.error = lx.error
		p.error_line = lx.error_line
		return p
	var ps := DPParser.new()
	var ast = ps.parse(toks)
	if ast == null:
		p.error = ps.error
		p.error_line = ps.error_line
		return p
	var cp := DPCompiler.new()
	if not cp.compile(ast):
		p.error = cp.error
		p.error_line = cp.error_line
		return p
	p.ok = true
	p.size = ps.statement_count
	p.code = cp.code
	p.functions = cp.functions
	return p


func make_vm(host: Object) -> DPVM:
	return DPVM.new(code, functions, host)
