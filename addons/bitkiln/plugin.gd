@tool
extends EditorPlugin

const Library := preload("editor/kiln_library.gd")
const KilnDock := preload("editor/kiln_dock.gd")
const ContextMenu := preload("editor/context_menu.gd")
const PaletteImporter := preload("editor/palette_importer.gd")
const RecipeInspector := preload("editor/recipe_inspector.gd")
const PaletteDock := preload("editor/palette_dock.gd")
const OpInspector := preload("editor/op_inspector.gd")

var _library: Library
var _dock: KilnDock
var _context_menu: ContextMenu
var _importer: PaletteImporter
var _inspector: RecipeInspector
var _op_inspector: OpInspector
var _palette_dock: PaletteDock
var _refresh_queued := false


func _enter_tree() -> void:
	_add_setting(BitKilnOutput.SETTING_LAYOUT, BitKilnOutput.DEFAULT_LAYOUT, TYPE_INT, PROPERTY_HINT_ENUM,
		"Next to Source,Folder per Source,Separate Folder")
	_add_setting(BitKilnOutput.SETTING_FOLDER, BitKilnOutput.DEFAULT_FOLDER, TYPE_STRING, PROPERTY_HINT_DIR)
	_library = Library.new()
	_importer = PaletteImporter.new()
	add_import_plugin(_importer)
	_inspector = RecipeInspector.new()
	add_inspector_plugin(_inspector)
	_op_inspector = OpInspector.new()
	add_inspector_plugin(_op_inspector)
	_dock = KilnDock.new()
	_dock.setup(self, _library)
	add_dock(_dock)
	_palette_dock = PaletteDock.new()
	_palette_dock.setup()
	add_dock(_palette_dock)
	_palette_dock.saved.connect(_on_palette_saved)
	_context_menu = ContextMenu.new()
	_context_menu.library = _library
	_context_menu.open = _dock.edit
	_context_menu.open_palette = _palette_dock.open_palette
	_context_menu.create_palette = _palette_dock.create_palette
	_inspector.current_recipe = func() -> BitKilnRecipe: return _dock.get_recipe()
	_inspector.open_palette = _palette_dock.open_palette
	_inspector.ask_new_palette = _palette_dock.ask_new_palette
	add_context_menu_plugin(EditorContextMenuPlugin.CONTEXT_SLOT_FILESYSTEM, _context_menu)

	var filesystem := EditorInterface.get_resource_filesystem()
	filesystem.filesystem_changed.connect(_queue_refresh)
	filesystem.resources_reimported.connect(_library.on_resources_reimported)
	filesystem.resources_reimported.connect(_palette_dock.on_resources_reimported)
	EditorInterface.get_inspector().property_edited.connect(_on_property_edited)
	# history_changed: every new edit; version_changed: undo and redo.
	get_undo_redo().history_changed.connect(_dock.queue_preview)
	get_undo_redo().version_changed.connect(_dock.queue_preview)
	ProjectSettings.settings_changed.connect(_dock.refresh_list)
	_library.refresh()


func _exit_tree() -> void:
	ProjectSettings.settings_changed.disconnect(_dock.refresh_list)
	get_undo_redo().version_changed.disconnect(_dock.queue_preview)
	get_undo_redo().history_changed.disconnect(_dock.queue_preview)
	EditorInterface.get_inspector().property_edited.disconnect(_on_property_edited)
	var filesystem := EditorInterface.get_resource_filesystem()
	filesystem.resources_reimported.disconnect(_palette_dock.on_resources_reimported)
	filesystem.resources_reimported.disconnect(_library.on_resources_reimported)
	filesystem.filesystem_changed.disconnect(_queue_refresh)
	remove_context_menu_plugin(_context_menu)
	remove_dock(_dock)
	_dock.queue_free()
	_palette_dock.flush(false)
	remove_dock(_palette_dock)
	_palette_dock.queue_free()
	remove_inspector_plugin(_op_inspector)
	remove_inspector_plugin(_inspector)
	remove_import_plugin(_importer)


## Called when the project is saved or the editor closes.
func _save_external_data() -> void:
	if _palette_dock != null:
		_palette_dock.flush()


## Inspecting a recipe shows it in the dock. Its ops and outputs are handled too, so
## editing one of them keeps the recipe shown.
func _handles(object: Object) -> bool:
	return object is BitKilnRecipe or object is BitKilnOp or object is BitKilnOutput


func _edit(object: Object) -> void:
	var recipe := object as BitKilnRecipe
	if recipe != null and not recipe.resource_path.is_empty() and not "::" in recipe.resource_path:
		_dock.edit(recipe)


func _on_property_edited(_property: String) -> void:
	_dock.queue_preview()


## The preview reads palettes from their files, so it can show a palette edit right away,
## before the recipe bakes again.
func _on_palette_saved(_path: String) -> void:
	_dock.queue_preview()


func _add_setting(setting: String, default: Variant, type: Variant.Type, hint := PROPERTY_HINT_NONE,
		hint_string := "") -> void:
	if not ProjectSettings.has_setting(setting):
		ProjectSettings.set_setting(setting, default)
	ProjectSettings.set_initial_value(setting, default)
	ProjectSettings.add_property_info({name = setting, type = type, hint = hint, hint_string = hint_string})
	ProjectSettings.set_as_basic(setting, true)


## The filesystem often changes in bursts; rescan once per frame at most.
func _queue_refresh() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	_refresh.call_deferred()


func _refresh() -> void:
	_refresh_queued = false
	_library.refresh()
	_dock.refresh_list()
