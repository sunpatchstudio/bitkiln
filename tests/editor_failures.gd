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
