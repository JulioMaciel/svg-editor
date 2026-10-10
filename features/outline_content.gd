class_name OutlineContent
extends RefCounted
## What a Layer Outline wraps: the painted art of one layer family as RegionBool regions (world/grid
## space) -- the first half of `LayerOutline.plan`, the rim itself being the second. See
## .claude/docs/LAYER_OUTLINES.md.
##
## Every decision about what counts as art lives here, so the preview, the commit and the refusal text
## cannot disagree about it: the recipe's source toggles (sub-layers / face outlines / Lines), hidden
## art, art that is itself an outline shape, and the two reshapes the recipe can apply to the union --
## `close` (merge distance) and `drop_small` (minimum piece size). Pure: no document mutation.


## `layer_id` plus -- when the recipe wraps sub-layers -- its direct sub-layers whose OWN visibility flag
## is on: the family whose art the outline wraps. The target layer's own visibility is deliberately
## ignored: outlining a layer the user has hidden for the moment is still a meaningful request.
static func family(doc: AssetDocument, layer_id: int, recipe: OutlineRecipe) -> Array[int]:
	var out: Array[int] = [layer_id]
	if not recipe.include_sublayers:
		return out
	for cid in doc.layers.children_of(layer_id):
		var cl := doc.layers.get_layer(cid)
		if cl != null and cl.visible:
			out.append(cid)
	return out


## Whether `f` is art at all: not hidden, not any layer's outline shape, a real loop. An explicit selection
## (`OutlineSource.of_faces`) wraps every art face it names.
static func is_art_face(doc: AssetDocument, f: FaceData) -> bool:
	return f != null and not f.hidden and f.loop.size() >= 3 and not LayerOutline.is_outline_member(doc, f)


## Whether `f` counts as art a LAYER's outline wraps: art the user did not exclude from it.
static func is_content_face(doc: AssetDocument, f: FaceData) -> bool:
	return is_art_face(doc, f) and not is_excluded(doc, f)


## Whether the user excluded `f`'s SHAPE from the outline: the flag on the face itself, or -- a compound
## keeps one row, so the flag is set on its primary -- on the primary it is a part of.
static func is_excluded(doc: AssetDocument, f: FaceData) -> bool:
	if f == null:
		return false
	if f.layer_outline_excluded:
		return true
	if f.part_of != -1:
		var primary := doc.faces.get_face(f.part_of)
		return primary != null and primary.layer_outline_excluded
	return false


## The shapes (compound primaries, never a part or an outline) of `layer_id`'s family the user excluded --
## what the settings panel counts and "Include all" clears.
static func excluded_shapes(doc: AssetDocument, layer_id: int, recipe: OutlineRecipe) -> Array[int]:
	var out: Array[int] = []
	for lid in family(doc, layer_id, recipe):
		for fid in doc.faces.ids_in_layer(lid):
			var f := doc.faces.get_face(fid)
			if f != null and f.layer_outline_excluded and f.part_of == -1 and not f.layer_outline:
				out.append(fid)
	return out


## Whether `layer_id`'s family holds art the outline WOULD wrap but for the user's exclusions -- what turns
## "nothing to outline" into the more helpful "every shape is excluded".
static func only_excluded(doc: AssetDocument, layer_id: int, recipe: OutlineRecipe) -> bool:
	for lid in family(doc, layer_id, recipe):
		for fid in doc.faces.ids_in_layer(lid):
			var f := doc.faces.get_face(fid)
			if is_art_face(doc, f) and is_excluded(doc, f):
				return true
	return false


static func is_content_line(l: LineData) -> bool:
	return l != null and not l.hidden and l.outline_width > 0.0 and l.outline_color.a > 0.0 and l.chain.size() >= 2


## Whether `recipe` would wrap anything at all on `layer_id` -- `LayerOutline.refusal`'s content test.
static func has_content(doc: AssetDocument, layer_id: int, recipe: OutlineRecipe) -> bool:
	for lid in family(doc, layer_id, recipe):
		for fid in doc.faces.ids_in_layer(lid):
			if is_content_face(doc, doc.faces.get_face(fid)):
				return true
		if not recipe.include_lines:
			continue
		for line_id in doc.lines.ids_in_layer(lid):
			if is_content_line(doc.lines.get_line(line_id)):
				return true
	return false


## What `recipe` would wrap on `layer_id`, counted with the very predicates `collect` samples by but WITHOUT
## sampling (a few ms even on the biggest layer): {"layers": Array[String] -- the names of the family's
## layers that hold art, "shapes": int -- a compound counts once, "lines": int}. The panel's "Wraps ..." line
## and its empty-layer hint (`OutlineText`) read it.
static func scope(doc: AssetDocument, layer_id: int, recipe: OutlineRecipe) -> Dictionary:
	var names: Array[String] = []
	var shapes := 0
	var lines := 0
	for lid in family(doc, layer_id, recipe):
		var own := 0
		for fid in doc.faces.ids_in_layer(lid):
			var f := doc.faces.get_face(fid)
			if is_content_face(doc, f) and f.part_of == -1:
				own += 1
		shapes += own
		var own_lines := 0
		if recipe.include_lines:
			for line_id in doc.lines.ids_in_layer(lid):
				if is_content_line(doc.lines.get_line(line_id)):
					own_lines += 1
		lines += own_lines
		if own + own_lines > 0:
			var l := doc.layers.get_layer(lid)
			names.append(l.name if l != null else str(lid))
	return {"layers": names, "shapes": shapes, "lines": lines}


