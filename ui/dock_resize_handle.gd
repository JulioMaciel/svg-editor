class_name DockResizeHandle
extends Control
## A thin vertical grip on a dock column's LEFT edge: dragging it left widens the column, right
## narrows it. The width IS the column's `custom_minimum_size.x` -- the HBox docks fit their content
## beyond that floor, so raising the floor is what widens one, and the canvas (the one expand-fill
## child) gives up the room. Lives INSIDE its column so hiding the column (ribbon toggle) hides the
## grip too.
##
## Two widths: the WANTED one (what the user dragged to, remembered per column slug in
## `UI_DOCK_WIDTH_PREFIX` on release, restored on construction) and the APPLIED one -- the wanted
## width clamped to [min width, MAX_FRACTION of the window], re-fitted whenever the window resizes. So
## a width saved on a big monitor never crushes the canvas on a small one, and comes back when the
## window grows again.

const W := 5.0
const MAX_FRACTION := 0.6

var _target: Control
var _min_width := 0.0
var _wanted := 0.0
var _key := &""
var _dragging := false
var _start_mouse_x := 0.0
var _start_width := 0.0
var _hovered := false
## Test seam: a fixed upper bound in px instead of MAX_FRACTION of the window (a headless test's
## window is far narrower than the dock). Negative = derive it from the window.
var max_width_override := -1.0


func _init(target: Control, min_width: float, slug: String) -> void:
	_target = target
	_min_width = min_width
	_key = StringName(SettingsKeys.UI_DOCK_WIDTH_PREFIX + slug)
	custom_minimum_size = Vector2(W, 0.0)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_HSIZE
	mouse_entered.connect(func() -> void:
		_hovered = true
		queue_redraw())
	mouse_exited.connect(func() -> void:
		_hovered = false
		queue_redraw())
	_wanted = maxf(float(Settings.get_int(SettingsKeys.SECTION_UI, _key, 0)), maxf(_min_width, _target.custom_minimum_size.x))
	_apply(_wanted)


## The applied width (the column's floor).
func width() -> float:
	return _target.custom_minimum_size.x


## Makes `w` the wanted width and applies it, clamped; returns the width applied.
func set_width(w: float) -> float:
	_wanted = _apply(w)
	return _wanted


func is_dragging() -> bool:
	return _dragging


## Re-applies the wanted width against the current window -- on entering the tree and on every
## window resize. Never persists: the wanted width is the user's, only the clamp moved.
func fit_to_window() -> void:
	_apply(_wanted)


func _apply(w: float) -> float:
	var cw := clampf(w, _min_width, maxf(_min_width, _max_width()))
	_target.custom_minimum_size = Vector2(cw, _target.custom_minimum_size.y)
	return cw


func _max_width() -> float:
	if max_width_override >= 0.0:
		return max_width_override
	if not is_inside_tree():
		return INF
	return get_viewport().get_visible_rect().size.x * MAX_FRACTION


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_ENTER_TREE:
			var vp := get_viewport()
			if not vp.size_changed.is_connected(fit_to_window):
				vp.size_changed.connect(fit_to_window)
			fit_to_window()
		NOTIFICATION_EXIT_TREE:
			_end_drag()
			var vp := get_viewport()
			if vp != null and vp.size_changed.is_connected(fit_to_window):
				vp.size_changed.disconnect(fit_to_window)
		NOTIFICATION_VISIBILITY_CHANGED:
			if not is_visible_in_tree():
				_end_drag()  # the column was hidden mid-drag -- its release will never arrive here


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			_dragging = true
			_start_mouse_x = mb.global_position.x
			_start_width = maxf(_target.size.x, width())
		else:
			_end_drag()
		queue_redraw()
		accept_event()
		return
	var mm := event as InputEventMouseMotion
	if mm == null or not _dragging:
		return
	if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
		_end_drag()  # the release went elsewhere (Alt-Tab, a popup) -- never keep resizing on hover
		return
	set_width(_start_width - (mm.global_position.x - _start_mouse_x))
	accept_event()


## Ends a drag in progress: persists the wanted width and logs it. A no-op when not dragging.
func _end_drag() -> void:
	if not _dragging:
		return
	_dragging = false
	queue_redraw()
	Settings.set_int(SettingsKeys.SECTION_UI, _key, roundi(_wanted))
	DebugLog.line("[dock] %s width=%d" % [String(_key).trim_prefix(SettingsKeys.UI_DOCK_WIDTH_PREFIX), roundi(_wanted)])


func _draw() -> void:
	if _hovered or _dragging:
		draw_rect(Rect2(W * 0.5 - 1.0, 0.0, 2.0, size.y), ThemeProvider.COLOR_ACCENT)
