extends "res://tests/kiln_test.gd"
## A frame grid finer than the image doesn't throw the art away.


func _init() -> void:
	for grid: Vector2i in [Vector2i(8, 1), Vector2i(1, 9)]:
		var context := BitKilnBaker.run(recipe(solid(4, 4, Color.RED), [BitKilnPad.new()], grid))[0]
		check(near(px(context, 1, 1), Color.RED) and context.frames == Vector2i.ONE, "%s frames in a 4×4 image: the image is kept, as one frame" % grid)
		check(context.warnings.size() == 1, "with a warning")
	finish()
