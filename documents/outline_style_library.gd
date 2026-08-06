class_name OutlineStyleLibrary
extends RefCounted
## Collection of OutlineStyles, keyed by stable int id (see CLAUDE.md "Outline styles" / mirrors
## TextureLibrary). Game-wide, not per-document — see OutlineStyleLibraryIO for its standalone
## JSON file. An empty library always seeds one default style so there's always something to
## paint with.

var _styles: Dictionary[int, OutlineStyle] = {}
var _next_id: int = 1


func add(name: String, color: Color, width: float = 0.1, roughness: float = 0.0, bowing: float = 0.0, sketch_passes: int = 1,
		dash_length: float = 0.0, dash_gap: float = 0.0, cap: int = StrokeRibbon.Cap.ROUND,
		join: int = StrokeRibbon.Join.ROUND, line_count: int = 1, line_gap: float = 0.0) -> int:
	var id := _next_id
	_next_id += 1
	_styles[id] = OutlineStyle.new(id, name, color, width, roughness, bowing, sketch_passes,
		dash_length, dash_gap, cap, join, line_count, line_gap)
	return id


func remove(id: int) -> void:
	_styles.erase(id)


func get_style(id: int) -> OutlineStyle:
	return _styles.get(id)


func styles() -> Array[OutlineStyle]:
	var out: Array[OutlineStyle] = []
	for id in _styles:
		out.append(_styles[id])
	return out


func ids() -> Array[int]:
	var out: Array[int] = []
	for id in _styles:
		out.append(int(id))
	return out


func has(id: int) -> bool:
	return _styles.has(id)


## Adds one default style ("Outline") if the library has none yet — called by the shell after
## loading, so a fresh/missing library file still has something to paint with.
func seed_default_if_empty() -> int:
	if not _styles.is_empty():
		return ids()[0]
	return add("Outline", Color(0.2, 0.2, 0.2, 1.0), 0.1)


func size() -> int:
	return _styles.size()


func to_json() -> Dictionary:
	var items: Array = []
	for id in _styles:
		items.append(_styles[id].to_json())
	return {"version": 1, "next_id": _next_id, "styles": items}


func from_json(d: Dictionary) -> void:
	_styles.clear()
	_next_id = int(d.get("next_id", 1))
	var items: Array = d.get("styles", [])
	for item in items:
		var s := OutlineStyle.from_json(item)
		_styles[s.id] = s
