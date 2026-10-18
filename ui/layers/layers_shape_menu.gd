class_name LayersShapeMenu
extends RefCounted
## The Layers panel's shape-row context menu: the single-shape menu, the multi-select menu and the "Move to Layer"
## submenu. An extension of the panel, not a stand-alone unit: it reads the panel's selection and document and
## answers every pick by emitting the panel's own `shape_*` / `shapes_*` signals. .claude/docs/LAYERS_PANEL.md

enum Mode { MULTI, SINGLE }
enum Id { DUPLICATE, DELETE, SELECT_VERTICES, SELECT_EDGES, SELECT_FACES, SELECT_SHAPE, MARK_TINT_TARGET, UNMARK_TINT_TARGET,
	SIDE_H_LEFT, SIDE_H_CENTER, SIDE_H_RIGHT, SIDE_V_TOP, SIDE_V_CENTER, SIDE_V_BOTTOM, SIDE_R_INNER, SIDE_R_OUTER, USE_PARENT_NAME, COPY_PAINTING, PASTE_PAINTING,
	MAKE_SHAPE_COMPONENT, REMOVE_SHAPE_COMPONENT, ADD_SHAPE_INSTANCE, SHAPE_SWAP_HORIZONTAL, SHAPE_ALLOW_OVERRIDES, SHAPE_LOCK_COLORS, DETACH_SHAPE_INSTANCE,
	OPEN_PATH,  # .claude/docs/LINES.md -- see shape_open_path_requested
	MOVE_TO_LAYER,  # the "Move to Layer" submenu's own parent item -- the chosen layer arrives on `move_menu.id_pressed` instead, see on_move_action
	EXCLUDE_FROM_LAYER_OUTLINE, INCLUDE_IN_LAYER_OUTLINE,  # a plain shape's per-shape exclusion, see FaceData.layer_outline_excluded
	ADD_OUTLINE, REMOVE_OUTLINE,  # the live outline (face outline), see _add_outline_items
	MAKE_HOLE, RELEASE_HOLES }  # see _add_hole_items
## Multi-select shape menu items with no single-row twin -- the rest reuse `Id`, so GROUP
## sits past its range.
enum MultiId { GROUP = 100 }

var popup: PopupMenu
## The "Move to Layer" submenu hanging off `popup` -- one item per layer/sub-layer, item id = layer id (see
## LayerMenu.populate). Rebuilt on every context-menu open, since both the layer tree and which rows must be
## grayed out depend on the current document and selection.
var move_menu: PopupMenu
var mode := Mode.SINGLE
## The one boundary edge "Open Path" would drop, resolved when the single-select shape menu was built
## (-1 = not offered/not eligible) -- read back by `on_action`'s OPEN_PATH case. See .claude/docs/LINES.md.
var open_path_edge_id := -1

var _panel: LayersPanel


func _init(panel: LayersPanel) -> void:
	_panel = panel
	popup = PopupMenu.new()
	popup.id_pressed.connect(on_action)
	panel.add_child(popup)
	move_menu = PopupMenu.new()
	move_menu.id_pressed.connect(on_move_action)
	popup.add_child(move_menu)


