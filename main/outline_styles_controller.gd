class_name OutlineStylesController
extends Node
## Owns the game-wide OutlineStyleLibrary + its debounced autosave, the Outline dock, and the style
## editor popup — pure template CRUD (add/edit/delete). No "active style" concept and no apply/link
## machinery here: a shape's outline is set via the Layers panel's "Set Outline" action
## (TopologyOps.apply_outline_style, a one-shot field copy driven from editor_shell), never through
## this controller. See CLAUDE.md "Outline styles".

var library: OutlineStyleLibrary

var _saver: Autosaver
var _panel: OutlinePanel
var _popup: ColorEditPopup
var _editing_id := -1


func _init(autosave_delay_sec: float) -> void:
	library = OutlineStyleLibraryIO.open(_library_path())
	library.seed_default_if_empty()
	_saver = Autosaver.new(_save_library, autosave_delay_sec)
	add_child(_saver)


## Wires the Outline dock + the controller's own popup (parented under `popup_host`).
func setup(panel: OutlinePanel, popup_host: Node) -> void:
	_panel = panel
	_popup = ColorEditPopup.new()
	popup_host.add_child(_popup)
	_popup.outline_committed.connect(_on_committed)
	_popup.outline_cancelled.connect(_on_cancelled)
	_popup.outline_delete_requested.connect(_on_delete_from_popup)
	panel.refresh(library)
	panel.style_edit_requested.connect(open_editor)
	panel.style_delete_requested.connect(_on_delete_requested)
	panel.new_style_requested.connect(_new_style)


## Force any pending debounced library write now (window close).
func flush() -> void:
	_saver.flush()


## Opens the style editor popup for `id`, anchored at `at`. Also the middle-click-a-styled-edge
## entry point historically — now superseded by the per-shape raw-stroke editor (see
## LineToolController/editor_shell._on_shape_whole_edit_requested); kept as the Outline dock's own
## edit path.
func open_editor(id: int, at: Vector2 = Vector2(-1, -1)) -> void:
	var s := library.get_style(id)
	if s == null:
		return
	_editing_id = id
	_popup.edit_outline(s.name, s.color, s.width, s.roughness, s.bowing, s.sketch_passes,
		s.dash_length, s.dash_gap, s.cap, s.join, s.line_count, s.line_gap, s.gradient_stops,
		s.gradient_tip_fade, at)


## "New style…": adds a default-colored style straight into the (game-wide) library and opens it
## in the editor — no clone/Save step, mirrors TextureWorkspace.new_recipe's flow.
func _new_style() -> void:
	var id := library.add("New style", SettingsKeys.DEFAULT_PAINT_COLOR.darkened(0.35), 0.1)
	_saver.mark_dirty()
	_panel.refresh(library)
	open_editor(id)
	DebugLog.line("[outline] new style #%d" % id)


## "Delete style" in the editor popup — resolves the id being edited, then deletes it.
func _on_delete_from_popup() -> void:
	var id := _editing_id
	_editing_id = -1
	_on_delete_requested(id)


## Removes a template from the library, always saved immediately (not debounced). Two triggers
## land here: the popup's "Delete style" button (via `_on_delete_from_popup`) and the dock row's own
## hover-reveal trash glyph (F10). No edges reference a template by id anymore (see class doc), so
## there's nothing to unlink — this purely removes the library entry.
func _on_delete_requested(id: int) -> void:
	library.remove(id)
	_saver.mark_dirty()
	_saver.flush()
	_panel.refresh(library)


## Lands the style edit: finalizes name/color/width/sketch/dash/cap/join/lines and marks the
## library dirty. Not pushed onto the document's undo stack — a template isn't part of any document.
func _on_committed(name: String, c: Color, w: float, roughness: float, bowing: float, passes: int,
		dash_length: float, dash_gap: float, cap: int, join: int, line_count: int, line_gap: float,
		gradient_stops: Array[FaceGradient.Stop], gradient_tip_fade: bool) -> void:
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
	s.gradient_stops = FaceGradient.clone_stops(gradient_stops)
	s.gradient_tip_fade = gradient_tip_fade
	_saver.mark_dirty()
	_panel.refresh(library)
	DebugLog.line("[outline] style #%d updated" % id)


## Esc: nothing was mutated during preview (no more live-resolve-to-edges), so there's nothing to
## roll back — just clear the editing marker.
func _on_cancelled() -> void:
	_editing_id = -1


## _saver's flush action.
func _save_library() -> bool:
	return OutlineStyleLibraryIO.save(library, _library_path()) == OK


func _library_path() -> String:
	return Settings.get_string(SettingsKeys.SECTION_OUTLINE, SettingsKeys.OUTLINE_LIBRARY_PATH, SettingsKeys.DEFAULT_OUTLINE_LIBRARY_PATH)
