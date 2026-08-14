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
signal layout_changed(recipe_id: int)

var _recipe: TextureRecipe
var _library: TextureLibrary
var _baker: TextureBaker
var _node_uis: Dictionary[int, TextureNodeUI] = {}
var _reverting_marker := false
var _needs_center := false  # recenter the graph view on its nodes once it has a real size (see _process)

const _PREVIEW_DEBOUNCE_SEC := 0.15

var _preview_debounce_timer := Timer.new()

var _content := VBoxContainer.new()
var _empty_label := Label.new()
var _name_edit := LineEdit.new()
var _marker_btn := ColorPickerButton.new()
var _tiling_spin := SpinBox.new()
var _warning := Label.new()
var _preview := TextureRect.new()
var _graph_edit := GraphEdit.new()
var _search_popup := NodeSearchPopup.new()
var _node_context_menu := PopupMenu.new()
var _pending: Dictionary = {}
var _context_node_id: int = -1

enum _NodeMenuItem { DELETE, DUPLICATE, BREAK_ALL_LINKS }


## New nodes spawn here (graph-space) — kept clear of GraphEdit's built-in top-left zoom toolbar so
## a freshly added node never lands underneath it. Each subsequent add cascades down-right.
const _SPAWN_ORIGIN := Vector2(60, 140)
const _SPAWN_CASCADE := Vector2(26, 26)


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
	_content.add_theme_constant_override(&"separation", 4)
	_content.visible = false
	add_child(_content)

	# Header, warning, and palette hug the top (SHRINK_BEGIN) so they keep their natural height; only
	# the GraphEdit canvas grows to fill the rest — no stretched, half-empty header bar.
	_content.add_child(_build_header())

	_warning.add_theme_color_override(&"font_color", Color(1.0, 0.4, 0.4))
	_warning.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_warning.visible = false  # hidden when empty so it doesn't reserve a blank row above the palette
	_content.add_child(_warning)

	_content.add_child(_build_palette())

	_graph_edit.custom_minimum_size = Vector2(0, 320)
	_graph_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_graph_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_graph_edit.minimap_enabled = false
	_graph_edit.connection_request.connect(_on_connection_request)
	_graph_edit.disconnection_request.connect(_on_disconnection_request)
	_graph_edit.delete_nodes_request.connect(_on_delete_nodes_request)
	_graph_edit.end_node_move.connect(_on_end_node_move)
	# UE-Blueprint-style gestures: Alt+click a pin (break its links), drag a pin to empty canvas
	# (spawn a filtered node-search popup, auto-wired), right-click empty canvas/a node (search
	# popup / node context menu) — see CLAUDE.md-adjacent plan, all four routed through this editor
	# rather than TextureNodeUI, so the GraphNode subclass never overrides _gui_input.
	_graph_edit.connection_drag_started.connect(_on_connection_drag_started)
	_graph_edit.connection_to_empty.connect(_on_connection_to_empty)
	_graph_edit.connection_from_empty.connect(_on_connection_from_empty)
	_graph_edit.popup_request.connect(_on_graph_popup_request)
	_content.add_child(_graph_edit)

	_search_popup.type_selected.connect(_on_search_type_selected)
	add_child(_search_popup)

	_node_context_menu.add_item("Delete", _NodeMenuItem.DELETE)
	_node_context_menu.add_item("Duplicate", _NodeMenuItem.DUPLICATE)
	_node_context_menu.add_item("Break All Links", _NodeMenuItem.BREAK_ALL_LINKS)
	_node_context_menu.id_pressed.connect(_on_node_context_item_pressed)
	add_child(_node_context_menu)

	# Debounces preview re-bakes: an HSlider param widget fires value_changed continuously while
	# dragging, and every change would otherwise re-queue a whole-graph bake plus one per node.
	_preview_debounce_timer.wait_time = _PREVIEW_DEBOUNCE_SEC
	_preview_debounce_timer.one_shot = true
	_preview_debounce_timer.timeout.connect(_flush_preview_refresh)
	add_child(_preview_debounce_timer)


