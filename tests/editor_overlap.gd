@tool
extends "res://tests/editor_docs.gd"
## Bakes that run into each other, or into a filesystem scan, still import what they wrote.


func run() -> void:
	var library = kiln()._library
	# Clicking Bake twice, with the output in a new folder.
	var hero := await import_png("res://art/hero.png", solid(4, 4, Color.RED))
	var r := add_recipe(recipe([hero], [], [BitKilnOutput.create(K.COLOR, "res://new/x/{name}.png"), BitKilnOutput.create(K.SPRITE_FRAMES, "res://new/x/{name}.tres")]), "res://art/hero_kiln.tres")
	var results := []
	var bake := func() -> void: results.append(await library.bake(r))
	bake.call()
	bake.call()
	await until(func() -> bool: return results.size() == 2)
	check(results.size() == 2 and results[0].ok and results[1].ok, "two bakes at once both work: %s" % str(results.map(func(x: BitKilnBaker.Result) -> PackedStringArray: return x.errors)))

	# A bake while the editor is already scanning.
	r.outputs.assign([BitKilnOutput.create(K.COLOR, "res://new/y/{name}.png"), BitKilnOutput.create(K.SPRITE_FRAMES, "res://new/y/{name}.tres")])
	filesystem().scan()
	var result: BitKilnBaker.Result = await library.bake(r)
	check(result.ok and load("res://new/y/hero.png") is Texture2D, "a bake during a scan works: %s" % str(result.errors))

	# Outputs in a folder the editor ignores aren't imported, and aren't waited for.
	DirAccess.make_dir_recursive_absolute("res://plain")
	FileAccess.open("res://plain/.gdignore", FileAccess.WRITE).close()
	r.outputs.assign([BitKilnOutput.create(K.COLOR, "res://plain/{name}.png")])
	var started := Engine.get_process_frames()
	result = await library.bake(r)
	result = await library.bake(r)
	check(result.ok and Engine.get_process_frames() - started < 60, "an ignored folder doesn't hold bakes up")

	# New pixels for a file imported before, while the editor scans.
	r.outputs.assign([BitKilnOutput.create(K.COLOR, "res://new/x/{name}.png")])
	r.ops.assign([BitKilnPad.new()])
	filesystem().scan()
	result = await library.bake(r)
	check((load("res://new/x/hero.png") as Texture2D).get_size() == Vector2(6, 6), "a changed output is imported again during a scan too")
