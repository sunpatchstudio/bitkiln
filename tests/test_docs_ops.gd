extends "res://tests/kiln_test.gd"
## What the README and class docs say about each op that the other tests don't cover.


func _init() -> void:
	_geometry()
	_edges_and_light()
	_color()
	_sheets()
	_generators()
	_loops()
	_gif()
	finish()


static func run(image: Image, ops: Array, frames := Vector2i.ONE) -> BitKilnContext:
	return BitKilnBaker.run(recipe(image, ops, frames))[0]


## Every pixel a different color, so any lost or doubled one shows.
static func unique(w: int, h: int) -> Image:
	var image := solid(w, h, Color.WHITE)
	for y in h:
		for x in w:
			image.set_pixel(x, y, Color8(x * 5 + 5, y * 5 + 5, 90))
	return image


static func dot(w: int, h: int, x: int, y: int) -> Image:
	var image := solid(w, h, Color.TRANSPARENT)
	image.set_pixel(x, y, Color.RED)
	return image


static func count(context: BitKilnContext) -> int:
	var n := 0
	for c in context.color.pixels:
		if c != 0:
			n += 1
	return n


func _geometry() -> void:
	var sheet := solid(8, 4, Color.TRANSPARENT)
	sheet.set_pixel(1, 1, Color.RED)
	sheet.set_pixel(6, 2, Color.BLUE)
	var context := run(sheet, [BitKilnTrim.new()], Vector2i(2, 1))
	check(context.frame_size == Vector2i(2, 2) and near(px(context, 0, 0), Color.RED) and near(px(context, 3, 1), Color.BLUE),
		"Trim cuts every frame by the same amount")
	context = run(unique(2, 2), [BitKilnExtrude.new()])
	check(context.width == 4 and context.color.get_px(0, 0) == context.color.get_px(1, 1)
		and context.color.get_px(3, 1) == context.color.get_px(2, 1), "Extrude copies edge pixels outward")
	var turn := BitKilnTransform.new()
	turn.turn = BitKilnTransform.Turn.CLOCKWISE
	context = run(unique(3, 2), [turn])
	check(context.frame_size == Vector2i(2, 3) and near(px(context, 1, 0), Color8(5, 5, 90)), "a quarter turn swaps width and height")
	for algorithm in BitKilnScale.Algorithm.values():
		var scale := BitKilnScale.new()
		scale.algorithm = algorithm
		var source := unique(6, 6)
		var known := BitKilnBuffer.from_image(source).get_colors()
		context = run(source, [scale])
		var added := 0
		for c in context.color.get_colors():
			if not known.has(c):
				added += 1
		check(added == 0, "scaler %d adds no colors" % algorithm)
		check(context.width == [12, 12, 18, 24, 12, 24][algorithm], "scaler %d's factor" % algorithm)
	var rotate := BitKilnRotate.new()
	rotate.directions = 8
	rotate.angle = 0.0
	var contexts := BitKilnBaker.run(recipe(unique(8, 8), [rotate]))
	check(contexts.size() == 8 and contexts[1].variant == "r045", "Directions 8 makes eight variants")
	var known := BitKilnBuffer.from_image(unique(8, 8)).get_colors()
	for c in contexts[1].color.get_colors():
		check(known.has(c), "RotSprite adds no colors")
	rotate.layout = BitKilnRotate.Layout.ROWS
	check(run(unique(8, 8), [rotate]).frames == Vector2i(1, 8), "Rows stacks the directions")


func _edges_and_light() -> void:
	var outline := BitKilnOutline.new()
	outline.shape = BitKilnOutline.Shape.DIAMOND
	check(count(run(dot(5, 5, 2, 2), [outline])) == 5, "a diamond outline has no diagonals")
	outline.shape = BitKilnOutline.Shape.SQUARE
	check(count(run(dot(5, 5, 2, 2), [outline])) == 9, "a square outline fills corners")
	outline.coloring = BitKilnOutline.Coloring.SELECTIVE
	check(near(px(run(dot(5, 5, 2, 2), [outline]), 1, 2), Color8(128, 0, 0)), "a selective outline darkens the color next to it")
	var shadow := BitKilnShadow.new()
	shadow.length = 3
	var context := run(dot(6, 6, 1, 1), [shadow])
	check(count(context) == 4 and near(px(context, 1, 1), Color.RED) and px(context, 4, 4).a8 == 128, "a long shadow repeats along its offset")
	var glow := BitKilnGlow.new()
	context = run(dot(11, 11, 5, 5), [glow])
	var alphas := {}
	for c in context.color.pixels:
		if c != 0:
			alphas[BitKilnBuffer.alpha(c)] = true
	check(alphas.size() <= 1 + glow.rings and near(px(context, 5, 5), Color.RED), "a glow comes in at most Rings levels")
	var maker := BitKilnNormalMap.new()
	maker.snap_directions = 0
	var normal := run(solid(9, 9, Color.RED), [maker]).get_layer(BitKilnContext.NORMAL)
	check(BitKilnBuffer.green(normal.get_px(4, 0)) > 128 and BitKilnBuffer.red(normal.get_px(0, 4)) < 128, "normals face outward, green up")
	normal = run(solid(9, 9, Color.RED), [BitKilnNormalMap.new()]).get_layer(BitKilnContext.NORMAL)
	var directions := {}
	for c in normal.get_colors():
		directions[c] = true
	check(directions.size() <= 1 + 8 * 2, "normals snap to 8 directions and 2 steepnesses")
	context = run(solid(9, 9, Color8(120, 120, 200)), [BitKilnShade.new()])
	check(context.color.get_colors().size() == 4, "Shade makes its light and shadow bands")


