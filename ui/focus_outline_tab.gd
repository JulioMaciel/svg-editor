class_name FocusOutlineTab
extends FocusTab
## Focus Bench's Outline tab: sets (or, at width 0, removes) the outline of the step's shapes, previewed on After by writing the
## outline fields on the scratch clone. "Expand to shapes" turns each outline into real shapes (`OutlineExpand`).

signal expand_requested

var _width := SpinBox.new()
var _color := ColorPickerButton.new()
var _align := OptionButton.new()
var _join := OptionButton.new()


func _init() -> void:
	super(FocusOps.Tab.OUTLINE)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 3)
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override(&"separation", 6)
	row1.add_child(_dim_label("Width"))
	_width.min_value = 0.0
	_width.max_value = 64.0
	_width.step = OutlineRecipe.WIDTH_PRECISION
	_width.custom_arrow_step = OutlineRecipe.WIDTH_STEP_CELLS
	_width.suffix = OutlineRecipe.UNIT_SUFFIX
	_width.tooltip_text = "In grid units (cells). 0 removes the outline"
	_width.value_changed.connect(func(_v: float) -> void: params_changed.emit())
	row1.add_child(_width)
	_color.custom_minimum_size = Vector2(44, 22)
	_color.edit_alpha = true
	_color.color_changed.connect(func(_c: Color) -> void: params_changed.emit())
	row1.add_child(_color)
	box.add_child(row1)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override(&"separation", 6)
	for n in ["Inside", "Center", "Outside"]:
		_align.add_item(n)
	for n in ["Miter", "Round", "Bevel"]:
		_join.add_item(n)
	_align.item_selected.connect(func(_i: int) -> void: params_changed.emit())
	_join.item_selected.connect(func(_i: int) -> void: params_changed.emit())
	row2.add_child(_align)
	row2.add_child(_join)
	box.add_child(row2)
	var expand := _small_button("Expand to shapes", "Turn the outlines of these shapes into shapes of their own (one undo step)")
	expand.pressed.connect(func() -> void: expand_requested.emit())
	box.add_child(expand)
	add_section("Outline", box, 260.0)
	reset_knobs()


func fill_request(req: Dictionary) -> void:
	req["width_cells"] = _width.value
	req["color"] = _color.color
	req["align"] = _align.selected
	req["join"] = _join.selected


func reset_knobs() -> void:
	_width.set_value_no_signal(0.1)
	_color.color = Color.BLACK
	_align.select(FaceData.OutlineAlign.CENTER)
	_join.select(FaceData.OutlineJoin.ROUND)


func set_width(cells: float) -> void:
	_width.value = cells
