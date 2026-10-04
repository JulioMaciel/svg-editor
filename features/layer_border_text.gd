class_name LayerBorderText
extends RefCounted
## The words of the Layer Border panel: what a border wraps, and why there is nothing to wrap yet. Pure (a
## document, a layer and a recipe in, a string out) so the panel and the tests cannot disagree about what the
## user is told. See .claude/docs/LAYER_BORDERS.md "The settings panel".


## "14 shapes, 2 Lines" -- the art a `LayerBorderContent.scope` counted; "" when there is none.
static func counts(scope: Dictionary) -> String:
	var shapes: int = scope["shapes"]
	var lines: int = scope["lines"]
	var parts := PackedStringArray()
	if shapes > 0:
		parts.append("%d shape%s" % [shapes, "" if shapes == 1 else "s"])
	if lines > 0:
		parts.append("%d Line%s" % [lines, "" if lines == 1 else "s"])
	return ", ".join(parts)


## "Wraps 14 shapes, 2 Lines · robe, borded" -- what the border wraps and which layers that art sits on; ""
## when there is none (then `empty_hint` says why).
static func scope_line(scope: Dictionary) -> String:
	var what := counts(scope)
	if what.is_empty():
		return ""
	var names: Array[String] = scope["layers"]
	return "Wraps %s · %s" % [what, ", ".join(names)]


## Why `layer_id` has nothing to outline and what to do about it -- "" when it has art, or the layer is gone.
## The most specific cause first: every shape excluded; the art is only in sub-layers while Sub-layers is off;
## the layer is a sub-layer and its PARENT holds the art (an empty "Layer 6" under "robe"); else a plain
## "nothing here yet". Neutral guidance, not a refusal: the panel shows it in its normal colour.
static func empty_hint(doc: AssetDocument, layer_id: int, recipe: LayerBorderRecipe) -> String:
	var l := doc.layers.get_layer(layer_id)
	if l == null or LayerBorderContent.has_content(doc, layer_id, recipe):
		return ""
	if LayerBorderContent.only_excluded(doc, layer_id, recipe):
		return "Every shape in '%s' is excluded from its border. Include all, or pick another layer." % l.name
	if not recipe.include_sublayers:
		var with_kids := recipe.duplicate()
		with_kids.include_sublayers = true
		var kids := counts(LayerBorderContent.scope(doc, layer_id, with_kids))
		if not kids.is_empty():
			return "'%s' has no art of its own, but its sub-layers have %s. Turn on Sub-layers to wrap them." % [l.name, kids]
	var text := "'%s' has no shapes or Lines yet. A Layer Border outlines the art of a layer and its sub-layers." % l.name
	var parent := doc.layers.get_layer(l.parent_id) if l.parent_id != -1 else null
	if parent != null:
		var up := counts(LayerBorderContent.scope(doc, parent.id, recipe))
		if not up.is_empty():
			return "%s Its parent '%s' has %s: click it in the Layers panel." % [text, parent.name, up]
	return text + " Click a layer that has art in the Layers panel."