## Builds the menu for the shape row (`layer_id`, `seed_id`) the panel just made the selection around and shows it
## at `screen_pos`: at one selected shape the full single menu, at 2+ only what applies to every selected shape.
func open(layer_id: int, seed_id: int, screen_pos: Vector2) -> void:
	if _panel._selected_shape_keys.size() == 1:
		mode = Mode.SINGLE
		popup.clear()
		popup.add_item("Duplicate", Id.DUPLICATE)
		popup.add_item("Delete", Id.DELETE)
		_add_move_submenu()
		popup.add_separator()
		popup.add_item("Select Vertices", Id.SELECT_VERTICES)
		popup.add_item("Select Edges", Id.SELECT_EDGES)
		popup.add_item("Select Faces", Id.SELECT_FACES)
		popup.add_item("Select Shape", Id.SELECT_SHAPE)
		popup.add_separator()
		_add_outline_items(seed_id)
		_add_hole_items(seed_id)
		# Open Path (.claude/docs/LINES.md) -- needs exactly one boundary edge of THIS shape
		# currently selected on the canvas (Edge mode); which edge gets dropped is never
		# guessed. Shown always, disabled otherwise, so the action stays discoverable.
		open_path_edge_id = -1
		if _panel._last_sel_edges.size() == 1 and TopologyOps.open_face_candidate(_panel._doc, seed_id, _panel._last_sel_edges[0]):
			open_path_edge_id = _panel._last_sel_edges[0]
		popup.add_item("Open Path", Id.OPEN_PATH)
		popup.set_item_disabled(popup.get_item_index(Id.OPEN_PATH), open_path_edge_id == -1)
		var tint_face := _panel._doc.faces.get_face(seed_id)
		if tint_face != null:
			if tint_face.tint_target:
				popup.add_item("Remove Tint Target", Id.UNMARK_TINT_TARGET)
			elif tint_face.gradient == null and tint_face.pattern_recipe == -1:
				popup.add_item("Mark as Tint Target", Id.MARK_TINT_TARGET)
			# A shape of the art may be left out of its layer's outline.
			if tint_face.layer_outline_excluded:
				popup.add_item("Include in Layer Outline", Id.INCLUDE_IN_LAYER_OUTLINE)
			else:
				popup.add_item("Exclude from Layer Outline", Id.EXCLUDE_FROM_LAYER_OUTLINE)
		popup.add_separator()
		popup.add_item("Copy Painting", Id.COPY_PAINTING)
		popup.add_item("Paste Painting", Id.PASTE_PAINTING)
		popup.set_item_disabled(popup.get_item_index(Id.PASTE_PAINTING), not _panel.has_painting_clipboard)
		popup.add_separator()
		var shape_side_h := tint_face.side if tint_face != null else ""
		var shape_side_v := tint_face.side_v if tint_face != null else ""
		var shape_side_r := tint_face.side_r if tint_face != null else ""
		popup.add_radio_check_item("Left", Id.SIDE_H_LEFT)
		popup.set_item_checked(popup.get_item_index(Id.SIDE_H_LEFT), shape_side_h == "left")
		popup.add_radio_check_item("Center", Id.SIDE_H_CENTER)
		popup.set_item_checked(popup.get_item_index(Id.SIDE_H_CENTER), shape_side_h == "center")
		popup.add_radio_check_item("Right", Id.SIDE_H_RIGHT)
		popup.set_item_checked(popup.get_item_index(Id.SIDE_H_RIGHT), shape_side_h == "right")
		popup.add_separator()
		popup.add_radio_check_item("Top", Id.SIDE_V_TOP)
		popup.set_item_checked(popup.get_item_index(Id.SIDE_V_TOP), shape_side_v == "top")
		popup.add_radio_check_item("Center", Id.SIDE_V_CENTER)
		popup.set_item_checked(popup.get_item_index(Id.SIDE_V_CENTER), shape_side_v == "center")
		popup.add_radio_check_item("Bottom", Id.SIDE_V_BOTTOM)
		popup.set_item_checked(popup.get_item_index(Id.SIDE_V_BOTTOM), shape_side_v == "bottom")
		popup.add_separator()
		popup.add_radio_check_item("Inner", Id.SIDE_R_INNER)
		popup.set_item_checked(popup.get_item_index(Id.SIDE_R_INNER), shape_side_r == "inner")
		popup.add_radio_check_item("Outer", Id.SIDE_R_OUTER)
		popup.set_item_checked(popup.get_item_index(Id.SIDE_R_OUTER), shape_side_r == "outer")
		popup.add_separator()
		var owning_layer := _panel._doc.layers.get_layer(layer_id)
		var forced := owning_layer != null and owning_layer.force_children_names
		popup.add_check_item("Use Parent Name", Id.USE_PARENT_NAME)
		popup.set_item_checked(popup.get_item_index(Id.USE_PARENT_NAME),
			forced or (tint_face != null and tint_face.use_parent_name))
		popup.set_item_disabled(popup.get_item_index(Id.USE_PARENT_NAME), forced)
		if tint_face != null and tint_face.instance_of != -1:
			popup.add_separator()
			popup.add_item("Swap Horizontally", Id.SHAPE_SWAP_HORIZONTAL)
			if tint_face.instance_unlocked:
				popup.add_item("Lock Colors", Id.SHAPE_LOCK_COLORS)
			else:
				popup.add_item("Allow Color Overrides", Id.SHAPE_ALLOW_OVERRIDES)
			popup.add_item("Detach from Component", Id.DETACH_SHAPE_INSTANCE)
		elif tint_face != null and tint_face.component_master:
			popup.add_separator()
			popup.add_item("Add Instance", Id.ADD_SHAPE_INSTANCE)
			popup.add_item("Remove Component", Id.REMOVE_SHAPE_COMPONENT)
			popup.set_item_disabled(popup.get_item_index(Id.REMOVE_SHAPE_COMPONENT),
				not ShapeComponentOps.find_shape_instances(_panel._doc, seed_id).is_empty())
		elif ShapeComponentOps.can_become_shape_component(_panel._doc, seed_id):
			popup.add_separator()
			popup.add_item("Make Component", Id.MAKE_SHAPE_COMPONENT)
		popup.position = Vector2i(screen_pos)
		popup.popup()
		return
	# "Group" needs one common source layer (LayerEditOps.create_group refuses a mixed set), but
	# "Move to Layer" does not -- every selected shape lands on the same target regardless of where
	# it came from. So a cross-layer multi-select still gets a menu, just without Group.
	var same_layer := true
	for k in _panel._selected_shape_keys:
		var d: Dictionary = _panel._selected_shape_keys[k]
		if int(d["layer_id"]) != layer_id:
			same_layer = false
			break
	mode = Mode.MULTI
	popup.clear()
	if same_layer:
		popup.add_item("Group", MultiId.GROUP)
	popup.add_item("Duplicate", Id.DUPLICATE)
	popup.add_item("Delete", Id.DELETE)
	_add_move_submenu()
	popup.add_separator()
	popup.add_item("Select Vertices", Id.SELECT_VERTICES)
	popup.add_item("Select Edges", Id.SELECT_EDGES)
	popup.add_item("Select Faces", Id.SELECT_FACES)
	popup.add_item("Select Shape", Id.SELECT_SHAPE)
	# Offered while at least one selected shape qualifies; the action touches only those.
	var extras := false
	for menu_id: int in [Id.ADD_OUTLINE, Id.REMOVE_OUTLINE,
			Id.MARK_TINT_TARGET, Id.UNMARK_TINT_TARGET,
			Id.EXCLUDE_FROM_LAYER_OUTLINE, Id.INCLUDE_IN_LAYER_OUTLINE,
			Id.MAKE_HOLE, Id.RELEASE_HOLES]:
		if multi_targets(menu_id).is_empty():
			continue
		if not extras:
			popup.add_separator()
			extras = true
		popup.add_item(MULTI_LABELS[menu_id], menu_id)
	popup.add_separator()
	popup.add_item("Paste Painting", Id.PASTE_PAINTING)
	popup.set_item_disabled(popup.get_item_index(Id.PASTE_PAINTING), not _panel.has_painting_clipboard)
	popup.position = Vector2i(screen_pos)
	popup.popup()


