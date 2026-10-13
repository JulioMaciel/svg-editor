class_name FocusTab
extends ContextPage
## One Focus Bench tab (.claude/docs/FOCUS_BENCH.md): a fixed-height ContextPage body (controls | readout | actions) without the
## title bar. The base carries what every op tab shares -- which shapes the effect covers (All / None), the optional Pick
## button for a target shape, the one-line plan readout and Reset / Accept. A subclass adds its own knobs with `add_section`
## and writes them into the request in `fill_request`. Holds no document and no state beyond its widgets: the controller
## pushes the plan back in through `show_plan`.

signal params_changed  ## a knob moved: the controller re-plans the preview
signal pick_toggled(on: bool)
signal operands_all
signal operands_none
signal reset_requested

const BODY_H := 132.0  ## the least height; a tab grows past it so no column ever needs a scrollbar
const FIT_PAD := 6.0

var tab_id: int = FocusOps.Tab.SELECT

var _shapes_label := Label.new()
var _pick_btn: Button
var _target_label: Label
var _info: Label
var _accept_btn: Button
var _reset_btn: Button
var _fit_queued := false


## `with_pick` adds the Pick button (Hull / Grow / Subtract); `pick_text` names what it picks.
func _init(p_tab: int = FocusOps.Tab.SELECT, with_pick: bool = false, pick_text: String = "Pick target") -> void:
	super()
	tab_id = p_tab
	_title_bar.visible = false
	set_body_height(BODY_H)
	set_readout_width(260.0)
	_shapes_label.add_theme_font_size_override(&"font_size", 11)
	_shapes_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 3)
	box.add_child(_shapes_label)
	var row := HBoxContainer.new()
	var all_btn := _small_button("All", "Every shape of this step takes part")
	all_btn.pressed.connect(func() -> void: operands_all.emit())
	row.add_child(all_btn)
	var none_btn := _small_button("None", "No shape takes part (then click shapes on the left to add them)")
	none_btn.pressed.connect(func() -> void: operands_none.emit())
	row.add_child(none_btn)
	box.add_child(row)
	if with_pick:
		_pick_btn = _small_button(pick_text, "Then click the shape on the left canvas (Esc cancels)")
		_pick_btn.toggle_mode = true
		_pick_btn.toggled.connect(func(on: bool) -> void: pick_toggled.emit(on))
		box.add_child(_pick_btn)
		_target_label = _dim_label("none picked")
		box.add_child(_target_label)
	add_section("Shapes", box, 150.0, false)
	_info = _readout_label()
	_reset_btn = _small_button("Reset", "Forget this tab's choices and show the step as it is")
	_reset_btn.pressed.connect(func() -> void: reset_requested.emit())
	_add_action(_reset_btn)
	_accept_btn = _small_button("Accept", "Apply this to the asset (one undo step)")
	_accept_btn.disabled = true
	_accept_btn.pressed.connect(func() -> void: apply_requested.emit())
	_add_action(_accept_btn)
	for zone: Control in [_controls, _readout, _actions]:
		zone.minimum_size_changed.connect(_queue_fit)


## The tallest zone's own minimum, plus a little air: what the body needs for none of its zones to scroll.
func content_height() -> float:
	var need := 0.0
	for zone: Control in [_controls, _readout, _actions]:
		need = maxf(need, zone.get_combined_minimum_size().y)
	return need + FIT_PAD


func _queue_fit() -> void:
	if _fit_queued:
		return
	_fit_queued = true
	_fit_height.call_deferred()


## Grows (or shrinks back to `BODY_H`) the body to its content; a change of height never changes a zone's own minimum.
func _fit_height() -> void:
	_fit_queued = false
	var need := maxf(BODY_H, content_height())
	if not is_equal_approx(need, body_height()):
		set_body_height(need)


## Writes this tab's knobs into `req` (the controller fills operands / targets itself).
func fill_request(_req: Dictionary) -> void:
	pass


## The controller's answer after every re-plan: `p` is the `FocusOps.plan` result, `operands` / `focus` the counts.
func show_plan(p: Dictionary, operands: int, focus: int) -> void:
	_shapes_label.text = _count_text() % [operands, focus]
	var why := String(p.get("refusal", ""))
	if not why.is_empty():
		_info.text = why
		_info.add_theme_color_override(&"font_color",
			ThemeProvider.COLOR_TEXT if bool(p.get("guide", false)) else ThemeProvider.COLOR_WARNING)
	else:
		_info.text = String(p.get("info", ""))
		_info.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_accept_btn.disabled = not (why.is_empty() and bool(p.get("changed", false)))


## Format of the shapes readout (operand count, step count).
func _count_text() -> String:
	return "Acts on %d of %d shapes"


func set_target_text(text: String) -> void:
	if _target_label != null:
		_target_label.text = text if not text.is_empty() else "none picked"


## Mirrors the controller's pick state onto the Pick button without re-emitting `pick_toggled`.
func set_pick_armed(on: bool) -> void:
	if _pick_btn != null and _pick_btn.button_pressed != on:
		_pick_btn.set_pressed_no_signal(on)


## Puts every knob back to its default (Reset).
func reset_knobs() -> void:
	pass


# --- Test seams ---------------------------------------------------------------------------------

func accept_button() -> Button:
	return _accept_btn


func pick_button() -> Button:
	return _pick_btn


func info_label() -> Label:
	return _info


func shapes_label() -> Label:
	return _shapes_label
