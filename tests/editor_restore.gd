@tool
extends "res://tests/editor_docs.gd"
## Recipes that lose a file, or an op's script, never write over their good files, and get
## everything back with it.
## Expects script errors: it breaks an op's script on purpose.

const OP := "@tool\nextends BitKilnOp\nfunc _apply(c: BitKilnContext) -> void:\n\tc.color.pixels.fill(BitKilnBuffer.from_color(Color.RED))\n"


static func put(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func rescan() -> void:
	filesystem().scan()
	await until(func() -> bool: return not filesystem().is_scanning())
	await wait(5)


## A copy of the recipe or op at [param from] with [param swaps] made in its text, as if the
## editor never loaded what it uses.
func copy_text(from: String, to: String, swaps: Dictionary) -> void:
	var text := RegEx.create_from_string(' uid="[^"]*"').sub(FileAccess.get_file_as_string(from), "", true)
	for old: String in swaps:
		text = text.replace(old, swaps[old])
	put(to, text)


func run() -> void:
	var library = kiln()._library
	var dock = kiln()._dock
	var art := await import_png("res://art/a.png", solid(4, 4, Color.WHITE))

	# Unsaved edits survive the missing file's return.
	add_recipe(recipe([art], [BitKilnPad.new()], [BitKilnOutput.create(K.COLOR, "res://out/a.png")], Vector2i(2, 2)), "res://art/a_kiln.tres")
	copy_text("res://art/a_kiln.tres", "res://art/b_kiln.tres", {"art/a.png": "art/b.png", "out/a.png": "out/b.png"})
	solid(2, 2, Color.RED).save_png("res://out_b.png")
	DirAccess.make_dir_recursive_absolute("res://out")
	DirAccess.rename_absolute("res://out_b.png", "res://out/b.png")
	library.add_recipe_path("res://art/b_kiln.tres")
	var b: BitKilnRecipe = library.load_recipe("res://art/b_kiln.tres")
	dock._show_recipe(b)
	b.ops.append(BitKilnOutline.new())
	b.frames = Vector2i(4, 1)
	var b_art := await import_png("res://art/b.png", solid(4, 4, Color.BLUE))
	dock.refresh_list()
	check(b.ops.size() == 2 and b.frames == Vector2i(4, 1), "unsaved edits stay when a missing file comes back")
	var result: BitKilnBaker.Result = await library.bake(b)
	check(not result.ok and _pixel("res://out/b.png", 0, 0).is_equal_approx(Color.RED), "and it isn't baked without its source")
	b.sources.assign([b_art])
	ResourceSaver.save(b, "res://art/b_kiln.tres")
	result = await library.bake(b)
	check(result.ok and b.ops.size() == 2 and library.get_status(b) == library.Status.BAKED, "setting the source again and saving bakes it: %s" % str(result.errors))

	# A palette used by an op in its own file.
	var two := solid(1, 2, Color.WHITE)
	two.set_pixel(0, 1, Color.RED)
	var swap := BitKilnPaletteSwap.new()
	swap.palettes.assign([await import_png("res://art/pal.png", two)])
	ResourceSaver.save(swap, "res://art/swap.tres")
	swap.take_over_path("res://art/swap.tres")
	await library.bake(add_recipe(recipe([art], [swap], [BitKilnOutput.create(K.COLOR, "res://out/c.png")]), "res://art/c_kiln.tres"))
	copy_text("res://art/swap.tres", "res://art/swap2.tres", {"art/pal.png": "art/pal2.png"})
	copy_text("res://art/c_kiln.tres", "res://art/d_kiln.tres", {"art/swap.tres": "art/swap2.tres"})
	library.add_recipe_path("res://art/d_kiln.tres")
	dock._show_recipe(library.load_recipe("res://art/d_kiln.tres"))
	await library.bake(library.load_recipe("res://art/d_kiln.tres"))
	await import_png("res://art/pal2.png", two)
	result = await library.bake(library.load_recipe("res://art/d_kiln.tres"))
	check(result.ok and _pixel("res://out/c.png", 0, 0).is_equal_approx(Color.RED), "a saved op gets its palette back too")

	# An op whose script breaks while the editor is open.
	put("res://art/op.gd", OP)
	await rescan()
	var r := add_recipe(recipe([art], [(load("res://art/op.gd") as Script).new()], [BitKilnOutput.create(K.COLOR, "res://out/e.png")]), "res://art/e_kiln.tres")
	await library.bake(r)
	check(_pixel("res://out/e.png", 0, 0).is_equal_approx(Color.RED), "a custom op bakes")
	var script := load("res://art/op.gd") as GDScript
	put("res://art/op.gd", OP.replace("Color.RED))", "Color.RED)"))
	script.source_code = FileAccess.get_file_as_string("res://art/op.gd")
	script.reload(true)
	result = await library.bake(r)
	check(not result.ok and _pixel("res://out/e.png", 0, 0).is_equal_approx(Color.RED), "a broken op script stops the bake")

	# Images imported as something other than a texture.
	for importer: String in ["keep", "skip", "image"]:
		solid(4, 4, Color.GREEN).save_png("res://art/%s.png" % importer)
		put("res://art/%s.png.import" % importer, '[remap]\n\nimporter="%s"\n' % importer)
		solid(4, 4, Color.GREEN).save_png("res://out/%s.png" % importer)
		copy_text("res://art/a_kiln.tres", "res://art/%s_kiln.tres" % importer, {"art/a.png": "art/%s.png" % importer, "out/a.png": "out/%s.png" % importer})
	await rescan()
	for importer: String in ["keep", "skip", "image"]:
		result = await library.bake(library.load_recipe("res://art/%s_kiln.tres" % importer))
		check(not result.ok and _pixel("res://out/%s.png" % importer, 0, 0).is_equal_approx(Color.GREEN), "a source imported as %s doesn't bake a blank" % importer)

	# Saved while its source was missing: the file lost it too.
	r = add_recipe(recipe([art], [], [BitKilnOutput.create(K.COLOR, "res://out/f.png")]), "res://art/f_kiln.tres")
	await library.bake(r)
	r.sources.clear()
	ResourceSaver.save(r, "res://art/f_kiln.tres")
	result = await library.bake(r)
	check(not result.ok and _pixel("res://out/f.png", 0, 0).is_equal_approx(Color.WHITE), "a recipe that lost its source doesn't replace what it baked with a blank canvas")
	DirAccess.remove_absolute("res://out/f.png")
	r.ops.assign([BitKilnShape.new()])
	check((await library.bake(r)).ok, "but can become a canvas once those files are deleted")

	# A pointer replaced by the real image.
	put("res://art/lfs.png", "version https://git-lfs.github.com/spec/v1")
	await rescan()
	copy_text("res://art/a_kiln.tres", "res://art/lfs_kiln.tres", {"art/a.png": "art/lfs.png", "out/a.png": "out/lfs.png"})
	library.add_recipe_path("res://art/lfs_kiln.tres")
	check(not (await library.bake(library.load_recipe("res://art/lfs_kiln.tres"))).ok, "a pointer isn't an image")
	solid(4, 4, Color.BLUE).save_png("res://art/lfs.png")
	result = await library.bake(library.load_recipe("res://art/lfs_kiln.tres"))
	check(result.ok and _pixel("res://out/lfs.png", 1, 1).is_equal_approx(Color.BLUE), "the real image bakes: %s" % str(result.errors))

	# Edits, and a lost file that isn't a texture.
	var dark := Gradient.new()
	dark.set_color(0, Color.RED)
	dark.set_color(1, Color.RED)
	ResourceSaver.save(dark, "res://art/map.tres")
	dark.take_over_path("res://art/map.tres")
	var map := BitKilnGradientMap.new()
	map.gradient = dark
	await library.bake(add_recipe(recipe([art], [map], [BitKilnOutput.create(K.COLOR, "res://out/g.png")]), "res://art/g_kiln.tres"))
	copy_text("res://art/g_kiln.tres", "res://art/g2_kiln.tres", {"art/map.tres": "art/map2.tres"})
	library.add_recipe_path("res://art/g2_kiln.tres")
	var g: BitKilnRecipe = library.load_recipe("res://art/g2_kiln.tres")
	(g.ops[0] as BitKilnGradientMap).normalize = false
	DirAccess.copy_absolute("res://art/map.tres", "res://art/map2.tres")
	result = await library.bake(g)
	check(not result.ok and _pixel("res://out/g.png", 0, 0).is_equal_approx(Color.RED), "a lost gradient under unsaved edits stops the bake")

	# A texture written again while another file is missing isn't an edit (a branch switch does it).
	var b2 := await import_png("res://art/w2.png", solid(4, 4, Color.WHITE))
	add_recipe(recipe([art, b2], [swap], [BitKilnOutput.create(K.COLOR, "{dir}/alt/{name}.png")]), "res://art/w_kiln.tres")
	copy_text("res://art/w_kiln.tres", "res://art/w3_kiln.tres", {"art/w2.png": "art/w3.png"})
	library.add_recipe_path("res://art/w3_kiln.tres")
	var w: BitKilnRecipe = library.load_recipe("res://art/w3_kiln.tres")
	await get_tree().create_timer(1.1).timeout
	reimport("res://art/pal.png", two)
	await import_png("res://art/w3.png", solid(4, 4, Color.WHITE))
	result = await library.bake(w)
	check(result.ok, "touched files aren't unsaved changes: %s" % str(result.errors))

	# Looking at the list stays quick while an edited recipe waits to be saved.
	var started := Time.get_ticks_usec()
	for i in 50:
		library.get_status(g)
	check(Time.get_ticks_usec() - started < 250000, "checking 50 times takes %d ms" % ((Time.get_ticks_usec() - started) / 1000))

	# Other image types.
	solid(4, 4, Color.GREEN).save_png("res://art/bits.png")
	put("res://art/bits.png.import", '[remap]\n\nimporter="bitmap"\ntype="BitMap"\n')
	await rescan()
	copy_text("res://art/a_kiln.tres", "res://art/bits_kiln.tres", {"art/a.png": "art/bits.png", "out/a.png": "out/bits.png"})
	result = await library.bake(library.load_recipe("res://art/bits_kiln.tres"))
	check(not result.ok, "a source imported as a BitMap doesn't bake")