## "Add Outline" while the shape has none, "Remove Outline" once any member of it carries one -- the live face
## outline with the Outline page's sticky defaults. Legality is `OutlineTargets.outline_*_targets`, shared with the
## Outline page; a Shape Component instance (its outline is synced from its master), a generated Layer Outline
## shape and a face on a Component instance layer are never offered either.
func _add_outline_items(seed_id: int) -> void:
	var one: Array[int] = [seed_id]
	if not OutlineTargets.outline_add_targets(_panel._doc, one).is_empty():
		popup.add_item("Add Outline", Id.ADD_OUTLINE)
	if not OutlineTargets.outline_remove_targets(_panel._doc, one).is_empty():
		popup.add_item("Remove Outline", Id.REMOVE_OUTLINE)


## "Make Hole" (always shown on a grid shape; greyed with the reason as its tooltip while `FaceHoles.plan_make` refuses)
## and "Release Holes" (only while the shape has holes) -- the one plan behind the toolbar button and the op.
func _add_hole_items(seed_id: int) -> void:
	var f := _panel._doc.faces.get_face(seed_id)
	if f == null or _panel._doc.is_svg():
		return
	var why: String = FaceHoles.plan_make(_panel._doc, [seed_id] as Array[int])["refusal"]
	popup.add_item("Make Hole", Id.MAKE_HOLE)
	if why != "":
		var idx := popup.get_item_index(Id.MAKE_HOLE)
		popup.set_item_disabled(idx, true)
		popup.set_item_tooltip(idx, why)
	if f.has_holes():
		popup.add_item("Release Holes", Id.RELEASE_HOLES)


