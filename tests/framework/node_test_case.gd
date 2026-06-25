extends "res://tests/framework/settings_test_case.gd"
## Base for suites exercising Node-based controllers / UI. Inherits Settings isolation and adds a
## helper to mount a Node in the scene tree (so its _ready runs) with automatic teardown.

var _tracked_nodes: Array[Node] = []


## Mounts `node` under the test runner (triggers _enter_tree/_ready synchronously) and tracks it
## for cleanup. Adds to the runner node, NOT the Window root — the root is blocked ("busy setting
## up children") while the runner's _ready is executing, so add_child to it would fail.
func _mount(node: Node) -> Node:
	var host: Node = Engine.get_meta(&"svg_test_host")
	host.add_child(node)
	_tracked_nodes.append(node)
	return node


func after_test() -> void:
	for n in _tracked_nodes:
		if is_instance_valid(n):
			n.free()
	_tracked_nodes.clear()
	super.after_test()
