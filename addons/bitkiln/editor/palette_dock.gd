@tool
extends EditorDock
## The Palette dock: edits the palette textures BitKiln's ops use (Palette Swap, Quantize,
## Dither, Shade, Particles, Random Sprite), as PNG, hex, gpl or pal files.
##
## Click a color to edit it; drag colors to reorder them, within a row or to another row.
## Every change is saved to the file right away (recipes using it bake again) and can be
## undone with the editor's Undo.

const Document := preload("palette_document.gd")
const SWATCH := 28
const SAVE_DELAY := 0.25
const DRAG_KEY := "bitkiln_palette_color"

## The palette file at [param path] was written.
signal saved(path: String)

var _doc := Document.new()
var _row := -1
var _index := -1
var _shape := PackedInt32Array() # row lengths the swatches were built for
var _swatches: Array[Array] = [] # [row][index] -> Swatch
var _saved_time := 0 # the file's modified time after our last save

var _title: Label
var _status: Label
var _rows_box: VBoxContainer
var _scroll: ScrollContainer
var _picker: ColorPicker # sliders, hex and eyedropper
var _shape_picker: ColorPicker # the color square, beside them so both fit the dock's height
var _editor: Control
var _empty: Control
var _row_menu: MenuButton
var _menu: MenuButton
var _buttons := {}
var _dialog: EditorFileDialog
var _dialog_done: Callable
var _save_timer := Timer.new()


func setup() -> void:
	title = "Palette"
	layout_key = "bitkiln_palette"
	default_slot = DOCK_SLOT_BOTTOM
	available_layouts = DOCK_LAYOUT_HORIZONTAL | DOCK_LAYOUT_FLOATING
	var icon_path := _icon_path("palette.svg")
	if ResourceLoader.exists(icon_path):
		dock_icon = load(icon_path)
		force_show_icon = true

	_save_timer.one_shot = true
	_save_timer.wait_time = SAVE_DELAY
	_save_timer.timeout.connect(_save)
	add_child(_save_timer)

	var root := VBoxContainer.new()
	root.custom_minimum_size.y = 240.0
	add_child(root)
	root.add_child(_build_toolbar())

	_empty = _build_empty()
	root.add_child(_empty)

	_editor = HSplitContainer.new()
	_editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_editor)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor.add_child(left)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(_scroll)
	_rows_box = VBoxContainer.new()
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_box.add_theme_constant_override(&"separation", 6)
	_scroll.add_child(_rows_box)
	_status = Label.new()
	_status.modulate = Color(1, 1, 1, 0.7)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_status)

	var right := ScrollContainer.new()
	right.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_editor.add_child(right)
	var pickers := HBoxContainer.new()
	right.add_child(pickers)
	_shape_picker = ColorPicker.new()
	_shape_picker.sliders_visible = false
	_shape_picker.hex_visible = false
	_shape_picker.presets_visible = false
	_shape_picker.color_modes_visible = false
	_shape_picker.sampler_visible = false
	_shape_picker.can_add_swatches = false
	_shape_picker.edit_alpha = false
	var scale := EditorInterface.get_editor_scale() if Engine.is_editor_hint() else 1.0
	_shape_picker.add_theme_constant_override(&"sv_width", roundi(150 * scale))
	_shape_picker.add_theme_constant_override(&"sv_height", roundi(150 * scale))
	_shape_picker.color_changed.connect(_on_picked.bind(true))
	pickers.add_child(_shape_picker)
	_picker = ColorPicker.new()
	_picker.picker_shape = ColorPicker.SHAPE_NONE
	_picker.presets_visible = false
	_picker.can_add_swatches = false
	_picker.edit_intensity = false
	_picker.custom_minimum_size.x = 250.0 * scale
	_picker.color_changed.connect(_on_picked.bind(false))
	pickers.add_child(_picker)

	_dialog = EditorFileDialog.new()
	_dialog.access = EditorFileDialog.ACCESS_RESOURCES
	_dialog.file_selected.connect(func(path: String) -> void:
		if _dialog_done.is_valid():
			_dialog_done.call(path))
	add_child(_dialog)
	_show_document(false)