const MULTI_LABELS: Dictionary[int, String] = {
	Id.ADD_OUTLINE: "Add Outline",
	Id.REMOVE_OUTLINE: "Remove Outline",
	Id.MARK_TINT_TARGET: "Mark as Tint Target",
	Id.UNMARK_TINT_TARGET: "Remove Tint Target",
	Id.EXCLUDE_FROM_LAYER_OUTLINE: "Exclude from Layer Outline",
	Id.INCLUDE_IN_LAYER_OUTLINE: "Include in Layer Outline",
	Id.MAKE_HOLE: "Make Hole",
	Id.RELEASE_HOLES: "Release Holes",
}


## The multi-selected shapes a multi-select menu action applies to -- the single-row menu's own
## offer rules, per shape.
func multi_targets(menu_id: int) -> Array[int]:
	var all: Dictionary[int, bool] = {}
	for k in _panel._selected_shape_keys:
		all[int((_panel._selected_shape_keys[k] as Dictionary)["seed_id"])] = true
	var out: Array[int] = []
	var parts: Dictionary = CompoundOps.parts_by_primary(_panel._doc) if menu_id == Id.MAKE_HOLE else {}
	for seed_id in all:
		var f := _panel._doc.faces.get_face(seed_id)
		if f == null:
			continue
		var ok := true
		match menu_id:
			Id.ADD_OUTLINE:
				ok = not OutlineTargets.outline_add_targets(_panel._doc, [seed_id] as Array[int]).is_empty()
			Id.REMOVE_OUTLINE:
				ok = not OutlineTargets.outline_remove_targets(_panel._doc, [seed_id] as Array[int]).is_empty()
			Id.MARK_TINT_TARGET:
				ok = not f.tint_target and f.gradient == null and f.pattern_recipe == -1
			Id.UNMARK_TINT_TARGET:
				ok = f.tint_target
			Id.EXCLUDE_FROM_LAYER_OUTLINE:
				ok = not f.layer_outline and not f.layer_outline_excluded
			Id.INCLUDE_IN_LAYER_OUTLINE:
				ok = not f.layer_outline and f.layer_outline_excluded
			Id.MAKE_HOLE:
				ok = not _panel._doc.is_svg() and FaceHoles.inner_refusal(_panel._doc, seed_id, parts) == ""
			Id.RELEASE_HOLES:
				ok = f.has_holes()
		if ok:
			out.append(seed_id)
	return out


## Appends the "Move to Layer" submenu item to the already-cleared `popup`: a leading "New
## Layer", then every layer/sub-layer in this panel's own tree order (LayerMenu.populate). The
## selection's single source layer is grayed out as a no-op; once the selection spans two or more
## layers nothing is, since moving onto any of them consolidates the rest there. The parent item is
## never disabled -- "New Layer" is a destination even in a one-layer document.
##
## Rebuilt on every open: `popup.clear()` drops the submenu ITEM (the `move_menu` node stays
## a child of the popup), and both the layer tree and the grayed-out set are selection-dependent.
func _add_move_submenu() -> void:
	var sources: Dictionary[int, bool] = {}
	for k in _panel._selected_shape_keys:
		var d: Dictionary = _panel._selected_shape_keys[k]
		sources[int(d["layer_id"])] = true
	var disabled: Dictionary[int, bool] = {}
	if sources.size() == 1:
		disabled = sources
	LayerMenu.populate(move_menu, _panel._doc, disabled)
	popup.add_submenu_node_item("Move to Layer", move_menu, Id.MOVE_TO_LAYER)


