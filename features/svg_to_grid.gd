class_name SvgToGrid
extends RefCounted
## Converts an SVG-kind AssetDocument (see .claude/docs/SVG_ASSETS.md) into a grid-kind one: every
## subpath is first REFIT to the fewest cubic segments that stay within a texel-scale tolerance
## (`BezierFit`, see that file), THEN its anchors become integer-grid vertices and its cubic handles
## become CUBIC EdgeData bows, filled subpaths become faces (an open one is implicitly closed first,
## per SVG -- `_close_filled_subpaths`), groups become layers. Pure logic -- an
## AssetDocument in, a brand-new AssetDocument out; no UI, no Settings, no AssetStore. The SRP
## sibling of SvgFlatten, which is the same model's adapter for the BAKE; this one is the adapter for
## AUTHORING.
##
## The conversion is deliberately one-way and non-destructive: the shell writes the result to a NEW
## store key and never touches the source asset. It exists so artwork imported from Figma/Illustrator
## can reach the grid-only features (Components/Instances, node-graph textures, per-vertex colours,
## Borders, side tags, mirror), none of which have an SVG counterpart.
##
## The refit pass (`_fit_tree`) is what keeps an over-anchored import -- a polyline-traced circle, a
## pen-tool path with dozens of near-collinear points -- from becoming a many-thousand-vertex grid
## mesh: real corners survive exactly, everything smooth in between collapses to as few CUBIC bows as
## the tolerance allows. It runs BEFORE `pick_scale`, so the auto grid scale is chosen from the
## already-sparse anchors, not the original dense ones. Exported pixel size is unaffected either way
## -- this only changes vertex/edge COUNT, never the silhouette beyond the fit tolerance.
##
## Lossy in exactly two places, each of which reports a warning rather than degrading silently: clip
## paths (applying one needs Clipper, which would flatten away the very curves this conversion exists
## to preserve) and `needs_raster` nodes (which carry no geometry at all). A filled+stroked shape is
## NOT lossy any more either -- it converts to a real `FaceData.stroke_*` property (see
## .claude/docs/STROKES.md), the same arbitrary-float-width/CENTER-alignment stroke the SVG node
## already had, not the fixed-1-cell Border this converter used to approximate it with. The one
## remaining narrow case is `SvgNode.PaintOrder.STROKE_FILL` (SVG's rarer "paint the stroke behind the
## fill" order) -- a grid Stroke always paints OVER its face's own fill, so that one paint order still
## warns (see `_emit_stroke`). An open/unfilled stroke is NOT lossy in shape either -- its ribbon
## outline is offset from the (already-fitted) curved centerline, same cheap "reuse the relative
## handle offsets, no real Minkowski sum" bargain `TopologyOps._copy_border_edge_curve` already makes
## for Borders. A hole subpath is NOT one of these either -- it becomes its own transparent face linked
## via `FaceData.hole_of` (`TopologyOps.add_hole`'s own representation, now a first-class grid-model
## feature -- see .claude/docs/HOLES.md), and `StrokeBoundarySampler`'s grid branch bakes it as a
## genuine cutout in both the SDF and the colour pass, not merely a same-shape approximation. No
## warning: nothing is actually lost.

## Bezier flatness unit for the throwaway polylines used to classify holes. Matches
## SvgFlatten.DEFAULT_UNIT so both agree about what a ring's shape is.
const SAMPLE_UNIT := 64.0
## Upper clamp on the auto-chosen grid scale, independent of px_per_cell -- a factor past this makes
## coordinates unwieldy to hand-edit for no visible gain.
const MAX_SCALE := 32
## The refit pass's tolerance, in exported texels -- half a texel of deviation from the original
## curve, converted to each node's own local coordinate space by `_fit_tolerance` (same conversion
## SvgSimplify.local_tolerance makes, kept as its own small copy -- see that file's own doc comment
## on why these stay two independent pure-logic files).
const FIT_TOLERANCE_TEXELS := 0.5