func _build_toolbar() -> Control:
	var bar := HBoxContainer.new()
	_menu = MenuButton.new()
	_menu.text = "Palette"
	_menu.flat = false
	var popup := _menu.get_popup()
	popup.add_item("New Palette…", 0)
	popup.add_item("New Palette from Image…", 1)
	popup.add_item("New Swap Palette from Image…", 2)
	popup.set_item_tooltip(2, "Two rows: the image's colors to find, and a copy to recolor into their replacements")
	popup.add_separator()
	popup.add_item("Open…", 3)
	popup.add_item("Save As…", 4)
	popup.add_separator()
	popup.add_item("Show in FileSystem", 5)
	popup.id_pressed.connect(_on_menu)
	bar.add_child(_menu)
	_title = Label.new()
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.clip_text = true
	_title.mouse_filter = Control.MOUSE_FILTER_PASS
	bar.add_child(_title)
	_add_action(bar, "add", &"Add", "Add a color after the selected one: a copy of it to adjust", _add_color)
	_add_action(bar, "remove", &"Remove", "Remove the selected color (Delete)", _remove_color)
	_add_action(bar, "empty", &"Clear", "Make the selected color an empty slot: the colors after it stay in place, so a swap palette's rows stay lined up", _empty_slot)
	_add_action(bar, "left", &"MoveLeft", "Move the selected color left (or drag it)", _move_selected.bind(-1))
	_add_action(bar, "right", &"MoveRight", "Move the selected color right (or drag it)", _move_selected.bind(1))
	_row_menu = MenuButton.new()
	_row_menu.text = "Row"
	_row_menu.flat = false
	_row_menu.tooltip_text = "Rows of the palette: add, remove, sort, fill from an image"
	var rows := _row_menu.get_popup()
	rows.add_item("Add Copy of Row", 0)
	rows.set_item_tooltip(0, "A copy of the selected row below it: a new set of replacements to recolor")
	rows.add_item("Add Empty Row", 1)
	rows.add_item("Remove Row", 2)
	rows.add_separator()
	rows.add_item("Sort by Brightness", 10 + Document.Sort.BRIGHTNESS)
	rows.add_item("Sort by Hue", 10 + Document.Sort.HUE)
	rows.add_item("Reverse", 10 + Document.Sort.REVERSE)
	rows.add_separator()
	rows.add_item("Add Row of Colors from Image…", 3)
	rows.set_item_tooltip(rows.get_item_index(3), "An image's colors, darkest first (up to 64; more are reduced)")
	rows.about_to_popup.connect(func() -> void:
		rows.set_item_disabled(rows.get_item_index(2), _doc.rows.size() < 2 or _row < 0)
		for id in [10, 11, 12]:
			rows.set_item_tooltip(rows.get_item_index(id), "Sorts the selected row. A swap palette's rows must be sorted the same way, or the replacements no longer match." if _doc.rows.size() > 1 else ""))
	rows.id_pressed.connect(_on_row_menu)
	bar.add_child(_row_menu)
	return bar


func _build_empty() -> Control:
	var box := VBoxContainer.new()
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	var label := Label.new()
	label.text = "No palette open. Drop a .png, .hex, .gpl or .pal palette here, use Edit Palette on one in the FileSystem dock or on an op in the Inspector, or start one:"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.modulate = Color(1, 1, 1, 0.7)
	box.add_child(label)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(buttons)
	for entry: Array in [["New Palette…", 0], ["New from Image…", 1], ["New Swap Palette from Image…", 2], ["Open…", 3]]:
		var button := Button.new()
		button.text = entry[0]
		button.pressed.connect(_on_menu.bind(entry[1]))
		buttons.add_child(button)
	return box


func _add_action(bar: Control, key: String, icon: StringName, tooltip: String, action: Callable) -> void:
	var button := Button.new()
	button.flat = true
	button.tooltip_text = tooltip
	button.icon = _editor_icon(icon)
	button.pressed.connect(action)
	bar.add_child(button)
	_buttons[key] = button


# --- Opening and saving ---

## Opens the palette at [param path] and shows the dock.
func open_palette(path: String) -> void:
	flush()
	var doc := Document.new()
	var error := doc.load_file(path)
	if not error.is_empty():
		_show_error(error)
		return
	_doc = doc
	_saved_time = FileAccess.get_modified_time(path)
	_select(Vector2i(0, 0) if not _doc.rows[0].is_empty() else Vector2i(-1, -1))
	_show_document(true)
	if is_inside_tree():
		make_visible()


