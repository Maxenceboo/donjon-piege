extends Control
## Écran principal du prototype : éditeur de code à gauche, donjon en 3D isométrique à droite.

const LEVELS := ["1-1", "1-2", "1-3", "2-1", "2-2", "2-3", "2-4", "2-5"]
const SAVE_PATH := "user://solutions.json"
const BEST_PATH := "user://meilleurs_scores.json"
const BASE_STEP_TIME := 0.45

var level: Dictionary
var level_index := 0
var sim: DPSimulation
var sources := {}  # unit id -> code
var current_unit := ""
var playing := false
var speed := 1.0
var step_timer := 0.0
var saved := {}
var best := {}

# UI
var title_label: Label
var desc_label: Label
var unit_tabs: TabBar
var editor: CodeEdit
var status_label: RichTextLabel
var scores_label: Label
var level_select: OptionButton
var play_button: Button
var speed_button: Button
var next_button: Button
var help_panel: RichTextLabel

const COMMAND_DOCS := {
	"activer": ["activer()", "déclenche les piques. Blesse le héros sur la case. Ensuite le piège doit se recharger (2 tours)."],
	"attendre": ["attendre()", "ne fait rien pendant un tour."],
	"heros_sur_case": ["heros_sur_case()", "vrai si un héros se trouve sur la case du piège."],
	"pret": ["pret()", "vrai si le piège est rechargé et peut être activé."],
	"heros_proches": ["heros_proches()", "liste des héros vivants, du plus proche au plus loin. Chaque héros a .classe, .pv, .x, .y et .distance."],
	"proche_heros": ["proche_heros()", "le héros le plus proche, ou None s'il n'y en a aucun."],
	"distance": ["distance(heros)", "nombre de cases entre ton unité et ce héros."],
	"position": ["position()", "ta position, sous forme de liste [x, y]."],
	"attaquer": ["attaquer(heros)", "frappe un héros sur une case voisine (2 dégâts)."],
	"deplacer": ["deplacer(\"haut\")", "avance d'une case : \"haut\", \"bas\", \"gauche\" ou \"droite\"."],
}
const HEROES_DOC := "[b]Héros[/b] : guerrier (1 PV), chevalier (3 PV), voleur (1 PV, contourne les pièges quand il peut)."
const SYNTAX_DOC := """[b]Langage[/b] (comme Python) :
[code]if cond:[/code] / [code]elif[/code] / [code]else:[/code]   ·   [code]while cond:[/code]   ·   [code]for i in range(3):[/code]
[code]x = 2[/code]   ·   [code]and or not[/code]   ·   [code]== != < > <= >=[/code]   ·   [code]def nom(a):[/code] ... [code]return a[/code]
Fonctions : [code]len abs min max int str range[/code]. Listes : [code][1, 2][/code], [code]l.append(x)[/code], [code]l[0][/code].
Chaque action ([code]activer[/code], [code]attaquer[/code], [code]deplacer[/code], [code]attendre[/code]) prend un tour. Ton code tourne en boucle.
[b]Scores[/b] : taille (nombre d'instructions), vitesse (tours), coût (or des unités)."""

# 3D
var world_root: Node3D
var camera: Camera3D
var hero_nodes := {}
var unit_nodes := {}
var _models := {}
var _env: Environment
var _wall_count := 0


func _ready() -> void:
	saved = _load_json(SAVE_PATH)
	best = _load_json(BEST_PATH)
	_build_ui()
	_load_level(0)


# ---------------------------------------------------------------- interface