## Converts `src` (an SVG-kind document) into a fresh grid-kind one.
## Returns {"doc": AssetDocument, "warnings": Array[String], "scale": int, "anchors_before": int,
## "anchors_after": int}; `doc` is null and `warnings` explains why if `src` isn't an SVG document.
static func convert(src: AssetDocument) -> Dictionary:
	var warnings: Array[String] = []
	if src == null or not src.is_svg():
		warnings.append("not an SVG asset -- nothing to convert")
		return {"doc": null, "warnings": warnings, "scale": 1, "anchors_before": 0, "anchors_after": 0}

	# Refit on a CLONE, never the source tree itself -- convert() must not mutate `src` (the shell
	# writes the result to a sibling key and leaves the original asset untouched).
	var tree := SvgTree.new()
	tree.from_json(src.svg.to_json())
	# BEFORE the fit, so a wrap segment this closes is fitted like any other -- and before
	# `pick_scale`, whose `segment_count` would otherwise not measure it.
	_close_filled_subpaths(tree)
	var fit_report := _fit_tree(tree, src.px_per_cell)

	var scale := pick_scale(tree, src.px_per_cell)
	var doc := AssetDocument.new()
	# Asset-level metadata lives on the document rather than on either geometry model, so it carries
	# over untouched -- see AssetDocument.kind's own comment and SVG_ASSETS.md's "two seams".
	doc.render_category = src.render_category
	doc.creature_facing = src.creature_facing
	doc.color_variant_count = src.color_variant_count
	doc.terrain_family = src.terrain_family
	# The refit pass means every curved segment is now a deliberate, load-bearing CUBIC bow rather
	# than incidental leftover handle data -- always render it, regardless of what the source
	# document's own (irrelevant, SVG-side) curved_faces default happened to be.
	doc.curved_faces = true
	doc.reference.from_json(src.reference.to_json())  # a real copy, not a shared instance
	# Same compensation TopologyOps.scale_whole_document makes: a k-times finer grid with k-times
	# fewer pixels per cell exports at the identical pixel size.
	doc.px_per_cell = maxi(1, int(roundf(float(src.px_per_cell) / float(scale))))
	doc.tile_period = src.tile_period * scale if src.tile_period > 0 else 0

	var state := {"root_layer_free": true, "warnings": warnings, "scale": scale}
	for root in tree.roots():
		_visit(tree, int(root), Transform2D.IDENTITY, -1, 0, doc, state)
	# Empty groups (svgrepo.com routinely exports empty "bgCarrier"/"tracerCarrier" placeholder
	# wrappers, which is exactly what claimed these) and a loose-path layer nothing ever landed in
	# both leave a layer with zero content -- prune rather than leave permanent clutter in the panel.
	_prune_empty_layers(doc)
	return {"doc": doc, "warnings": warnings, "scale": scale,
		"anchors_before": fit_report["anchors_before"], "anchors_after": fit_report["anchors_after"]}


## Marks every subpath of a FILLED node closed, in place on `tree` (always the clone, never `src`).
##
## SVG fills an open subpath by implicitly closing it -- `SvgFlatten._append_fill` is built on that
## rule and ignores `closed` entirely, so the SVG kind renders such a shape correctly. This converter
## keys its whole face pass off `SvgSubpath.closed` instead, and that was the ONE place the two seams
## disagreed: an open subpath of a fill-only node matched neither `_emit_path`'s face pass (gated on
## `closed`) nor `_emit_ribbon` (which returns at once without a stroke), so it converted to nothing
## at all -- no vertex, no edge, no face, no warning. Real bug, 2026-09-22: an imported asset whose
## exporter closed its paths by repeating the start coordinate rather than with `Z` (which is the only
## thing `SvgPathParser._close_subpath` sets the flag from) lost 286 of its 300 subpaths. It also took
## the 14 survivors' nesting with it -- `_hole_parents` classifies from sampled rings, so a closed
## subpath inside an open outer is still tagged a hole, and with that outer never emitted, 8 of the 14
## came out as alpha-0 faces whose `hole_of` was left at -1: invisible, parented to nothing.
##
## Normalizing here rather than at each of the three use sites is what keeps `_emit_path`, `_hole_parents`
## and `pick_scale` all reading one already-consistent flag.
##
## An UNFILLED node is deliberately left alone: its open subpath is a centerline whose grid counterpart
## is a capped ribbon (`_emit_ribbon`), and closing it would join the two caps into a loop.
static func _close_filled_subpaths(tree: SvgTree) -> void:
	for id in tree.ids():
		var n := tree.get_node(id)
		if n == null or n.needs_raster or not n.has_fill():
			continue
		for sp in n.subpaths:
			if sp.closed or sp.size() < 3:
				continue
			sp.closed = true
			# Same duplicate-anchor collapse `SvgPathParser._close_subpath` makes for a real `Z`:
			# a path that closed itself by repeating its start point would otherwise carry a
			# zero-length wrap segment, and the duplicate's arriving handle -- the closing curve's
			# own bow -- has to move onto the anchor it duplicates or that bow is lost.
			var last := sp.size() - 1
			if sp.anchors[last].is_equal_approx(sp.anchors[0]):
				sp.in_handles[0] = sp.in_handles[last]
				sp.remove_anchor(last)


