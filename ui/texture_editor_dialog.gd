class_name TextureEditorDialog
extends PopupPanel
## Node-graph editor for one TextureRecipe's pattern — opened by TexturePanel's "New texture…" or
## a row's Edit button. Works on a private clone (`_recipe`) so Cancel discards every change; Save
## validates (name non-empty, marker color not colliding with another recipe) and emits
## `recipe_saved`, leaving the shell to commit it into the TextureLibrary (add for a new draft,
## replace for an edit — see CLAUDE.md "Texturized colors"). Live preview reuses the shell's
## TextureBaker under the *same* recipe id, so the dialog and the canvas share one cache entry.

signal recipe_saved(recipe: TextureRecipe, is_new: bool)

var _recipe: TextureRecipe
var _is_new := false
var _library: TextureLibrary
var _baker: TextureBaker
var _node_uis: Dictionary[int, TextureNodeUI] = {}

var _name_edit := LineEdit.new()
var _marker_btn := ColorPickerButton.new()
var _tiling_spin := SpinBox.new()
var _warning := Label.new()
var _save_btn := Button.new()
var _preview := TextureRect.new()
var _graph_edit := GraphEdit.new()


func _ready() -> void:
	wrap_controls = false
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	var fields := HBoxContainer.new()
	_name_edit.placeholder_text = "Name"
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.text_changed.connect(func(_t: String) -> void: _validate())
	fields.add_child(_name_edit)
	_marker_btn.edit_alpha = true
	_marker_btn.custom_minimum_size = Vector2(32, 0)
	_marker_btn.color_changed.connect(func(_c: Color) -> void: _on_fields_changed())
	fields.add_child(_marker_btn)
	_tiling_spin.min_value = 1
	_tiling_spin.max_value = 512
	_tiling_spin.value_changed.connect(func(_v: float) -> void: _on_fields_changed())
	fields.add_child(_tiling_spin)
	_preview.custom_minimum_size = Vector2(48, 48)
	_preview.stretch_mode = TextureRect.STRETCH_SCALE
	fields.add_child(_preview)
	root.add_child(fields)

	_warning.add_theme_color_override(&"font_color", Color(1.0, 0.4, 0.4))
	root.add_child(_warning)

	var palette := HBoxContainer.new()
	for type_id in TextureNodeTypes.ids():
		var def := TextureNodeTypes.get_def(type_id)
		var btn := Button.new()
		btn.text = "+ " + def.label
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(_on_add_node.bind(type_id))
		palette.add_child(btn)
	root.add_child(palette)

	_graph_edit.custom_minimum_size = Vector2(0, 360)
	_graph_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_graph_edit.connection_request.connect(_on_connection_request)
	_graph_edit.disconnection_request.connect(_on_disconnection_request)
	_graph_edit.delete_nodes_request.connect(_on_delete_nodes_request)
	root.add_child(_graph_edit)

	var buttons := HBoxContainer.new()
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.focus_mode = Control.FOCUS_NONE
	cancel_btn.pressed.connect(hide)
	buttons.add_child(cancel_btn)
	_save_btn.text = "Save"
	_save_btn.focus_mode = Control.FOCUS_NONE
	_save_btn.pressed.connect(_on_save)
	buttons.add_child(_save_btn)
	root.add_child(buttons)


## Opens the dialog on a clone of `recipe`. `baker` may be null (skips live preview — used by
## tests so they never touch real shader compilation; see TextureBaker's own test for why).
func edit(recipe: TextureRecipe, library: TextureLibrary, baker: TextureBaker, is_new: bool) -> void:
	_recipe = TextureRecipe.from_json(recipe.to_json())
	_is_new = is_new
	_library = library
	_baker = baker
	_name_edit.text = _recipe.name
	_marker_btn.color = _recipe.marker_color
	_tiling_spin.value = _recipe.tiling
	_rebuild_graph_edit()
	_validate()
	_refresh_preview()
	popup_centered(Vector2(900, 640))


## Test seam: the working clone being edited (null before the first `edit()` call).
func working_recipe() -> TextureRecipe:
	return _recipe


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
	_recipe.graph.add_node(type_id, {}, _graph_edit.scroll_offset + Vector2(40, 40))
	_rebuild_graph_edit()
	_refresh_preview()


func _on_param_changed(node_id: int, param_name: StringName, value: Variant) -> void:
	var n := _recipe.graph.get_node(node_id)
	if n != null:
		n.params[param_name] = value
	_refresh_preview()


func _on_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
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
	_refresh_preview()


func _on_disconnection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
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
	_refresh_preview()


func _on_delete_nodes_request(nodes: Array) -> void:
	for n in nodes:
		_recipe.graph.remove_node(_parse_id(String(n)))
	_rebuild_graph_edit()
	_refresh_preview()


static func _parse_id(node_name: String) -> int:
	return int(node_name.substr(1))


func _on_fields_changed() -> void:
	_validate()
	_refresh_preview()


func _validate() -> bool:
	var name_ok := not _name_edit.text.strip_edges().is_empty()
	var ignore_id := -1 if _is_new else _recipe.id
	var marker_ok := _library == null or _library.is_marker_available(_marker_btn.color, ignore_id)
	_warning.text = "" if marker_ok else "Marker color too close to an existing recipe."
	_save_btn.disabled = not (name_ok and marker_ok)
	return name_ok and marker_ok


func _refresh_preview() -> void:
	if _baker == null or _recipe == null:
		return
	_recipe.tiling = _tiling_spin.value
	_baker.invalidate(_recipe.id)
	if not _baker.baked.is_connected(_on_baked):
		_baker.baked.connect(_on_baked)
	_preview.texture = _baker.get_texture(_recipe)


func _on_baked(recipe_id: int) -> void:
	if _baker != null and _recipe != null and recipe_id == _recipe.id:
		_preview.texture = _baker.get_texture(_recipe)


func _on_save() -> void:
	if not _validate():
		return
	_recipe.name = _name_edit.text.strip_edges()
	_recipe.marker_color = _marker_btn.color
	_recipe.tiling = _tiling_spin.value
	recipe_saved.emit(_recipe, _is_new)
	hide()
