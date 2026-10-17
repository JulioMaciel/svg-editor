class_name ShapeNaming
extends RefCounted
## Names of shapes and layers: the directional (left / right, top / bottom, inner / outer) opposite of a name, the
## parent-name pattern, and the full-path unique-name rules every create / rename / duplicate / move goes through.
## Pure statics over a document. .claude/docs/NAME_UNIQUENESS.md, .claude/docs/LAYERS_PANEL.md

## Case-insensitive isolated-directional-word detector -- backs "Directional duplicate naming" (see
## CLAUDE.md): a name whose only directional cue is exactly one of "left"/"right"/"l"/"r", set off
## from surrounding letters by anything else (space, underscore, digit, hyphen, or string start/end
## -- NOT plain regex \b, which treats "_" as a word char and would miss "eye_L") gets that word
## replaced with its opposite, preserving the matched word's own case style (ALL CAPS / Capitalized /
## lowercase). "leftover" or "Real" don't match -- the letters run straight into the rest of the
## word. Returns "" if no such word is found, the signal callers use to fall back to the plain
## "<name> copy" convention instead. Only the first match is swapped -- multiple directional words in
## one name is not a supported case.
static func opposite_directional_name(name: String) -> String:
	var re := RegEx.new()
	re.compile("(?<![a-z])(left|right|l|r)(?![a-z])")
	var m := re.search(name.to_lower())
	if m == null:
		return ""
	var opposite_of: Dictionary[String, String] = {"left": "right", "right": "left", "l": "r", "r": "l"}
	var opposite_lower: String = opposite_of[m.get_string(0)]
	var start := m.get_start()
	var end := m.get_end()
	var original := name.substr(start, end - start)
	var opposite := opposite_lower
	if original == original.to_upper():
		opposite = opposite_lower.to_upper()
	elif original == original.capitalize():
		opposite = opposite_lower.capitalize()
	return name.substr(0, start) + opposite + name.substr(end)


## "left"<->"right" lookup backing LayerData.side (horizontal axis) auto-tagging (duplicate_layer,
## ComponentOps.add_instance) -- "" and "center" (untagged / no opposite) map to themselves.
static func opposite_side_h(side: String) -> String:
	if side == "left":
		return "right"
	if side == "right":
		return "left"
	return side


## "top"<->"bottom" lookup backing LayerData.side_v auto-tagging -- same idiom as
## opposite_side_h, "" and "center" map to themselves.
static func opposite_side_v(side: String) -> String:
	if side == "top":
		return "bottom"
	if side == "bottom":
		return "top"
	return side


## "inner"<->"outer" lookup backing LayerData.side_r auto-tagging -- same idiom as
## opposite_side_h. No "center" value on this axis (no meaningful inner/outer midpoint).
static func opposite_side_r(side: String) -> String:
	if side == "inner":
		return "outer"
	if side == "outer":
		return "inner"
	return side


## Whether `f`'s display name is auto-composed from its owning layer's name + its own side-tag
## suffix (see ui/layers_panel.gd's Layers-panel row display) -- true when EITHER
## `f.use_parent_name` or its owning layer's `LayerData.force_children_names` is set, AND `f`
## actually carries at least one non-empty side tag (an untagged shape has no suffix to compose,
## so it keeps its normal manual/fallback name even with the flag on).
static func shape_uses_parent_name(doc: AssetDocument, f: FaceData) -> bool:
	if f == null:
		return false
	if f.side == "" and f.side_v == "" and f.side_r == "":
		return false
	if f.use_parent_name:
		return true
	var layer := doc.layers.get_layer(f.layer)
	return layer != null and layer.force_children_names


## Seed id of a sibling shape (same owning layer `layer_id`, already using the parent-name pattern
## per shape_uses_parent_name) whose (side, side_v, side_r) exactly matches the CANDIDATE values
## given -- i.e. would compose to the identical full name once the candidate change is applied.
## Excludes `exclude_seed_id` (the shape being edited itself). Returns -1 if no conflict; an
## untagged candidate never conflicts (nothing composes from an empty suffix).
static func parent_name_conflict(doc: AssetDocument, layer_id: int, exclude_seed_id: int, side: String, side_v: String, side_r: String) -> int:
	if side == "" and side_v == "" and side_r == "":
		return -1
	for fid in doc.faces.ids_in_layer(layer_id):
		if fid == exclude_seed_id:
			continue
		var f := doc.faces.get_face(fid)
		if not shape_uses_parent_name(doc, f):
			continue
		if f.side == side and f.side_v == side_v and f.side_r == side_r:
			return fid
	return -1


## True if turning `layer_id`'s LayerData.force_children_names ON would put 2 or more of its own
## tagged shape children at the same (side, side_v, side_r) -- checked BEFORE the flag
## is actually set, since flipping it on makes every tagged child use the pattern simultaneously
## (see shape_uses_parent_name).
static func layer_force_children_names_conflicts(doc: AssetDocument, layer_id: int) -> bool:
	var seen: Dictionary = {}
	for fid in doc.faces.ids_in_layer(layer_id):
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		if f.side == "" and f.side_v == "" and f.side_r == "":
			continue
		var key := "%s|%s|%s" % [f.side, f.side_v, f.side_r]
		if seen.has(key):
			return true
		seen[key] = true
	return false