## Replaces every non-raster PATH's subpaths with `BezierFit.fit_subpath`'s output, in place on
## `tree`. Returns {"anchors_before": int, "anchors_after": int} for the caller's own log line.
static func _fit_tree(tree: SvgTree, px_per_cell: int) -> Dictionary:
	var before := 0
	var after := 0
	for id in tree.ids():
		var n := tree.get_node(id)
		if n == null or n.kind != SvgNode.Kind.PATH or n.needs_raster or n.subpaths.is_empty():
			continue
		var local_tol := _fit_tolerance(tree, id, px_per_cell)
		var fitted: Array[SvgSubpath] = []
		for sp in n.subpaths:
			before += sp.size()
			var out_sp := BezierFit.fit_subpath(sp, local_tol)
			after += out_sp.size()
			fitted.append(out_sp)
		n.subpaths = fitted
	return {"anchors_before": before, "anchors_after": after}


## Half a texel's worth of local-space slack, converted from the node's own world scale -- the exact
## same formula SvgSimplify.local_tolerance uses for its own anchor-reduction pass (a node inside a
## heavily scaled group needs a proportionally smaller local tolerance to move the same amount on
## screen), kept as an independent copy here for the same "two small pure-logic files, no coupling"
## reason SvgSimplify's own doc comment gives.
static func _fit_tolerance(tree: SvgTree, id: int, px_per_cell: int) -> float:
	var scale := SvgFlatten.transform_scale(tree.world_transform(id))
	if scale < 1e-6:
		scale = 1e-6
	return (FIT_TOLERANCE_TEXELS / float(maxi(px_per_cell, 1))) / scale


## The integer factor every SVG coordinate is multiplied by before rounding onto the grid.
##
## Grid vertices are integer by convention (TopologyOps.is_off_grid; EditTool refuses to drag,
## dissolve, insert on or bend an off-grid vertex), while SVG anchors are arbitrary floats -- so
## rounding a sub-cell shape at 1x would collapse neighbouring anchors onto one cell and destroy it.
## Scaling UP instead is lossless in shape and costs only grid density.
##
## Chosen as the smallest power of two that keeps every pair of CONSECUTIVE anchors at least one
## whole cell apart, clamped to px_per_cell (past which the grid is finer than one exported texel,
## which buys nothing) and to MAX_SCALE.
##
## Takes the already-FITTED tree (see `_fit_tree`), not an AssetDocument -- the whole point of
## fitting first is that a dense polyline's redundant anchors no longer inflate the chosen scale.
static func pick_scale(tree: SvgTree, px_per_cell: int) -> int:
	if tree == null:
		return 1
	var cap := clampi(mini(px_per_cell, MAX_SCALE), 1, MAX_SCALE)
	var min_gap := INF
	for entry in tree.draw_list(true):
		var n := tree.get_node(int(entry["id"]))
		if n == null:
			continue
		var xf: Transform2D = entry["xform"]
		for sp in n.subpaths:
			var pts := sp.transformed(xf).anchors
			var count := pts.size()
			if count < 2:
				continue
			var segs := count if sp.closed else count - 1
			for i in segs:
				var d := pts[i].distance_to(pts[(i + 1) % count])
				if d > 0.0001 and d < min_gap:
					min_gap = d
	if min_gap == INF or min_gap >= 1.0:
		return 1
	var k := 1
	while k < cap and float(k) * min_gap < 1.0:
		k *= 2
	return k


## Depth-first over the tree in paint order, mirroring SvgTree.draw_list's own walk -- but done here
## rather than consuming draw_list because draw_list deliberately does NOT emit groups, and groups
## are exactly what becomes a layer.
##
## `layer_id` is the layer the caller established (-1 = none yet, i.e. still above the top level);
## `depth` counts GROUP nesting, not tree depth.
static func _visit(tree: SvgTree, id: int, xf: Transform2D, layer_id: int, depth: int,
		doc: AssetDocument, state: Dictionary) -> void:
	var n := tree.get_node(id)
	if n == null:
		return
	var world := xf * n.transform
	if n.is_group():
		var target := _layer_for_group(n, layer_id, depth, doc, state)
		for child in n.children:
			_visit(tree, int(child), world, target, depth + 1, doc, state)
		return
	var target_layer := layer_id
	if target_layer == -1:
		target_layer = _loose_layer(doc, state)
	_emit_path(n, world, target_layer, doc, state)


