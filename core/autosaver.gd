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

var _timer := Timer.new()
var _flush_action: Callable


## `flush_action` MUST return bool: true = written (or nothing to do), false = write failed — a
## failure keeps the dirty flag set so the next edit/flush retries instead of dropping the changes.
## May itself be a coroutine (use `await` internally, e.g. to bake real pixels before writing) —
## flush() awaits it either way; `await` on an already-resolved (non-suspended) call returns
## immediately, so a plain synchronous flush_action's timing is completely unaffected.
func _init(flush_action: Callable, delay_sec: float) -> void:
	_flush_action = flush_action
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
	if not ok:
		dirty = true
		if retry_failed:
			_timer.start()
