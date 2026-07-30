class_name ReferencePanel
extends VBoxContainer
## Reference-image controls: show/hide, opacity, grow/shrink, nudge, crop, and clear. Disabled
## (greyed, no-op) while no image is loaded. Emits changes so the shell updates the active
## document's ReferenceImage — mirrors ColorPanel's shape (plain Controls, signals out, no document
## access in here). Nudging duplicates what dragging the image body with ReferenceTool already
## does — this is just a keyboard/mouse-drag-free alternative for fine, repeatable moves. Crop is a
## toggle (see ReferenceTool.start_crop): pressing it enters the interactive on-canvas selection,
## and either pressing it again or Enter applies the crop and un-presses it; Esc cancels instead and
## also un-presses it. set_crop_active() is how the shell reflects Enter/Esc/tool-switch back onto
## the button without re-emitting crop_toggled.

signal reference_visibility_changed(on: bool)
signal opacity_changed(v: float)
signal scale_requested(up: bool)
signal move_requested(dx: int, dy: int)
signal crop_toggled(on: bool)
signal clear_requested

const NUDGE_BTN_SIZE := Vector2(28, 28)

var _show := CheckButton.new()
var _opacity := HSlider.new()
var _scale_up := Button.new()
var _scale_down := Button.new()
var _move_up := Button.new()
var _move_down := Button.new()
var _move_left := Button.new()
var _move_right := Button.new()
var _crop := Button.new()
var _clear := Button.new()


func _ready() -> void:
	_show.text = "Show reference"
	_show.toggled.connect(_on_toggled)
	add_child(_show)

	var ol := Label.new()
	ol.text = "Opacity"
	add_child(ol)
	_opacity.min_value = 0.0
	_opacity.max_value = 1.0
	_opacity.step = 0.05
	_opacity.value = ReferenceImage.DEFAULT_OPACITY
	_opacity.value_changed.connect(_on_opacity)
	add_child(_opacity)

	var scale_row := HBoxContainer.new()
	_scale_up.text = "Grow"
	_scale_up.tooltip_text = "Grow the reference image"
	_scale_up.pressed.connect(func() -> void: scale_requested.emit(true))
	scale_row.add_child(_scale_up)
	_scale_down.text = "Shrink"
	_scale_down.tooltip_text = "Shrink the reference image"
	_scale_down.pressed.connect(func() -> void: scale_requested.emit(false))
	scale_row.add_child(_scale_down)
	add_child(scale_row)

	var move_grid := GridContainer.new()
	move_grid.columns = 3
	_setup_nudge(_move_up, "↑", "Move the reference image up", 0, -1)
	_setup_nudge(_move_down, "↓", "Move the reference image down", 0, 1)
	_setup_nudge(_move_left, "←", "Move the reference image left", -1, 0)
	_setup_nudge(_move_right, "→", "Move the reference image right", 1, 0)
	move_grid.add_child(Control.new())
	move_grid.add_child(_move_up)
	move_grid.add_child(Control.new())
	move_grid.add_child(_move_left)
	move_grid.add_child(Control.new())
	move_grid.add_child(_move_right)
	move_grid.add_child(Control.new())
	move_grid.add_child(_move_down)
	move_grid.add_child(Control.new())
	add_child(move_grid)

	_crop.text = "Crop"
	_crop.toggle_mode = true
	_crop.tooltip_text = "Drag the corners/edges on canvas to select the area to keep, then press this again or Enter to apply, Esc to cancel"
	_crop.toggled.connect(func(on: bool) -> void: crop_toggled.emit(on))
	add_child(_crop)

	_clear.text = "Clear"
	_clear.pressed.connect(func() -> void: clear_requested.emit())
	add_child(_clear)

	set_state(false, ReferenceImage.DEFAULT_OPACITY, false)


## Reflects the active document's reference state without re-emitting signals.
func set_state(visible_on: bool, opacity: float, enabled: bool) -> void:
	_show.set_pressed_no_signal(visible_on)
	_opacity.set_value_no_signal(opacity)
	_show.disabled = not enabled
	_opacity.editable = enabled
	_scale_up.disabled = not enabled
	_scale_down.disabled = not enabled
	_move_up.disabled = not enabled
	_move_down.disabled = not enabled
	_move_left.disabled = not enabled
	_move_right.disabled = not enabled
	_crop.disabled = not enabled
	_clear.disabled = not enabled


## Reflects the crop gesture's actual state (Enter/Esc/tool-switch) onto the button without
## re-emitting crop_toggled -- same idiom as ToolBar.set_grid_scale_down_enabled.
func set_crop_active(on: bool) -> void:
	_crop.set_pressed_no_signal(on)


func _setup_nudge(b: Button, glyph: String, tip: String, dx: int, dy: int) -> void:
	b.text = glyph
	b.tooltip_text = tip
	b.custom_minimum_size = NUDGE_BTN_SIZE
	b.pressed.connect(func() -> void: move_requested.emit(dx, dy))


func _on_toggled(on: bool) -> void:
	reference_visibility_changed.emit(on)


func _on_opacity(v: float) -> void:
	opacity_changed.emit(v)
