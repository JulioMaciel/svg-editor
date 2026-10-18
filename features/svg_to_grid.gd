class_name SvgToGrid
extends RefCounted
## Converts an SVG-kind AssetDocument (see .claude/docs/SVG_ASSETS.md) into a grid-kind one: the art
## is scaled by a power of two to fit a TARGET_FRAME_CELLS frame (`frame_scale`), every anchor becomes
## a 0.1-grid vertex (`TopologyOps.snap_decimal`) and its cubic handles become CUBIC EdgeData bows,
## filled subpaths become faces (an open one is implicitly closed first, per SVG --
## `_close_filled_subpaths`), groups become layers. Pure logic -- an
## AssetDocument in, a brand-new AssetDocument out; no UI, no Settings, no AssetStore. The SRP
## sibling of SvgFlatten, which is the same model's adapter for the BAKE; this one is the adapter for
## AUTHORING.
##
## The conversion is deliberately one-way and non-destructive: the shell writes the result to a NEW
## store key and never touches the source asset. It exists so artwork imported from Figma/Illustrator
## can reach the grid-only features (Components/Instances, node-graph textures, per-vertex colours,
## Layer Outlines, side tags, mirror), none of which have an SVG counterpart.
##
## FAITHFUL BY DESIGN: every anchor and handle converts as authored, and the only drift is the 0.1-grid
## anchor snap (at most 0.05 cells per axis; the absolute control points survive exactly, see
## `_emit_loop`). Nothing is reduced, smoothed or dropped for being small here -- that is the user's
## call, made afterwards with the grid kind's own tools (Simplify, Fit Canvas, the Filter panel's area
## range), each previewed and undoable. This converter used to refit every subpath to the fewest
## cubics within half a BAKE texel (`BezierFit`) and drop holes under a texel², and its pipeline then
## ran Simplify and a speck drop on top: on maga5.5 that moved every outline ~0.17 cells (2.7 export
## px), changed 190 cells² of shape area and erased two small holes, with no way to see or undo any of it
## (2026-09-26). The only geometry still lost is what the grid cannot hold at all -- a subpath (or a
## hole) that snaps to fewer than 3 distinct corners, or a hole snapped flat (`_hole_collapses`). Every
## other hole is kept, hidden or not: a hole is a ring on its outer's face (`FaceData.holes`, see
## .claude/docs/HOLES.md), so it costs no seam and nothing is filled in, split or repainted to avoid
## one (the 2026-09-27/28 hole fills and the compound pieces they were there to spare are gone). The
## lost kind is reported in one counted warning. Callers go through `SvgGridPipeline`, which wraps this
## with the orphan sweep (nothing runs before the conversion since 2026-10-11).
##
## Lossy in exactly two places, each of which reports a warning rather than degrading silently: clip
## paths (applying one needs Clipper, which would flatten away the very curves this conversion exists
## to preserve) and `needs_raster` nodes (which carry no geometry at all). A filled+stroked shape is
## NOT lossy any more either -- it converts to a real `FaceData.outline_*` property (see
## .claude/docs/SHAPE_OUTLINES.md), the same arbitrary-float-width/CENTER-alignment stroke the SVG node
## already had, not the fixed-1-cell per-shape Border (since retired) this converter used to approximate it with. The one
## remaining narrow case is `SvgNode.PaintOrder.STROKE_FILL` (SVG's rarer "paint the stroke behind the
## fill" order) -- a grid Outline always paints OVER its face's own fill, so that one paint order still
## warns (see `_emit_stroke`). An open/unfilled stroke is NOT lossy in shape either -- its ribbon
## outline is offset from the curved centerline, same cheap "reuse the relative
## handle offsets, no real Minkowski sum" bargain. A hole subpath is NOT one of these either -- it becomes
## a hole ring of its outer's face (`_emit_holes`, .claude/docs/HOLES.md). No warning: nothing is lost.

## Bezier flatness unit for the throwaway polylines used to classify holes. Matches
## SvgFlatten.DEFAULT_UNIT so both agree about what a ring's shape is.
const SAMPLE_UNIT := 64.0
## The frame (in cells, longest side) the converted art is scaled to fit -- see `frame_scale`. Every
## frame of 32+ cells bakes to the same capped 256-texel texture (`GamePreviewRenderer.sdf_bake_dims`),
## so this is about editing granularity, not baked detail: a 0.1-cell snap is 0.2..0.4 texel at 64..128
## cells.
const TARGET_FRAME_CELLS := 128
## `ExportBounds` grows the art by SLACK_CELLS on every side, then rounds outward -- what the art's own
## extent must leave room for inside TARGET_FRAME_CELLS.
const FRAME_MARGIN_CELLS := 2.0 * ExportBounds.SLACK_CELLS + 2.0
## Floor on the downscale -- only a degenerate, astronomically large source could reach it.
const MIN_SCALE := 1.0 / 1024.0
## `_snapped_handle`: the cosine of the most the 0.1 snap may turn a handle and still keep its source
## control point exactly (10 degrees).
const HANDLE_MIN_COS := 0.98480775
## `_hole_collapses`: a hole whose SNAPPED ring is nowhere this wide (cells, half the 0.1 snap step) is
## one the grid cannot hold -- its corners snapped into a row, only a hair of bow left between them.
const GRID_MIN_HOLE_WIDTH := 0.05


