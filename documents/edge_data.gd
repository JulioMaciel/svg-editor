class_name EdgeData
extends RefCounted
## One edge (continuous segment) between two vertex ids, with stroke styling and a layer
## assignment. Plain data + JSON (de)serialization. Colors serialize as 8-char rgba hex.
##
## An edge is straight by default, or bowed with a quadratic/cubic bezier. Control points are
## stored as fractional grid-cell *offsets* (not absolute positions) so they automatically follow
## the edge's endpoints when a vertex moves, is mirrored, etc. — the same "shared-vertex" reason
## edges themselves don't store positions:
## - QUAD: `cp1` is an offset from the chord midpoint `(pa + pb) / 2`. `cp2` is unused.
## - CUBIC: `cp1` is an offset from endpoint `a`, `cp2` is an offset from endpoint `b`
##   (each handle "belongs" to the node it's nearest, Inkscape-style).

enum CurveKind { STRAIGHT, QUAD, CUBIC }

var a: int
var b: int
var layer: int
var stroke: Color
var width: int
var style: int = -1  # OutlineStyle id this edge is linked to, or -1 for an unlinked raw stroke/width
var roughness: float = 0.0  # resolved cache of the linked style's hand-drawn jitter (0 = solid)
var bowing: float = 0.0  # resolved cache of the linked style's bend amount
var sketch_passes: int = 1  # resolved cache of the linked style's stroke-pass count
var dash_length: float = 0.0  # resolved cache of the linked style's dash length (px), 0 = solid
var dash_gap: float = 0.0  # resolved cache of the linked style's dash gap (px)
var cap: int = StrokeRibbon.Cap.ROUND  # resolved cache of the linked style's stroke cap
var join: int = StrokeRibbon.Join.ROUND  # resolved cache of the linked style's stroke join
var line_count: int = 1  # resolved cache of the linked style's parallel-line count
var line_gap: float = 0.0  # resolved cache of the linked style's parallel-line gap (px)
var curve: int = CurveKind.STRAIGHT
var cp1: Vector2 = Vector2.ZERO
var cp2: Vector2 = Vector2.ZERO
var mirror_of: int = -1  # Mirror mode: master edge id this is a live slave copy of, or -1
var hidden: bool = false  # Layers panel shape-row eye toggle -- editor-only (canvas draw + picking), still exports/bakes
var outline_hidden: bool = false  # Layers panel shape-row outline toggle -- editor-only canvas DRAW hide of just this edge's stroke (picking untouched, fill/shape stays visible), still exports/bakes
var name: String = ""  # Layers panel shape-row custom name (standalone-line shapes only); "" falls back to "Shape N"
var group_id: int = -1  # Layers panel Group this standalone-line edge belongs to, or -1 (ungrouped) -- see GroupStore


func _init(p_a: int = 0, p_b: int = 0, p_layer: int = 0, p_stroke: Color = Color.WHITE, p_width: int = 1,
		p_style: int = -1, p_roughness: float = 0.0, p_bowing: float = 0.0, p_sketch_passes: int = 1,
		p_dash_length: float = 0.0, p_dash_gap: float = 0.0, p_cap: int = StrokeRibbon.Cap.ROUND,
		p_join: int = StrokeRibbon.Join.ROUND, p_line_count: int = 1, p_line_gap: float = 0.0) -> void:
	a = p_a
	b = p_b
	layer = p_layer
	stroke = p_stroke
	width = p_width
	style = p_style
	roughness = p_roughness
	bowing = p_bowing
	sketch_passes = p_sketch_passes
	dash_length = p_dash_length
	dash_gap = p_dash_gap
	cap = p_cap
	join = p_join
	line_count = p_line_count
	line_gap = p_line_gap


func has_vertex(v: int) -> bool:
	return a == v or b == v


func is_curved() -> bool:
	return curve != CurveKind.STRAIGHT


func is_sketchy() -> bool:
	return roughness > 0.0 or bowing > 0.0


func is_dashed() -> bool:
	return dash_length > 0.0 and dash_gap > 0.0


func is_multi_line() -> bool:
	return line_count > 1


## Cycles STRAIGHT -> QUAD -> CUBIC -> STRAIGHT. Leaves cp1/cp2 untouched — a fresh edge's are
## zero, so cycling through a never-bent edge stays visually straight until a handle is dragged.
func cycle_kind() -> void:
	curve = (curve + 1) % 3


func to_json() -> Dictionary:
	var d := {"a": a, "b": b, "layer": layer, "stroke": stroke.to_html(true), "width": width}
	if style != -1:
		d["style"] = style
	if roughness != 0.0:
		d["roughness"] = roughness
	if bowing != 0.0:
		d["bowing"] = bowing
	if sketch_passes != 1:
		d["sketch_passes"] = sketch_passes
	if dash_length != 0.0 or dash_gap != 0.0:
		d["dash_length"] = dash_length
		d["dash_gap"] = dash_gap
	if cap != StrokeRibbon.Cap.ROUND:
		d["cap"] = cap
	if join != StrokeRibbon.Join.ROUND:
		d["join"] = join
	if line_count != 1:
		d["line_count"] = line_count
	if line_gap != 0.0:
		d["line_gap"] = line_gap
	if curve != CurveKind.STRAIGHT:
		d["curve"] = curve
		d["cp1"] = [cp1.x, cp1.y]
		d["cp2"] = [cp2.x, cp2.y]
	if mirror_of != -1:
		d["mirror_of"] = mirror_of
	if hidden:
		d["hidden"] = true
	if outline_hidden:
		d["outline_hidden"] = true
	if not name.is_empty():
		d["name"] = name
	if group_id != -1:
		d["group_id"] = group_id
	return d


