class_name UiStateFilter
extends RefCounted
## Filters a captured UI-state dict (the selection, edit focus and Layers-panel multi-select every history entry carries,
## `EditorShell._capture_ui_state`) against a restored document, dropping the ids it no longer has -- they would scope
## tools onto nothing. Pure statics. .claude/docs/UNDO.md


## `ui[key]` (an id list), minus the ids `store_has` (a store's `has`) rejects.
static func surviving_ids(ui: Dictionary, key: String, store_has: Callable) -> PackedInt32Array:
	var out := PackedInt32Array()
	for id in ui.get(key, [] as Array[int]):
		if store_has.call(int(id)):
			out.append(int(id))
	return out


## The captured Layers-panel multi-select, minus rows whose layer or shape the restore removed.
static func surviving_panel_selection(doc: AssetDocument, panel: Dictionary) -> Dictionary:
	var shapes: Dictionary = {}
	for key in (panel.get("selected_shape_keys", {}) as Dictionary):
		var entry: Dictionary = panel["selected_shape_keys"][key]
		if doc.faces.has(int(entry.get("seed_id", -1))) and doc.layers.has(int(entry.get("layer_id", -1))):
			shapes[key] = entry
	var layers: Dictionary = {}
	for lid in (panel.get("selected_layer_ids", {}) as Dictionary):
		if doc.layers.has(int(lid)):
			layers[lid] = true
	return {"selected_shape_keys": shapes, "selected_layer_ids": layers}