## Converts `src` (an SVG-kind document) into a fresh grid-kind one.
## Returns {"doc": AssetDocument, "warnings": Array[String], "scale": float, "anchors": int,
## "holes": int, "collapsed": int, "lines": int}; `doc` is null and
## `warnings` explains why if `src` isn't an SVG document. `anchors` counts the source anchors
## converted; `holes` the hole rings kept on their outers' faces (`_emit_holes`); `collapsed` the
## subpaths and holes skipped as too small for the grid to hold (fewer than 3 distinct corners once
## snapped; for a hole, also too flat -- `_hole_collapses`); `lines` the open strokes that became real
## Lines (`_upgrade_open_strokes`).
##
## `work` is an optional already-CLONED tree to convert instead of `src.svg`; it is consumed -- closed, padded and
## walked in place. Omitted, `src.svg` is cloned here and never touched.
##
## `scale_override` above 0 is the art's scale, replacing the frame fit (`frame_scale`): Paste SVG into an open grid
## asset converts at 1.0, so the art keeps the asset's own cell size (`SvgGridPaste`).
static func convert(src: AssetDocument, work: SvgTree = null, scale_override: float = 0.0) -> Dictionary:
	var warnings: Array[String] = []
	if src == null or not src.is_svg():
		warnings.append("not an SVG asset -- nothing to convert")
		return {"doc": null, "warnings": warnings, "scale": 1.0, "anchors": 0, "holes": 0,
			"collapsed": 0, "lines": 0}

	# Work on a CLONE, never the source tree itself -- convert() must not mutate `src` (the shell
	# writes the result to a sibling key and leaves the original asset untouched).
	var tree := work
	if tree == null:
		tree = SvgTree.new()
		tree.from_json(src.svg.to_json())
	_close_filled_subpaths(tree)
	var anchors := _pad_lenses(tree)
	var scale := scale_override
	if scale <= 0.0:
		scale = _scale_for_extent(_extent(tree, src.tile_period), src.px_per_cell, src.tile_period, TARGET_FRAME_CELLS)

	var doc := AssetDocument.new()
	# Asset-level metadata lives on the document rather than on either geometry model, so it carries
	# over untouched -- see AssetDocument.kind's own comment and SVG_ASSETS.md's "two seams".
	doc.render_category = src.render_category
	doc.creature_facing = src.creature_facing
	doc.color_variant_count = src.color_variant_count
	doc.terrain_family = src.terrain_family
	# Every curved segment is the source's own load-bearing CUBIC bow, not incidental leftover handle
	# data -- always render it, regardless of what the source document's own (irrelevant, SVG-side)
	# curved_faces default happened to be.
	doc.curved_faces = true
	doc.reference.from_json(src.reference.to_json())  # a real copy, not a shared instance
	# The art scales about the origin, so the tracing guide does too, or it drifts off what it traces.
	var ref_rect := doc.reference.rect
	doc.reference.rect = Rect2(ref_rect.position * scale, ref_rect.size * scale)
	# Same compensation ScaleOps.scale_whole_document makes: a k-times finer grid with k-times
	# fewer pixels per cell exports at the identical pixel size. Exact for every scale this picks --
	# a power of two, never above px_per_cell (see `_scale_for_extent`).
	doc.px_per_cell = maxi(1, int(roundf(float(src.px_per_cell) / scale)))
	doc.tile_period = int(roundf(float(src.tile_period) * scale)) if src.tile_period > 0 else 0

	var state := {"root_layer_free": true, "warnings": warnings, "scale": scale, "collapsed": 0,
		"holes": 0, "open_strokes": [], "ribbon_groups": [], "lines": 0}
	for root in tree.roots():
		_visit(tree, int(root), Transform2D.IDENTITY, -1, 0, 1.0, doc, state)
	_upgrade_open_strokes(doc, state)
	# Empty groups (svgrepo.com routinely exports empty "bgCarrier"/"tracerCarrier" placeholder
	# wrappers, which is exactly what claimed these) and a loose-path layer nothing ever landed in
	# both leave a layer with zero content -- prune rather than leave permanent clutter in the panel.
	_prune_empty_layers(doc)
	# One line for the lot, not one per subpath -- a real import can shed dozens of sub-grid specks.
	if int(state["collapsed"]) > 0:
		warnings.append("%d subpath(s) rounded to fewer than 3 distinct corners on the 0.1-cell grid -- skipped (too small for the grid to hold)" % int(state["collapsed"]))
	return {"doc": doc, "warnings": warnings, "scale": scale, "anchors": anchors,
		"holes": int(state["holes"]), "collapsed": int(state["collapsed"]), "lines": int(state["lines"])}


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
## Normalizing here rather than at each use site is what keeps `_emit_path` and `_hole_parents`
## reading one already-consistent flag.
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


## Pads every closed TWO-anchor subpath (a lens -- how a mouth or an eyelid is often drawn) to 3
## anchors with `BezierFit.pad_lens`' exact midpoint split, in place on `tree`: every grid face needs 3
## corners, and without it the lens is skipped as collapsed. The shape is untouched. Returns the
## number of source anchors, for the caller's own log line.
static func _pad_lenses(tree: SvgTree) -> int:
	var anchors := 0
	for id in tree.ids():
		var n := tree.get_node(id)
		if n == null or n.kind != SvgNode.Kind.PATH or n.needs_raster:
			continue
		for i in n.subpaths.size():
			var sp := n.subpaths[i]
			anchors += sp.size()
			if sp.closed and sp.size() == 2:
				n.subpaths[i] = BezierFit.pad_lens(sp)
	return anchors


