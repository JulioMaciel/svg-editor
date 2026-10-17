class_name LayersLineMenu
extends RefCounted
## The Layers panel's Line-row context menu: Delete, Close Path and the "Move to Layer" submenu. An extension of the
## panel, not a stand-alone unit: it reads the panel's document and Line selection and answers every pick by emitting
## the panel's own `line_*` / `lines_*` signals. .claude/docs/LAYERS_PANEL.md

enum Id { DELETE, CLOSE_PATH, MOVE_TO_LAYER }

var popup: PopupMenu
var move_menu: PopupMenu

var _panel: LayersPanel


func _init(panel: LayersPanel) -> void:
	_panel = panel
	popup = PopupMenu.new()
	popup.id_pressed.connect(on_action)
	panel.add_child(popup)
	move_menu = PopupMenu.new()
	move_menu.id_pressed.connect(on_move_action)
	popup.add_child(move_menu)


## Builds the menu for the Line `line_id` the panel just made the selection around and shows it at `screen_pos`.
func open(line_id: int, screen_pos: Vector2) -> void:
	var sources: Dictionary[int, bool] = {}
	for k in _panel._selected_line_keys:
		sources[int((_panel._selected_line_keys[k] as Dictionary)["layer_id"])] = true
	popup.clear()
	popup.add_item("Delete", Id.DELETE)
	if _panel._selected_line_keys.size() == 1:
		popup.add_item("Close Path", Id.CLOSE_PATH)
		popup.set_item_disabled(popup.get_item_index(Id.CLOSE_PATH), not TopologyOps.close_line_candidate(_panel._doc, line_id))
	var disabled: Dictionary[int, bool] = sources if sources.size() == 1 else {}
	LayerMenu.populate(move_menu, _panel._doc, disabled)
	popup.add_submenu_node_item("Move to Layer", move_menu, Id.MOVE_TO_LAYER)
	popup.position = Vector2i(screen_pos)
	popup.popup()


## Every Line the open Line menu acts on: the multi-select, which a right-click has just collapsed to
## the clicked row unless that row was part of it. Never "the first key" alone -- that used to send a
## multi-select's Delete/Move to whichever Line the dict listed first, not the one right-clicked.
func ctx_line_ids() -> Array[int]:
	var ids: Array[int] = []
	for k in _panel._selected_line_keys:
		ids.append(int((_panel._selected_line_keys[k] as Dictionary)["line_id"]))
	return ids


func on_action(id: int) -> void:
	var ids := ctx_line_ids()
	if ids.is_empty():
		return
	match id:
		Id.DELETE:
			if ids.size() == 1:
				_panel.line_delete_requested.emit(ids[0])
			else:
				_panel.clear_selection()
				_panel.lines_delete_requested.emit(ids)
		Id.CLOSE_PATH:
			_panel.line_close_requested.emit(ids[0])


## A destination was picked from the Line row's own "Move to Layer" submenu (`id` IS the layer id, or
## `LayerTargets.NEW_LAYER`, see LayerMenu.populate) -- the LayersShapeMenu.on_move_action twin. Lines already on
## the target are dropped here, so the shell's batch is never a no-op.
func on_move_action(id: int) -> void:
	var ids := ctx_line_ids()
	var batch := ids.size() > 1
	var moving: Array[int] = []
	for line_id in ids:
		var l := _panel._doc.lines.get_line(line_id)
		if l != null and l.layer != id:
			moving.append(line_id)
	_panel.clear_selection()
	if moving.is_empty():
		return
	if batch:
		_panel.lines_move_to_layer_requested.emit(moving, id)
	else:
		_panel.line_move_to_layer_requested.emit(moving[0], id)
