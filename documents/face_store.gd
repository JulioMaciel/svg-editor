class_name FaceStore
extends RefCounted
## Stores faces keyed by a stable int id. Pure data + queries; no UI.

var _faces: Dictionary[int, FaceData] = {}
var _next_id: int = 1


func add(loop: PackedInt32Array, layer: int, fill: Color) -> int:
	var id := _next_id
	_next_id += 1
	_faces[id] = FaceData.new(loop, layer, fill)
	return id


func add_with_id(id: int, f: FaceData) -> void:
	_faces[id] = f
	if id >= _next_id:
		_next_id = id + 1


func get_face(id: int) -> FaceData:
	if _faces.has(id):
		return _faces[id]
	return null


func has(id: int) -> bool:
	return _faces.has(id)


func remove(id: int) -> void:
	_faces.erase(id)


## Sets a flat fill, replacing any gradient and severing any palette-color link — flat paint always
## fully replaces both.
func set_fill(id: int, c: Color) -> void:
	var f := get_face(id)
	if f != null:
		f.fill = c
		f.gradient = null
		f.palette_color_id = -1


## Links the face's fill to palette entry `palette_id`, resolving `fill` to `color` now (the entity
## Palette's current value for that entry) and clearing any gradient — same "flat paint fully
## replaces" rule as set_fill, just with an id attached so future palette edits keep it in sync
## (see AssetDocument.set_palette_color).
func link_palette_color(id: int, palette_id: int, color: Color) -> void:
	var f := get_face(id)
	if f != null:
		f.palette_color_id = palette_id
		f.fill = color
		f.gradient = null


## Detaches the face from its palette entry, keeping the last resolved `fill` in place (mirrors
## how detaching a BorderStyle leaves an edge's last resolved stroke unchanged).
func unlink_palette_color(id: int) -> void:
	var f := get_face(id)
	if f != null:
		f.palette_color_id = -1


func set_gradient(id: int, g: FaceGradient) -> void:
	var f := get_face(id)
	if f != null:
		f.gradient = g
		if g != null and not g.stops.is_empty():
			f.fill = g.stops[0].color


func clear_gradient(id: int) -> void:
	var f := get_face(id)
	if f != null:
		f.gradient = null


func has_gradient(id: int) -> bool:
	var f := get_face(id)
	return f != null and f.gradient != null


func ids() -> Array[int]:
	var out: Array[int] = []
	for id in _faces:
		out.append(int(id))
	return out


## Ids of all faces whose loop references vertex `v` (for cascade-delete).
func using_vertex(v: int) -> Array[int]:
	var out: Array[int] = []
	for id in _faces:
		var f: FaceData = _faces[id]
		if f.has_vertex(v):
			out.append(int(id))
	return out


func ids_in_layer(layer: int) -> Array[int]:
	var out: Array[int] = []
	for id in _faces:
		var f: FaceData = _faces[id]
		if f.layer == layer:
			out.append(int(id))
	return out


func set_layer(id: int, layer: int) -> void:
	var f := get_face(id)
	if f != null:
		f.layer = layer


func size() -> int:
	return _faces.size()


func clear() -> void:
	_faces.clear()
	_next_id = 1


func to_json() -> Dictionary:
	var items: Dictionary = {}
	for id in _faces:
		var f: FaceData = _faces[id]
		items[str(id)] = f.to_json()
	return {"next_id": _next_id, "items": items}


func from_json(d: Dictionary) -> void:
	clear()
	_next_id = int(d.get("next_id", 1))
	var items: Dictionary = d.get("items", {})
	for key in items:
		_faces[int(key)] = FaceData.from_json(items[key])