## A fixed-height bar (in a panel, so it reads as a distinct toolbar): name, marker swatch, tiling,
## and a live preview thumbnail of the baked pattern.
func _build_header() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	# Slim vertical margins so the bar is exactly tall enough for its fields, not the theme's roomier
	# panel padding.
	var sb := StyleBoxFlat.new()
	sb.bg_color = ThemeProvider.COLOR_PANEL_BG
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 3.0
	sb.content_margin_bottom = 3.0
	panel.add_theme_stylebox_override(&"panel", sb)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override(&"separation", 8)
	panel.add_child(hb)

	hb.add_child(_field_label("Name"))
	_name_edit.placeholder_text = "Name"
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_name_edit.text_changed.connect(TextFilters.dash_to_underscore.bind(_name_edit))
	_name_edit.text_changed.connect(_on_name_changed)
	hb.add_child(_name_edit)

	hb.add_child(_field_label("Marker"))
	ColorPickerExtras.setup(_marker_btn.get_picker())
	_marker_btn.custom_minimum_size = Vector2(40, 28)
	_marker_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_marker_btn.color_changed.connect(_on_marker_color_changed)
	hb.add_child(_marker_btn)

	hb.add_child(_field_label("Tiling"))
	_tiling_spin.min_value = 1
	_tiling_spin.max_value = 512
	_tiling_spin.custom_minimum_size = Vector2(80, 0)
	_tiling_spin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tiling_spin.value_changed.connect(_on_tiling_changed)
	hb.add_child(_tiling_spin)

	return panel


## The live preview thumbnail of the baked pattern — deliberately *not* parented under the header:
## EditorShell mounts it at the bottom of the Textures workspace's recipe dock instead (see
## `_build_textures_view`), since a toolbar row and a result swatch don't belong in the same bar.
## `expand_mode = EXPAND_IGNORE_SIZE` is the key line — TextureRect's default (EXPAND_KEEP_SIZE)
## forces the control to the *baked texture's pixel size*, ignoring custom_minimum_size entirely;
## without this, the thumbnail (and whatever row/panel hosts it) blows up to the bake resolution.
func get_preview_control() -> Control:
	_preview.custom_minimum_size = Vector2(120, 120)
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return _preview


## The node-type palette as a wrapping row (HFlowContainer) so all the "+ Type" buttons stay visible
## and reachable instead of clipping off the right edge on a narrow editor.
func _build_palette() -> Control:
	var wrap := HFlowContainer.new()
	wrap.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var lbl := _field_label("Add node:")
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	wrap.add_child(lbl)
	for type_id in TextureNodeTypes.ids():
		var def := TextureNodeTypes.get_def(type_id)
		var btn := Button.new()
		btn.text = "+ " + def.label
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(_on_add_node.bind(type_id))
		wrap.add_child(btn)
	return wrap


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
	ColorPickerExtras.resync(_marker_btn.get_picker())
	_tiling_spin.value = _recipe.tiling
	_set_warning("")
	_rebuild_graph_edit()
	_refresh_preview()
	_empty_label.visible = false
	_content.visible = true
	_needs_center = true  # frame the nodes centred once the GraphEdit has a real size (see _process)
	set_process(true)


## Returns to the empty state (called when the recipe being edited is deleted out from under it).
func clear() -> void:
	_recipe = null
	_library = null
	_baker = null
	_content.visible = false
	_empty_label.visible = true
	_needs_center = false
	set_process(false)


## Pans the GraphEdit so its nodes sit centred in the viewport (rather than jammed into the top-left
## corner under the built-in zoom toolbar). Deferred via _process because right after load_recipe the
## GraphEdit and its GraphNodes have no laid-out size yet.
func _process(_delta: float) -> void:
	if not _needs_center:
		set_process(false)
		return
	if _graph_edit.size.x <= 0.0 or _node_uis.is_empty():
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for ui in _node_uis.values():
		lo = lo.min(ui.position_offset)
		hi = hi.max(ui.position_offset + ui.size)
	var center := (lo + hi) * 0.5
	_graph_edit.scroll_offset = center * _graph_edit.zoom - _graph_edit.size * 0.5
	_needs_center = false
	set_process(false)


func _set_warning(text: String) -> void:
	_warning.text = text
	_warning.visible = text != ""


func _rebuild_graph_edit() -> void:
	# Remove old node UIs *synchronously* (remove_child, not just queue_free). Each TextureNodeUI is
	# named "n<id>" and graph ids restart per recipe, so a deferred free would leave the previous
	# recipe's "n1".. still in the tree when the new recipe's "n1".. are added — a name collision that
	# silently renames the new node, so connect_node("n1", ..) wires to the *dying* old node and the
	# connection vanishes on the next frame. Removing children (and clearing the old connections) up
	# front frees those names now, so a recipe switch rebuilds cleanly.
	_graph_edit.clear_connections()
	for c in _graph_edit.get_children():
		if c is TextureNodeUI:  # GraphEdit also owns its own furniture (e.g. _connection_layer) — leave it
			_graph_edit.remove_child(c)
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
			# GraphEdit connect_node takes per-side *port* indices, not slot/row indices: the output
			# lives on its own slot but is output port 0, and the first input is input port 0 (even
			# though it sits on row 1, below the output row). So input port index == input_idx.
			_graph_edit.connect_node("n%d" % src_id, 0, "n%d" % id, input_idx)
	if _baker != null and _recipe != null:
		_baker.invalidate_all_nodes(_recipe.id)
	_refresh_node_previews()


