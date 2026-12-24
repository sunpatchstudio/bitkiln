@tool
extends RefCounted
## The editor's view of every BitKilnRecipe in the project: finds them, bakes them (then
## imports what was written and builds CanvasTexture outputs), remembers what each one
## was baked from, and rebakes recipes whose source or palettes were reimported.

signal recipes_changed
## A recipe was baked: its path and the [BitKilnBaker.Result].
signal baked(recipe_path: String, result: RefCounted)

const RECIPE_CLASS := &"BitKilnRecipe"
const SETTING_DEFAULT_FILTER := "rendering/textures/canvas_textures/default_texture_filter"
const CACHE_FILE := "bitkiln.cfg"

enum Status { NEVER, BAKED, STALE, ERROR }

var _recipe_paths := PackedStringArray()
var _fingerprints := ConfigFile.new() # recipe path -> fingerprint of the last successful bake
var _errors := {} # recipe path -> true when its last bake failed
## Recipe path -> how it was loaded while a file it uses was missing, until it's complete
## again (see _check_complete()).
var _incomplete := {}
var _recipe_files := {} # resource path -> [modified time, is a recipe]
## PNG just written and about to be reimported -> its [Chain]: how one change led to it.
var _written_by := {}


## The files and recipes that led to an automatic bake, one feeding the next. When a chain
## comes back to a file it already went through, the recipes in it don't bake again, so loops stop.
class Chain:
	var files := PackedStringArray()
	var recipes := PackedStringArray()

	func with(file: String, recipe := "") -> Chain:
		var longer := Chain.new()
		longer.files = files.duplicate()
		longer.recipes = recipes.duplicate()
		if not file.is_empty():
			longer.files.append(file)
		if not recipe.is_empty():
			longer.recipes.append(recipe)
		return longer


func _init() -> void:
	_fingerprints.load(_cache_path())


## Every recipe file, sorted.
func get_recipe_paths() -> PackedStringArray:
	return _recipe_paths


## Rescans the filesystem for recipes.
func refresh() -> void:
	var found := PackedStringArray()
	_collect(EditorInterface.get_resource_filesystem().get_filesystem(), found)
	for path in _recipe_paths:
		# Added by add_recipe_path() and not scanned yet.
		if not path in found and FileAccess.file_exists(path) and EditorInterface.get_resource_filesystem().is_scanning():
			found.append(path)
	found.sort()
	if found != _recipe_paths:
		_recipe_paths = found
		recipes_changed.emit()


## Lists a recipe file right away, before the editor's next filesystem scan knows its class.
func add_recipe_path(path: String) -> void:
	if not path in _recipe_paths:
		_recipe_paths.append(path)
		_recipe_paths.sort()
		recipes_changed.emit()


func load_recipe(path: String) -> BitKilnRecipe:
	if not ResourceLoader.exists(path):
		return null
	var recipe := ResourceLoader.load(path) as BitKilnRecipe
	_check_complete(path) # may load it again, into the same object
	return recipe


## Why the recipe at [param path] can't be baked now, or "". A file it uses may be missing;
## once it's back, the recipe in memory still lacks what the editor loaded it without, so it's
## loaded again, unless it has unsaved edits. Those are never thrown away, and what it lacks
## can't be told from what was edited, so then it waits until it's saved.
func _check_complete(path: String) -> String:
	if not _incomplete.is_empty() and not _incomplete.has(path) and ResourceLoader.has_cached(path):
		var renamed := ResourceLoader.load(path)
		for old_path: String in _incomplete.keys():
			if _incomplete[old_path].recipe.get_ref() == renamed:
				_incomplete[path] = _incomplete[old_path]
				_incomplete.erase(old_path)
	var problems := BitKilnBaker.load_problems(path)
	var shown := ResourceLoader.load(path) as BitKilnRecipe if not problems.is_empty() or _incomplete.has(path) else null
	if not problems.is_empty():
		if not _incomplete.has(path):
			_incomplete[path] = {"file": problems.keys()[0], "edited": shown == null or not _is_saved(shown), "checked": ""}
			_incomplete[path].signature = _signature(shown)
		_incomplete[path].recipe = weakref(shown) # to know it by when it's renamed
		return problems.values()[0] + " Put it back, or pick another one and save the recipe."
	if not _incomplete.has(path):
		return ""
	var state: Dictionary = _incomplete[path]
	state.recipe = weakref(shown)
	var own_files := _own_files(path, {})
	var now := _signature(shown)
	for file: String in own_files:
		now += FileAccess.get_md5(file)
	if state.checked != now: # loading a copy is slow: only when something changed
		if not _is_saved(shown):
			if state.edited or _signature(shown) != state.signature:
				state.checked = now
			else:
				# Into the objects everyone holds, the ops' files before the recipe.
				var files := own_files.keys()
				files.reverse()
				for file: String in files:
					ResourceLoader.load(file, "", ResourceLoader.CACHE_MODE_REPLACE)
	if state.checked == now:
		return "%s was opened while %s was missing, and has unsaved changes. Check that it's still used, then save %s." \
			% [path.get_file(), state.file, " and ".join(own_files.keys().map(func(file: String) -> String: return file.get_file()))]
	_incomplete.erase(path)
	return ""