func _make_theme() -> Theme:
	var th := Theme.new()
	var accent := Color("f2c14e")
	var btn := StyleBoxFlat.new()
	btn.bg_color = Color("2a2836")
	btn.set_corner_radius_all(6)
	btn.content_margin_left = 14
	btn.content_margin_right = 14
	btn.content_margin_top = 8
	btn.content_margin_bottom = 8
	var hover := btn.duplicate()
	hover.bg_color = Color("383547")
	var pressed := btn.duplicate()
	pressed.bg_color = accent.darkened(0.35)
	for t in ["Button", "OptionButton"]:
		th.set_stylebox("normal", t, btn)
		th.set_stylebox("hover", t, hover)
		th.set_stylebox("pressed", t, pressed)
		th.set_stylebox("focus", t, StyleBoxEmpty.new())
		th.set_font_size("font_size", t, 16)
	var editor_box := StyleBoxFlat.new()
	editor_box.bg_color = Color("1c1b24")
	editor_box.set_corner_radius_all(8)
	editor_box.set_border_width_all(1)
	editor_box.border_color = Color("2f2d3b")
	editor_box.content_margin_left = 8
	editor_box.content_margin_top = 8
	th.set_stylebox("normal", "CodeEdit", editor_box)
	th.set_stylebox("focus", "CodeEdit", editor_box)
	th.set_color("current_line_color", "CodeEdit", Color("26252f"))
	th.set_color("executing_line_color", "CodeEdit", Color(accent, 0.25))
	var tab_sel := StyleBoxFlat.new()
	tab_sel.bg_color = Color("1c1b24")
	tab_sel.border_color = accent
	tab_sel.border_width_bottom = 2
	tab_sel.content_margin_left = 12
	tab_sel.content_margin_right = 12
	tab_sel.content_margin_top = 6
	tab_sel.content_margin_bottom = 6
	var tab_off := tab_sel.duplicate()
	tab_off.bg_color = Color("16151d")
	tab_off.border_width_bottom = 0
	th.set_stylebox("tab_selected", "TabBar", tab_sel)
	th.set_stylebox("tab_unselected", "TabBar", tab_off)
	th.set_stylebox("tab_hovered", "TabBar", tab_off)
	th.set_color("font_selected_color", "TabBar", accent)
	return th


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = _make_theme()
	var bg := ColorRect.new()
	bg.color = Color("16151d")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var split := HSplitContainer.new()
	split.set_anchors_preset(Control.PRESET_FULL_RECT)
	split.split_offset = 620
	add_child(split)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(560, 0)
	left.add_theme_constant_override("separation", 8)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	margin.add_child(left)
	split.add_child(margin)

	var top := HBoxContainer.new()
	level_select = OptionButton.new()
	for i in LEVELS.size():
		level_select.add_item("Niveau " + LEVELS[i], i)
	level_select.item_selected.connect(_load_level)
	top.add_child(level_select)
	title_label = Label.new()
	title_label.add_theme_font_size_override("font_size", 24)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title_label)
	var help_button := _button("? Aide", func(): help_panel.visible = not help_panel.visible)
	top.add_child(help_button)
	left.add_child(top)

	desc_label = Label.new()
	desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_label.add_theme_color_override("font_color", Color("b9b6c8"))
	left.add_child(desc_label)

	help_panel = RichTextLabel.new()
	help_panel.bbcode_enabled = true
	help_panel.custom_minimum_size = Vector2(0, 230)
	help_panel.add_theme_color_override("default_color", Color("cfcbe0"))
	var hp_style := StyleBoxFlat.new()
	hp_style.bg_color = Color("22202d")
	hp_style.set_corner_radius_all(6)
	hp_style.set_content_margin_all(10)
	help_panel.add_theme_stylebox_override("normal", hp_style)
	help_panel.visible = true
	left.add_child(help_panel)

	unit_tabs = TabBar.new()
	unit_tabs.tab_changed.connect(_on_unit_tab)
	left.add_child(unit_tabs)

	editor = CodeEdit.new()
	editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	editor.gutters_draw_line_numbers = true
	editor.indent_automatic = true
	editor.indent_use_spaces = true
	editor.indent_size = 4
	editor.auto_brace_completion_enabled = true
	editor.draw_tabs = false
	editor.add_theme_font_size_override("font_size", 18)
	editor.syntax_highlighter = _make_highlighter()
	editor.text_changed.connect(_on_code_changed)
	left.add_child(editor)

	status_label = RichTextLabel.new()
	status_label.bbcode_enabled = true
	status_label.fit_content = true
	status_label.custom_minimum_size = Vector2(0, 48)
	left.add_child(status_label)

	var buttons := HBoxContainer.new()
	play_button = _button("▶ Lancer", _on_play)
	buttons.add_child(play_button)
	buttons.add_child(_button("Pas à pas", _on_step))
	speed_button = _button("Vitesse x1", _on_speed)
	buttons.add_child(speed_button)
	buttons.add_child(_button("↺ Réinitialiser", _reset_sim))
	next_button = _button("Niveau suivant →", func(): _load_level(level_index + 1))
	next_button.visible = false
	buttons.add_child(next_button)
	left.add_child(buttons)

	scores_label = Label.new()
	scores_label.add_theme_color_override("font_color", Color("f2c14e"))
	left.add_child(scores_label)

	var view_container := SubViewportContainer.new()
	view_container.stretch = true
	view_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(view_container)
	var vp := SubViewport.new()
	vp.msaa_3d = Viewport.MSAA_4X
	vp.own_world_3d = true
	view_container.add_child(vp)
	world_root = Node3D.new()
	vp.add_child(world_root)
	_setup_environment(vp)


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	return b


