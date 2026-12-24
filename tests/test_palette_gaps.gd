extends "res://tests/kiln_test.gd"
## Empty slots keep a palette's colors in place, in one-row palettes too.


func _init() -> void:
	var colors: Array[Color] = [Color.RED, Color.GREEN, Color.BLUE]
	var sprite := _row(colors)
	var swap := BitKilnPaletteSwap.new()
	swap.base_palette = texture(sprite)
	swap.palettes.assign([texture(_row([Color.WHITE, Color(0, 0, 0, 0), Color.YELLOW]))])
	var context := BitKilnBaker.run(recipe(sprite, [swap]))[0]
	check(near(px(context, 0, 0), Color.WHITE) and near(px(context, 2, 0), Color.YELLOW), "colors after an empty slot keep their place")
	check(px(context, 1, 0).a == 0.0, "an empty slot erases its color, as in a two-row palette")
	check(context.warnings.is_empty(), "with nothing to warn about: %s" % str(context.warnings))

	swap.palettes.assign([texture(_row([Color.WHITE, Color.BLACK, Color.YELLOW, Color(0, 0, 0, 0)]))])
	context = BitKilnBaker.run(recipe(sprite, [swap]))[0]
	check(near(px(context, 1, 0), Color.BLACK) and context.warnings.is_empty(), "padding at the end isn't a slot")

	# A base palette with gaps and a list of colors without any still match up in order.
	swap.base_palette = texture(_row([Color.RED, Color(0, 0, 0, 0), Color.GREEN, Color.BLUE]))
	swap.palettes.assign([texture(_row([Color.WHITE, Color.BLACK, Color.YELLOW]))])
	context = BitKilnBaker.run(recipe(sprite, [swap]))[0]
	check(near(px(context, 1, 0), Color.BLACK) and near(px(context, 2, 0), Color.YELLOW), "a palette without gaps goes by order")
	swap.base_palette = texture(sprite)
	swap.palettes.assign([texture(_row([Color.WHITE, Color(0, 0, 0, 0), Color.BLACK, Color(0, 0, 0, 0), Color.YELLOW]))])
	context = BitKilnBaker.run(recipe(sprite, [swap]))[0]
	check(near(px(context, 1, 0), Color.BLACK) and near(px(context, 2, 0), Color.YELLOW), "nor do gaps in a palette that has every color")
	finish()


static func _row(colors: Array) -> Image:
	var image := Image.create_empty(colors.size(), 1, false, Image.FORMAT_RGBA8)
	for i in colors.size():
		image.set_pixel(i, 0, colors[i])
	return image