## The resource files the recipe at [param path] is saved in: its own, and those of its ops
## and what they use.
static func _own_files(path: String, found: Dictionary) -> Dictionary:
	found[path] = true
	for dependency in ResourceLoader.get_dependencies(path):
		var file := dependency.get_slice("::", dependency.get_slice_count("::") - 1)
		if file.get_extension() in ["tres", "res"] and not found.has(file) and ResourceLoader.exists(file):
			_own_files(file, found)
	return found


static func _signature(recipe: BitKilnRecipe) -> String:
	return BitKilnBaker.recipe_signature(recipe) if recipe != null else ""


## Whether [param recipe] is just what its file gives now.
static func _is_saved(recipe: BitKilnRecipe) -> bool:
	var saved := ResourceLoader.load(recipe.resource_path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as BitKilnRecipe
	return _signature(recipe) == _signature(saved)


func get_status(recipe: BitKilnRecipe) -> Status:
	var path := recipe.resource_path
	if _errors.has(path) or not _check_complete(path).is_empty():
		return Status.ERROR
	var stored: String = _fingerprints.get_value("fingerprints", path, "")
	if stored.is_empty():
		return Status.NEVER
	if stored != BitKilnBaker.fingerprint(recipe) or not _outputs_exist(recipe):
		return Status.STALE
	return Status.BAKED


## Bakes [param recipe], imports the files it wrote and builds its CanvasTexture, SpriteFrames
## and TileSet outputs. When it creates folders, it waits for a filesystem scan: await it.
## [param chain] is what led to this bake, when it's an automatic one.
func bake(recipe: BitKilnRecipe, chain := Chain.new()) -> BitKilnBaker.Result:
	var restored := await _restore_files(recipe.resource_path)
	var problem := _check_complete(recipe.resource_path)
	if problem.is_empty():
		problem = _lost_source(recipe)
	if not problem.is_empty():
		var failed := BitKilnBaker.Result.new()
		failed.errors.append(problem)
		_errors[recipe.resource_path] = true
		baked.emit(recipe.resource_path, failed)
		return failed
	# Files written last time whose place changed (a new output layout, a renamed source or
	# output) are moved there first, with their import settings and UIDs, so scenes and
	# resources using them keep working.
	var old_files: PackedStringArray = _fingerprints.get_value("outputs", recipe.resource_path, PackedStringArray())
	var old_keys: PackedStringArray = _fingerprints.get_value("keys", recipe.resource_path, PackedStringArray())
	var inputs := BitKilnBaker._input_files(recipe)
	for texture in BitKilnBaker.op_textures(recipe):
		inputs[texture.to_lower()] = "texture"
	var fingerprint := BitKilnBaker.fingerprint(recipe) # of what's baked: it can be edited during the waits below
	var plan: Array[Dictionary] = [] # planned_keys(), worked out only when a path changed: it runs the ops
	var moved: Array[String] = [] # from, to, from, to… (an Array: lambdas share it, unlike packed arrays)
	var relocate := func(new_path: String, index: int) -> void:
		if old_files.is_empty() or new_path in old_files or FileAccess.file_exists(new_path):
			return
		if plan.is_empty():
			plan.append(BitKilnBaker.planned_keys(recipe))
		var planned := plan[0]
		var old_index := _old_index(planned.get(new_path, ""), index, old_keys, planned.values()) \
			if old_keys.size() == old_files.size() else index
		if old_index < 0 or old_index >= old_files.size():
			return
		var old_path := old_files[old_index]
		if planned.has(old_path) or inputs.has(old_path.to_lower()) or old_path in moved or not FileAccess.file_exists(old_path):
			return
		if move_file(old_path, new_path):
			moved.append_array([old_path, new_path])
	var result := BitKilnBaker.bake(recipe, relocate, PackedStringArray(), _fingerprints.get_value("sums", recipe.resource_path, {}))
	result.warnings.append_array(restored)
	for old_path in old_files:
		if not old_path in result.files and not old_path in moved and FileAccess.file_exists(old_path):
			result.warnings.append("%s isn't written any more; delete it if nothing uses it." % old_path)
	var filesystem := EditorInterface.get_resource_filesystem()
	var to_import := PackedStringArray()
	for path in result.written:
		if path.get_extension() == "png": # GIFs aren't imported
			to_import.append(path)
			_written_by[path] = chain.with("", recipe.resource_path)
	for k in range(1, moved.size(), 2):
		if moved[k].get_extension() != "tres" and not moved[k] in to_import:
			to_import.append(moved[k])
	for path in result.files:
		# Written before (by a bake that's still waiting, or by bake_all) but not imported yet.
		if path.get_extension() == "png" and not path in to_import and not _is_imported(path) and not _is_ignored(path):
			to_import.append(path)
	# While the editor scans it can't import, and might miss what was just written.
	for frame in 600:
		if not filesystem.is_scanning():
			break
		await (Engine.get_main_loop() as SceneTree).process_frame
	var all_known := true
	for path in Array(to_import) + moved:
		if filesystem.get_filesystem_path(path.get_base_dir()) == null:
			all_known = false
	if all_known:
		for path in moved:
			filesystem.update_file(path)
		for path in result.written:
			if not path in to_import:
				filesystem.update_file(path)
		if not to_import.is_empty():
			for path in to_import:
				filesystem.update_file(path)
			filesystem.reimport_files(to_import)
	else:
		# New folders: only a scan makes the editor see them (and import what's inside).
		await _scan(to_import)
	for k in range(0, moved.size(), 2):
		result.warnings.append("Moved %s to %s." % [moved[k], moved[k + 1]])
	for spec in result.canvas_textures:
		var error := _save_canvas_texture(spec)
		if not error.is_empty():
			result.errors.append(error)
	for spec in result.sprite_frames:
		var error := _save_sprite_frames(spec)
		if not error.is_empty():
			result.errors.append(error)
	for spec in result.tile_sets:
		var error := _save_tile_set(spec)
		if not error.is_empty():
			result.errors.append(error)
	var path := recipe.resource_path
	if not path.is_empty(): # also when another output failed: these were written
		var sums: Dictionary = _fingerprints.get_value("sums", path, {})
		for file in result.files:
			if file.get_extension() == "png" and FileAccess.file_exists(file):
				sums[file] = FileAccess.get_md5(file)
		_fingerprints.set_value("sums", path, sums)
	if result.ok:
		_errors.erase(path)
		if not path.is_empty():
			_fingerprints.set_value("fingerprints", path, fingerprint)
			_fingerprints.set_value("outputs", path, result.files)
			_fingerprints.set_value("keys", path, result.keys)
			_fingerprints.save(_cache_path())
	else:
		_errors[path] = true
		_fingerprints.save(_cache_path())
	baked.emit(path, result)
	return result


## Brings back what can be before a bake: images that were replaced by a real one since their
## import failed, and palettes the recipe makes itself, written by outputs that leave out the
## ops reading them. Returns what it did, for the log.
func _restore_files(path: String) -> PackedStringArray:
	var done := PackedStringArray()
	var problems := BitKilnBaker.load_problems(path)
	if problems.is_empty():
		return done
	# As its file has it: the one in memory may lack its source too.
	var recipe := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as BitKilnRecipe
	if recipe == null:
		return done
	var again := PackedStringArray()
	var makeable := PackedStringArray()
	for file: String in problems:
		if FileAccess.file_exists(file):
			var import := ConfigFile.new()
			if import.load(file + ".import") == OK and import.get_value("remap", "valid", true) == false \
					and BitKilnBaker.load_image_file(file) != null:
				again.append(file)
			continue
		if not _makes(recipe, file):
			return done # something else is missing: what they'd make could be wrong
		makeable.append(file)
	if not again.is_empty() and not EditorInterface.get_resource_filesystem().is_scanning():
		EditorInterface.get_resource_filesystem().reimport_files(again)
	if not makeable.is_empty() and makeable.size() == problems.size():
		var made := BitKilnBaker.bake(recipe, Callable(), makeable)
		if made.ok:
			await _scan(made.written)
			for file in made.written:
				done.append("%s was missing; made it again." % file)
	return done


## Whether an output of [param recipe] writes [param file] without some of the ops.
static func _makes(recipe: BitKilnRecipe, file: String) -> bool:
	for output in recipe.outputs:
		if output == null or not output.kind in [BitKilnOutput.Kind.COLOR, BitKilnOutput.Kind.PALETTE]:
			continue
		if not recipe.ops.any(func(op: BitKilnOp) -> bool: return op != null and not (op.enabled and output.uses_op(op))):
			continue
		for index in recipe.get_run_count():
			if output.resolve(recipe.get_naming_path(index), recipe.resource_path, "") == file:
				return true
	return false


## Why a recipe without a source shouldn't be baked, or "": it had one last time, and those
## files are still there. Saving a recipe while its source is missing drops the source.
func _lost_source(recipe: BitKilnRecipe) -> String:
	var keys: PackedStringArray = _fingerprints.get_value("keys", recipe.resource_path, PackedStringArray())
	if recipe.get_source() != null or keys.is_empty():
		return ""
	var before := keys[0].get_slice("|", 0)
	if before == recipe.get_naming_path():
		return ""
	for file in get_output_files(recipe):
		if FileAccess.file_exists(file):
			return "%s has no source any more; it was baked from %s. Set it again, or to make it a blank canvas, delete %s first." \
				% [recipe.resource_path.get_file(), before, file]
	return ""


## Which of the files written last time (their [member BitKilnBaker.Result.keys] in
## [param old_keys]) the new file number [param index], holding [param key], continues; -1 for
## none. That's the one that held the same thing, or when nothing did, the one in its place
## if what it held is gone: its source was renamed or deleted, or its variant was renamed.
static func _old_index(key: String, index: int, old_keys: PackedStringArray, new_keys: Array) -> int:
	var same := old_keys.find(key)
	if same >= 0:
		return same
	if index >= old_keys.size() or old_keys[index] in new_keys:
		return -1
	var old := old_keys[index].split("|")
	var new := key.split("|")
	if old.size() != 3 or new.size() != 3 or old[1] != new[1]:
		return -1
	return index if old[0] == new[0] or not FileAccess.file_exists(old[0]) else -1


## Scans the filesystem and waits until it's done and [param imported] are imported.
func _scan(imported: PackedStringArray) -> void:
	var filesystem := EditorInterface.get_resource_filesystem()
	var tree := Engine.get_main_loop() as SceneTree
	filesystem.scan()
	var retries := 2
	for frame in 600:
		await tree.process_frame
		if filesystem.is_scanning():
			continue
		var done := true
		for path in imported:
			if not _is_imported(path) and not _is_ignored(path):
				done = false
				break
		if done or retries == 0:
			return
		retries -= 1
		# A scan that was already running when this one was asked for missed the new files.
		filesystem.scan()


## Whether [param path] is in a folder the editor leaves alone (it holds a .gdignore).
static func _is_ignored(path: String) -> bool:
	var dir := path.get_base_dir()
	while true:
		if FileAccess.file_exists(dir.path_join(".gdignore")):
			return true
		if dir == dir.get_base_dir():
			return not path.begins_with("res://")
		dir = dir.get_base_dir()
	return false


## Whether the editor knows the image at [param path] and has imported it.
## ([method ResourceLoader.exists] is true for any image file, imported or not.)
static func _is_imported(path: String) -> bool:
	return FileAccess.file_exists(path + ".import") and not EditorInterface.get_resource_filesystem().get_file_type(path).is_empty()


## Called with the files the editor just reimported: recipes with auto bake on that use
## one of them bake again, unless that file is their own doing (see [member _written_by]).
func on_resources_reimported(paths: PackedStringArray) -> void:
	var chains := {} # changed file -> what led to it; an empty chain when it changed by hand
	for path in paths:
		chains[path] = _written_by.get(path, Chain.new())
		_written_by.erase(path)
	for recipe_path in _recipe_paths:
		var recipe := load_recipe(recipe_path)
		if recipe == null or not recipe.auto_bake:
			continue
		for dependency in dependencies(recipe):
			if not chains.has(dependency):
				continue
			var chain: Chain = chains[dependency]
			if not (dependency in chain.files and recipe_path in chain.recipes):
				_bake_later.call_deferred(recipe_path, chain.with(dependency))
				break


## Files [param recipe]'s result depends on: its source and every texture its ops use,
## also through other resources (a saved op's palette, a material's lookup texture).
static func dependencies(recipe: BitKilnRecipe) -> PackedStringArray:
	var result := PackedStringArray()
	for texture in recipe.sources:
		if texture != null:
			result.append(texture.resource_path)
	result.append_array(BitKilnBaker.op_textures(recipe))
	return result


## Problems with how pixel art is imported or displayed, for the dock:
## [code]{"message": String, "fix": Callable}[/code] each.
func get_import_issues(recipe: BitKilnRecipe) -> Array[Dictionary]:
	var issues: Array[Dictionary] = []
	if int(ProjectSettings.get_setting(SETTING_DEFAULT_FILTER, 1)) != 0:
		issues.append({
			"message": "Project Settings: the default texture filter isn't Nearest, so pixel art looks blurry when scaled.",
			"fix": func() -> void:
				ProjectSettings.set_setting(SETTING_DEFAULT_FILTER, 0)
				ProjectSettings.save(),
		})
	var files := PackedStringArray()
	for texture in recipe.sources:
		if texture != null:
			files.append(texture.resource_path)
	files.append_array(get_output_files(recipe))
	var lossy := PackedStringArray()
	var mipmapped := PackedStringArray()
	for file in files:
		var import := ConfigFile.new()
		if file.get_extension() == "tres" or import.load(file + ".import") != OK:
			continue
		if int(import.get_value("params", "compress/mode", 0)) != 0:
			lossy.append(file)
		if bool(import.get_value("params", "mipmaps/generate", false)):
			mipmapped.append(file)
	if not lossy.is_empty():
		issues.append({
			"message": "%s %s compressed lossily or for the GPU, which changes colors. Lossless keeps them exact."
				% [_file_list(lossy), "is" if lossy.size() == 1 else "are"],
			"fix": func() -> void: _set_import_params(lossy, {"compress/mode": 0}),
		})
	if not mipmapped.is_empty():
		issues.append({
			"message": "%s %s mipmaps, which blur pixel art when it's drawn smaller."
				% [_file_list(mipmapped), "has" if mipmapped.size() == 1 else "have"],
			"fix": func() -> void: _set_import_params(mipmapped, {"mipmaps/generate": false}),
		})
	return issues


## The files [param recipe] wrote when it was last baked.
func get_output_files(recipe: BitKilnRecipe) -> PackedStringArray:
	return _fingerprints.get_value("outputs", recipe.resource_path, PackedStringArray())


func _outputs_exist(recipe: BitKilnRecipe) -> bool:
	for file in get_output_files(recipe):
		if not FileAccess.file_exists(file):
			return false
	return true


func _bake_later(recipe_path: String, chain: Chain) -> void:
	# Deferred calls run while the editor flushes its message queue, where reimporting the
	# outputs can't show its progress dialog: bake on the next frame instead.
	await (Engine.get_main_loop() as SceneTree).process_frame
	var recipe := load_recipe(recipe_path)
	if recipe != null and get_status(recipe) != Status.BAKED:
		await bake(recipe, chain)


func _save_canvas_texture(spec: Dictionary) -> String:
	var path: String = spec.path
	var diffuse := ResourceLoader.load(spec.diffuse) as Texture2D
	var normal := ResourceLoader.load(spec.normal) as Texture2D
	if diffuse == null or normal == null:
		return "%s: the color or normal PNG isn't imported yet; bake again." % path.get_file()
	var texture: CanvasTexture
	if ResourceLoader.exists(path):
		texture = ResourceLoader.load(path) as CanvasTexture
	if texture == null:
		texture = CanvasTexture.new()
		texture.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if texture.diffuse_texture == diffuse and texture.normal_texture == normal and _is_current(path, [spec.diffuse, spec.normal]):
		return ""
	texture.diffuse_texture = diffuse
	texture.normal_texture = normal
	return _save_resource(texture, path)


func _save_sprite_frames(spec: Dictionary) -> String:
	var path: String = spec.path
	var texture := ResourceLoader.load(spec.texture) as Texture2D
	if texture == null:
		return "%s: the color PNG isn't imported yet; bake again." % path.get_file()
	var frames := ResourceLoader.load(path) as SpriteFrames if ResourceLoader.exists(path) else null
	var grid: Vector2i = spec.frames
	var size: Vector2i = spec.frame_size
	var empty: PackedInt32Array = spec.empty
	var names: PackedStringArray = spec.names
	var per_row: bool = spec.animations == BitKilnOutput.Animations.PER_ROW
	var animations := {} # name -> the frames' regions
	for row in (grid.y if per_row else 1):
		var animation := StringName(names[row] if row < names.size() else ("row_%d" % row if per_row else "default"))
		if animations.has(animation):
			return "%s: two animations are named \"%s\"." % [path.get_file(), animation]
		var regions: Array[Rect2] = []
		var indices := range(row * grid.x, (row + 1) * grid.x) if per_row else range(grid.x * grid.y)
		for index: int in indices:
			if not spec.skip_empty or not index in empty:
				regions.append(Rect2(Vector2(Vector2i(index % grid.x, index / grid.x) * size), Vector2(size)))
		animations[animation] = regions
	if frames != null and _same_frames(frames, texture, animations, spec):
		return "" if _is_current(path, [spec.texture]) else _save_resource(frames, path)
	if frames == null:
		frames = SpriteFrames.new()
	# Rebuilt in place, so scenes using it keep working.
	for animation in frames.get_animation_names():
		frames.remove_animation(animation)
	for animation: StringName in animations:
		frames.add_animation(animation)
		frames.set_animation_speed(animation, spec.fps)
		frames.set_animation_loop(animation, spec.loop)
		for region: Rect2 in animations[animation]:
			var atlas := AtlasTexture.new()
			atlas.atlas = texture
			atlas.region = region
			frames.add_frame(animation, atlas)
	return _save_resource(frames, path)


## Whether the file at [param path] is there and names [param textures] by where they are now.
## (A deleted file's resource can live on in an open scene, and a moved texture's old path
## in the file only works while its UID is known.)
static func _is_current(path: String, textures: Array) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var used := {}
	for dependency in ResourceLoader.get_dependencies(path):
		used[dependency.get_slice("::", dependency.get_slice_count("::") - 1)] = true
	return used.has_all(textures)


static func _save_resource(resource: Resource, path: String) -> String:
	var error := ResourceSaver.save(resource, path)
	if error != OK:
		return "Couldn't save %s: %s." % [path, error_string(error)]
	EditorInterface.get_resource_filesystem().update_file(path)
	return ""


## Whether [param frames] already holds [param animations] (name -> regions of
## [param texture]). Saving it again would only change its sub-resources' random ids.
static func _same_frames(frames: SpriteFrames, texture: Texture2D, animations: Dictionary, spec: Dictionary) -> bool:
	if frames.get_animation_names().size() != animations.size():
		return false
	for animation: StringName in animations:
		var regions: Array[Rect2] = animations[animation]
		if not frames.has_animation(animation) or frames.get_frame_count(animation) != regions.size() \
				or not is_equal_approx(frames.get_animation_speed(animation), spec.fps) or frames.get_animation_loop(animation) != spec.loop:
			return false
		for i in regions.size():
			var atlas := frames.get_frame_texture(animation, i) as AtlasTexture
			if atlas == null or atlas.atlas != texture or atlas.region != regions[i] or frames.get_frame_duration(animation, i) != 1.0:
				return false
	return true


## Marks a [TileSet] whose terrain BitKiln made, to tell it from one added by hand.
const OWN_TERRAIN := &"bitkiln_terrain"
const _PEERING := {
	1: TileSet.CELL_NEIGHBOR_TOP_SIDE, 2: TileSet.CELL_NEIGHBOR_TOP_RIGHT_CORNER,
	4: TileSet.CELL_NEIGHBOR_RIGHT_SIDE, 8: TileSet.CELL_NEIGHBOR_BOTTOM_RIGHT_CORNER,
	16: TileSet.CELL_NEIGHBOR_BOTTOM_SIDE, 32: TileSet.CELL_NEIGHBOR_BOTTOM_LEFT_CORNER,
	64: TileSet.CELL_NEIGHBOR_LEFT_SIDE, 128: TileSet.CELL_NEIGHBOR_TOP_LEFT_CORNER,
}


func _save_tile_set(spec: Dictionary) -> String:
	var path: String = spec.path
	var texture := ResourceLoader.load(spec.texture) as Texture2D
	if texture == null:
		return "%s: the color PNG isn't imported yet; bake again." % path.get_file()
	var size: Vector2i = spec.frame_size
	var grid: Vector2i = spec.frames
	var masks: PackedInt32Array = spec.masks
	# Rebuilt in place (one atlas source, one terrain set), so TileMaps using it keep working.
	var tile_set := ResourceLoader.load(path) as TileSet if ResourceLoader.exists(path) else null
	var own := tile_set != null and tile_set.has_meta(OWN_TERRAIN)
	if own and masks.is_empty():
		# The Autotile is gone, and so is its terrain; the tiles may well be the same.
		tile_set.remove_terrain_set(0)
		tile_set.remove_meta(OWN_TERRAIN)
	if tile_set != null and _same_tiles(tile_set, texture, spec):
		if not masks.is_empty():
			tile_set.set_meta(OWN_TERRAIN, true) # not there yet when an older version baked it
		return "" if own == not masks.is_empty() and _is_current(path, [spec.texture]) else _save_resource(tile_set, path)
	if tile_set == null:
		tile_set = TileSet.new()
	tile_set.tile_size = size
	while tile_set.get_source_count() > 0:
		tile_set.remove_source(tile_set.get_source_id(0))
	while tile_set.get_terrain_sets_count() > 0:
		tile_set.remove_terrain_set(0)
	var terrain := not masks.is_empty()
	tile_set.remove_meta(OWN_TERRAIN)
	if terrain:
		tile_set.set_meta(OWN_TERRAIN, true)
		tile_set.add_terrain_set()
		tile_set.set_terrain_set_mode(0, TileSet.TERRAIN_MODE_MATCH_CORNERS_AND_SIDES)
		tile_set.add_terrain(0)
		tile_set.set_terrain_name(0, 0, spec.terrain_name)
		tile_set.set_terrain_color(0, 0, spec.terrain_color)
	var source := TileSetAtlasSource.new()
	source.texture = texture
	source.texture_region_size = size
	tile_set.add_source(source, 0)
	for index in grid.x * grid.y:
		if not _has_tile(index, spec):
			continue
		var coords := Vector2i(index % grid.x, index / grid.x)
		source.create_tile(coords)
		if terrain:
			var data := source.get_tile_data(coords, 0)
			data.terrain_set = 0
			data.terrain = 0
			for bit: int in _PEERING:
				if masks[index] & bit:
					data.set_terrain_peering_bit(_PEERING[bit], 0)
	return _save_resource(tile_set, path)


## Whether cell [param index] of a Tile Set output gets a tile.
static func _has_tile(index: int, spec: Dictionary) -> bool:
	var masks: PackedInt32Array = spec.masks
	return not index in spec.empty and (masks.is_empty() or (index < masks.size() and masks[index] >= 0))


## Whether [param tile_set] already has the tiles and terrain of [param spec]. Then it's left
## alone: rebuilding it would drop what was added to it by hand (collisions, custom data).
static func _same_tiles(tile_set: TileSet, texture: Texture2D, spec: Dictionary) -> bool:
	var masks: PackedInt32Array = spec.masks
	var terrain := not masks.is_empty()
	var source := tile_set.get_source(0) as TileSetAtlasSource if tile_set.has_source(0) else null
	if source == null or tile_set.get_source_count() != 1 or tile_set.tile_size != spec.frame_size \
			or source.texture != texture or source.texture_region_size != spec.frame_size \
			or (terrain and tile_set.get_terrain_sets_count() < 1):
		return false
	if terrain and (tile_set.get_terrain_set_mode(0) != TileSet.TERRAIN_MODE_MATCH_CORNERS_AND_SIDES
			or tile_set.get_terrains_count(0) != 1 or tile_set.get_terrain_name(0, 0) != spec.terrain_name
			or not tile_set.get_terrain_color(0, 0).is_equal_approx(spec.terrain_color)):
		return false
	var grid: Vector2i = spec.frames
	var count := 0
	for index in grid.x * grid.y:
		if not _has_tile(index, spec):
			continue
		count += 1
		var coords := Vector2i(index % grid.x, index / grid.x)
		if not source.has_tile(coords):
			return false
		if not terrain:
			continue
		var data := source.get_tile_data(coords, 0)
		if data.terrain_set != 0 or data.terrain != 0:
			return false
		for bit: int in _PEERING:
			if (data.get_terrain_peering_bit(_PEERING[bit]) == 0) != (masks[index] & bit != 0):
				return false
	return source.get_tiles_count() == count


## Moves a file and its [code].import[/code] (which keeps its UID) to [param to], and
## removes folders left empty. True when it moved.
static func move_file(from: String, to: String) -> bool:
	var dir := to.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	if DirAccess.rename_absolute(from, to) != OK:
		return false
	if FileAccess.file_exists(from + ".import"):
		DirAccess.rename_absolute(from + ".import", to + ".import")
	var old_dir := from.get_base_dir()
	while old_dir != "res://" and old_dir.begins_with("res://") and _is_empty_dir(old_dir):
		DirAccess.remove_absolute(old_dir)
		old_dir = old_dir.get_base_dir()
	return true


static func _is_empty_dir(path: String) -> bool:
	var dir := DirAccess.open(path)
	if dir == null:
		return false
	dir.include_hidden = true
	return dir.get_files().is_empty() and dir.get_directories().is_empty()


func _set_import_params(files: PackedStringArray, params: Dictionary) -> void:
	for file in files:
		var import := ConfigFile.new()
		if import.load(file + ".import") != OK:
			continue
		for key: String in params:
			import.set_value("params", key, params[key])
		import.save(file + ".import")
	EditorInterface.get_resource_filesystem().reimport_files(files)


func _collect(dir: EditorFileSystemDirectory, found: PackedStringArray) -> void:
	if dir == null:
		return
	for i in dir.get_file_count():
		if dir.get_file_type(i) == &"Resource" and _is_recipe_file(dir.get_file_path(i)):
			found.append(dir.get_file_path(i))
	for i in dir.get_subdir_count():
		_collect(dir.get_subdir(i), found)


## Whether a resource file holds a recipe. Text resources name their script class in the
## first line, so only that is read (cached until the file changes); binary ones are loaded.
func _is_recipe_file(path: String) -> bool:
	var modified := FileAccess.get_modified_time(path)
	var cached: Array = _recipe_files.get(path, [])
	if not cached.is_empty() and cached[0] == modified:
		return cached[1]
	var is_recipe := false
	if path.get_extension() == "tres":
		var file := FileAccess.open(path, FileAccess.READ)
		if file != null:
			is_recipe = 'script_class="%s"' % RECIPE_CLASS in file.get_line()
	elif path.get_extension() == "res":
		is_recipe = ResourceLoader.load(path) is BitKilnRecipe
	_recipe_files[path] = [modified, is_recipe]
	return is_recipe


static func _file_list(files: PackedStringArray) -> String:
	var names := PackedStringArray()
	for file in files.slice(0, 3):
		names.append(file.get_file())
	return ", ".join(names) + (" and %d more" % (files.size() - 3) if files.size() > 3 else "")


static func _cache_path() -> String:
	return EditorInterface.get_editor_paths().get_project_settings_dir().path_join(CACHE_FILE)
