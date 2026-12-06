extends Control
## Écran principal du prototype : éditeur de code à gauche, donjon en 3D isométrique à droite.

const LEVELS := ["1-1", "1-2", "1-3"]
const SAVE_PATH := "user://solutions.json"
const BEST_PATH := "user://meilleurs_scores.json"
const MODEL_DIR := "res://assets/models/"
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

# 3D
var world_root: Node3D
var camera: Camera3D
var hero_nodes := {}
var unit_nodes := {}
var _models := {}
var _env: Environment


func _ready() -> void:
	saved = _load_json(SAVE_PATH)
	best = _load_json(BEST_PATH)
	_build_ui()
	_load_level(0)


# ---------------------------------------------------------------- interface

func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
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
	left.add_child(top)

	desc_label = Label.new()
	desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_label.add_theme_color_override("font_color", Color("b9b6c8"))
	left.add_child(desc_label)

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
	env.ambient_light_color = Color("6c6a8a")
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = false
	env.glow_intensity = 0.4
	env.glow_hdr_threshold = 1.2
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	_env = env
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 0.9
	sun.light_color = Color("ffe6c7")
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
	_reset_sim()
	_show_best()


func _on_unit_tab(i: int) -> void:
	current_unit = level.unites[i].id
	editor.text = sources[current_unit]
	_highlight_line()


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

func _model(name: String) -> Node3D:
	if not _models.has(name):
		_models[name] = load(MODEL_DIR + name + ".glb")
	return _models[name].instantiate()


func _to_3d(p: Vector2i) -> Vector3:
	return Vector3(p.x, 0, p.y)


func _build_world() -> void:
	for c in world_root.get_children():
		c.queue_free()
	hero_nodes.clear()
	unit_nodes.clear()
	for y in sim.height:
		for x in sim.width:
			var p := Vector2i(x, y)
			if sim.walls.has(p):
				var w := _model("mur")
				w.position = _to_3d(p)
				# Murs du côté de la caméra abaissés pour voir l'intérieur de la salle
				if y == sim.height - 1 or x == sim.width - 1:
					w.scale.y = 0.22
				world_root.add_child(w)
			else:
				var f := _model("sol")
				f.position = _to_3d(p)
				world_root.add_child(f)
	var portal := _model("portail")
	portal.position = _to_3d(sim.spawn)
	world_root.add_child(portal)
	var chest := _model("tresor")
	chest.position = _to_3d(sim.treasure)
	world_root.add_child(chest)
	var glow := OmniLight3D.new()
	glow.light_color = Color("f2c14e")
	glow.light_energy = 1.5
	glow.omni_range = 2.5
	glow.position = _to_3d(sim.treasure) + Vector3(0, 0.8, 0)
	world_root.add_child(glow)
	for u in sim.units:
		var n := Node3D.new()
		n.position = _to_3d(u.pos)
		if u.type == "piques":
			n.add_child(_model("piques_base"))
			var spikes := _model("piques_pointes")
			spikes.name = "pointes"
			spikes.position.y = -0.42
			n.add_child(spikes)
		else:
			var m := _model(u.type)
			m.name = "corps"
			n.add_child(m)
		world_root.add_child(n)
		unit_nodes[u.id] = n
	# caméra isométrique centrée sur la salle
	var center := Vector3((sim.width - 1) / 2.0, 0, (sim.height - 1) / 2.0)
	camera.size = (sim.width + sim.height) * 0.58 + 0.5
	camera.position = center + Vector3(8, 9, 8)
	camera.look_at(center, Vector3.UP)


func _animate(events: Array) -> void:
	var dur := BASE_STEP_TIME / speed * 0.9
	for e in events:
		match e.type:
			"arrivee":
				var h = sim._hero_by_id(e.hero)
				var n := _model(h.classe)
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
					var t := create_tween()
					t.tween_property(n, "position", _to_3d(e.vers), dur).set_trans(Tween.TRANS_SINE)
					var hop := create_tween()
					hop.tween_property(n, "position:y", 0.12, dur / 2)
					hop.tween_property(n, "position:y", 0.0, dur / 2)
			"activation":
				var n: Node3D = unit_nodes[e.unite]
				var spikes: Node3D = n.get_node("pointes")
				var t := create_tween()
				t.tween_property(spikes, "position:y", 0.0, dur * 0.25).set_trans(Tween.TRANS_BACK)
				t.tween_interval(dur * 0.4)
				t.tween_property(spikes, "position:y", -0.42, dur * 0.35)
			"attaque":
				var n: Node3D = unit_nodes[e.unite]
				var target: Node3D = hero_nodes.get(e.hero)
				if target:
					var dir := (target.position - n.position).normalized()
					n.rotation.y = atan2(dir.x, dir.z)
					var body: Node3D = n.get_node("corps")
					var t := create_tween()
					t.tween_property(body, "position", dir * 0.35, dur * 0.3)
					t.tween_property(body, "position", Vector3.ZERO, dur * 0.4)
			"deplacement_unite":
				var n: Node3D = unit_nodes[e.unite]
				var dir: Vector2i = e.vers - e.de
				n.rotation.y = atan2(float(dir.x), float(dir.y))
				create_tween().tween_property(n, "position", _to_3d(e.vers), dur).set_trans(Tween.TRANS_SINE)
			"degats":
				var n: Node3D = hero_nodes.get(e.hero)
				if n:
					_flash(n)
			"mort":
				var n: Node3D = hero_nodes.get(e.hero)
				if n:
					hero_nodes.erase(e.hero)
					var t := create_tween().set_parallel()
					t.tween_property(n, "position:y", 1.2, dur)
					t.tween_property(n, "scale", Vector3.ONE * 0.01, dur)
					t.chain().tween_callback(n.queue_free)
					_shake(0.08)
			"destruction":
				var n: Node3D = unit_nodes[e.unite]
				create_tween().tween_property(n, "scale", Vector3.ONE * 0.01, dur)
				_shake(0.2)
			"tresor":
				_shake(0.25)


func _flash(n: Node3D) -> void:
	var t := create_tween()
	t.tween_property(n, "scale", Vector3(1.25, 0.8, 1.25), 0.06)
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