## Writes [param rows] to a new palette file at [param path] and opens it.
func create_palette(path: String, rows: Array) -> bool:
	var doc := Document.new()
	doc.restore(rows)
	var error := doc.save_file(path)
	if not error.is_empty():
		_show_error(error)
		return false
	_import(path, true)
	open_palette(path)
	return true


## Asks where to save a new palette of [param rows] (suggesting [param suggested]), creates
## and opens it, then calls [param done] with its path.
func ask_new_palette(suggested: String, rows: Array, done := Callable()) -> void:
	_pick_file("New Palette", EditorFileDialog.FILE_MODE_SAVE_FILE, _palette_filters(), func(path: String) -> void:
		if create_palette(path, rows) and done.is_valid():
			done.call(path))
	_dialog.current_path = _free_path(suggested.get_basename(), suggested.get_extension() if not suggested.get_extension().is_empty() else "png")


## The path of the open palette, or "".
func get_path_open() -> String:
	return _doc.path


func _save(import := true) -> void:
	if _doc.path.is_empty():
		return
	var error := _doc.save_file()
	if not error.is_empty():
		_show_error(error)
		return
	if not import:
		return
	_saved_time = FileAccess.get_modified_time(_doc.path)
	_import(_doc.path, false)
	_update_status()
	saved.emit(_doc.path)


## Saves now if a save is waiting. Without [param import] the file is only written, for when
## the dock is going away; the editor imports it on its next scan.
func flush(import := true) -> void:
	if not _save_timer.is_stopped():
		_save_timer.stop()
		_save(import)


## Lets the editor know the file changed, so it reimports it and recipes using it bake again.
static func _import(path: String, new_file: bool) -> void:
	if not Engine.is_editor_hint():
		return
	var filesystem := EditorInterface.get_resource_filesystem()
	filesystem.update_file(path)
	if new_file and filesystem.is_scanning():
		return
	filesystem.reimport_files(PackedStringArray([path]))


## Reloads the palette when its file changed outside the dock.
func on_resources_reimported(paths: PackedStringArray) -> void:
	if _doc.path.is_empty() or not _doc.path in paths or not _save_timer.is_stopped():
		return
	if FileAccess.get_modified_time(_doc.path) == _saved_time:
		return
	var at := Vector2i(_index, _row)
	open_palette(_doc.path)
	_select(at)


# --- Editing ---

## Applies [param edit] (() -> Variant: the selection after it as Vector2i(index, row), or
## null to keep it) as one undoable change.
func _change(action: String, edit: Callable, merge := false) -> void:
	if _doc.path.is_empty():
		return
	var before := _doc.snapshot()
	var selection_before := Vector2i(_index, _row)
	var result: Variant = edit.call()
	var selection_after: Vector2i = result if result is Vector2i else selection_before
	var after := _doc.snapshot()
	_doc.restore(before)
	if Engine.is_editor_hint():
		var undo := EditorInterface.get_editor_undo_redo()
		undo.create_action(action, UndoRedo.MERGE_ENDS if merge else UndoRedo.MERGE_DISABLE, null, false, false)
		undo.add_do_method(self, &"_apply_rows", _doc.path, after, selection_after)
		undo.add_undo_method(self, &"_apply_rows", _doc.path, before, selection_before)
		undo.commit_action()
	else:
		_apply_rows(_doc.path, after, selection_after)


## Puts [param rows] into the palette at [param path] (undo and redo go through here).
func _apply_rows(path: String, rows: Array, selection: Vector2i) -> void:
	if path != _doc.path:
		# Undoing an edit to a palette that's no longer open: change its file directly.
		var other := Document.new()
		if other.load_file(path).is_empty():
			other.restore(rows)
			if other.save_file().is_empty():
				_import(path, false)
				saved.emit(path)
		return
	_doc.restore(rows)
	_select(selection)
	_refresh()
	_save_timer.start()


func _on_picked(color: Color, from_square := false) -> void:
	if not _has_selection():
		return
	# A hue picked for an empty slot shouldn't stay invisible.
	var old := _doc.rows[_row][_index]
	if old.a8 == 0 and color.a8 == 0:
		color.a = 1.0
	elif from_square and old.a8 > 0:
		# The square has no alpha: keep the color's.
		color.a = old.a
	_set_picker_color(color)
	var row := _row
	var index := _index
	var edit := func() -> Variant:
		_doc.set_color(row, index, color)
		return null
	_change("Change Palette Color", edit, true)


