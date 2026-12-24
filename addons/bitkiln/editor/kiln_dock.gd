@tool
extends EditorDock
## The BitKiln dock: every recipe in the project with its bake status, a live preview of
## the selected one (any source, variant, layer, number of ops or output) beside an
## animation player for sheets, its output files, import checks and the bake log. Recipes
## themselves are edited in the Inspector; the preview follows every change.

const Library := preload("kiln_library.gd")
const Preview := preload("kiln_preview.gd")
const PaneRow := preload("pane_row.gd")

enum Layer { COLOR, NORMAL, LIT }

const PREVIEW_DELAY := 0.12
## How often the shown recipe is checked for edits the editor doesn't report (sub-resources
## edited in place, gradient and curve editors).
const WATCH_INTERVAL := 0.3
const AS_OUTPUT := 1000 # ops menu ids from here: preview as output (id - AS_OUTPUT)
var _plugin: EditorPlugin
var _library: Library
var _recipe: BitKilnRecipe
var _contexts: Array[BitKilnContext] = []

var _split: SplitContainer
var _filter: LineEdit
var _tree: Tree
var _bake_all: Button
var _log_button: Button
var _log_popup: PopupPanel
var _log: RichTextLabel
var _source_pick: OptionButton
var _variant: OptionButton
var _layer: OptionButton
var _view: OptionButton
var _ops: OptionButton
var _show_player: Button
var _grid: Button
var _zoom_label: Label
var _bake: Button
var _outputs: MenuButton
var _panes: PaneRow
var _sheet_pane: Control
var _preview: Preview
var _placeholder: Label
var _player_pane: VBoxContainer
var _player: Preview
var _play_bar: HBoxContainer
var _play: Button
var _frame_slider: HSlider
var _frame_label: Label
var _fps: SpinBox
var _issues: VBoxContainer
var _info: Label
var _status_icon: TextureRect
var _status: Label

var _frame := 0 # the frame the player shows
var _updating := false # setting controls from code, not the user
var _autoplay := true # play when a sheet first shows up, until the user pauses
var _synced_fps := 0.0 # the recipe's speed the fps box was last set to
var _play_timer := Timer.new()
var _timer := Timer.new()
var _watch := Timer.new()
var _signature := ""


func setup(plugin: EditorPlugin, library: Library) -> void:
	_plugin = plugin
	_library = library
	title = "BitKiln"
	_set_dock_icon(self, "bitkiln.svg")
	layout_key = "bitkiln"
	default_slot = DOCK_SLOT_BOTTOM
	available_layouts = DOCK_LAYOUT_ALL

	_timer.one_shot = true
	_timer.wait_time = PREVIEW_DELAY
	_timer.timeout.connect(_update_preview)
	add_child(_timer)
	_watch.wait_time = WATCH_INTERVAL
	_watch.autostart = true
	_watch.timeout.connect(_check_for_edits)
	add_child(_watch)
	_play_timer.wait_time = 0.1
	_play_timer.timeout.connect(func() -> void: _show_frame(_frame + 1))
	add_child(_play_timer)

	_split = SplitContainer.new()
	_split.custom_minimum_size.y = 240.0
	add_child(_split)
	_split.add_child(_build_list())
	_split.add_child(_build_main())

	_library.recipes_changed.connect(refresh_list)
	_library.baked.connect(_on_baked)
	refresh_list()
	_show_recipe(null)


## Side docks are tall: the recipe list goes on top, the panes stack under it.
func _update_layout(layout: int) -> void:
	if _split != null:
		_split.vertical = layout == DOCK_LAYOUT_VERTICAL


