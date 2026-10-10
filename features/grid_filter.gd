class_name GridFilter
extends RefCounted
## Pure, static filtering logic for the grid toolbar's Filter panel -- narrows a scope of face ids
## down to the ones matching a set of attribute criteria (fill colour, area, vertex count, layer,
## role, paint kind, side tag). No UI, no Settings, no document mutation: the same contract
## SvgFilter follows, so it is unit-testable without a shell and callable from
## ui/grid_filter_panel.gd through editor_shell.gd without either knowing about the other. See
## .claude/docs/FILTER.md.
##
## A grid face now has a real Outline of its own too (see .claude/docs/SHAPE_OUTLINES.md), so `outlines`/
## `outlined` below ARE a port of SvgFilter's own stroke axis (`SvgFilter.Criteria.strokes`) --
## alongside four grid-only ones with no SVG counterpart: layer, role (Normal/Instance),
## paint (Flat/Gradient/Textured) and side tag (Left/Center/Right, Top/Middle/Bottom, Inner/Outer).
##
## `stats()` snapshots a scope once; `palette()`/`ranges()`/`layers_in()`/`roles_in()`/`paints_in()`/
## `sides_in()` summarize it for the panel's chips, sliders and toggle rows; `match_ids()` re-runs
## against a `Criteria` on every control change. The snapshot is deliberately NOT re-taken on every
## criteria tick -- only editor_shell re-stats, on a real model change (see `_after_model_change`)
## -- so dragging a slider is pure Dictionary filtering, no document walk.


## A face's role, derived from its own linkage fields -- see `_role_of`.
enum Role { NORMAL, INSTANCE }
## A face's paint kind -- FaceData.tint_kind() plus the independent texture link, folded into one
## axis for the filter (texture wins display-wise since it's drawn over whichever tint is active).
enum Paint { FLAT, GRADIENT, TEXTURED }


## One filter clause set. Every array/range field empty/-1 means "no constraint on this axis" -- an
## all-default Criteria matches every row `stats()` returns.
class Criteria extends RefCounted:
	var fills: Array[Color] = []        ## empty = any fill colour; picked chip colours otherwise
	var color_tolerance: float = ColorMetric.DEFAULT_TOLERANCE
	var area_min: float = -1.0          ## cells^2, -1.0 = unbounded
	var area_max: float = -1.0
	var anchors_min: int = -1           ## loop.size()
	var anchors_max: int = -1
	var layers: Array[int] = []         ## empty = any layer
	var roles: Array[int] = []          ## empty = any; Role.*
	var paints: Array[int] = []         ## empty = any; Paint.*
	## empty = any. Axis-prefixed tokens ("h:left"/"h:center"/"h:right", "v:top"/"v:center"/
	## "v:bottom", "r:inner"/"r:outer") -- see `_sides_of`'s own doc comment for why the prefix is
	## load-bearing: FaceData.side and .side_v both use the bare string "center" for their own
	## neutral midpoint, so an unprefixed token would match either axis regardless of which the user
	## actually picked.
	var sides: Array[String] = []
	var outlined: Array[bool] = []       ## empty = any; true = has an outline, false = has none
	var outlines: Array[Color] = []      ## empty = any outline colour; picked chip colours otherwise (shares color_tolerance above)
	var invert: bool = false            ## complement WITHIN the scope stats() was built from

	## Every constraint actually set, `key=value` -- the Filter's session-log text
	## (.claude/docs/SESSION_LOG.md "Line style"); `any` when nothing narrows.
	func describe() -> String:
		var bits := PackedStringArray()
		if not fills.is_empty():
			bits.append("fill=" + GridFilter.hexes(fills))
		if not outlines.is_empty():
			bits.append("outline=" + GridFilter.hexes(outlines))
		if not fills.is_empty() or not outlines.is_empty():
			bits.append("tol=" + DebugLog.num(color_tolerance))
		GridFilter.range_bit(bits, "area", area_min, area_max)
		GridFilter.range_bit(bits, "anchors", anchors_min, anchors_max)
		if not layers.is_empty():
			bits.append("layers=" + DebugLog.ids("L", layers))
		if not roles.is_empty():
			bits.append("roles=" + GridFilter.enum_names(GridFilter.Role.keys(), roles))
		if not paints.is_empty():
			bits.append("paints=" + GridFilter.enum_names(GridFilter.Paint.keys(), paints))
		if not sides.is_empty():
			bits.append("sides=" + ",".join(sides))
		if not outlined.is_empty():
			bits.append("outlined=" + ",".join(PackedStringArray(outlined.map(func(b: bool) -> String: return str(b)))))
		if invert:
			bits.append("invert")
		return "any" if bits.is_empty() else " ".join(bits)