## The factor every SVG coordinate is multiplied by before snapping onto the 0.1 grid: a power of two,
## so `px_per_cell / scale` stays exact. `tile_period` > 0 fixes the frame at that many cells.
##
## Why the frame, and why not simply 1x or the old integer-rounding scale-up: vertices land on the
## 0.1-cell grid every editing tool already works in, so the art's cell size decides its editing
## granularity and every cell-measured tolerance downstream. The old rule scaled up until every pair
## of consecutive anchors was a whole cell apart, which put a 1300 px illustration on a 1300-cell grid
## (px_per_cell 1) -- 40x past what its 256-texel bake can show, paid for by every later Simplify,
## Fit and redraw. So: DOWN by halves until the art fits `target_cells` (with FRAME_MARGIN_CELLS of
## export slack), or UP by doubles while it still fits and the scale stays at most px_per_cell (so
## px_per_cell never drops under 1).
##
## Small art IS scaled up, deliberately. Left at 1x, a 15-cell sprite's 0.1 snap is ~0.8 of a baked
## texel: thin strokes and small features (a mouth, a nostril) collapse or self-cross -- the
## real-asset regression that settled this (`drafts/viking/a`, 2026-09-23). The cost is that the
## converted frame bakes bigger than the SVG's own (the texel rect is the in-game sprite size, see
## `AssetClassWriter`), exactly what the old x8/x16 scale-up already did; the final sprite size is
## Fit Canvas's job on the grid asset.
static func frame_scale(tree: SvgTree, px_per_cell: int, tile_period: int = 0,
		target_cells: int = TARGET_FRAME_CELLS) -> float:
	return _scale_for_extent(_extent(tree, tile_period), px_per_cell, tile_period, target_cells)


static func _scale_for_extent(extent: float, px_per_cell: int, tile_period: int,
		target_cells: int) -> float:
	if extent <= 0.0:
		return 1.0
	var margin := 0.0 if tile_period > 0 else FRAME_MARGIN_CELLS
	var budget := float(target_cells) - margin
	var scale := 1.0
	# A tile's period is an integer cell count -- halve only while it stays one.
	while extent * scale > budget and scale > MIN_SCALE \
			and (tile_period <= 0 or is_equal_approx(fmod(float(tile_period) * scale * 0.5, 1.0), 0.0)):
		scale *= 0.5
	if scale >= 1.0:
		while extent * scale * 2.0 <= budget and scale * 2.0 <= float(maxi(px_per_cell, 1)):
			scale *= 2.0
	return scale


## The art's longest side in world (pre-scale) cells -- `tile_period` itself for a tiled asset.
static func _extent(tree: SvgTree, tile_period: int) -> float:
	if tile_period > 0:
		return float(tile_period)
	var r := world_bounds(tree)
	return maxf(r.size.x, r.size.y)


## Everything the conversion will emit, in world (pre-scale) cells: every drawable PATH's anchors
## and handle tips (the control polygon bounds the curve), grown by its own stroke's half-width.
## Deliberately NOT SvgFlatten.bounds -- that applies clip paths, which this conversion does not, so
## it would under-measure a clipped node's converted geometry. Empty Rect2 when nothing draws.
static func world_bounds(tree: SvgTree) -> Rect2:
	var out := Rect2()
	var has := false
	if tree == null:
		return out
	for entry in tree.draw_list(true):
		var n := tree.get_node(int(entry["id"]))
		if n == null or n.needs_raster or n.subpaths.is_empty():
			continue
		var xf: Transform2D = entry["xform"]
		var node_rect := Rect2()
		var node_has := false
		for sp in n.subpaths:
			var t := sp.transformed(xf)
			for i in t.anchors.size():
				for p: Vector2 in [t.anchors[i], t.anchors[i] + t.in_handles[i], t.anchors[i] + t.out_handles[i]]:
					if node_has:
						node_rect = node_rect.expand(p)
					else:
						node_rect = Rect2(p, Vector2.ZERO)
						node_has = true
		if not node_has:
			continue
		if n.has_stroke():
			node_rect = node_rect.grow(n.stroke_width * 0.5 * SvgFlatten.transform_scale(xf))
		out = out.merge(node_rect) if has else node_rect
		has = true
	return out