func _build_list() -> Control:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(180.0, 120.0)
	_filter = LineEdit.new()
	_filter.placeholder_text = "Filter recipes"
	_filter.clear_button_enabled = true
	_filter.right_icon = _icon("Search")
	_filter.text_changed.connect(func(_text: String) -> void: refresh_list())
	box.add_child(_filter)
	_tree = Tree.new()
	_tree.hide_root = true
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.item_selected.connect(_on_item_selected)
	_tree.item_activated.connect(func() -> void:
		var item := _tree.get_selected()
		if item != null:
			EditorInterface.edit_resource(_library.load_recipe(item.get_metadata(0))))
	box.add_child(_tree)
	var footer := HBoxContainer.new()
	box.add_child(footer)
	_bake_all = Button.new()
	_bake_all.text = "Bake All Stale"
	_bake_all.icon = _icon("Reload")
	_bake_all.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bake_all.clip_text = true
	_bake_all.tooltip_text = "Bake every recipe whose source, ops or outputs changed since it was last baked"
	_bake_all.pressed.connect(_bake_stale)
	footer.add_child(_bake_all)
	_log_button = Button.new()
	_log_button.text = "Log"
	_log_button.tooltip_text = "Bake log"
	_log_button.pressed.connect(_show_log)
	footer.add_child(_log_button)
	_log_popup = PopupPanel.new()
	_log = RichTextLabel.new()
	_log.custom_minimum_size = Vector2(560.0, 240.0)
	_log.scroll_following = true
	_log.selection_enabled = true
	_log.context_menu_enabled = true
	_log_popup.add_child(_log)
	box.add_child(_log_popup)
	return box


func _show_log() -> void:
	_log_button.icon = null
	var at := _log_button.get_screen_position() + Vector2(0.0, -248.0)
	_log_popup.popup(Rect2i(Vector2i(at), Vector2i(560, 240)))


func _build_main() -> Control:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.custom_minimum_size = Vector2(260.0, 160.0)
	box.add_child(_build_toolbar())

	_panes = PaneRow.new()
	_panes.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_panes)
	var background := EditorInterface.get_editor_theme().get_color(&"dark_color_2", &"Editor")
	_sheet_pane = Control.new()
	_sheet_pane.clip_contents = true
	_sheet_pane.custom_minimum_size = Vector2(96.0, 64.0)
	_panes.add_child(_sheet_pane)
	_preview = Preview.new()
	_preview.background = background
	_preview.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview.zoom_changed.connect(func(zoom: int) -> void: _zoom_label.text = "%d×" % zoom)
	_preview.frame_clicked.connect(func(index: int) -> void:
		_set_playing(false)
		_show_frame(index))
	_preview.gui_input.connect(_on_preview_input)
	_sheet_pane.add_child(_preview)
	_placeholder = Label.new()
	_placeholder.set_anchors_preset(Control.PRESET_FULL_RECT)
	_placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_placeholder.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_placeholder.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_placeholder.modulate = Color(1, 1, 1, 0.6)
	_sheet_pane.add_child(_placeholder)
	_panes.add_child(_build_player(background))

	_issues = VBoxContainer.new()
	box.add_child(_issues)
	var footer := HBoxContainer.new()
	box.add_child(footer)
	_info = Label.new()
	_info.modulate = Color(1, 1, 1, 0.7)
	_info.clip_text = true
	_info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info.mouse_filter = Control.MOUSE_FILTER_PASS
	footer.add_child(_info)
	_status_icon = TextureRect.new()
	_status_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	footer.add_child(_status_icon)
	_status = Label.new()
	_status.mouse_filter = Control.MOUSE_FILTER_PASS
	footer.add_child(_status)
	_zoom_label.text = "%d×" % _preview.zoom
	return box


