class_name ShellViewPrefs
extends RefCounted
## The persisted View settings: seeding the canvas and the View Options panel at boot, the panel's toggles and the keyboard
## counterparts (Alt+1/2/3/5), the tile-grid scale picker, Center View and the tiling preview. A friend of EditorShell.

## Wheel notches one Ctrl+= / Ctrl+- press zooms: a key press is a bigger step than a single wheel click.
const KEY_ZOOM_NOTCHES := 3

var _shell: EditorShell


func _init(owner: EditorShell) -> void:
	_shell = owner


## Seeds the canvas and the View Options panel from the persisted tile-grid and view settings.
func apply() -> void:
	var tile_grid_on := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_ENABLED, SettingsKeys.DEFAULT_TILE_GRID_ENABLED)
	var tile_grid_scale := Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_SCALE, SettingsKeys.DEFAULT_TILE_GRID_SCALE)
	_shell._canvas.guides.set_tile_grid(tile_grid_on, tile_grid_scale)

	var view_show_grid := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_GRID, SettingsKeys.DEFAULT_VIEW_SHOW_GRID)
	var view_show_edges := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_EDGES, SettingsKeys.DEFAULT_VIEW_SHOW_EDGES)
	var view_show_vertices := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_VERTICES, SettingsKeys.DEFAULT_VIEW_SHOW_VERTICES)
	var view_show_curve_handles := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_CURVE_HANDLES, SettingsKeys.DEFAULT_VIEW_SHOW_CURVE_HANDLES)
	var view_show_decimal_grid := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_DECIMAL_GRID, SettingsKeys.DEFAULT_VIEW_SHOW_DECIMAL_GRID)
	var view_show_seams := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_SEAMS, SettingsKeys.DEFAULT_VIEW_SHOW_SEAMS)
	_shell._canvas.set_pref_grid(view_show_grid)
	_shell._canvas.set_pref_edges(view_show_edges)
	_shell._canvas.set_pref_vertices(view_show_vertices)
	_shell._canvas.set_pref_curve_handles(view_show_curve_handles)
	_shell._canvas.set_pref_decimal_grid(view_show_decimal_grid)
	_shell._canvas.set_pref_seams(view_show_seams)

	_shell._view_options = _shell._toolbar.view_options()
	_shell._view_options.set_state(view_show_grid, view_show_edges, view_show_vertices, view_show_curve_handles, tile_grid_on, view_show_decimal_grid, view_show_seams)
	_shell._view_options.option_toggled.connect(on_option_toggled)
	_shell._view_options.tile_grid_scale_requested.connect(open_tile_grid_popup)


## T toggles the seamless-tiling preview (8 faint wrapped copies of the art around the tile).
func toggle_tiling() -> void:
	var on := _shell._canvas.toggle_tiling_preview()
	_shell._status.set_tiling(on)
	DebugLog.line("[view] tiling preview %s" % ("on" if on else "off"))


## Right-click on the View Options panel's Tile Grid button: pop the fixed-scale picker next to it.
func open_tile_grid_popup(global_rect: Rect2) -> void:
	_shell._tile_grid_popup.open_near(global_rect)


## A pick from the tile-grid scale picker sets the highlighted size and turns the overlay on.
func on_tile_grid_scale_chosen(cells: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_SCALE, cells)
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_ENABLED, true)
	_shell._view_options.set_tile_grid_active(true)
	_shell._canvas.guides.set_tile_grid(true, cells)


## Recenter the camera on the artwork's content bounding box, keeping the current zoom.
func center_view() -> void:
	_shell._canvas.center_on_content(_shell._canvas_host.size)
	DebugLog.line("[view] center zoom=%s" % DebugLog.num(_shell._canvas.get_zoom()))


