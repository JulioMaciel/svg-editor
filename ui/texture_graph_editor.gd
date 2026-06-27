class_name TextureGraphEditor
extends VBoxContainer
## Embedded node-graph editor for one TextureRecipe's pattern — hosted in the shell's Textures
## workspace (toggled from the top ribbon, see CLAUDE.md "Texturized colors"). Edits `_recipe` —
## normally the live object already stored in the shell's TextureLibrary — directly, in place;
## every mutation emits `changed` so the shell can invalidate the baker, refresh the recipe docks,
## and debounce-autosave the library (no clone, no Save/Cancel — matches the app's "no Save
## button, autosaves" standing decision). Live preview reuses the shell's TextureBaker under the
## *same* recipe id, so this editor and the canvas share one cache entry.

signal changed(recipe_id: int)

var _recipe: TextureRecipe
var _library: TextureLibrary
var _baker: TextureBaker
var _node_uis: Dictionary[int, TextureNodeUI] = {}
var _reverting_marker := false

var _content := VBoxContainer.new()
var _empty_label := Label.new()
var _name_edit := LineEdit.new()
var _marker_btn := ColorPickerButton.new()
var _tiling_spin := SpinBox.new()
var _warning := Label.new()
var _preview := TextureRect.new()
var _graph_edit := GraphEdit.new()


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	_empty_label.text = "Select a texture, or create one with \"New texture…\"."
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_empty_label)

	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.visible = false
	add_child(_content)

	var fields := HBoxContainer.new()
	fields.custom_minimum_size = Vector2(0, 36)
	fields.add_theme_constant_override(&"separation", 8)

	fields.add_child(_field_label("Name"))
	_name_edit.placeholder_text = "Name"
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_name_edit.text_changed.connect(_on_name_changed)
	fields.add_child(_name_edit)

	fields.add_child(_field_label("Marker"))
	_marker_btn.edit_alpha = true
	_marker_btn.custom_minimum_size = Vector2(28, 28)
	_marker_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_marker_btn.color_changed.connect(_on_marker_color_changed)
	fields.add_child(_marker_btn)

	fields.add_child(_field_label("Tiling"))
	_tiling_spin.min_value = 1
	_tiling_spin.max_value = 512
	_tiling_spin.custom_minimum_size = Vector2(80, 0)
	_tiling_spin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tiling_spin.value_changed.connect(_on_tiling_changed)
	fields.add_child(_tiling_spin)

	_preview.custom_minimum_size = Vector2(36, 36)
	_preview.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_preview.stretch_mode = TextureRect.STRETCH_SCALE
	fields.add_child(_preview)
	_content.add_child(fields)

	_warning.add_theme_color_override(&"font_color", Color(1.0, 0.4, 0.4))
	_content.add_child(_warning)

	var palette := HBoxContainer.new()
	for type_id in TextureNodeTypes.ids():
		var def := TextureNodeTypes.get_def(type_id)
		var btn := Button.new()
		btn.text = "+ " + def.label
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(_on_add_node.bind(type_id))
		palette.add_child(btn)
	_content.add_child(palette)

	_graph_edit.custom_minimum_size = Vector2(0, 360)
	_graph_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_graph_edit.minimap_enabled = false
	_graph_edit.connection_request.connect(_on_connection_request)
	_graph_edit.disconnection_request.connect(_on_disconnection_request)
	_graph_edit.delete_nodes_request.connect(_on_delete_nodes_request)
	_content.add_child(_graph_edit)


static func _field_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return lbl


## Loads `recipe` (the live TextureLibrary entry, not a copy) for in-place editing. `baker` may be
## null (skips live preview — used by tests so they never touch real shader compilation; see
## TextureBaker's own test for why).
func load_recipe(recipe: TextureRecipe, library: TextureLibrary, baker: TextureBaker) -> void:
	_recipe = recipe
	_library = library
	_baker = baker
	_name_edit.text = _recipe.name
	_marker_btn.color = _recipe.marker_color
	_tiling_spin.value = _recipe.tiling
	_warning.text = ""
	_rebuild_graph_edit()
	_refresh_preview()
	_empty_label.visible = false
	_content.visible = true


## Returns to the empty state (called when the recipe being edited is deleted out from under it).
func clear() -> void:
	_recipe = null
	_library = null
	_baker = null
	_content.visible = false
	_empty_label.visible = true