static func _input_index(def: TextureNodeTypes.NodeTypeDef, port_name: StringName) -> int:
	for i in def.inputs.size():
		if def.inputs[i].name == port_name:
			return i
	return -1


func _on_add_node(type_id: StringName) -> void:
	if _recipe == null:
		return
	var cascade := _SPAWN_CASCADE * _recipe.graph.nodes.size()
	_recipe.graph.add_node(type_id, {}, _graph_edit.scroll_offset + _SPAWN_ORIGIN + cascade)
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
	var input_idx := to_port  # connection_request reports a per-side port index; input port i == input_idx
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
	var input_idx := to_port  # per-side port index; input port i == input_idx (see _on_connection_request)
	if def == null or input_idx < 0 or input_idx >= def.inputs.size():
		return
	_recipe.graph.disconnect_input(to_id, def.inputs[input_idx].name)
	_graph_edit.disconnect_node(from_node, from_port, to_node, to_port)
	_emit_changed()


## GraphEdit fires this at mouse-down on any pin, before a drag even starts moving — Alt+click a
## pin breaks its link(s) instantly. The Input-key check stays out of `_break_link_at_pin` so the
## mutation itself is testable without faking OS key state.
func _on_connection_drag_started(from_node: StringName, from_port: int, is_output: bool) -> void:
	if Input.is_key_pressed(KEY_ALT):
		_break_link_at_pin(from_node, from_port, is_output)


## `port` is an output-side index (always 0, single output) when `is_output`, else the input-side
## port index (== the input's row-within-inputs, per `_on_connection_request`'s convention).
func _break_link_at_pin(node_name: StringName, port: int, is_output: bool) -> void:
	if _recipe == null:
		return
	var id := _parse_id(node_name)
	if is_output:
		_recipe.graph.disconnect_output(id)
	else:
		var target := _recipe.graph.get_node(id)
		var def := TextureNodeTypes.get_def(target.type) if target != null else null
		if def != null and port >= 0 and port < def.inputs.size():
			_recipe.graph.disconnect_input(id, def.inputs[port].name)
	_rebuild_graph_edit()
	_emit_changed()


## Dragged FROM an output pin and released on empty canvas: the new node needs a matching INPUT,
## wired from_node.out -> new_node.<matching input>.
func _on_connection_to_empty(from_node: StringName, from_port: int, release_position: Vector2) -> void:
	if _recipe == null:
		return
	var src_id := _parse_id(from_node)
	var src := _recipe.graph.get_node(src_id)
	if src == null:
		return
	var src_def := TextureNodeTypes.get_def(src.type)
	if src_def == null:
		return
	var out_type := src_def.output_type
	_pending = {"mode": "to_empty", "pos": _graph_edit.scroll_offset + release_position,
		"source_id": src_id, "filter_type": out_type}
	_search_popup.open_filtered(get_global_mouse_position(), func(type_id: StringName) -> bool:
		return _first_input_of_type(TextureNodeTypes.get_def(type_id), out_type) != &"")


## Dragged FROM an input pin and released on empty canvas: the new node needs a matching OUTPUT,
## wired new_node.out -> to_node.<that input>.
func _on_connection_from_empty(to_node: StringName, to_port: int, release_position: Vector2) -> void:
	if _recipe == null:
		return
	var to_id := _parse_id(to_node)
	var target := _recipe.graph.get_node(to_id)
	if target == null:
		return
	var def := TextureNodeTypes.get_def(target.type)
	if def == null or to_port < 0 or to_port >= def.inputs.size():
		return
	var port_def := def.inputs[to_port]
	_pending = {"mode": "from_empty", "pos": _graph_edit.scroll_offset + release_position,
		"target_id": to_id, "target_port": port_def.name}
	_search_popup.open_filtered(get_global_mouse_position(), func(type_id: StringName) -> bool:
		var d := TextureNodeTypes.get_def(type_id)
		return d != null and d.output_type == port_def.port_type)


## Right-click anywhere in the graph: on a node opens its context menu, on empty canvas opens the
## unfiltered "Add Node" search popup. Hit-tests each TextureNodeUI's live rendered rect rather than
## re-deriving GraphEdit's zoom/pan math — both it and `at_position` are already GraphEdit-local.
func _on_graph_popup_request(at_position: Vector2) -> void:
	if _recipe == null:
		return
	for ui in _node_uis.values():
		if Rect2(ui.position, ui.size).has_point(at_position):
			_open_node_context_menu(ui.node_id, get_global_mouse_position())
			return
	_pending = {"mode": "", "pos": _graph_edit.scroll_offset + at_position}
	_search_popup.open_filtered(get_global_mouse_position(), Callable())