static func from_json(d: Dictionary) -> EdgeData:
	var e := EdgeData.new(
		int(d.get("a", 0)),
		int(d.get("b", 0)),
		int(d.get("layer", 0)),
		Color.html(String(d.get("stroke", "ffffffff"))),
		int(d.get("width", 1)),
		int(d.get("style", -1)),
		float(d.get("roughness", 0.0)),
		float(d.get("bowing", 0.0)),
		int(d.get("sketch_passes", 1)),
		float(d.get("dash_length", 0.0)),
		float(d.get("dash_gap", 0.0)),
		int(d.get("cap", StrokeRibbon.Cap.ROUND)),
		int(d.get("join", StrokeRibbon.Join.ROUND)),
		int(d.get("line_count", 1)),
		float(d.get("line_gap", 0.0)))
	e.curve = int(d.get("curve", CurveKind.STRAIGHT))
	var cp1_arr: Array = d.get("cp1", [0.0, 0.0])
	var cp2_arr: Array = d.get("cp2", [0.0, 0.0])
	e.cp1 = Vector2(float(cp1_arr[0]), float(cp1_arr[1]))
	e.cp2 = Vector2(float(cp2_arr[0]), float(cp2_arr[1]))
	e.mirror_of = int(d.get("mirror_of", -1))
	e.hidden = bool(d.get("hidden", false))
	e.outline_hidden = bool(d.get("outline_hidden", false))
	e.name = String(d.get("name", ""))
	e.group_id = int(d.get("group_id", -1))
	return e


## Absolute control points for the curve given endpoint cell positions `pa`/`pb` (empty for
## STRAIGHT, 1 point for QUAD, 2 for CUBIC).
func abs_controls(pa: Vector2, pb: Vector2) -> PackedVector2Array:
	match curve:
		CurveKind.QUAD:
			return PackedVector2Array([(pa + pb) * 0.5 + cp1])
		CurveKind.CUBIC:
			return PackedVector2Array([pa + cp1, pb + cp2])
	return PackedVector2Array()


## Grabbable handle position(s) for UI (picking + drawing) — unlike `abs_controls`, never empty:
## a STRAIGHT edge's one "handle" is its chord midpoint (`cp1` is zero there), so hovering any
## edge in Edge mode always has a point to grab to start bending it. CUBIC still returns 2 points.
func handle_points(pa: Vector2, pb: Vector2) -> PackedVector2Array:
	if curve == CurveKind.CUBIC:
		return abs_controls(pa, pb)
	return PackedVector2Array([(pa + pb) * 0.5 + cp1])


## Sets control point `idx` (0 or 1) from an absolute world position, converting back to the
## stored offset. Promotes a STRAIGHT edge to QUAD (idx 0) or CUBIC (idx 1) on first use.
func set_control_from_world(pa: Vector2, pb: Vector2, idx: int, world: Vector2) -> void:
	if idx == 1:
		curve = CurveKind.CUBIC
		cp2 = world - pb
		return
	if curve == CurveKind.CUBIC:
		cp1 = world - pa
	else:
		curve = CurveKind.QUAD
		cp1 = world - (pa + pb) * 0.5


