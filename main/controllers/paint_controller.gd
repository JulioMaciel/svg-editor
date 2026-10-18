class_name PaintController
extends Node
## The Paint column and its live sessions (.claude/docs/GRADIENTS.md, VERTEX_COLORS.md): the ColorBar, the "Use Gradient"
## checkbox + GradientPanel, the Textures column's "Paint as Texture" bar, the apply-to-selection actions (flat / gradient /
## texture / vertex colour, one undo step each) and the two live sessions (Flat recolour, gradient stop edit). Reads the
## document / selection through `ToolContext`; the shell's hubs call `on_selection_changed`, `resync_flat_recolor`,
## `on_model_changed` and `cancel_live` in their usual order.

signal toolbar_requested(btn: int)  ## a Paint-panel action button or the Paint key -> the shell's `ShellToolRouter.on_toolbar`

const DOUBLE_PRESS_MS := 350  # window for a quick double-tap (GG) to register

var panel: PaintPanel  ## dock column right after the canvas; the shell parents it
var texture_bar: TextureApplyBar  ## "Paint as Texture" trigger; the shell parents it atop the Textures column
var tools: ToolController  ## set by the shell's `_setup_tools` (the controller is created after the UI)

var _ctx: ToolContext
var _canvas: CanvasView
var _tex_ws: TextureWorkspace
var _color_bar: ColorBar
var _gradient_panel: GradientPanel
var _baker := GradientBaker.new()
var _flat_recolor_session: RecolorSession  # live-sync recolour of the selection's flat faces, see `resync_flat_recolor`
var _gradient_edit: GradientEditSession
var _gradient_panel_face_id := -1  # which face the panel is showing / editing, -1: none
var _gradient_panel_change_open := false  # mid-gesture (bar drag or swatch drag) after the first preview
var _last_g_ms := -100000


func attach_ui(ctx: ToolContext, canvas: CanvasView, tex_ws: TextureWorkspace) -> void:
	_ctx = ctx
	_canvas = canvas
	_tex_ws = tex_ws
	_canvas.set_gradient_baker(_baker)
	_flat_recolor_session = RecolorSession.new(ctx)
	_gradient_edit = GradientEditSession.new(ctx)

	_color_bar = ColorBar.new()
	_color_bar.set_paint_color(
		Settings.get_color(SettingsKeys.SECTION_UI, SettingsKeys.UI_PAINT_COLOR, SettingsKeys.DEFAULT_PAINT_COLOR))
	_refresh_color_warning(_color_bar.get_paint_color())
	_color_bar.color_changed.connect(_on_color_changed)
	_color_bar.color_committed.connect(_on_paint_color_committed)

	_gradient_panel = GradientPanel.new()
	_gradient_panel.set_baker(_baker)
	_gradient_panel.kind_changed.connect(_on_gradient_panel_kind_changed)
	_gradient_panel.reverse_requested.connect(_on_gradient_panel_reverse_requested)
	_gradient_panel.stop_add_requested.connect(_on_gradient_panel_stop_add_requested)
	_gradient_panel.stop_remove_requested.connect(_on_gradient_panel_stop_remove_requested)
	_gradient_panel.stop_move_requested.connect(_on_gradient_panel_stop_move_requested)
	_gradient_panel.stop_offset_previewed.connect(_on_gradient_panel_offset_previewed)
	_gradient_panel.stop_offset_committed.connect(_on_gradient_panel_offset_committed)
	_gradient_panel.stop_color_previewed.connect(_on_gradient_panel_color_previewed)
	_gradient_panel.stop_color_committed.connect(_on_gradient_panel_color_committed)
	_gradient_panel.handles_transparent_toggled.connect(_on_gradient_handles_transparent_toggled)
	_gradient_panel.handles_transparent_on_approach_toggled.connect(_on_gradient_handles_transparent_on_approach_toggled)
	var handles_transparent := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_HANDLES_TRANSPARENT,
		SettingsKeys.DEFAULT_GRADIENT_HANDLES_TRANSPARENT)
	var handles_on_approach := Settings.get_bool(SettingsKeys.SECTION_UI,
		SettingsKeys.UI_GRADIENT_HANDLES_TRANSPARENT_ON_APPROACH, SettingsKeys.DEFAULT_GRADIENT_HANDLES_TRANSPARENT_ON_APPROACH)
	_gradient_panel.set_handle_transparency_state(handles_transparent, handles_on_approach)
	_canvas.set_gradient_handles_fully_transparent(handles_transparent)
	_canvas.set_gradient_handles_transparent_on_approach(handles_on_approach)
	_gradient_panel.set_editing_enabled(false)  # nothing selected yet -- see `_refresh_use_gradient_checkbox`

	# The panel only parents the ColorBar / GradientPanel into its slots; their wiring stays above.
	panel = PaintPanel.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.color_slot().add_child(_color_bar)
	panel.gradient_slot().add_child(_gradient_panel)
	panel.action_selected.connect(toolbar_requested.emit)
	panel.vertex_paint_requested.connect(_apply_vertex_color_to_selection)
	panel.vertex_clear_requested.connect(_clear_vertex_color_selection)
	panel.use_gradient_toggled.connect(_on_use_gradient_toggled)
	var use_gradient_default := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_USE_GRADIENT,
		SettingsKeys.DEFAULT_GRADIENT_USE_GRADIENT)
	panel.set_use_gradient_state(false, use_gradient_default)  # false: nothing selected yet

	texture_bar = TextureApplyBar.new()
	texture_bar.apply_pressed.connect(apply_texture)