func _make_highlighter() -> CodeHighlighter:
	var h := CodeHighlighter.new()
	h.number_color = Color("f5a97f")
	h.symbol_color = Color("c6d0f5")
	h.function_color = Color("8aadf4")
	h.member_variable_color = Color("eed49f")
	for kw in ["if", "elif", "else", "while", "for", "in", "def", "return", "break", "continue", "pass", "and", "or", "not"]:
		h.add_keyword_color(kw, Color("c6a0f6"))
	for kw in ["True", "False", "None"]:
		h.add_keyword_color(kw, Color("f5a97f"))
	h.add_color_region("#", "", Color("6e738d"), true)
	h.add_color_region("\"", "\"", Color("a6da95"))
	h.add_color_region("'", "'", Color("a6da95"))
	return h


func _setup_environment(vp: SubViewport) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR

	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("454152")
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.1
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.05
	env.adjustment_contrast = 1.08
	env.glow_enabled = false
	env.glow_intensity = 0.4
	env.glow_hdr_threshold = 1.2
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	_env = env
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 0.35
	sun.light_color = Color("cdd5ff")
	sun.shadow_enabled = true
	vp.add_child(sun)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.environment = env
	vp.add_child(camera)


# ---------------------------------------------------------------- niveaux

func _load_level(index: int) -> void:
	level_index = index
	level_select.select(index)
	level = JSON.parse_string(FileAccess.get_file_as_string("res://levels/%s.json" % LEVELS[index]))
	title_label.text = level.titre
	desc_label.text = level.description + "\nObjectif : " + level.objectif
	sources = {}
	unit_tabs.clear_tabs()
	for u in level.unites:
		var key := "%s/%s" % [level.id, u.id]
		sources[u.id] = saved.get(key, level.code_initial.get(u.id, "while True:\n    attendre()\n"))
		unit_tabs.add_tab(u.id)
	current_unit = level.unites[0].id
	unit_tabs.current_tab = 0
	editor.text = sources[current_unit]
	_update_help()
	_reset_sim()
	_show_best()


func _on_unit_tab(i: int) -> void:
	current_unit = level.unites[i].id
	editor.text = sources[current_unit]
	_update_help()
	_highlight_line()


func _update_help() -> void:
	var utype := ""
	for u in level.unites:
		if u.id == current_unit:
			utype = u.type
	var allowed: Array = level.get("commandes", [])
	var lines := ["[b]Commandes de « %s »[/b] (%s) :" % [current_unit, utype]]
	for c in DPSimulation.UNIT_COMMANDS.get(utype, {}):
		if not allowed.is_empty() and not (c in allowed):
			continue
		var d: Array = COMMAND_DOCS.get(c, [c + "()", ""])
		lines.append("  [color=#8aadf4][code]%s[/code][/color] : %s" % [d[0], d[1]])
	lines.append("")
	lines.append(HEROES_DOC)
	lines.append(SYNTAX_DOC)
	help_panel.text = "\n".join(lines)


func _on_code_changed() -> void:
	sources[current_unit] = editor.text
	saved["%s/%s" % [level.id, current_unit]] = editor.text
	_save_json(SAVE_PATH, saved)
	if sim != null and sim.tick == 0:
		_reset_sim()


# ---------------------------------------------------------------- simulation

func _reset_sim() -> void:
	playing = false
	play_button.text = "▶ Lancer"
	next_button.visible = false
	sim = DPSimulation.new(level, sources)
	_build_world()
	if not sim.is_valid():
		var uid: String = sim.compile_errors.keys()[0]
		var e: Dictionary = sim.compile_errors[uid]
		_status("[color=#ed8796]Erreur dans « %s », ligne %d : %s[/color]" % [uid, e.line, e.msg])
	else:
		_status("[color=#b9b6c8]Prêt. %d héros vont arriver.[/color]" % level.vagues.size())
	_highlight_line()


