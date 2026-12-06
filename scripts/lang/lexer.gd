class_name DPLexer
extends RefCounted
## Découpe le code du joueur (syntaxe proche de Python) en jetons.
## Gère l'indentation avec des jetons INDENT / DEDENT.

const KEYWORDS := [
	"if", "elif", "else", "while", "for", "in", "def", "return",
	"break", "continue", "pass", "and", "or", "not", "True", "False", "None",
]

const OPS3 := ["//="]
const OPS2 := ["==", "!=", "<=", ">=", "//", "+=", "-=", "*=", "/=", "%="]
const OPS1 := "+-*/%<>=()[],:."

var error: String = ""
var error_line: int = 0


func tokenize(source: String) -> Array:
	var tokens: Array = []
	var indents: Array = [0]
	var lines := source.replace("\r\n", "\n").replace("\t", "    ").split("\n")
	var depth := 0  # parenthèses ouvertes : on ignore les retours à la ligne dedans
	for li in lines.size():
		var line: String = lines[li]
		var line_no := li + 1
		var stripped := line.strip_edges()
		if depth == 0 and (stripped == "" or stripped.begins_with("#")):
			continue
		if depth == 0:
			var col := 0
			while col < line.length() and line[col] == " ":
				col += 1
			if col > indents[-1]:
				indents.append(col)
				tokens.append(_tok("INDENT", null, line_no))
			else:
				while col < indents[-1]:
					indents.pop_back()
					tokens.append(_tok("DEDENT", null, line_no))
				if col != indents[-1]:
					return _fail("Indentation incohérente", line_no)
		var i := 0
		while i < line.length():
			var c := line[i]
			if c == " ":
				i += 1
				continue
			if c == "#":
				break
			if _is_digit(c):
				var j := i
				var is_float := false
				while j < line.length() and (_is_digit(line[j]) or (line[j] == "." and not is_float)):
					if line[j] == ".":
						is_float = true
					j += 1
				var text := line.substr(i, j - i)
				tokens.append(_tok("NUM", float(text) if is_float else int(text), line_no))
				i = j
				continue
			if _is_name_start(c):
				var j := i
				while j < line.length() and _is_name_char(line[j]):
					j += 1
				var word := line.substr(i, j - i)
				if word in KEYWORDS:
					tokens.append(_tok("KW", word, line_no))
				else:
					tokens.append(_tok("NAME", word, line_no))
				i = j
				continue
			if c == "\"" or c == "'":
				var j := i + 1
				var s := ""
				while j < line.length() and line[j] != c:
					s += line[j]
					j += 1
				if j >= line.length():
					return _fail("Texte non fermé (il manque un guillemet)", line_no)
				tokens.append(_tok("STR", s, line_no))
				i = j + 1
				continue
			var three := line.substr(i, 3)
			var two := line.substr(i, 2)
			if three in OPS3:
				tokens.append(_tok("OP", three, line_no))
				i += 3
				continue
			if two in OPS2:
				tokens.append(_tok("OP", two, line_no))
				i += 2
				continue
			if OPS1.contains(c):
				if c == "(" or c == "[":
					depth += 1
				elif c == ")" or c == "]":
					depth = max(0, depth - 1)
				tokens.append(_tok("OP", c, line_no))
				i += 1
				continue
			return _fail("Caractère inconnu : '%s'" % c, line_no)
		if depth == 0:
			tokens.append(_tok("NEWLINE", null, line_no))
	var last_line := lines.size()
	while indents.size() > 1:
		indents.pop_back()
		tokens.append(_tok("DEDENT", null, last_line))
	tokens.append(_tok("EOF", null, last_line))
	return tokens


func _tok(t: String, v, line: int) -> Dictionary:
	return {"t": t, "v": v, "line": line}


func _fail(msg: String, line: int) -> Array:
	error = msg
	error_line = line
	return []


static func _is_digit(c: String) -> bool:
	return c >= "0" and c <= "9"


static func _is_name_start(c: String) -> bool:
	return (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or c == "_" or c.unicode_at(0) > 127


static func _is_name_char(c: String) -> bool:
	return _is_name_start(c) or _is_digit(c)
