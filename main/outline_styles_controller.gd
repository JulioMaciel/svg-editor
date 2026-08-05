class_name OutlineStylesController
extends Node
## Owns everything outline-style-shaped on behalf of the shell (mirrors TextureWorkspace): the
## game-wide OutlineStyleLibrary + its debounced autosave, the active style (resolved into
## ToolContext for new shapes/lines), apply-to-selection, and the style editor popup — its OWN
## ColorEditPopup instance, only ever opened in edit_outline mode, so the shell's shared popup no
## longer demuxes outline edits from recolors/gradient stops. See CLAUDE.md "Outline styles".

signal document_dirtied  # resolved stroke fields changed on the document's edges — autosave it

var library: OutlineStyleLibrary

var _ctx: ToolContext
var _saver: Autosaver
var _panel: OutlinePanel
var _popup: ColorEditPopup
var _apply: OutlineApplySession
var _editing_id := -1
var _edit_original: Dictionary = {}  # pre-edit snapshot so Esc can roll the style back


func _init(autosave_delay_sec: float) -> void:
	library = OutlineStyleLibraryIO.open(_library_path())
	library.seed_default_if_empty()
	_saver = Autosaver.new(_save_library, autosave_delay_sec)
	add_child(_saver)


## Wires the Outline dock + the controller's own popup (parented under `popup_host`), then restores
## the persisted active style. Call once ctx carries the doc/selection and the dock exists.
func setup(ctx: ToolContext, panel: OutlinePanel, popup_host: Node) -> void:
	_ctx = ctx
	_apply = OutlineApplySession.new(ctx)
	_panel = panel
	_popup = ColorEditPopup.new()
	popup_host.add_child(_popup)
	_popup.color_previewed.connect(_on_color_preview)
	_popup.width_previewed.connect(_on_width_preview)
	_popup.sketch_previewed.connect(_on_sketch_preview)
	_popup.cap_previewed.connect(_on_cap_preview)
	_popup.join_previewed.connect(_on_join_preview)
	_popup.dash_previewed.connect(_on_dash_preview)
	_popup.lines_previewed.connect(_on_lines_preview)
	_popup.outline_committed.connect(_on_committed)
	_popup.outline_cancelled.connect(_on_cancelled)
	_popup.outline_delete_requested.connect(_on_delete_from_popup)
	panel.refresh(library)
	panel.style_selected.connect(_on_style_selected)
	panel.style_edit_requested.connect(open_editor)
	panel.style_delete_requested.connect(_on_delete_requested)
	panel.new_style_requested.connect(_new_style)
	var active := Settings.get_int(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_OUTLINE_STYLE, -1)
	if active != -1 and not library.has(active):
		active = -1
	set_active_style(active)


## Force any pending debounced library write now (window close).
func flush() -> void:
	_saver.flush()


## Sets `id` as the active style — resolved into ToolContext so AddShapeTool/LineTool stamp it
## onto new edges — and persists the choice.
func set_active_style(id: int) -> void:
	_ctx.outline_style = id
	var s := library.get_style(id)
	if s != null:
		_ctx.stroke_color = s.color
		_ctx.width = s.width
		_ctx.roughness = s.roughness
		_ctx.bowing = s.bowing
		_ctx.sketch_passes = s.sketch_passes
		_ctx.dash_length = s.dash_length
		_ctx.dash_gap = s.dash_gap
		_ctx.cap = s.cap
		_ctx.join = s.join
		_ctx.line_count = s.line_count
		_ctx.line_gap = s.line_gap
	else:
		_ctx.stroke_color = Color.TRANSPARENT
		_ctx.width = 1
		_ctx.roughness = 0.0
		_ctx.bowing = 0.0
		_ctx.sketch_passes = 1
		_ctx.dash_length = 0.0
		_ctx.dash_gap = 0.0
		_ctx.cap = StrokeRibbon.Cap.ROUND
		_ctx.join = StrokeRibbon.Join.ROUND
		_ctx.line_count = 1
		_ctx.line_gap = 0.0
	_panel.set_active(id)
	Settings.set_int(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_OUTLINE_STYLE, id)


