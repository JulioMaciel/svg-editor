class_name ShellBusy
extends RefCounted
## "Working..." feedback for the synchronous ops that can freeze the editor for seconds (Layer Outline, Simplify, Subtract,
## Fit, Grow / Hull / Bridge). They run on the main thread, so without this the status line only speaks AFTER the freeze and
## the app looks hung. `run` puts the label on the status line and a busy cursor up, waits ONE frame so both are actually
## drawn, then runs the op. Headless (the tests) there is nothing to draw: the op runs at once, so a caller can still read its
## result right after the call. A second call while one is pending is dropped (a double-clicked Apply).

static var enabled: bool = DisplayServer.get_name() != "headless"
static var _active: bool = false


## `status` is the controller's `status_message` signal. Callers `await` it so a coroutine-aware caller can follow the op.
static func run(owner: Node, label: String, status: Signal, work: Callable) -> void:
	if _active:
		return
	if not enabled or owner == null or not owner.is_inside_tree():
		work.call()
		return
	_active = true
	status.emit(label)
	Input.set_default_cursor_shape(Input.CURSOR_BUSY)
	await owner.get_tree().process_frame
	work.call()
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	_active = false