## A destination was picked from the "Move to Layer" submenu (`id` IS the layer id, or
## `LayerTargets.NEW_LAYER` -- no shape is on that one, so the whole selection goes and the shell mints
## the layer, see LayerMenu.populate) -- reassigns every shape in this panel's own multi-select onto
## it at once, whether that's one row or many and whether or not they shared a source layer. Shapes
## already on the target are dropped here rather than in the shell, so the batch the shell gets is
## never a no-op (which would otherwise push a dead undo step, see CLAUDE.md "Every persisted
## document mutation is an undo step"). Clears the multi-select afterwards, the same one-shot
## convention every other shape-row action follows -- the keys are "layer:seed" pairs and every one
## of them just went stale.
func on_move_action(id: int) -> void:
	var seed_ids: Array[int] = []
	for k in _panel._selected_shape_keys:
		var d: Dictionary = _panel._selected_shape_keys[k]
		if int(d["layer_id"]) != id:
			seed_ids.append(int(d["seed_id"]))
	_panel.clear_selection()
	if not seed_ids.is_empty():
		_panel.shapes_move_to_layer_requested.emit(seed_ids, id)


func on_action(id: int) -> void:
	match mode:
		Mode.MULTI:
			if id == Id.MOVE_TO_LAYER:
				return  # submenu parent item -- the real action arrives on move_menu.id_pressed
			if id == MultiId.GROUP:
				var member_ids: Array[int] = []
				var lid := -1
				for k in _panel._selected_shape_keys:
					var d: Dictionary = _panel._selected_shape_keys[k]
					member_ids.append(int(d["seed_id"]))
					lid = int(d["layer_id"])
				_panel.clear_selection()
				_panel.group_requested.emit(lid, member_ids)
				return
			var ids := multi_targets(id)
			_panel.clear_selection()
			if ids.is_empty():
				return
			match id:
				Id.DUPLICATE:
					_panel.shapes_duplicate_requested.emit(ids)
				Id.DELETE:
					_panel.shapes_delete_requested.emit(ids)
				Id.SELECT_VERTICES:
					_panel.shapes_select_kind_requested.emit(ids, SelectionModel.Kind.VERTEX)
				Id.SELECT_EDGES:
					_panel.shapes_select_kind_requested.emit(ids, SelectionModel.Kind.EDGE)
				Id.SELECT_FACES:
					_panel.shapes_select_kind_requested.emit(ids, SelectionModel.Kind.FACE)
				Id.SELECT_SHAPE:
					_panel.shapes_select_kind_requested.emit(ids, LayersPanel.SELECT_ALL)
				Id.ADD_OUTLINE:
					_panel.shapes_outline_requested.emit(ids, true)
				Id.REMOVE_OUTLINE:
					_panel.shapes_outline_requested.emit(ids, false)
				Id.MAKE_HOLE:
					_panel.shapes_make_hole_requested.emit(ids)
				Id.RELEASE_HOLES:
					_panel.shapes_release_holes_requested.emit(ids)
				Id.MARK_TINT_TARGET:
					_panel.shapes_tint_target_requested.emit(ids, true)
				Id.UNMARK_TINT_TARGET:
					_panel.shapes_tint_target_requested.emit(ids, false)
				Id.EXCLUDE_FROM_LAYER_OUTLINE:
					_panel.shapes_layer_outline_excluded_requested.emit(ids, true)
				Id.INCLUDE_IN_LAYER_OUTLINE:
					_panel.shapes_layer_outline_excluded_requested.emit(ids, false)
				Id.PASTE_PAINTING:
					_panel.shapes_paste_painting_requested.emit(ids)
		Mode.SINGLE:
			if id == Id.MOVE_TO_LAYER:
				return  # submenu parent item -- the real action arrives on move_menu.id_pressed
			var only_key: String = _panel._selected_shape_keys.keys()[0]
			var d: Dictionary = _panel._selected_shape_keys[only_key]
			var seed_id: int = int(d["seed_id"])
			_panel.clear_selection()
			match id:
				Id.DUPLICATE:
					_panel.shape_duplicate_requested.emit(seed_id)
				Id.DELETE:
					_panel.shape_delete_requested.emit(seed_id)
				Id.SELECT_VERTICES:
					_panel.shape_select_kind_requested.emit(seed_id, SelectionModel.Kind.VERTEX)
				Id.SELECT_EDGES:
					_panel.shape_select_kind_requested.emit(seed_id, SelectionModel.Kind.EDGE)
				Id.SELECT_FACES:
					_panel.shape_select_kind_requested.emit(seed_id, SelectionModel.Kind.FACE)
				Id.SELECT_SHAPE:
					_panel.shape_select_kind_requested.emit(seed_id, LayersPanel.SELECT_ALL)
				Id.ADD_OUTLINE:
					_panel.shape_outline_requested.emit(seed_id, true)
				Id.REMOVE_OUTLINE:
					_panel.shape_outline_requested.emit(seed_id, false)
				Id.MAKE_HOLE:
					_panel.shapes_make_hole_requested.emit([seed_id] as Array[int])
				Id.RELEASE_HOLES:
					_panel.shapes_release_holes_requested.emit([seed_id] as Array[int])
				Id.MARK_TINT_TARGET:
					_panel.shape_tint_target_requested.emit(seed_id, true)
				Id.UNMARK_TINT_TARGET:
					_panel.shape_tint_target_requested.emit(seed_id, false)
				Id.OPEN_PATH:
					if open_path_edge_id != -1:
						_panel.shape_open_path_requested.emit(seed_id, open_path_edge_id)
				Id.SIDE_H_LEFT:
					_panel.shape_side_requested.emit(seed_id, "h", "" if _panel._doc.faces.get_side(seed_id) == "left" else "left")
				Id.SIDE_H_CENTER:
					_panel.shape_side_requested.emit(seed_id, "h", "" if _panel._doc.faces.get_side(seed_id) == "center" else "center")
				Id.SIDE_H_RIGHT:
					_panel.shape_side_requested.emit(seed_id, "h", "" if _panel._doc.faces.get_side(seed_id) == "right" else "right")
				Id.SIDE_V_TOP:
					_panel.shape_side_requested.emit(seed_id, "v", "" if _panel._doc.faces.get_side_v(seed_id) == "top" else "top")
				Id.SIDE_V_CENTER:
					_panel.shape_side_requested.emit(seed_id, "v", "" if _panel._doc.faces.get_side_v(seed_id) == "center" else "center")
				Id.SIDE_V_BOTTOM:
					_panel.shape_side_requested.emit(seed_id, "v", "" if _panel._doc.faces.get_side_v(seed_id) == "bottom" else "bottom")
				Id.SIDE_R_INNER:
					_panel.shape_side_requested.emit(seed_id, "r", "" if _panel._doc.faces.get_side_r(seed_id) == "inner" else "inner")
				Id.SIDE_R_OUTER:
					_panel.shape_side_requested.emit(seed_id, "r", "" if _panel._doc.faces.get_side_r(seed_id) == "outer" else "outer")
				Id.USE_PARENT_NAME:
					_panel.shape_use_parent_name_requested.emit(seed_id, not _panel._doc.faces.get_use_parent_name(seed_id))
				Id.COPY_PAINTING:
					_panel.shape_copy_painting_requested.emit(seed_id)
				Id.PASTE_PAINTING:
					_panel.shape_paste_painting_requested.emit(seed_id)
				Id.MAKE_SHAPE_COMPONENT:
					_panel.shape_component_master_requested.emit(seed_id, true)
				Id.REMOVE_SHAPE_COMPONENT:
					_panel.shape_component_master_requested.emit(seed_id, false)
				Id.ADD_SHAPE_INSTANCE:
					_panel.add_shape_instance_requested.emit(seed_id)
				Id.SHAPE_SWAP_HORIZONTAL:
					_panel.shape_instance_swap_horizontal_requested.emit(seed_id)
				Id.SHAPE_ALLOW_OVERRIDES:
					_panel.shape_instance_unlocked_requested.emit(seed_id, true)
				Id.SHAPE_LOCK_COLORS:
					_panel.shape_instance_unlocked_requested.emit(seed_id, false)
				Id.DETACH_SHAPE_INSTANCE:
					_panel.detach_shape_instance_requested.emit(seed_id)
				Id.EXCLUDE_FROM_LAYER_OUTLINE:
					_panel.shape_layer_outline_excluded_requested.emit(seed_id, true)
				Id.INCLUDE_IN_LAYER_OUTLINE:
					_panel.shape_layer_outline_excluded_requested.emit(seed_id, false)
