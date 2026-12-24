extends SceneTree
## Bakes every BitKilnRecipe in the project without opening the editor, for build
## scripts and CI:
##
##     godot --headless --script res://addons/bitkiln/tools/bake_all.gd
##
## On a fresh checkout, run [code]godot --headless --import[/code] first, so the project's
## classes (BitKilnRecipe and the ops) are registered.
##
## Exits with code 1 if any recipe fails or can't be loaded. CanvasTexture outputs need the editor to import
## their PNGs first, so they're reported and skipped here; open the editor once (or bake
## from the dock) to create them.


func _init() -> void:
	var recipes := PackedStringArray()
	_find_recipes("res://", recipes)
	var failed := 0
	# What the editor baked here before, if anything: tells palettes changed by hand.
	var records := ConfigFile.new()
	records.load("res://.godot/editor/bitkiln.cfg")
	for path in recipes:
		var recipe := load(path) as BitKilnRecipe
		var problem := BitKilnBaker.load_problem(path)
		if recipe == null or not problem.is_empty():
			printerr("%s: FAILED\n  error: %s" % [path, problem if not problem.is_empty() else "couldn't load the recipe; see the messages above."])
			failed += 1
			continue
		var result := BitKilnBaker.bake(recipe, Callable(), PackedStringArray(), records.get_value("sums", path, {}))
		var status := "ok" if result.ok else "FAILED"
		var editor_made := result.canvas_textures + result.sprite_frames + result.tile_sets
		print("%s: %s (%d written, %d up to date)" % [path, status, result.written.size(),
			result.files.size() - result.written.size() - editor_made.size()])
		for error in result.errors:
			printerr("  error: ", error)
			failed += 1
		for warning in result.warnings:
			print("  warning: ", warning)
		for spec in editor_made:
			print("  skipped %s: made by the editor once the PNGs are imported" % spec.path)
	print("%d recipe%s baked, %d error%s." % [recipes.size(), "" if recipes.size() == 1 else "s", failed,
		"" if failed == 1 else "s"])
	quit(1 if failed > 0 else 0)


func _find_recipes(dir_path: String, found: PackedStringArray) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null or FileAccess.file_exists(dir_path.path_join(".gdignore")):
		return
	for sub in dir.get_directories():
		if not sub.begins_with("."):
			_find_recipes(dir_path.path_join(sub), found)
	for file in dir.get_files():
		if file.get_extension() != "tres":
			continue
		var path := dir_path.path_join(file)
		var handle := FileAccess.open(path, FileAccess.READ)
		if handle != null and 'script_class="BitKilnRecipe"' in handle.get_line():
			found.append(path)
