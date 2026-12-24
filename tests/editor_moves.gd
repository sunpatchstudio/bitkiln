@tool
extends "res://tests/editor_docs.gd"
## Moved files keep the UID of the art they hold, whatever else changed at the same time.


## The UID in the file's import settings; the editor learns of it a little later.
static func uid(path: String) -> String:
	var import := ConfigFile.new()
	return import.get_value("remap", "uid", "") if import.load(path + ".import") == OK else ""


func run() -> void:
	var library = kiln()._library
	var a := await import_png("res://art/a.png", solid(4, 4, Color.RED))
	var b := await import_png("res://art/b.png", solid(4, 4, Color.GREEN))
	var c := await import_png("res://art/c.png", solid(4, 4, Color.BLUE))

	# A source leaves the recipe while the layout changes.
	var r := add_recipe(recipe([a, b, c], [], [BitKilnOutput.create(K.COLOR)]), "res://art/set_kiln.tres")
	await library.bake(r)
	var old_b := uid("res://baked/art/b/b.png")
	check(old_b != "", "baked files have a UID")
	var old_c := uid("res://baked/art/c/c.png")
	r.sources.assign([b, c])
	ProjectSettings.set_setting(BitKilnOutput.SETTING_LAYOUT, BitKilnOutput.Layout.NEXT_TO_SOURCE)
	await library.bake(r)
	check(uid("res://art/b_baked.png") == old_b and uid("res://art/c_baked.png") == old_c, "each file moves to its own source's new place")
	check(FileAccess.file_exists("res://baked/art/a/a.png"), "the removed source's file stays")
	ProjectSettings.set_setting(BitKilnOutput.SETTING_LAYOUT, BitKilnOutput.DEFAULT_LAYOUT)

	# Another source takes the place of one that still exists.
	r = add_recipe(recipe([a], [], [BitKilnOutput.create(K.COLOR, "res://two/{name}.png")]), "res://art/one_kiln.tres")
	await library.bake(r)
	var old_a := uid("res://two/a.png")
	r.sources.assign([c])
	await library.bake(r)
	check(FileAccess.file_exists("res://two/a.png") and uid("res://two/a.png") == old_a and uid("res://two/c.png") != old_a,
		"a different source gets a file of its own")

	# A renamed source still takes its file along.
	var old := await import_png("res://ren/old.png", solid(4, 4, Color.RED))
	r = add_recipe(recipe([old], [], [BitKilnOutput.create(K.COLOR, "res://ren/out/{name}.png")]), "res://ren/ren_kiln.tres")
	await library.bake(r)
	var before := uid("res://ren/out/old.png")
	library.move_file("res://ren/old.png", "res://ren/new.png")
	filesystem().scan()
	await until(func() -> bool: return not filesystem().is_scanning() and ResourceLoader.exists("res://ren/new.png"))
	r.sources.assign([load("res://ren/new.png")])
	await library.bake(r)
	check(uid("res://ren/out/new.png") == before and not FileAccess.file_exists("res://ren/out/old.png"), "a renamed source's file moves along")

	# A new output in front, and new paths, at once.
	r = add_recipe(recipe([a], [BitKilnNormalMap.new()], [BitKilnOutput.create(K.COLOR, "res://o1/{name}.png"), BitKilnOutput.create(K.NORMAL, "res://o1/{name}_n.png")]), "res://art/out_kiln.tres")
	await library.bake(r)
	var color := uid("res://o1/a.png")
	var normal := uid("res://o1/a_n.png")
	r.outputs.assign([BitKilnOutput.create(K.PALETTE, "res://o2/{name}_p.png"), BitKilnOutput.create(K.COLOR, "res://o2/{name}.png"), BitKilnOutput.create(K.NORMAL, "res://o2/{name}_n.png")])
	await library.bake(r)
	check(uid("res://o2/a.png") == color and uid("res://o2/a_n.png") == normal, "outputs keep their files when another is added")

	# An old output that became a source stays where it is.
	r = add_recipe(recipe([a], [], [BitKilnOutput.create(K.COLOR, "res://src/{name}_big.png")]), "res://art/big_kiln.tres")
	await library.bake(r)
	reimport("res://src/a_big.png", solid(9, 9, Color.PURPLE))
	r.sources.assign([a, load("res://src/a_big.png")])
	r.outputs[0].path = "res://src/out/{name}.png"
	await library.bake(r)
	check(FileAccess.file_exists("res://src/a_big.png") and _pixel("res://src/a_big.png", 0, 0).is_equal_approx(Color.PURPLE),
		"a source is never moved")
