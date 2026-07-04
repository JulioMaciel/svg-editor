class_name BorderStylesController
extends Node
## Owns everything border-style-shaped on behalf of the shell (mirrors TextureWorkspace): the
## game-wide BorderStyleLibrary + its debounced autosave, the active style (resolved into
## ToolContext for new shapes/lines), apply-to-selection, and the style editor popup — its OWN
## ColorEditPopup instance, only ever opened in edit_border mode, so the shell's shared popup no
## longer demuxes border edits from recolors/gradient stops. See CLAUDE.md "Border styles".

signal document_dirtied  # resolved stroke fields changed on the document's edges — autosave it

var library: BorderStyleLibrary

var _ctx: ToolContext
var _saver: Autosaver
var _panel: BordersPanel
var _popup: ColorEditPopup
var _apply: BorderApplySession
var _editing_id := -1
var _edit_original: Dictionary = {}  # pre-edit snapshot so Esc can roll the style back
var _texture_library: TextureLibrary
var _texture_baker: TextureBaker


func _init(autosave_delay_sec: float) -> void:
	library = BorderStyleLibraryIO.open(_library_path())
	library.seed_default_if_empty()
	_saver = Autosaver.new(_save_library, autosave_delay_sec)
	add_child(_saver)


## Wires the Borders dock + the controller's own popup (parented under `popup_host`), then restores
## the persisted active style. Call once ctx carries the doc/selection and the dock exists.
## `texture_library`/`texture_baker` (the game-wide Texturized-colors resources) let the popup show
## a texture-recipe swatch picker and the dock preview bake a matched recipe's pattern.
func setup(ctx: ToolContext, panel: BordersPanel, popup_host: Node,
		texture_library: TextureLibrary = null, texture_baker: TextureBaker = null) -> void:
	_ctx = ctx
	_apply = BorderApplySession.new(ctx)
	_panel = panel
	_texture_library = texture_library
	_texture_baker = texture_baker
	_popup = ColorEditPopup.new()
	popup_host.add_child(_popup)
	_popup.color_previewed.connect(_on_color_preview)
	_popup.width_previewed.connect(_on_width_preview)
	_popup.sketch_previewed.connect(_on_sketch_preview)
	_popup.cap_previewed.connect(_on_cap_preview)
	_popup.join_previewed.connect(_on_join_preview)
	_popup.dash_previewed.connect(_on_dash_preview)
	_popup.lines_previewed.connect(_on_lines_preview)
	_popup.border_committed.connect(_on_committed)
	_popup.border_cancelled.connect(_on_cancelled)
	_popup.border_delete_requested.connect(_on_delete_from_popup)
	_popup.set_texture_resolver(_texture_library, _texture_baker)
	_panel.set_texture_resolver(_texture_library, _texture_baker)
	panel.refresh(library)
	panel.style_selected.connect(_on_style_selected)
	panel.style_edit_requested.connect(open_editor)
	panel.new_style_requested.connect(_new_style)
	var active := Settings.get_int(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_BORDER_STYLE, -1)
	if active != -1 and not library.has(active):
		active = -1
	set_active_style(active)


## Force any pending debounced library write now (window close).
func flush() -> void:
	_saver.flush()


## Sets `id` as the active style — resolved into ToolContext so AddShapeTool/LineTool stamp it
## onto new edges — and persists the choice.
func set_active_style(id: int) -> void:
	_ctx.border_style = id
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
	Settings.set_int(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_BORDER_STYLE, id)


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
	_popup.edit_border(s.name, s.color, s.width, s.roughness, s.bowing, s.sketch_passes,
		s.dash_length, s.dash_gap, s.cap, s.join, s.line_count, s.line_gap, at)


## A row click sets the active style AND applies it to the current selection in one undo step
## (BorderApplySession — faces expand to their boundary edges).
func _on_style_selected(id: int) -> void:
	set_active_style(id)
	var faces := _ctx.selection.of_kind(SelectionModel.Kind.FACE)
	var edges := _ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	if _apply.begin(faces, edges, library):
		_apply.commit(id)
		DebugLog.line("[border] applied style #%d to selection (%d faces, %d edges)" % [id, faces.size(), edges.size()])


## "New style…": adds a default-colored style straight into the (game-wide) library and opens it
## in the editor — no clone/Save step, mirrors TextureWorkspace.new_recipe's flow.
func _new_style() -> void:
	var id := library.add("New style", SettingsKeys.DEFAULT_PAINT_COLOR.darkened(0.35), 2)
	_saver.mark_dirty()
	_panel.refresh(library)
	open_editor(id)
	DebugLog.line("[border] new style #%d" % id)


## "Delete style" in the editor popup — resolves the id being edited, then deletes it.
func _on_delete_from_popup() -> void:
	var id := _editing_id
	_editing_id = -1
	_on_delete_requested(id)


## Detaches every edge linking to `id` (keeps their last resolved stroke/width — nothing visually
## jumps) and removes it from the library, always saved immediately (not debounced). Falls back to
## the active style if it was deleted.
func _on_delete_requested(id: int) -> void:
	for eid in _ctx.doc.edges.ids():
		var e := _ctx.doc.edges.get_edge(eid)
		if e.style == id:
			e.style = -1
	library.remove(id)
	document_dirtied.emit()
	_ctx.doc.emit_changed()
	if _ctx.border_style == id:
		set_active_style(-1)
	_saver.mark_dirty()
	_saver.flush()
	_panel.refresh(library)
	_panel.set_active(_ctx.border_style)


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
	_panel.set_active(_ctx.border_style)
	DebugLog.line("[border] style #%d updated" % id)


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
	_panel.set_active(_ctx.border_style)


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
	if _ctx.border_style == id:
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
	return BorderStyleLibraryIO.save(library, _library_path()) == OK


func _library_path() -> String:
	return Settings.get_string(SettingsKeys.SECTION_BORDER, SettingsKeys.BORDER_LIBRARY_PATH, SettingsKeys.DEFAULT_BORDER_LIBRARY_PATH)
