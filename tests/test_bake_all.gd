extends "res://tests/kiln_test.gd"
## tools/bake_all.gd, run as a build script would.

const GOOD := '[gd_resource type="Resource" script_class="BitKilnRecipe" format=3]

[ext_resource type="Script" path="res://addons/bitkiln/core/bitkiln_recipe.gd" id="1"]

[resource]
script = ExtResource("1")
'
const BROKEN := '[gd_resource type="Resource" script_class="BitKilnRecipe" format=3]

[ext_resource type="Script" path="res://addons/bitkiln/core/bitkiln_recipe.gd" id="1"]
[ext_resource type="Texture2D" path="res://ci/deleted.png" id="2"]

[resource]
script = ExtResource("1")
sources = [ExtResource("2")]
'


func _init() -> void:
	DirAccess.make_dir_recursive_absolute("res://ci")
	_write("res://ci/good_kiln.tres", GOOD)
	check(_bake_all() == 0 and FileAccess.file_exists("res://baked/ci/good/good.png"), "bakes every recipe and exits with 0")
	_write("res://ci/broken_kiln.tres", BROKEN)
	check(_bake_all() == 1, "exits with 1 when a recipe can't be loaded")
	finish()


static func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


static func _bake_all() -> int:
	return OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://addons/bitkiln/tools/bake_all.gd"])
