class_name Autosaver
extends Node
## Debounced dirty-flag persistence, shared by the document and the game-wide libraries (texture/
## outline) — one instance each instead of three hand-rolled Timer + flag + flush trios. mark_dirty()
## (re)starts the debounce window so a burst of edits writes once; flush() forces the pending write
## now (Ctrl+S, doc swap, window close, delete-flows that must not lose the removal).

var dirty := false
## true = a failed write re-arms the debounce timer, so it retries on its own instead of waiting for the next
## edit. Off by default: a saver that is only ever flushed by hand (the manual atlas export) must never start
## writing by itself.
var retry_failed := false

## A retrying saver doubles its delay per consecutive failure up to this, so a locked file or a full disk is not re-serialized
## (a big library, whole) every second forever.
const MAX_RETRY_DELAY_SEC := 30.0

var _timer := Timer.new()
var _flush_action: Callable
var _base_delay: float = 1.0
var _fail_streak: int = 0


## `flush_action` MUST return bool: true = written (or nothing to do), false = write failed — a
## failure keeps the dirty flag set so the next edit/flush retries instead of dropping the changes.
## May itself be a coroutine (use `await` internally, e.g. to bake real pixels before writing) —
## flush() awaits it either way; `await` on an already-resolved (non-suspended) call returns
## immediately, so a plain synchronous flush_action's timing is completely unaffected.
func _init(flush_action: Callable, delay_sec: float) -> void:
	_flush_action = flush_action
	_base_delay = delay_sec
	_timer.one_shot = true
	_timer.wait_time = delay_sec
	_timer.timeout.connect(flush)
	add_child(_timer)


## (Re)starts the debounce window — call on every edit.
func mark_dirty() -> void:
	dirty = true
	_timer.start()


## Cancels any pending debounce and writes now if dirty.
func flush() -> void:
	_timer.stop()
	if not dirty:
		return
	dirty = false
	var ok: bool = await _flush_action.call()
	if ok:
		_fail_streak = 0
		_timer.wait_time = _base_delay
		return
	dirty = true
	if retry_failed:
		_fail_streak += 1
		_timer.wait_time = minf(_base_delay * pow(2.0, _fail_streak), MAX_RETRY_DELAY_SEC)
		_timer.start()
