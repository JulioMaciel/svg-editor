class_name LayersLayerMenu
extends RefCounted
## The Layers panel's layer-row context menu: the single-layer menu, the multi-select menu, the "Move" cascade
## (`LayerMoveMenu`) and the sub-layer "Z-index" submenu. An extension of the panel, not a stand-alone unit: it reads
## the panel's document and layer order and answers every pick by emitting the panel's own `layer_*` / `layers_*`
## signals. .claude/docs/LAYERS_PANEL.md

enum Id { SELECT_ALL, DUPLICATE, COPY, MERGE_DOWN, MOVE_SELECTION, ADD_SUBLAYER, MOVE_TO_PARENT, OPACITY, COLOR_TAG, CLEAR_TAG,
	SIDE_H_LEFT, SIDE_H_CENTER, SIDE_H_RIGHT, SIDE_V_TOP, SIDE_V_CENTER, SIDE_V_BOTTOM, SIDE_R_INNER, SIDE_R_OUTER, FORCE_CHILDREN_NAMES, DELETE,
	MAKE_COMPONENT, REMOVE_COMPONENT, ADD_INSTANCE, SWAP_HORIZONTAL, ALLOW_OVERRIDES, LOCK_COLORS, DETACH_INSTANCE,
	ADD_LAYER_OUTLINE, LAYER_OUTLINE_SETTINGS, PASTE_OUTLINE_STYLE, Z_INDEX }  # Add and Paste are the multi-layer menu's batch items, Settings the single menu's one entry, Z_INDEX the sub-layer-only submenu's parent item

var popup: PopupMenu
## The row the open menu was raised on.
var ctx_row: LayerRow
## What the open layer menu acts on: `ctx_row`'s layer, then the rest of its multi-select (`_layer_batch`).
## 2+ = the multi-select menu.
var ctx_layer_ids: Array[int] = []
var ctx_pos: Vector2
## The "Move" cascade hanging off `popup` (layer rows): "To Root", then the layer tree with a submenu per layer that
## has sub-layers (`LayerMoveMenu`), item id = layer id. Rebuilt -- nested submenus included -- on every open;
## `LayerMoveMenu.populate` wires `id_pressed` on every level.
var move_menu: PopupMenu
## The "Z-index" submenu hanging off `popup` (sub-layer rows only): one radio item per sibling position, top first,
## item id = the z-index itself. Rebuilt on every open (`_add_z_submenu`).
var z_menu: PopupMenu

var _panel: LayersPanel


func _init(panel: LayersPanel) -> void:
	_panel = panel
	popup = PopupMenu.new()
	popup.id_pressed.connect(on_action)
	panel.add_child(popup)
	move_menu = PopupMenu.new()
	popup.add_child(move_menu)
	z_menu = PopupMenu.new()
	z_menu.id_pressed.connect(on_z_action)
	popup.add_child(z_menu)


