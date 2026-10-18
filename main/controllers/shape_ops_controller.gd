class_name ShapeOpsController
extends Node
## One-shot operations on the selected shapes: Mirror Shape (4-direction popup with a hover ghost), Flip Shape
## (2-direction popup), Mirror Edge Curves (keyboard-only), Make Shape and Split. Each is ONE begin_change ..
## end_change, with the refusal checked BEFORE it so a no-op pushes no undo step (.claude/docs/MIRROR.md,
## TOPOLOGY_OPS.md). The trigger buttons are greyed by `refresh_enabled`; a click or shortcut can still race a
## mode / selection change, so every handler re-checks its gate.

signal status_message(text: String)
## A refusal or failure: same channel as status_message, drawn in the warning colour and held longer.
signal status_refusal(text: String)

var _ctx: ToolContext
var _toolbar: ToolBar
var _scope: OpScope
var _mirror_popup: DirectionPickerPopup
var _flip_popup: DirectionPickerPopup
var _mirror_ghost_armed := false  ## the canvas ghost is Mirror Shape's hover preview (not another panel's)
var _mirror_preview_cache: Dictionary[int, Dictionary] = {}  ## dir -> ShapeMirror.preview, for one popup session


func attach_ui(toolbar: ToolBar, ctx: ToolContext, scope: OpScope) -> void:
	_ctx = ctx
	_toolbar = toolbar
	_scope = scope
	_mirror_popup = DirectionPickerPopup.new()
	add_child(_mirror_popup)
	var mirror_tips: Dictionary[int, String] = {
		TransformOps.MirrorShapeDir.LEFT_TO_RIGHT: RichTooltip.title("Mirror Left to Right") + "\nReplaces the right side with the mirrored left side\nAxis found from the shape -- hover to preview",
		TransformOps.MirrorShapeDir.RIGHT_TO_LEFT: RichTooltip.title("Mirror Right to Left") + "\nReplaces the left side with the mirrored right side\nAxis found from the shape -- hover to preview",
		TransformOps.MirrorShapeDir.TOP_TO_BOTTOM: RichTooltip.title("Mirror Top to Bottom") + "\nReplaces the bottom side with the mirrored top side\nAxis found from the shape -- hover to preview",
		TransformOps.MirrorShapeDir.BOTTOM_TO_TOP: RichTooltip.title("Mirror Bottom to Top") + "\nReplaces the top side with the mirrored bottom side\nAxis found from the shape -- hover to preview",
	}
	_mirror_popup.setup(ToolButton.Glyph.MIRROR_SHAPE, mirror_tips)
	_mirror_popup.dir_chosen.connect(mirror)
	_mirror_popup.dir_hovered.connect(on_mirror_hovered)
	_flip_popup = DirectionPickerPopup.new()
	add_child(_flip_popup)
	var flip_tips: Dictionary[int, String] = {
		TransformOps.FlipDir.HORIZONTAL: RichTooltip.title("Flip Horizontal") + "\nMirrors in place, left-right about center",
		TransformOps.FlipDir.VERTICAL: RichTooltip.title("Flip Vertical") + "\nMirrors in place, top-bottom about center",
	}
	_flip_popup.setup(ToolButton.Glyph.FLIP, flip_tips, [TransformOps.FlipDir.HORIZONTAL, TransformOps.FlipDir.VERTICAL])
	_flip_popup.dir_chosen.connect(flip)
	toolbar.mirror_shape_menu_requested.connect(_open_mirror_popup)
	toolbar.flip_shape_menu_requested.connect(_open_flip_popup)
	toolbar.make_shape_requested.connect(make_shape)
	toolbar.split_requested.connect(split)
	toolbar.select_by_color_requested.connect(select_by_color)


