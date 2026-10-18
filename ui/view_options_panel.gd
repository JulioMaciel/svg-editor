class_name ViewOptionsPanel
extends GridContainer
## Small grid of compact icon-only toggle buttons docked at the bottom of the left ToolBar (it used to
## float in the canvas's top-right corner): view-only display prefs (grid / edges / compound seams /
## vertices / curve handles / tile and decimal grids) — independent of the active tool, persisted via
## Settings by the caller (see ShellLayout.build_draw_view / ShellViewPrefs.on_option_toggled). Built entirely
## in _init() (no .tscn) rather than _ready() — ToolBar owns the instance and the shell wires set_state()
## into it while the whole UI is still a detached (not-yet-in-tree) subtree during boot, and _ready()
## wouldn't have fired yet at that point (same reason ToolBar's analogous setters null-guard their
## _ready()-built controls; _init() sidesteps the whole class of bug).

enum Option { GRID, EDGES, VERTICES, CURVE_HANDLES, TILE_GRID, DECIMAL_GRID, SEAMS }

signal option_toggled(option: int, on: bool)  # option is an Option value
signal tile_grid_scale_requested(global_rect: Rect2)  ## right-click on Tile Grid -> open the scale picker

const COLUMNS := 4
const BTN_SIZE := Vector2(20, 24)  # minimum: the buttons expand to share the toolbar column's width
const _ORDER: Array[int] = [Option.GRID, Option.EDGES, Option.SEAMS, Option.VERTICES, Option.CURVE_HANDLES, Option.TILE_GRID, Option.DECIMAL_GRID]
const _TOOLTIP := {
	Option.GRID: "Show grid",
	Option.EDGES: "Show edges",
	Option.SEAMS: "Show compound seams in the edge wireframe · off: dimmed (the cut lines a shape's hole-free pieces share)",
	Option.VERTICES: "Show vertex handles",
	Option.CURVE_HANDLES: "Show curve handles",
	Option.TILE_GRID: "Show tile-boundary guide lines · right-click to pick tile size",
	Option.DECIMAL_GRID: "Show 0.1-cell decimal sub-grid while editing",
}

## Option -> the rebindable action that toggles it (tooltips name the live key).
const _ACTION := {
	Option.GRID: ShortcutActions.VIEW_SHOW_GRID,
	Option.EDGES: ShortcutActions.VIEW_SHOW_EDGES,
	Option.SEAMS: ShortcutActions.VIEW_SHOW_SEAMS,
	Option.VERTICES: ShortcutActions.VIEW_SHOW_VERTICES,
	Option.CURVE_HANDLES: ShortcutActions.VIEW_SHOW_CURVE_HANDLES,
	Option.TILE_GRID: ShortcutActions.VIEW_SHOW_TILE_GRID,
	Option.DECIMAL_GRID: ShortcutActions.VIEW_SHOW_DECIMAL_GRID,
}

var _buttons: Dictionary = {}  # Option -> Button


func _init() -> void:
	columns = COLUMNS
	add_theme_constant_override(&"h_separation", 2)
	add_theme_constant_override(&"v_separation", 2)
	for opt in _ORDER:
		var b := _make_button(opt)
		_buttons[opt] = b
		add_child(b)


## Seeds initial toggle states (from Settings) without emitting option_toggled.
func set_state(show_grid: bool, show_edges: bool, show_vertices: bool, show_curve_handles: bool, tile_grid_on: bool, decimal_grid_on: bool, show_seams: bool) -> void:
	_set_pressed_silent(Option.GRID, show_grid)
	_set_pressed_silent(Option.EDGES, show_edges)
	_set_pressed_silent(Option.SEAMS, show_seams)
	_set_pressed_silent(Option.VERTICES, show_vertices)
	_set_pressed_silent(Option.CURVE_HANDLES, show_curve_handles)
	_set_pressed_silent(Option.TILE_GRID, tile_grid_on)
	_set_pressed_silent(Option.DECIMAL_GRID, decimal_grid_on)


## Resyncs just the Tile Grid button's pressed look (e.g. after picking a scale from the popup),
## without disturbing the other four toggles the way a full set_state call would require restating.
func set_tile_grid_active(on: bool) -> void:
	_set_pressed_silent(Option.TILE_GRID, on)


func _set_pressed_silent(opt: int, on: bool) -> void:
	var b: Button = _buttons[opt]
	b.set_pressed_no_signal(on)


## Test seam: the toggle Button for a given Option, so tests can drive/inspect it directly.
func button_for(opt: int) -> Button:
	return _buttons[opt]


