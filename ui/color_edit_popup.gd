class_name ColorEditPopup
extends PopupPanel
## A plain color editor popup with live preview + explicit confirm/cancel. Used for the layer
## color-tag editor and for editing a single gradient stop's color (the shell seeds it with that
## stop's color and routes the result to a GradientEditSession instead of a plain recolor; see
## GradientHandleTool's on-canvas stop editing, which owns add/remove/move -- this popup only ever
## picks one RGBA color).
## Dragging the picker emits `color_previewed`. Clicking outside the popup or pressing Enter
## commits (`color_committed`); Esc cancels (`edit_cancelled`, the caller rolls back). Solid opaque
## panel background comes from `ThemeProvider.make_theme()`'s shared `PopupPanel` stylebox override
## (every popup in the app gets it, not just this one).

signal color_previewed(c: Color)
signal color_committed(c: Color)
signal edit_cancelled

enum { PENDING, CONFIRM, CANCEL }

var _picker := ColorPicker.new()
var _result: int = PENDING
var _box := VBoxContainer.new()  # content root -- _popup_sized reads its live minimum size so the popup is always tall enough to skip the scrollbar


func _ready() -> void:
	# Solid opaque background comes from ThemeProvider.make_theme()'s shared PopupPanel stylebox,
	# plus a simple border on top of it, just for this popup (the shared style has none).
	var panel_style := ThemeProvider.make_theme().get_stylebox("panel", "PopupPanel").duplicate() as StyleBoxFlat
	panel_style.border_color = ThemeProvider.COLOR_ISLAND_BORDER
	panel_style.set_border_width_all(1)
	add_theme_stylebox_override("panel", panel_style)

	# Gotcha (carried from the IDE): a ColorPicker can stretch a wrap_controls window off-screen.
	# Keep wrap_controls off, host the contents in a ScrollContainer, and size the popup explicitly.
	wrap_controls = false
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := _box
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	ColorPickerExtras.setup(_picker)
	_picker.color_changed.connect(_on_picker_changed)
	box.add_child(_picker)

	scroll.add_child(box)
	add_child(scroll)
	popup_hide.connect(_on_hide)
	window_input.connect(_on_window_input)


## Opens the editor seeded with `start`, anchored at `at` (a global screen position — the
## middle-click/stop-click that triggered this) and clamped to the screen; `at` left at its
## sentinel default centers the popup instead.
func edit(start: Color, at: Vector2 = Vector2(-1, -1)) -> void:
	_result = PENDING
	_picker.color = start
	ColorPickerExtras.resync(_picker)
	_popup_sized(at)


## Sizes the popup to fit the picker with no scrollbar, up to screen height. Falls back to
## scrolling only if the content genuinely can't fit the screen.
func _popup_sized(at: Vector2) -> void:
	var content_h := int(_box.get_combined_minimum_size().y) + 16  # PopupPanel content margins (8 top + 8 bottom)
	var want := Vector2i(320, content_h)
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))


func current() -> Color:
	return _picker.color


func _on_picker_changed(c: Color) -> void:
	color_previewed.emit(c)


# Esc cancels (rollback), Enter confirms. Click-outside is handled by _on_hide (PENDING -> commit).
func _on_window_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if k.keycode == KEY_ESCAPE:
		_result = CANCEL
		hide()
	elif k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER:
		# A hex field mid-edit only applies its text on submit/focus-loss; window_input runs BEFORE
		# the field sees Enter, so drop its focus first or the typed code is lost to the commit below.
		var focused := gui_get_focus_owner()
		if focused is LineEdit:
			focused.release_focus()
		_result = CONFIRM
		hide()


func _on_hide() -> void:
	var r := _result
	_result = PENDING
	if r == CANCEL:
		edit_cancelled.emit()
	else:
		color_committed.emit(_picker.color)  # CONFIRM (Enter) or PENDING (clicked outside)
