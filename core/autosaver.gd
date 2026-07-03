class_name Autosaver
extends Node
## Debounced dirty-flag persistence, shared by the document and the game-wide libraries (texture/
## border) — one instance each instead of three hand-rolled Timer + flag + flush trios. mark_dirty()
## (re)starts the debounce window so a burst of edits writes once; flush() forces the pending write
## now (Ctrl+S, doc swap, window close, delete-flows that must not lose the removal).

var dirty := false

var _timer := Timer.new()
var _flush_action: Callable


## `flush_action` MUST return bool: true = written (or nothing to do), false = write failed — a
## failure keeps the dirty flag set so the next edit/flush retries instead of dropping the changes.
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
	var ok: bool = _flush_action.call()
	if not ok:
		dirty = true
