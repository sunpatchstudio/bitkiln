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