## Right-click on a row: builds the layer actions menu at `screen_pos`. Merge Down is disabled when
## `row` is already the bottom-most layer (nothing below to merge into); Clear Tag is disabled when
## the layer has no color tag set. "Add Sub-layer" only shows for a TOP-LEVEL row (one level of
## nesting only, see LayerData.parent_id) -- a sub-layer row omits it outright rather than showing it
## disabled. "Delete Layer" replaced the row's old hover-only trash glyph (2026-08-07, see LayerRow
## ._show_trash) -- disabled if deleting would leave the document with zero layers (a sub-layer only
## ever removes itself; a top-level layer's delete cascades into its own sub-layers too, see
## TopologyDelete.delete_layer, so the count it must clear is 1 + however many children it has).
func open(row: LayerRow, screen_pos: Vector2) -> void:
	ctx_row = row
	ctx_pos = screen_pos
	ctx_layer_ids = _panel._vis.layer_batch(row.layer_id)
	if ctx_layer_ids.size() > 1:
		_open_multi(screen_pos)
		return
	popup.clear()
	popup.add_item("Select All on Layer", Id.SELECT_ALL)
	popup.add_item("Duplicate Layer", Id.DUPLICATE)
	popup.add_item("Copy Layer", Id.COPY)
	popup.add_item("Merge Down", Id.MERGE_DOWN)
	var bottom_most := not _panel._ui_order.is_empty() and row.layer_id == _panel._ui_order[_panel._ui_order.size() - 1]
	popup.set_item_disabled(popup.get_item_index(Id.MERGE_DOWN), bottom_most)
	popup.add_item("Move Selection Here", Id.MOVE_SELECTION)
	if not _panel._doc.layers.is_sub_layer(row.layer_id):
		popup.add_item("Add Sub-layer", Id.ADD_SUBLAYER)
	_add_move_submenu()
	if _panel._doc.layers.is_sub_layer(row.layer_id):
		_add_z_submenu(row.layer_id)
	var l := _panel._doc.layers.get_layer(row.layer_id)
	# Layer Outline (.claude/docs/LAYER_OUTLINES.md) -- ONE entry, the settings panel (the toolbar's Layer
	# Outline button and the row's badge open the same one): adding, updating, copying, pasting and removing
	# the outline all live there. Never on an instance layer: its faces are rewritten from the master every tick.
	if l != null and l.instance_root == -1 and not _panel._doc.is_svg():
		popup.add_item("Layer Outline…", Id.LAYER_OUTLINE_SETTINGS)
	if l != null and l.instance_of != -1:
		popup.add_separator()
		popup.add_item("Swap Horizontally", Id.SWAP_HORIZONTAL)
		if l.instance_unlocked:
			popup.add_item("Lock Colors", Id.LOCK_COLORS)
		else:
			popup.add_item("Allow Color Overrides", Id.ALLOW_OVERRIDES)
		popup.add_item("Detach from Component", Id.DETACH_INSTANCE)
	elif l != null and l.component_master:
		popup.add_separator()
		popup.add_item("Add Instance", Id.ADD_INSTANCE)
		popup.add_item("Remove Component", Id.REMOVE_COMPONENT)
		popup.set_item_disabled(popup.get_item_index(Id.REMOVE_COMPONENT),
			not ComponentOps.find_instances(_panel._doc, row.layer_id).is_empty())
	elif ComponentOps.can_become_component(_panel._doc, row.layer_id):
		popup.add_separator()
		popup.add_item("Make Component", Id.MAKE_COMPONENT)
	popup.add_separator()
	popup.add_item("Opacity…", Id.OPACITY)
	popup.add_item("Color Tag…", Id.COLOR_TAG)
	popup.add_item("Clear Tag", Id.CLEAR_TAG)
	popup.set_item_disabled(popup.get_item_index(Id.CLEAR_TAG), row._color_tag.a <= 0.0)
	popup.add_radio_check_item("Left", Id.SIDE_H_LEFT)
	popup.set_item_checked(popup.get_item_index(Id.SIDE_H_LEFT), row._side_h == "left")
	popup.add_radio_check_item("Center", Id.SIDE_H_CENTER)
	popup.set_item_checked(popup.get_item_index(Id.SIDE_H_CENTER), row._side_h == "center")
	popup.add_radio_check_item("Right", Id.SIDE_H_RIGHT)
	popup.set_item_checked(popup.get_item_index(Id.SIDE_H_RIGHT), row._side_h == "right")
	popup.add_separator()
	popup.add_radio_check_item("Top", Id.SIDE_V_TOP)
	popup.set_item_checked(popup.get_item_index(Id.SIDE_V_TOP), row._side_v == "top")
	popup.add_radio_check_item("Center", Id.SIDE_V_CENTER)
	popup.set_item_checked(popup.get_item_index(Id.SIDE_V_CENTER), row._side_v == "center")
	popup.add_radio_check_item("Bottom", Id.SIDE_V_BOTTOM)
	popup.set_item_checked(popup.get_item_index(Id.SIDE_V_BOTTOM), row._side_v == "bottom")
	popup.add_separator()
	popup.add_radio_check_item("Inner", Id.SIDE_R_INNER)
	popup.set_item_checked(popup.get_item_index(Id.SIDE_R_INNER), row._side_r == "inner")
	popup.add_radio_check_item("Outer", Id.SIDE_R_OUTER)
	popup.set_item_checked(popup.get_item_index(Id.SIDE_R_OUTER), row._side_r == "outer")
	popup.add_separator()
	popup.add_check_item("Auto-name Children", Id.FORCE_CHILDREN_NAMES)
	popup.set_item_checked(popup.get_item_index(Id.FORCE_CHILDREN_NAMES), l != null and l.force_children_names)
	popup.add_separator()
	popup.add_item("Delete Layer", Id.DELETE)
	var remove_count := 1 + _panel._doc.layers.children_of(row.layer_id).size()
	popup.set_item_disabled(popup.get_item_index(Id.DELETE), _panel._doc.layers.count() <= remove_count)
	popup.position = Vector2i(screen_pos)
	popup.popup()