## Depth-first over the tree in paint order, mirroring SvgTree.draw_list's own walk -- but done here
## rather than consuming draw_list because draw_list deliberately does NOT emit groups, and groups
## are exactly what becomes a layer.
##
## `layer_id` is the layer the caller established (-1 = none yet, i.e. still above the top level);
## `depth` counts GROUP nesting, not tree depth.
##
## `alpha` is the opacity the walk still has to apply itself: a group that becomes a LAYER hands its
## own opacity to `LayerData.opacity`, but a group flattened into its nearest layer (and every PATH's
## own `opacity`) has nowhere else to go, so it multiplies into the paint -- the same per-shape
## multiply `SvgFlatten` bakes with. Both used to be silently dropped. A flattened hidden group hides
## its children the same way.
static func _visit(tree: SvgTree, id: int, xf: Transform2D, layer_id: int, depth: int,
		alpha: float, doc: AssetDocument, state: Dictionary, hidden: bool = false) -> void:
	var n := tree.get_node(id)
	if n == null:
		return
	var world := xf * n.transform
	if n.is_group():
		var target := _layer_for_group(n, layer_id, depth, doc, state)
		var child_alpha := alpha
		var child_hidden := hidden
		if target == -1:
			(state["warnings"] as Array[String]).append("group \"%s\" nested %d deep -- flattened into its nearest layer (the grid model allows one level of sub-layers)" % [_label(n), depth])
			target = layer_id if layer_id != -1 else _loose_layer(doc, state)
			child_alpha *= n.opacity
			child_hidden = hidden or not n.visible
		for child in n.children:
			_visit(tree, int(child), world, target, depth + 1, child_alpha, doc, state, child_hidden)
		return
	var target_layer := layer_id
	if target_layer == -1:
		target_layer = _loose_layer(doc, state)
	_emit_path(n, world, target_layer, alpha * n.opacity, hidden, doc, state)


## The layer a group becomes, or -1 when it is nested too deep to become one (the caller flattens it
## into the nearest layer). LayerData.parent_id allows exactly ONE level of sub-layer while SVG groups
## nest arbitrarily.
static func _layer_for_group(n: SvgNode, layer_id: int, depth: int, doc: AssetDocument,
		state: Dictionary) -> int:
	var made := -1
	if depth == 0:
		made = _claim_top_layer(doc, state, n.name)
	elif depth == 1 and layer_id != -1:
		made = doc.layers.add_sub_layer(layer_id, n.name)
	if made == -1:
		return -1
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


## Everything one PATH node contributes: a face per filled outline (its holes are rings on that face,
## `_emit_holes`), a ribbon face per stroked-but-unfilled subpath, and an Outline property (`_emit_stroke`)
## on every filled face. Each outline is its own shape (`_name_shape`). The stroke band runs round the outer
## and every hole rim (an SVG stroke paints every subpath of the node, hole rims included; `FaceOutline`
## rims every ring of the face).
##
## Every subpath of a filled node arrives already `closed` (`_close_filled_subpaths`, run on the clone
## in `convert`), so the `closed` tests below now only ever separate a filled node's subpaths from an
## unfilled one's. They are kept spelled out rather than collapsed to `n.has_fill()`: a subpath too
## short to close (under 3 anchors) stays open, and must still reach the ribbon pass.
static func _emit_path(n: SvgNode, xf: Transform2D, layer_id: int, alpha: float, hidden: bool,
		doc: AssetDocument, state: Dictionary) -> void:
	var warnings: Array[String] = state["warnings"]
	if n.needs_raster:
		warnings.append("node \"%s\" needs a raster fallback (text/image/use/mask/filter/pattern) -- no geometry converted" % _label(n))
		return
	if n.subpaths.is_empty():
		return
	if n.has_clip():
		warnings.append("node \"%s\" had a clip-path -- NOT applied, its geometry is converted uncut (applying a clip would flatten the curves away)" % _label(n))
	if n.has_fill() and n.has_stroke() and n.paint_order == SvgNode.PaintOrder.STROKE_FILL:
		warnings.append("node \"%s\" paints its stroke BEHIND the fill -- the grid Outline always paints over it (paint-order is not representable)" % _label(n))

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
	var fill := Color(n.fill.r, n.fill.g, n.fill.b, n.fill.a * alpha)
	var stroke := Color(n.stroke.r, n.stroke.g, n.stroke.b, n.stroke.a * alpha)

	# Ribbons first (order doesn't matter, they're independent geometry), then every OUTER with the
	# holes `_hole_parents` gave it. SVG has no rule that a hole subpath comes after its own outer in
	# the same path, so the holes are gathered per outer before anything is minted.
	# A subpath with nothing filled behind it is its stroke alone. A closed one the grid can hold as a
	# loop becomes a see-through face carrying the exact Stroke (Close Path's own result); an open one
	# is minted as a ribbon face NOW, in paint order, and `_upgrade_open_strokes` swaps it for a real
	# Line once the whole tree is walked, unless a later face of its layer would then paint under it.
	var ribbons: Array[int] = []
	var open_strokes: Array[Dictionary] = []
	for i in placed.size():
		if placed[i].closed and n.has_fill():
			continue
		if not n.has_stroke():
			continue
		if placed[i].closed and (_snapped_corners(placed[i])["pos"] as PackedVector2Array).size() >= 3:
			_emit_stroke_ring(n, placed[i], layer_id, stroke_w, stroke, hidden, doc, state)
			continue
		var rid := _emit_ribbon(n, placed[i], stroke_half, layer_id, stroke, hidden, doc, state)
		if rid == -1:
			continue
		ribbons.append(rid)
		open_strokes.append({"fid": rid, "sp": placed[i], "width": stroke_w, "color": stroke,
			"join": _stroke_join(n), "cap": _line_cap(n), "name": n.name, "hidden": hidden or not n.visible})

	var holes_of: Dictionary[int, Array] = {}
	for i in placed.size():
		if placed[i].closed and n.has_fill() and hole_parent[i] != -1:
			if not holes_of.has(hole_parent[i]):
				holes_of[hole_parent[i]] = []
			holes_of[hole_parent[i]].append(i)

	var outers: Array[int] = []
	for i in placed.size():
		if placed[i].closed and n.has_fill() and hole_parent[i] == -1:
			outers.append(i)
	var fills: Array[int] = []
	for i in outers:
		var kept: Array[SvgSubpath] = []
		for j: int in holes_of.get(i, []):
			if _hole_collapses(placed[j]):
				state["collapsed"] = int(state["collapsed"]) + 1
			else:
				kept.append(placed[j])
		var fid := _emit_face(n, placed[i], to_grid, layer_id, fill, alpha, hidden, doc, state)
		if fid == -1:
			continue
		_emit_holes(fid, kept, layer_id, doc, state)
		fills.append(fid)
		_name_shape(doc, fid, n.name)
		if n.has_stroke():
			_emit_stroke(n, fid, stroke_w, stroke, doc)
	for e in open_strokes:
		e["own"] = fills  # SVG paints a node's stroke over its own fill -- never a reason to stay a face
		(state["open_strokes"] as Array).append(e)
	if not ribbons.is_empty():
		(state["ribbon_groups"] as Array).append({"fids": ribbons, "name": n.name})


