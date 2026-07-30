class_name ReferencePanel
extends VBoxContainer
## Reference-image controls: opacity, grow/shrink, move, crop, snap-to-origin, and clear. Disabled
## (greyed, no-op) while no image is loaded. Emits changes so the shell updates the active
## document's ReferenceImage — mirrors ColorPanel's shape (plain Controls, signals out, no document
## access in here). No separate show/hide toggle -- dragging opacity to 0 already hides it, so a
## dedicated control would just be a second way to do the same thing. Move and Crop are both
## toggles that hand off to on-canvas mouse gestures (ReferenceTool's existing body-drag-to-move/
## corner-drag-to-resize for Move; a dragged selection for Crop, see ReferenceTool.start_crop)
## rather than doing anything themselves — set_move_active()/set_crop_active() are how the shell
## reflects the gesture's actual state (Enter/Esc/tool-switch/the other toggle) back onto these
## buttons without re-emitting move_toggled/crop_toggled. `Origin` (left of `Clear`) is a plain
## momentary action, not a toggle -- moving a crop selection's own top-left corner off (0,0) is
## common (cropping never re-centers the placement), so this snaps it straight back.

signal opacity_changed(v: float)
signal scale_requested(up: bool)
signal move_toggled(on: bool)
signal crop_toggled(on: bool)
signal move_to_origin_requested
signal clear_requested

var _opacity := HSlider.new()
var _scale_up := Button.new()
var _scale_down := Button.new()
var _move := Button.new()
var _crop := Button.new()
var _to_origin := Button.new()
var _clear := Button.new()


func _ready() -> void:
	var ol := Label.new()
	ol.text = "Opacity"
	add_child(ol)
	_opacity.min_value = 0.0
	_opacity.max_value = 1.0
	_opacity.step = 0.05
	_opacity.value = ReferenceImage.DEFAULT_OPACITY
	_opacity.value_changed.connect(_on_opacity)
	add_child(_opacity)

	var actions_row := HBoxContainer.new()
	_scale_up.text = "Grow"
	_scale_up.tooltip_text = "Grow the reference image"
	_scale_up.pressed.connect(func() -> void: scale_requested.emit(true))
	_scale_down.text = "Shrink"
	_scale_down.tooltip_text = "Shrink the reference image"
	_scale_down.pressed.connect(func() -> void: scale_requested.emit(false))
	_move.text = "Move"
	_move.toggle_mode = true
	_move.tooltip_text = "Drag the reference image on canvas to move or resize it (body moves, corners rescale) -- press again or Esc to stop"
	_move.toggled.connect(func(on: bool) -> void: move_toggled.emit(on))
	_crop.text = "Crop"
	_crop.toggle_mode = true
	_crop.tooltip_text = "Drag the corners/edges on canvas to select the area to keep, then press this again or Enter to apply, Esc to cancel"
	_crop.toggled.connect(func(on: bool) -> void: crop_toggled.emit(on))
	for b in [_scale_up, _scale_down, _move, _crop]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions_row.add_child(b)
	add_child(actions_row)

	var clear_row := HBoxContainer.new()
	_to_origin.text = "Origin"
	_to_origin.tooltip_text = "Move the reference image to grid position (0, 0), keeping its size -- handy after cropping"
	_to_origin.pressed.connect(func() -> void: move_to_origin_requested.emit())
	_clear.text = "Clear"
	_clear.pressed.connect(func() -> void: clear_requested.emit())
	for b in [_to_origin, _clear]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		clear_row.add_child(b)
	add_child(clear_row)

	set_state(ReferenceImage.DEFAULT_OPACITY, false)


## Reflects the active document's reference state without re-emitting signals.
func set_state(opacity: float, enabled: bool) -> void:
	_opacity.set_value_no_signal(opacity)
	_opacity.editable = enabled
	_scale_up.disabled = not enabled
	_scale_down.disabled = not enabled
	_move.disabled = not enabled
	_crop.disabled = not enabled
	_to_origin.disabled = not enabled
	_clear.disabled = not enabled


## Reflects whether the Reference tool is active for a plain move/resize (as opposed to idle or
## cropping) onto the button without re-emitting move_toggled -- same idiom as
## ToolBar.set_grid_scale_down_enabled.
func set_move_active(on: bool) -> void:
	_move.set_pressed_no_signal(on)


## Reflects the crop gesture's actual state (Enter/Esc/tool-switch/the Move toggle) onto the button
## without re-emitting crop_toggled.
func set_crop_active(on: bool) -> void:
	_crop.set_pressed_no_signal(on)


func _on_opacity(v: float) -> void:
	opacity_changed.emit(v)
