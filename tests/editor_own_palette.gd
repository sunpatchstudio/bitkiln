@tool
extends "res://tests/editor_docs.gd"
## A recipe can make the palette it reads, make it again, and leaves one made by hand alone.


func run() -> void:
	var library = kiln()._library
	var hero := await import_png("res://art/h.png", solid(4, 4, Color.RED))
	var swap := BitKilnPaletteSwap.new()
	var own := BitKilnOutput.create(K.PALETTE, "{dir}/{name}_palette.png")
	own.skip_ops.assign([swap])
	var r := add_recipe(recipe([hero], [swap], [BitKilnOutput.create(K.COLOR, "res://out/{name}.png"), own]), "res://art/h_kiln.tres")
	await library.bake(r)
	swap.base_palette = load("res://art/h_palette.png")
	swap.palettes.assign([await import_png("res://art/blue.png", solid(1, 1, Color.BLUE))])
	ResourceSaver.save(r, "res://art/h_kiln.tres")
	check((await library.bake(r)).ok and _pixel("res://out/h.png", 0, 0).is_equal_approx(Color.BLUE), "a recipe swaps from the palette it makes")

	DirAccess.remove_absolute("res://art/h_palette.png")
	DirAccess.remove_absolute("res://art/h_palette.png.import")
	filesystem().scan()
	await until(func() -> bool: return not filesystem().is_scanning())
	var result: BitKilnBaker.Result = await library.bake(r)
	check(result.ok and FileAccess.file_exists("res://art/h_palette.png") and _pixel("res://out/h.png", 0, 0).is_equal_approx(Color.BLUE),
		"a deleted one is made again: %s" % str(result.errors))

	# New art makes a new palette; one changed by hand stays.
	r.auto_bake = false
	reimport("res://art/h.png", solid(4, 4, Color.GREEN))
	result = await library.bake(r)
	check(result.ok and _pixel("res://art/h_palette.png", 0, 0).is_equal_approx(Color.GREEN), "new colors reach it: %s" % str(result.errors))
	for enabled: bool in [true, false]:
		swap.enabled = enabled
		reimport("res://art/h_palette.png", solid(1, 1, Color.PURPLE))
		result = await library.bake(r)
		check(not result.ok and _pixel("res://art/h_palette.png", 0, 0).is_equal_approx(Color.PURPLE), "one changed by hand is kept, the op %s" % ("on" if enabled else "off"))

	# Source and palette both gone when the recipe was opened, then the source comes back.
	swap.enabled = true
	reimport("res://art/h.png", solid(4, 4, Color.RED))
	solid(4, 4, Color.BLUE).save_png("res://out/k.png")
	var text := RegEx.create_from_string(' uid="[^"]*"').sub(FileAccess.get_file_as_string("res://art/h_kiln.tres"), "", true)
	var file := FileAccess.open("res://art/k_kiln.tres", FileAccess.WRITE)
	file.store_string(text.replace("art/h.png", "art/k.png").replace("art/h_palette.png", "art/k_palette.png"))
	file.close()
	library.add_recipe_path("res://art/k_kiln.tres")
	var k: BitKilnRecipe = library.load_recipe("res://art/k_kiln.tres")
	await import_png("res://art/k.png", solid(4, 4, Color.RED))
	result = await library.bake(k)
	check(result.ok and _pixel("res://art/k_palette.png", 0, 0).is_equal_approx(Color.RED) and _pixel("res://out/k.png", 0, 0).is_equal_approx(Color.BLUE),
		"the palette is made from the source, not from a blank canvas: %s" % str(result.errors))
	check("k_palette.png" in "".join(result.warnings), "and the log says it was made")

	# A renamed recipe has no records, and still knows its palette.
	DirAccess.rename_absolute("res://art/k_kiln.tres", "res://art/k2_kiln.tres")
	library.add_recipe_path("res://art/k2_kiln.tres")
	reimport("res://art/k.png", solid(4, 4, Color.YELLOW))
	result = await library.bake(library.load_recipe("res://art/k2_kiln.tres"))
	check(result.ok and _pixel("res://art/k_palette.png", 0, 0).is_equal_approx(Color.YELLOW), "a renamed recipe makes its palette again: %s" % str(result.errors))

	# Making one palette again leaves the one next to it alone.
	var twin := await import_png("res://art/m.png", solid(4, 4, Color.RED))
	var other := await import_png("res://art/n.png", solid(4, 4, Color.GREEN))
	var maker := BitKilnOutput.create(K.PALETTE, "{dir}/{name}_palette.png")
	r = add_recipe(recipe([twin, other], [], [maker]), "res://art/mn_kiln.tres")
	r.auto_bake = false
	await library.bake(r)
	for name: String in ["m", "n"]:
		var op := BitKilnQuantize.new()
		op.palette = load("res://art/%s_palette.png" % name)
		r.ops.append(op)
	maker.skip_ops.assign(r.ops)
	ResourceSaver.save(r, "res://art/mn_kiln.tres")
	reimport("res://art/n_palette.png", solid(1, 1, Color.PURPLE))
	DirAccess.remove_absolute("res://art/m_palette.png")
	DirAccess.remove_absolute("res://art/m_palette.png.import")
	filesystem().scan()
	await until(func() -> bool: return not filesystem().is_scanning())
	result = await library.bake(r)
	check(FileAccess.file_exists("res://art/m_palette.png") and _pixel("res://art/n_palette.png", 0, 0).is_equal_approx(Color.PURPLE),
		"making one palette again keeps another changed by hand")

	# The build script goes by the editor's records when there are any.
	OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://addons/bitkiln/tools/bake_all.gd"])
	check(_pixel("res://art/n_palette.png", 0, 0).is_equal_approx(Color.PURPLE), "bake_all keeps it too")