## Highlights whichever style the current canvas selection (faces expanded to their boundary
## edges) actually uses, without touching the active-for-new-shapes style in ToolContext/Settings —
## purely a dock-highlight sync. A uniform style across the whole selection highlights that style's
## row; an empty selection falls back to showing the real active style again; a mixed selection (or
## any unlinked member) falls back to the "None" row, same as a single unlinked edge would.
func sync_active_from_selection(face_ids: Array[int], edge_ids: Array[int]) -> void:
	if face_ids.is_empty() and edge_ids.is_empty():
		_panel.set_active(_ctx.outline_style)
		return
	var style_id := -2  # sentinel: not yet seen
	for eid in edge_ids:
		style_id = _combine_style(style_id, _ctx.doc.edges.get_edge(eid).style)
	for fid in face_ids:
		var boundary := TopologyOps.boundary_edge_ids(_ctx.doc, fid)
		var face_style := -1
		if not boundary.is_empty():
			face_style = _ctx.doc.edges.get_edge(boundary[0]).style
		style_id = _combine_style(style_id, face_style)
	_panel.set_active(style_id if style_id != -2 else -1)


func _combine_style(acc: int, style: int) -> int:
	if acc == -2:
		return style
	return acc if acc == style else -1


## Opens the style editor popup for `id`, anchored at `at` — snapshots the original so Esc can
## roll back, then every preview tick re-resolves the style onto every edge linking to it (live,
## no document undo). Also the middle-click-a-styled-edge entry point (see the shell's router).
func open_editor(id: int, at: Vector2 = Vector2(-1, -1)) -> void:
	var s := library.get_style(id)
	if s == null:
		return
	_editing_id = id
	_edit_original = {"name": s.name, "color": s.color, "width": s.width,
		"roughness": s.roughness, "bowing": s.bowing, "sketch_passes": s.sketch_passes,
		"dash_length": s.dash_length, "dash_gap": s.dash_gap, "cap": s.cap, "join": s.join,
		"line_count": s.line_count, "line_gap": s.line_gap}
	_popup.edit_outline(s.name, s.color, s.width, s.roughness, s.bowing, s.sketch_passes,
		s.dash_length, s.dash_gap, s.cap, s.join, s.line_count, s.line_gap, at)


## A row click sets the active style AND applies it to the current selection in one undo step
## (OutlineApplySession — faces expand to their boundary edges).
func _on_style_selected(id: int) -> void:
	set_active_style(id)
	var faces := _ctx.selection.of_kind(SelectionModel.Kind.FACE)
	var edges := _ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	if _apply.begin(faces, edges, library):
		_apply.commit(id)
		DebugLog.line("[outline] applied style #%d to selection (%d faces, %d edges)" % [id, faces.size(), edges.size()])


## "New style…": adds a default-colored style straight into the (game-wide) library and opens it
## in the editor — no clone/Save step, mirrors TextureWorkspace.new_recipe's flow.
func _new_style() -> void:
	var id := library.add("New style", SettingsKeys.DEFAULT_PAINT_COLOR.darkened(0.35), 2)
	_saver.mark_dirty()
	_panel.refresh(library)
	open_editor(id)
	DebugLog.line("[outline] new style #%d" % id)


## "Delete style" in the editor popup — resolves the id being edited, then deletes it.
func _on_delete_from_popup() -> void:
	var id := _editing_id
	_editing_id = -1
	_on_delete_requested(id)


## Detaches every edge linking to `id` (keeps their last resolved stroke/width — nothing visually
## jumps) and removes it from the library, always saved immediately (not debounced). Falls back to
## the active style if it was deleted. Two triggers land here: the popup's "Delete style" button
## (via `_on_delete_from_popup`) and the dock row's own hover-reveal trash glyph (F10).
func _on_delete_requested(id: int) -> void:
	for eid in _ctx.doc.edges.ids():
		var e := _ctx.doc.edges.get_edge(eid)
		if e.style == id:
			e.style = -1
	library.remove(id)
	document_dirtied.emit()
	_ctx.doc.emit_changed()
	if _ctx.outline_style == id:
		set_active_style(-1)
	_saver.mark_dirty()
	_saver.flush()
	_panel.refresh(library)
	_panel.set_active(_ctx.outline_style)


## Live-applies a color tweak to the style being edited and re-resolves it onto every linked edge
## — no history, mirrors RecolorSession.preview.
func _on_color_preview(c: Color) -> void:
	var s := library.get_style(_editing_id)
	if s != null:
		s.color = c
		_resolve_to_edges(_editing_id)


func _on_width_preview(w: int) -> void:
	var s := library.get_style(_editing_id)
	if s != null:
		s.width = w
		_resolve_to_edges(_editing_id)


func _on_sketch_preview(roughness: float, bowing: float, passes: int) -> void:
	var s := library.get_style(_editing_id)
	if s != null:
		s.roughness = roughness
		s.bowing = bowing
		s.sketch_passes = passes
		_resolve_to_edges(_editing_id)