func _color() -> void:
	var ramp := solid(16, 1, Color.WHITE)
	for x in 16:
		ramp.set_pixel(x, 0, Color8(x * 17, x * 17, x * 17, 255 if x != 8 else 60))
	var reduce := BitKilnReduce.new()
	reduce.colors = 4
	check(run(ramp, [reduce]).color.get_colors().size() <= 4, "Reduce keeps at most N colors")
	var quantize := BitKilnQuantize.new()
	var two := solid(2, 1, Color.BLACK)
	two.set_pixel(1, 0, Color.WHITE)
	quantize.palette = texture(two)
	var context := run(ramp, [quantize])
	check(near(px(context, 1, 0), Color.BLACK) and near(px(context, 15, 0), Color.WHITE) and px(context, 8, 0).a == 0.0,
		"Quantize snaps to the palette and makes alpha on or off")
	var map := BitKilnGradientMap.new()
	map.gradient = Gradient.new()
	map.gradient.set_color(0, Color.BLUE)
	map.gradient.set_color(1, Color.YELLOW)
	context = run(ramp, [map])
	check(near(px(context, 0, 0), Color.BLUE) and near(px(context, 15, 0), Color.YELLOW), "Gradient Map goes by brightness")
	check(px(context, 8, 0).a8 == 60, "Gradient Map keeps alpha")
	var adjust := BitKilnAdjust.new()
	check(run(unique(4, 4), [adjust]).color.pixels == BitKilnBuffer.from_image(unique(4, 4)).pixels, "Adjust at its defaults changes nothing")


func _sheets() -> void:
	var sheet := solid(12, 8, Color.TRANSPARENT)
	for k in 5:
		sheet.fill_rect(Rect2i(k % 3 * 4 + 1, k / 3 * 4 + 1, 2, 2), Color8(50 + k * 40, 0, 0))
	check(BitKilnSheet.guess_frames(sheet) == Vector2i(3, 2), "the frame grid is guessed")
	var repack := BitKilnRepack.new()
	repack.skip_empty = true
	var context := run(sheet, [repack], Vector2i(3, 2))
	check(context.frames == Vector2i(5, 1) and near(px(context, 17, 1), Color8(210, 0, 0)), "Repack makes a strip, leaving out empty frames")
	repack.first = 1
	repack.count = 3
	repack.columns = 2
	context = run(sheet, [repack], Vector2i(3, 2))
	check(context.frames == Vector2i(2, 2) and near(px(context, 1, 1), Color8(90, 0, 0)), "Repack picks frames into columns")
	check(BitKilnBaker.empty_frames(run(sheet, [], Vector2i(3, 2))) == PackedInt32Array([5]), "empty frames are found")
	var tiles := solid(20, 4, Color.WHITE)
	context = run(tiles, [BitKilnAutotile.new()], Vector2i(5, 1))
	var masks: PackedInt32Array = context.meta["autotile_masks"]
	check(BitKilnAutotile.blob_masks().size() == 47 and context.frames == Vector2i(8, 6) and masks.size() == 48 and masks[47] == -1,
		"Autotile makes the 47-tile blob set")
	check(run(solid(15, 3, Color.WHITE), [BitKilnAutotile.new()], Vector2i(5, 1)).warnings.size() == 1, "Autotile needs an even size")
	# Every op treats each frame as its own image.
	var cell := solid(7, 5, Color.TRANSPARENT)
	cell.fill_rect(Rect2i(1, 1, 6, 4), Color8(180, 90, 60))
	var pair := solid(14, 5, Color.TRANSPARENT)
	pair.blit_rect(cell, Rect2i(0, 0, 7, 5), Vector2i.ZERO)
	pair.blit_rect(cell, Rect2i(0, 0, 7, 5), Vector2i(7, 0))
	for op: BitKilnOp in [BitKilnOutline.new(), BitKilnShadow.new(), BitKilnGlow.new(), BitKilnBlur.new(), BitKilnNormalMap.new(),
			BitKilnShade.new(), BitKilnScale.new(), BitKilnRotate.new(), BitKilnExtrude.new(), BitKilnPad.new()]:
		var one := run(cell, [op])
		var both := run(pair, [op], Vector2i(2, 1))
		for k in 2:
			check(both.cut(Rect2i(Vector2i(both.frame_size.x * k, 0), both.frame_size)).color.pixels == one.color.pixels,
				"%s: frame %d comes out as it would alone" % [op._name(), k])


