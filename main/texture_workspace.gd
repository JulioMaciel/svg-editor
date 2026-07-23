class_name TextureWorkspace
extends Node
## Owns everything texture-recipe-shaped on behalf of the shell (SRP: the shell keeps only the
## ribbon view-switch): the game-wide TextureLibrary + its debounced autosave, the TextureBaker,
## the recipe open in the graph editor, and the wiring/sync of the TWO TexturePanel docks (the
## Draw view's paint-picker and the Textures view's edit-picker) that previously had every call
## and connect duplicated in the shell. Downward calls into the panels/graph, upward signals only.

signal repaint_needed  # a recipe's pixels/registry changed — canvas faces + preview are stale
signal open_requested  # a recipe was opened for editing — the shell should show the Textures view
signal paint_color_selected(color: Color)  # Draw-dock row click, Paint mode: paint with this marker color
signal recipe_deleted(id: int)  # a recipe was removed — the shell should unlink it from the open document's faces

# Fixed palette tried in order for a freshly-created recipe's starting marker color — `add()`
# needs *some* color and the user can immediately repick via the field row anyway.
const _NEW_RECIPE_PALETTE: Array[Color] = [
	Color(0.5, 0.5, 0.5), Color(0.8, 0.2, 0.2), Color(0.2, 0.8, 0.2), Color(0.2, 0.2, 0.8),
	Color(0.8, 0.8, 0.2), Color(0.8, 0.2, 0.8), Color(0.2, 0.8, 0.8), Color(0.6, 0.4, 0.2),
]

var library: TextureLibrary
var baker: TextureBaker

var _saver: Autosaver
var _panel: TexturePanel  # Draw view's dock — row click picks the paint color (or links a pattern, in Pattern mode)
var _dock: TexturePanel  # Textures view's dock — row click loads the recipe for editing
var _graph: TextureGraphEditor
var _editing_id := -1
var _ctx: ToolContext  # set via set_context — needed to tell Paint mode from Pattern mode on a Draw-dock row click


func _init(autosave_delay_sec: float) -> void:
	baker = TextureBaker.new()
	add_child(baker)
	library = TextureLibraryIO.open(_library_path())
	_saver = Autosaver.new(_save_library, autosave_delay_sec)
	add_child(_saver)


## Wires both recipe docks + the graph editor (created by the shell's UI build) to this workspace.
func attach_ui(panel: TexturePanel, dock: TexturePanel, graph: TextureGraphEditor) -> void:
	_panel = panel
	_dock = dock
	_graph = graph
	for p: TexturePanel in [panel, dock]:
		p.set_baker(baker)
		p.refresh(library)
		p.recipe_edit_requested.connect(edit_recipe)
		p.recipe_delete_requested.connect(_on_delete_requested)
		p.recipe_rename_requested.connect(_on_rename)
		p.new_texture_requested.connect(new_recipe)
		p.display_settings_changed.connect(_on_display_settings_changed)
	panel.set_active(Settings.get_int(SettingsKeys.SECTION_TEXTURE, SettingsKeys.TEXTURE_ACTIVE_RECIPE, -1))
	panel.recipe_selected.connect(_on_recipe_selected)
	dock.recipe_selected.connect(edit_recipe)
	var columns := Settings.get_int(SettingsKeys.SECTION_TEXTURE, SettingsKeys.TEXTURE_PANEL_COLUMNS, SettingsKeys.DEFAULT_TEXTURE_PANEL_COLUMNS)
	var size := Settings.get_int(SettingsKeys.SECTION_TEXTURE, SettingsKeys.TEXTURE_PANEL_SIZE, SettingsKeys.DEFAULT_TEXTURE_PANEL_SIZE)
	panel.set_display_settings(columns, size)
	dock.set_display_settings(columns, size)
	graph.changed.connect(_on_graph_changed)
	graph.layout_changed.connect(_on_layout_changed)


## Wires the shared ToolContext so a Draw-dock row click can tell Paint mode ("pick this marker
## color") from Pattern mode ("link this recipe, tint separately") apart — see _on_recipe_selected.
## Restores the last-active pattern-link recipe from Settings, mirroring how the toolbar's own
## swatch/gradient template are seeded at boot.
func set_context(ctx: ToolContext) -> void:
	_ctx = ctx
	_ctx.pattern_recipe = Settings.get_int(SettingsKeys.SECTION_TEXTURE, SettingsKeys.TEXTURE_ACTIVE_PATTERN_RECIPE, -1)


func has_open_recipe() -> bool:
	return _editing_id != -1


## Force any pending debounced library write now (window close).
func flush() -> void:
	_saver.flush()


## Loads `id` into the embedded graph editor and asks the shell for the Textures workspace — used
## by both docks' row-click/✎ and by new_recipe.
func edit_recipe(id: int) -> void:
	var r := library.get_recipe(id)
	if r == null:
		return
	_editing_id = id
	_graph.load_recipe(r, library, baker)
	_dock.set_active(id)
	open_requested.emit()


