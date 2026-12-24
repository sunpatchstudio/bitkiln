extends "res://tests/kiln_test.gd"
## Tiles picked or split off after an Autotile keep their own neighbour bits.


func _init() -> void:
	var all := BitKilnAutotile.blob_masks()
	var repack := BitKilnRepack.new()
	repack.first = 10
	repack.count = 5
	check(_masks(repack, 0) == all.slice(10, 15), "Repack picks the bits with the tiles")
	repack.columns = 3
	check(_masks(repack, 0) == all.slice(10, 15) + PackedInt32Array([-1]), "cells left empty have none")
	check(_masks(BitKilnSplit.new(), 2) == all.slice(16, 24), "Split gives each row its own")
	var canvas := BitKilnCanvas.new()
	canvas.scope = BitKilnCanvas.Scope.SHEET
	canvas.resize = BitKilnCanvas.Resize.REGION
	canvas.region = Rect2i(4, 4, 8, 4)
	check(_masks(canvas, 0) == all.slice(9, 11), "Canvas crops them with the sheet")
	canvas.region = Rect2i(1, 1, 8, 4)
	check(_masks(canvas, 0).is_empty(), "a crop off the grid has no tiles left to know about")
	finish()


## The bits after an Autotile of 4×4 tiles, 8 to a row, and then [param op], in variant [param index].
static func _masks(op: BitKilnOp, index: int) -> PackedInt32Array:
	var contexts := BitKilnBaker.run(recipe(solid(20, 4, Color.WHITE), [BitKilnAutotile.new(), op], Vector2i(5, 1)))
	return contexts[index].meta.get("autotile_masks", PackedInt32Array())
