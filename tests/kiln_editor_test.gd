@tool
extends Node
## Base for tests that run inside a headless editor: [method check] what should hold in
## [method run], which may await. tests/editor_runner runs them.

const PLUGIN := "bitkiln"

var failures := 0


func run() -> void:
	pass


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)


func wait(count := 1) -> void:
	for i in count:
		await get_tree().process_frame


## Waits until [param done] returns true, for at most [param limit] frames. Returns whether it did.
func until(done: Callable, limit := 600) -> bool:
	for i in limit:
		if done.call():
			return true
		await get_tree().process_frame
	return done.call()


func filesystem() -> EditorFileSystem:
	return EditorInterface.get_resource_filesystem()


## Writes a PNG and has the editor import it.
func import_png(path: String, image: Image) -> Texture2D:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	image.save_png(path)
	filesystem().scan()
	await until(func() -> bool: return not filesystem().is_scanning() and ResourceLoader.exists(path))
	await wait(5)
	return load(path)


static func solid(w: int, h: int, color: Color) -> Image:
	var image := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return image


## BitKiln's own plugin node, whose _library and _dock the tests look into.
func kiln() -> EditorPlugin:
	for node in get_tree().root.find_children("*", "EditorPlugin", true, false):
		var script := node.get_script() as Script
		if script != null and script.resource_path == "res://addons/bitkiln/plugin.gd":
			return node
	return null


## Saves [param recipe] at [param path] and lists it, as the FileSystem menu does.
func add_recipe(recipe: BitKilnRecipe, path: String) -> BitKilnRecipe:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	ResourceSaver.save(recipe, path)
	filesystem().update_file(path)
	recipe.take_over_path(path)
	kiln()._library.add_recipe_path(path)
	return recipe


## Saves [param image] over the PNG at [param path], as another program would, and has the
## editor notice.
func reimport(path: String, image: Image) -> void:
	image.save_png(path)
	filesystem().update_file(path)
	filesystem().reimport_files(PackedStringArray([path]))
