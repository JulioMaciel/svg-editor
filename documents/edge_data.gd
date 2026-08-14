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
##
## Each of `cp1`/`cp2` is a "slot" that can additionally carry any number of `extra_cp1`/
## `extra_cp2` offsets (optional, empty by default) -- extra "force" handles for the same slot.
## The curve is still an ordinary QUAD/CUBIC bezier: the point actually fed into the bezier math for
## a slot is the arithmetic mean of its primary offset + its extras (`effective_cp1`/`effective_cp2`),
## which is mathematically identical to averaging what each handle would draw alone (a bezier is
## linear in its control point). `handle_points()` still exposes every individual handle
## (primary + extras) for picking/dragging/drawing -- only the blended point feeds the curve.

enum CurveKind { STRAIGHT, QUAD, CUBIC }

var a: int
var b: int
var layer: int
var stroke: Color
var width: float  # grid-cell units (1.0 = one full cell wide) -- scaled to px at each render site (CanvasView by _base_cell_px*zoom, SvgExporter by px_per_cell)
var roughness: float = 0.0  # hand-drawn jitter amount (0 = solid)
var bowing: float = 0.0  # hand-drawn bend amount
var sketch_passes: int = 1  # hand-drawn stroke-pass count
var dash_length: float = 0.0  # dash length (px), 0 = solid
var dash_gap: float = 0.0  # dash gap (px)
var cap: int = StrokeRibbon.Cap.ROUND  # stroke cap
var join: int = StrokeRibbon.Join.ROUND  # stroke join
var line_count: int = 1  # parallel-line count
var line_gap: float = 0.0  # parallel-line gap (px)
var curve: int = CurveKind.STRAIGHT
var cp1: Vector2 = Vector2.ZERO
var cp2: Vector2 = Vector2.ZERO
var extra_cp1: Array[Vector2] = []  # optional extra "force" handles blended with cp1, see class doc
var extra_cp2: Array[Vector2] = []  # ditto for cp2 (CUBIC only)
var hidden: bool = false  # Layers panel shape-row eye toggle -- editor-only (canvas draw + picking), still exports/bakes
var outline_hidden: bool = false  # Layers panel shape-row outline toggle -- editor-only canvas DRAW hide of just this edge's stroke (picking untouched, fill/shape stays visible), still exports/bakes
var name: String = ""  # Layers panel shape-row custom name (standalone-line shapes only); "" falls back to "Shape N"
var gradient: EdgeGradient = null  # linear stroke gradient, no stored axis -- see CLAUDE.md's edge-gradient standing decision


func _init(p_a: int = 0, p_b: int = 0, p_layer: int = 0, p_stroke: Color = Color.WHITE, p_width: float = 0.1,
		p_roughness: float = 0.0, p_bowing: float = 0.0, p_sketch_passes: int = 1,
		p_dash_length: float = 0.0, p_dash_gap: float = 0.0, p_cap: int = StrokeRibbon.Cap.ROUND,
		p_join: int = StrokeRibbon.Join.ROUND, p_line_count: int = 1, p_line_gap: float = 0.0) -> void:
	a = p_a
	b = p_b
	layer = p_layer
	stroke = p_stroke
	width = p_width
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
		if not extra_cp1.is_empty():
			d["extra_cp1"] = extra_cp1.map(func(v: Vector2) -> Array: return [v.x, v.y])
		if not extra_cp2.is_empty():
			d["extra_cp2"] = extra_cp2.map(func(v: Vector2) -> Array: return [v.x, v.y])
	if hidden:
		d["hidden"] = true
	if outline_hidden:
		d["outline_hidden"] = true
	if not name.is_empty():
		d["name"] = name
	if gradient != null:
		d["gradient"] = gradient.to_json()
	return d


