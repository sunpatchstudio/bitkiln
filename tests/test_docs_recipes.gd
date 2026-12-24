extends "res://tests/kiln_test.gd"
## What the README says about recipes, outputs, layouts, variants and baking.

const K := BitKilnOutput.Kind


func _init() -> void:
	_paths()
	_bake()
	_skip_ops()
	_variants()
	_sources()
	_masks()
	_runtime()
	finish()


## A texture whose pixels come from the PNG at [param path], as an imported one's do.
static func file_texture(path: String, image: Image) -> Texture2D:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	image.save_png(path)
	var result := ImageTexture.create_from_image(image)
	result.take_over_path(path)
	return result


static func saved(path: String, sources: Array, ops: Array, outputs: Array) -> BitKilnRecipe:
	var r := recipe(null, ops)
	r.sources.assign(sources)
	r.outputs.assign(outputs)
	r.take_over_path(path)
	return r


func _paths() -> void:
	var color := BitKilnOutput.create(K.COLOR)
	var layouts := {
		BitKilnOutput.Layout.SEPARATE_FOLDER: "res://baked/art/hero/hero.png",
		BitKilnOutput.Layout.FOLDER_PER_SOURCE: "res://art/hero_baked/hero.png",
		BitKilnOutput.Layout.NEXT_TO_SOURCE: "res://art/hero_baked.png",
	}
	check(color.resolve("res://art/hero.png", "", "") == "res://baked/art/hero/hero.png", "the default layout is a separate folder")
	for layout: int in layouts:
		ProjectSettings.set_setting(BitKilnOutput.SETTING_LAYOUT, layout)
		check(color.resolve("res://art/hero.png", "", "") == layouts[layout], "layout %d" % layout)
	ProjectSettings.set_setting(BitKilnOutput.SETTING_LAYOUT, BitKilnOutput.DEFAULT_LAYOUT)
	color.path = "{dir}/{recipe}-{name}{variant}.png"
	check(color.resolve("res://art/hero.png", "res://r/set_kiln.tres", "red") == "res://art/set_kiln-hero_red.png", "path placeholders")
	color.path = "{dir}/alt/{name}.png"
	check(color.resolve("res://art/hero.png", "", "red") == "res://art/alt/hero_red.png", "variants get their name even without {variant}")
	var switched := BitKilnOutput.new()
	switched.kind = K.GIF
	check(switched.path == "{out}{variant}.gif", "changing the kind changes a default path")
	switched.path = "res://mine.gif"
	switched.kind = K.COLOR
	check(switched.path == "res://mine.gif", "changing the kind keeps a path of your own")
	var canvas := saved("res://fx/spark_kiln.tres", [], [], [])
	check(canvas.get_naming_path() == "res://fx/spark.tres", "without a source, files are named after the recipe minus _kiln")


func _bake() -> void:
	var hero := file_texture("res://one/hero.png", solid(4, 4, Color.RED))
	var r := saved("res://one/hero_kiln.tres", [hero], [BitKilnNormalMap.new()],
		[BitKilnOutput.create(K.COLOR), BitKilnOutput.create(K.NORMAL), BitKilnOutput.create(K.PALETTE), BitKilnOutput.create(K.GIF)])
	var result := r.bake()
	check(result.ok and result.written.size() == 4 and result.files.size() == 4, "writes a file per output: %s" % str(result.errors))
	check(result.files == BitKilnBaker.planned_files(r), "planned_files lists what bake writes")
	result = r.bake()
	check(result.ok and result.written.is_empty() and result.files.size() == 4, "files whose bytes didn't change aren't written again")
	r.outputs.assign([BitKilnOutput.create(K.COLOR, "{dir}/{name}.png")])
	var before := FileAccess.get_md5("res://one/hero.png")
	result = r.bake()
	check(not result.ok and FileAccess.get_md5("res://one/hero.png") == before, "never overwrites its source")
	r.outputs.assign([BitKilnOutput.create(K.COLOR), BitKilnOutput.create(K.COLOR)])
	check(not r.bake().ok, "two outputs writing one file is an error")
	r.outputs.assign([BitKilnOutput.create(K.NORMAL)])
	r.ops.clear()
	check(not r.bake().ok, "a Normal output needs a normal map")
	r.outputs.assign([BitKilnOutput.create(K.CANVAS_TEXTURE)])
	check(not r.bake().ok, "a Canvas Texture needs Color and Normal outputs")
	var unsaved := recipe(null, [BitKilnShape.new()])
	check(not unsaved.bake().ok, "a canvas recipe has to be saved before baking")
	# Import settings don't matter: the file's pixels win over the texture's.
	var stale := ImageTexture.create_from_image(solid(4, 4, Color.BLACK))
	stale.take_over_path("res://one/hero.png")
	check(near(px(BitKilnBaker.run(recipe_of(stale))[0], 0, 0), Color.RED), "sources are read from their files")
	# Darkest first, opaque.
	var strip := Image.create_empty(3, 1, false, Image.FORMAT_RGBA8)
	strip.set_pixel(0, 0, Color.WHITE)
	strip.set_pixel(1, 0, Color(0, 0, 0, 0.5))
	strip.set_pixel(2, 0, Color.RED)
	var palette := BitKilnBaker.palette_image(BitKilnBuffer.from_image(strip))
	check(palette.get_size() == Vector2i(3, 1) and near(palette.get_pixel(0, 0), Color.BLACK)
		and near(palette.get_pixel(1, 0), Color.RED) and near(palette.get_pixel(2, 0), Color.WHITE), "a Palette output is one row, darkest first")


