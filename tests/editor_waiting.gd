@tool
extends "res://tests/editor_restore.gd"
## Expects script errors: loading recipes whose files are missing.
## A recipe that waits to be saved gets out by saving, and only then.

const DICT_OP := "@tool\nextends BitKilnOp\n@export var map: Dictionary\n"


func run() -> void:
	var library = kiln()._library
	var art := await import_png("res://art/a.png", solid(4, 4, Color.WHITE))
	put("res://art/dict_op.gd", DICT_OP)
	await rescan()

	# Edits in an op saved as its own file, and a dictionary, which files give back sorted.
	var pad := BitKilnPad.new()
	ResourceSaver.save(pad, "res://art/pad.tres")
	pad.take_over_path("res://art/pad.tres")
	add_recipe(recipe([art], [pad, (load("res://art/dict_op.gd") as Script).new()], [BitKilnOutput.create(K.COLOR, "res://out/a.png")]), "res://art/a_kiln.tres")
	copy_text("res://art/a_kiln.tres", "res://art/b_kiln.tres", {"art/a.png": "art/b.png"})
	library.add_recipe_path("res://art/b_kiln.tres")
	var b: BitKilnRecipe = library.load_recipe("res://art/b_kiln.tres")
	pad.left = 3
	b.ops[1].map = {"z": 1, "a": 3}
	var b_art := await import_png("res://art/b.png", solid(4, 4, Color.BLUE))
	check(not (await library.bake(b)).ok, "waits to be saved")
	b.sources.assign([b_art])
	ResourceSaver.save(b, "res://art/b_kiln.tres")
	var result: BitKilnBaker.Result = await library.bake(b)
	check(not result.ok and "pad.tres" in "".join(result.errors), "the message names the op that isn't saved: %s" % str(result.errors))
	ResourceSaver.save(pad, "res://art/pad.tres")
	result = await library.bake(b)
	check(result.ok, "saving both is enough: %s" % str(result.errors))

	# Renamed while it waits.
	solid(4, 4, Color.RED).save_png("res://out/c.png")
	copy_text("res://art/a_kiln.tres", "res://art/c_kiln.tres", {"art/a.png": "art/c.png", "out/a.png": "out/c.png"})
	library.add_recipe_path("res://art/c_kiln.tres")
	var c: BitKilnRecipe = library.load_recipe("res://art/c_kiln.tres")
	c.ops.append(BitKilnOutline.new())
	await import_png("res://art/c.png", solid(4, 4, Color.BLUE))
	DirAccess.rename_absolute("res://art/c_kiln.tres", "res://art/c2_kiln.tres")
	c.take_over_path("res://art/c2_kiln.tres")
	result = await library.bake(c)
	check(not result.ok and _pixel("res://out/c.png", 0, 0).is_equal_approx(Color.RED), "a new name doesn't let it bake")