## In the one order the hubs refresh them.
func refresh_enabled() -> void:
	var gated := _scope.face_shape_layer_mode() and not _ctx.selection.is_empty()
	_toolbar.set_mirror_shape_enabled(gated)
	_toolbar.set_flip_shape_enabled(gated)
	var color_why := "Switch to Face or Shape mode" if not _scope.face_shape_mode() else select_by_color_refusal()
	_toolbar.set_select_by_color_enabled(color_why.is_empty(), color_why)
	_toolbar.set_make_shape_enabled(_ctx.selection.of_kind(SelectionModel.Kind.VERTEX).size() >= 3)
	_toolbar.set_split_enabled(_scope.vertex_mode() and split_target() != -1)


func _open_mirror_popup(global_rect: Rect2) -> void:
	_mirror_preview_cache.clear()  # a preview is only good for the document it was planned against
	_mirror_popup.open_near(global_rect)


func _open_flip_popup(global_rect: Rect2) -> void:
	_flip_popup.open_near(global_rect)


## `dir` from the popup or one of the 4 keyboard shortcuts. Face mode's selection is the bare face id, so
## TopologyQueries.selection_target resolves it to the whole shape (in Layer mode, every shape on the layer);
## ShapeMirror picks the axis itself.
func mirror(dir: int) -> void:
	_clear_mirror_preview()
	if not _scope.face_shape_layer_mode():
		return
	var target := TopologyQueries.selection_target(_ctx.doc, _ctx.selection)
	if target.is_empty():
		return
	var dir_name := DebugLog.enum_name(TransformOps.MirrorShapeDir.keys(), dir)
	var why := ShapeMirror.refusal(_ctx.doc, target, dir)
	if not why.is_empty():
		status_refusal.emit("Mirror: " + why)
		DebugLog.line("[mirror] refused dir=%s: %s" % [dir_name, why])
		return
	var shapes := (target.get("faces", []) as Array).size()
	await ShellBusy.run_sized(self, "Mirror: working...", status_message, _mirror_now.bind(target, dir, dir_name), shapes)


func _mirror_now(target: Dictionary, dir: int, dir_name: String) -> void:
	_ctx.begin_change("Mirror")
	var res := ShapeMirror.mirror(_ctx.doc, target, dir)
	_ctx.end_change()
	_ctx.select_result(res)
	status_message.emit(_mirror_summary(res))
	var counts := PackedStringArray()
	for key: String in ["spliced", "paired", "copied", "removed", "skipped_complex", "skipped_ineligible", "self_crossing"]:
		if int(res[key]) > 0:
			counts.append("%s=%d" % [key, int(res[key])])
	DebugLog.line("[mirror] dir=%s shapes=%d axis=%s@%s mode=%s %s" % [dir_name,
		(target.get("faces", []) as Array).size(), "x" if bool(res["vertical"]) else "y",
		DebugLog.num(float(res["coord"])), DebugLog.enum_name(ShapeMirror.AxisMode.keys(), int(res["mode"])),
		" ".join(counts)])
	DebugLog.verbose_line("[mirror] in=%s out=%s" % [DebugLog.ids("f", target.get("faces", []) as Array),
		DebugLog.ids("f", res.get("faces", []) as Array)])


## One status line for a finished mirror: where the axis went and why, what happened to the parts, and
## anything left alone.
func _mirror_summary(res: Dictionary) -> String:
	var mode_word: String = {ShapeMirror.AxisMode.APEX: "apex", ShapeMirror.AxisMode.CUT: "cut edge",
		ShapeMirror.AxisMode.BEST_FIT: "best fit"}.get(int(res["mode"]), "")
	var text := "Mirrored about %s = %s (%s)" % ["x" if bool(res["vertical"]) else "y",
		String.num(float(res["coord"]), 3), mode_word]
	var parts := PackedStringArray()
	for key: String in ["spliced", "paired", "copied", "removed"]:
		if int(res[key]) > 0:
			parts.append("%d %s" % [int(res[key]), key])
	if int(res["skipped_complex"]) > 0:
		parts.append("%d skipped (crosses the axis more than twice)" % int(res["skipped_complex"]))
	if int(res["skipped_ineligible"]) > 0:
		parts.append("%d left alone (locked or Component)" % int(res["skipped_ineligible"]))
	if int(res["self_crossing"]) > 0:
		parts.append("%d now self-crossing -- undo to revert" % int(res["self_crossing"]))
	if not parts.is_empty():
		text += ": " + ", ".join(parts)
	return text


