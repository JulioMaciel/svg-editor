class_name SvgToGrid
extends RefCounted
## Converts an SVG-kind AssetDocument (see .claude/docs/SVG_ASSETS.md) into a grid-kind one: SVG
## anchors become integer-grid vertices, cubic handles become CUBIC EdgeData bows, closed subpaths
## become faces, groups become layers. Pure logic -- an AssetDocument in, a brand-new AssetDocument
## out; no UI, no Settings, no AssetStore. The SRP sibling of SvgFlatten, which is the same model's
## adapter for the BAKE; this one is the adapter for AUTHORING.
##
## The conversion is deliberately one-way and non-destructive: the shell writes the result to a NEW
## store key and never touches the source asset. It exists so artwork imported from Figma/Illustrator
## can reach the grid-only features (Components/Instances, node-graph textures, per-vertex colours,
## Borders, side tags, mirror), none of which have an SVG counterpart.
##
## Lossy in exactly four places, each of which reports a warning rather than degrading silently:
## strokes (a Border's outward offset is hard-coded to 1 grid unit, so an SVG's float stroke width is
## only approximated), open/unfilled strokes (a ribbon face is straight-edged), clip paths (applying
## one needs Clipper, which would flatten away the very curves this conversion exists to preserve),
## and `needs_raster` nodes (which carry no geometry at all). A hole subpath is NOT one of these --
## it becomes its own transparent face linked via `FaceData.hole_of` (`TopologyOps.add_hole`'s own
## representation, now a first-class grid-model feature -- see .claude/docs/HOLES.md), and
## `StrokeBoundarySampler`'s grid branch bakes it as a genuine cutout in both the SDF and the colour
## pass, not merely a same-shape approximation. No warning: nothing is actually lost.

## Bezier flatness unit for the throwaway polylines used to classify holes and to build ribbon
## faces. Matches SvgFlatten.DEFAULT_UNIT so both agree about what a ring's shape is.
const SAMPLE_UNIT := 64.0
## Upper clamp on the auto-chosen grid scale, independent of px_per_cell -- a factor past this makes
## coordinates unwieldy to hand-edit for no visible gain.
const MAX_SCALE := 32
## A stroke whose true half-width in the new grid differs from the Border's fixed 1 unit by more
## than this is worth warning about.
const BORDER_WIDTH_TOLERANCE := 0.25


## Converts `src` (an SVG-kind document) into a fresh grid-kind one.
## Returns {"doc": AssetDocument, "warnings": Array[String], "scale": int}; `doc` is null and
## `warnings` explains why if `src` isn't an SVG document at all.
static func convert(src: AssetDocument) -> Dictionary:
	var warnings: Array[String] = []
	if src == null or not src.is_svg():
		warnings.append("not an SVG asset -- nothing to convert")
		return {"doc": null, "warnings": warnings, "scale": 1}

	var scale := pick_scale(src)
	var doc := AssetDocument.new()
	# Asset-level metadata lives on the document rather than on either geometry model, so it carries
	# over untouched -- see AssetDocument.kind's own comment and SVG_ASSETS.md's "two seams".
	doc.render_category = src.render_category
	doc.creature_facing = src.creature_facing
	doc.color_variant_count = src.color_variant_count
	doc.terrain_family = src.terrain_family
	doc.curved_faces = src.curved_faces
	doc.reference.from_json(src.reference.to_json())  # a real copy, not a shared instance
	# Same compensation TopologyOps.scale_grid_up makes: a k-times finer grid with k-times fewer
	# pixels per cell exports at the identical pixel size.
	doc.px_per_cell = maxi(1, int(roundf(float(src.px_per_cell) / float(scale))))
	doc.tile_period = src.tile_period * scale if src.tile_period > 0 else 0

	var state := {"root_layer_free": true, "warnings": warnings, "scale": scale}
	for root in src.svg.roots():
		_visit(src.svg, int(root), Transform2D.IDENTITY, -1, 0, doc, state)
	# Empty groups (svgrepo.com routinely exports empty "bgCarrier"/"tracerCarrier" placeholder
	# wrappers, which is exactly what claimed these) and a loose-path layer nothing ever landed in
	# both leave a layer with zero content -- prune rather than leave permanent clutter in the panel.
	_prune_empty_layers(doc)
	return {"doc": doc, "warnings": warnings, "scale": scale}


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
static func pick_scale(src: AssetDocument) -> int:
	if src == null or src.svg == null:
		return 1
	var cap := clampi(mini(src.px_per_cell, MAX_SCALE), 1, MAX_SCALE)
	var min_gap := INF
	for entry in src.svg.draw_list(true):
		var n := src.svg.get_node(int(entry["id"]))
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


