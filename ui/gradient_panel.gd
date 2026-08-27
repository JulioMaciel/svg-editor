class_name GradientPanel
extends PanelContainer
## Panel for editing a face's FaceGradient off-canvas: type (Linear/Radial), reverse, a draggable
## gradient bar, and a stop list (swatch/hex/move up/down/remove). The p0/p1 axis handles stay
## on-canvas (GradientHandleTool's HANDLE state, see gradient_handle_tool.gd) — this panel owns everything else about a
## gradient. Built entirely in _init(), not _ready() — editor_shell wires this panel together
## synchronously during boot, before the tree is attached, same reasoning as ColorBar/
## ViewOptionsPanel (see CLAUDE.md gotchas).
##
## Pure view + intent emitter, same contract ColorEditPopup/SettingsDialog already use — this panel
## holds no authoritative state of its own beyond what's needed to draw/edit. Every mutation is a
## signal up to the shell, which drives GradientEditSession and feeds the result back down via
## set_gradient(). Embedded in the Paint column's Gradient DockSection (PaintPanel.gradient_slot())
## — that section's own expand/collapse controls this panel's visibility now (2026-08-12), so this
## Control stays plain always-visible=true itself; editor_shell only ever seeds it via set_gradient(),
## never toggles it. (Before the Paint column's accordion redesign, this panel toggled its own
## `visible` directly from editor_shell._on_gradient_target_changed — removed since a hidden child
## inside an already-expanded DockSection just silently never draws.)

signal kind_changed(kind: int)
signal reverse_requested()
signal stop_add_requested(at_t: float)  # -1.0: no specific position, pick a sensible default
signal stop_remove_requested(idx: int)
signal stop_move_requested(idx: int, delta: int)  # delta -1: swap with the row above, +1: below
signal stop_offset_previewed(idx: int, t: float)
signal stop_offset_committed(idx: int, t: float)
signal stop_color_previewed(idx: int, c: Color)
signal stop_color_committed(idx: int, c: Color)
signal handles_transparent_toggled(on: bool)
signal handles_transparent_on_approach_toggled(on: bool)

const PANEL_WIDTH := 240.0
const SWATCH_SIZE := Vector2(24, 24)

var _root := VBoxContainer.new()
var _kind_option := OptionButton.new()
var _reverse_btn := Button.new()
var _bar := _GradientBar.new()
var _add_btn := Button.new()
var _stops_list := VBoxContainer.new()
var _stops: Array[FaceGradient.Stop] = []
var _transparent_check := CheckBox.new()
var _transparent_on_approach_check := CheckBox.new()
var _editing_enabled := true  # class-level default is enabled; editor_shell disables at boot (see set_editing_enabled)


