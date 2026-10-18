class_name History
extends RefCounted
## Snapshot undo/redo for an AssetDocument. Assets are small, so we store whole-document JSON
## snapshots rather than command diffs. Call push(entry) BEFORE a mutation; undo()/redo() return the
## entry the caller should restore, or {} if none.
##
## Entries are OPAQUE Dictionaries -- this class never looks inside one. ToolContext._entry() builds
## them as {"doc": AssetDocument.snapshot(), "ui": <restorable UI state>} so undo can put back the
## selection/edit focus/active layer that went with the change, but that shape is the caller's
## business and stays out of here (History has no UI dependency, and nothing it stores is ever
## written to disk). See .claude/docs/UNDO.md.

const LIMIT := 100

var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []
## Bumped by every stack movement. Lets a caller answer "did the history stack move since I last
## looked?" without reaching into the arrays -- used by the tests, and by anything auditing the
## "every persisted document mutation is an undo step" rule.
var _version: int = 0


## Records the pre-change state and clears the redo stack (a new edit forks history).
func push(entry: Dictionary) -> void:
	_undo.append(entry)
	if _undo.size() > LIMIT:
		_undo.pop_front()
	_redo.clear()
	_version += 1


func version() -> int:
	return _version


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


## The label of the step Undo / Redo would act on ("" = unlabelled or nothing to act on). The label lives on the entry
## the step was recorded as; `undo` hands the same label on to the redo entry (the caller stamps it), so Redo names it too.
func undo_label() -> String:
	return "" if _undo.is_empty() else String(_undo.back().get("label", ""))


func redo_label() -> String:
	return "" if _redo.is_empty() else String(_redo.back().get("label", ""))


## Returns the entry to restore (before the last change); `current` goes onto the redo stack.
## Returns {} when there's nothing to undo.
func undo(current: Dictionary) -> Dictionary:
	if _undo.is_empty():
		return {}
	_redo.append(current)
	_version += 1
	return _undo.pop_back()


func redo(current: Dictionary) -> Dictionary:
	if _redo.is_empty():
		return {}
	_undo.append(current)
	_version += 1
	return _redo.pop_back()


func clear() -> void:
	_undo.clear()
	_redo.clear()
	_version += 1