## Names the shape `fid`: `name`, made unique among its layer's shapes (`ShapeNaming.dedupe_shape_sibling_name`,
## .claude/docs/NAME_UNIQUENESS.md) -- a path's outlines and a file full of paths all called "path" land as
## `path`, `path_2`, ... Never several outlines of a node as one shape: a grid shape is one connected piece, so
## separate outlines of one SVG path become separate shapes (a 2026-09-26 cut joined them all into one
## compound -- a face and its neck became one shape -- and was reverted the same day).
static func _name_shape(doc: AssetDocument, fid: int, name: String) -> void:
	var f := doc.faces.get_face(fid)
	f.name = ShapeNaming.dedupe_shape_sibling_name(doc, f.layer, fid, name)


## True when the 0.1 grid cannot hold hole `sp`: under 3 distinct corners once snapped, or snapped so
## flat that the ring the grid would mint (`_snapped_subpath`) is nowhere GRID_MIN_HOLE_WIDTH wide. A
## flattened hole would put three corners in a row inside its outer: a zero-area spike on the face.
static func _hole_collapses(sp: SvgSubpath) -> bool:
	var snapped := _snapped_corners(sp)
	if (snapped["pos"] as PackedVector2Array).size() < 3:
		return true
	return RegionBool.narrower_than(_snapped_subpath(sp, snapped).sample(SAMPLE_UNIT), GRID_MIN_HOLE_WIDTH)


## Mints every subpath of `holes` (grid space, none collapsing) as a ring of face `fid`: fresh vertices and
## edges through `_emit_loop` -- the rim keeps its own curves like the outer's -- then `FaceStore.set_holes`.
## The ring's winding is whatever the source had; the grid reads the role from the slot.
static func _emit_holes(fid: int, holes: Array[SvgSubpath], layer_id: int, doc: AssetDocument,
		state: Dictionary) -> void:
	var rings: Array[PackedInt32Array] = []
	for sp in holes:
		var ring := _emit_loop(sp, layer_id, doc, state)
		if not ring.is_empty():
			rings.append(ring)
	if rings.is_empty():
		return
	doc.faces.set_holes(fid, rings)
	state["holes"] = int(state["holes"]) + rings.size()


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
## space) onto `TopologyOps.snap_decimal`'s 0.1-cell grid -- the one fractional resolution every
## editing tool works in -- collapsing consecutive duplicates, then adds one edge per side carrying
## `sp`'s own cubic handles, absorbing the rounding into the endpoints so the ABSOLUTE control points
## survive exactly (see the class doc's "Curves survive"). Mirrors TopologyOps.add_polygon_shape's
## body rather than calling it: that one takes Array[Vector2i] and has no hook for per-edge control
## points we already know exactly. Vertices are ALWAYS fresh (never vertex_at_or_create) because SVG
## nodes never share a point -- reusing one would make two converted shapes (or two sides of the same
## ribbon) drag each other.
## Returns an empty loop (counted in `state["collapsed"]`, reported once by `convert`) when fewer than
## 3 distinct corners survive.
static func _emit_loop(sp: SvgSubpath, layer_id: int, doc: AssetDocument,
		state: Dictionary) -> PackedInt32Array:
	var snapped := _snapped_corners(sp)
	var pos: PackedVector2Array = snapped["pos"]
	var first: PackedInt32Array = snapped["first"]
	var last: PackedInt32Array = snapped["last"]
	if pos.size() < 3:
		state["collapsed"] = int(state["collapsed"]) + 1
		return PackedInt32Array()

	var loop := PackedInt32Array()
	for p in pos:
		loop.append(doc.vertices.add(p))
	var m := loop.size()
	for i in m:
		var j := (i + 1) % m
		_add_side(sp, loop[i], loop[j], pos[i], pos[j], last[i], first[j], layer_id, doc)
	return loop