## Hovering a direction previews that mirror as an in-place ghost with the axis dashed through it; leaving
## it (dir -1) or closing the popup clears it. Never steals a ghost another panel already armed. Each
## direction's plan runs once per popup session (`_mirror_preview_cache`).
func on_mirror_hovered(dir: int) -> void:
	if dir < 0:
		_clear_mirror_preview()
		return
	if not _scope.face_shape_layer_mode() or (_ctx.canvas.ghosts.is_armed() and not _mirror_ghost_armed):
		return
	var target := TopologyQueries.selection_target(_ctx.doc, _ctx.selection)
	if target.is_empty():
		return
	if not _mirror_preview_cache.has(dir):
		_mirror_preview_cache[dir] = ShapeMirror.preview(_ctx.doc, target, dir)
	var p: Dictionary = _mirror_preview_cache[dir]
	if not String(p["refusal"]).is_empty():
		_clear_mirror_preview()
		status_refusal.emit("Mirror: " + String(p["refusal"]))
		return
	_ctx.canvas.ghosts.set_in_place(p["meshes"], p["colors"], p["indices"], p["ring_fids"],
		p["hidden"], p["outlines"], PackedVector2Array(), PackedVector2Array())
	_ctx.canvas.ghosts.set_axis(p["axis_a"], p["axis_b"])
	_ctx.canvas.set_selection_outline_hidden(true)
	_mirror_ghost_armed = true


func _clear_mirror_preview() -> void:
	if not _mirror_ghost_armed:
		return
	_mirror_ghost_armed = false
	_ctx.canvas.ghosts.clear()
	_ctx.canvas.set_selection_outline_hidden(false)


## Flip never creates or destroys an id (everything moves in place), so the selection still points at the same
## ids afterward. In Layer mode the selection is a whole layer and flips about its own combined bbox.
func flip(axis: int) -> void:
	if not _scope.face_shape_layer_mode():
		return
	var target := TopologyQueries.selection_target(_ctx.doc, _ctx.selection)
	if target.is_empty():
		return
	_ctx.begin_change("Flip")
	TransformOps.flip_shape(_ctx.doc, target, axis)
	_ctx.end_change()
	var faces: Array = target.get("faces", [])
	DebugLog.line("[flip] axis=%s faces=%d v=%d" % [DebugLog.enum_name(TransformOps.FlipDir.keys(), axis),
		faces.size(), (target.get("vertices", []) as Array).size()])
	DebugLog.verbose_line("[flip] f=%s" % DebugLog.ids("f", faces))


## The 4 MIRROR_CURVE_* keyboard actions (unbound by default, keyboard-only): copy each keep-side edge's curve
## onto its mirrored counterpart. Edge or Curve mode with 2+ edges. Only overwrites curve fields on existing
## edges, so there is no result selection to reconcile.
func mirror_edge_curves(dir: int) -> void:
	if not _scope.edge_curve_mode():
		return
	var ids := _ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	if ids.size() < 2:
		return
	_ctx.begin_change("Mirror Curves")
	var touched := CurveEdgeOps.mirror_edge_curves(_ctx.doc, ids, dir)
	_ctx.end_change()
	DebugLog.line("[mirror-curve] dir=%s edges=%d" % [DebugLog.enum_name(TransformOps.MirrorShapeDir.keys(), dir), touched.size()])
	DebugLog.verbose_line("[mirror-curve] in=%s out=%s" % [DebugLog.ids("e", ids), DebugLog.ids("e", touched)])


## Why Select by Color cannot run on the current selection ("" when it can) -- the button's gate and `select_by_color`
## read the same rule (SelectByColor.refusal).
func select_by_color_refusal() -> String:
	return SelectByColor.refusal(_ctx.doc, _ctx.selection.of_kind(SelectionModel.Kind.FACE))