## Keeps the Textures column's "Using: <recipe>" read-out on the armed recipe (`ctx.pattern_recipe`).
func connect_textures(textures: TexturePanel) -> void:
	textures.recipe_selected.connect(_on_texture_recipe_armed)
	if _ctx.pattern_recipe != -1:
		_on_texture_recipe_armed(_ctx.pattern_recipe)


func refresh_keycaps(shortcuts: ShortcutMap) -> void:
	panel.refresh_keycaps(shortcuts)
	texture_bar.refresh_keycaps(shortcuts)


func paint_color() -> Color:
	return _color_bar.get_paint_color()


func set_paint_color(c: Color) -> void:
	_color_bar.set_paint_color(c)


## Any Paint binding (default G or B) applies Flat; a second press within DOUBLE_PRESS_MS applies Gradient instead.
func paint_key(allow_double: bool) -> void:
	if allow_double:
		var now := Time.get_ticks_msec()
		if now - _last_g_ms <= DOUBLE_PRESS_MS:
			_last_g_ms = -100000  # consume, so a third G doesn't immediately re-trigger
			toolbar_requested.emit(ToolBar.Btn.GRADIENT)
			return
		_last_g_ms = now
	toolbar_requested.emit(ToolBar.Btn.PAINT)


# --- Hub hooks ---------------------------------------------------------------
## Undo / redo / document switch: abandons a live preview before the document is replaced wholesale, so RecolorSession's
## deferred commit can't re-apply pre-undo colours onto the restored document (UNDO.md).
func cancel_live() -> void:
	_flat_recolor_session.cancel()
	_gradient_edit.cancel()


## A stale Gradient-panel target from the previous document would point at a face id that means nothing in the new one.
func on_document_swapping() -> void:
	_gradient_panel_face_id = -1


## Re-seeds the gradient panel and the "Use Gradient" checkbox -- covers every commit AND undo / redo.
func on_model_changed() -> void:
	_refresh_gradient_panel()
	_refresh_use_gradient_checkbox()


## Selection changed: counts / labels on the Paint column, the Gradient tool's auto-switch and the panel's target.
func on_selection_changed() -> void:
	var faces := _ctx.selection.of_kind(SelectionModel.Kind.FACE)
	_refresh_texture_target_label()
	panel.set_selection_count(faces.size())
	texture_bar.set_selection_count(faces.size())
	panel.set_vertex_selection_count(_vertex_color_target_ids().size())
	_refresh_use_gradient_checkbox()
	if faces.size() != 1:
		return
	var f := _ctx.doc.faces.get_face(faces[0])
	if f == null:
		return
	if f.tint_kind() == FaceData.PaintKind.GRADIENT:
		if not _ctx.selecting_for_move and tools.active_id() != ToolController.Id.GRADIENT:
			tools.set_active(ToolController.Id.GRADIENT)
	elif tools.active_id() == ToolController.Id.GRADIENT:
		tools.deactivate_all()
	_sync_gradient_panel_target_from_selection()


## Commits what was live-previewed on the OLD selection, then begins a session over the NEW selection's flat faces.
func resync_flat_recolor() -> void:
	_flat_recolor_session.commit(_color_bar.get_paint_color())
	_flat_recolor_session.begin(_flat_faces_in_selection())


## GradientHandleTool.gradient_target_changed: guarded on a real change -- it fires on every mouse-motion tick, and a
## reseed would rebuild the stop rows (stealing focus from a hex field) each time.
func on_gradient_target_changed(face_id: int) -> void:
	if face_id == _gradient_panel_face_id:
		return
	if face_id == -1:
		_gradient_panel_face_id = -1
		return
	var f := _ctx.doc.faces.get_face(face_id)
	if f == null or f.gradient == null:
		_gradient_panel_face_id = -1
		return
	_gradient_panel_face_id = face_id
	_gradient_panel.set_gradient(f.gradient.kind, f.gradient.stops)