## One edge `va` -> `vb` (snapped to `pa` / `pb`) carrying `sp`'s own segment from anchor `ai` to anchor
## `aj` -- straight when both of those handles are zero, else CUBIC. Callers pass the LAST anchor of
## the run that snapped onto `pa` and the FIRST of the run onto `pb` (`_snapped_corners`): the real
## segments either side of a collapsed run; the sub-grid ones inside it are dropped.
static func _add_side(sp: SvgSubpath, va: int, vb: int, pa: Vector2, pb: Vector2, ai: int, aj: int,
		layer_id: int, doc: AssetDocument) -> void:
	var eid := doc.edges.add(va, vb, layer_id)
	var c0 := sp.anchors[ai] + sp.out_handles[ai]
	var c1 := sp.anchors[aj] + sp.in_handles[aj]
	if c0 == sp.anchors[ai] and c1 == sp.anchors[aj]:
		return
	var e := doc.edges.get_edge(eid)
	# EdgeData's CUBIC convention is cp1 = offset from endpoint a, cp2 = offset from endpoint b -- the
	# identical anchor-relative frame SvgSubpath's handles already use. Subtracting the ROUNDED vertex
	# position (rather than reusing the handle offset as-is) absorbs the rounding, so the absolute
	# control points survive exactly and only the endpoints move, by at most 0.05 cells. A direct field
	# write, the same route add_polygon_shape takes -- NOT set_kind_converted, which re-derives handles
	# from a chord we would only be throwing away.
	#
	# Except where that would TURN the handle (`_snapped_handle`): kept absolute, a zero handle beside
	# a curved one pointed at where its anchor USED to be, and a short one swung round -- a hairpin or
	# hook crossing the next side, a self-crossing face Subtract Z could only keep whole (10 of
	# maga56_grid's 219 faces, 2026-09-27).
	e.curve = EdgeData.CurveKind.CUBIC
	var cps := _side_handles(sp, pa, pb, ai, aj)
	e.cp1 = cps[0]
	e.cp2 = cps[1]


## The (cp1, cp2) `_add_side` gives the side from snapped `pa` to `pb`, carrying `sp`'s segment from
## anchor `ai` to `aj`. Both zero for a straight segment.
static func _side_handles(sp: SvgSubpath, pa: Vector2, pb: Vector2, ai: int, aj: int) -> PackedVector2Array:
	return PackedVector2Array([
		_snapped_handle(sp.out_handles[ai], sp.anchors[ai] + sp.out_handles[ai] - pa),
		_snapped_handle(sp.in_handles[aj], sp.anchors[aj] + sp.in_handles[aj] - pb)])


## `sp` as the grid would mint it, as a subpath: its `snapped` corners (`_snapped_corners(sp)`), each
## side carrying `_side_handles`. What `_hole_collapses` measures.
static func _snapped_subpath(sp: SvgSubpath, snapped: Dictionary) -> SvgSubpath:
	var pos: PackedVector2Array = snapped["pos"]
	var first: PackedInt32Array = snapped["first"]
	var last: PackedInt32Array = snapped["last"]
	var out := SvgSubpath.new()
	out.closed = true
	for p in pos:
		out.add_anchor(p)
	var m := pos.size()
	for i in m:
		var j := (i + 1) % m
		var cps := _side_handles(sp, pos[i], pos[j], last[i], first[j])
		out.out_handles[i] = cps[0]
		out.in_handles[j] = cps[1]
	return out


## One handle of a snapped anchor: `absolute` (the source's own control point, relative to the snapped
## anchor) unless the snap turned it more than HANDLE_MAX_TURN away from the authored handle `own` --
## then `own` itself, moved with the anchor. A corner (zero handle) stays a corner; a long handle, which
## the snap barely turns, keeps its control point exactly.
static func _snapped_handle(own: Vector2, absolute: Vector2) -> Vector2:
	if own == Vector2.ZERO or absolute == Vector2.ZERO:
		return own
	return absolute if own.normalized().dot(absolute.normalized()) >= HANDLE_MIN_COS else own


## `sp`'s anchors rounded onto the 0.1 grid, each run of consecutive anchors that snap onto one point
## (the wrap too, when `closed`) collapsed into one corner: {"pos": PackedVector2Array, "first": PackedInt32Array,
## "last": PackedInt32Array} -- per corner, the first and last anchor index of its run. Fewer than 3
## positions means the grid cannot hold `sp` as a loop -- `_emit_loop` and `_hole_collapses` share this so
## they can never disagree about what collapses.
##
## Both ends of a run matter, the same rule RingRefit.snap_anchors keeps: the side arriving at a corner
## is the segment into its FIRST anchor, the side leaving it the segment out of its LAST. Keeping only
## the first cracked converted compounds (2026-09-26): where a hole's rim ends a hair short of a cut
## line, its last sub-grid segment snapped onto the cut junction, and the side leaving that corner took
## the RIM segment's handle instead of the straight cut's -- bowing one piece's cut side ~0.005 cells
## off its neighbour's straight one, a hairline gap the bake cannot seam (`PolygonSdf.seam_masks` needs
## an exactly shared segment).
static func _snapped_corners(sp: SvgSubpath, closed: bool = true) -> Dictionary:
	var pos := PackedVector2Array()
	var first := PackedInt32Array()
	var last := PackedInt32Array()
	for i in sp.anchors.size():
		var p := TopologyOps.snap_decimal(sp.anchors[i])
		if not pos.is_empty() and pos[pos.size() - 1] == p:
			last[last.size() - 1] = i
			continue
		pos.append(p)
		first.append(i)
		last.append(i)
	var n := pos.size()
	if closed and n > 1 and pos[n - 1] == pos[0]:
		# The wrap run: it starts at the tail's first anchor and ends at the head's last one.
		first[0] = first[n - 1]
		pos.resize(n - 1)
		first.resize(n - 1)
		last.resize(n - 1)
	return {"pos": pos, "first": first, "last": last}


