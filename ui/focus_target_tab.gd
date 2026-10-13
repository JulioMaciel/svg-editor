class_name FocusTargetTab
extends FocusTab
## Focus Bench's Hull / Grow / Bridge tab (`TargetOps.spec` gives the captions): the shapes of the step are the OTHERS, one
## picked shape is the target (TARGET_PICK rule: picked, never implied). Bridge is driven by four corners picked on the left
## canvas instead of by the shape set; this tab shows how many are picked and offers Clear.

signal clear_corners_requested

var op: int = TargetOps.Op.HULL

var _option := CheckBox.new()
var _corners_label: Label
var _hint: Label


func _init(p_tab: int = FocusOps.Tab.HULL) -> void:
	super(p_tab, true, "Pick shape")
	op = FocusOps.target_op(p_tab)
	var spec := TargetOps.spec(op)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 3)
	_hint = _dim_label(String(spec.get("hint", "")))
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size.x = 260.0
	box.add_child(_hint)
	if not String(spec.get("option", "")).is_empty():
		_option.text = String(spec["option"])
		_option.tooltip_text = String(spec.get("option_tip", ""))
		_option.add_theme_font_size_override(&"font_size", 11)
		_option.toggled.connect(func(_on: bool) -> void: params_changed.emit())
		box.add_child(_option)
	if op == TargetOps.Op.BRIDGE:
		var row := HBoxContainer.new()
		_corners_label = _dim_label("corners 0 / 4")
		row.add_child(_corners_label)
		var clear := _small_button("Clear corners", "Forget the picked corners")
		clear.pressed.connect(func() -> void: clear_corners_requested.emit())
		row.add_child(clear)
		box.add_child(row)
	add_section(String(spec.get("title", "")), box, 280.0)
	reset_knobs()


func option() -> bool:
	return _option.button_pressed


func set_corners(n: int) -> void:
	if _corners_label != null:
		_corners_label.text = "corners %d / 4" % n


func fill_request(req: Dictionary) -> void:
	req["option"] = _option.button_pressed


func reset_knobs() -> void:
	_option.set_pressed_no_signal(op == TargetOps.Op.HULL)  # Hull deletes its originals by default, like the dock page


func option_check() -> CheckBox:
	return _option
