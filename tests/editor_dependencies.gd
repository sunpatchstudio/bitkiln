@tool
extends "res://tests/editor_docs.gd"
## Auto bake follows files an op reaches through other resources.


func run() -> void:
	var library = kiln()._library
	var s := await import_png("res://own/s.png", solid(4, 4, Color.BLUE))
	# A palette reached through an op saved as its own file.
	var palette := await import_png("res://own/palette.png", solid(1, 1, Color.RED))
	var quantize := BitKilnQuantize.new()
	quantize.palette = palette
	ResourceSaver.save(quantize, "res://own/quantize.tres")
	quantize.take_over_path("res://own/quantize.tres")
	filesystem().update_file("res://own/quantize.tres")
	await library.bake(add_recipe(recipe([s], [quantize], [BitKilnOutput.create(K.COLOR, "res://own/out.png")]), "res://own/own_kiln.tres"))
	reimport("res://own/palette.png", solid(1, 1, Color.YELLOW))
	await wait(40)
	check(_pixel("res://own/out.png", 0, 0).is_equal_approx(Color.YELLOW), "a palette of a saved op bakes the recipe again")
