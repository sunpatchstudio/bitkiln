@tool
extends "res://tests/editor_docs.gd"
## Recipes that can't load.


func run() -> void:
	var file := FileAccess.open("res://broken_kiln.tres", FileAccess.WRITE)
	file.store_string('[gd_resource type="Resource" script_class="BitKilnRecipe" format=3]\n\n[ext_resource type="Texture2D" path="res://gone.png" id="1"]\n\n[resource]\n')
	file.close()
	var library = kiln()._library
	var dock = kiln()._dock
	library.add_recipe_path("res://broken_kiln.tres")
	var item: TreeItem = dock._tree.get_root().get_first_child()
	check(item.get_text(0) == "broken_kiln" and item.get_icon(0) != null and "load" in item.get_tooltip_text(0),
		"a recipe that can't load is marked in the list")
	await dock._bake_stale()
	check("broken_kiln.tres" in dock._log.get_parsed_text(), "and Bake All Stale reports it")

	# In the editor a recipe whose source was deleted still loads, as a blank canvas. The one
	# below uses an image this editor never saw, as after deleting it and starting again.
	var hero := await import_png("res://art/hero.png", solid(4, 4, Color.RED))
	await library.bake(add_recipe(recipe([hero], [], [BitKilnOutput.create(K.COLOR, "res://out/hero.png")]), "res://art/hero_kiln.tres"))
	file = FileAccess.open("res://art/again_kiln.tres", FileAccess.WRITE)
	file.store_string('[gd_resource type="Resource" script_class="BitKilnRecipe" format=3]

[ext_resource type="Script" path="res://addons/bitkiln/core/bitkiln_recipe.gd" id="1"]
[ext_resource type="Script" path="res://addons/bitkiln/core/bitkiln_output.gd" id="2"]
[ext_resource type="Texture2D" path="res://art/deleted.png" id="3"]

[sub_resource type="Resource" id="4"]
script = ExtResource("2")
path = "res://out/hero.png"

[resource]
script = ExtResource("1")
sources = Array[Texture2D]([ExtResource("3")])
outputs = Array[ExtResource("2")]([SubResource("4")])
')
	file.close()
	library.add_recipe_path("res://art/again_kiln.tres")
	var again: BitKilnRecipe = library.load_recipe("res://art/again_kiln.tres")
	check(again != null and library.get_status(again) == library.Status.ERROR, "a recipe with a deleted source shows as failed")
	await dock._bake_stale()
	check(_pixel("res://out/hero.png", 0, 0).is_equal_approx(Color.RED), "and its baked file isn't replaced by a blank one")
	check("deleted.png, which is missing" in dock._log.get_parsed_text(), "the log names the missing file")

	# The file comes back while the recipe is still in memory without it.
	await import_png("res://art/deleted.png", solid(3, 3, Color.BLUE))
	await dock._bake_stale()
	check(_pixel("res://out/hero.png", 0, 0).is_equal_approx(Color.BLUE), "a restored source is baked, not a blank canvas")

	# A file that isn't an image, like a Git LFS pointer.
	file = FileAccess.open("res://art/pointer.png", FileAccess.WRITE)
	file.store_string("version https://git-lfs.github.com/spec/v1")
	file.close()
	filesystem().scan()
	await until(func() -> bool: return not filesystem().is_scanning() and FileAccess.file_exists("res://art/pointer.png.import"))
	var text := FileAccess.get_file_as_string("res://art/again_kiln.tres").replace("deleted.png", "pointer.png")
	file = FileAccess.open("res://art/pointer_kiln.tres", FileAccess.WRITE)
	file.store_string(text)
	file.close()
	library.add_recipe_path("res://art/pointer_kiln.tres")
	await dock._bake_stale()
	check(_pixel("res://out/hero.png", 0, 0).is_equal_approx(Color.BLUE), "a source that can't be imported doesn't bake a blank one either")

	# Helper scripts of an op don't need @tool.
	file = FileAccess.open("res://art/settings.gd", FileAccess.WRITE)
	file.store_string("extends Resource\n@export var amount := 2\n")
	file.close()
	var settings := Resource.new()
	settings.set_script(load("res://art/settings.gd"))
	var pad := BitKilnPad.new()
	pad.set_meta("settings", settings)
	var r := add_recipe(recipe([load("res://art/deleted.png")], [pad], [BitKilnOutput.create(K.COLOR, "res://out/helped.png")]), "res://art/helped_kiln.tres")
	check("settings.gd" in FileAccess.get_file_as_string("res://art/helped_kiln.tres"), "the recipe uses the helper")
	var result: BitKilnBaker.Result = await library.bake(r)
	check(result.ok, "a helper script without @tool is fine: %s" % str(result.errors))
