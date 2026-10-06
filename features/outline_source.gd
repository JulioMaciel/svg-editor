class_name OutlineSource
extends RefCounted
## What a generated outline wraps -- a whole LAYER family (the Layer Border: every visible shape of the layer and its
## sub-layers, the recipe's source toggles deciding what counts) or an explicit set of FACES and Lines (a selection:
## "outline these as one silhouette", and Expand to Shapes). A pure value that only dispatches: every decision about
## what counts as art stays in `LayerBorderContent`, so a preview, a commit and a refusal cannot disagree about it.
## See .claude/docs/OUTLINE.md and LAYER_BORDERS.md.
##
## A FACES source holds its art faces BACK TO FRONT (`TopologyOps.paint_rank`) and an `anchor` -- the backmost one --
## so the silhouette it generates can sit directly behind it (`FaceStore.place_behind`), exactly where the art paints
## over the rim and only the rim shows, the way a layer's border sits at the back of its layer.

enum Kind { LAYER, FACES }

var kind: int = Kind.LAYER
## LAYER: the layer whose family is wrapped.
var layer_id: int = -1
## FACES: the art faces, back to front (hidden, degenerate and border-shape faces already dropped), and the Lines.
var face_ids: Array[int] = []
var line_ids: Array[int] = []
## FACES: the backmost face (-1 when only Lines were given): the silhouette is placed directly behind it.
var anchor: int = -1


static func of_layer(p_layer_id: int) -> OutlineSource:
	var s := OutlineSource.new()
	s.kind = Kind.LAYER
	s.layer_id = p_layer_id
	return s


## The art of `p_face_ids` (and `p_line_ids`) as one source. `whole_shapes` widens every face to its whole shape (a
## compound's every outline, `TopologyOps.shape_component`) -- what a selection of one outline of a compound means.
## A face that is hidden, has no area or belongs to a Layer Border shape is not art and is dropped; the user's per-shape
## EXCLUSION is deliberately ignored (an explicit selection is an explicit request).
static func of_faces(doc: AssetDocument, p_face_ids: Array[int], p_line_ids: Array[int] = [],
		whole_shapes: bool = false) -> OutlineSource:
	var s := OutlineSource.new()
	s.kind = Kind.FACES
	if doc == null:
		return s
	var seen: Dictionary[int, bool] = {}
	var ranked: Array[Dictionary] = []
	for fid in p_face_ids:
		var members: Array[int] = [fid]
		if whole_shapes and doc.faces.has(fid):
			members.assign(TopologyOps.shape_component(doc, TopologyOps.compound_primary(doc, fid))["faces"])
		for member in members:
			if seen.has(member) or not LayerBorderContent.is_art_face(doc, doc.faces.get_face(member)):
				continue
			seen[member] = true
			var rank := TopologyOps.paint_rank(doc, member)
			ranked.append({"fid": member, "rank": rank})
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ra: Vector2i = a["rank"]
		var rb: Vector2i = b["rank"]
		return ra.x < rb.x or (ra.x == rb.x and ra.y < rb.y))
	for entry in ranked:
		s.face_ids.append(int(entry["fid"]))
	if not s.face_ids.is_empty():
		s.anchor = s.face_ids[0]
	for lid in p_line_ids:
		if not s.line_ids.has(lid) and LayerBorderContent.is_content_line(doc.lines.get_line(lid)):
			s.line_ids.append(lid)
	return s


func is_layer() -> bool:
	return kind == Kind.LAYER


## The layer a generated outline is minted on: the layer itself, or -- for a face set -- the backmost face's layer
## (the first Line's when there are no faces). -1 when nothing resolves.
func host_layer(doc: AssetDocument) -> int:
	if doc == null:
		return -1
	if kind == Kind.LAYER:
		return layer_id
	if anchor != -1 and doc.faces.has(anchor):
		return doc.faces.get_face(anchor).layer
	for lid in line_ids:
		var l := doc.lines.get_line(lid)
		if l != null:
			return l.layer
	return -1


## The recipe a fresh draft starts from: the layer's own for a LAYER source, the factory one for a face set.
func default_recipe(doc: AssetDocument) -> LayerBorderRecipe:
	if kind == Kind.LAYER and doc != null:
		var l := doc.layers.get_layer(layer_id)
		if l != null:
			return l.border.duplicate()
	return LayerBorderRecipe.new()


## "" when this source can be outlined under `recipe` (null = the layer's own), else the reason, worded for the
## status line and the panel's report.
func refusal(doc: AssetDocument, recipe: LayerBorderRecipe = null) -> String:
	if doc == null or doc.is_svg():
		return "Outline needs a grid asset"
	if kind == Kind.LAYER:
		return LayerBorder.refusal(doc, layer_id, recipe)
	if face_ids.is_empty() and line_ids.is_empty():
		return "Nothing to outline"
	var host := doc.layers.get_layer(host_layer(doc))
	if host == null:
		return "No such layer"
	if host.instance_root != -1:
		return "Instance layers are read-only"
	return ""


## The art as RegionBool regions (world/grid space) -- the first half of `LayerBorder.plan_source`.
func collect(doc: AssetDocument, recipe: LayerBorderRecipe, flatness: float) -> Array[Dictionary]:
	if kind == Kind.LAYER:
		return LayerBorderContent.collect(doc, layer_id, recipe, flatness)
	return LayerBorderContent.collect_faces(doc, face_ids, line_ids, recipe, flatness)


## What `recipe` would wrap, counted without sampling: {"layers": Array[String], "shapes": int, "lines": int}
## (`LayerBorderContent.scope`'s contract).
func scope(doc: AssetDocument, recipe: LayerBorderRecipe) -> Dictionary:
	if kind == Kind.LAYER:
		return LayerBorderContent.scope(doc, layer_id, recipe)
	var names: Array[String] = []
	var primaries: Dictionary[int, bool] = {}
	for fid in face_ids:
		primaries[TopologyOps.compound_primary(doc, fid)] = true
		var l := doc.layers.get_layer(doc.faces.get_face(fid).layer)
		var name := l.name if l != null else str(doc.faces.get_face(fid).layer)
		if not names.has(name):
			names.append(name)
	var lines := line_ids.size() if recipe.include_lines else 0
	return {"layers": names, "shapes": primaries.size(), "lines": lines}


## How big the art is, as Vector2i(regions, sampled points) at `flatness` (`LayerBorderContent.stats`'s contract).
func stats(doc: AssetDocument, recipe: LayerBorderRecipe, flatness: float) -> Vector2i:
	var found := collect(doc, recipe, flatness)
	var points := 0
	for r in found:
		points += (r["outer"] as PackedVector2Array).size()
		for h: PackedVector2Array in (r["holes"] as Array):
			points += h.size()
	return Vector2i(found.size(), points)


func equals(other: OutlineSource) -> bool:
	return other != null and kind == other.kind and layer_id == other.layer_id and anchor == other.anchor \
		and face_ids == other.face_ids and line_ids == other.line_ids