## `#rrggbbaa,...` -- a Criteria colour list for `describe()`.
static func hexes(colors: Array[Color]) -> String:
	var out := PackedStringArray()
	for c in colors:
		out.append("#" + c.to_html(true))
	return ",".join(out)


## Appends `key=min..max` (an open side left blank) unless both ends are unbounded (-1).
static func range_bit(bits: PackedStringArray, key: String, lo: float, hi: float) -> void:
	if lo < 0.0 and hi < 0.0:
		return
	bits.append("%s=%s..%s" % [key, DebugLog.num(lo) if lo >= 0.0 else "", DebugLog.num(hi) if hi >= 0.0 else ""])


static func enum_names(keys: Array, values: Array[int]) -> String:
	var out := PackedStringArray()
	for v in values:
		out.append(DebugLog.enum_name(keys, v))
	return ",".join(out)


## One row per face id in `scope` (or every face in the document when `scope` is empty). Hidden
## faces and faces on locked/invisible layers are included -- same "a filter can find them too"
## convention as SvgFilter.stats(include_hidden=true). Never mutates `doc`.
static func stats(doc: AssetDocument, scope: PackedInt32Array = PackedInt32Array()) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if doc == null:
		return out
	var ids: Array[int] = []
	if scope.is_empty():
		ids = doc.faces.ids()
	else:
		for id in scope:
			ids.append(int(id))
	for fid in ids:
		var f := doc.faces.get_face(fid)
		if f == null:
			continue  # a stale id from a scope captured before a delete
		var poly := FaceBoundarySampler.face_polygon(doc, f)
		var layer_data := doc.layers.get_layer(f.layer)
		out.append({
			"id": fid,
			"face": f,
			"fill": f.fill,
			"area": _face_area(poly, FaceBoundarySampler.hole_polygons(doc, f)),
			"anchors": _anchor_count(f),
			"layer": f.layer,
			"layer_name": layer_data.name if layer_data != null else "",
			"role": _role_of(f),
			"paint": _paint_of(f),
			"sides": _sides_of(f),
			"has_outline": f.has_outline(),
			"outline": f.outline_color,
			"hidden": f.hidden,
			"bbox": _bbox_of(poly),
		})
	return out


## The face's filled area, in cells^2. Approximates the bake's own math by sampling each edge's curve
## the same way FaceBoundarySampler already does for export -- not a third area implementation.
static func _face_area(poly: PackedVector2Array, holes: Array[PackedVector2Array] = []) -> float:
	var area := absf(TopologyOps.signed_area(poly))
	for hole in holes:
		area -= absf(TopologyOps.signed_area(hole))
	return maxf(area, 0.0)


## Anchors across every ring of the face (outer and holes).
static func _anchor_count(f: FaceData) -> int:
	var n := f.loop.size()
	for ring in f.holes:
		n += ring.size()
	return n


static func _role_of(f: FaceData) -> int:
	if f.instance_of != -1 or f.component_master:
		return Role.INSTANCE
	return Role.NORMAL


static func _paint_of(f: FaceData) -> int:
	if f.pattern_recipe != -1:
		return Paint.TEXTURED
	if f.gradient != null:
		return Paint.GRADIENT
	return Paint.FLAT


static func role_label(role: int) -> String:
	match role:
		Role.INSTANCE: return "Instance"
		_: return "Normal"


static func paint_label(paint: int) -> String:
	match paint:
		Paint.GRADIENT: return "Gradient"
		Paint.TEXTURED: return "Textured"
		_: return "Flat"


static func outline_label(outlined: bool) -> String:
	return "Outlined" if outlined else "No outline"


