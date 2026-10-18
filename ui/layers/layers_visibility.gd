class_name LayersVisibility
extends RefCounted
## The Layers panel's eye gestures: a row's eye toggle (batched over a multi-select) and Ctrl+click solo. A friend of the panel:
## it reads the selection / highlight dicts and emits the panel's visibility signals. .claude/docs/LAYERS_PANEL.md

var _panel: LayersPanel


func _init(owner: LayersPanel) -> void:
	_panel = owner


## A layer row's eye toggle: while `layer_id` sits in a 2+ multi-select, applies `on` to every
## selected layer at once (one undo step, see LayerRowsController.on_visibility_batch); otherwise
## behaves exactly as a lone toggle always did.
func on_layer_toggled(layer_id: int, on: bool) -> void:
	var ids := layer_batch(layer_id)
	if ids.size() > 1:
		_panel.visibility_batch_set.emit(ids, on)
	else:
		_panel.visibility_set.emit(layer_id, on)


## The shape-row twin of _on_layer_eye_toggled above.
func on_shape_toggled(layer_id: int, seed_id: int, on: bool) -> void:
	var ids := shape_batch(layer_id, seed_id)
	if ids.size() > 1:
		_panel.shape_visibility_batch_set.emit(ids, on)
	else:
		_panel.shape_visibility_set.emit(seed_id, on)


## The layers an eye gesture on `layer_id`'s row acts on: `layer_id` first, then every other
## selected layer while it sits in a 2+ multi-select -- else just itself.
func layer_batch(layer_id: int) -> Array[int]:
	var ids: Array[int] = [layer_id]
	if _panel._selected_layer_ids.size() > 1 and _panel._selected_layer_ids.has(layer_id):
		for lid in _panel._selected_layer_ids:
			if int(lid) != layer_id:
				ids.append(int(lid))
	return ids


## The shape twin of _layer_batch. The multi-select is what the dock HIGHLIGHTS
## (_highlighted_shape_keys), so a selection made on the canvas counts too.
func shape_batch(layer_id: int, seed_id: int) -> Array[int]:
	var ids: Array[int] = [seed_id]
	var lit := _panel._highlighted_shape_keys()
	if lit.size() > 1 and lit.has(_panel._shape_key(layer_id, seed_id)):
		for k in lit:
			var sid := int((lit[k] as Dictionary)["seed_id"])
			if sid != seed_id:
				ids.append(sid)
	return ids


## The Line-row twin of _on_layer_eye_toggled above.
func on_line_toggled(layer_id: int, line_id: int, on: bool) -> void:
	if _panel._selected_line_keys.size() > 1 and _panel._selected_line_keys.has(_panel._line_key(layer_id, line_id)):
		var ids: Array[int] = []
		for k in _panel._selected_line_keys:
			ids.append(int((_panel._selected_line_keys[k] as Dictionary)["line_id"]))
		_panel.line_visibility_batch_set.emit(ids, on)
	else:
		_panel.line_visibility_set.emit(line_id, on)


## A layer row's Ctrl+click on its eye: keeps the layer -- and every other selected layer while it sits in
## a 2+ multi-select, the clicked one first -- visible, everything else hidden (visibility_solo_requested).
func on_layer_solo(layer_id: int) -> void:
	var no_shapes: Array[int] = []
	var no_lines: Array[int] = []
	_panel.visibility_solo_requested.emit(layer_batch(layer_id), no_shapes, no_lines)


## A shape's or Line's (`kind` "shape" / "line") Ctrl+click on its eye: keeps it visible -- and, while it
## sits in a 2+ multi-select, every other highlighted shape AND Line (a canvas selection can light both
## kinds at once) -- everything else hidden. The clicked row comes first in its own kind's list.
func on_leaf_solo(kind: String, layer_id: int, id: int) -> void:
	var seed_ids: Array[int] = []
	var line_ids: Array[int] = []
	var lit_shapes := _panel._highlighted_shape_keys()
	var lit_lines := _panel._highlighted_line_keys()
	var key := _panel._shape_key(layer_id, id) if kind == "shape" else _panel._line_key(layer_id, id)
	var lit_here := lit_shapes if kind == "shape" else lit_lines
	if kind == "shape":
		seed_ids.append(id)
	else:
		line_ids.append(id)
	if lit_here.has(key) and lit_shapes.size() + lit_lines.size() > 1:
		for k in lit_shapes:
			var seed_id := int((lit_shapes[k] as Dictionary)["seed_id"])
			if not seed_ids.has(seed_id):
				seed_ids.append(seed_id)
		for k in lit_lines:
			var line_id := int((lit_lines[k] as Dictionary)["line_id"])
			if not line_ids.has(line_id):
				line_ids.append(line_id)
	var no_layers: Array[int] = []
	_panel.visibility_solo_requested.emit(no_layers, seed_ids, line_ids)