## Adds every other visible shape painted with a solid color the selection already has (SelectByColor.plan).
## A selection change, not a document edit: no undo step, and a refusal or a lone color changes nothing.
func select_by_color() -> void:
	if not _scope.face_shape_mode():
		return
	var faces := _ctx.selection.of_kind(SelectionModel.Kind.FACE)
	var plan: Dictionary = SelectByColor.plan(_ctx.doc, faces)
	var why: String = plan["refusal"]
	if not why.is_empty():
		status_refusal.emit("Select by Color: " + why)
		DebugLog.line("[select-by-color] refused: " + why)
		return
	var colors := PackedStringArray()
	for c in (plan["colors"] as Dictionary[int, Color]).values():
		colors.append("#" + (c as Color).to_html(true))
	var shapes: Array[int] = plan["shapes"]
	var tag := ",".join(colors)
	if shapes.is_empty():
		status_refusal.emit("Select by Color: no other shape is painted %s" % tag)
		DebugLog.line("[select-by-color] none colors=%s" % tag)
		return
	var ids: Dictionary = {"vertices": [], "edges": [], "faces": []}
	for fid in shapes:
		var comp := TopologyQueries.shape_component(_ctx.doc, fid)
		for key in ids:
			(ids[key] as Array).append_array(comp[key])
	_ctx.add_result(ids)
	status_message.emit("Select by Color: added %d shape%s painted %s" % [shapes.size(), "" if shapes.size() == 1 else "s", tag])
	DebugLog.line("[select-by-color] colors=%s shapes=+%d" % [tag, shapes.size()])
	DebugLog.verbose_line("[select-by-color] f=%s" % DebugLog.ids("f", shapes))


## Copies the selected vertices (3+) into a brand-new shape on the active layer in the current paint colour,
## like AddShapeTool, and selects it.
func make_shape() -> void:
	var ids := _ctx.selection.of_kind(SelectionModel.Kind.VERTEX)
	if ids.size() < 3:
		return
	_ctx.begin_change("Make Shape")
	var fid := TopologyOps.make_shape_from_vertices(_ctx.doc, ids, _ctx.active_layer, _ctx.color)
	_ctx.end_change()
	_ctx.select_result(TopologyQueries.connected_component(_ctx.doc, SelectionModel.Kind.FACE, fid))
	DebugLog.line("[make-shape] f%d L%d from=%d" % [fid, _ctx.active_layer, ids.size()])
	DebugLog.verbose_line("[make-shape] from=%s" % DebugLog.ids("v", ids))


## The face exactly 2 selected vertices should split, or -1 when there is no legal cut -- shared by the
## button's gate and `split` so the button is never enabled on a cut the op then refuses. Reads the raw
## VERTEX bucket: Split wants the two vertices the user actually clicked.
func split_target() -> int:
	var ids := _ctx.selection.of_kind(SelectionModel.Kind.VERTEX)
	if ids.size() != 2:
		return -1
	return VertexEdgeOps.split_candidate_face(_ctx.doc, ids[0], ids[1])


## Cuts the shape between exactly 2 selected non-adjacent vertices into two faces along a new straight edge
## and selects BOTH halves (they share no vertex or edge any more -- split_face mints the new half its own
## coincident pair -- so the union of each half's shape_component is exactly the two of them).
func split() -> void:
	if not _scope.vertex_mode():
		return
	var ids := _ctx.selection.of_kind(SelectionModel.Kind.VERTEX)
	var fid := split_target()
	if fid == -1:
		return
	_ctx.begin_change("Split")
	var nfid := VertexEdgeOps.split_face(_ctx.doc, fid, ids[0], ids[1])
	_ctx.end_change()
	var kept := TopologyQueries.shape_component(_ctx.doc, fid)
	var added := TopologyQueries.shape_component(_ctx.doc, nfid)
	_ctx.select_result({
		"vertices": (kept["vertices"] as Array) + (added["vertices"] as Array),
		"edges": (kept["edges"] as Array) + (added["edges"] as Array),
		"faces": (kept["faces"] as Array) + (added["faces"] as Array),
	})
	DebugLog.line("[split] f%d at v%d,v%d -> f%d,f%d" % [fid, ids[0], ids[1], fid, nfid])