static func recipe_of(texture_: Texture2D) -> BitKilnRecipe:
	var r := BitKilnRecipe.new()
	r.source = texture_
	return r


func _skip_ops() -> void:
	var pad := BitKilnPad.new()
	var plain := BitKilnOutput.create(K.COLOR, "{out}_plain.png")
	plain.skip_ops.assign([pad])
	var r := saved("res://skip/a_kiln.tres", [file_texture("res://skip/a.png", solid(4, 4, Color.RED))], [pad],
		[BitKilnOutput.create(K.COLOR), plain])
	check(r.bake().ok, "bakes with ops left out")
	var normal := BitKilnBaker.load_image_file("res://baked/skip/a/a.png")
	var without := BitKilnBaker.load_image_file("res://baked/skip/a/a_plain.png")
	check(normal.get_size() == Vector2i(6, 6) and without.get_size() == Vector2i(4, 4), "an output leaves out its unchecked ops")
	pad.enabled = false
	check(BitKilnBaker.run(r)[0].width == 4, "a disabled op is skipped")


func _variants() -> void:
	var red := file_texture("res://pal/red.png", _two_rows(Color.WHITE, Color.RED))
	var blue := file_texture("res://pal/blue.png", _two_rows(Color.WHITE, Color.BLUE))
	var swap := BitKilnPaletteSwap.new()
	swap.palettes.assign([red])
	check(BitKilnBaker.run(recipe(solid(2, 2, Color.WHITE), [swap]))[0].variant == "", "one palette keeps the plain name")
	swap.palettes.assign([red, blue])
	swap.keep_original = true
	var contexts := BitKilnBaker.run(recipe(solid(2, 2, Color.WHITE), [swap, BitKilnPad.new()]))
	check(contexts.size() == 3 and contexts[0].variant == "original" and contexts[1].variant == "red" and contexts[2].variant == "blue",
		"a variant per palette, named after its file")
	check(near(px(contexts[1], 1, 1), Color.RED) and near(px(contexts[2], 1, 1), Color.BLUE) and contexts[2].width == 4, "ops after the swap run on every variant")
	swap.keep_original = false
	swap.palettes.assign([texture(solid(1, 1, Color.GREEN))])
	swap.base_palette = texture(solid(1, 1, Color.WHITE))
	check(near(px(BitKilnBaker.run(recipe(solid(2, 2, Color.WHITE), [swap]))[0], 0, 0), Color.GREEN), "a one-row palette replaces the base palette's colors")


static func _two_rows(find: Color, replace: Color) -> Image:
	var image := solid(1, 2, find)
	image.set_pixel(0, 1, replace)
	return image


func _sources() -> void:
	var a := file_texture("res://many/a.png", solid(4, 4, Color.RED))
	var b := file_texture("res://many/b.png", solid(6, 6, Color.BLUE))
	var r := saved("res://many/many_kiln.tres", [a, null, b], [], [BitKilnOutput.create(K.COLOR)])
	check(r.get_run_count() == 2 and r.get_source(1) == b, "empty source slots are skipped")
	check(r.bake().files == PackedStringArray(["res://baked/many/a/a.png", "res://baked/many/b/b.png"]), "every source gets its own files")
	# Recipes saved before `sources` existed.
	var file := FileAccess.open("res://many/old_kiln.tres", FileAccess.WRITE)
	file.store_string('[gd_resource type="Resource" script_class="BitKilnRecipe" format=3]\n\n'
		+ '[ext_resource type="Script" path="res://addons/bitkiln/core/bitkiln_recipe.gd" id="1"]\n\n'
		+ '[sub_resource type="ImageTexture" id="2"]\n\n[resource]\nscript = ExtResource("1")\nsource = SubResource("2")\n')
	file.close()
	check((load("res://many/old_kiln.tres") as BitKilnRecipe).sources.size() == 1, "a recipe with the old single source loads")
	# Leftover pixels.
	var context := BitKilnBaker.run(recipe(solid(9, 4, Color.RED), [], Vector2i(2, 1)))[0]
	check(context.width == 8 and context.warnings.size() == 1, "pixels past the frame grid are cut off, with a warning")


