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