## The layer a group's children land in. LayerData.parent_id allows exactly ONE level of sub-layer
## while SVG groups nest arbitrarily, so anything deeper is folded into the nearest sub-layer with a
## warning -- silently dropping the structure would lose names the user authored.
static func _layer_for_group(n: SvgNode, layer_id: int, depth: int, doc: AssetDocument,
		state: Dictionary) -> int:
	var warnings: Array[String] = state["warnings"]
	var made := -1
	if depth == 0:
		made = _claim_top_layer(doc, state, n.name)
	elif depth == 1 and layer_id != -1:
		made = doc.layers.add_sub_layer(layer_id, n.name)
	if made == -1:
		warnings.append("group \"%s\" nested %d deep -- flattened into its nearest layer (the grid model allows one level of sub-layers)" % [_label(n), depth])
		return layer_id if layer_id != -1 else _loose_layer(doc, state)
	var l := doc.layers.get_layer(made)
	l.visible = n.visible
	l.locked = n.locked
	l.opacity = n.opacity
	return made


## The first top-level layer reuses the one AssetDocument._init always creates, so a converted asset
## never carries a stray empty "Layer 1" under everything. Every later one is a plain add().
static func _claim_top_layer(doc: AssetDocument, state: Dictionary, name: String) -> int:
	if bool(state["root_layer_free"]):
		state["root_layer_free"] = false
		var order := doc.layers.order()
		if not order.is_empty():
			var id: int = order[0]
			if not name.is_empty():
				doc.layers.rename(id, name)
			return id
	return doc.layers.add(name)


## The ONE shared layer every loose top-level PATH (not wrapped in any group) lands on -- claimed
## once, cached in `state`, and reused for every subsequent loose root path, so N stray root paths
## land on ONE layer instead of `_claim_top_layer` minting a fresh (and, in practice, usually still
## empty -- see `_prune_empty_layers`) one per path. A real SVG icon export routinely carries several
## of these (e.g. leftover single-color accent paths a tool didn't bother wrapping in a group).
static func _loose_layer(doc: AssetDocument, state: Dictionary) -> int:
	if not state.has("loose_layer"):
		state["loose_layer"] = _claim_top_layer(doc, state, "")
	return int(state["loose_layer"])


## Removes every layer (and sub-layer) that ended up with no faces and no edges of its own once the
## whole tree has been walked -- an empty svgrepo.com "bgCarrier"/"tracerCarrier" placeholder group,
## or the shared `_loose_layer` when nothing that landed on it actually produced geometry (e.g. every
## loose path in the source turned out unfilled-and-unstroked), otherwise sit as permanent clutter in
## the Layers panel forever. Bottom-up: sub-layers first, so a top-level layer that only LOOKED
## occupied because of a since-pruned empty child is correctly pruned too. Never prunes the very last
## remaining layer -- AssetDocument always has at least one (see AssetDocument._init).
static func _prune_empty_layers(doc: AssetDocument) -> void:
	for layer_id in doc.layers.order():  # order() already returns a fresh copy, safe to remove() while iterating
		if not doc.layers.is_sub_layer(layer_id):
			continue
		if _layer_is_empty(doc, layer_id):
			doc.layers.remove(layer_id)
	for layer_id in doc.layers.order():
		if doc.layers.is_sub_layer(layer_id):
			continue
		if doc.layers.count() <= 1:
			break
		if _layer_is_empty(doc, layer_id) and doc.layers.children_of(layer_id).is_empty():
			doc.layers.remove(layer_id)


static func _layer_is_empty(doc: AssetDocument, layer_id: int) -> bool:
	return doc.faces.ids_in_layer(layer_id).is_empty() and doc.edges.ids_in_layer(layer_id).is_empty()


