class_name SelectionModel
extends RefCounted
## Multi-selection across entity kinds (vertices / edges / faces). Stores ids per kind; pure, no
## UI. Emits `changed` so the canvas can re-highlight. Tools use `select_only` for a plain click
## and `toggle` for shift-click; box-select adds many ids.

signal changed

enum Kind { VERTEX, EDGE, FACE }

var _v: Dictionary[int, bool] = {}
var _e: Dictionary[int, bool] = {}
var _f: Dictionary[int, bool] = {}


func _bucket(kind: int) -> Dictionary:
	match kind:
		Kind.VERTEX:
			return _v
		Kind.EDGE:
			return _e
		_:
			return _f


func has(kind: int, id: int) -> bool:
	return _bucket(kind).has(id)


func add(kind: int, id: int) -> void:
	_bucket(kind)[id] = true
	changed.emit()


func remove(kind: int, id: int) -> void:
	_bucket(kind).erase(id)
	changed.emit()


func toggle(kind: int, id: int) -> void:
	var b := _bucket(kind)
	if b.has(id):
		b.erase(id)
	else:
		b[id] = true
	changed.emit()


## Replaces the whole selection with a single entity (a plain click).
func select_only(kind: int, id: int) -> void:
	_v.clear()
	_e.clear()
	_f.clear()
	_bucket(kind)[id] = true
	changed.emit()


func clear() -> void:
	_v.clear()
	_e.clear()
	_f.clear()
	changed.emit()


func of_kind(kind: int) -> Array[int]:
	var out: Array[int] = []
	for id in _bucket(kind):
		out.append(int(id))
	return out


func is_empty() -> bool:
	return _v.is_empty() and _e.is_empty() and _f.is_empty()


func count() -> int:
	return _v.size() + _e.size() + _f.size()