## What's shown on the left, how to view it on the right; wraps when the dock is narrow.
func _build_toolbar() -> Control:
	var bar := HFlowContainer.new()
	var what := HBoxContainer.new()
	bar.add_child(what)
	_source_pick = _option(what, [], "Source to show (every source is baked)")
	_variant = _option(what, [], "Variant to show (palette swaps make one per palette)")
	_ops = _option(what, [], "Preview the result after only the first ops, or as one of the outputs that leave ops out")
	_layer = _option(what, ["Color", "Normal", "Lit"], "Layer: the colors, the normal map, or the colors lit by a light that follows the mouse")
	_view = _option(what, ["Result", "Source", "Side by Side"], "Show the result, the source, or both")
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	var how := HBoxContainer.new()
	bar.add_child(how)
	_show_player = Button.new()
	_show_player.icon = _icon("Animation")
	_show_player.toggle_mode = true
	_show_player.button_pressed = true
	_show_player.flat = true
	_show_player.tooltip_text = "Show the animation player next to the sheet"
	_show_player.toggled.connect(func(_on: bool) -> void: _update_player())
	how.add_child(_show_player)
	_grid = Button.new()
	_grid.icon = _icon("Grid")
	_grid.toggle_mode = true
	_grid.button_pressed = true
	_grid.flat = true
	_grid.tooltip_text = "Show the frame grid"
	_grid.toggled.connect(func(on: bool) -> void: _preview.show_grid = on)
	how.add_child(_grid)
	_add_tool_button(how, "ZoomLess", "Zoom out", func() -> void: _preview.zoom_by(-1))
	_zoom_label = Label.new()
	_zoom_label.custom_minimum_size.x = 32.0
	_zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	how.add_child(_zoom_label)
	_add_tool_button(how, "ZoomMore", "Zoom in", func() -> void: _preview.zoom_by(1))
	_add_tool_button(how, "DistractionFree", "Zoom to fit", func() -> void:
		_preview.fit()
		_player.fit())
	how.add_child(VSeparator.new())
	_bake = Button.new()
	_bake.text = "Bake"
	_bake.icon = _icon("ImageTexture")
	_bake.tooltip_text = "Write this recipe's outputs"
	_bake.pressed.connect(func() -> void:
		if _recipe != null:
			_library.bake(_recipe))
	how.add_child(_bake)
	_outputs = MenuButton.new()
	_outputs.icon = _icon("Folder")
	_outputs.flat = false
	_outputs.tooltip_text = "Open this recipe's output files"
	_outputs.about_to_popup.connect(_fill_outputs_menu)
	_outputs.get_popup().id_pressed.connect(_on_output_chosen)
	how.add_child(_outputs)
	return bar


## The animation player: one frame at a time, fitted to its own pane, with its controls
## right under it.
func _build_player(background: Color) -> Control:
	_player_pane = VBoxContainer.new()
	_player_pane.add_theme_constant_override(&"separation", 2)
	_player_pane.visible = false
	_player = Preview.new()
	_player.background = background
	_player.show_grid = false
	_player.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_player.custom_minimum_size.y = 48.0
	_player.gui_input.connect(_on_preview_input)
	_player_pane.add_child(_player)

	_play_bar = HBoxContainer.new()
	_play_bar.add_theme_constant_override(&"separation", 2)
	_player_pane.add_child(_play_bar)
	_play = Button.new()
	_play.icon = _icon("Play")
	_play.flat = true
	_play.tooltip_text = "Play / pause (Space)"
	_play.pressed.connect(func() -> void: _set_playing(_play_timer.is_stopped()))
	_play_bar.add_child(_play)
	_add_tool_button(_play_bar, "PagePrevious", "Previous frame (Left)", func() -> void:
		_set_playing(false)
		_show_frame(_frame - 1))
	_add_tool_button(_play_bar, "PageNext", "Next frame (Right)", func() -> void:
		_set_playing(false)
		_show_frame(_frame + 1))
	_frame_slider = HSlider.new()
	_frame_slider.step = 1.0
	_frame_slider.custom_minimum_size.x = 48.0
	_frame_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_frame_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_frame_slider.value_changed.connect(func(value: float) -> void:
		if not _updating:
			_set_playing(false)
			_show_frame(int(value)))
	_play_bar.add_child(_frame_slider)
	_frame_label = Label.new()
	_frame_label.custom_minimum_size.x = 40.0
	_frame_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_frame_label.mouse_filter = Control.MOUSE_FILTER_PASS
	_play_bar.add_child(_frame_label)
	_fps = SpinBox.new()
	_fps.min_value = 1.0
	_fps.max_value = 60.0
	_fps.value = 10.0
	_fps.suffix = "fps"
	_fps.step = 0.5
	_fps.select_all_on_focus = true
	_fps.tooltip_text = "Playback speed. Follows the recipe's animation (its op's or Sprite Frames output's fps); change it here to try another speed."
	_fps.value_changed.connect(func(value: float) -> void:
		_play_timer.wait_time = 1.0 / value
		_update_frame_label())
	_play_bar.add_child(_fps)
	return _player_pane


## Space plays or pauses, Left and Right step through the frames.
func _on_preview_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or not _player_pane.visible:
		return
	match key.keycode:
		KEY_SPACE:
			_set_playing(_play_timer.is_stopped())
		KEY_LEFT, KEY_RIGHT:
			_set_playing(false)
			_show_frame(_frame + (1 if key.keycode == KEY_RIGHT else -1))
		_:
			return
	get_viewport().set_input_as_handled()


