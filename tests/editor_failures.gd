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
