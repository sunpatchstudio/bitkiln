@tool
extends "res://tests/kiln_editor_test.gd"
## What the README says baking does in the editor: imports, resources, statuses, moved files,
## auto bake, import checks, and the plugin switching off and on.

const K := BitKilnOutput.Kind


static func recipe(sources: Array, ops: Array, outputs: Array, frames := Vector2i.ONE) -> BitKilnRecipe:
	var r := BitKilnRecipe.new()
	r.sources.assign(sources)
	r.ops.assign(ops)
	r.outputs.assign(outputs)
	r.frames = frames
	return r


func run() -> void:
	var library = kiln()._library
	var hero := await import_png("res://art/hero.png", solid(8, 4, Color.RED))
	var r := add_recipe(recipe([hero], [BitKilnNormalMap.new()], [BitKilnOutput.create(K.COLOR), BitKilnOutput.create(K.NORMAL),
		BitKilnOutput.create(K.CANVAS_TEXTURE), BitKilnOutput.create(K.SPRITE_FRAMES), BitKilnOutput.create(K.TILE_SET)], Vector2i(2, 1)),
		"res://art/hero_kiln.tres")
	check(library.get_status(r) == library.Status.NEVER, "a new recipe isn't baked yet")
	var result: BitKilnBaker.Result = await library.bake(r)
	check(result.ok, "bakes: %s" % str(result.errors))
	check(library.get_status(r) == library.Status.BAKED, "a baked recipe is up to date")
	var base := "res://baked/art/hero/hero"
	var lit := load(base + "_lit.tres") as CanvasTexture
	check(lit != null and lit.diffuse_texture.resource_path == base + ".png" and lit.normal_texture.resource_path == base + "_n.png"
		and lit.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "a Canvas Texture pairs color and normal, nearest filter")
	var frames := load(base + "_frames.tres") as SpriteFrames
	check(frames != null and frames.get_frame_count(&"default") == 2 and frames.get_animation_speed(&"default") == 10.0, "Sprite Frames are cut from the grid")
	var tiles := load(base + "_tiles.tres") as TileSet
	check(tiles != null and tiles.tile_size == Vector2i(4, 4) and tiles.get_source(0).get_tiles_count() == 2, "a Tile Set has a tile per frame")

	# Statuses.
	r.ops.append(BitKilnPad.new())
	check(library.get_status(r) == library.Status.STALE, "changed ops make it stale")
	r.ops.pop_back()
	check(library.get_status(r) == library.Status.BAKED, "and undoing that makes it up to date again")

	# Changing where files go moves them, with their UIDs.
	var uid := ResourceLoader.get_resource_uid(base + ".png")
	ProjectSettings.set_setting(BitKilnOutput.SETTING_LAYOUT, BitKilnOutput.Layout.NEXT_TO_SOURCE)
	result = await library.bake(r)
	check(result.ok and not FileAccess.file_exists(base + ".png") and ResourceLoader.get_resource_uid("res://art/hero_baked.png") == uid,
		"a new layout moves files, keeping their UIDs")
	check(not DirAccess.dir_exists_absolute("res://baked/art/hero"), "folders left empty are removed")
	ProjectSettings.set_setting(BitKilnOutput.SETTING_LAYOUT, BitKilnOutput.DEFAULT_LAYOUT)

	# Auto bake, down a chain of recipes.
	var first := await import_png("res://chain/a.png", solid(4, 4, Color.RED))
	var a := add_recipe(recipe([first], [BitKilnPad.new()], [BitKilnOutput.create(K.COLOR, "res://chain/b.png")]), "res://chain/a_kiln.tres")
	await library.bake(a)
	var b := add_recipe(recipe([load("res://chain/b.png")], [BitKilnPad.new()], [BitKilnOutput.create(K.COLOR, "res://chain/c.png")]), "res://chain/b_kiln.tres")
	await library.bake(b)
	reimport("res://chain/a.png", solid(4, 4, Color.BLUE))
	check(await until(func() -> bool: return _pixel("res://chain/c.png", 2, 2).is_equal_approx(Color.BLUE), 200), "a changed source bakes its whole chain")
	b.auto_bake = false
	reimport("res://chain/a.png", solid(4, 4, Color.GREEN))
	await wait(60)
	check(_pixel("res://chain/b.png", 2, 2).is_equal_approx(Color.GREEN) and _pixel("res://chain/c.png", 2, 2).is_equal_approx(Color.BLUE), "Auto Bake off is left alone")

	# Autotile terrains.
	var five := await import_png("res://art/tiles.png", solid(20, 4, Color.WHITE))
	var t := add_recipe(recipe([five], [BitKilnAutotile.new()], [BitKilnOutput.create(K.COLOR), BitKilnOutput.create(K.TILE_SET)], Vector2i(5, 1)), "res://art/tiles_kiln.tres")
	await library.bake(t)
	tiles = load("res://baked/art/tiles/tiles_tiles.tres")
	check(tiles.get_terrain_sets_count() == 1 and tiles.get_source(0).get_tiles_count() == 47, "Autotile's Tile Set has its terrain and 47 tiles")
	check(tiles.get_source(0).get_tile_data(Vector2i(6, 5), 0).get_terrain_peering_bit(TileSet.CELL_NEIGHBOR_TOP_SIDE) == 0, "with peering bits set")

	# Import checks.
	var messages := ""
	for issue in library.get_import_issues(r):
		messages += issue.message
	check("Nearest" in messages, "warns about the default texture filter")
	ProjectSettings.set_setting("rendering/textures/canvas_textures/default_texture_filter", 0)
	check(library.get_import_issues(r).is_empty(), "and only while it's wrong")

	# Off and on again, without leaving anything behind.
	var nodes := 0.0
	for i in 3:
		EditorInterface.set_plugin_enabled(PLUGIN, false)
		await wait(10)
		check(kiln() == null, "the plugin switches off")
		EditorInterface.set_plugin_enabled(PLUGIN, true)
		await wait(10)
		if i == 0:
			nodes = _nodes()
	check(_nodes() == nodes, "switching the plugin off and on leaves no nodes behind")
	check(kiln()._library.get_status(t) == library.Status.BAKED, "and what was baked is remembered")


static func _nodes() -> float:
	return Performance.get_monitor(Performance.OBJECT_NODE_COUNT) + Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)


static func _pixel(path: String, x: int, y: int) -> Color:
	return BitKilnBaker.load_image_file(path).get_pixel(x, y)