func _on_play() -> void:
	if sim.finished:
		_reset_sim()
	playing = not playing
	play_button.text = "❚❚ Pause" if playing else "▶ Lancer"
	step_timer = 0.0


func _on_step() -> void:
	playing = false
	play_button.text = "▶ Lancer"
	if sim.finished:
		_reset_sim()
	_do_step()


func _on_speed() -> void:
	speed = {1.0: 3.0, 3.0: 8.0, 8.0: 1.0}[speed]
	speed_button.text = "Vitesse x%d" % int(speed)


func _process(delta: float) -> void:
	if not playing or sim == null:
		return
	step_timer -= delta
	if step_timer <= 0.0:
		step_timer = BASE_STEP_TIME / speed
		_do_step()


func _do_step() -> void:
	if sim.finished:
		return
	var events := sim.step()
	_animate(events)
	_highlight_line()
	if not sim.finished:
		_status("Tour %d" % sim.tick)
		return
	playing = false
	play_button.text = "▶ Rejouer"
	if sim.result == "victoire":
		var s := sim.scores()
		_status("[color=#a6da95][b]Victoire ![/b] %s[/color]" % sim.reason)
		scores_label.text = "Taille : %d instructions   ·   Vitesse : %d tours   ·   Coût : %d or" % [s.taille, s.vitesse, s.cout]
		_record_best(s)
		next_button.visible = level_index + 1 < LEVELS.size()
	else:
		_status("[color=#ed8796][b]Défaite.[/b] %s[/color]" % sim.reason)


func _status(t: String) -> void:
	status_label.text = t


func _highlight_line() -> void:
	for i in editor.get_line_count():
		editor.set_line_as_executing(i, false)
	if sim == null:
		return
	var u := sim._unit_by_id(current_unit)
	if not u.is_empty() and u.line > 0 and sim.tick > 0:
		editor.set_line_as_executing(u.line - 1, true)
	if sim.runtime_error.get("unit", "") == current_unit:
		editor.set_line_as_executing(sim.runtime_error.line - 1, true)


func _record_best(s: Dictionary) -> void:
	var b: Dictionary = best.get(level.id, {})
	for k in ["taille", "vitesse", "cout"]:
		if not b.has(k) or s[k] < b[k]:
			b[k] = s[k]
	best[level.id] = b
	_save_json(BEST_PATH, best)
	_show_best()


func _show_best() -> void:
	var b: Dictionary = best.get(level.id, {})
	if b.is_empty():
		scores_label.text = "Pas encore de score sur ce niveau."
	else:
		scores_label.text = "Tes records : taille %d · vitesse %d tours · coût %d or" % [b.taille, b.vitesse, b.cout]


# ---------------------------------------------------------------- monde 3D
# Modèles 3D : packs de Quaternius (licence CC0), faits à la main, convertis en .glb.

const ASSET_DIR := "res://assets/quaternius/"
const HERO_MODELS := {"guerrier": "Male_Casual", "chevalier": "KnightCharacter", "voleur": "Male_LongSleeve"}
const UNIT_MODELS := {"squelette": "Skeleton"}
const MODEL_SCALE := {"KnightCharacter": 0.2, "Male_Casual": 0.23, "Male_LongSleeve": 0.23, "Skeleton": 0.24}
const ANIM_KEYS := {
	"idle": ["idle"],
	"walk": ["walk", "running", "run"],
	"attack": ["swordslash", "attack", "punch"],
	"death": ["death"],
}


func _load_scene(path: String) -> Node3D:
	if not _models.has(path):
		_models[path] = load(path)
	return _models[path].instantiate()


func _asset(name: String, scale: float) -> Node3D:
	var n := _load_scene(ASSET_DIR + name + ".glb")
	n.scale = Vector3.ONE * scale
	return n


## Un personnage animé : un nœud porteur (déplacé par le jeu) qui contient le modèle.
func _character(model: String) -> Node3D:
	var holder := Node3D.new()
	var m := _asset(model, MODEL_SCALE.get(model, 0.19))
	m.name = "corps"
	holder.add_child(m)
	_play(holder, "idle")
	return holder


