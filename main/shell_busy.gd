class_name ShellBusy
extends RefCounted
## "Working..." feedback for the synchronous ops that can freeze the editor for seconds (Layer Outline, Simplify, Subtract,
## Fit, Grow / Hull / Bridge). They run on the main thread, so without this the status line only speaks AFTER the freeze and
## the app looks hung. `run` puts the label on the status line and a busy cursor up, waits ONE frame so both are actually
## drawn, then runs the op. Headless (the tests) there is nothing to draw: the op runs at once, so a caller can still read its
## result right after the call. A second call while one is pending is dropped (a double-clicked Apply) -- and says so on the
## status line instead of silently doing nothing. `indicator` is the status bar's "processing" pill (`StatusBar.set_busy`): it
## shows the label for the length of the op. The UI cannot animate while the main thread is inside the op, so the pill is the
## one frame drawn before the freeze; `run_sized` keeps it off small jobs, which finish before it would be seen.

static var enabled: bool = DisplayServer.get_name() != "headless"
static var _active: bool = false
static var _current: String = ""
## An op over this many items (shapes, assets, nodes) is worth announcing; below it `run_sized` runs inline, so a quick op never flickers the pill.
const MIN_ITEMS: int = 150
## Set by the shell to `StatusBar.set_busy`: called with the label when an op starts and "" when it ends.
static var indicator: Callable = Callable()
static var slow_ms: int = 250  ## an op at least this long (ms) leaves a `[slow]` line in the session log


## `status` is the controller's `status_message` signal. Callers `await` it so a coroutine-aware caller can follow the op.
static func run(owner: Node, label: String, status: Signal, work: Callable) -> void:
	if _active:
		_say(status, "Still busy: %s" % _current)
		return
	if not enabled or owner == null or not owner.is_inside_tree():
		_timed(label, work)
		return
	_active = true
	_current = _short(label)
	_say(status, label)
	_show(_current)
	Input.set_default_cursor_shape(Input.CURSOR_BUSY)
	await owner.get_tree().process_frame
	_timed(label, work)
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	_show("")
	_active = false


## `run` for an op whose cost scales with `items`: under MIN_ITEMS it runs inline and synchronously (no frame wait, no pill), so
## only the jobs that can actually freeze the UI pay the announce-then-run detour. Await it like `run`.
static func run_sized(owner: Node, label: String, status: Signal, work: Callable, items: int) -> void:
	if items < MIN_ITEMS:
		_timed(label, work)
		return
	await run(owner, label, status, work)


## `status` may be a null Signal (a caller with no message channel of its own): the pill alone then carries the feedback.
static func _say(status: Signal, text: String) -> void:
	if not status.is_null():
		status.emit(text)


static func _show(text: String) -> void:
	if indicator.is_valid():
		indicator.call(text)


static func _short(label: String) -> String:
	return label.replace(": working", "").trim_suffix("...")


## Runs `work`, logging `[slow] <label> ms=N` when it took `slow_ms` or more -- which op froze the UI, without a repro.
static func _timed(label: String, work: Callable) -> void:
	var t0 := Time.get_ticks_msec()
	work.call()
	var ms := Time.get_ticks_msec() - t0
	if ms >= slow_ms:
		DebugLog.line("[slow] %s ms=%d" % [label.replace(": working", "").trim_suffix("..."), ms])
