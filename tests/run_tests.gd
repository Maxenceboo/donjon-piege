extends SceneTree
## Lance tous les tests : godot --headless --script res://tests/run_tests.gd

const SUITES := ["res://tests/test_lang.gd", "res://tests/test_sim.gd"]


func _init() -> void:
	var failed := 0
	var total := 0
	for path in SUITES:
		if not ResourceLoader.exists(path):
			continue
		var suite = load(path)
		for t in suite.tests():
			total += 1
			var ok = t[1].call()
			if ok != true:
				failed += 1
				print("ÉCHEC  ", path.get_file(), " : ", t[0])
	print("%d / %d tests réussis" % [total - failed, total])
	quit(1 if failed > 0 else 0)