func _init() -> void:
	_root.custom_minimum_size = Vector2(PANEL_WIDTH, 0.0)
	_root.add_theme_constant_override(&"separation", 8)
	add_child(_root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override(&"separation", 4)
	_kind_option.add_item("Linear", FaceGradient.Kind.LINEAR)
	_kind_option.add_item("Radial", FaceGradient.Kind.RADIAL)
	_kind_option.add_item("Inner Border", FaceGradient.Kind.INNER_BORDER)
	_kind_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_kind_option.item_selected.connect(_on_kind_selected)
	header.add_child(_kind_option)
	_reverse_btn.text = "⇄"
	_reverse_btn.focus_mode = Control.FOCUS_NONE
	_reverse_btn.tooltip_text = "Reverse gradient direction"
	_reverse_btn.pressed.connect(func() -> void: reverse_requested.emit())
	header.add_child(_reverse_btn)
	_root.add_child(header)

	_transparent_check.text = "Transparent handles"
	_transparent_check.tooltip_text = "On-canvas gradient handles rest fully invisible instead of dimmed"
	_transparent_check.toggled.connect(func(on: bool) -> void: handles_transparent_toggled.emit(on))

	_transparent_on_approach_check.text = "Stay transparent on approach"
	_transparent_on_approach_check.tooltip_text = "Cursor approaching the handles no longer solidifies them"
	_transparent_on_approach_check.toggled.connect(func(on: bool) -> void: handles_transparent_on_approach_toggled.emit(on))

	_bar.stop_selected.connect(_highlight_row)
	_bar.offset_previewed.connect(func(i: int, t: float) -> void: stop_offset_previewed.emit(i, t))
	_bar.offset_committed.connect(func(i: int, t: float) -> void: stop_offset_committed.emit(i, t))
	_bar.add_requested.connect(func(t: float) -> void: stop_add_requested.emit(t))
	_root.add_child(_bar)

	var stops_header := HBoxContainer.new()
	var stops_label := ThemeProvider.make_field_label("Stops")
	stops_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stops_header.add_child(stops_label)
	_add_btn.text = "+"
	_add_btn.focus_mode = Control.FOCUS_NONE
	_add_btn.tooltip_text = "Add stop"
	_add_btn.pressed.connect(func() -> void: stop_add_requested.emit(-1.0))
	stops_header.add_child(_add_btn)
	_root.add_child(stops_header)

	_root.add_child(_stops_list)

	_root.add_child(_transparent_check)
	_root.add_child(_transparent_on_approach_check)


func set_baker(baker: GradientBaker) -> void:
	_bar.set_baker(baker)


## Seeds both handle-transparency checkboxes from Settings without emitting their toggled signals.
func set_handle_transparency_state(fully_transparent: bool, transparent_on_approach: bool) -> void:
	_transparent_check.set_pressed_no_signal(fully_transparent)
	_transparent_on_approach_check.set_pressed_no_signal(transparent_on_approach)


## Gates every editing control (kind dropdown, reverse, bar, add button, every stop row's own
## controls) behind the "Use Gradient" checkbox in the paint column header (see PaintPanel) --
## disabled means the panel is visible but inert, not hidden. Rebuilds the stop rows so their
## per-control disabled state picks up the change immediately.
func set_editing_enabled(enabled: bool) -> void:
	_editing_enabled = enabled
	_kind_option.disabled = not enabled
	_reverse_btn.disabled = not enabled
	_add_btn.disabled = not enabled
	_bar.set_enabled(enabled)
	_rebuild_stops_list()


## Shows/hides the Linear/Radial dropdown -- edges are linear-only with no draggable axis to
## reinterpret as a different kind, so an edge target hides this row entirely rather than showing a
## dropdown whose only working choice is "Linear" (locked, not merely disabled -- a visible-but-inert
## control reads as a bug). The reverse button stays visible/functional either way -- reversing stop
## order is meaningful for both a face's axis and an edge's own dynamic left-to-right axis.
func set_kind_editable(editable: bool) -> void:
	_kind_option.visible = editable


## Live-drag-only refresh: updates just the bar's marker positions/colors and preview strip from
## `stops`, without touching the (heavier) stop-row list at all. Used mid-gesture by editor_shell's
## offset/color ..._previewed handlers, since each preview tick hands the model a brand-new stops
## array (see GradientEditSession._apply) that the bar would otherwise never see — a full
## set_gradient() would work too, but it also tears down and rebuilds every row's Controls, which
## is wasteful (and pointless — a row's own swatch/hex already reflect their own live edit through
## their own widgets) to do on every single mouse-motion event.
func refresh_bar(stops: Array[FaceGradient.Stop]) -> void:
	_bar.set_stops(stops)


## Presets which stop index should show selected, ahead of a commit-triggered reseed. Needed
## because set_gradient()/_bar.set_stops() only clamp the bar's existing _selected_idx across a
## reseed, they don't relocate it -- if the caller just re-sorted the stops it's about to commit
## (see editor_shell._on_gradient_panel_offset_committed), the stop that used to sit at that index
## may not be the same one anymore, so the caller must compute the stop's new index itself and hand
## it here before commit() synchronously triggers _rebuild_stops_list.
func select_stop(idx: int) -> void:
	_bar.set_selected(idx)


## Seeds every control from `kind`/`stops`, rebuilding the stop-row list. The selected row index is
## clamped, not reset, across a reseed (see _GradientBar.set_stops) so an in-progress edit's
## highlight survives a commit-triggered reseed instead of jumping back to stop 0 on every keystroke.
func set_gradient(kind: int, stops: Array[FaceGradient.Stop]) -> void:
	_stops = stops
	_kind_option.select(_kind_option.get_item_index(kind))
	_bar.set_stops(_stops)
	_rebuild_stops_list()


func _on_kind_selected(idx: int) -> void:
	kind_changed.emit(_kind_option.get_item_id(idx))


## Syncs the bar's highlighted marker and the stop-list rows' background wash to `idx` — purely a
## display concern, doesn't touch the model.
func _highlight_row(idx: int) -> void:
	_bar.set_selected(idx)
	for i in _stops_list.get_child_count():
		var row := _stops_list.get_child(i) as PanelContainer
		row.add_theme_stylebox_override(&"panel", _row_style(i == idx))


func _row_style(selected: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	if selected:
		var bg := ThemeProvider.COLOR_ACCENT
		sb.bg_color = Color(bg.r, bg.g, bg.b, ThemeProvider.ROW_ACTIVE_ALPHA)
	else:
		sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 4.0
	sb.content_margin_right = 4.0
	sb.content_margin_top = 2.0
	sb.content_margin_bottom = 2.0
	return sb


func _rebuild_stops_list() -> void:
	for child in _stops_list.get_children():
		child.queue_free()
	for i in _stops.size():
		_stops_list.add_child(_make_stop_row(i))


## One stop row: a color swatch (full RGBA picker — alpha is edited there, not a separate opacity
## field), a hex text field (RGB only, existing alpha preserved), up/down buttons that swap this
## stop with its neighbor (disabled at whichever end of the list has no such neighbor), and a
## remove button (disabled at the 2-stop floor FaceGradient.remove_stop already enforces). Every
## control's initial value is set BEFORE its change signal is connected (not after), so seeding a
## freshly-built row can never spuriously fire a commit back up through a not-yet-connected
## listener — sidesteps needing to know whether a given Control's setter emits on plain assignment
## (Range-derived controls like SpinBox do, ColorPickerButton/LineEdit don't; ordering makes the
## distinction moot).
func _make_stop_row(i: int) -> Control:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override(&"panel", _row_style(i == _bar.selected_idx()))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override(&"separation", 4)
	row.add_child(hb)

	var stop := _stops[i]

	var swatch := ColorPickerButton.new()
	swatch.custom_minimum_size = SWATCH_SIZE
	swatch.color = stop.color
	swatch.disabled = not _editing_enabled
	ColorPickerExtras.setup(swatch.get_picker())
	swatch.color_changed.connect(func(c: Color) -> void:
		_highlight_row(i)
		stop_color_previewed.emit(i, c))
	swatch.popup_closed.connect(func() -> void:
		stop_color_committed.emit(i, swatch.color))
	hb.add_child(swatch)

	var hex := LineEdit.new()
	hex.custom_minimum_size = Vector2(64, 0)
	hex.max_length = 6
	hex.editable = _editing_enabled
	hex.text = stop.color.to_html(false).to_upper()
	var commit_hex := func() -> void:
		var t := hex.text.strip_edges()
		if t.length() == 6 and t.is_valid_hex_number():
			var parsed := Color.html(t)
			_highlight_row(i)
			stop_color_committed.emit(i, Color(parsed.r, parsed.g, parsed.b, stop.color.a))
		else:
			hex.text = stop.color.to_html(false).to_upper()  # invalid input -- revert the display
	hex.text_submitted.connect(func(_t: String) -> void: commit_hex.call())
	hex.focus_exited.connect(commit_hex)
	hb.add_child(hex)

	var up_btn := Button.new()
	up_btn.text = "↑"
	up_btn.focus_mode = Control.FOCUS_NONE
	up_btn.tooltip_text = "Swap with the stop above"
	up_btn.disabled = not _editing_enabled or i == 0
	up_btn.pressed.connect(func() -> void: stop_move_requested.emit(i, -1))
	hb.add_child(up_btn)

	var down_btn := Button.new()
	down_btn.text = "↓"
	down_btn.focus_mode = Control.FOCUS_NONE
	down_btn.tooltip_text = "Swap with the stop below"
	down_btn.disabled = not _editing_enabled or i == _stops.size() - 1
	down_btn.pressed.connect(func() -> void: stop_move_requested.emit(i, 1))
	hb.add_child(down_btn)

	var remove_btn := Button.new()
	remove_btn.text = "—"
	remove_btn.focus_mode = Control.FOCUS_NONE
	remove_btn.tooltip_text = "Remove stop"
	remove_btn.disabled = not _editing_enabled or _stops.size() <= 2
	remove_btn.pressed.connect(func() -> void: stop_remove_requested.emit(i))
	hb.add_child(remove_btn)

	return row


## The horizontal gradient preview strip with draggable square stop markers poking above its top
## edge — the panel's own equivalent of what GradientHandleTool/CanvasView used to draw on-canvas, just
## relocated into a small local 0..1-mapped bar instead of world/screen space (no pan/zoom/Picker
## involved, just `t = local_x / bar_width`). Mirrors ColorEditPopup._StylePreview's "held-var
## custom-drawn preview widget" idiom.
class _GradientBar extends Control:
	signal stop_selected(idx: int)
	signal offset_previewed(idx: int, t: float)
	signal offset_committed(idx: int, t: float)
	signal add_requested(t: float)

	const MARKER_W := 16.0  # 2x the original 8.0 square
	const MARKER_H := 24.0  # 3x the original 8.0 square
	const BAR_H := 22.0
	const MARKER_TOL := 16.0  # covers the bigger marker's corners (half-diagonal ~14.4px)
	const _CHECKER_CELL := 6.0

	var _stops: Array[FaceGradient.Stop] = []
	var _baker: GradientBaker
	var _selected_idx := 0
	var _dragging_idx := -1
	var _enabled := true
	var _tex_fg := FaceGradient.new()  # throwaway, only .stops ever changes -- see get_preview_texture


	func _init() -> void:
		custom_minimum_size = Vector2(0.0, BAR_H + MARKER_H + 6.0)
		mouse_filter = Control.MOUSE_FILTER_STOP


	func set_baker(baker: GradientBaker) -> void:
		_baker = baker


	## Gated by GradientPanel.set_editing_enabled -- a disabled bar ignores drag/click input and
	## dims itself, mirroring how the row controls go .disabled instead of hiding.
	func set_enabled(enabled: bool) -> void:
		_enabled = enabled
		mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
		modulate.a = 1.0 if enabled else 0.4
		queue_redraw()


	func set_stops(stops: Array[FaceGradient.Stop]) -> void:
		_stops = stops
		_selected_idx = clampi(_selected_idx, 0, maxi(_stops.size() - 1, 0))
		queue_redraw()


	func set_selected(idx: int) -> void:
		_selected_idx = clampi(idx, 0, maxi(_stops.size() - 1, 0))
		queue_redraw()


	func selected_idx() -> int:
		return _selected_idx


	func _bar_rect() -> Rect2:
		return Rect2(0.0, MARKER_H + 6.0, size.x, BAR_H)


	func _draw() -> void:
		var r := _bar_rect()
		if r.size.x <= 0.0:
			return
		var cols := int(ceil(r.size.x / _CHECKER_CELL))
		var rows := int(ceil(r.size.y / _CHECKER_CELL))
		for cy in rows:
			for cx in cols:
				var light := (cx + cy) % 2 == 0
				var col := Color(0.3, 0.3, 0.32) if light else Color(0.22, 0.22, 0.24)
				var cr := Rect2(r.position + Vector2(cx, cy) * _CHECKER_CELL, Vector2(_CHECKER_CELL, _CHECKER_CELL)).intersection(r)
				if cr.size.x > 0.0 and cr.size.y > 0.0:
					draw_rect(cr, col, true)
		if _baker != null and _stops.size() >= 2:
			_tex_fg.stops = _stops
			draw_texture_rect(_baker.get_preview_texture(_tex_fg, FaceGradient.Kind.LINEAR), r, false)
		draw_rect(r, Color(0.0, 0.0, 0.0, 0.6), false, 1.0)
		for i in _stops.size():
			var x := r.position.x + _stops[i].offset * r.size.x
			var half := MARKER_W * 0.5 * (1.15 if i == _selected_idx else 1.0)
			var top := r.position.y - 2.0 - MARKER_H
			var rect := Rect2(x - half, top, half * 2.0, MARKER_H)
			var c := _stops[i].color
			draw_rect(rect, Color(c.r, c.g, c.b, 1.0), true)
			var outline := ThemeProvider.COLOR_GRADIENT_STOP_HOVER if i == _selected_idx else ThemeProvider.COLOR_GRADIENT_STOP_OUTLINE
			draw_rect(rect, outline, false, 2.0 if i == _selected_idx else 1.0)


	func _gui_input(event: InputEvent) -> void:
		if not _enabled:
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index != MOUSE_BUTTON_LEFT:
				return
			if mb.pressed:
				var hit := _hit_marker(mb.position)
				if hit != -1:
					_dragging_idx = hit
					_selected_idx = hit
					stop_selected.emit(hit)
					queue_redraw()
				else:
					add_requested.emit(_t_for_x(mb.position.x))
				accept_event()
			elif _dragging_idx != -1:
				offset_committed.emit(_dragging_idx, _t_for_x(mb.position.x))
				_dragging_idx = -1
				accept_event()
		elif event is InputEventMouseMotion and _dragging_idx != -1:
			offset_previewed.emit(_dragging_idx, _t_for_x((event as InputEventMouseMotion).position.x))
			queue_redraw()


	func _t_for_x(x: float) -> float:
		var r := _bar_rect()
		if r.size.x <= 0.0:
			return 0.0
		return clampf((x - r.position.x) / r.size.x, 0.0, 1.0)


	func _hit_marker(pos: Vector2) -> int:
		var r := _bar_rect()
		var best := -1
		var best_d := MARKER_TOL
		for i in _stops.size():
			var x := r.position.x + _stops[i].offset * r.size.x
			var y := r.position.y - 2.0 - MARKER_H * 0.5
			var d := Vector2(x, y).distance_to(pos)
			if d <= best_d:
				best_d = d
				best = i
		return best