func _add_color() -> void:
	var row := maxi(_row, 0)
	var color := _doc.rows[_row][_index] if _has_selection() else Color.WHITE
	if color.a8 == 0:
		color = Color.WHITE
	var at := _index + 1 if _has_selection() else _doc.rows[row].size()
	_change("Add Palette Color", func() -> Variant:
		_doc.insert(row, at, color)
		return Vector2i(at, row))


func _remove_color() -> void:
	if not _has_selection():
		return
	var row := _row
	var index := _index
	_change("Remove Palette Color", func() -> Variant:
		_doc.remove(row, index)
		return Vector2i(mini(index, _doc.rows[row].size() - 1), row))


func _empty_slot() -> void:
	if not _has_selection():
		return
	var row := _row
	var index := _index
	_change("Empty Palette Slot", func() -> Variant:
		_doc.set_color(row, index, Document.EMPTY)
		return null)


func _move_selected(step: int) -> void:
	if not _has_selection():
		return
	var target := _index + step
	if target < 0 or target >= _doc.rows[_row].size():
		return
	_move(_row, _index, _row, target + (1 if step > 0 else 0))


## Moves a color, by dragging or the arrow buttons.
func _move(row: int, index: int, to_row: int, to_index: int) -> void:
	if row == to_row and (to_index == index or to_index == index + 1):
		_select(Vector2i(index, row))
		return
	_change("Move Palette Color", func() -> Variant:
		return _doc.move(row, index, to_row, to_index))


func _add_row() -> void:
	var row := _row if _row >= 0 else _doc.rows.size() - 1
	_change("Add Palette Row", func() -> Variant:
		var at := _doc.add_row(row, true)
		return Vector2i(mini(maxi(_index, 0), _doc.rows[at].size() - 1), at))


func _on_row_menu(id: int) -> void:
	match id:
		0:
			_add_row()
		1:
			_add_empty_row()
		2:
			_remove_row()
		3:
			_colors_from_image()
		_:
			_sort_row(id - 10)


func _add_empty_row() -> void:
	var row := _row if _row >= 0 else _doc.rows.size() - 1
	_change("Add Palette Row", func() -> Variant:
		return Vector2i(-1, _doc.add_row(row, false)))


func _remove_row() -> void:
	if _row < 0 or _doc.rows.size() < 2:
		return
	var row := _row
	_change("Remove Palette Row", func() -> Variant:
		_doc.remove_row(row)
		var at := mini(row, _doc.rows.size() - 1)
		return Vector2i(0 if not _doc.rows[at].is_empty() else -1, at))


func _sort_row(by: int) -> void:
	var row := _row if _row >= 0 else 0
	_change("Sort Palette Row", func() -> Variant:
		_doc.sort_row(row, by)
		return null)


func _colors_from_image() -> void:
	_pick_file("Colors from Image", EditorFileDialog.FILE_MODE_OPEN_FILE, _image_filters(), func(path: String) -> void:
		var image := _load_image(path)
		if image == null:
			return
		var colors := Document.colors_of(image)
		if colors.is_empty():
			_show_error("%s has no opaque colors." % path.get_file())
			return
		_change("Palette Colors from Image", func() -> Variant:
			var at := _doc.add_row(-1, false) if _doc.color_count() > 0 or _doc.rows.size() > 1 else 0
			_doc.rows[at] = colors
			return Vector2i(0, at)))


# --- Menu ---

func _on_menu(id: int) -> void:
	match id:
		0:
			_pick_file("New Palette", EditorFileDialog.FILE_MODE_SAVE_FILE, _palette_filters(), func(path: String) -> void:
				create_palette(path, [PackedColorArray([Color8(20, 16, 30), Color8(100, 96, 120), Color8(240, 236, 220)])]))
		1, 2:
			_pick_file("Image to Take Colors From", EditorFileDialog.FILE_MODE_OPEN_FILE, _image_filters(), func(path: String) -> void:
				var image := _load_image(path)
				if image == null:
					return
				var colors := Document.colors_of(image)
				var rows: Array = [colors] if id == 1 else [colors, colors.duplicate()]
				var target := _free_path(path.get_basename() + ("_palette" if id == 1 else "_swap"), "png")
				create_palette(target, rows))
		3:
			_pick_file("Open Palette", EditorFileDialog.FILE_MODE_OPEN_FILE, _palette_filters(), open_palette)
		4:
			if _doc.path.is_empty():
				return
			_pick_file("Save Palette As", EditorFileDialog.FILE_MODE_SAVE_FILE, _palette_filters(), func(path: String) -> void:
				flush()
				create_palette(path, _doc.snapshot()))
		5:
			if not _doc.path.is_empty() and Engine.is_editor_hint():
				EditorInterface.get_file_system_dock().navigate_to_path(_doc.path)