## Everything one PATH node contributes: a face per filled subpath (plus a separate face per hole), a
## ribbon face per stroked-but-unfilled subpath, and a Stroke property (`_emit_stroke`) on a filled
## subpath's own face -- and on its hole's face too, since an SVG stroke applies to every subpath of
## the node, hole rims included.
##
## Every subpath of a filled node arrives already `closed` (`_close_filled_subpaths`, run on the clone
## in `convert`), so the `closed` tests below now only ever separate a filled node's subpaths from an
## unfilled one's. They are kept spelled out rather than collapsed to `n.has_fill()`: a subpath too
## short to close (under 3 anchors) stays open, and must still reach the ribbon pass.
static func _emit_path(n: SvgNode, xf: Transform2D, layer_id: int, doc: AssetDocument,
		state: Dictionary) -> void:
	var warnings: Array[String] = state["warnings"]
	if n.needs_raster:
		warnings.append("node \"%s\" needs a raster fallback (text/image/use/mask/filter/pattern) -- no geometry converted" % _label(n))
		return
	if n.subpaths.is_empty():
		return
	if n.has_clip():
		warnings.append("node \"%s\" had a clip-path -- NOT applied, its geometry is converted uncut (applying a clip would flatten the curves away)" % _label(n))
	if n.has_fill() and n.has_stroke() and n.paint_order == SvgNode.PaintOrder.STROKE_FILL:
		warnings.append("node \"%s\" paints its stroke BEHIND the fill -- the grid Stroke always paints over it (paint-order is not representable)" % _label(n))

	var scale: float = float(state["scale"])
	# point -> scale * (xf * point). Spelled out rather than via Transform2D.scaled, whose "scale the
	# whole transform including the origin" semantics are easy to misread here.
	var to_grid := Transform2D(Vector2(scale, 0.0), Vector2(0.0, scale), Vector2.ZERO) * xf

	var placed: Array[SvgSubpath] = []
	var rings: Array[PackedVector2Array] = []
	for sp in n.subpaths:
		var moved := sp.transformed(to_grid)
		placed.append(moved)
		rings.append(moved.sample(SAMPLE_UNIT))

	# Which subpaths are holes, and of which OUTER -- reuse SvgFlatten's own nesting rule verbatim
	# rather than re-deriving it, so the converted shape agrees with what the bake would have drawn.
	var hole_parent := _hole_parents(rings, n.fill_rule)
	# The true grid-cell stroke width -- transform_scale folds in both the accumulated ancestor
	# transform and the power-of-two grid scale-up (`state["scale"]`), so this is already the exact
	# quantity FaceStore.set_stroke wants, no further snapping or clamping.
	var stroke_w := n.stroke_width * SvgFlatten.transform_scale(to_grid)
	var stroke_half := stroke_w * 0.5

	# Three passes, not one: ribbons first (order doesn't matter, they're independent geometry);
	# then every OUTER subpath, so `fid_of_ring` is fully populated; then every HOLE, which needs
	# its outer's fid already known to set `hole_of`. A single interleaved pass can't guarantee that
	# order -- SVG has no rule that a hole subpath must come after its own outer in the same path.
	for i in placed.size():
		if not placed[i].closed or not n.has_fill():
			_emit_ribbon(n, placed[i], stroke_half, layer_id, doc, state)

	var fid_of_ring: Dictionary[int, int] = {}
	for i in placed.size():
		if placed[i].closed and n.has_fill() and hole_parent[i] == -1:
			var fid := _emit_face(n, placed[i], to_grid, layer_id, doc, state)
			if fid != -1:
				fid_of_ring[i] = fid
				if n.has_stroke():
					_emit_stroke(n, fid, stroke_w, doc)

	for i in placed.size():
		if not (placed[i].closed and n.has_fill() and hole_parent[i] != -1):
			continue
		var fid := _emit_face(n, placed[i], to_grid, layer_id, doc, state)
		if fid == -1:
			continue
		doc.faces.set_name(fid, "hole")
		# Transparent, NOT n.fill -- the bake and the canvas both pick a pixel's color by
		# topmost-CONTAINING-polygon (painter's algorithm, no blending -- PolygonSdf
		# .nearest_polygon_index), so a hole face painted the SAME color as its parent is
		# invisible and the "cutout" silently fills solid (the parent's own color shows right
		# through it). Alpha 0 is what actually punches a visible hole; the RGB channels are
		# kept so recoloring later (bump the alpha back up) restores the source's own hole color.
		doc.faces.set_fill(fid, Color(n.fill.r, n.fill.g, n.fill.b, 0.0))
		# Linked to its own outer's face (FaceData.hole_of, same field TopologyOps.add_hole's own
		# "Add Hole" writes) so BOTH the canvas (CanvasView._draw_bridged_face_fill) and the export
		# bake (StrokeBoundarySampler's grid branch) cut a genuine hole -- not just a same-colour
		# transparent overlay. No warning: this is the grid model's real, first-class representation
		# of a hole, not a degraded approximation of one -- see .claude/docs/HOLES.md.
		if fid_of_ring.has(hole_parent[i]):
			doc.faces.get_face(fid).hole_of = fid_of_ring[hole_parent[i]]
		# An SVG stroke applies to every subpath of the node, hole rims included -- the Border path
		# could never represent this (a hole never got a Border); a hole is its own ordinary FaceData
		# and StrokeBoundarySampler.build already bakes a cutting Hole's own stroke around its rim.
		if n.has_stroke():
			_emit_stroke(n, fid, stroke_w, doc)


