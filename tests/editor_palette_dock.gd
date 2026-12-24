@tool
extends "res://tests/editor_docs.gd"
## The Palette dock saves every change, also ones made just before it goes away.


func run() -> void:
	var path := "res://art/palette.png"
	await import_png(path, solid(2, 1, Color.RED))
	var dock = kiln()._palette_dock
	dock.open_palette(path)
	dock.select_swatch(0, 0)
	dock._on_picked(Color.GREEN)
	check(await until(func() -> bool: return _pixel(path, 0, 0).is_equal_approx(Color.GREEN), 200), "a change is saved on its own")
	EditorInterface.get_editor_undo_redo().get_history_undo_redo(EditorUndoRedoManager.GLOBAL_HISTORY).undo()
	check(await until(func() -> bool: return _pixel(path, 0, 0).is_equal_approx(Color.RED), 200), "and undone")

	dock._on_picked(Color.YELLOW)
	EditorInterface.set_plugin_enabled(PLUGIN, false)
	check(_pixel(path, 0, 0).is_equal_approx(Color.YELLOW), "closing the editor or switching the plugin off saves a change that's waiting")
	EditorInterface.set_plugin_enabled(PLUGIN, true)
	await wait(10)
	dock = kiln()._palette_dock
	dock.open_palette(path)
	dock.select_swatch(0, 0)
	dock._on_picked(Color.BLUE)
	kiln()._save_external_data()
	check(_pixel(path, 0, 0).is_equal_approx(Color.BLUE), "saving the project does too")
