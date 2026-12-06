extends SceneTree
## Capture d'écran automatique : godot --path . --script res://tools/screenshot.gd -- <niveau> <tours> <sortie.png> [code_unite=fichier]

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var lvl := int(args[0]) if args.size() > 0 else 0
	var turns := int(args[1]) if args.size() > 1 else 0
	var out: String = args[2] if args.size() > 2 else "/tmp/capture.png"
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main._load_level(lvl)
	for i in range(3, args.size()):
		var kv: PackedStringArray = args[i].split("=")
		main.sources[kv[0]] = FileAccess.get_file_as_string(kv[1])
	if args.size() > 3:
		main.editor.text = main.sources[main.current_unit]
		main._reset_sim()
	for t in turns:
		main._do_step()
		for f in 30:
			await process_frame
	for f in 20:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png(out)
	print("capture : ", out)
	quit()