## Appends the "Move" cascade (`LayerMoveMenu`) to the already-cleared `popup`, for `ctx_layer_ids` --
## the right-clicked layer, or its whole multi-select: "To Root", then every layer outside the
## selection as the tree itself (a layer with sub-layers opens a submenu of them ending in "Inside
## <layer>"; one without is a plain item). Each entry is enabled by `LayerStore.can_set_parent`, the
## rule the move itself refuses by, so a one-level-nesting no-go (a layer with sub-layers of its own, a
## sub-layer as destination) and an already-there entry are simply grayed. The parent item is disabled
## when nothing anywhere would move -- shown-but-disabled rather than omitted, so the action stays
## discoverable.
func _add_move_submenu() -> void:
	var entries := LayerMoveMenu.plan(_panel._doc, ctx_layer_ids)
	LayerMoveMenu.populate(move_menu, entries, on_move_action)
	popup.add_submenu_node_item("Move", move_menu, Id.MOVE_TO_PARENT)
	popup.set_item_disabled(popup.get_item_index(Id.MOVE_TO_PARENT), not LayerMoveMenu.any_enabled(entries))


## Appends the sub-layer-only "Z-index" submenu to the already-cleared `popup`: one radio item per position
## in the WHOLE layer stack, top first (the panel's own order), the current one checked; an item's tooltip names
## the layer that holds that position now. Always enabled -- a sub-layer ranks against every layer, not just its
## siblings. Single-row only: a multi-select has no one position to give every layer.
func _add_z_submenu(layer_id: int) -> void:
	var order := _panel._doc.layers.order()  # bottom -> top, so position z holds order[z - 1]
	var count := order.size()
	var current: int = _panel._doc.layers.stack_z(layer_id)
	z_menu.clear()
	for z in range(count, 0, -1):
		var label := str(z)
		if z == count:
			label += " (top)"
		elif z == 1:
			label += " (bottom)"
		z_menu.add_radio_check_item(label, z)
		var index := z_menu.item_count - 1
		z_menu.set_item_checked(index, z == current)
		var holder := _panel._doc.layers.get_layer(order[z - 1])
		if holder != null:
			z_menu.set_item_tooltip(index, "Now: " + holder.name)
	popup.add_submenu_node_item("Z-index", z_menu, Id.Z_INDEX)


## A z-index was picked in the "Z-index" submenu (`z` IS the index). Re-checked by the rule the shell moves
## by, so a stale pick or the already-checked one emits nothing and never pushes a dead undo step.
func on_z_action(z: int) -> void:
	if ctx_layer_ids.size() != 1:
		return
	var lid := ctx_layer_ids[0]
	if _panel._doc.layers.can_set_stack_z(lid, z):
		_panel.layer_z_requested.emit(lid, z)