## Axis-prefixed so "center" (shared vocabulary between the horizontal and vertical axis, per
## CLAUDE.md's "Directional duplicate naming") never collides between FaceData.side and .side_v --
## an unprefixed "center" token would otherwise match a face tagged on EITHER axis regardless of
## which one the user actually picked in the panel.
static func _sides_of(f: FaceData) -> PackedStringArray:
	var out := PackedStringArray()
	if not f.side.is_empty():
		out.append("h:" + f.side)
	if not f.side_v.is_empty():
		out.append("v:" + f.side_v)
	if not f.side_r.is_empty():
		out.append("r:" + f.side_r)
	return out


## Display text for one of `_sides_of`'s axis-prefixed tokens, e.g. "h:left" -> "Left".
static func side_label(token: String) -> String:
	var bare := token.substr(2)
	return bare.capitalize()


static func _bbox_of(poly: PackedVector2Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var r := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		r = r.expand(p)
	return r


## Distinct colours across `rows[color_key]` ("fill" or "outline"), clustered greedily under
## `tolerance` (`ColorMetric.distance`) -- each cluster anchors on its first member. Sorted by
## member count descending so the dominant colours chip first. Each entry: {color, count, ids}.
## `gate_key` empty (the default) keeps every row -- every face has a fill, unlike an SVG PATH, so
## the FILL axis needs no presence gate; `gate_key = "has_outline"` is the OUTLINE COLOUR axis's own
## call, the same keyed/gated shape SvgFilter.palette(rows, key, tolerance) already established.
static func palette(rows: Array[Dictionary], tolerance: float, color_key := "fill",
		gate_key := "") -> Array[Dictionary]:
	var clusters: Array[Dictionary] = []
	for row in rows:
		if not gate_key.is_empty() and not bool(row.get(gate_key, false)):
			continue
		var c: Color = row[color_key]
		var id := int(row["id"])
		var placed := false
		for cluster in clusters:
			var cluster_color: Color = cluster["color"]
			if ColorMetric.distance(cluster_color, c) < tolerance:
				(cluster["ids"] as Array[int]).append(id)
				placed = true
				break
		if not placed:
			clusters.append({"color": c, "ids": [id] as Array[int]})
	var result: Array[Dictionary] = []
	for cluster in clusters:
		result.append({
			"color": cluster["color"],
			"count": (cluster["ids"] as Array[int]).size(),
			"ids": cluster["ids"],
		})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["count"]) > int(b["count"]))
	return result


## The scope's own area/anchor span, for seeding the panel's sliders. Zeroed for an empty scope.
static func ranges(rows: Array[Dictionary]) -> Dictionary:
	if rows.is_empty():
		return {"area_min": 0.0, "area_max": 0.0, "anchors_min": 0, "anchors_max": 0}
	var area_min := INF
	var area_max := 0.0
	var anchors_min := -1
	var anchors_max := 0
	for row in rows:
		var a := float(row["area"])
		area_min = minf(area_min, a)
		area_max = maxf(area_max, a)
		var ac := int(row["anchors"])
		anchors_min = ac if anchors_min == -1 else mini(anchors_min, ac)
		anchors_max = maxi(anchors_max, ac)
	return {"area_min": area_min, "area_max": area_max, "anchors_min": anchors_min, "anchors_max": anchors_max}


## Distinct layers present in `rows`, first-seen order, each paired with its display name and member
## count -- lets the panel only offer the LAYER section, and only the layers actually in scope,
## rather than every layer in the document. Each entry: {id, name, count}.
static func layers_in(rows: Array[Dictionary]) -> Array[Dictionary]:
	var order: Array[int] = []
	var counts: Dictionary[int, int] = {}
	var names: Dictionary[int, String] = {}
	for row in rows:
		var l := int(row["layer"])
		if not counts.has(l):
			order.append(l)
			names[l] = String(row["layer_name"])
		counts[l] = counts.get(l, 0) + 1
	var out: Array[Dictionary] = []
	for l in order:
		out.append({"id": l, "name": names[l], "count": counts[l]})
	return out


## Distinct Role values present in `rows`, each with its member count -- the panel hides the ROLE
## section entirely when the scope is all one role (e.g. every row a plain Normal face, the common
## case). Each entry: {role, count}.
static func roles_in(rows: Array[Dictionary]) -> Array[Dictionary]:
	var order: Array[int] = []
	var counts: Dictionary[int, int] = {}
	for row in rows:
		var r := int(row["role"])
		counts[r] = counts.get(r, 0) + 1
		if counts[r] == 1:
			order.append(r)
	var out: Array[Dictionary] = []
	for r in order:
		out.append({"role": r, "count": counts[r]})
	return out


