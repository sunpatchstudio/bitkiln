@tool
extends EditorPlugin
## Runs the test named by the BITKILN_TEST environment variable once the editor is ready,
## then quits. Only tests/run.sh enables this plugin.


func _enter_tree() -> void:
	_run.call_deferred()


func _run() -> void:
	var name := OS.get_environment("BITKILN_TEST")
	if name.is_empty():
		return
	var filesystem := EditorInterface.get_resource_filesystem()
	for i in 30:
		await get_tree().process_frame
	while filesystem.is_scanning():
		await get_tree().process_frame
	var test: Node = (load("res://tests/%s.gd" % name) as Script).new()
	add_child(test)
	await test.run()
	print("FAILURES: ", test.failures)
	test.free()
	get_tree().quit()
