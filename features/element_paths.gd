class_name ElementPaths
extends RefCounted
## Full-path display text for grid-model elements -- the layer chain down to a shape/Line's own
## name (`Body/Head/Eye[left]`), matching what the Layers panel shows row by row. Pure, no UI.
##
## `shape_display_name` is the ONE rule for a shape row's text; `LayersPanel._make_shape_row` calls
## it, so the panel and the selection report (StatusBar "Log to Clipboard", SelectionReport) can
## never disagree. Side tags are appended as `[top-left]` so a directional pair ("eye"(left) /
## "eye"(right), see LAYERS_PANEL.md) reads as two different paths -- the panel draws a badge instead.
##
## An instance caches the whole-store lookups a sweep needs (compound map, per-layer "Shape N" /
## "Line N" positions). Build a fresh one per report: the caches never see a later edit.

var _doc: AssetDocument
var _parts: Dictionary = {}
var _parts_built := false
## layer id -> {seed face id -> 1-based position among that layer's shape rows}
var _shape_index: Dictionary[int, Dictionary] = {}
## layer id -> {line id -> 1-based position among that layer's Line rows}
var _line_index: Dictionary[int, Dictionary] = {}


func _init(doc: AssetDocument) -> void:
	_doc = doc


## `Parent/Child` (one level of nesting at most, see LayerData.parent_id), each segment carrying its
## own side tags. "" for an unknown id.
static func layer_path(doc: AssetDocument, layer_id: int) -> String:
	var l := doc.layers.get_layer(layer_id)
	if l == null:
		return ""
	var seg := _layer_segment(l)
	var parent := doc.layers.get_layer(l.parent_id)
	return seg if parent == null else "%s/%s" % [_layer_segment(parent), seg]


static func _layer_segment(l: LayerData) -> String:
	var n := l.name if not l.name.is_empty() else "Layer %d" % (l.id + 1)
	return n + side_suffix(l.side, l.side_v, l.side_r)


## `[top-left]`, `[left]`, `[inner]`... -- vertical, horizontal, radial, whichever are set. "" when
## untagged.
static func side_suffix(side: String, side_v: String, side_r: String) -> String:
	var parts := PackedStringArray()
	for s: String in [side_v, side, side_r]:
		if not s.is_empty():
			parts.append(s)
	return "" if parts.is_empty() else "[%s]" % "-".join(parts)


## A shape row's own text (no path, no tags): a Border is always the lowercase `fallback` ("border"),
## a parent-name-pattern shape shows its owning layer's name (TopologyOps.shape_uses_parent_name),
## else its custom name, else `fallback` ("Shape N").
static func shape_display_name(doc: AssetDocument, layer_id: int, f: FaceData, fallback: String) -> String:
	if f == null:
		return fallback
	if f.border_of != -1:
		return fallback  # system-owned, read-only row: always the "border" label, whatever name the face carries
	if TopologyOps.shape_uses_parent_name(doc, f):
		var layer := doc.layers.get_layer(layer_id)
		if layer != null:
			return layer.name  # prefix only -- the side-tag suffix is its own badge in the panel
	return f.name if not f.name.is_empty() else fallback


## Full path of the shape face `fid` belongs to: a compound part resolves to its primary's path, a
## Border to `<its parent shape's path>/border`. "" for an unknown id.
func shape_path(fid: int) -> String:
	var f := _doc.faces.get_face(fid)
	if f == null:
		return ""
	if f.border_of != -1:
		var parent := shape_path(f.border_of)
		return (parent if not parent.is_empty() else layer_path(_doc, f.layer) + "/?") + "/border"
	var seed_id := TopologyOps.compound_primary(_doc, fid)
	var sf := _doc.faces.get_face(seed_id)
	if sf == null:
		return ""
	var fallback := "Shape %d" % _shape_position(sf.layer, seed_id)
	var shown := shape_display_name(_doc, sf.layer, sf, fallback)
	return "%s/%s%s" % [layer_path(_doc, sf.layer), shown, side_suffix(sf.side, sf.side_v, sf.side_r)]


## Full path of Line `line_id` -- its custom name, else the panel's "Line N". "" for an unknown id.
func line_path(line_id: int) -> String:
	var l := _doc.lines.get_line(line_id)
	if l == null:
		return ""
	if not _line_index.has(l.layer):
		var idx: Dictionary = {}
		var n := 0
		for lid in _doc.lines.ids_in_layer(l.layer):
			n += 1
			idx[lid] = n
		_line_index[l.layer] = idx
	var shown := l.name if not l.name.is_empty() else "Line %d" % int(_line_index[l.layer].get(line_id, 0))
	return "%s/%s" % [layer_path(_doc, l.layer), shown]


## 1-based row position of `seed_id` among `layer_id`'s shape rows (TopologyOps.layer_shapes_using
## order, the same walk LayersPanel._add_shape_rows numbers "Shape N" by). 0 if not a row.
func _shape_position(layer_id: int, seed_id: int) -> int:
	if not _shape_index.has(layer_id):
		if not _parts_built:
			_parts = TopologyOps.parts_by_primary(_doc)
			_parts_built = true
		var idx: Dictionary = {}
		var n := 0
		for shape in TopologyOps.layer_shapes_using(_doc, layer_id, _parts):
			n += 1
			idx[int(shape["seed_id"])] = n
		_shape_index[layer_id] = idx
	return int(_shape_index[layer_id].get(seed_id, 0))