func _pick_file(dialog_title: String, mode: EditorFileDialog.FileMode, filters: PackedStringArray, done: Callable) -> void:
	_dialog.title = dialog_title
	_dialog.file_mode = mode
	_dialog.filters = filters
	if not _doc.path.is_empty():
		_dialog.current_dir = _doc.path.get_base_dir()
	_dialog_done = done
	_dialog.popup_file_dialog()


static func _palette_filters() -> PackedStringArray:
	return PackedStringArray(["*.png ; PNG palette (any number of rows)", "*.hex ; Hex palette (one row)",
		"*.gpl ; GIMP / Aseprite palette (one row)", "*.pal ; JASC palette (one row)"])


static func _image_filters() -> PackedStringArray:
	var patterns := PackedStringArray()
	for extension in BitKilnBaker.IMAGE_EXTENSIONS:
		patterns.append("*." + extension)
	return PackedStringArray([", ".join(patterns) + " ; Images"])


func _load_image(path: String) -> Image:
	var image := BitKilnBaker.load_image_file(path)
	if image == null and ResourceLoader.exists(path):
		var texture := load(path) as Texture2D
		if texture != null:
			image = BitKilnBaker.load_texture_image(texture)
	if image == null:
		_show_error("Couldn't read %s." % path.get_file())
	return image


## [param base].[param extension], or base_2, base_3… when taken.
static func _free_path(base: String, extension: String) -> String:
	var path := "%s.%s" % [base, extension]
	var n := 2
	while FileAccess.file_exists(path):
		path = "%s_%d.%s" % [base, n, extension]
		n += 1
	return path


# --- Display ---

func _show_document(shown: bool) -> void:
	_editor.visible = shown
	_empty.visible = not shown
	_menu.get_popup().set_item_disabled(_menu.get_popup().get_item_index(4), not shown)
	_menu.get_popup().set_item_disabled(_menu.get_popup().get_item_index(5), not shown)
	if shown:
		_shape = PackedInt32Array()
		_refresh()
	else:
		_title.text = ""


## Updates the swatches, rebuilding them when rows or lengths changed.
func _refresh() -> void:
	var shape := PackedInt32Array()
	for row in _doc.rows:
		shape.append(row.size())
	if shape != _shape:
		_rebuild()
		_shape = shape
	else:
		for r in _swatches.size():
			for i in _swatches[r].size():
				var swatch: Swatch = _swatches[r][i]
				swatch.set_color(_doc.rows[r][i])
				swatch.set_selected(r == _row and i == _index)
	for r in _rows_box.get_child_count():
		var label := _rows_box.get_child(r).get_child(0) as Label
		label.text = _doc.row_label(r)
	_title.text = "%s  ·  %d %s, %d %s" % [_doc.path.get_file(), _doc.rows.size(), "row" if _doc.rows.size() == 1 else "rows",
		_doc.color_count(), "color" if _doc.color_count() == 1 else "colors"]
	_title.tooltip_text = _doc.path
	_update_buttons()
	_update_status()


func _rebuild() -> void:
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()
	_swatches.clear()
	for r in _doc.rows.size():
		var line := HBoxContainer.new()
		var label := Label.new()
		label.custom_minimum_size.x = 64.0
		label.modulate = Color(1, 1, 1, 0.7)
		label.mouse_filter = Control.MOUSE_FILTER_STOP
		label.tooltip_text = "Click to select this row"
		label.gui_input.connect(_on_row_label_input.bind(r))
		line.add_child(label)
		var flow := HFlowContainer.new()
		flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		flow.add_theme_constant_override(&"h_separation", 2)
		flow.add_theme_constant_override(&"v_separation", 2)
		line.add_child(flow)
		var row_swatches: Array = []
		for i in _doc.rows[r].size():
			var swatch := Swatch.new(self, r, i)
			swatch.set_color(_doc.rows[r][i])
			swatch.set_selected(r == _row and i == _index)
			flow.add_child(swatch)
			row_swatches.append(swatch)
		var add := Swatch.new(self, r, _doc.rows[r].size())
		add.is_add = true
		add.tooltip_text = "Add a color at the end of this row, or drop a color here"
		flow.add_child(add)
		_swatches.append(row_swatches)
		_rows_box.add_child(line)