## One closed FILLED subpath -> one face. `fill` is the node's fill with the walk's carried opacity
## already multiplied in (see `_visit`); `alpha` is that same factor, for the gradient's stops.
static func _emit_face(n: SvgNode, sp: SvgSubpath, to_grid: Transform2D, layer_id: int,
		fill: Color, alpha: float, hidden: bool, doc: AssetDocument, state: Dictionary) -> int:
	var loop := _emit_loop(sp, layer_id, doc, state)
	if loop.is_empty():
		return -1
	var fid := doc.faces.add(loop, layer_id, fill)
	var f := doc.faces.get_face(fid)
	f.hidden = hidden or not n.visible
	f.tint_target = n.tint_target and n.gradient == null
	f.name = n.name
	if n.gradient != null:
		# FaceGradient is literally the same type on both models, so this is a clone plus the same
		# endpoint mapping and opacity multiply SvgFlatten._gradient_sampler applies.
		var g := n.gradient.clone()
		g.p0 = to_grid * g.p0
		g.p1 = to_grid * g.p1
		if not is_equal_approx(alpha, 1.0):
			for s in g.stops:
				s.color.a *= alpha
		f.gradient = g
	return fid


## A stroked subpath with nothing filled behind it is the SVG spelling of a Line, whose grid
## counterpart is a closed ribbon FACE (see SVG_ASSETS.md's "What Strokes and Lines become"). The
## outline is offset from `sp`'s own curved centerline tangent-wise on both sides via
## `_ribbon_outline` -- the same cheap "reuse the relative handle offsets verbatim, no real Minkowski
## sum" bargain, so a
## bowed stroke survives as a bowed ribbon instead of a straight-edged one. Returns the face id, or -1.
static func _emit_ribbon(n: SvgNode, sp: SvgSubpath, stroke_half: float, layer_id: int,
		stroke: Color, hidden: bool, doc: AssetDocument, state: Dictionary) -> int:
	if not n.has_stroke() or sp.anchors.size() < 2:
		return -1
	var outline := _ribbon_outline(sp, maxf(stroke_half, 0.1))
	var loop := _emit_loop(outline, layer_id, doc, state)
	if loop.is_empty():
		return -1
	var fid := doc.faces.add(loop, layer_id, stroke)
	var f := doc.faces.get_face(fid)
	f.hidden = hidden or not n.visible
	f.name = n.name
	return fid


## A closed subpath with nothing filled behind it -> a SEE-THROUGH face (fully transparent fill --
## `AtlasBoundarySampler._see_through` bakes only its band) carrying the node's exact Stroke, the same
## face Close Path makes out of a Line: live width, join, colour, no baked-width offset vertices. Its
## own shape like every outline, its name unique in its layer.
static func _emit_stroke_ring(n: SvgNode, sp: SvgSubpath, layer_id: int, width: float, stroke: Color,
		hidden: bool, doc: AssetDocument, state: Dictionary) -> int:
	var loop := _emit_loop(sp, layer_id, doc, state)
	if loop.is_empty():
		return -1
	var fid := doc.faces.add(loop, layer_id, Color(stroke.r, stroke.g, stroke.b, 0.0))
	var f := doc.faces.get_face(fid)
	f.hidden = hidden or not n.visible
	doc.faces.set_outline(fid, width, stroke, FaceData.OutlineAlign.CENTER, _stroke_join(n))
	f.name = ShapeNaming.dedupe_shape_sibling_name(doc, layer_id, fid, n.name)
	return fid


## Swaps each open stroke `_emit_path` minted as a ribbon face for a real Line (`doc.lines`,
## .claude/docs/LINES.md: live width, joins and caps, no baked-width offset vertices) wherever that keeps
## the picture. A Line draws above EVERY face of its layer, so a stroke that a LATER face of its layer
## overlaps (bounding boxes, that face's stroke included; its own node's fill excepted, which SVG paints
## first anyway) stays the ribbon face it was, in its own paint-order slot. A hidden node's stays one
## too: a hidden Line still exports (LineData.hidden), a hidden face does not. Decided back to front, so
## a later stroke that becomes a Line no longer counts as covering an earlier one; the Lines are then
## minted front to back, so they stack as the ribbons did. Each remaining ribbon is its own shape, named
## like any other (`_name_shape`).
static func _upgrade_open_strokes(doc: AssetDocument, state: Dictionary) -> void:
	var entries: Array = state["open_strokes"]
	var upgraded: Dictionary[int, bool] = {}
	var boxes: Dictionary[int, Rect2] = {}
	for k in range(entries.size() - 1, -1, -1):
		var e: Dictionary = entries[k]
		if bool(e["hidden"]) or (_snapped_corners(e["sp"], false)["pos"] as PackedVector2Array).size() < 2:
			continue
		if not _covered_later(doc, int(e["fid"]), e["own"], upgraded, boxes):
			upgraded[int(e["fid"])] = true
	for e: Dictionary in entries:
		var fid := int(e["fid"])
		if not upgraded.has(fid):
			continue
		_emit_line(doc, e, doc.faces.get_face(fid).layer)
		TopologyDelete.delete_shape(doc, fid)
		state["lines"] = int(state["lines"]) + 1
	for g: Dictionary in state["ribbon_groups"]:
		for fid: int in g["fids"]:
			if doc.faces.get_face(fid) != null:
				_name_shape(doc, fid, String(g["name"]))


