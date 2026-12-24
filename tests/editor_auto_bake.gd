@tool
extends "res://tests/editor_docs.gd"
## Auto bake: loops of recipes stop, everything else that depends on a change bakes.


func run() -> void:
	var library = kiln()._library
	var bakes := {}
	library.baked.connect(func(path: String, _result: RefCounted) -> void: bakes[path.get_file()] = bakes.get(path.get_file(), 0) + 1)

	# Two recipes that write each other's source, growing it every time.
	var a := await import_png("res://loop/a.png", solid(4, 4, Color.RED))
	var b := await import_png("res://loop/b.png", solid(4, 4, Color.RED))
	add_recipe(recipe([a], [BitKilnPad.new()], [BitKilnOutput.create(K.COLOR, "res://loop/b.png")]), "res://loop/a_kiln.tres")
	add_recipe(recipe([b], [BitKilnPad.new()], [BitKilnOutput.create(K.COLOR, "res://loop/a.png")]), "res://loop/b_kiln.tres")
	reimport("res://loop/a.png", solid(6, 6, Color.BLUE))
	await wait(80)
	check(bakes == {"a_kiln.tres": 1, "b_kiln.tres": 1}, "a loop bakes each recipe once: %s" % str(bakes))
	bakes.clear()
	reimport("res://loop/a.png", solid(6, 6, Color.GREEN))
	await wait(80)
	check(bakes == {"a_kiln.tres": 1, "b_kiln.tres": 1}, "and once more after the next change: %s" % str(bakes))

	# S feeds A and B; C needs A's output and, through D, B's: it ends up with both.
	var s := await import_png("res://net/s.png", solid(4, 4, Color.RED))
	for step: Array in [["a", s, "x"], ["b", s, "y"]]:
		await library.bake(add_recipe(recipe([step[1]], [], [BitKilnOutput.create(K.COLOR, "res://net/%s.png" % step[2])]), "res://net/%s_kiln.tres" % step[0]))
	await library.bake(add_recipe(recipe([load("res://net/y.png")], [], [BitKilnOutput.create(K.COLOR, "res://net/z.png")]), "res://net/d_kiln.tres"))
	var over := BitKilnOverlay.new()
	over.texture = load("res://net/z.png")
	over.placement = BitKilnOverlay.Placement.PLACE
	over.offset = Vector2i(2, 0)
	await library.bake(add_recipe(recipe([load("res://net/x.png")], [over], [BitKilnOutput.create(K.COLOR, "res://net/out.png")]), "res://net/c_kiln.tres"))
	reimport("res://net/s.png", solid(4, 4, Color.BLUE))
	await wait(80)
	check(_pixel("res://net/out.png", 0, 0).is_equal_approx(Color.BLUE) and _pixel("res://net/out.png", 3, 0).is_equal_approx(Color.BLUE),
		"a recipe at the end of two chains gets both")

	# A recipe with two sources, one made from its own output of the other: no loop, so it bakes twice.
	var hero := await import_png("res://two/hero.png", solid(4, 4, Color.RED))
	var hero_x2 := await import_png("res://two/hero_x2.png", solid(8, 8, Color.RED))
	await library.bake(add_recipe(recipe([hero, hero_x2], [], [BitKilnOutput.create(K.COLOR, "res://two/out/{name}.png")]), "res://two/set_kiln.tres"))
	var scale := BitKilnScale.new()
	scale.algorithm = BitKilnScale.Algorithm.NEAREST
	await library.bake(add_recipe(recipe([load("res://two/out/hero.png")], [scale], [BitKilnOutput.create(K.COLOR, "res://two/hero_x2.png")]), "res://two/scale_kiln.tres"))
	reimport("res://two/hero.png", solid(4, 4, Color.BLUE))
	await wait(80)
	check(_pixel("res://two/out/hero_x2.png", 0, 0).is_equal_approx(Color.BLUE), "a shared recipe bakes again for a source made from its own output")
