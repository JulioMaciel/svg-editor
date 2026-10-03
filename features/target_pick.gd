class_name TargetPick
extends RefCounted
## The "main shape" of a button op -- Grow's keeper, Hull's paint donor, Bridge's keeper, Subtract's
## cutter -- chosen on canvas instead of implied by selection order (.claude/docs/TARGET_PICK.md).
##
## Pure session state, no UI and no document mutation: the target face id, and whether the canvas is
## armed to take the next click as the pick. The shell mirrors it to the panel, the canvas highlight and
## the canvas pick mode. App-only (never persisted, never an undo step); face ids restart per document,
## so the shell clears it on every document switch and `sync`s it after anything that can delete a face.
##
## The selection stays the OTHER shapes: `others` is the selection minus the target. The target need not
## be selected, and always takes part in the op.

signal changed

var _target := -1
var _picking := false


func target() -> int:
	return _target


func has_target() -> bool:
	return _target != -1


func is_picking() -> bool:
	return _picking


## Sets the target and ends the pick (it is one-shot: a click on a shape disarms the canvas).
func set_target(fid: int) -> void:
	if fid == _target and not _picking:
		return
	_target = fid
	_picking = false
	changed.emit()


## Arms or disarms the canvas pick; the target is kept either way.
func set_picking(on: bool) -> void:
	if on == _picking:
		return
	_picking = on
	changed.emit()


## Forgets the target and disarms -- a panel opening or closing, a document switch.
func clear() -> void:
	if _target == -1 and not _picking:
		return
	_target = -1
	_picking = false
	changed.emit()


## Drops a target whose face is gone (undo/redo, delete, an op's own delete mode). Synchronous on
## purpose: undo restores the id counter, so a stale id could alias a shape minted later.
func sync(doc: AssetDocument) -> void:
	if _target != -1 and (doc == null or not doc.faces.has(_target)):
		_target = -1
		changed.emit()


## `selected` minus the target, order kept.
func others(selected: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for fid in selected:
		if fid != _target:
			out.append(fid)
	return out