## Joue l'animation d'un type donné (idle, walk, attack, death) quel que soit son nom dans le pack.
func _play(holder: Node3D, kind: String, then_idle := false) -> void:
	var players := holder.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	var ap: AnimationPlayer = players[0]
	var anim := _find_anim(ap, kind)
	if anim == "":
		return
	if kind == "idle" or kind == "walk":
		ap.get_animation(anim).loop_mode = Animation.LOOP_LINEAR
	ap.play(anim, 0.15)
	if then_idle:
		var idle := _find_anim(ap, "idle")
		if idle != "":
			ap.queue(idle)


func _find_anim(ap: AnimationPlayer, kind: String) -> String:
	for key in ANIM_KEYS.get(kind, []):
		for a in ap.get_animation_list():
			if a.to_lower().contains(key):
				return a
	return ""


func _to_3d(p: Vector2i) -> Vector3:
	return Vector3(p.x, 0, p.y)


func _is_floor(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < sim.width and p.y < sim.height and not sim.walls.has(p)


## Pose un pan de mur entre une case de mur et la case de sol voisine.
func _wall_piece(model: String, wall: Vector2i, floor_cell: Vector2i) -> Node3D:
	var d := Vector2(wall - floor_cell)
	var w: Node3D
	if model == "door":
		w = _asset("Arch", 0.25)
	else:
		w = _asset("Wall_Modular", 0.5)
		w.position.y = 0.5
	var mid := (Vector2(wall) + Vector2(floor_cell)) / 2.0 + d * 0.11
	w.position.x = mid.x
	w.position.z = mid.y
	if d.x != 0:
		w.rotation.y = PI / 2
	# Murs côté caméra : simple bordure basse pour voir l'intérieur
	if d.x > 0 or d.y > 0:
		w.scale.y *= 0.15
		w.position.y = 0.075
	elif model == "wall":
		_wall_count += 1
		if _wall_count % 3 == 1:
			_add_torch(Vector3(mid.x, 0, mid.y), -d)
	world_root.add_child(w)
	return w


## Torche murale avec une lumière chaude qui vacille légèrement.
func _add_torch(wall_pos: Vector3, toward_floor: Vector2) -> void:
	var t := _asset("Torch", 0.4)
	var off := Vector3(toward_floor.x, 0, toward_floor.y)
	t.position = wall_pos + off * 0.16 + Vector3(0, 0.55, 0)
	t.rotation.y = atan2(off.x, off.z)
	world_root.add_child(t)
	var light := OmniLight3D.new()
	light.light_color = Color("ff9a4a")
	light.light_energy = 1.3
	light.omni_range = 3.2
	light.omni_attenuation = 1.4
	light.position = t.position + off * 0.25 + Vector3(0, 0.3, 0)
	world_root.add_child(light)
	var flicker := light.create_tween().set_loops()
	flicker.tween_property(light, "light_energy", 1.1, 0.35 + randf() * 0.2)
	flicker.tween_property(light, "light_energy", 1.4, 0.3 + randf() * 0.2)


func _build_world() -> void:
	for c in world_root.get_children():
		c.queue_free()
	hero_nodes.clear()
	unit_nodes.clear()
	_wall_count = 0
	var door_done := false
	for y in sim.height:
		for x in sim.width:
			var p := Vector2i(x, y)
			if sim.walls.has(p):
				for d in DPSimulation.DIR_ORDER:
					var q: Vector2i = p + d
					if not _is_floor(q):
						continue
					var model := "wall"
					if q == sim.spawn and not door_done and (p - q).x <= 0 and (p - q).y <= 0:
						model = "door"
						door_done = true
					_wall_piece(model, p, q)
			else:
				var f := _asset("Floor_Modular", 0.5)
				f.position = _to_3d(p) + Vector3(0, -0.06, 0)
				world_root.add_child(f)
	var chest := _asset("Chest_Gold", 0.5)
	chest.position = _to_3d(sim.treasure)
	chest.rotation.y = PI / 4
	world_root.add_child(chest)
	var glow := OmniLight3D.new()
	glow.light_color = Color("f2c14e")
	glow.light_energy = 1.5
	glow.omni_range = 2.5
	glow.position = _to_3d(sim.treasure) + Vector3(0, 0.8, 0)
	world_root.add_child(glow)
	for u in sim.units:
		var n: Node3D
		if u.type == "piques":
			n = Node3D.new()
			var base := _asset("Trap_empty", 0.5)
			base.position.y = 0.005
			n.add_child(base)
			var spikes := _asset("Trap_spikes", 0.5)
			spikes.name = "pointes"
			spikes.position.y = -0.5
			n.add_child(spikes)
		else:
			n = _character(UNIT_MODELS[u.type])
		n.position = _to_3d(u.pos)
		world_root.add_child(n)
		unit_nodes[u.id] = n
	# caméra isométrique centrée sur la salle
	var center := Vector3((sim.width - 1) / 2.0, 0, (sim.height - 1) / 2.0)
	camera.size = (sim.width + sim.height) * 0.5 + 0.5
	camera.position = center + Vector3(8, 9, 8)
	camera.look_at(center, Vector3.UP)


func _animate(events: Array) -> void:
	var dur := BASE_STEP_TIME / speed * 0.9
	for e in events:
		match e.type:
			"arrivee":
				var h = sim._hero_by_id(e.hero)
				var n := _character(HERO_MODELS.get(h.classe, "Male_Casual"))
				n.position = _to_3d(e.pos)
				n.scale = Vector3.ONE * 0.01
				world_root.add_child(n)
				hero_nodes[e.hero] = n
				create_tween().tween_property(n, "scale", Vector3.ONE, dur)
			"deplacement":
				var n: Node3D = hero_nodes.get(e.hero)
				if n:
					var dir: Vector2i = e.vers - e.de
					n.rotation.y = atan2(float(dir.x), float(dir.y))
					_play(n, "walk")
					var t := create_tween()
					t.tween_property(n, "position", _to_3d(e.vers), dur).set_trans(Tween.TRANS_SINE)
			"activation":
				var n: Node3D = unit_nodes[e.unite]
				var spikes: Node3D = n.get_node("pointes")
				var t := create_tween()
				t.tween_property(spikes, "position:y", 0.0, dur * 0.25).set_trans(Tween.TRANS_BACK)
				t.tween_interval(dur * 0.4)
				t.tween_property(spikes, "position:y", -0.5, dur * 0.35)
			"attaque":
				var n: Node3D = unit_nodes[e.unite]
				var target: Node3D = hero_nodes.get(e.hero)
				if target:
					var dir := (target.position - n.position).normalized()
					n.rotation.y = atan2(dir.x, dir.z)
					_play(n, "attack", true)
			"deplacement_unite":
				var n: Node3D = unit_nodes[e.unite]
				var dir: Vector2i = e.vers - e.de
				n.rotation.y = atan2(float(dir.x), float(dir.y))
				_play(n, "walk")
				var t := create_tween()
				t.tween_property(n, "position", _to_3d(e.vers), dur).set_trans(Tween.TRANS_SINE)
				t.tween_callback(_play.bind(n, "idle"))
			"degats":
				var n: Node3D = hero_nodes.get(e.hero)
				if n:
					_flash(n)
			"degats_unite":
				var n: Node3D = unit_nodes[e.unite]
				_flash(n)
				var h: Node3D = hero_nodes.get(e.hero)
				if h:
					_play(h, "attack")
			"mort":
				var n: Node3D = hero_nodes.get(e.hero)
				if n:
					hero_nodes.erase(e.hero)
					_play(n, "death")
					var t := create_tween()
					t.tween_interval(dur * 1.5)
					t.tween_property(n, "scale", Vector3.ONE * 0.01, dur * 0.5)
					t.tween_callback(n.queue_free)
					_shake(0.08)
			"destruction":
				var n: Node3D = unit_nodes[e.unite]
				_play(n, "death")
				_shake(0.2)
			"tresor":
				_shake(0.25)


func _flash(n: Node3D) -> void:
	var t := create_tween()
	t.tween_property(n, "scale", Vector3(1.15, 0.9, 1.15), 0.06)
	t.tween_property(n, "scale", Vector3.ONE, 0.12)


func _shake(amount: float) -> void:
	var base := camera.position
	var t := create_tween()
	for i in 5:
		t.tween_property(camera, "position", base + Vector3(randf_range(-amount, amount), randf_range(-amount, amount), 0), 0.03)
	t.tween_property(camera, "position", base, 0.04)


# ---------------------------------------------------------------- sauvegarde

func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


func _save_json(path: String, data: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "  "))