static func from_json(d: Dictionary) -> EdgeData:
	var e := EdgeData.new(
		int(d.get("a", 0)),
		int(d.get("b", 0)),
		int(d.get("layer", 0)),
		Color.html(String(d.get("stroke", "ffffffff"))),
		float(d.get("width", 0.1)),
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
	for pair: Array in d.get("extra_cp1", []) as Array:
		e.extra_cp1.append(Vector2(float(pair[0]), float(pair[1])))
	for pair: Array in d.get("extra_cp2", []) as Array:
		e.extra_cp2.append(Vector2(float(pair[0]), float(pair[1])))
	e.hidden = bool(d.get("hidden", false))
	e.outline_hidden = bool(d.get("outline_hidden", false))
	e.name = String(d.get("name", ""))
	if d.has("gradient"):
		e.gradient = EdgeGradient.from_json(d["gradient"])
	return e


## Absolute control points for the curve given endpoint cell positions `pa`/`pb` (empty for
## STRAIGHT, 1 point for QUAD, 2 for CUBIC) -- each already blended with that slot's extra handles
## (see `effective_cp1`/`effective_cp2`), the one place every curve-math method (`sample`,
## `svg_tail`, `oriented_svg_tail`, `subdivide`) reads control points from, so extras apply
## everywhere for free.
func abs_controls(pa: Vector2, pb: Vector2) -> PackedVector2Array:
	match curve:
		CurveKind.QUAD:
			return PackedVector2Array([(pa + pb) * 0.5 + effective_cp1()])
		CurveKind.CUBIC:
			return PackedVector2Array([pa + effective_cp1(), pb + effective_cp2()])
	return PackedVector2Array()


## The blended (arithmetic-mean) point actually fed into the bezier for the `cp1`/`cp2` slot --
## just the primary offset when there are no extras.
func effective_cp1() -> Vector2:
	return _effective(cp1, extra_cp1)


func effective_cp2() -> Vector2:
	return _effective(cp2, extra_cp2)


static func _effective(primary: Vector2, extras: Array[Vector2]) -> Vector2:
	if extras.is_empty():
		return primary
	var total := primary
	for e in extras:
		total += e
	return total / float(1 + extras.size())


## Every individual grabbable handle's absolute position (primary + extras, per slot), for UI
## (picking + drawing) -- unlike `abs_controls`, never empty and never blended: each entry is one
## draggable point, in the order `_handle_layout()` describes. A STRAIGHT edge's one "handle" is
## its chord midpoint (`cp1` is zero there), so there's always a point to grab to start bending it.
func handle_points(pa: Vector2, pb: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for h: Dictionary in _handle_layout():
		pts.append(_handle_anchor(int(h.slot), pa, pb) + _handle_offset(h))
	return pts


## Ordered list of `{slot, is_extra, extra_idx}` describing each entry `handle_points()` returns.
## `slot` 0 is `cp1`'s chord-midpoint/`a`-anchored handle family; `slot` 1 (CUBIC only) is `cp2`'s
## `b`-anchored family.
func _handle_layout() -> Array[Dictionary]:
	var layout: Array[Dictionary] = [{"slot": 0, "is_extra": false, "extra_idx": -1}]
	for i in extra_cp1.size():
		layout.append({"slot": 0, "is_extra": true, "extra_idx": i})
	if curve == CurveKind.CUBIC:
		layout.append({"slot": 1, "is_extra": false, "extra_idx": -1})
		for i in extra_cp2.size():
			layout.append({"slot": 1, "is_extra": true, "extra_idx": i})
	return layout


func _handle_anchor(slot: int, pa: Vector2, pb: Vector2) -> Vector2:
	if curve == CurveKind.CUBIC:
		return pa if slot == 0 else pb
	return (pa + pb) * 0.5


func _handle_offset(h: Dictionary) -> Vector2:
	if h.is_extra:
		var extras: Array[Vector2] = extra_cp1 if h.slot == 0 else extra_cp2
		return extras[int(h.extra_idx)]
	return cp1 if h.slot == 0 else cp2


## The anchor point (chord-midpoint or `pa`/`pb`) each entry in `handle_points()` draws its guide
## line from, same order/size.
func handle_anchors(pa: Vector2, pb: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for h: Dictionary in _handle_layout():
		pts.append(_handle_anchor(int(h.slot), pa, pb))
	return pts


## Sets the handle at flat index `idx` (as `handle_points()` ordered them) from an absolute world
## position, converting back to the stored offset. Promotes a STRAIGHT edge to QUAD when the
## primary (slot 0) handle is set, or to CUBIC when a slot-1 handle is set -- same promotion rule
## as before, extended to also address extra handles.
func set_control_from_world(pa: Vector2, pb: Vector2, idx: int, world: Vector2) -> void:
	# `idx == 1` on a not-yet-CUBIC edge with no extra_cp1 handles is the legacy "jump straight to
	# CUBIC" promotion shortcut -- `_handle_layout()` wouldn't even expose a slot-1 entry yet in
	# that state (CUBIC's cp2 slot only appears once `curve` already IS CUBIC), so this has to be
	# resolved before consulting it. Once an extra_cp1 handle exists, idx 1 legitimately addresses
	# that extra instead (real callers only ever pass an idx `handle_points()` itself produced), so
	# the shortcut backs off and falls through to the generic layout-based path below.
	if idx == 1 and curve != CurveKind.CUBIC and extra_cp1.is_empty():
		curve = CurveKind.CUBIC
		cp2 = world - pb
		return
	var layout := _handle_layout()
	if idx < 0 or idx >= layout.size():
		return
	var h: Dictionary = layout[idx]
	var slot: int = int(h.slot)
	if slot == 1:
		curve = CurveKind.CUBIC
	elif curve == CurveKind.STRAIGHT:
		curve = CurveKind.QUAD
	var offset: Vector2 = world - _handle_anchor(slot, pa, pb)
	if h.is_extra:
		if slot == 0:
			extra_cp1[int(h.extra_idx)] = offset
		else:
			extra_cp2[int(h.extra_idx)] = offset
	elif slot == 0:
		cp1 = offset
	else:
		cp2 = offset


## Adds a new extra handle to `slot` (0, or 1 for CUBIC's `cp2` side) starting at absolute position
## `world`; returns its flat handle index (as `handle_points()`/`set_control_from_world()` see it),
## or -1 on a STRAIGHT edge (bend it into QUAD/CUBIC via the primary handle first -- extras are an
## addition to an existing curve, not a way to create one).
func add_extra_handle(slot: int, pa: Vector2, pb: Vector2, world: Vector2) -> int:
	if curve == CurveKind.STRAIGHT or (slot == 1 and curve != CurveKind.CUBIC):
		return -1
	var offset: Vector2 = world - _handle_anchor(slot, pa, pb)
	if slot == 1:
		extra_cp2.append(offset)
		return 1 + extra_cp1.size() + extra_cp2.size()
	extra_cp1.append(offset)
	return extra_cp1.size()


## Whether flat handle index `idx` (as `handle_points()` ordered them) addresses an extra handle
## rather than a primary one.
func handle_is_extra(idx: int) -> bool:
	var layout := _handle_layout()
	if idx < 0 or idx >= layout.size():
		return false
	return bool(layout[idx].is_extra)


## Removes the extra handle at flat index `idx` (a no-op if `idx` addresses the primary handle).
func remove_extra_handle(idx: int) -> void:
	var layout := _handle_layout()
	if idx < 0 or idx >= layout.size():
		return
	var h: Dictionary = layout[idx]
	if not h.is_extra:
		return
	if h.slot == 0:
		extra_cp1.remove_at(int(h.extra_idx))
	else:
		extra_cp2.remove_at(int(h.extra_idx))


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


## World-space axis endpoints [p0, p1] for this edge's own linear stroke gradient (see `gradient` /
## CLAUDE.md's edge-gradient standing decision): a short segment perpendicular to the curve's own
## direction at its midpoint (t=0.5), centered there, length == `width`. Always recomputed from
## current geometry, never stored -- reshaping/moving/bending the edge auto-refits it. Rotates with
## the edge's own angle (a vertical edge gets a horizontal axis, and vice versa). Degenerate
## (zero-length tangent, e.g. coincident endpoints) falls back to a horizontal axis.
func gradient_axis(pa: Vector2, pb: Vector2) -> PackedVector2Array:
	var mid := _midpoint(pa, pb)
	var tangent := _tangent_at_mid(pa, pb)
	var normal := Vector2(-tangent.y, tangent.x)
	normal = normal.normalized() if normal.length_squared() > 0.0000001 else Vector2(1.0, 0.0)
	var half := width * 0.5
	return PackedVector2Array([mid - normal * half, mid + normal * half])


func _midpoint(pa: Vector2, pb: Vector2) -> Vector2:
	match curve:
		CurveKind.QUAD:
			return _quad(pa, abs_controls(pa, pb)[0], pb, 0.5)
		CurveKind.CUBIC:
			var c := abs_controls(pa, pb)
			return _cubic(pa, c[0], c[1], pb, 0.5)
		_:
			return (pa + pb) * 0.5


## Tangent direction at t=0.5, via a tight finite difference around the midpoint (reuses the same
## _quad/_cubic point evaluators sample() already relies on -- no new bezier-derivative math needed).
func _tangent_at_mid(pa: Vector2, pb: Vector2) -> Vector2:
	match curve:
		CurveKind.QUAD:
			var c := abs_controls(pa, pb)[0]
			return _quad(pa, c, pb, 0.51) - _quad(pa, c, pb, 0.49)
		CurveKind.CUBIC:
			var cc := abs_controls(pa, pb)
			return _cubic(pa, cc[0], cc[1], pb, 0.51) - _cubic(pa, cc[0], cc[1], pb, 0.49)
		_:
			return pb - pa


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