func _set_playing(on: bool) -> void:
	if on and _player_pane.visible:
		_play_timer.start()
	else:
		_play_timer.stop()
	if _play_timer.is_stopped() and not on:
		_autoplay = false
	_play.icon = _icon("Pause" if not _play_timer.is_stopped() else "Play")


## Shows frame [param index] (wrapping around) in the player, and outlines it on the sheet.
func _show_frame(index: int) -> void:
	var count := _preview.get_frame_count()
	if count <= 1:
		return
	_frame = posmod(index, count)
	_player.frame = _frame
	_preview.highlight = _frame if _player_pane.visible else -1
	_frame_slider.set_value_no_signal(_frame)
	_update_frame_label()


func _update_frame_label() -> void:
	var count := _preview.get_frame_count()
	_frame_label.text = "%d/%d" % [_frame + 1, count]
	_frame_label.tooltip_text = "Frame %d of %d: %.2f s at %s fps" % [_frame + 1, count, count / _fps.value, _fps.value]


## Shows the player when the result has frames, and sizes the panes to what they show.
func _update_player() -> void:
	var count := _preview.get_frame_count()
	var show := count > 1 and _show_player.button_pressed
	_show_player.visible = count > 1
	_player_pane.visible = show
	_updating = true
	_frame_slider.max_value = maxi(count - 1, 0)
	_updating = false
	_sheet_pane.set_meta(&"content", _preview.content_size())
	if show:
		_show_frame(_frame)
		_player_pane.set_meta(&"content", _player.content_size()) # one frame
		_player_pane.set_meta(&"extra", Vector2(0.0, _play_bar.get_combined_minimum_size().y + 2.0))
		if _autoplay and _play_timer.is_stopped():
			_set_playing(true)
	else:
		_preview.highlight = -1
		_play_timer.stop()
		_play.icon = _icon("Play")
	_panes.queue_sort()


## Sets the fps box to the speed of the recipe's animation when that speed changes, keeping
## a speed typed in the box until then.
func _sync_fps() -> void:
	if _recipe == null:
		return
	var animated: BitKilnOutput = null
	for output in _recipe.outputs:
		if output != null and output.kind in [BitKilnOutput.Kind.SPRITE_FRAMES, BitKilnOutput.Kind.GIF]:
			animated = output
			break
	var recipe_fps := _recipe.get_fps(animated)
	if not is_equal_approx(recipe_fps, _synced_fps):
		_synced_fps = recipe_fps
		_fps.value = recipe_fps


## Shows [param recipe] (when it's a saved recipe or null) and makes the dock visible.
func edit(recipe: BitKilnRecipe) -> void:
	if recipe != _recipe:
		_show_recipe(recipe)
	make_visible()


## The recipe shown in the dock, or null.
func get_recipe() -> BitKilnRecipe:
	return _recipe


## Something in the editor changed (an Inspector edit, undo, redo): preview again shortly.
func queue_preview() -> void:
	if _recipe != null:
		_timer.start()


## Catches every edit of the shown recipe, including ones the editor sends no signal for.
func _check_for_edits() -> void:
	if _recipe == null or not is_visible_in_tree():
		return
	var signature := BitKilnBaker.edit_signature(_recipe)
	if signature != _signature:
		_signature = signature
		queue_preview()
		refresh_list() # the recipe's status icon


func refresh_list() -> void:
	if _tree == null:
		return
	var filter := _filter.text.strip_edges()
	_tree.clear()
	var root := _tree.create_item()
	for path in _library.get_recipe_paths():
		if not filter.is_empty() and not filter.is_subsequence_ofn(path.get_file()):
			continue
		var item := _tree.create_item(root)
		item.set_text(0, path.get_file().get_basename())
		item.set_tooltip_text(0, path)
		item.set_metadata(0, path)
		var recipe := _library.load_recipe(path)
		if recipe != null:
			_set_status_icon(item, _library.get_status(recipe))
		else:
			item.set_icon(0, _icon("StatusError"))
			item.set_tooltip_text(0, path + "\nCouldn't load it: a file it uses is missing or broken. See the Output panel.")
		if _recipe != null and path == _recipe.resource_path:
			item.select(0)
	_update_status()