## Maps each ring index to -1 (an outer) or the ring index of the OUTER it is a hole of.
## SvgFlatten.classify_rings groups outers/holes in parallel arrays but drops the original ring
## index, so both are re-associated back into `rings` by exact content match -- safe here since two
## rings that compare equal can never be an outer/hole pair OF EACH OTHER (identical rings cannot
## nest), even for a node that draws the same subpath twice.
static func _hole_parents(rings: Array[PackedVector2Array], fill_rule: int) -> Array[int]:
	var parent: Array[int] = []
	parent.resize(rings.size())
	parent.fill(-1)
	var split := SvgFlatten.classify_rings(rings, fill_rule)
	var outers: Array = split["outers"]
	var hole_lists: Array = split["holes"]
	var outer_ring_index: Array[int] = []
	for o: PackedVector2Array in outers:
		outer_ring_index.append(_find_ring(rings, o))
	for k in hole_lists.size():
		var oi: int = outer_ring_index[k]
		if oi == -1:
			continue
		for hole_ring: PackedVector2Array in (hole_lists[k] as Array):
			var hi := _find_ring(rings, hole_ring)
			if hi != -1:
				parent[hi] = oi
	return parent


static func _find_ring(rings: Array[PackedVector2Array], target: PackedVector2Array) -> int:
	for i in rings.size():
		if rings[i] == target:
			return i
	return -1


## The core shared by `_emit_face` and `_emit_ribbon`: rounds `sp` (already in `to_grid`/outline
## space) onto vertices -- the integer grid when `decimal` is false, `TopologyOps.snap_decimal`'s
## 0.1-cell grid when true (a ribbon's own existing sub-cell precision) -- collapsing consecutive
## duplicates, then adds one edge per side carrying `sp`'s own cubic handles, absorbing the rounding
## into the endpoints so the ABSOLUTE control points survive exactly (see the class doc's "Curves
## survive"). Mirrors TopologyOps.add_polygon_shape's body rather than calling it: that one takes
## Array[Vector2i] and has no hook for per-edge control points we already know exactly. Vertices are
## ALWAYS fresh (never vertex_at_or_create) because SVG nodes never share a point -- reusing one
## would make two converted shapes (or two sides of the same ribbon) drag each other.
## Returns an empty loop (with a warning appended) when fewer than 3 distinct corners survive.
static func _emit_loop(sp: SvgSubpath, layer_id: int, doc: AssetDocument, decimal: bool,
		label: String, warnings: Array[String]) -> PackedInt32Array:
	# Anchor index -> the grid position it rounded to, with consecutive duplicates collapsed.
	var kept := PackedInt32Array()
	var pos := PackedVector2Array()
	for i in sp.anchors.size():
		var p := TopologyOps.snap_decimal(sp.anchors[i]) if decimal else sp.anchors[i].round()
		if not pos.is_empty() and pos[pos.size() - 1] == p:
			continue
		pos.append(p)
		kept.append(i)
	if pos.size() > 1 and pos[pos.size() - 1] == pos[0]:
		pos.resize(pos.size() - 1)
		kept.resize(kept.size() - 1)
	if pos.size() < 3:
		warnings.append("%s had a subpath that rounded to fewer than 3 distinct corners -- skipped" % label)
		return PackedInt32Array()

	var loop := PackedInt32Array()
	for p in pos:
		loop.append(doc.vertices.add(p))
	var m := loop.size()
	for i in m:
		var j := (i + 1) % m
		var eid := doc.edges.add(loop[i], loop[j], layer_id)
		var ai := kept[i]
		var aj := kept[j]
		var c0 := sp.anchors[ai] + sp.out_handles[ai]
		var c1 := sp.anchors[aj] + sp.in_handles[aj]
		if c0 == sp.anchors[ai] and c1 == sp.anchors[aj]:
			continue
		var e := doc.edges.get_edge(eid)
		# EdgeData's CUBIC convention is cp1 = offset from endpoint a, cp2 = offset from endpoint b --
		# the identical anchor-relative frame SvgSubpath's handles already use. Subtracting the
		# ROUNDED vertex position (rather than reusing the handle offset as-is) absorbs the rounding,
		# so the absolute control points survive exactly and only the endpoints move, by under half a
		# cell. A direct field write, the same route add_polygon_shape takes -- NOT
		# set_kind_converted, which re-derives handles from a chord we would only be throwing away.
		e.curve = EdgeData.CurveKind.CUBIC
		e.cp1 = c0 - pos[i]
		e.cp2 = c1 - pos[j]
	return loop


