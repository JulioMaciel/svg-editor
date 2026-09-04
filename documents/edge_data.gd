class_name EdgeData
extends RefCounted
## One edge (connectivity only) between two vertex ids, with an optional bezier curve and a layer
## assignment. Plain data + JSON (de)serialization.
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
##
## An edge has no visible stroke of its own -- every edge is always part of some face's loop (an
## ordinary shape, a ribbon-shape line, or a border), and the face's own fill is what's visible.
## CanvasView still draws a selection/hover highlight over an edge's geometry so it stays
## locatable while editing, but that highlight is a fixed theme color, not a per-edge field.

enum CurveKind { STRAIGHT, QUAD, CUBIC }

var a: int
var b: int
var layer: int
var curve: int = CurveKind.STRAIGHT
var cp1: Vector2 = Vector2.ZERO
var cp2: Vector2 = Vector2.ZERO
var extra_cp1: Array[Vector2] = []  # optional extra "force" handles blended with cp1, see class doc
var extra_cp2: Array[Vector2] = []  # ditto for cp2 (CUBIC only)
var hidden: bool = false  # Layers panel shape-row eye toggle -- editor-only (canvas draw + picking), still exports/bakes
var border_authored: bool = false  # only meaningful on a Border's own boundary edge: its curve was hand-edited, so TopologyOps._copy_border_edge_curve stops overwriting it from the parent edge. Set by every user-facing curve mutator below; cleared by TopologyOps.reset_border_edits. See .claude/docs/BORDER_SHAPES.md.
var name: String = ""  # Layers panel shape-row custom name; "" falls back to the auto "Shape N" label


func _init(p_a: int = 0, p_b: int = 0, p_layer: int = 0) -> void:
	a = p_a
	b = p_b
	layer = p_layer


func has_vertex(v: int) -> bool:
	return a == v or b == v


func is_curved() -> bool:
	return curve != CurveKind.STRAIGHT


## Cycles STRAIGHT -> QUAD -> CUBIC -> STRAIGHT. Leaves cp1/cp2 untouched — a fresh edge's are
## zero, so cycling through a never-bent edge stays visually straight until a handle is dragged.
##
## Raw kind flip with NO control-point conversion: on an already-bent edge this reinterprets what
## cp1 is an offset *from* (chord midpoint <-> endpoint `a`) without moving it, so the drawn curve
## jumps. Prefer `set_kind_converted()` for anything user-facing — this stays only for callers that
## genuinely want the untouched-offsets behavior.
func cycle_kind() -> void:
	curve = (curve + 1) % 3
	border_authored = true


## Switches this edge to `kind`, converting the existing control points so the drawn curve stays as
## close as possible instead of jumping the way `cycle_kind()` does. QUAD -> CUBIC is an exact
## degree elevation (same curve, sampled identically); CUBIC -> QUAD is the standard least-squares
## degree reduction, so it's necessarily approximate — a real S-curve can't be a quadratic, and
## collapsing one to its best single-control fit is the point of the conversion.
##
## Extra "force" handles are cleared on every conversion, same as
## `TopologyOps.continue_curve_to_neighbor` and `subdivide` already do: an extra is stored as an
## offset from its slot's anchor, and every conversion moves that anchor, so carrying them across
## would silently relocate each one.
##
## Returns false (mutating nothing) when the edge is already `kind`, so a caller can skip opening
## an undo step for a no-op.
func set_kind_converted(pa: Vector2, pb: Vector2, kind: int) -> bool:
	if kind == curve:
		return false
	var mid := (pa + pb) * 0.5
	match kind:
		CurveKind.STRAIGHT:
			cp1 = Vector2.ZERO
			cp2 = Vector2.ZERO
		CurveKind.QUAD:
			# The quadratic control that best fits the cubic (least-squares degree reduction);
			# from a STRAIGHT edge there's nothing to fit, so cp1 stays zero and the lone handle
			# starts life sitting on the chord midpoint — exactly how a fresh bend begins today.
			if curve == CurveKind.CUBIC:
				var c1 := pa + effective_cp1()
				var c2 := pb + effective_cp2()
				cp1 = (3.0 * (c1 + c2) - (pa + pb)) / 4.0 - mid
			else:
				cp1 = Vector2.ZERO
			cp2 = Vector2.ZERO
		CurveKind.CUBIC:
			if curve == CurveKind.QUAD:
				# Exact degree elevation of Q into a cubic: both handles pull 2/3 of the way from
				# their own endpoint toward the quadratic's single control point.
				var q := mid + effective_cp1()
				cp1 = (q - pa) * (2.0 / 3.0)
				cp2 = (q - pb) * (2.0 / 3.0)
			else:
				# The exact cubic form of a straight line: handles at the 1/3 and 2/3 chord points.
				# Deliberately NOT Vector2.ZERO, which would stack both handles right on top of the
				# two vertices where they're unpickable (PICK_TOL would resolve the vertex first).
				cp1 = (pb - pa) / 3.0
				cp2 = (pa - pb) / 3.0
		_:
			return false
	extra_cp1.clear()
	extra_cp2.clear()
	curve = kind
	border_authored = true
	return true