## "New texture…" (from either dock): adds a blank draft straight into the (game-wide) library —
## a bare UV -> Output skeleton — and opens it for editing. No clone/Save step; the recipe is live
## in the library from the moment it's created.
func new_recipe() -> void:
	var id := library.add("New texture", _free_marker_color(), 32.0)
	var r := library.get_recipe(id)
	r.graph.add_node(TextureNodeTypes.TYPE_UV, {}, Vector2(60, 160))
	r.graph.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, Vector2(380, 160))
	_saver.mark_dirty()
	_refresh_docks()
	edit_recipe(id)
	DebugLog.line("[texture] new recipe #%d" % id)


## Selecting a recipe in the Draw dock means different things depending on the active paint mode:
## in Pattern mode it links this recipe as the "paint next" hand-painted-texture template, leaving
## ctx.color (the separately-chosen tint) untouched; otherwise (Paint mode) it just picks the
## recipe's marker color to paint with, unchanged from before Pattern mode existed — PaintTool and
## AddShapeTool already paint with ctx.color unmodified, so no tool-side change was ever needed.
func _on_recipe_selected(id: int) -> void:
	var r := library.get_recipe(id)
	if r == null:
		return
	if _ctx != null and _ctx.paint_mode == PaintTool.PaintMode.PATTERN:
		_ctx.pattern_recipe = id
		_panel.set_active(id)
		Settings.set_int(SettingsKeys.SECTION_TEXTURE, SettingsKeys.TEXTURE_ACTIVE_PATTERN_RECIPE, id)
		DebugLog.line("[texture] active pattern recipe -> %s" % r.name)
		return
	paint_color_selected.emit(r.marker_color)
	_panel.set_active(id)
	Settings.set_int(SettingsKeys.SECTION_TEXTURE, SettingsKeys.TEXTURE_ACTIVE_RECIPE, id)
	DebugLog.line("[texture] active recipe -> %s" % r.name)


## TextureGraphEditor.changed: a node/param/field edit landed on the live library recipe — re-bake,
## refresh both recipe docks (name/marker swatch may have changed), and let the shell repaint any
## canvas face using this marker; schedule the debounced library write.
func _on_graph_changed(id: int) -> void:
	baker.invalidate(id)
	_refresh_docks()
	_saver.mark_dirty()
	repaint_needed.emit()


## Only node positions moved — no pixel-visible change, so just debounce-autosave.
func _on_layout_changed(_id: int) -> void:
	_saver.mark_dirty()


## Double-click rename on either dock row — also nudges the graph editor's own name field if the
## renamed recipe happens to be the one currently loaded there.
func _on_rename(id: int, new_name: String) -> void:
	var r := library.get_recipe(id)
	if r == null:
		return
	r.name = new_name
	_saver.mark_dirty()
	_refresh_docks()
	if _editing_id == id:
		_graph.load_recipe(r, library, baker)
	DebugLog.line("[texture] recipe #%d renamed -> %s" % [id, new_name])


## ✕ on a recipe row deletes it outright — always saved immediately (not debounced). If the deleted
## recipe is the one open in the graph editor, the editor drops back to its empty state rather than
## going on editing an orphaned object.
func _on_delete_requested(id: int) -> void:
	library.remove(id)
	baker.invalidate(id)
	if _editing_id == id:
		_editing_id = -1
		_graph.clear()
	_saver.mark_dirty()
	_saver.flush()
	_refresh_docks()
	repaint_needed.emit()
	recipe_deleted.emit(id)


## Both docks share one display mode — persist it and sync the sibling panel.
func _on_display_settings_changed(columns: int, size: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_TEXTURE, SettingsKeys.TEXTURE_PANEL_COLUMNS, columns)
	Settings.set_int(SettingsKeys.SECTION_TEXTURE, SettingsKeys.TEXTURE_PANEL_SIZE, size)
	_panel.set_display_settings(columns, size)
	_dock.set_display_settings(columns, size)


func _refresh_docks() -> void:
	_panel.refresh(library)
	_dock.refresh(library)


func _free_marker_color() -> Color:
	for c in _NEW_RECIPE_PALETTE:
		if library.is_marker_available(c):
			return c
	var c := Color(randf(), randf(), randf())  # palette exhausted (unlikely) — hunt for a free spot
	while not library.is_marker_available(c):
		c = Color(randf(), randf(), randf())
	return c


## _saver's flush action.
func _save_library() -> bool:
	return TextureLibraryIO.save(library, _library_path()) == OK


func _library_path() -> String:
	return Settings.get_string(SettingsKeys.SECTION_TEXTURE, SettingsKeys.TEXTURE_LIBRARY_PATH, SettingsKeys.DEFAULT_TEXTURE_LIBRARY_PATH)
