@tool
extends "res://tests/editor_docs.gd"
## A bake runs the ops once.


## Counts how often it runs.
class CountOp extends BitKilnOp:
	static var runs := 0
	func _apply(_context: BitKilnContext) -> void:
		runs += 1


func run() -> void:
	var library = kiln()._library
	var five := await import_png("res://art/tiles.png", solid(20, 4, Color.RED))
	var r: BitKilnRecipe
	r = add_recipe(recipe([five], [CountOp.new()], [BitKilnOutput.create(K.COLOR, "res://once/{name}.png")]), "res://art/once_kiln.tres")
	await library.bake(r)
	CountOp.runs = 0
	await library.bake(r)
	check(CountOp.runs == 1, "baking again runs the ops once, not %d times" % CountOp.runs)
