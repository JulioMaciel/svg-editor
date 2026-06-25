class_name History
extends RefCounted
## Snapshot undo/redo for an AssetDocument. Assets are small, so we store whole-document JSON
## snapshots (see AssetDocument.snapshot/restore) rather than command diffs. Call push(snapshot)
## BEFORE a mutation; undo()/redo() return the snapshot the caller should restore, or {} if none.

const LIMIT := 100

var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []


## Records the pre-change state and clears the redo stack (a new edit forks history).
func push(snapshot: Dictionary) -> void:
	_undo.append(snapshot)
	if _undo.size() > LIMIT:
		_undo.pop_front()
	_redo.clear()


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


## Returns the state to restore (before the last change); `current` goes onto the redo stack.
## Returns {} when there's nothing to undo.
func undo(current: Dictionary) -> Dictionary:
	if _undo.is_empty():
		return {}
	_redo.append(current)
	return _undo.pop_back()


func redo(current: Dictionary) -> Dictionary:
	if _redo.is_empty():
		return {}
	_undo.append(current)
	return _redo.pop_back()


func clear() -> void:
	_undo.clear()
	_redo.clear()