## Right-click on a layer row inside a 2+ multi-select: only the actions that mean the same thing for
## every selected layer (see .claude/docs/LAYERS_PANEL.md "Multi-select context menus"). Same item
## ids as the single-row menu; `_on_multi_action` routes them.
func _open_multi(screen_pos: Vector2) -> void:
	popup.clear()
	popup.add_item("Select All on Layer", Id.SELECT_ALL)
	popup.add_item("Duplicate Layer", Id.DUPLICATE)
	_add_move_submenu()
	if not multi_targets(Id.ADD_LAYER_OUTLINE).is_empty():
		popup.add_item("Add Layer Outline", Id.ADD_LAYER_OUTLINE)
	if _panel.has_outline_style_clipboard and not multi_targets(Id.PASTE_OUTLINE_STYLE).is_empty():
		popup.add_item("Paste Outline Style", Id.PASTE_OUTLINE_STYLE)
	popup.add_separator()
	popup.add_item("Opacity…", Id.OPACITY)
	popup.add_item("Color Tag…", Id.COLOR_TAG)
	popup.add_item("Clear Tag", Id.CLEAR_TAG)
	popup.set_item_disabled(popup.get_item_index(Id.CLEAR_TAG), multi_targets(Id.CLEAR_TAG).is_empty())
	popup.add_separator()
	popup.add_item("Delete Layer", Id.DELETE)
	var remove_count := 0
	for lid in multi_targets(Id.DELETE):
		remove_count += 1 + _panel._doc.layers.children_of(lid).size()
	popup.set_item_disabled(popup.get_item_index(Id.DELETE), _panel._doc.layers.count() <= remove_count)
	popup.position = Vector2i(screen_pos)
	popup.popup()


## The selected layers a multi-select layer action applies to -- the single-row menu's own offer
## rules, per layer. Delete drops a sub-layer whose parent is selected too (the parent's delete
## cascades into it). Move is not here: its destinations differ per pick, so its movers are
## filtered by `LayerStore.can_set_parent` in `on_move_action`.
func multi_targets(menu_id: int) -> Array[int]:
	var all: Dictionary[int, bool] = {}
	for lid in ctx_layer_ids:
		all[lid] = true
	var out: Array[int] = []
	for lid in ctx_layer_ids:
		var l := _panel._doc.layers.get_layer(lid)
		if l == null:
			continue
		var ok := true
		match menu_id:
			Id.DELETE:
				ok = not all.has(l.parent_id)
			Id.ADD_LAYER_OUTLINE:
				# Only a layer with something to outline under its OWN recipe (what the batch plans with): the
				# item never offers to add an outline that would be refused.
				ok = l.instance_root == -1 and not _panel._doc.is_svg() and not LayerOutline.has_outline(_panel._doc, lid) \
					and OutlineContent.has_content(_panel._doc, lid, l.outline)
			Id.PASTE_OUTLINE_STYLE:
				ok = l.instance_root == -1 and not _panel._doc.is_svg()
			Id.CLEAR_TAG:
				ok = l.color_tag.a > 0.0
		if ok:
			out.append(lid)
	return out


## A destination was picked anywhere in the "Move" cascade (`id` IS the layer id, or `LayerMoveMenu.ROOT`
## for "To Root" -- the model's -1) -- reparents the right-clicked layer, or every selected layer that
## can go there (`LayerStore.can_set_parent`, the rule the menu enabled the entry by, so the shell's
## batch is never a no-op and never pushes a dead undo step). A pick nothing can follow -- a submenu's
## own parent item, a stale id -- emits nothing.
func on_move_action(id: int) -> void:
	var parent_id := LayerMoveMenu.parent_for(id)
	var ids: Array[int] = []
	for lid in ctx_layer_ids:
		if _panel._doc.layers.can_set_parent(lid, parent_id):
			ids.append(lid)
	if ids.is_empty():
		return
	if ctx_layer_ids.size() > 1:
		_panel.layers_move_to_parent_requested.emit(ids, parent_id)
	else:
		_panel.layer_move_to_parent_requested.emit(ids[0], parent_id)


