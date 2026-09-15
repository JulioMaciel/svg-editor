class_name LineData
extends RefCounted
## One standalone open path: an ordered chain of vertex ids (>= 2, never closed -- see
## .claude/docs/LINES.md), a layer, and a live-resolved stroke. Plain data + JSON (de)serialization,
## the same shape FaceData follows.
##
## No fill, no gradient, no pattern, no hole/border, no area -- a Line shares no semantics with a
## face, which is why it lives in its own store (LineStore) instead of an `open` flag on FaceData
## (see CLAUDE.md's Line standing decision). Its geometry rides on the SAME shared vertex/edge
## stores a face's loop does: `chain` is vertex ids, and the segments between them are ordinary
## EdgeData, so Curve mode already bends a Line's segments and ExportBounds' grid branch already
## hulls it (both are vertex/edge sweeps, not face sweeps).
##
## Stroke is always CENTER-aligned (an open path has no interior, so INSIDE/OUTSIDE are undefined)
## and reuses FaceData.StrokeJoin rather than a second join enum -- the exact hazard
## SvgNode.geometry_join()'s own doc comment warns against.

## SVG's own keyword order (documents/svg_node.gd's LineCap), so the two never disagree.
enum LineCap { BUTT, ROUND, SQUARE }

var chain: PackedInt32Array
var layer: int
var hidden: bool = false  # Layers panel line-row eye toggle -- editor-only (canvas draw + picking), still exports/bakes
var name: String = ""  # Layers panel line-row custom name; "" falls back to the auto "Line N" label
var stroke_width: float = 1.0  # a Line's stroke is its whole reason to exist, so this starts nonzero (unlike FaceData.stroke_width's 0.0 default)
var stroke_color: Color = Color.BLACK
var stroke_join: int = FaceData.StrokeJoin.MITER
var stroke_cap: int = LineCap.BUTT


func _init(p_chain: PackedInt32Array = PackedInt32Array(), p_layer: int = 0) -> void:
	chain = p_chain
	layer = p_layer


## Alpha-gated as well as width-gated so a fully transparent stroke costs no Clipper work at all --
## FaceData.has_stroke()'s own contract, mirrored here.
func has_stroke() -> bool:
	return stroke_width > 0.0 and stroke_color.a > 0.0


func has_vertex(v: int) -> bool:
	return chain.has(v)


func to_json() -> Dictionary:
	var arr: Array = []
	for v in chain:
		arr.append(v)
	# Width/colour written unconditionally -- a Line's stroke is its whole reason to exist, unlike
	# a face's optional one (FaceData.to_json's `if stroke_width > 0.0` guard would leave a freshly
	# drawn but not-yet-styled Line invisible on reload).
	var d := {
		"chain": arr,
		"layer": layer,
		"stroke_width": stroke_width,
		"stroke_color": stroke_color.to_html(true),
	}
	if hidden:
		d["hidden"] = true
	if not name.is_empty():
		d["name"] = name
	if stroke_join != FaceData.StrokeJoin.MITER:
		d["stroke_join"] = stroke_join
	if stroke_cap != LineCap.BUTT:
		d["stroke_cap"] = stroke_cap
	return d


static func from_json(d: Dictionary) -> LineData:
	var raw: Array = d.get("chain", [])
	var pc := PackedInt32Array()
	for v in raw:
		pc.append(int(v))
	var l := LineData.new(pc, int(d.get("layer", 0)))
	l.hidden = bool(d.get("hidden", false))
	l.name = String(d.get("name", ""))
	l.stroke_width = float(d.get("stroke_width", 1.0))
	if d.has("stroke_color"):
		l.stroke_color = Color.html(String(d["stroke_color"]))
	l.stroke_join = int(d.get("stroke_join", FaceData.StrokeJoin.MITER))
	l.stroke_cap = int(d.get("stroke_cap", LineCap.BUTT))
	return l
