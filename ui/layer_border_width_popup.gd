class_name LayerBorderWidthPopup
extends PopupPanel
## Tiny single-SpinBox popup for a Layer Border's width in export pixels -- LayerOpacityPopup's
## shape with a SpinBox instead of a slider, since a width is a precise value, not a feel. See
## .claude/docs/LAYER_BORDERS.md.
##
## No live preview: changing the width REGENERATES the band (a whole-layer boolean pass), which is
## too heavy to rerun per keystroke and would churn the Layers panel. Enter or clicking outside
## commits (`width_committed`); Esc cancels (`width_cancelled`). `width_committed` also fires on a
## PENDING hide -- which is why EditorShell._cancel_live_sessions clears its target layer id BEFORE
## hiding this popup during undo, the same way it disarms LayerOpacityPopup.

signal width_committed(px: float)
signal width_cancelled

enum { PENDING, CONFIRM, CANCEL }

var _spin := SpinBox.new()
var _result: int = PENDING


func _ready() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = "Border width"
	row.add_child(label)
	_spin.min_value = LayerBorderRecipe.MIN_WIDTH_PX
	_spin.max_value = LayerBorderRecipe.MAX_WIDTH_PX
	_spin.step = LayerBorderRecipe.WIDTH_STEP_PX
	_spin.suffix = "px"
	# Typed text becomes the value immediately, so a click-outside (PENDING) commit takes what was
	# typed even though the LineEdit never saw Enter.
	_spin.update_on_text_changed = true
	_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spin.get_line_edit().text_submitted.connect(_on_text_submitted)
	row.add_child(_spin)
	box.add_child(row)
	add_child(box)
	popup_hide.connect(_on_hide)
	window_input.connect(_on_window_input)


## Opens seeded with `start_px`, anchored at `at` (a global screen position) and clamped to the
## screen; `at` left at its sentinel default centers the popup instead.
func edit(start_px: float, at: Vector2 = Vector2(-1, -1)) -> void:
	_result = PENDING
	_spin.set_value_no_signal(clampf(start_px, LayerBorderRecipe.MIN_WIDTH_PX, LayerBorderRecipe.MAX_WIDTH_PX))
	_popup_sized(at)
	_spin.get_line_edit().grab_focus()
	_spin.get_line_edit().select_all()


func value() -> float:
	return _spin.value


func _popup_sized(at: Vector2) -> void:
	var want := Vector2i(240, 48)
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))


## Enter inside the SpinBox's own LineEdit -- the LineEdit consumes the key, so `window_input` never
## sees it. SpinBox connected its own text_submitted handler first (in its constructor), so the
## typed value is already applied by the time this runs.
func _on_text_submitted(_t: String) -> void:
	_result = CONFIRM
	hide()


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
		_result = CONFIRM
		hide()


func _on_hide() -> void:
	var r := _result
	_result = PENDING
	if r == CANCEL:
		width_cancelled.emit()
	else:
		width_committed.emit(_spin.value)  # CONFIRM (Enter) or PENDING (clicked outside)
