extends "res://tests/test_docs_recipes.gd"
## What a recipe is baked from includes files its ops reach through other resources.

const Library := preload("res://addons/bitkiln/editor/kiln_library.gd")


func _init() -> void:
	var path := "res://dep/palette.png"
	var palette := file_texture(path, solid(2, 1, Color.RED))
	var hero := file_texture("res://dep/hero.png", solid(2, 2, Color.RED))

	var inline := BitKilnQuantize.new()
	inline.palette = palette
	_check(saved("res://dep/a_kiln.tres", [hero], [inline], []), path, "an op in the recipe")

	var own_file := BitKilnQuantize.new()
	own_file.palette = palette
	ResourceSaver.save(own_file, "res://dep/quantize.tres")
	own_file.take_over_path("res://dep/quantize.tres")
	_check(saved("res://dep/b_kiln.tres", [hero], [own_file], []), path, "an op saved as its own file")

	var material := BitKilnMaterial.new()
	material.parameters = {"lookup": palette}
	_check(saved("res://dep/c_kiln.tres", [hero], [material], []), path, "Bake Material's parameters")

	material = BitKilnMaterial.new()
	material.parameters = {"lookups": [palette]}
	_check(saved("res://dep/e_kiln.tres", [hero], [material], []), path, "a list in Bake Material's parameters")

	var shader := Shader.new()
	shader.code = "shader_type canvas_item; uniform sampler2D lookup;"
	material = BitKilnMaterial.new()
	material.material = ShaderMaterial.new()
	(material.material as ShaderMaterial).shader = shader
	(material.material as ShaderMaterial).set_shader_parameter(&"lookup", palette)
	_check(saved("res://dep/d_kiln.tres", [hero], [material], []), path, "Bake Material's material")
	finish()


func _check(r: BitKilnRecipe, path: String, what: String) -> void:
	var before := BitKilnBaker.fingerprint(r)
	check(BitKilnBaker.fingerprint(r) == before, "%s: the fingerprint is steady" % what)
	check(path in Library.dependencies(r), "%s: the palette is a dependency" % what)
	solid(2, 1, Color(randf(), randf(), randf())).save_png(path)
	check(BitKilnBaker.fingerprint(r) != before, "%s: a changed palette changes the fingerprint" % what)
