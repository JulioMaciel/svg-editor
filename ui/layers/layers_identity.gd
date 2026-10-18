class_name LayersIdentity
extends RefCounted
## The identity tuple of a Layers-panel item (a layer row, a shape row / tile, a Line row / tile) -- what range select, the
## keyboard cursor and the selection dicts compare. Pure statics. .claude/docs/LAYERS_PANEL.md

## Row identity tuple for range-select math, read straight off the live row Control -- `_items()` is
## already in exact on-screen order (respecting whatever's currently expanded/collapsed; a grid's
## tiles row-major), so no separate flat-order bookkeeping is needed. {} for anything that isn't one
## of the three selectable kinds (a shape or a Line is a row or a tile alike).
static func of(row: Node) -> Dictionary:
	if row is ShapeItem:
		var sr := row as ShapeItem
		return {"kind": "shape", "layer_id": sr.layer_id, "seed_id": sr.seed_id}
	if row is LineItem:
		var lr := row as LineItem
		return {"kind": "line", "layer_id": lr.layer_id, "line_id": lr.line_id}
	if row is LayerRow:
		return {"kind": "layer", "layer_id": (row as LayerRow).layer_id}
	return {}


static func same(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty() or a["kind"] != b["kind"]:
		return false
	match a["kind"]:
		"layer":
			return a["layer_id"] == b["layer_id"]
		"shape":
			return a["layer_id"] == b["layer_id"] and a["seed_id"] == b["seed_id"]
		"line":
			return a["layer_id"] == b["layer_id"] and a["line_id"] == b["line_id"]
	return false