## Distinct Paint values present in `rows`, each with its member count -- same self-hiding idea as
## roles_in. Each entry: {paint, count}.
static func paints_in(rows: Array[Dictionary]) -> Array[Dictionary]:
	var order: Array[int] = []
	var counts: Dictionary[int, int] = {}
	for row in rows:
		var p := int(row["paint"])
		counts[p] = counts.get(p, 0) + 1
		if counts[p] == 1:
			order.append(p)
	var out: Array[Dictionary] = []
	for p in order:
		out.append({"paint": p, "count": counts[p]})
	return out


## Distinct outline-presence values present in `rows`, each with its member count -- same self-hiding
## idea as roles_in/paints_in: the panel hides the OUTLINE section when the scope is uniformly
## outlined or uniformly unoutlined. Each entry: {outlined, count}.
static func outlines_in(rows: Array[Dictionary]) -> Array[Dictionary]:
	var order: Array[bool] = []
	var counts: Dictionary[bool, int] = {}
	for row in rows:
		var s := bool(row["has_outline"])
		counts[s] = counts.get(s, 0) + 1
		if counts[s] == 1:
			order.append(s)
	var out: Array[Dictionary] = []
	for s in order:
		out.append({"outlined": s, "count": counts[s]})
	return out


## Distinct side-tag tokens present in `rows` across all three axes at once, each with its member
## count -- the panel splits them back into their own L/C/R, T/M/B, In/Out rows (see `side_label`)
## and hides whichever row has nothing tagged. Each entry: {token, count}.
static func sides_in(rows: Array[Dictionary]) -> Array[Dictionary]:
	var order: Array[String] = []
	var counts: Dictionary[String, int] = {}
	for row in rows:
		var row_sides: PackedStringArray = row["sides"]
		for s in row_sides:
			counts[s] = counts.get(s, 0) + 1
			if counts[s] == 1:
				order.append(s)
	var out: Array[Dictionary] = []
	for s in order:
		out.append({"token": s, "count": counts[s]})
	return out


## Ids from `rows` matching every active clause in `c`, ANDed; `c.invert` returns the complement
## WITHIN `rows` (never outside it -- `rows` is already the pinned scope, see the class doc comment).
static func match_ids(rows: Array[Dictionary], c: Criteria) -> PackedInt32Array:
	var out := PackedInt32Array()
	for row in rows:
		if _row_matches(row, c) != c.invert:
			out.append(int(row["id"]))
	return out


static func _row_matches(row: Dictionary, c: Criteria) -> bool:
	if not c.fills.is_empty():
		var fill: Color = row["fill"]
		if not _color_in(fill, c.fills, c.color_tolerance):
			return false
	if c.area_min >= 0.0 and float(row["area"]) < c.area_min:
		return false
	if c.area_max >= 0.0 and float(row["area"]) > c.area_max:
		return false
	if c.anchors_min >= 0 and int(row["anchors"]) < c.anchors_min:
		return false
	if c.anchors_max >= 0 and int(row["anchors"]) > c.anchors_max:
		return false
	if not c.layers.is_empty() and not c.layers.has(int(row["layer"])):
		return false
	if not c.roles.is_empty() and not c.roles.has(int(row["role"])):
		return false
	if not c.paints.is_empty() and not c.paints.has(int(row["paint"])):
		return false
	if not c.sides.is_empty():
		var row_sides: PackedStringArray = row["sides"]
		var any_match := false
		for s in c.sides:
			if row_sides.has(s):
				any_match = true
				break
		if not any_match:
			return false
	if not c.outlined.is_empty() and not c.outlined.has(bool(row["has_outline"])):
		return false
	if not c.outlines.is_empty():
		if not bool(row["has_outline"]) or not _color_in(row["outline"], c.outlines, c.color_tolerance):
			return false
	return true


static func _color_in(c: Color, palette_colors: Array[Color], tolerance: float) -> bool:
	for p in palette_colors:
		if ColorMetric.distance(c, p) < tolerance:
			return true
	return false