func _show_recipe(recipe: BitKilnRecipe) -> void:
	_recipe = recipe
	_synced_fps = 0.0
	_frame = 0
	_autoplay = true
	_signature = BitKilnBaker.edit_signature(recipe) if recipe != null else ""
	_contexts.clear()
	_variant.clear()
	_source_pick.clear()
	_rebuild_ops()
	_bake.disabled = recipe == null
	_outputs.disabled = recipe == null
	if recipe == null:
		_clear_preview("Select a recipe, or right-click an image in the FileSystem dock and choose New BitKiln Recipe (or a folder for a blank canvas to draw on).")
		_source_pick.visible = false
		_variant.visible = false
		_update_status()
		return
	_update_preview(true)
	_update_status()


func _clear_preview(message: String) -> void:
	_preview.set_images(null, null, null, Vector2i.ONE, Vector2i.ONE, true)
	_player.set_images(null, null, null, Vector2i.ONE, Vector2i.ONE, true)
	_update_player()
	_placeholder.text = message
	_placeholder.visible = true
	_info.text = ""
	_info.tooltip_text = ""


func _update_preview(refit := false) -> void:
	if _recipe == null:
		return
	_rebuild_ops()
	_rebuild_sources()
	var source_index := maxi(_source_pick.selected, 0)
	var id := _ops.get_selected_id() if _ops.selected > 0 else -1
	var op_count := id if id >= 0 and id < AS_OUTPUT else -1
	var skip: Array[BitKilnOp] = []
	if id >= AS_OUTPUT and id - AS_OUTPUT < _recipe.outputs.size() and _recipe.outputs[id - AS_OUTPUT] != null:
		skip = _recipe.outputs[id - AS_OUTPUT].skip_ops
	_sync_fps()
	var started := Time.get_ticks_usec()
	_contexts = BitKilnBaker.run(_recipe, op_count, source_index, skip)
	var elapsed := (Time.get_ticks_usec() - started) / 1000.0
	if _contexts.is_empty():
		_clear_preview("Couldn't read %s." % _recipe.get_naming_path(source_index))
		return
	_placeholder.visible = false

	var previous := _variant.get_item_text(_variant.selected) if _variant.selected >= 0 else ""
	_variant.clear()
	var selected := 0
	for i in _contexts.size():
		var variant_name := _contexts[i].variant
		_variant.add_item(variant_name if not variant_name.is_empty() else "Main")
		if _variant.get_item_text(i) == previous:
			selected = i
	_variant.select(selected)
	_variant.visible = _contexts.size() > 1

	var context := _contexts[selected]
	var layer := _layer.selected
	var normal := context.get_layer(BitKilnContext.NORMAL)
	var shown := (normal if layer == Layer.NORMAL and normal != null else context.color).to_texture()
	var normal_texture := normal.to_texture() if normal != null else null
	var source := BitKilnBaker.load_source(_recipe, source_index)
	for preview: Preview in [_preview, _player]:
		preview.lit = layer == Layer.LIT
	_preview.view = _view.selected
	_preview.set_images(ImageTexture.create_from_image(source) if source != null else null, shown,
		normal_texture, _source_grid(source), context.frames, refit)
	_player.set_images(null, shown, normal_texture, Vector2i.ONE, context.frames, refit)
	_update_player()

	var notes := PackedStringArray()
	notes.append(_recipe.resource_path.get_file().get_basename() if not _recipe.resource_path.is_empty() else "Unsaved recipe")
	notes.append("%d×%d" % [context.width, context.height])
	if context.frames != Vector2i.ONE:
		notes.append("%d×%d frames of %d×%d" % [context.frames.x, context.frames.y, context.frame_size.x, context.frame_size.y])
	notes.append("%d colors" % context.color.get_colors().size())
	if layer != Layer.COLOR and normal == null:
		notes.append("no normal map: add a BitKilnNormalMap op")
	notes.append("%.1f ms" % elapsed)
	_info.text = "  ·  ".join(notes)
	_info.tooltip_text = "\n".join(context.warnings)
	if not context.warnings.is_empty():
		_info.text += "  ·  ⚠ %d" % context.warnings.size()
	_update_status()