## After a rebind (and at boot): each tooltip names the key currently bound to its toggle.
func refresh_keys(shortcuts: ShortcutMap) -> void:
	for opt: int in _buttons:
		var keys := shortcuts.display_strings(_ACTION[opt])
		var b: Button = _buttons[opt]
		b.tooltip_text = _TOOLTIP[opt] if keys.is_empty() else "%s  [%s]" % [_TOOLTIP[opt], " / ".join(keys)]


func _make_button(opt: int) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.custom_minimum_size = BTN_SIZE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = _TOOLTIP[opt]
	b.add_theme_stylebox_override(&"pressed", ThemeProvider.make_tool_active_style())
	b.add_theme_stylebox_override(&"hover_pressed", ThemeProvider.make_tool_active_style())
	b.toggled.connect(func(on: bool) -> void:
		option_toggled.emit(opt, on)
		b.queue_redraw())
	if opt == Option.TILE_GRID:
		b.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
				tile_grid_scale_requested.emit(b.get_global_rect())
				b.accept_event())
	var glyph := _Glyph.new()
	glyph.option = opt
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(glyph)
	return b


## Draw-only child: paints the glyph, tinted by the parent button's pressed state. Same idiom as
## ToolButton._Glyph, at a smaller radius for this compact size.
class _Glyph extends Control:
	var option: int = ViewOptionsPanel.Option.GRID

	func _draw() -> void:
		var parent := get_parent() as Button
		var active := parent != null and parent.button_pressed
		var col := ThemeProvider.COLOR_TEXT_BRIGHT if active else ThemeProvider.COLOR_TEXT
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.29  # scales with the small, column-width button
		match option:
			ViewOptionsPanel.Option.GRID:
				draw_rect(Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), col, false, 1.5)
				draw_line(c + Vector2(-r, 0.0), c + Vector2(r, 0.0), col, 1.5)
				draw_line(c + Vector2(0.0, -r), c + Vector2(0.0, r), col, 1.5)
			ViewOptionsPanel.Option.EDGES:
				var a := c + Vector2(-r, r * 0.8)
				var b := c + Vector2(r, -r * 0.8)
				draw_line(a, b, col, 2.0)
				draw_circle(a, 2.0, col)
				draw_circle(b, 2.0, col)
			ViewOptionsPanel.Option.SEAMS:
				# A square split by a dashed cut line -- one shape of two pieces, the seam between them.
				draw_rect(Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), col, false, 1.5)
				for k in 3:
					var y0 := -r + r * 2.0 * (float(k) + 0.2) / 3.0
					draw_line(c + Vector2(0.0, y0), c + Vector2(0.0, y0 + r * 2.0 * 0.6 / 3.0), col, 1.5)
			ViewOptionsPanel.Option.VERTICES:
				draw_circle(c, 4.0, col)
			ViewOptionsPanel.Option.CURVE_HANDLES:
				var p0 := c + Vector2(-r, r * 0.6)
				var p2 := c + Vector2(r, r * 0.6)
				var ctrl := c + Vector2(0.0, -r * 0.8)
				var pts := PackedVector2Array()
				var n := 12
				for i in n + 1:
					var t := float(i) / float(n)
					pts.append(p0.lerp(ctrl, t).lerp(ctrl.lerp(p2, t), t))
				draw_polyline(pts, col, 2.0)
				draw_circle(ctrl, 2.0, col)
			ViewOptionsPanel.Option.TILE_GRID:
				# 2x2 array of separated small squares -- reads as "repeating tiles", structurally
				# distinct from GRID's single square+crosshair (one cell, not four discrete ones).
				var s := r * 0.7
				var gap := 2.0
				for dx in [-1.0, 1.0]:
					for dy in [-1.0, 1.0]:
						var tl := c + Vector2(dx, dy) * (s * 0.5 + gap * 0.5) - Vector2(s, s) * 0.5
						draw_rect(Rect2(tl, Vector2(s, s)), col, false, 1.5)
			ViewOptionsPanel.Option.DECIMAL_GRID:
				# Same square outline as GRID, but 4 small dots at the quarter-positions instead of
				# a crosshair -- reads as "subdivided/decimal grid", distinct from GRID's crosshair
				# and TILE_GRID's 4 separated squares.
				draw_rect(Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), col, false, 1.5)
				for dx in [-0.5, 0.5]:
					for dy in [-0.5, 0.5]:
						draw_circle(c + Vector2(dx, dy) * r, 1.3, col)