## One closed FILLED subpath -> one face.
static func _emit_face(n: SvgNode, sp: SvgSubpath, to_grid: Transform2D, layer_id: int,
		doc: AssetDocument, state: Dictionary) -> int:
	var warnings: Array[String] = state["warnings"]
	var loop := _emit_loop(sp, layer_id, doc, false, "node \"%s\"" % _label(n), warnings)
	if loop.is_empty():
		return -1
	var fid := doc.faces.add(loop, layer_id, n.fill)
	var f := doc.faces.get_face(fid)
	f.hidden = not n.visible
	f.tint_target = n.tint_target and n.gradient == null
	f.name = n.name
	if n.gradient != null:
		# FaceGradient is literally the same type on both models, so this is a clone plus the same
		# endpoint mapping SvgFlatten._gradient_sampler applies.
		var g := n.gradient.clone()
		g.p0 = to_grid * g.p0
		g.p1 = to_grid * g.p1
		f.gradient = g
	return fid


## A stroked subpath with nothing filled behind it is the SVG spelling of a Line, whose grid
## counterpart is a closed ribbon FACE (see SVG_ASSETS.md's "What Borders and Lines become"). The
## outline is offset from `sp`'s own (already-fitted, see the class doc) centerline tangent-wise on
## both sides via `_ribbon_outline` -- the same cheap "reuse the relative handle offsets verbatim, no
## real Minkowski sum" bargain `TopologyOps._copy_border_edge_curve` already makes for Borders, so a
## bowed stroke survives as a bowed ribbon instead of a straight-edged one.
static func _emit_ribbon(n: SvgNode, sp: SvgSubpath, stroke_half: float, layer_id: int,
		doc: AssetDocument, state: Dictionary) -> void:
	if not n.has_stroke() or sp.anchors.size() < 2:
		return
	var warnings: Array[String] = state["warnings"]
	var outline := _ribbon_outline(sp, maxf(stroke_half, 0.1))
	var loop := _emit_loop(outline, layer_id, doc, true, "node \"%s\"" % _label(n), warnings)
	if loop.is_empty():
		return
	var fid := doc.faces.add(loop, layer_id, n.stroke)
	var f := doc.faces.get_face(fid)
	f.hidden = not n.visible
	f.name = n.name


## `sp` as an OPEN working polyline for offsetting: unchanged if already open; for a CLOSED ring,
## anchor 0 is duplicated onto the end (with the real wraparound segment's arriving handle, but a
## synthetic zero outgoing handle) so the offset math below can treat every input uniformly as an
## open path whose two ends happen to coincide -- the same trick the pre-fit ribbon code used
## (`cells.append(ring[0])`), now handle-aware instead of flattened to a polyline first.
static func _ribbon_working_subpath(sp: SvgSubpath) -> SvgSubpath:
	if not sp.closed:
		return sp
	var w := SvgSubpath.new()
	w.closed = false
	w.anchors = sp.anchors.duplicate()
	w.anchors.append(sp.anchors[0])
	w.in_handles = sp.in_handles.duplicate()
	w.in_handles.append(sp.in_handles[0])
	w.out_handles = sp.out_handles.duplicate()
	w.out_handles.append(Vector2.ZERO)
	return w


## Unit tangent at `w.anchors[a]`, leaving toward `w.anchors[b]` -- from the segment's own out-handle
## when bowed, else the chord.
static func _seg_tangent_at_start(w: SvgSubpath, a: int, b: int) -> Vector2:
	var h := w.out_handles[a]
	if h.length_squared() > 1e-12:
		return h.normalized()
	var d := w.anchors[b] - w.anchors[a]
	return d.normalized() if d.length_squared() > 1e-12 else Vector2.ZERO


## Unit tangent at `w.anchors[b]`, arriving from `w.anchors[a]` -- from the segment's own in-handle
## when bowed, else the chord. (Points the same forward direction as `_seg_tangent_at_start` --
## callers negate as needed.)
static func _seg_tangent_at_end(w: SvgSubpath, a: int, b: int) -> Vector2:
	var h := w.in_handles[b]
	if h.length_squared() > 1e-12:
		return h.normalized()
	var d := w.anchors[b] - w.anchors[a]
	return d.normalized() if d.length_squared() > 1e-12 else Vector2.ZERO