## Everything one PATH node contributes: a face per closed filled subpath (plus a separate face per
## hole), a ribbon face per stroked-but-unfilled subpath, and a Border when a filled shape is also
## stroked.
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
	var stroke_half := n.stroke_width * SvgFlatten.transform_scale(to_grid) * 0.5

	# Three passes, not one: ribbons first (order doesn't matter, they're independent geometry);
	# then every OUTER subpath, so `fid_of_ring` is fully populated; then every HOLE, which needs
	# its outer's fid already known to set `hole_of`. A single interleaved pass can't guarantee that
	# order -- SVG has no rule that a hole subpath must come after its own outer in the same path.
	for i in placed.size():
		if not placed[i].closed or not n.has_fill():
			_emit_ribbon(n, placed[i], rings[i], stroke_half, layer_id, doc, state)

	var fid_of_ring: Dictionary[int, int] = {}
	for i in placed.size():
		if placed[i].closed and n.has_fill() and hole_parent[i] == -1:
			var fid := _emit_face(n, placed[i], to_grid, layer_id, doc, state)
			if fid != -1:
				fid_of_ring[i] = fid
				if n.has_stroke():
					_emit_border(n, fid, stroke_half, doc, state)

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


## One closed subpath -> one face, its own fresh vertices, one edge per side.
##
## Mirrors TopologyOps.add_polygon_shape's body rather than calling it: that one takes
## Array[Vector2i] and has no hook for per-edge control points we already know exactly. Vertices are
## ALWAYS fresh (never vertex_at_or_create) because SVG nodes never share a point -- reusing one
## would make two converted shapes drag each other.
## Returns the face id, or -1 when rounding left too few distinct corners to bound an area.
static func _emit_face(n: SvgNode, sp: SvgSubpath, to_grid: Transform2D, layer_id: int,
		doc: AssetDocument, state: Dictionary) -> int:
	var warnings: Array[String] = state["warnings"]
	# Anchor index -> the grid position it rounded to, with consecutive duplicates collapsed.
	var kept := PackedInt32Array()
	var pos := PackedVector2Array()
	for i in sp.anchors.size():
		var p := sp.anchors[i].round()
		if not pos.is_empty() and pos[pos.size() - 1] == p:
			continue
		pos.append(p)
		kept.append(i)
	if pos.size() > 1 and pos[pos.size() - 1] == pos[0]:
		pos.resize(pos.size() - 1)
		kept.resize(kept.size() - 1)
	if pos.size() < 3:
		warnings.append("node \"%s\" had a subpath that rounded to fewer than 3 distinct corners -- skipped" % _label(n))
		return -1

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
## counterpart is a closed ribbon FACE (see SVG_ASSETS.md's "What Borders and Lines become"). A
## ribbon is straight-edged, so this is the one place a curve genuinely cannot survive.
static func _emit_ribbon(n: SvgNode, sp: SvgSubpath, ring: PackedVector2Array, stroke_half: float,
		layer_id: int, doc: AssetDocument, state: Dictionary) -> void:
	var warnings: Array[String] = state["warnings"]
	if not n.has_stroke() or ring.size() < 2:
		return
	var cells: Array[Vector2] = []
	for p in ring:
		cells.append(p)
	if sp.closed:
		cells.append(ring[0])  # sample() drops a closed ring's repeated first point; a ribbon needs it back
	var fid := TopologyOps.add_line_shape(doc, cells, layer_id, n.stroke, maxf(stroke_half, 0.1))
	if fid == -1:
		return
	var f := doc.faces.get_face(fid)
	f.hidden = not n.visible
	f.name = n.name
	if not sp.is_straight():
		warnings.append("node \"%s\" had a curved unfilled stroke -- converted as a straight-edged ribbon shape" % _label(n))


## A stroke on a closed FILLED subpath becomes a Border: a second face offset outward, painted behind
## its parent and live-linked to it. TopologyOps.add_border hard-codes that offset to 1 grid unit (so
## does resync_borders), so an SVG's arbitrary float stroke width is only ever approximated here.
static func _emit_border(n: SvgNode, face_id: int, stroke_half: float, doc: AssetDocument,
		state: Dictionary) -> void:
	var warnings: Array[String] = state["warnings"]
	var bid := TopologyOps.add_border(doc, face_id)
	if bid == -1:
		return
	doc.faces.set_fill(bid, n.stroke)
	if absf(stroke_half - 1.0) > BORDER_WIDTH_TOLERANCE:
		warnings.append("node \"%s\" had a %.2f-cell stroke half-width -- its Border is 1 cell wide (a Border's offset is fixed)" % [_label(n), stroke_half])


## A node's name for a warning message, falling back to its id so every warning names something.
static func _label(n: SvgNode) -> String:
	return n.name if not n.name.is_empty() else "#%d" % n.id
