class_name ViewOptionsPanel
extends PanelContainer
## Small floating overlay docked in the canvas's top-right corner: compact icon-only toggle
## buttons for view-only display prefs (grid / edges / vertices / curve handles) — independent of
## the active tool, persisted via Settings by the caller (see editor_shell._build_draw_view /
## _on_view_option_toggled). Built entirely in _init() (no .tscn) rather than _ready() — the shell
## wires set_state() into this panel while it's still part of a detached (not-yet-in-tree) subtree
## during boot, and _ready() wouldn't have fired yet at that point (same reason ToolBar's analogous
## setters null-guard their _ready()-built controls; _init() sidesteps the whole class of bug).

enum Option { GRID, EDGES, VERTICES, CURVE_HANDLES, TILE_GRID, GRADIENT_ANGLE_SNAP, DECIMAL_GRID }

signal option_toggled(option: int, on: bool)  # option is an Option value
signal tile_grid_scale_requested(global_rect: Rect2)  ## right-click on Tile Grid -> open the scale picker

const BTN_SIZE := Vector2(28, 28)
const _ORDER: Array[int] = [Option.GRID, Option.EDGES, Option.VERTICES, Option.CURVE_HANDLES, Option.TILE_GRID, Option.GRADIENT_ANGLE_SNAP, Option.DECIMAL_GRID]
const _TOOLTIP := {
	Option.GRID: "Show grid",
	Option.EDGES: "Show edges",
	Option.VERTICES: "Show vertex handles",
	Option.CURVE_HANDLES: "Show curve handles",
	Option.TILE_GRID: "Show tile-boundary guide lines · right-click to pick tile size",
	Option.GRADIENT_ANGLE_SNAP: "Snap gradient handle angle to 15°",
	Option.DECIMAL_GRID: "Show 0.1-cell decimal sub-grid while editing",
}

var _buttons: Dictionary = {}  # Option -> Button
var _hb: HBoxContainer


func _init() -> void:
	add_theme_stylebox_override(&"panel", ThemeProvider.make_floating_panel_style())
	_hb = HBoxContainer.new()
	_hb.add_theme_constant_override(&"separation", 4)
	add_child(_hb)
	for opt in _ORDER:
		var b := _make_button(opt)
		_buttons[opt] = b
		_hb.add_child(b)


## Anchors to the parent's top-right corner, `margin` px in from both edges. Computed by hand
## (anchor_left/right pinned to 1.0, offsets derived purely from this panel's own `size`) rather
## than via `set_anchors_and_offsets_preset(..., PRESET_MODE_KEEP_SIZE, ...)` — that helper reads
## `get_parent_area_size()` to bake its offsets, and editor_shell calls this while the panel still
## has no parent at all (during boot, before `_canvas_host.add_child`), so it silently baked a
## fixed, wrong position from a bogus parent-size reading that never self-corrects once actually
## parented (the offset is a fixed pixel delta, not re-derived later) — the panel rendered ~12px
## further right than intended, overlapping the right dock.
##
## `size` is computed from `_hb`'s minimum size plus the "panel" stylebox's own minimum size
## (its content margins), NOT from `get_combined_minimum_size()` on self: that under-reports by
## exactly the panel stylebox's margins here, because a PanelContainer's cached combined-minimum-
## size doesn't yet reflect the `add_theme_stylebox_override` call from _init() at this synchronous
## point (the cache only refreshes on a later notification) — same off-tree-timing family of bug as
## above, one layer deeper. A StyleBox's own `get_minimum_size()` is a pure resource calculation,
## immune to that caching lag.
func anchor_top_right(margin: float = 8.0) -> void:
	var panel_margin := get_theme_stylebox(&"panel").get_minimum_size()
	size = _hb.get_combined_minimum_size() + panel_margin
	anchor_left = 1.0
	anchor_top = 0.0
	anchor_right = 1.0
	anchor_bottom = 0.0
	offset_right = -margin
	offset_left = -margin - size.x
	offset_top = margin
	offset_bottom = margin + size.y


## Seeds initial toggle states (from Settings) without emitting option_toggled.
func set_state(show_grid: bool, show_edges: bool, show_vertices: bool, show_curve_handles: bool, tile_grid_on: bool, gradient_angle_snap_on: bool, decimal_grid_on: bool) -> void:
	_set_pressed_silent(Option.GRID, show_grid)
	_set_pressed_silent(Option.EDGES, show_edges)
	_set_pressed_silent(Option.VERTICES, show_vertices)
	_set_pressed_silent(Option.CURVE_HANDLES, show_curve_handles)
	_set_pressed_silent(Option.TILE_GRID, tile_grid_on)
	_set_pressed_silent(Option.GRADIENT_ANGLE_SNAP, gradient_angle_snap_on)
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


func _make_button(opt: int) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.custom_minimum_size = BTN_SIZE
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
		var r := 8.0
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
			ViewOptionsPanel.Option.GRADIENT_ANGLE_SNAP:
				# Protractor: a quarter-arc plus radial tick marks every 15°, and one line snapped
				# to a tick -- reads as "angle snap", distinct from every other glyph here.
				draw_arc(c, r, -PI * 0.5, 0.0, 8, col, 1.5)
				for i in range(0, 7):
					var a := -PI * 0.5 + float(i) / 6.0 * (PI * 0.5)
					var dir := Vector2(cos(a), sin(a))
					draw_line(c + dir * (r - 3.0), c + dir * r, col, 1.5)
				draw_line(c, c + Vector2(cos(-PI * 0.25), sin(-PI * 0.25)) * r, col, 2.0)
			ViewOptionsPanel.Option.DECIMAL_GRID:
				# Same square outline as GRID, but 4 small dots at the quarter-positions instead of
				# a crosshair -- reads as "subdivided/decimal grid", distinct from GRID's crosshair
				# and TILE_GRID's 4 separated squares.
				draw_rect(Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), col, false, 1.5)
				for dx in [-0.5, 0.5]:
					for dy in [-0.5, 0.5]:
						draw_circle(c + Vector2(dx, dy) * r, 1.3, col)
