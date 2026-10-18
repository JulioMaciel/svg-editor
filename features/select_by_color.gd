class_name SelectByColor
extends RefCounted
## "Select by Color": expands a face / shape selection to every OTHER visible shape painted with a colour the
## selection already has. SOLID paint only -- a gradient, a hand-painted texture or a per-vertex colour override
## is not "a colour", so such a face neither lends its colour nor matches one. Pure and UI-free: the toolbar's
## gate (`refusal`) and the op (`plan`) read the same rule, so the button is never enabled on a run the op refuses.
## Colours compare at the 8-bit precision they are stored in (`Color.to_rgba32`, alpha included); the fuzzy
## match is the Grid Filter's job (.claude/docs/FILTER.md).


## True when `f` paints one flat colour: no gradient, no linked texture, no vertex colour overrides.
static func is_solid(doc: AssetDocument, f: FaceData) -> bool:
	if f.gradient != null or f.pattern_recipe != -1:
		return false
	for vid in f.loop:
		if doc.vertices.has_color(int(vid)):
			return false
	return true


## "" when `selected` (face ids) holds at least one solid-painted face, else why the action does not apply.
static func refusal(doc: AssetDocument, selected: Array[int]) -> String:
	for fid in selected:
		var f := doc.faces.get_face(fid)
		if f != null and is_solid(doc, f):
			return ""
	return "select a solid-painted shape"


## {"refusal": String, "colors": Dictionary[int, Color] (rgba32 -> colour), "shapes": Array[int]} -- `shapes` are the
## PRIMARY face ids of the visible, not-yet-selected shapes to add (each brings its parts, see
## TopologyQueries.shape_component). A shape matches when ANY of its faces is solid and painted a seed colour. A
## non-empty `refusal` means nothing to do; an empty `shapes` with no refusal means no other shape shares it.
static func plan(doc: AssetDocument, selected: Array[int]) -> Dictionary:
	var out: Dictionary = {"refusal": refusal(doc, selected), "colors": {} as Dictionary[int, Color], "shapes": [] as Array[int]}
	if not String(out["refusal"]).is_empty():
		return out
	var colors: Dictionary[int, Color] = {}
	var picked: Dictionary[int, bool] = {}
	for fid in selected:
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		picked[CompoundOps.compound_primary(doc, fid)] = true
		if is_solid(doc, f):
			colors[f.fill.to_rgba32()] = f.fill
	var shapes: Array[int] = []
	var seen: Dictionary[int, bool] = {}
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if not colors.has(f.fill.to_rgba32()) or not is_solid(doc, f) or not ShapeVisibility.face_visible(doc, fid):
			continue
		var primary := CompoundOps.compound_primary(doc, fid)
		if picked.has(primary) or seen.has(primary):
			continue
		seen[primary] = true
		shapes.append(primary)
	out["colors"] = colors
	out["shapes"] = shapes
	return out