## Polyline (including both endpoints) approximating the curve in `steps` segments. STRAIGHT
## returns just `[pa, pb]`.
func sample(pa: Vector2, pb: Vector2, steps: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	match curve:
		CurveKind.QUAD:
			var c := abs_controls(pa, pb)[0]
			var n := maxi(2, steps)
			for i in n + 1:
				var t := float(i) / float(n)
				pts.append(_quad(pa, c, pb, t))
		CurveKind.CUBIC:
			var controls := abs_controls(pa, pb)
			var n2 := maxi(2, steps)
			for i in n2 + 1:
				var t := float(i) / float(n2)
				pts.append(_cubic(pa, controls[0], controls[1], pb, t))
		_:
			pts.append(pa)
			pts.append(pb)
	return pts


## The curve parameter (0..1) nearest point `p` — a STRAIGHT edge projects `p` onto the chord
## directly; a curved edge samples in `steps` segments and picks the closest. Used to find where a
## user-clicked point falls along the curve (e.g. to subdivide it there via `subdivide`).
func nearest_t(pa: Vector2, pb: Vector2, p: Vector2, steps: int = 64) -> float:
	if curve == CurveKind.STRAIGHT:
		var ab := pb - pa
		var len2 := ab.length_squared()
		if len2 == 0.0:
			return 0.0
		return clampf((p - pa).dot(ab) / len2, 0.0, 1.0)
	var pts := sample(pa, pb, steps)
	var best_i := 0
	var best_d := INF
	for i in pts.size():
		var d := pts[i].distance_to(p)
		if d < best_d:
			best_d = d
			best_i = i
	return float(best_i) / float(pts.size() - 1)


## The SVG path command(s) drawing this edge from `pa` to `pb` (NOT including the initial "M"),
## with coordinates scaled by `scale` (px-per-cell). STRAIGHT emits "L"; QUAD "Q"; CUBIC "C".
func svg_tail(pa: Vector2, pb: Vector2, scale: float) -> String:
	match curve:
		CurveKind.QUAD:
			var c := abs_controls(pa, pb)[0] * scale
			return "Q %s %s" % [_fmt(c), _fmt(pb * scale)]
		CurveKind.CUBIC:
			var controls := abs_controls(pa, pb)
			return "C %s %s %s" % [_fmt(controls[0] * scale), _fmt(controls[1] * scale), _fmt(pb * scale)]
		_:
			return "L %s" % _fmt(pb * scale)


## `svg_tail`, but for walking this edge starting from `from_vid` (either `a` or `b`) — used when
## tracing a face's boundary loop, which may visit this edge in either direction. `pa`/`pb` are
## still this edge's own a/b positions; a CUBIC's two handles (each anchored to a specific
## endpoint) swap order when walked backwards, so they stay anchored to the right node.
func oriented_svg_tail(from_vid: int, pa: Vector2, pb: Vector2, scale: float) -> String:
	if from_vid == a:
		return svg_tail(pa, pb, scale)
	match curve:
		CurveKind.QUAD:
			return "Q %s %s" % [_fmt(abs_controls(pa, pb)[0] * scale), _fmt(pa * scale)]
		CurveKind.CUBIC:
			var controls := abs_controls(pa, pb)
			return "C %s %s %s" % [_fmt(controls[1] * scale), _fmt(controls[0] * scale), _fmt(pa * scale)]
		_:
			return "L %s" % _fmt(pa * scale)


## Splits the curve at parameter `t` (0..1) via de Casteljau subdivision. Returns
## `{"curve_a": EdgeData-shaped dict for the [pa, split] half, "curve_b": ditto [split, pb],
## "split": Vector2 absolute split point}`. Each half dict has the same shape `abs_controls`
## expects to be rebuilt from (`curve`, `cp1`, `cp2`), already expressed relative to its own
## (possibly new) endpoints — caller still owns vertex creation.
func subdivide(pa: Vector2, pb: Vector2, t: float) -> Dictionary:
	match curve:
		CurveKind.QUAD:
			var c := abs_controls(pa, pb)[0]
			var p01 := pa.lerp(c, t)
			var p12 := c.lerp(pb, t)
			var split := p01.lerp(p12, t)
			return {
				"split": split,
				"curve_a": {"curve": CurveKind.QUAD, "cp1": p01 - (pa + split) * 0.5, "cp2": Vector2.ZERO},
				"curve_b": {"curve": CurveKind.QUAD, "cp1": p12 - (split + pb) * 0.5, "cp2": Vector2.ZERO},
			}
		CurveKind.CUBIC:
			var controls := abs_controls(pa, pb)
			var c1 := controls[0]
			var c2 := controls[1]
			var p01 := pa.lerp(c1, t)
			var p12 := c1.lerp(c2, t)
			var p23 := c2.lerp(pb, t)
			var p012 := p01.lerp(p12, t)
			var p123 := p12.lerp(p23, t)
			var split := p012.lerp(p123, t)
			return {
				"split": split,
				"curve_a": {"curve": CurveKind.CUBIC, "cp1": p01 - pa, "cp2": p012 - split},
				"curve_b": {"curve": CurveKind.CUBIC, "cp1": p123 - split, "cp2": p23 - pb},
			}
	var mid := pa.lerp(pb, t)
	return {
		"split": mid,
		"curve_a": {"curve": CurveKind.STRAIGHT, "cp1": Vector2.ZERO, "cp2": Vector2.ZERO},
		"curve_b": {"curve": CurveKind.STRAIGHT, "cp1": Vector2.ZERO, "cp2": Vector2.ZERO},
	}


static func _quad(p0: Vector2, p1: Vector2, p2: Vector2, t: float) -> Vector2:
	var a01 := p0.lerp(p1, t)
	var a12 := p1.lerp(p2, t)
	return a01.lerp(a12, t)


static func _cubic(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var a01 := p0.lerp(p1, t)
	var a12 := p1.lerp(p2, t)
	var a23 := p2.lerp(p3, t)
	var b01 := a01.lerp(a12, t)
	var b12 := a12.lerp(a23, t)
	return b01.lerp(b12, t)


static func _fmt(p: Vector2) -> String:
	return "%s,%s" % [_num(p.x), _num(p.y)]


static func _num(v: float) -> String:
	if is_equal_approx(v, roundf(v)):
		return str(int(roundf(v)))
	return String.num(v, 3)