func _rebuild_graph_edit() -> void:
	for c in _graph_edit.get_children():
		if c is TextureNodeUI:  # GraphEdit also owns its own furniture (e.g. _connection_layer) — leave it
			c.queue_free()
	_node_uis.clear()
	for id in _recipe.graph.nodes:
		var entry := _recipe.graph.get_node(id)
		var ui := TextureNodeUI.new(entry)
		ui.param_changed.connect(_on_param_changed)
		_node_uis[id] = ui
		_graph_edit.add_child(ui)
	for id in _recipe.graph.nodes:
		var entry := _recipe.graph.get_node(id)
		var def := TextureNodeTypes.get_def(entry.type)
		if def == null:
			continue
		for port_name in entry.inputs:
			var src_id: int = entry.inputs[port_name]
			var input_idx := _input_index(def, port_name)
			if input_idx == -1 or not _node_uis.has(src_id):
				continue
			_graph_edit.connect_node("n%d" % src_id, 0, "n%d" % id, input_idx + 1)


static func _input_index(def: TextureNodeTypes.NodeTypeDef, port_name: StringName) -> int:
	for i in def.inputs.size():
		if def.inputs[i].name == port_name:
			return i
	return -1


func _on_add_node(type_id: StringName) -> void:
	if _recipe == null:
		return
	var cascade := Vector2(24, 24) * _recipe.graph.nodes.size()
	_recipe.graph.add_node(type_id, {}, _graph_edit.scroll_offset + Vector2(40, 40) + cascade)
	_rebuild_graph_edit()
	_emit_changed()


func _on_param_changed(node_id: int, param_name: StringName, value: Variant) -> void:
	if _recipe == null:
		return
	var n := _recipe.graph.get_node(node_id)
	if n != null:
		n.params[param_name] = value
	_emit_changed()


func _on_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	if _recipe == null:
		return
	var to_id := _parse_id(to_node)
	var from_id := _parse_id(from_node)
	var target := _recipe.graph.get_node(to_id)
	if target == null:
		return
	var def := TextureNodeTypes.get_def(target.type)
	var input_idx := to_port - 1
	if def == null or input_idx < 0 or input_idx >= def.inputs.size():
		return
	var port_name := def.inputs[input_idx].name
	if target.inputs.has(port_name):
		var old_source: int = target.inputs[port_name]
		_graph_edit.disconnect_node("n%d" % old_source, 0, to_node, to_port)
	_recipe.graph.connect_input(to_id, port_name, from_id)
	_graph_edit.connect_node(from_node, from_port, to_node, to_port)
	_emit_changed()


func _on_disconnection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	if _recipe == null:
		return
	var to_id := _parse_id(to_node)
	var target := _recipe.graph.get_node(to_id)
	if target == null:
		return
	var def := TextureNodeTypes.get_def(target.type)
	var input_idx := to_port - 1
	if def == null or input_idx < 0 or input_idx >= def.inputs.size():
		return
	_recipe.graph.disconnect_input(to_id, def.inputs[input_idx].name)
	_graph_edit.disconnect_node(from_node, from_port, to_node, to_port)
	_emit_changed()


func _on_delete_nodes_request(nodes: Array) -> void:
	if _recipe == null:
		return
	for n in nodes:
		_recipe.graph.remove_node(_parse_id(String(n)))
	_rebuild_graph_edit()
	_emit_changed()


static func _parse_id(node_name: String) -> int:
	return int(node_name.substr(1))


func _on_name_changed(t: String) -> void:
	if _recipe == null:
		return
	_recipe.name = t
	_emit_changed()


## Reverts the picker if `c` collides with another recipe's marker (within TextureLibrary's
## MIN_MARKER_DISTANCE) — the library's marker-uniqueness invariant must hold at all times now
## that there's no Save gate to enforce it at commit time.
func _on_marker_color_changed(c: Color) -> void:
	if _reverting_marker or _recipe == null:
		return
	if not _library.is_marker_available(c, _recipe.id):
		_warning.text = "Marker color too close to an existing recipe."
		_reverting_marker = true
		_marker_btn.color = _recipe.marker_color
		_reverting_marker = false
		return
	_warning.text = ""
	_recipe.marker_color = c
	_emit_changed()


func _on_tiling_changed(v: float) -> void:
	if _recipe == null:
		return
	_recipe.tiling = v
	_emit_changed()


func _emit_changed() -> void:
	_refresh_preview()
	changed.emit(_recipe.id)


func _refresh_preview() -> void:
	if _baker == null or _recipe == null:
		return
	_baker.invalidate(_recipe.id)
	if not _baker.baked.is_connected(_on_baked):
		_baker.baked.connect(_on_baked)
	_preview.texture = _baker.get_texture(_recipe)


func _on_baked(recipe_id: int) -> void:
	if _baker != null and _recipe != null and recipe_id == _recipe.id:
		_preview.texture = _baker.get_texture(_recipe)