func _open_node_context_menu(node_id: int, at: Vector2) -> void:
	_context_node_id = node_id
	_node_context_menu.popup(Rect2i(Vector2i(at), _node_context_menu.size))


func _on_node_context_item_pressed(id: int) -> void:
	if _recipe == null or _context_node_id == -1:
		return
	match id:
		_NodeMenuItem.DELETE:
			_on_delete_nodes_request(["n%d" % _context_node_id])
		_NodeMenuItem.DUPLICATE:
			var entry := _recipe.graph.get_node(_context_node_id)
			if entry != null:
				_recipe.graph.add_node(entry.type, entry.params, entry.position + _SPAWN_CASCADE)
				_rebuild_graph_edit()
				_emit_changed()
		_NodeMenuItem.BREAK_ALL_LINKS:
			var n := _recipe.graph.get_node(_context_node_id)
			if n != null:
				n.inputs.clear()
			_recipe.graph.disconnect_output(_context_node_id)
			_rebuild_graph_edit()
			_emit_changed()
	_context_node_id = -1


## Confirms a node-search popup pick from either drag-to-empty gesture or the plain "Add Node"
## popup (`_pending.mode == ""`, no auto-wire).
func _on_search_type_selected(type_id: StringName) -> void:
	if _recipe == null:
		return
	var new_id := _recipe.graph.add_node(type_id, {}, _pending.get("pos", Vector2.ZERO))
	match _pending.get("mode", ""):
		"to_empty":
			var def := TextureNodeTypes.get_def(type_id)
			var port_name := _first_input_of_type(def, _pending["filter_type"])
			if port_name != &"":
				_recipe.graph.connect_input(new_id, port_name, _pending["source_id"])
		"from_empty":
			_recipe.graph.connect_input(_pending["target_id"], _pending["target_port"], new_id)
	_rebuild_graph_edit()
	_emit_changed()


static func _first_input_of_type(def: TextureNodeTypes.NodeTypeDef, port_type: int) -> StringName:
	if def == null:
		return &""
	for pd in def.inputs:
		if pd.port_type == port_type:
			return pd.name
	return &""


func _on_delete_nodes_request(nodes: Array) -> void:
	if _recipe == null:
		return
	for n in nodes:
		_recipe.graph.remove_node(_parse_id(String(n)))
	_rebuild_graph_edit()
	_emit_changed()


## GraphEdit's drag-finished signal — write the dragged GraphNodes' on-screen positions back into
## their NodeEntry so a recipe reopen lays nodes out where the user left them. A pure layout change
## affects nothing pixel-visible, so this emits `layout_changed` (autosave only) rather than
## `changed` (which would also re-bake/refresh the docks/repaint the canvas for nothing).
func _on_end_node_move() -> void:
	if _recipe == null:
		return
	for id in _node_uis:
		var entry := _recipe.graph.get_node(id)
		if entry != null:
			entry.position = _node_uis[id].position_offset
	layout_changed.emit(_recipe.id)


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
		_set_warning("Marker color too close to an existing recipe.")
		_reverting_marker = true
		_marker_btn.color = _recipe.marker_color
		ColorPickerExtras.resync(_marker_btn.get_picker())
		_reverting_marker = false
		return
	_set_warning("")
	_recipe.marker_color = c
	_emit_changed()


func _on_tiling_changed(v: float) -> void:
	if _recipe == null:
		return
	_recipe.tiling = v
	_emit_changed()


func _emit_changed() -> void:
	_preview_debounce_timer.start()
	changed.emit(_recipe.id)


func _flush_preview_refresh() -> void:
	_refresh_preview()
	_refresh_node_previews()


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


## Requests (and applies, once ready) a fresh per-node preview thumbnail for every live node UI —
## same lazily-queued/cached shape as the whole-graph preview above, just fanned out per node.
func _refresh_node_previews() -> void:
	if _baker == null or _recipe == null:
		return
	if not _baker.node_baked.is_connected(_on_node_baked):
		_baker.node_baked.connect(_on_node_baked)
	for id in _node_uis:
		var tex := _baker.get_node_texture(_recipe, id)
		if tex != null:
			_node_uis[id].set_preview(tex)


func _on_node_baked(recipe_id: int, node_id: int) -> void:
	if _baker == null or _recipe == null or recipe_id != _recipe.id:
		return
	var ui: TextureNodeUI = _node_uis.get(node_id)
	if ui != null:
		ui.set_preview(_baker.get_node_texture(_recipe, node_id))
