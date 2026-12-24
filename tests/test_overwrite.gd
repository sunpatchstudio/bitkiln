extends "res://tests/test_docs_recipes.gd"
## A recipe never writes over the art it's made from, or over itself.


func _init() -> void:
	# A palette swap's variant lands on another source of the same recipe.
	var hero := file_texture("res://art/hero.png", solid(4, 4, Color.WHITE))
	var hero_red := file_texture("res://art/hero_red.png", solid(4, 4, Color.GREEN))
	var swap := BitKilnPaletteSwap.new()
	swap.palettes.assign([file_texture("res://pal/red.png", _two_rows(Color.WHITE, Color.RED)),
		file_texture("res://pal/blue.png", _two_rows(Color.WHITE, Color.BLUE))])
	var r := saved("res://art/set_kiln.tres", [hero, hero_red], [swap], [BitKilnOutput.create(K.COLOR, "{dir}/{name}{variant}.png")])
	var before := FileAccess.get_md5("res://art/hero_red.png")
	var result := r.bake()
	check(FileAccess.get_md5("res://art/hero_red.png") == before, "another source of the recipe isn't overwritten")
	check(not result.ok, "and the bake says why")
	check(FileAccess.file_exists("res://art/hero_blue.png"), "the outputs that are fine are still written")

	# The recipe's own file.
	var file := FileAccess.open("res://art/hero_kiln.tres", FileAccess.WRITE)
	file.store_string("the recipe")
	file.close()
	r = saved("res://art/hero_kiln.tres", [hero], [], [BitKilnOutput.create(K.COLOR), BitKilnOutput.create(K.SPRITE_FRAMES, "{dir}/{name}_kiln.tres")])
	result = r.bake()
	check(not result.ok and result.sprite_frames.is_empty(), "an output on the recipe's own file is an error")

	# macOS and Windows usually ignore case in file names.
	var big := file_texture("res://art/Big.png", solid(4, 4, Color.WHITE))
	r = saved("res://art/big_kiln.tres", [big], [BitKilnPad.new()], [BitKilnOutput.create(K.COLOR, "{dir}/big.png")])
	before = FileAccess.get_md5("res://art/Big.png")
	check(not r.bake().ok and FileAccess.get_md5("res://art/Big.png") == before, "nor a source whose name differs only in case")

	# A palette the recipe's own op reads.
	var palette := file_texture("res://art/hero_palette.png", _two_rows(Color.WHITE, Color.RED))
	swap = BitKilnPaletteSwap.new()
	swap.palettes.assign([palette])
	r = saved("res://art/pal_kiln.tres", [hero], [swap], [BitKilnOutput.create(K.PALETTE, "{dir}/{name}_palette.png")])
	before = FileAccess.get_md5("res://art/hero_palette.png")
	check(not r.bake().ok and FileAccess.get_md5("res://art/hero_palette.png") == before, "nor a palette its ops read")

	# A recipe can make its own base palette, with an output that leaves the swap out.
	var own := BitKilnOutput.create(K.PALETTE, "{dir}/{name}_palette.png")
	own.skip_ops.assign([swap])
	r.outputs.assign([own])
	check(r.bake().ok, "an output that doesn't use the op may write its palette")
	own.skip_ops.clear()
	swap.enabled = false
	check(r.bake().ok, "and so may any while the op is off")
	finish()