# --- Apply to selection --------------------------------------------------------
## "Paint as Flat": one undo step; leaves a linked texture untouched. Drops the Gradient tool (its target stops being one).
func apply_flat() -> void:
	var faces := _ctx.selection.of_kind(SelectionModel.Kind.FACE)
	if faces.is_empty():
		DebugLog.line("[paint] refused flat: no face selected")
		return
	PaintApply.apply_flat(_ctx, faces)
	DebugLog.line("[paint] flat=#%s faces=%d" % [_ctx.color.to_html(true), faces.size()])
	DebugLog.verbose_line("[paint] f=%s" % DebugLog.ids("f", faces))
	RecentColors.push(_ctx.color)
	if tools.active_id() == ToolController.Id.GRADIENT:
		tools.deactivate_all()


## "Paint as Gradient": one undo step, then the Gradient tool so the axis handles show at once.
func apply_gradient() -> void:
	var faces := _ctx.selection.of_kind(SelectionModel.Kind.FACE)
	if faces.is_empty():
		DebugLog.line("[paint] refused gradient: no face selected")
		return
	PaintApply.apply_gradient(_ctx, faces)
	DebugLog.line("[paint] gradient faces=%d" % faces.size())
	DebugLog.verbose_line("[paint] f=%s" % DebugLog.ids("f", faces))
	tools.set_active(ToolController.Id.GRADIENT)


## "Paint as Texture": links the armed recipe (`ctx.pattern_recipe`); independent of the tint.
func apply_texture() -> void:
	var faces := _ctx.selection.of_kind(SelectionModel.Kind.FACE)
	if not PaintApply.apply_texture(_ctx, faces):
		DebugLog.line("[paint] refused texture: no face selected or no recipe armed")
		return
	DebugLog.line("[paint] texture=r%d faces=%d" % [_ctx.pattern_recipe, faces.size()])
	DebugLog.verbose_line("[paint] f=%s" % DebugLog.ids("f", faces))
	_refresh_texture_target_label()


## Selected vertices plus both endpoints of every selected edge, deduped (VERTEX_COLORS.md).
func _vertex_color_target_ids() -> Array[int]:
	var out: Dictionary[int, bool] = {}
	for vid in _ctx.selection.of_kind(SelectionModel.Kind.VERTEX):
		out[vid] = true
	for eid in _ctx.selection.of_kind(SelectionModel.Kind.EDGE):
		var e := _ctx.doc.edges.get_edge(eid)
		if e != null:
			out[e.a] = true
			out[e.b] = true
	var ids: Array[int] = []
	for vid in out:
		ids.append(vid)
	return ids


func _apply_vertex_color_to_selection() -> void:
	var ids := _vertex_color_target_ids()
	if ids.is_empty():
		DebugLog.line("[paint] Paint Vertices: nothing selected, ignoring")
		return
	PaintApply.apply_vertex_color(_ctx, ids)
	RecentColors.push(_ctx.color)


func _clear_vertex_color_selection() -> void:
	var ids := _vertex_color_target_ids()
	if ids.is_empty():
		DebugLog.line("[paint] Clear Vertex Color: nothing selected, ignoring")
		return
	PaintApply.clear_vertex_color(_ctx, ids)


# --- Colour bar ----------------------------------------------------------------
func _on_color_changed(c: Color) -> void:
	_ctx.color = c
	Settings.set_color(SettingsKeys.SECTION_UI, SettingsKeys.UI_PAINT_COLOR, c)
	_refresh_color_warning(c)
	_flat_recolor_session.preview(c)  # live feedback only, no undo step; no-ops while the session is inactive


## A colour choice is final: collapses the live preview into one undo step, re-begins over the same selection (commit
## always ends the session), and feeds the recent-colours history.
func _on_paint_color_committed(c: Color) -> void:
	_flat_recolor_session.commit(c)
	RecentColors.push(c)
	_flat_recolor_session.begin(_flat_faces_in_selection())


## Non-blocking warning: this colour matches a texture marker, so faces painted with it render textured.
func _refresh_color_warning(c: Color) -> void:
	var hit: TextureRecipe = _tex_ws.library.recipe_for_color(c)
	_color_bar.set_color_warning("" if hit == null else
		"Matches texture “%s” — faces painted with it render textured." % hit.name)