func _on_row_label_input(event: InputEvent, row: int) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		_select(Vector2i(0 if not _doc.rows[row].is_empty() else -1, row))
		_refresh()


func _select(at: Vector2i) -> void:
	_row = clampi(at.y, -1, _doc.rows.size() - 1)
	_index = at.x if _row >= 0 and at.x >= 0 and at.x < _doc.rows[_row].size() else -1
	if _has_selection():
		_set_picker_color(_doc.rows[_row][_index])
	_picker.modulate.a = 1.0 if _has_selection() else 0.4
	_shape_picker.modulate.a = _picker.modulate.a


func _set_picker_color(color: Color) -> void:
	_picker.color = color
	# The square has no alpha: keep it on the hue of empty slots and see-through colors.
	_shape_picker.color = Color(color, 1.0)


## Selects a swatch (called by swatches).
func select_swatch(row: int, index: int) -> void:
	_select(Vector2i(index, row))
	_refresh()


func _has_selection() -> bool:
	return _row >= 0 and _row < _doc.rows.size() and _index >= 0 and _index < _doc.rows[_row].size()


func _update_buttons() -> void:
	var selected := _has_selection()
	for key in ["remove", "empty", "left", "right"]:
		(_buttons[key] as Button).disabled = not selected
	if selected:
		(_buttons["left"] as Button).disabled = _index == 0
		(_buttons["right"] as Button).disabled = _index >= _doc.rows[_row].size() - 1
		(_buttons["empty"] as Button).disabled = _doc.rows[_row][_index].a8 == 0


func _update_status() -> void:
	var problem := _doc.format_problem()
	if not problem.is_empty():
		_status.text = problem
	elif _has_selection():
		var c := _doc.rows[_row][_index]
		var where := "%s, color %d" % [_doc.row_label(_row), _index + 1]
		_status.text = "%s: %s" % [where, "empty slot" if c.a8 == 0 else "#%s  (%d, %d, %d%s)" % [c.to_html(c.a8 < 255), c.r8, c.g8, c.b8, ", alpha %d" % c.a8 if c.a8 < 255 else ""]]
	else:
		_status.text = "Click a color to edit it; drag colors to reorder them. Changes save as you go; Undo works as usual."
	if _doc.rows.size() == 2 and _doc.row_label(0) == "Find":
		_status.text += "  ·  Swap palette: each Find color becomes the Replace color under it."
	_status.modulate = Color(1, 1, 1, 0.7)


func _show_error(message: String) -> void:
	_status.text = message
	_status.modulate = Color(1.0, 0.55, 0.5)
	if _doc.path.is_empty():
		push_warning("BitKiln: " + message)


# --- Dropping files ---

func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	return _dropped_palette(data) != ""


func _drop_data(_at: Vector2, data: Variant) -> void:
	open_palette(_dropped_palette(data))


static func _dropped_palette(data: Variant) -> String:
	if not data is Dictionary or data.get("type") != "files":
		return ""
	for path: String in data.get("files", []):
		if path.get_extension().to_lower() in Document.EXTENSIONS:
			return path
	return ""


func _editor_icon(name: StringName) -> Texture2D:
	if not Engine.is_editor_hint():
		return null
	var theme := EditorInterface.get_editor_theme()
	return theme.get_icon(name, &"EditorIcons") if theme.has_icon(name, &"EditorIcons") else null


func _icon_path(file: String) -> String:
	return (get_script() as Script).resource_path.get_base_dir().path_join("../icons").path_join(file).simplify_path()


