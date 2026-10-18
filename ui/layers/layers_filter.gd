class_name LayersFilter
extends RefCounted
## The Layers panel's name filter: the trimmed, lower-cased text, how many rows the last refresh showed under it, and the
## per-pass "does this layer hold a match" memo. A friend of the panel: it reads the document and the panel's entry builders.
## .claude/docs/LAYERS_PANEL.md

## The filter, trimmed and lower-cased -- "" = off. App-only, never persisted.
var text := ""

## Rows the last refresh() showed under the filter (shapes + Lines), for the `[layers] filter=` line.
var shown := 0

## One pass's "does this layer (or a sub-layer) hold a match" answers.
var memo: Dictionary[int, bool] = {}

var _panel: LayersPanel


func _init(owner: LayersPanel) -> void:
	_panel = owner


func matches(name: String) -> bool:
	return text.is_empty() or name.to_lower().contains(text)


## A shape entry's display name -- the row's own text (ElementPaths, the one naming rule).
func entry_name(layer_id: int, entry: Dictionary) -> String:
	return ElementPaths.shape_display_name(_panel._doc, layer_id, _panel._doc.faces.get_face(int(entry["seed_id"])), entry["fallback_name"])


func line_name(entry: Dictionary) -> String:
	var l := _panel._doc.lines.get_line(int(entry["line_id"]))
	return l.name if l != null and not l.name.is_empty() else String(entry["fallback_name"])


## Whether layer `layer_id` -- its own shapes and Lines, or a sub-layer (by name or by content) -- holds
## a filter match.
func layer_has_match(layer_id: int) -> bool:
	if memo.has(layer_id):
		return memo[layer_id]
	var found := false
	for e in _panel._shape_entries(_panel._refresh_layer_shapes(layer_id), 0.0):
		if matches(entry_name(layer_id, e)):
			found = true
			break
	if not found:
		for e in _panel._line_entries(layer_id):
			if matches(line_name(e)):
				found = true
				break
	if not found:
		for sub_id in _panel._doc.layers.children_of(layer_id):
			var sl := _panel._doc.layers.get_layer(sub_id)
			if sl != null and (matches(sl.name) or layer_has_match(sub_id)):
				found = true
				break
	memo[layer_id] = found
	return found