func _generators() -> void:
	var r := recipe(null, [BitKilnShape.new()], Vector2i(2, 1))
	r.canvas_size = Vector2i(16, 16)
	var context := BitKilnBaker.run(r)[0]
	check(context.width == 32 and count(context) > 0, "a canvas is canvas_size per frame")
	var circle := context.cut(Rect2i(0, 0, 16, 16)).color.to_image()
	var flipped := circle.duplicate() as Image
	flipped.flip_x()
	check(circle.get_data() == flipped.get_data(), "circles are symmetric")
	r = recipe(null, [BitKilnRandomSprite.new()], Vector2i(2, 1))
	context = BitKilnBaker.run(r)[0]
	var sprite := context.cut(Rect2i(0, 0, 16, 16)).color.to_image()
	flipped = sprite.duplicate()
	flipped.flip_x()
	check(sprite.get_data() == flipped.get_data() and sprite.get_data() != context.cut(Rect2i(16, 0, 16, 16)).color.to_image().get_data(),
		"random sprites are mirrored, and different in every frame")
	var fx := BitKilnFxSheet.new()
	fx.duration = 0.5
	fx.fps = 12.0
	context = BitKilnBaker.run(recipe(null, [fx]))[0]
	check(context.frames == Vector2i(6, 1) and context.color.get_colors().size() <= fx.color_steps, "an FX sheet is Duration × Fps frames in a few colors")
	var ramp := BitKilnRamp.new()
	context = BitKilnBaker.run(recipe(null, [ramp]))[0]
	check(near(px(context, 2, 0), ramp.base_colors[0]) and px(context, 0, 0).v < px(context, 4, 0).v, "a ramp goes from dark to light around its base")


## Frame n of an n-frame loop is frame 0 again.
func _loops() -> void:
	for preset in BitKilnParticles.preset_names():
		var op := BitKilnParticles.new()
		var values := BitKilnParticles.make_preset(preset)
		for key: String in values:
			op.set(key, values[key])
		check(count(BitKilnBaker.run(recipe(solid(32, 32, Color.TRANSPARENT), [op]))[0]) > 0, "%s draws something" % preset)
		if not op.loop:
			continue
		var frames := op.simulate(op.get_frame_count(), 1)
		var first: Array = frames[0]
		var again: Array = frames[op.get_frame_count()]
		var same := first.size() == again.size() and not first.is_empty()
		first.sort()
		again.sort()
		for i in first.size() if same else 0:
			for k in 5:
				same = same and absf(first[i][k] - again[i][k]) < 0.001
		check(same, "%s loops seamlessly" % preset)
	for preset in BitKilnAnimate.preset_names():
		var op := BitKilnAnimate.new()
		var values := BitKilnAnimate.make_preset(preset)
		for key: String in values:
			op.set(key, values[key])
		check(run(solid(8, 8, Color.RED), [op]).frames.x == op.get_frame_count(), "the %s preset makes its frames" % preset)


func _gif() -> void:
	var output := BitKilnOutput.create(BitKilnOutput.Kind.GIF)
	var sheet := solid(6, 2, Color.TRANSPARENT)
	sheet.fill_rect(Rect2i(0, 0, 4, 2), Color.RED)
	var context := run(sheet, [], Vector2i(3, 1))
	var bytes := BitKilnBaker.gif_bytes(context, output)
	check(bytes.slice(0, 6).get_string_from_ascii() == "GIF89a" and bytes[bytes.size() - 1] == 0x3B, "a GIF is a whole GIF89a file")
	check(bytes.decode_u16(6) == 8 and bytes.decode_u16(8) == 8, "Gif Scale makes each pixel a block")
	var frames := 0
	for i in bytes.size() - 2:
		if bytes[i] == 0x21 and bytes[i + 1] == 0xF9 and bytes[i + 2] == 0x04:
			frames += 1
	check(frames == 2, "empty frames are left out of the GIF")