## How big the art `recipe` would wrap is, as Vector2i(regions, sampled points) at `flatness` -- the cheap
## size measure (it only samples: a few ms even on the biggest layer) the Layer Outline panel judges "a plan
## is affordable unasked" by, before running one that can take minutes on a huge imported layer. Anchors
## would not do: a 1024-anchor layer took 160 s while a 1772-anchor one took 6 (tools/bench_layer_outline.gd);
## it is the many overlapping faces with their sampled curves that cost.
static func stats(doc: AssetDocument, layer_id: int, recipe: OutlineRecipe, flatness: float) -> Vector2i:
	var found := collect(doc, layer_id, recipe, flatness)
	var points := 0
	for r in found:
		points += (r["outer"] as PackedVector2Array).size()
		for h: PackedVector2Array in (r["holes"] as Array):
			points += h.size()
	return Vector2i(found.size(), points)


## The painted art of `layer_id`'s family as regions: every content face's sampled boundary, plus -- as
## the recipe allows -- the real band of every face Outline (FaceOutline.resolve, or `covered` for a holed
## face: an OUTSIDE/CENTER outline reaches past the fill) and every Line (FaceOutline.resolve_open). The outline therefore wraps what is
## actually painted. `flatness` (cells) is how far a sampled curve may sit from the true one -- see
## LayerOutline.CONTENT_FLATNESS_PER_TOL.
static func collect(doc: AssetDocument, layer_id: int, recipe: OutlineRecipe, flatness: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for lid in family(doc, layer_id, recipe):
		for fid in doc.faces.ids_in_layer(lid):
			var f := doc.faces.get_face(fid)
			if is_content_face(doc, f):
				_collect_face(doc, f, recipe, flatness, out)
		if not recipe.include_lines:
			continue
		for line_id in doc.lines.ids_in_layer(lid):
			_collect_line(doc, doc.lines.get_line(line_id), flatness, out)
	return out


## The same art for an EXPLICIT set (`OutlineSource.of_faces`): every named face (already filtered to art; the
## user's per-shape exclusion does not apply to a selection), with the recipe's outline toggle, and -- when the
## recipe wraps Lines -- every named Line. Faces first, then Lines, like `collect`.
static func collect_faces(doc: AssetDocument, face_ids: Array[int], line_ids: Array[int], recipe: OutlineRecipe,
		flatness: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if is_art_face(doc, f):
			_collect_face(doc, f, recipe, flatness, out)
	if recipe.include_lines:
		for line_id in line_ids:
			_collect_line(doc, doc.lines.get_line(line_id), flatness, out)
	return out


## One art face's regions: its sampled boundary, plus -- when the recipe allows -- its real outline band. A HOLED face
## contributes what it paints (`FaceOutline.covered`: the band rims its holes too); a hole-free one its fill and band.
static func _collect_face(doc: AssetDocument, f: FaceData, recipe: OutlineRecipe, flatness: float,
		out: Array[Dictionary]) -> void:
	var ring := FaceBoundarySampler.face_polygon(doc, f, flatness)
	if ring.size() < 3:
		return
	var region := RegionBool.make(ring, FaceBoundarySampler.hole_polygons(doc, f, flatness))
	var outlined := recipe.include_outlines and f.has_outline()
	if outlined and f.has_holes():
		out.append_array(FaceOutline.covered(region, f.outline_width, f.outline_align, f.outline_join))
		return
	out.append(region)
	if outlined:
		_append_bands(out, FaceOutline.resolve(ring, f.outline_width, f.outline_align, f.outline_join))


## One Line's outline band (nothing for a Line that paints nothing).
static func _collect_line(doc: AssetDocument, l: LineData, flatness: float, out: Array[Dictionary]) -> void:
	if not is_content_line(l):
		return
	var pts := FaceBoundarySampler.line_polyline(doc, l, flatness)
	_append_bands(out, FaceOutline.resolve_open(pts, l.outline_width, l.outline_join, l.outline_cap))


static func _append_bands(out: Array[Dictionary], res: Dictionary) -> void:
	var outers: Array[PackedVector2Array] = res["outers"]
	var holes: Array = res["holes"]
	for i in outers.size():
		var hs: Array[PackedVector2Array] = []
		for h: PackedVector2Array in (holes[i] as Array):
			hs.append(h)
		out.append(RegionBool.make(outers[i], hs))


## `regions` morphologically CLOSED by `radius` cells: grown, unioned, shrunk back by the same radius. Two
## pieces closer than 2 x radius fuse into one region (the gap between them filled solid), and a concave
## notch or enclosed gap narrower than that fills in; a convex corner comes back as it was. Always the
## round (disk) structuring element, whatever the outline's own corner style -- its arcs `detail` times
## finer than Geometry2D's own (`RegionBool.offset_polygon`). `radius` <= 0 is the identity -- the default
## recipe never pays for this.
static func close(regions: Array[Dictionary], radius: float, detail: float = 1.0) -> Array[Dictionary]:
	if radius <= 0.0 or regions.is_empty():
		return regions
	var grown: Array[Dictionary] = []
	for r in regions:
		grown.append_array(RegionBool.grow(r, radius, Geometry2D.JOIN_ROUND, detail))
	var out: Array[Dictionary] = []
	for r in RegionBool.union(grown):
		out.append_array(RegionBool.shrink(r, radius, Geometry2D.JOIN_ROUND, detail))
	return out


## `regions` without those whose net area (outer minus holes, cells^2) is under `min_cells2` -- a speck
## of art that is not worth a rim. `min_cells2` <= 0 is the identity.
static func drop_small(regions: Array[Dictionary], min_cells2: float) -> Array[Dictionary]:
	if min_cells2 <= 0.0:
		return regions
	var out: Array[Dictionary] = []
	for r in regions:
		if RegionBool.net_area(r) >= min_cells2:
			out.append(r)
	return out