## First unused name in the {base_name, base_name_2, base_name_3, ...} sequence -- the shared
## suffix algorithm behind full-path name uniqueness (see .claude/docs/NAME_UNIQUENESS.md). No
## zero-padding -- a padded "_002" is unnecessarily wide for what's almost always a single-digit
## count -- starting at `_2` (bare `base_name` is tried first and wins if free). Fills a gap rather
## than always appending past the highest existing suffix -- if `_2` is taken but `_3` is free, a
## second collision lands on `_3`, not `_4`.
static func unique_child_name(taken: PackedStringArray, base_name: String) -> String:
	if not taken.has(base_name):
		return base_name
	var n := 2
	while taken.has("%s_%d" % [base_name, n]):
		n += 1
	return "%s_%d" % [base_name, n]


## Full-path-uniqueness fix for a layer name: `candidate_name` if it collides with no OTHER
## sibling layer (same `parent_id` -- top-level layers share the `-1` scope) carrying the EXACT
## SAME `(side, side_v, side_r)` tag tuple, else a `unique_child_name`-suffixed variant. The tuple
## match matters -- see CLAUDE.md "Directional duplicate naming": a tagged pair like "eye"(left) /
## "eye"(right) is INTENTIONALLY left with identical text, distinguished only by the row's own side
## badge (`_draw_side_badge` in ui/layers_panel.gd, drawn for layer rows same as shape rows), the
## same badge-not-text idiom the "Parent-name pattern" standing decision uses for shapes. Only two
## siblings whose tags ALSO match (most commonly both untagged, `("","","")`) are a genuine,
## indistinguishable collision. Only non-empty sibling names participate -- an unnamed layer's own
## fallback ("Layer N", keyed by its globally unique id) is already unique by construction, never a
## real collision. An empty `candidate_name` is passed through unchanged (nothing to compare).
## `exclude_layer_id` omits the layer being renamed itself from its own sibling set.
static func dedupe_layer_sibling_name(doc: AssetDocument, parent_id: int, exclude_layer_id: int, candidate_name: String, side: String = "", side_v: String = "", side_r: String = "") -> String:
	if candidate_name == "":
		return candidate_name
	var siblings: Array[int] = doc.layers.children_of(parent_id) if parent_id != -1 else \
		doc.layers.order().filter(func(id: int) -> bool: return not doc.layers.is_sub_layer(id))
	var taken := PackedStringArray()
	for lid in siblings:
		if lid == exclude_layer_id:
			continue
		var l := doc.layers.get_layer(lid)
		if l != null and l.name != "" and l.side == side and l.side_v == side_v and l.side_r == side_r:
			taken.append(l.name)
	return unique_child_name(taken, candidate_name)


## Full-path-uniqueness fix for a shape name: `candidate_name` if it collides with no OTHER shape
## in the same layer, else a `unique_child_name`-suffixed variant. Compound parts (no row of their own), and any shape currently
## resolving through the parent-name pattern (`shape_uses_parent_name` -- ITS uniqueness is already
## governed by `parent_name_conflict`'s tag-tuple check, and siblings under that pattern are
## deliberately meant to share the same displayed text, see CLAUDE.md "Parent-name pattern") are
## excluded from the comparison set entirely. Only non-empty names participate, same reasoning as
## `dedupe_layer_sibling_name` -- an unnamed shape's "Shape N" fallback is a per-layer positional
## index, already unique among unnamed siblings by construction.
static func dedupe_shape_sibling_name(doc: AssetDocument, layer_id: int, exclude_seed_id: int, candidate_name: String) -> String:
	if candidate_name == "":
		return candidate_name
	var taken := PackedStringArray()
	for fid in doc.faces.ids_in_layer(layer_id):
		if fid == exclude_seed_id:
			continue
		var f := doc.faces.get_face(fid)
		if f == null or f.part_of != -1 or shape_uses_parent_name(doc, f):
			continue
		if f.name != "":
			taken.append(f.name)
	return unique_child_name(taken, candidate_name)


## Re-applies `dedupe_shape_sibling_name` for `seed_id` after its OWN `.layer` field just changed to
## `new_layer` -- a move can land a shape next to a sibling with the identical name that renaming it
## never anticipated (e.g. two shapes both named "Wing" ending up in the same layer via a Move-to-
## Layer/merge-down, not by either ever being renamed while colliding). No-op for a shape using the parent-name pattern (already excluded from shape-name
## comparison entirely, see `dedupe_shape_sibling_name`). Called after every place a shape's own
## `.layer` field changes as a result of a move: `move_shape_to_layer`, `move_selection_to_layer`,
## `merge_layer_down` (and by extension `create_group`, which is built on `move_shape_to_layer`).
static func dedupe_shape_name_after_layer_change(doc: AssetDocument, seed_id: int, new_layer: int) -> void:
	var f := doc.faces.get_face(seed_id)
	if f == null or f.name == "" or shape_uses_parent_name(doc, f):
		return
	var fixed := dedupe_shape_sibling_name(doc, new_layer, seed_id, f.name)
	if fixed != f.name:
		LayerEditOps.set_shape_name(doc, seed_id, fixed)
