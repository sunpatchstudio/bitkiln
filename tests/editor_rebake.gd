@tool
extends "res://tests/editor_docs.gd"
## Baking again without a change leaves every file as it was.


func run() -> void:
	var library = kiln()._library
	var five := await import_png("res://art/tiles.png", solid(20, 4, Color.RED))
	var r := add_recipe(recipe([five], [BitKilnAutotile.new()], [BitKilnOutput.create(K.COLOR), BitKilnOutput.create(K.SPRITE_FRAMES),
		BitKilnOutput.create(K.TILE_SET)], Vector2i(5, 1)), "res://art/tiles_kiln.tres")
	var result: BitKilnBaker.Result = await library.bake(r)
	var sums := {}
	for path in result.files:
		sums[path] = FileAccess.get_md5(path)
	await library.bake(r)
	for path: String in sums:
		check(FileAccess.get_md5(path) == sums[path], "%s is untouched" % path.get_file())

	# What a TileSet or SpriteFrames got by hand survives new pixels, as long as the tiles stay the same.
	var path := "res://baked/art/tiles/tiles_tiles.tres"
	var tiles := load(path) as TileSet
	tiles.add_physics_layer()
	tiles.get_source(0).get_tile_data(Vector2i(1, 0), 0).add_collision_polygon(0)
	ResourceSaver.save(tiles, path)
	reimport("res://art/tiles.png", solid(20, 4, Color.BLUE))
	await wait(40)
	check(_pixel("res://baked/art/tiles/tiles.png", 0, 0).is_equal_approx(Color.BLUE), "new pixels are baked")
	tiles = load(path)
	check(tiles.get_source(0).get_tile_data(Vector2i(1, 0), 0).get_collision_polygons_count(0) == 1, "and the tiles keep their collision shapes")

	# Changes still get through.
	r.outputs[1].fps = 5.0
	r.outputs[2].terrain_name = "grass"
	await library.bake(r)
	check((load("res://baked/art/tiles/tiles_frames.tres") as SpriteFrames).get_animation_speed(&"default") == 5.0, "a new speed is written")
	check((load(path) as TileSet).get_terrain_name(0, 0) == "grass", "a new terrain name is written")
	r.outputs[1].skip_empty = false
	await library.bake(r)
	check((load("res://baked/art/tiles/tiles_frames.tres") as SpriteFrames).get_frame_count(&"default") == 48, "a new frame count is written")

	# Two animations can't share a name.
	r = add_recipe(recipe([five], [], [BitKilnOutput.create(K.COLOR, "res://names/{name}.png"), BitKilnOutput.create(K.SPRITE_FRAMES, "res://names/{name}.tres")],
		Vector2i(5, 2)), "res://art/names_kiln.tres")
	r.outputs[1].animations = BitKilnOutput.Animations.PER_ROW
	r.outputs[1].animation_names = ["walk", "walk"]
	result = await library.bake(r)
	check(not result.ok, "two rows with one name are an error, not one long animation")

	# Deleted files come back, even while something still holds the resource.
	r = load("res://art/tiles_kiln.tres")
	await library.bake(r)
	var held := [load(path), load("res://baked/art/tiles/tiles_frames.tres")]
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute("res://baked/art/tiles/tiles_frames.tres")
	await library.bake(r)
	check(FileAccess.file_exists(path) and FileAccess.file_exists("res://baked/art/tiles/tiles_frames.tres") and held.size() == 2,
		"deleted Tile Sets and Sprite Frames are written again")

	# After a move, the resources name the PNG's new path.
	ProjectSettings.set_setting(BitKilnOutput.SETTING_LAYOUT, BitKilnOutput.Layout.NEXT_TO_SOURCE)
	await library.bake(r)
	check("res://art/tiles_baked.png" in FileAccess.get_file_as_string("res://art/tiles_baked_frames.tres"), "moved Sprite Frames point at the moved PNG")
	ProjectSettings.set_setting(BitKilnOutput.SETTING_LAYOUT, BitKilnOutput.DEFAULT_LAYOUT)

	# A terrain made by hand on a plain Tile Set.
	r = add_recipe(recipe([five], [], [BitKilnOutput.create(K.COLOR, "res://plain/{name}.png"), BitKilnOutput.create(K.TILE_SET, "res://plain/{name}.tres")],
		Vector2i(5, 1)), "res://art/plain_kiln.tres")
	await library.bake(r)
	tiles = load("res://plain/tiles.tres")
	tiles.add_terrain_set()
	ResourceSaver.save(tiles, "res://plain/tiles.tres")
	await library.bake(r)
	check((load("res://plain/tiles.tres") as TileSet).get_terrain_sets_count() == 1, "a terrain added by hand stays")

	# The terrain of an Autotile goes when the Autotile does.
	r = add_recipe(recipe([five], [BitKilnAutotile.new()], [BitKilnOutput.create(K.COLOR, "res://plain/auto.png"), BitKilnOutput.create(K.TILE_SET, "res://plain/auto.tres")],
		Vector2i(5, 1)), "res://art/auto_kiln.tres")
	await library.bake(r)
	tiles = load("res://plain/auto.tres")
	tiles.remove_meta(&"bitkiln_terrain") # as baked by an older version
	ResourceSaver.save(tiles, "res://plain/auto.tres")
	await library.bake(r)
	tiles.add_physics_layer()
	tiles.get_source(0).get_tile_data(Vector2i(1, 0), 0).add_collision_polygon(0)
	ResourceSaver.save(tiles, "res://plain/auto.tres")
	r.sources.assign([await import_png("res://art/sheet.png", BitKilnBaker.load_image_file("res://plain/auto.png"))])
	r.ops.clear()
	r.frames = Vector2i(8, 6)
	await library.bake(r)
	check((load("res://plain/auto.tres") as TileSet).get_terrain_sets_count() == 0, "a removed Autotile takes its terrain along")
	check((load("res://plain/auto.tres") as TileSet).get_source(0).get_tile_data(Vector2i(1, 0), 0).get_collision_polygons_count(0) == 1, "and leaves the collision shapes")

	# A second terrain set, added by hand next to the Autotile's.
	r = add_recipe(recipe([five], [BitKilnAutotile.new()], [BitKilnOutput.create(K.COLOR, "res://plain/more.png"), BitKilnOutput.create(K.TILE_SET, "res://plain/more.tres")],
		Vector2i(5, 1)), "res://art/more_kiln.tres")
	await library.bake(r)
	var more := load("res://plain/more.tres") as TileSet
	more.add_terrain_set()
	ResourceSaver.save(more, "res://plain/more.tres")
	await library.bake(r)
	check((load("res://plain/more.tres") as TileSet).get_terrain_sets_count() == 2, "a terrain set added by hand stays next to the Autotile's")

	# Binary resources follow a moved PNG, and are left alone otherwise.
	r = add_recipe(recipe([five], [], [BitKilnOutput.create(K.COLOR, "res://bin/a.png"), BitKilnOutput.create(K.SPRITE_FRAMES, "res://bin/a.res")]), "res://art/bin_kiln.tres")
	await library.bake(r)
	var sum := FileAccess.get_md5("res://bin/a.res")
	await library.bake(r)
	check(FileAccess.get_md5("res://bin/a.res") == sum, "an unchanged .res is untouched")
	r.outputs[0].path = "res://bin/b.png"
	await library.bake(r)
	check("res://bin/b.png" in "".join(ResourceLoader.get_dependencies("res://bin/a.res")), "a .res points at the moved PNG")