## Flat-tinted faces only: a gradient face's colours are edited through the GradientPanel's own stop pickers.
func _flat_faces_in_selection() -> Array[int]:
	var out: Array[int] = []
	for fid in _ctx.selection.of_kind(SelectionModel.Kind.FACE):
		var f := _ctx.doc.faces.get_face(fid)
		if f != null and f.gradient == null:
			out.append(fid)
	return out


# --- Texture read-outs ---------------------------------------------------------
func _refresh_texture_target_label() -> void:
	var faces := _ctx.selection.of_kind(SelectionModel.Kind.FACE)
	if faces.size() != 1:
		texture_bar.set_linked_label("")
		return
	var f := _ctx.doc.faces.get_face(faces[0])
	if f == null or f.pattern_recipe == -1:
		texture_bar.set_linked_label("No texture linked")
		return
	var r := _tex_ws.library.get_recipe(f.pattern_recipe)
	texture_bar.set_linked_label("Linked: %s" % (r.name if r != null else "?"))


func _on_texture_recipe_armed(id: int) -> void:
	var r := _tex_ws.library.get_recipe(id)
	texture_bar.set_armed_recipe_label(r.name if r != null else "")


# --- Gradient panel ------------------------------------------------------------
## Selection is the PRIMARY source of the panel's target (GRADIENTS.md): the sole selected gradient face. Re-points the
## canvas axis handles only while the Gradient tool is active. Never clears the target.
func _sync_gradient_panel_target_from_selection() -> void:
	var faces := _ctx.selection.of_kind(SelectionModel.Kind.FACE)
	if faces.size() != 1:
		return
	var f := _ctx.doc.faces.get_face(faces[0])
	if f == null or f.gradient == null:
		return
	if tools.active_id() == ToolController.Id.GRADIENT:
		_canvas.set_gradient_handles(faces[0])
	if _gradient_panel_face_id == faces[0]:
		return
	_gradient_panel_face_id = faces[0]
	_gradient_panel.set_gradient(f.gradient.kind, f.gradient.stops)


func _refresh_gradient_panel() -> void:
	if _gradient_panel_face_id == -1:
		return
	var f := _ctx.doc.faces.get_face(_gradient_panel_face_id)
	if f == null or f.gradient == null:
		_gradient_panel_face_id = -1
		return
	_gradient_panel.set_gradient(f.gradient.kind, f.gradient.stops)


## "Use Gradient" header checkbox: checking converts the selection to a gradient, unchecking reverts it to flat. The
## Settings value is only the boot-time default -- `_refresh_use_gradient_checkbox` overrides it from the selection.
func _on_use_gradient_toggled(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_USE_GRADIENT, on)
	if on:
		apply_gradient()
	else:
		apply_flat()


## Checked only once every selected face is a gradient; disabled with no face selected. Also gates the panel's editing.
func _refresh_use_gradient_checkbox() -> void:
	var faces := _ctx.selection.of_kind(SelectionModel.Kind.FACE)
	if faces.is_empty():
		panel.set_use_gradient_state(false, false)
		_gradient_panel.set_editing_enabled(false)
		return
	var all_gradient := true
	for fid in faces:
		var f := _ctx.doc.faces.get_face(fid)
		if f == null or f.tint_kind() != FaceData.PaintKind.GRADIENT:
			all_gradient = false
			break
	panel.set_use_gradient_state(true, all_gradient)
	_gradient_panel.set_editing_enabled(all_gradient)


func _on_gradient_handles_transparent_toggled(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_HANDLES_TRANSPARENT, on)
	_canvas.set_gradient_handles_fully_transparent(on)


func _on_gradient_handles_transparent_on_approach_toggled(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_HANDLES_TRANSPARENT_ON_APPROACH, on)
	_canvas.set_gradient_handles_transparent_on_approach(on)


# --- Stop editing (GRADIENTS.md): each handler is one session; a previewed gesture opens it lazily ---
func _seed_stops() -> Array[FaceGradient.Stop]:
	var out: Array[FaceGradient.Stop] = []
	for s in _gradient_edit.seed_stops():
		out.append(s.clone())
	return out


func _commit_stops(stops: Array[FaceGradient.Stop]) -> void:
	_gradient_edit.commit(_gradient_edit.seed_kind(), stops)


## `commit` writes the stops verbatim, so any edit that can reorder offsets re-sorts first (the list order must match the bar).
func _sort_gradient_stops(stops: Array[FaceGradient.Stop]) -> void:
	stops.sort_custom(func(a: FaceGradient.Stop, b: FaceGradient.Stop) -> bool: return a.offset < b.offset)