## Whether a face of `fid`'s layer painted after it (outside `own`, and not a stroke already turned into
## a Line) overlaps it -- see `_upgrade_open_strokes`. `boxes` caches each face's reach.
static func _covered_later(doc: AssetDocument, fid: int, own: Array[int], upgraded: Dictionary[int, bool],
		boxes: Dictionary[int, Rect2]) -> bool:
	var ids := doc.faces.ids_in_layer(doc.faces.get_face(fid).layer)
	var box := _face_reach(doc, fid, boxes)
	for i in range(ids.find(fid) + 1, ids.size()):
		var other: int = ids[i]
		if upgraded.has(other) or own.has(other):
			continue
		if _face_reach(doc, other, boxes).intersects(box):
			return true
	return false


## `fid`'s bounding box grown by its stroke's full width -- everything it can paint.
static func _face_reach(doc: AssetDocument, fid: int, boxes: Dictionary[int, Rect2]) -> Rect2:
	if not boxes.has(fid):
		var f := doc.faces.get_face(fid)
		var box := RegionBool.bbox(FaceBoundarySampler.face_polygon(doc, f))
		boxes[fid] = box.grow(f.outline_width) if f.has_outline() else box
	return boxes[fid]


## An open stroke (`_upgrade_open_strokes`' entry: its grid-space subpath and stroke) minted as a Line
## on `layer`: the chain on the 0.1 grid, each segment carrying its exact curve (`_add_side`), the
## stroke's exact width, colour, join and cap, the node's name made unique among its layer's Lines.
static func _emit_line(doc: AssetDocument, e: Dictionary, layer: int) -> int:
	var sp: SvgSubpath = e["sp"]
	var snapped := _snapped_corners(sp, false)
	var pos: PackedVector2Array = snapped["pos"]
	var first: PackedInt32Array = snapped["first"]
	var last: PackedInt32Array = snapped["last"]
	var chain := PackedInt32Array()
	for p in pos:
		chain.append(doc.vertices.add(p))
	for i in pos.size() - 1:
		_add_side(sp, chain[i], chain[i + 1], pos[i], pos[i + 1], last[i], first[i + 1], layer, doc)
	var lid := doc.lines.add(chain, layer)
	doc.lines.set_outline(lid, float(e["width"]), e["color"], int(e["join"]), int(e["cap"]))
	var taken := PackedStringArray()
	for other in doc.lines.ids_in_layer(layer):
		if other != lid and not doc.lines.get_line(other).name.is_empty():
			taken.append(doc.lines.get_line(other).name)
	var name := String(e["name"])
	doc.lines.set_name(lid, ShapeNaming.unique_child_name(taken, name) if not name.is_empty() else "")
	return lid


## SvgNode.LineCap -> LineData.LineCap, mapped explicitly (see `_stroke_join`).
static func _line_cap(n: SvgNode) -> int:
	match n.stroke_linecap:
		SvgNode.LineCap.ROUND:
			return LineData.LineCap.ROUND
		SvgNode.LineCap.SQUARE:
			return LineData.LineCap.SQUARE
		_:
			return LineData.LineCap.BUTT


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


## A stroke on a filled subpath (on every piece of a holed one -- stroked together, see
## `_emit_path`) becomes a real Outline property on that ring's own face: exact width, exact colour,
## always CENTER-aligned (SVG strokes always are, the same alignment `FaceOutline.resolve`'s CENTER
## branch shares verbatim with `SvgFlatten._append_stroke`'s own `offset_polyline(..., END_JOINED)`
## call). No approximation, no warning -- unlike the fixed-1-cell per-shape Border this used to emit.
static func _emit_stroke(n: SvgNode, fid: int, width: float, stroke: Color, doc: AssetDocument) -> void:
	doc.faces.set_outline(fid, width, stroke, FaceData.OutlineAlign.CENTER, _stroke_join(n))


## SvgNode.LineJoin -> FaceData.OutlineJoin. The two enums happen to share MITER/ROUND/BEVEL order,
## but mapped explicitly with a match rather than an int cast -- the same reasoning SvgNode
## .geometry_join()'s own doc comment gives for not relying on two independent enums agreeing.
static func _stroke_join(n: SvgNode) -> int:
	match n.stroke_linejoin:
		SvgNode.LineJoin.ROUND:
			return FaceData.OutlineJoin.ROUND
		SvgNode.LineJoin.BEVEL:
			return FaceData.OutlineJoin.BEVEL
		_:
			return FaceData.OutlineJoin.MITER


## A node's name for a warning message, falling back to its id so every warning names something.
static func _label(n: SvgNode) -> String:
	return n.name if not n.name.is_empty() else "#%d" % n.id
