class_name SvgColorSuggest
extends RefCounted
## Pure, static logic for the SVG toolbar's "Similar Colors" panel -- clusters a scope of SvgTree
## PATH nodes (already snapshotted via SvgFilter.stats) into groups of near-identical FILL colours,
## so the user can repaint every member of a group to one target colour in bulk. Sibling of
## SvgFilter/SvgMerge: no UI, no Settings, no document mutation except `repaint` itself. See
## .claude/docs/SVG_ASSETS.md "Similar Colors".
##
## Fills only -- gradient-filled and stroke-only rows never enter a group (see `_eligible`).
## Clustering is "anchor on the dominant colour", the SAME shape SvgMerge._split_by_color_anchor
## uses and for the same reason: plain union-find chaining could put two colours further apart than
## `tolerance` from EACH OTHER in one group merely because each individually paired with something
## in between. Anchoring on the group's own largest-area colour and only admitting colours within
## `tolerance` of THAT anchor keeps every member provably within `tolerance` of the colour it might
## end up repainted to (the average -- see `_weighted_average`'s own doc comment for the bound).

## Default clustering tolerance -- SvgMerge's own colour-distance scale (0..~2.0 across full RGBA
## range), wider than SvgMerge's DEFAULT_COLOR_TOLERANCE since here nothing is silently fused: the
## user reviews and opts each group in before anything repaints.
const DEFAULT_TOLERANCE := 0.08
const MIN_TOLERANCE := SvgMerge.MIN_COLOR_TOLERANCE
const MAX_TOLERANCE := SvgMerge.MAX_COLOR_TOLERANCE


## One assignment the panel's Repaint button sends back: every id in `ids` gets `color`.
class Assignment extends RefCounted:
	var ids: PackedInt32Array = PackedInt32Array()
	var color: Color = Color.WHITE


## Groups `rows` (SvgFilter.stats' own row shape) into near-identical-fill clusters. Returns
## Array[Dictionary], sorted by total group area descending, each:
##   {"ids": PackedInt32Array, "count": int, "area": float,
##    "colors": Array[Dictionary]  -- [{"color", "count", "area", "ids", "share"}], area-desc,
##    "average": Color}            -- area-weighted mean of "colors", see _weighted_average
## Only groups with 2+ DISTINCT colours are returned -- a single already-uniform colour has nothing
## to suggest. Never mutates `rows`.
static func suggest(rows: Array[Dictionary], tolerance: float = DEFAULT_TOLERANCE) -> Array[Dictionary]:
	var distinct := _distinct_colors(rows)
	if distinct.size() < 2:
		return []
	# Area-desc (tie: count-desc) -- the dominant colour anchors first, matching SvgMerge's own
	# "topmost member" ordering convention for "the one everything else measures against".
	distinct.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(float(a["area"]), float(b["area"])):
			return float(a["area"]) > float(b["area"])
		return int(a["count"]) > int(b["count"]))

	var out: Array[Dictionary] = []
	var remaining := distinct.duplicate()
	while not remaining.is_empty():
		var anchor: Dictionary = remaining[0]
		var anchor_color: Color = anchor["color"]
		var picked: Array[Dictionary] = []
		var leftover: Array[Dictionary] = []
		for entry in remaining:
			if SvgMerge.color_distance((entry["color"] as Color), anchor_color) < tolerance:
				picked.append(entry)
			else:
				leftover.append(entry)
		remaining = leftover
		if picked.size() < 2:
			continue  # a lone colour within tolerance of nothing else -- no suggestion
		out.append(_build_group(picked))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["area"]) > float(b["area"]))
	return out


## One row per DISTINCT fill colour actually present in `rows` -- eligible rows only (see
## `_eligible`), keyed by exact Color so two on-screen-identical fills always share one bucket
## regardless of floating-point RGBA jitter from a Figma re-export (`Color.to_rgba32()` quantizes to
## 8 bits/channel, the same precision the colour actually displays at).
static func _distinct_colors(rows: Array[Dictionary]) -> Array[Dictionary]:
	var buckets: Dictionary[int, Dictionary] = {}
	for row in rows:
		if not _eligible(row):
			continue
		var c: Color = row["fill"]
		var key := c.to_rgba32()
		if not buckets.has(key):
			buckets[key] = {"color": c, "area": 0.0, "count": 0, "ids": PackedInt32Array()}
		var b: Dictionary = buckets[key]
		b["area"] = float(b["area"]) + float(row["area"])
		b["count"] = int(b["count"]) + 1
		# PackedInt32Array is a value type -- Dictionary indexing hands back a COPY, so mutating it
		# in place (`(b["ids"] as PackedInt32Array).append(...)`) silently discards the append. Pull
		# it out, mutate the local, and write it back.
		var ids: PackedInt32Array = b["ids"]
		ids.append(int(row["id"]))
		b["ids"] = ids
	var out: Array[Dictionary] = []
	for key in buckets:
		out.append(buckets[key])
	return out


