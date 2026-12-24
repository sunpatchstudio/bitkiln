extends "res://tests/kiln_test.gd"
## Ordered dithering lines up with each frame, so the same frame twice comes out the same.


func _init() -> void:
	var cell := solid(7, 5, Color.TRANSPARENT)
	for y in range(1, 5):
		for x in range(1, 7):
			cell.set_pixel(x, y, Color8(40 * x, 50 * y, 120, 255 if x < 5 else 140))
	var sheet := solid(21, 10, Color.TRANSPARENT)
	for k in 6:
		sheet.blit_rect(cell, Rect2i(0, 0, 7, 5), Vector2i(k % 3 * 7, k / 3 * 5))
	var greys := solid(3, 1, Color.BLACK)
	greys.set_pixel(1, 0, Color.GRAY)
	greys.set_pixel(2, 0, Color.WHITE)
	var quantize := BitKilnQuantize.new()
	quantize.palette = texture(greys)
	quantize.dither = BitKilnQuantize.Dither.BAYER_4
	var glow := BitKilnGlow.new()
	glow.dither = true
	var blur := BitKilnBlur.new()
	blur.dither = true
	for op: BitKilnOp in [quantize, glow, blur]:
		var alone := BitKilnBaker.run(recipe(cell, [op]))[0]
		var all := BitKilnBaker.run(recipe(sheet, [op], Vector2i(3, 2)))[0]
		var same := 0
		for k in 6:
			if all.cut(Rect2i(Vector2i(k % 3 * 7, k / 3 * 5), Vector2i(7, 5))).color.pixels == alone.color.pixels:
				same += 1
		check(same == 6, "%s: %d of 6 equal frames come out equal" % [op._name(), same])
	finish()