## The perpendicular offset direction at `w.anchors[i]` -- a miter of its two adjacent segment
## tangents (averaged, then rotated 90 degrees), generalized to bowed segments via their own
## tangents (a straight-segment miter is the same idea with the tangent equal to the chord).
static func _ribbon_normal(w: SvgSubpath, i: int) -> Vector2:
	var n := w.anchors.size()
	var dirs: Array[Vector2] = []
	if i > 0:
		var t := _seg_tangent_at_end(w, i - 1, i)
		if t != Vector2.ZERO:
			dirs.append(t)
	if i < n - 1:
		var t := _seg_tangent_at_start(w, i, i + 1)
		if t != Vector2.ZERO:
			dirs.append(t)
	if dirs.is_empty():
		return Vector2(0.0, 1.0)
	var avg := Vector2.ZERO
	for d in dirs:
		avg += d
	if avg.length_squared() < 1e-9:
		avg = dirs[0]
	avg = avg.normalized()
	return Vector2(-avg.y, avg.x)


## The closed ribbon outline for centerline `sp` at half-width `half`: side A offset `+half` along
## each anchor's own miter normal (keeping that anchor's own handles verbatim, the cheap
## no-real-offset-math approximation), side B offset `-half` and walked backward (`SvgSubpath
## .reversed()` already swaps/negates handles correctly for the reverse traversal). The two
## width-wise cap edges (the ribbon's short ends -- or, for a source that was closed, its single
## seam) are forced straight regardless of whatever lengthwise handle data their anchors carry --
## a curved cap would read as a stray spike, not a shape feature.
static func _ribbon_outline(sp: SvgSubpath, half: float) -> SvgSubpath:
	var w := _ribbon_working_subpath(sp)
	var m := w.anchors.size()
	var normals := PackedVector2Array()
	normals.resize(m)
	for i in m:
		normals[i] = _ribbon_normal(w, i)

	var side_a := SvgSubpath.new()
	for i in m:
		side_a.add_anchor(w.anchors[i] + normals[i] * half, w.in_handles[i], w.out_handles[i])

	var w_rev := w.reversed()
	var side_b := SvgSubpath.new()
	for k in m:
		var i := m - 1 - k  # w_rev.anchors[k] == w.anchors[i]
		side_b.add_anchor(w_rev.anchors[k] - normals[i] * half, w_rev.in_handles[k], w_rev.out_handles[k])

	var out := SvgSubpath.new()
	out.closed = true
	out.anchors = side_a.anchors + side_b.anchors
	out.in_handles = side_a.in_handles + side_b.in_handles
	out.out_handles = side_a.out_handles + side_b.out_handles
	out.out_handles[m - 1] = Vector2.ZERO
	out.in_handles[m] = Vector2.ZERO
	out.out_handles[out.anchors.size() - 1] = Vector2.ZERO
	out.in_handles[0] = Vector2.ZERO
	return out


## A stroke on a filled subpath (its own outer ring, or one of its holes -- see the two call sites in
## `_emit_path`) becomes a real Stroke property on that ring's own face: exact width, exact colour,
## always CENTER-aligned (SVG strokes always are, the same alignment `FaceStroke.resolve`'s CENTER
## branch shares verbatim with `SvgFlatten._append_stroke`'s own `offset_polyline(..., END_JOINED)`
## call). No approximation, no warning -- unlike the fixed-1-cell Border this used to emit.
static func _emit_stroke(n: SvgNode, fid: int, width: float, doc: AssetDocument) -> void:
	doc.faces.set_stroke(fid, width, n.stroke, FaceData.StrokeAlign.CENTER, _stroke_join(n))


## SvgNode.LineJoin -> FaceData.StrokeJoin. The two enums happen to share MITER/ROUND/BEVEL order,
## but mapped explicitly with a match rather than an int cast -- the same reasoning SvgNode
## .geometry_join()'s own doc comment gives for not relying on two independent enums agreeing.
static func _stroke_join(n: SvgNode) -> int:
	match n.stroke_linejoin:
		SvgNode.LineJoin.ROUND:
			return FaceData.StrokeJoin.ROUND
		SvgNode.LineJoin.BEVEL:
			return FaceData.StrokeJoin.BEVEL
		_:
			return FaceData.StrokeJoin.MITER


## A node's name for a warning message, falling back to its id so every warning names something.
static func _label(n: SvgNode) -> String:
	return n.name if not n.name.is_empty() else "#%d" % n.id
