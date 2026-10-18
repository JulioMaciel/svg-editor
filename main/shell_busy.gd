class_name ShellBusy
extends RefCounted
## "Working..." feedback for the synchronous ops that can freeze the editor for seconds (Layer Outline, Simplify, Subtract,
## Fit, Grow / Hull / Bridge). They run on the main thread, so without this the status line only speaks AFTER the freeze and
## the app looks hung. `run` puts the label on the status line and a busy cursor up, waits ONE frame so both are actually
## drawn, then runs the op. Headless (the tests) there is nothing to draw: the op runs at once, so a caller can still read its
## result right after the call. A second call while one is pending is dropped (a double-clicked Apply).

static var enabled: bool = DisplayServer.get_name() != "headless"
static var _active: bool = false
static var slow_ms: int = 250  ## an op at least this long (ms) leaves a `[slow]` line in the session log


## `status` is the controller's `status_message` signal. Callers `await` it so a coroutine-aware caller can follow the op.
static func run(owner: Node, label: String, status: Signal, work: Callable) -> void:
	if _active:
		return
	if not enabled or owner == null or not owner.is_inside_tree():
		_timed(label, work)
		return
	_active = true
	status.emit(label)
	Input.set_default_cursor_shape(Input.CURSOR_BUSY)
	await owner.get_tree().process_frame
	_timed(label, work)
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	_active = false


## Runs `work`, logging `[slow] <label> ms=N` when it took `slow_ms` or more -- which op froze the UI, without a repro.
static func _timed(label: String, work: Callable) -> void:
	var t0 := Time.get_ticks_msec()
	work.call()
	var ms := Time.get_ticks_msec() - t0
	if ms >= slow_ms:
		DebugLog.line("[slow] %s ms=%d" % [label.replace(": working", "").trim_suffix("..."), ms])