func _on_cap_preview(cap: int) -> void:
	var s := library.get_style(_editing_id)
	if s != null:
		s.cap = cap
		_resolve_to_edges(_editing_id)


func _on_join_preview(join: int) -> void:
	var s := library.get_style(_editing_id)
	if s != null:
		s.join = join
		_resolve_to_edges(_editing_id)


func _on_dash_preview(dash_length: float, dash_gap: float) -> void:
	var s := library.get_style(_editing_id)
	if s != null:
		s.dash_length = dash_length
		s.dash_gap = dash_gap
		_resolve_to_edges(_editing_id)


func _on_lines_preview(line_count: int, line_gap: float) -> void:
	var s := library.get_style(_editing_id)
	if s != null:
		s.line_count = line_count
		s.line_gap = line_gap
		_resolve_to_edges(_editing_id)


## Lands the style edit: finalizes name/color/width/sketch/dash/cap/join/lines, re-resolves every
## linked edge, marks both the document (cached stroke/width changed) and the library dirty. Style
## edits aren't pushed onto the document's undo stack — same as a texture recipe re-bake.
func _on_committed(name: String, c: Color, w: int, roughness: float, bowing: float, passes: int,
		dash_length: float, dash_gap: float, cap: int, join: int, line_count: int, line_gap: float) -> void:
	var id := _editing_id
	_editing_id = -1
	var s := library.get_style(id)
	if s == null:
		return
	s.name = name
	s.color = c
	s.width = w
	s.roughness = roughness
	s.bowing = bowing
	s.sketch_passes = passes
	s.dash_length = dash_length
	s.dash_gap = dash_gap
	s.cap = cap
	s.join = join
	s.line_count = line_count
	s.line_gap = line_gap
	_resolve_to_edges(id)
	document_dirtied.emit()
	_saver.mark_dirty()
	_panel.refresh(library)
	_panel.set_active(_ctx.outline_style)
	DebugLog.line("[outline] style #%d updated" % id)


## Esc: rolls the style back to its pre-edit snapshot and re-resolves linked edges back.
func _on_cancelled() -> void:
	var id := _editing_id
	_editing_id = -1
	var s := library.get_style(id)
	if s != null and not _edit_original.is_empty():
		s.name = _edit_original["name"]
		s.color = _edit_original["color"]
		s.width = _edit_original["width"]
		s.roughness = _edit_original["roughness"]
		s.bowing = _edit_original["bowing"]
		s.sketch_passes = _edit_original["sketch_passes"]
		s.dash_length = _edit_original["dash_length"]
		s.dash_gap = _edit_original["dash_gap"]
		s.cap = _edit_original["cap"]
		s.join = _edit_original["join"]
		s.line_count = _edit_original["line_count"]
		s.line_gap = _edit_original["line_gap"]
		_resolve_to_edges(id)
	_panel.refresh(library)
	_panel.set_active(_ctx.outline_style)


## Copies style `id`'s current fields onto every edge linking to it and redraws — the live link
## that makes editing a style update everywhere it's used.
func _resolve_to_edges(id: int) -> void:
	var s := library.get_style(id)
	if s == null:
		return
	for eid in _ctx.doc.edges.ids():
		var e := _ctx.doc.edges.get_edge(eid)
		if e.style == id:
			e.stroke = s.color
			e.width = s.width
			e.roughness = s.roughness
			e.bowing = s.bowing
			e.sketch_passes = s.sketch_passes
			e.dash_length = s.dash_length
			e.dash_gap = s.dash_gap
			e.cap = s.cap
			e.join = s.join
			e.line_count = s.line_count
			e.line_gap = s.line_gap
	_ctx.doc.emit_changed()
	if _ctx.outline_style == id:
		_ctx.stroke_color = s.color
		_ctx.width = s.width
		_ctx.roughness = s.roughness
		_ctx.bowing = s.bowing
		_ctx.sketch_passes = s.sketch_passes
		_ctx.dash_length = s.dash_length
		_ctx.dash_gap = s.dash_gap
		_ctx.cap = s.cap
		_ctx.join = s.join
		_ctx.line_count = s.line_count
		_ctx.line_gap = s.line_gap


## _saver's flush action.
func _save_library() -> bool:
	return OutlineStyleLibraryIO.save(library, _library_path()) == OK


func _library_path() -> String:
	return Settings.get_string(SettingsKeys.SECTION_OUTLINE, SettingsKeys.OUTLINE_LIBRARY_PATH, SettingsKeys.DEFAULT_OUTLINE_LIBRARY_PATH)