## True once a stop-edit session is open on the panel's face; the first preview of a gesture begins it.
func _ensure_change_open() -> bool:
	if _gradient_panel_face_id == -1:
		return false
	if _gradient_panel_change_open:
		return true
	if not _gradient_edit.begin(_gradient_panel_face_id):
		return false
	_gradient_panel_change_open = true
	return true


func _on_gradient_panel_kind_changed(kind: int) -> void:
	if _gradient_panel_face_id == -1 or not _gradient_edit.begin(_gradient_panel_face_id):
		return
	_gradient_edit.commit(kind, _seed_stops())
	_ctx.gradient_kind = kind
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_KIND, kind)


func _on_gradient_panel_reverse_requested() -> void:
	if _gradient_panel_face_id == -1 or not _gradient_edit.begin(_gradient_panel_face_id):
		return
	var stops := _seed_stops()
	for s in stops:
		s.offset = 1.0 - s.offset
	_sort_gradient_stops(stops)
	_commit_stops(stops)


func _on_gradient_panel_stop_add_requested(at_t: float) -> void:
	if _gradient_panel_face_id == -1 or not _gradient_edit.begin(_gradient_panel_face_id):
		return
	var f := _ctx.doc.faces.get_face(_gradient_panel_face_id)
	var t := f.gradient.next_stop_offset() if at_t < 0.0 else at_t
	var color: Color = f.gradient.to_gradient().sample(t)
	var stops := _seed_stops()
	stops.append(FaceGradient.Stop.new(t, color))
	_sort_gradient_stops(stops)  # a mid-bar click lands `t` between two existing stops
	_commit_stops(stops)


func _on_gradient_panel_stop_remove_requested(idx: int) -> void:
	if _gradient_panel_face_id == -1 or not _gradient_edit.begin(_gradient_panel_face_id):
		return
	var stops := _seed_stops()
	if stops.size() <= 2 or idx < 0 or idx >= stops.size():
		_gradient_edit.cancel()
		return
	stops.remove_at(idx)
	_commit_stops(stops)


## Swaps stop `idx`'s colour with its neighbour at `idx + delta`; offsets stay put (the panel disables the end buttons,
## but the signal isn't otherwise validated).
func _on_gradient_panel_stop_move_requested(idx: int, delta: int) -> void:
	if _gradient_panel_face_id == -1 or not _gradient_edit.begin(_gradient_panel_face_id):
		return
	var stops := _seed_stops()
	var other := idx + delta
	if idx < 0 or idx >= stops.size() or other < 0 or other >= stops.size():
		_gradient_edit.cancel()
		return
	var tmp := stops[idx].color
	stops[idx].color = stops[other].color
	stops[other].color = tmp
	_commit_stops(stops)


## `preview` swaps in a fresh stop array, orphaning the one the panel's bar draws from -- hence the explicit `refresh_bar`.
func _on_gradient_panel_offset_previewed(idx: int, t: float) -> void:
	if not _ensure_change_open():
		return
	var stops := _seed_stops()
	if idx < 0 or idx >= stops.size():
		return
	stops[idx].offset = t
	_gradient_edit.preview(_gradient_edit.seed_kind(), stops)
	_gradient_panel.refresh_bar(stops)


## Re-sorts (a marker dragged past a neighbour), and re-selects the dragged stop's NEW index before the commit reseeds
## the list, so the right row stays highlighted.
func _on_gradient_panel_offset_committed(idx: int, t: float) -> void:
	if _gradient_panel_face_id == -1 or not _gradient_panel_change_open:
		return
	var stops := _seed_stops()
	var dragged: FaceGradient.Stop = null
	if idx >= 0 and idx < stops.size():
		stops[idx].offset = t
		dragged = stops[idx]
	_sort_gradient_stops(stops)
	if dragged != null:
		_gradient_panel.select_stop(stops.find(dragged))
	_commit_stops(stops)
	_gradient_panel_change_open = false


func _on_gradient_panel_color_previewed(idx: int, c: Color) -> void:
	if not _ensure_change_open():
		return
	var stops := _seed_stops()
	if idx < 0 or idx >= stops.size():
		return
	stops[idx].color = c
	_gradient_edit.preview(_gradient_edit.seed_kind(), stops)
	_gradient_panel.refresh_bar(stops)


func _on_gradient_panel_color_committed(idx: int, c: Color) -> void:
	if _gradient_panel_face_id == -1:
		return
	if not _gradient_panel_change_open and not _gradient_edit.begin(_gradient_panel_face_id):
		return
	var stops := _seed_stops()
	if idx >= 0 and idx < stops.size():
		stops[idx].color = c
	_commit_stops(stops)
	_gradient_panel_change_open = false
