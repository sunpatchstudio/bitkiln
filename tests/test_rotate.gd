extends "res://tests/kiln_test.gd"
## Quarter turns use the original pixels: every one of them, once.


func _init() -> void:
	for size: Vector2i in [Vector2i(4, 3), Vector2i(16, 15), Vector2i(15, 16), Vector2i(32, 17), Vector2i(8, 8), Vector2i(12, 6)]:
		var image := solid(size.x, size.y, Color.WHITE)
		for y in size.y:
			for x in size.x:
				image.set_pixel(x, y, Color8(x + 1, y + 1, 9))
		for quarter in 4:
			var rotate := BitKilnRotate.new()
			rotate.angle = quarter * 90.0
			var context := BitKilnBaker.run(recipe(image, [rotate, BitKilnTrim.new()]))[0]
			var turn := BitKilnTransform.new()
			turn.turn = quarter
			var expected := BitKilnBaker.run(recipe(image, [turn]))[0]
			check(context.frame_size == expected.frame_size and context.color.pixels == expected.color.pixels,
				"%d×%d turned %d° keeps every pixel" % [size.x, size.y, quarter * 90])
	finish()