## `row` fails any of these -> never enters a colour bucket at all. Fills only (no stroke-colour
## grouping -- see the class doc), and the same "would this even survive a repaint" gates SvgMerge
## applies to its own candidates: locked/hidden/gradient rows are never silently touched.
static func _eligible(row: Dictionary) -> bool:
	if not bool(row.get("has_fill", false)):
		return false
	var n: SvgNode = row.get("node")
	if n == null or n.gradient != null or n.locked or not n.visible:
		return false
	return true


## `picked` (Array[Dictionary], area-desc, size >= 2) -> one suggestion group entry.
static func _build_group(picked: Array[Dictionary]) -> Dictionary:
	var total_area := 0.0
	var total_count := 0
	var all_ids := PackedInt32Array()
	for entry in picked:
		total_area += float(entry["area"])
		total_count += int(entry["count"])
		all_ids.append_array(entry["ids"])
	# Zero-area group (e.g. every member is a degenerate/point path) falls back to count share so
	# `share` still sums to 1.0 and the panel has something meaningful to show.
	var use_count := is_zero_approx(total_area)
	var colors: Array[Dictionary] = []
	for entry in picked:
		var share := 0.0
		if use_count:
			share = float(entry["count"]) / float(total_count) if total_count > 0 else 0.0
		else:
			share = float(entry["area"]) / total_area
		colors.append({
			"color": entry["color"], "count": entry["count"], "area": entry["area"],
			"ids": entry["ids"], "share": share,
		})
	return {
		"ids": all_ids, "count": total_count, "area": total_area,
		"colors": colors, "average": _weighted_average(colors),
	}


## Area(-or-count)-weighted mean of `colors`' own `share` field, in plain sRGB. A convex combination
## of points already within `tolerance` of the group's anchor is ALSO within `tolerance` of it --
## SvgMerge.color_distance is Euclidean, and Euclidean balls are convex -- so the average is always a
## legitimate "repaint everything to this" target, never a colour the group didn't already imply.
static func _weighted_average(colors: Array[Dictionary]) -> Color:
	var r := 0.0
	var g := 0.0
	var b := 0.0
	var a := 0.0
	for entry in colors:
		var c: Color = entry["color"]
		var w := float(entry["share"])
		r += c.r * w
		g += c.g * w
		b += c.b * w
		a += c.a * w
	return Color(r, g, b, a)


## Number of nodes an `apply(tree, assignments)` call would actually repaint -- lets the shell refuse
## a no-op Repaint before pushing a dead undo step (see CLAUDE.md "Every persisted document mutation
## is an undo step"), the same precondition-before-begin_change discipline SvgMerge's confirm handler
## uses. Never mutates `tree`.
static func count_changes(tree: SvgTree, assignments: Array[Assignment]) -> int:
	var n := 0
	for a in assignments:
		for id in a.ids:
			var node := _repaintable_node(tree, id)
			if node != null and not node.fill.is_equal_approx(a.color):
				n += 1
	return n


## Sets `assignment.color` as the fill of every repaintable id in every assignment. Skips an id that
## no longer exists, is locked, gradient-filled, or already at the target colour -- the exact set
## `count_changes` counts, so the two never disagree. Returns the number of nodes actually changed.
static func repaint(tree: SvgTree, assignments: Array[Assignment]) -> int:
	var n := 0
	for a in assignments:
		for id in a.ids:
			var node := _repaintable_node(tree, id)
			if node != null and not node.fill.is_equal_approx(a.color):
				node.fill = a.color
				n += 1
	return n


static func _repaintable_node(tree: SvgTree, id: int) -> SvgNode:
	if tree == null or not tree.has(id):
		return null
	var n := tree.get_node(id)
	if n == null or n.kind != SvgNode.Kind.PATH or n.locked or n.gradient != null or not n.has_fill():
		return null
	return n
