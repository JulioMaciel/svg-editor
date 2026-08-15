class_name EdgeGradient
extends RefCounted
## One edge's own stroke gradient: LINEAR-only, no stored axis at all (unlike FaceGradient's
## absolute, freely-draggable p0/p1) -- the axis is always a short segment PERPENDICULAR to that
## edge's own direction, centered at its own midpoint, sized to its own stroke width
## (EdgeData.gradient_axis), recomputed live every draw/export call from actual geometry, so moving/
## bending the edge re-fits it automatically. Reuses FaceGradient.Stop verbatim (offset+color pair,
## no reason to duplicate that tiny class). Authored only via the raw-stroke popup's embedded
## Gradient section (ColorEditPopup, edit_segment/edit_outline) or an OutlineStyle template's own
## `gradient_stops` -- never through the Paint column, which treats edges as flat-color-only. When a
## whole shape/chain is edited at once, every edge in scope gets its own independent axis but shares
## the same stop-color list -- see CLAUDE.md's edge-gradient standing decision / .claude/docs/GRADIENTS.md.

var stops: Array[FaceGradient.Stop] = []
## Only meaningful when the edge's own `cap` is BUTT (enforced at the one authoring choke point --
## RawStrokeEditSession._apply / TopologyOps.apply_outline_style -- not re-checked at render time):
## a second, LENGTH-wise fade blending the width-band toward the gradient's own first stop as each
## point nears whichever end of the centerline is closer, over a fade distance of half the stroke's
## width (see CanvasView._edge_gradient_colors). ROUND/SQUARE caps already get their own end
## treatment via the cap fan (_cap_gradient_colors), so this only ever applies to a Butt cap's bare
## sharp corners, which otherwise show no length-wise variation at all. See CLAUDE.md's edge-gradient
## standing decision.
var tip_fade: bool = false


func clone() -> EdgeGradient:
	var eg := EdgeGradient.new()
	var out: Array[FaceGradient.Stop] = []
	for s in stops:
		out.append(s.clone())
	eg.stops = out
	eg.tip_fade = tip_fade
	return eg


## A Godot Gradient built from `stops`, mirroring FaceGradient.to_gradient() exactly.
func to_gradient() -> Gradient:
	var g := Gradient.new()
	if stops.size() < 2:
		return g
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	for s in stops:
		offs.append(s.offset)
		cols.append(s.color)
	g.offsets = offs
	g.colors = cols
	return g


func next_stop_offset() -> float:
	return FaceGradient.next_stop_offset_for(stops)


func to_json() -> Dictionary:
	var stop_arr: Array = []
	for s in stops:
		stop_arr.append(s.to_json())
	var d := {"stops": stop_arr}
	if tip_fade:
		d["tip_fade"] = true
	return d


static func from_json(d: Dictionary) -> EdgeGradient:
	var eg := EdgeGradient.new()
	var raw: Array = d.get("stops", [])
	var out: Array[FaceGradient.Stop] = []
	for item: Dictionary in raw:
		out.append(FaceGradient.Stop.from_json(item))
	eg.stops = out
	eg._sort_stops()
	eg.tip_fade = bool(d.get("tip_fade", false))
	return eg


func _sort_stops() -> void:
	stops.sort_custom(func(a: FaceGradient.Stop, b: FaceGradient.Stop) -> bool: return a.offset < b.offset)
