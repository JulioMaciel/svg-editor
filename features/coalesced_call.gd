class_name CoalescedCall
extends RefCounted
## One deferred call at a time: queue() while one is already pending does nothing, so a burst of
## triggers (SelectionModel.changed fires once PER id in Shape mode, hundreds for one click) lands as a
## single call next frame. reset() only clears the pending flag -- a call already deferred still fires.

var _action: Callable
var _pending := false


func _init(action: Callable) -> void:
	_action = action


func queue() -> void:
	if _pending:
		return
	_pending = true
	_flush.call_deferred()


func reset() -> void:
	_pending = false


func _flush() -> void:
	_pending = false
	_action.call()
