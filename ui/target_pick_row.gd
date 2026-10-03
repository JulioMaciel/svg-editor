class_name TargetPickRow
extends HBoxContainer
## One row of "caption, the target's name, a Pick button" (.claude/docs/TARGET_PICK.md). The Pick button
## is a toggle: pressing it arms the canvas so the next click on a shape chooses the target, and it
## reads "Click a shape..." while armed. Shared by TargetPickPanel (Grow / Hull / Bridge) and
## ShapeSubtractPanel (the cutter).
##
## Holds no document and no state of its own beyond what it shows: the shell pushes the name
## (`set_value`) and the armed look (`set_picking`, silent) in, and hears `pick_toggled` out.

signal pick_toggled(on: bool)

const PICK_TEXT := "Pick"
const PICKING_TEXT := "Click a shape..."
const CAPTION_WIDTH := 58.0
## Wide enough for the armed text, so toggling never shifts the row.
const BUTTON_WIDTH := 104.0

var _caption := Label.new()
var _value := Label.new()
var _pick_btn := Button.new()


func _init(caption: String = "Target", tip: String = "") -> void:
	add_theme_constant_override(&"separation", 6)
	_caption.text = caption
	_caption.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_caption.add_theme_font_size_override(&"font_size", 11)
	_caption.custom_minimum_size.x = CAPTION_WIDTH
	_caption.tooltip_text = tip
	add_child(_caption)

	_value.text = "--"
	_value.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_value.add_theme_font_size_override(&"font_size", 11)
	_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_value.clip_text = true
	_value.tooltip_text = tip
	add_child(_value)

	_pick_btn.text = PICK_TEXT
	_pick_btn.toggle_mode = true
	_pick_btn.focus_mode = Control.FOCUS_NONE
	_pick_btn.custom_minimum_size.x = BUTTON_WIDTH
	_pick_btn.add_theme_font_size_override(&"font_size", 11)
	_pick_btn.add_theme_stylebox_override(&"pressed", ThemeProvider.make_tool_active_style())
	_pick_btn.add_theme_stylebox_override(&"hover_pressed", ThemeProvider.make_tool_active_style())
	_pick_btn.tooltip_text = "Click, then click the shape on the canvas (Esc or right-click cancels)"
	_pick_btn.toggled.connect(_on_toggled)
	add_child(_pick_btn)


func set_caption(text: String) -> void:
	_caption.text = text


## The target's display name; empty shows a dash.
func set_value(text: String) -> void:
	_value.text = text if not text.is_empty() else "--"


## The armed look, without emitting `pick_toggled` -- the shell drives it from TargetPick.
func set_picking(on: bool) -> void:
	_pick_btn.set_pressed_no_signal(on)
	_pick_btn.text = PICKING_TEXT if on else PICK_TEXT


## A Pick button outside its op's gate (Face or Shape mode, ...) is greyed.
func set_enabled(on: bool) -> void:
	_pick_btn.disabled = not on


func _on_toggled(on: bool) -> void:
	_pick_btn.text = PICKING_TEXT if on else PICK_TEXT
	pick_toggled.emit(on)


# --- Test seams ------------------------------------------------------------------------------------

func caption_label() -> Label:
	return _caption


func value_label() -> Label:
	return _value


func pick_button() -> Button:
	return _pick_btn