func to_json() -> Dictionary:
	var d := {"a": a, "b": b, "layer": layer}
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
	if border_authored:
		d["border_authored"] = true
	if not name.is_empty():
		d["name"] = name
	return d


static func from_json(d: Dictionary) -> EdgeData:
	var e := EdgeData.new(int(d.get("a", 0)), int(d.get("b", 0)), int(d.get("layer", 0)))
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
	e.border_authored = bool(d.get("border_authored", false))
	e.name = String(d.get("name", ""))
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
	border_authored = true  # every caller is a user gesture; harmless on a non-border edge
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


## Copies slot `from_slot`'s bow onto the opposite slot, reflected about the chord's perpendicular
## bisector, so the edge ends up symmetric about its own middle -- the "I shaped one end, make the
## other match" action. CUBIC only (the two slots are what's being mirrored); returns false on any
## other kind or a degenerate chord.
##
## Only the component ALONG the chord is negated; the perpendicular component is copied as-is.
## Reflecting both would flip the bow to the other side of the edge, producing an S-curve rather
## than the symmetric arc the user is asking for. The source slot's extra handles come across the
## same way, replacing the target's own (a stale extra on the target would fight the mirrored
## primary, and there is no meaningful pairing between two slots' extra lists).
func mirror_slot(pa: Vector2, pb: Vector2, from_slot: int) -> bool:
	if curve != CurveKind.CUBIC:
		return false
	var chord := pb - pa
	if chord.length_squared() < 0.0000001:
		return false
	var u := chord.normalized()
	if from_slot == 0:
		cp2 = _mirror_offset(cp1, u)
		extra_cp2 = _mirror_offsets(extra_cp1, u)
	else:
		cp1 = _mirror_offset(cp2, u)
		extra_cp1 = _mirror_offsets(extra_cp2, u)
	border_authored = true
	return true


static func _mirror_offset(d: Vector2, u: Vector2) -> Vector2:
	var along := d.dot(u)
	return d - u * (along * 2.0)


static func _mirror_offsets(src: Array[Vector2], u: Vector2) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for d in src:
		out.append(_mirror_offset(d, u))
	return out


## Adds a new extra handle to `slot` (0, or 1 for CUBIC's `cp2` side) starting at absolute position
## `world`; returns its flat handle index (as `handle_points()`/`set_control_from_world()` see it),
## or -1 on a STRAIGHT edge (bend it into QUAD/CUBIC via the primary handle first -- extras are an
## addition to an existing curve, not a way to create one).
func add_extra_handle(slot: int, pa: Vector2, pb: Vector2, world: Vector2) -> int:
	if curve == CurveKind.STRAIGHT or (slot == 1 and curve != CurveKind.CUBIC):
		return -1
	border_authored = true
	var offset: Vector2 = world - _handle_anchor(slot, pa, pb)
	if slot == 1:
		extra_cp2.append(offset)
		return 1 + extra_cp1.size() + extra_cp2.size()
	extra_cp1.append(offset)
	return extra_cp1.size()


## Which slot flat handle index `idx` (as `handle_points()` ordered them) belongs to: 0 for the
## `cp1` family (chord-midpoint-anchored on a QUAD, `a`-anchored on a CUBIC), 1 for CUBIC's
## `b`-anchored `cp2` family. Returns 0 for an out-of-range index -- slot 0 always exists.
func handle_slot(idx: int) -> int:
	var layout := _handle_layout()
	if idx < 0 or idx >= layout.size():
		return 0
	return int(layout[idx].slot)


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
	border_authored = true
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