## One color of the palette: click to select, drag to move. The last one in a row adds colors.
class Swatch extends Control:
	var dock
	var row := 0
	var index := 0
	var is_add := false
	var _color := Color()
	var _selected := false
	var _drop_side := 0 # -1 left, 1 right while something is dragged over


	func _init(owner_dock, r: int, i: int) -> void:
		dock = owner_dock
		row = r
		index = i
		custom_minimum_size = Vector2(SWATCH, SWATCH)
		focus_mode = Control.FOCUS_CLICK
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


	func set_color(color: Color) -> void:
		_color = color
		tooltip_text = "Empty slot" if color.a8 == 0 else "#%s" % color.to_html(color.a8 < 255)
		queue_redraw()


	func set_selected(on: bool) -> void:
		_selected = on
		queue_redraw()


	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		var inner := rect.grow(-2.0)
		if is_add:
			draw_rect(inner, Color(1, 1, 1, 0.08))
			var mid := size / 2.0
			draw_line(mid - Vector2(6, 0), mid + Vector2(6, 0), Color(1, 1, 1, 0.6), 2.0)
			draw_line(mid - Vector2(0, 6), mid + Vector2(0, 6), Color(1, 1, 1, 0.6), 2.0)
		else:
			if _color.a8 < 255:
				# A checkerboard shows through empty and see-through colors.
				var cell := 6.0
				for y in ceili(inner.size.y / cell):
					for x in ceili(inner.size.x / cell):
						var square := Rect2(inner.position + Vector2(x, y) * cell, Vector2(cell, cell)).intersection(inner)
						draw_rect(square, Color(0.42, 0.42, 0.42) if (x + y) % 2 == 0 else Color(0.26, 0.26, 0.26))
			if _color.a8 > 0:
				draw_rect(inner, _color)
			else:
				draw_line(inner.position + Vector2(inner.size.x, 0), inner.position + Vector2(0, inner.size.y), Color(1, 0.4, 0.4, 0.8), 1.5)
		draw_rect(rect.grow(-0.5), Color(0, 0, 0, 0.6), false, 1.0)
		if _selected:
			draw_rect(rect.grow(-1.0), Color.WHITE, false, 2.0)
		if _drop_side != 0:
			var x := 1.0 if _drop_side < 0 else size.x - 1.0
			draw_line(Vector2(x, 0), Vector2(x, size.y), Color(0.4, 0.8, 1.0), 3.0)


	func _gui_input(event: InputEvent) -> void:
		var click := event as InputEventMouseButton
		if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			if is_add:
				dock.select_swatch(row, index - 1)
				dock._add_color_at_end(row)
			else:
				dock.select_swatch(row, index)
			accept_event()
			return
		var key := event as InputEventKey
		if key != null and key.pressed and not is_add:
			match key.keycode:
				KEY_DELETE, KEY_BACKSPACE:
					dock._remove_color()
				KEY_LEFT:
					dock.select_swatch(row, maxi(index - 1, 0))
				KEY_RIGHT:
					dock.select_swatch(row, mini(index + 1, dock._doc.rows[row].size() - 1))
				_:
					return
			accept_event()


	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_EXIT and _drop_side != 0:
			_drop_side = 0
			queue_redraw()
		elif what == NOTIFICATION_DRAG_END and _drop_side != 0:
			_drop_side = 0
			queue_redraw()


	func _get_drag_data(_at: Vector2) -> Variant:
		if is_add:
			return null
		var preview := ColorRect.new()
		preview.color = _color if _color.a8 > 0 else Color(0.3, 0.3, 0.3)
		preview.size = Vector2(SWATCH, SWATCH)
		set_drag_preview(preview)
		return {DRAG_KEY: Vector2i(index, row)}


	func _can_drop_data(at: Vector2, data: Variant) -> bool:
		if data is Dictionary and data.has(DRAG_KEY):
			var side := -1 if is_add or at.x < size.x / 2.0 else 1
			if side != _drop_side:
				_drop_side = side
				queue_redraw()
			return true
		return dock._can_drop_data(at, data)


	func _drop_data(at: Vector2, data: Variant) -> void:
		_drop_side = 0
		queue_redraw()
		if data is Dictionary and data.has(DRAG_KEY):
			var from: Vector2i = data[DRAG_KEY]
			var to := index if is_add or at.x < size.x / 2.0 else index + 1
			dock._move(from.y, from.x, row, to)
			return
		dock._drop_data(at, data)


## Adds a color at the end of [param row]: a copy of its last color.
func _add_color_at_end(row: int) -> void:
	var colors := _doc.rows[row]
	var color := colors[colors.size() - 1] if not colors.is_empty() and colors[colors.size() - 1].a8 > 0 else Color.WHITE
	var at := colors.size()
	_change("Add Palette Color", func() -> Variant:
		_doc.insert(row, at, color)
		return Vector2i(at, row))