func _on_multi_action(id: int) -> void:
	var ids := multi_targets(id)
	if ids.is_empty():
		return
	match id:
		Id.SELECT_ALL:
			_panel.layers_select_all_requested.emit(ids)
		Id.DUPLICATE:
			_panel.layers_duplicate_requested.emit(ids)
		Id.ADD_LAYER_OUTLINE:
			_panel.layers_outline_add_requested.emit(ids)
		Id.PASTE_OUTLINE_STYLE:
			_panel.layers_outline_paste_requested.emit(ids)
		Id.OPACITY:
			_panel.layers_opacity_requested.emit(ids, ctx_pos)
		Id.COLOR_TAG:
			_panel.layers_color_tag_requested.emit(ids, ctx_pos)
		Id.CLEAR_TAG:
			_panel.layers_color_tag_cleared.emit(ids)
		Id.DELETE:
			_panel.sel.clear_selection()  # every selected id is about to go stale
			_panel.layers_delete_requested.emit(ids)


func on_action(id: int) -> void:
	if ctx_layer_ids.size() > 1:
		_on_multi_action(id)
		return
	var lid := ctx_row.layer_id
	match id:
		Id.SELECT_ALL:
			_panel.select_all_requested.emit(lid)
		Id.DUPLICATE:
			_panel.duplicate_requested.emit(lid)
		Id.COPY:
			_panel.copy_requested.emit(lid)
		Id.MERGE_DOWN:
			_panel.merge_down_requested.emit(lid)
		Id.MOVE_SELECTION:
			_panel.move_selection_requested.emit(lid)
		Id.ADD_SUBLAYER:
			_panel.add_sub_layer_requested.emit(lid)
		Id.MOVE_TO_PARENT:
			pass  # submenu parent item -- real action arrives on move_menu.id_pressed
		Id.Z_INDEX:
			pass  # submenu parent item -- real action arrives on z_menu.id_pressed
		Id.OPACITY:
			_panel.opacity_requested.emit(lid, ctx_pos)
		Id.COLOR_TAG:
			_panel.color_tag_requested.emit(lid, ctx_pos)
		Id.CLEAR_TAG:
			_panel.color_tag_cleared.emit(lid)
		Id.SIDE_H_LEFT:
			_panel.side_requested.emit(lid, "h", "" if ctx_row._side_h == "left" else "left")
		Id.SIDE_H_CENTER:
			_panel.side_requested.emit(lid, "h", "" if ctx_row._side_h == "center" else "center")
		Id.SIDE_H_RIGHT:
			_panel.side_requested.emit(lid, "h", "" if ctx_row._side_h == "right" else "right")
		Id.SIDE_V_TOP:
			_panel.side_requested.emit(lid, "v", "" if ctx_row._side_v == "top" else "top")
		Id.SIDE_V_CENTER:
			_panel.side_requested.emit(lid, "v", "" if ctx_row._side_v == "center" else "center")
		Id.SIDE_V_BOTTOM:
			_panel.side_requested.emit(lid, "v", "" if ctx_row._side_v == "bottom" else "bottom")
		Id.SIDE_R_INNER:
			_panel.side_requested.emit(lid, "r", "" if ctx_row._side_r == "inner" else "inner")
		Id.SIDE_R_OUTER:
			_panel.side_requested.emit(lid, "r", "" if ctx_row._side_r == "outer" else "outer")
		Id.FORCE_CHILDREN_NAMES:
			_panel.force_children_names_requested.emit(lid, not _panel._doc.layers.get_force_children_names(lid))
		Id.DELETE:
			_panel.delete_requested.emit(lid)
		Id.MAKE_COMPONENT:
			_panel.component_master_requested.emit(lid, true)
		Id.REMOVE_COMPONENT:
			_panel.component_master_requested.emit(lid, false)
		Id.ADD_INSTANCE:
			_panel.add_instance_requested.emit(lid)
		Id.SWAP_HORIZONTAL:
			_panel.instance_swap_horizontal_requested.emit(lid)
		Id.ALLOW_OVERRIDES:
			_panel.instance_unlocked_requested.emit(lid, true)
		Id.LOCK_COLORS:
			_panel.instance_unlocked_requested.emit(lid, false)
		Id.DETACH_INSTANCE:
			_panel.detach_instance_requested.emit(lid)
		Id.LAYER_OUTLINE_SETTINGS:
			_panel.layer_outline_settings_requested.emit(lid)