func _rebuild_ops() -> void:
	var previous := _ops.get_selected_id() if _ops.selected >= 0 else -1
	_ops.clear()
	_ops.add_item("All Ops", -1)
	if _recipe != null:
		for i in _recipe.ops.size():
			var op := _recipe.ops[i]
			var op_name := _op_name(op)
			_ops.add_item("Up to %d: %s" % [i + 1, op_name], i + 1)
		var first_output := true
		for i in _recipe.outputs.size():
			var output := _recipe.outputs[i]
			if output == null or output.skip_ops.is_empty():
				continue
			if first_output:
				_ops.add_separator()
				first_output = false
			_ops.add_item("As Output %d: %s" % [i + 1, output.path.get_file()], AS_OUTPUT + i)
	var index := _ops.get_item_index(previous)
	_ops.select(index if index >= 0 else 0)
	_ops.visible = _recipe != null and not _recipe.ops.is_empty()


func _rebuild_sources() -> void:
	var previous := _source_pick.selected
	_source_pick.clear()
	if _recipe == null:
		return
	for i in _recipe.get_run_count():
		var source := _recipe.get_source(i)
		_source_pick.add_item(source.resource_path.get_file() if source != null else "Blank Canvas")
	_source_pick.select(clampi(previous, 0, _source_pick.item_count - 1))
	_source_pick.visible = _source_pick.item_count > 1


## The frame grid the recipe uses for [param source].
func _source_grid(source: Image) -> Vector2i:
	if source != null and _recipe.auto_frames:
		return BitKilnSheet.guess_frames(source)
	return _recipe.frames


func _fill_outputs_menu() -> void:
	var popup := _outputs.get_popup()
	popup.clear()
	if _recipe == null:
		return
	var files := _library.get_output_files(_recipe)
	var baked := not files.is_empty()
	if not baked:
		files = BitKilnBaker.planned_files(_recipe)
	for i in files.size():
		var path := files[i]
		var exists := FileAccess.file_exists(path)
		popup.add_icon_item(_icon("ImageTexture" if path.get_extension() == "png" else "Object"),
			path.trim_prefix("res://") + ("" if exists else "  (not baked)"), i)
		popup.set_item_metadata(popup.item_count - 1, path)
		popup.set_item_disabled(popup.item_count - 1, not exists)
		popup.set_item_tooltip(popup.item_count - 1, "Select it in the FileSystem dock and open it")
	if files.is_empty():
		popup.add_item("No outputs", -2)
		popup.set_item_disabled(0, true)
		return
	popup.add_separator()
	popup.add_icon_item(_icon("Filesystem"), "Show Folder in File Manager", -1)
	popup.set_item_metadata(popup.item_count - 1, files[0])


func _on_output_chosen(id: int) -> void:
	var popup := _outputs.get_popup()
	var path: String = popup.get_item_metadata(popup.get_item_index(id))
	if id == -1:
		OS.shell_show_in_file_manager(ProjectSettings.globalize_path(path))
		return
	EditorInterface.get_file_system_dock().navigate_to_path(path)
	if path.get_extension() == "gif":
		OS.shell_open(ProjectSettings.globalize_path(path)) # Godot doesn't show GIFs: open the system viewer
	elif ResourceLoader.exists(path):
		EditorInterface.edit_resource(load(path))


func _update_status() -> void:
	for child in _issues.get_children():
		child.queue_free()
	_status.tooltip_text = ""
	if _recipe == null:
		_status.text = ""
		_status_icon.texture = null
		return
	if _recipe.resource_path.is_empty() or "::" in _recipe.resource_path:
		_status.text = "Save as its own .tres to bake"
		_status_icon.texture = _icon("StatusWarning")
		_bake.disabled = true
		return
	_bake.disabled = false
	var status := _library.get_status(_recipe)
	_status_icon.texture = _icon({Library.Status.BAKED: "StatusSuccess", Library.Status.ERROR: "StatusError"}.get(status, "StatusWarning"))
	match status:
		Library.Status.NEVER:
			_status.text = "Not baked yet"
		Library.Status.BAKED:
			_status.text = "Up to date"
		Library.Status.STALE:
			_status.text = "Changed since the last bake"
			if _recipe.auto_bake:
				_status.tooltip_text = "Bakes when the source is reimported."
		Library.Status.ERROR:
			var problem := BitKilnBaker.load_problem(_recipe.resource_path)
			_status.text = "The last bake failed" if problem.is_empty() else "Can't bake"
			_status.tooltip_text = problem if not problem.is_empty() else "See the bake log (the button under the recipe list)."
	for issue in _library.get_import_issues(_recipe):
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = issue.message
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.modulate = EditorInterface.get_editor_theme().get_color(&"warning_color", &"Editor")
		row.add_child(label)
		var fix := Button.new()
		fix.text = "Fix"
		var callback: Callable = issue.fix
		fix.pressed.connect(func() -> void:
			callback.call()
			_update_status.call_deferred())
		row.add_child(fix)
		_issues.add_child(row)