## Ctrl+0: the initial framing again (a bounded asset fits its extent, a freeform one its content), zoom included.
func fit_view() -> void:
	_shell._canvas.frame_default_view(_shell._canvas_host.size)
	DebugLog.line("[view] fit zoom=%s" % DebugLog.num(_shell._canvas.get_zoom()))


## F: frames the selection (its vertices' bounding box) with a 1-cell margin, the tighter axis wins.
func frame_selection() -> void:
	if _shell._selection.is_empty():
		_shell._status.set_action_error("Frame selection: nothing selected")
		return
	var rect: Rect2 = _shell._commands.selection_bounds()
	_shell._canvas.frame_rect(_shell._canvas_host.size, rect)
	DebugLog.line("[view] frame selection zoom=%s" % DebugLog.num(_shell._canvas.get_zoom()))


## Ctrl+= / Ctrl+-: one wheel notch per call toward the canvas centre (`CanvasInput.WHEEL_ZOOM_STEP`, the wheel's own step).
func zoom_step(notches: int) -> void:
	_shell._canvas.zoom_at(_shell._canvas.size * 0.5, pow(CanvasInput.WHEEL_ZOOM_STEP, notches * KEY_ZOOM_NOTCHES))


## View Options panel toggle — persists the pref and applies it to the canvas immediately.
func on_option_toggled(option: int, on: bool) -> void:
	match option:
		ViewOptionsPanel.Option.GRID:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_GRID, on)
			_shell._canvas.set_pref_grid(on)
		ViewOptionsPanel.Option.EDGES:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_EDGES, on)
			_shell._canvas.set_pref_edges(on)
		ViewOptionsPanel.Option.VERTICES:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_VERTICES, on)
			_shell._canvas.set_pref_vertices(on)
		ViewOptionsPanel.Option.CURVE_HANDLES:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_CURVE_HANDLES, on)
			_shell._canvas.set_pref_curve_handles(on)
		ViewOptionsPanel.Option.TILE_GRID:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_ENABLED, on)
			_shell._canvas.guides.set_tile_grid(on, _shell._canvas.guides.tile_grid_scale())
			DebugLog.line("[view] tile grid %s" % ("on" if on else "off"))
		ViewOptionsPanel.Option.DECIMAL_GRID:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_DECIMAL_GRID, on)
			_shell._canvas.set_pref_decimal_grid(on)
		ViewOptionsPanel.Option.SEAMS:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_SEAMS, on)
			_shell._canvas.set_pref_seams(on)
			DebugLog.line("[view] seams %s" % ("on" if on else "dim"))


## Keyboard counterpart (Alt+1/2/3/5, VIEW_SHOW_*) of a View Options click: same persist + apply path, then resyncs the
## panel silently (`set_state` does not re-emit).
func toggle_option(option: int) -> void:
	on_option_toggled(option, not current_option(option))
	_shell._view_options.set_state(_shell._canvas.is_pref_grid(), _shell._canvas.is_pref_edges(),
		_shell._canvas.is_pref_vertices(), _shell._canvas.is_pref_curve_handles(), _shell._canvas.guides.is_tile_grid(),
		_shell._canvas.is_pref_decimal_grid(), _shell._canvas.is_pref_seams())


func current_option(option: int) -> bool:
	match option:
		ViewOptionsPanel.Option.GRID: return _shell._canvas.is_pref_grid()
		ViewOptionsPanel.Option.EDGES: return _shell._canvas.is_pref_edges()
		ViewOptionsPanel.Option.VERTICES: return _shell._canvas.is_pref_vertices()
		ViewOptionsPanel.Option.CURVE_HANDLES: return _shell._canvas.is_pref_curve_handles()
		ViewOptionsPanel.Option.TILE_GRID: return _shell._canvas.guides.is_tile_grid()
		ViewOptionsPanel.Option.DECIMAL_GRID: return _shell._canvas.is_pref_decimal_grid()
		ViewOptionsPanel.Option.SEAMS: return _shell._canvas.is_pref_seams()
	return false