func _masks() -> void:
	var mask := solid(4, 4, Color.BLACK)
	mask.set_pixel(1, 1, Color.WHITE)
	var adjust := BitKilnAdjust.new()
	adjust.value = -1.0
	adjust.mask = texture(mask)
	var context := BitKilnBaker.run(recipe(solid(4, 4, Color.RED), [adjust]))[0]
	check(near(px(context, 1, 1), Color.BLACK) and near(px(context, 0, 0), Color.RED), "a mask limits an op to its white pixels")
	context = BitKilnBaker.run(recipe(solid(4, 4, Color.RED), [BitKilnPad.new(), adjust]))[0]
	check(near(px(context, 2, 2), Color.BLACK) and near(px(context, 1, 1), Color.RED), "masks follow padding")
	var scale := BitKilnScale.new()
	context = BitKilnBaker.run(recipe(solid(4, 4, Color.RED), [scale, adjust]))[0]
	check(near(px(context, 2, 2), Color.BLACK) and near(px(context, 3, 3), Color.BLACK) and near(px(context, 4, 4), Color.RED), "masks follow scaling")
	context = BitKilnBaker.run(recipe(solid(8, 4, Color.RED), [adjust], Vector2i(2, 1)))[0]
	check(near(px(context, 1, 1), Color.BLACK) and near(px(context, 5, 1), Color.BLACK), "a frame-sized mask is used on every frame")
	adjust.mask_invert = true
	context = BitKilnBaker.run(recipe(solid(4, 4, Color.RED), [adjust]))[0]
	check(near(px(context, 1, 1), Color.RED) and near(px(context, 0, 0), Color.BLACK), "Mask Invert works outside it")
	adjust.mask_invert = false
	adjust.mask_by_color = true
	adjust.mask_color = Color.GREEN
	mask.set_pixel(3, 3, Color.GREEN)
	adjust.mask = texture(mask)
	context = BitKilnBaker.run(recipe(solid(4, 4, Color.RED), [adjust]))[0]
	check(near(px(context, 3, 3), Color.BLACK) and near(px(context, 1, 1), Color.RED), "Mask By Color picks one region")
	var pad := BitKilnPad.new()
	pad.mask = adjust.mask
	context = BitKilnBaker.run(recipe(solid(4, 4, Color.RED), [pad]))[0]
	check(context.width == 6 and context.warnings.size() == 1, "ops that change the size can't be masked, and say so")


## Running a recipe only computes, with the game paused or not, and changes none of its resources.
func _runtime() -> void:
	paused = true
	var particles := BitKilnParticles.new()
	var noise := BitKilnNoise.new()
	noise.noise = FastNoiseLite.new()
	var r := recipe(solid(8, 8, Color.RED), [noise, particles, BitKilnAnimate.new()])
	var before := BitKilnBaker.edit_signature(r)
	var objects := Performance.get_monitor(Performance.OBJECT_COUNT)
	var first := BitKilnBaker.run(r)[0].color.pixels
	for i in 5:
		check(BitKilnBaker.run(r)[0].color.pixels == first, "the same recipe gives the same pixels")
	check(BitKilnBaker.edit_signature(r) == before, "running a recipe doesn't change it")
	check(Performance.get_monitor(Performance.OBJECT_COUNT) <= objects, "running a recipe leaves no objects behind")
	paused = false
	check(BitKilnBaker.run(r, 0)[0].width == 8, "op_count 0 gives the source")
	var material := BitKilnMaterial.new()
	material.material = CanvasItemMaterial.new()
	var context := BitKilnBaker.run(recipe(solid(2, 2, Color.RED), [material]))[0]
	check(context.warnings.size() == 1 and near(px(context, 0, 0), Color.RED), "headless, Bake Material warns and leaves the image alone")