func _on_baked(recipe_path: String, result: BitKilnBaker.Result) -> void:
	var theme := EditorInterface.get_editor_theme()
	var time := Time.get_time_string_from_system()
	var head := "[color=#%s]%s[/color] %s: " % [theme.get_color(&"font_disabled_color", &"Editor").to_html(false), time,
		recipe_path.get_file()]
	if result.ok:
		var written := result.written.size()
		_log.append_text(head + ("%d file%s written" % [written, "" if written == 1 else "s"] if written > 0 else "up to date") + "\n")
	for error in result.errors:
		_log.append_text("%s[color=#%s]%s[/color]\n" % [head, theme.get_color(&"error_color", &"Editor").to_html(false), error])
		_log_button.icon = _icon("StatusError")
	for warning in result.warnings:
		_log.append_text("%s[color=#%s]%s[/color]\n" % [head, theme.get_color(&"warning_color", &"Editor").to_html(false), warning])
	refresh_list()
	queue_preview()


func _bake_stale() -> void:
	for path in _library.get_recipe_paths():
		var recipe := _library.load_recipe(path)
		if recipe == null:
			var broken := BitKilnBaker.Result.new()
			broken.errors.append("Couldn't load the recipe: a file it uses is missing or broken.")
			_on_baked(path, broken)
		elif _library.get_status(recipe) != Library.Status.BAKED:
			await _library.bake(recipe)


func _on_item_selected() -> void:
	var item := _tree.get_selected()
	if item == null:
		return
	var recipe := _library.load_recipe(item.get_metadata(0))
	if recipe != _recipe:
		_show_recipe(recipe)


func _option(parent: Control, items: Array, tooltip: String) -> OptionButton:
	var option := OptionButton.new()
	option.tooltip_text = tooltip
	option.fit_to_longest_item = false
	for item: String in items:
		option.add_item(item)
	option.item_selected.connect(func(_index: int) -> void: _update_preview())
	parent.add_child(option)
	return option


func _add_tool_button(parent: Control, icon_name: String, tooltip: String, callback: Callable) -> void:
	var button := Button.new()
	button.icon = _icon(icon_name)
	button.flat = true
	button.tooltip_text = tooltip
	button.pressed.connect(callback)
	parent.add_child(button)


func _set_status_icon(item: TreeItem, status: Library.Status) -> void:
	match status:
		Library.Status.BAKED:
			item.set_icon(0, _icon("StatusSuccess"))
			item.set_tooltip_text(0, item.get_tooltip_text(0) + "\nUp to date")
		Library.Status.STALE, Library.Status.NEVER:
			item.set_icon(0, _icon("StatusWarning"))
			item.set_tooltip_text(0, item.get_tooltip_text(0) + ("\nNot baked yet" if status == Library.Status.NEVER else "\nChanged since the last bake"))
		Library.Status.ERROR:
			item.set_icon(0, _icon("StatusError"))
			item.set_tooltip_text(0, item.get_tooltip_text(0) + "\nThe last bake failed, or a file the recipe uses is missing")


static func _op_name(op: BitKilnOp) -> String:
	if op == null:
		return "(empty)"
	var script := op.get_script() as Script
	var class_name_ := script.get_global_name() if script != null else &""
	var text := String(class_name_).trim_prefix("BitKiln").capitalize() if not class_name_.is_empty() else op.get_class()
	return text + ("" if op.enabled else " (off)")


func _icon(icon_name: String) -> Texture2D:
	var theme := EditorInterface.get_editor_theme()
	return theme.get_icon(icon_name, &"EditorIcons") if theme.has_icon(icon_name, &"EditorIcons") else null


## Loaded (not preloaded) so a freshly pulled icon that isn't imported yet can't break the plugin.
static func _set_dock_icon(dock: EditorDock, file: String) -> void:
	var path: String = (dock.get_script() as Script).resource_path.get_base_dir().path_join("../icons").path_join(file).simplify_path()
	if ResourceLoader.exists(path):
		dock.dock_icon = load(path)
		dock.force_show_icon = true
