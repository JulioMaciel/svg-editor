class_name FocusSimplifyTab
extends FocusTab
## Focus Bench's Simplify tab: the max drift of a simplified outline in EXPORT PIXELS (log slider + exact spinbox), previewed on
## After as a ghost (`ShapeSimplify.plan_tol`). Finer than the dock page's 0-100 strength: this one names the pixels.

const MIN_PX := 0.05
const MAX_PX := 8.0
const DEFAULT_PX := 0.5

var _slider := HSlider.new()
var _spin := SpinBox.new()
var _syncing := false


func _init() -> void:
	super(FocusOps.Tab.SIMPLIFY)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 3)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	row.add_child(_dim_label("Drift"))
	_slider.min_value = 0.0
	_slider.max_value = 1.0
	_slider.step = 0.001
	_slider.custom_minimum_size.x = 180.0
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_slider.value_changed.connect(_on_slider)
	row.add_child(_slider)
	_spin.min_value = MIN_PX
	_spin.max_value = MAX_PX
	_spin.step = 0.01
	_spin.suffix = "px"
	_spin.value_changed.connect(_on_spin)
	row.add_child(_spin)
	box.add_child(row)
	var note := _dim_label("How far an outline may move to lose anchors (export px). Small keeps the art; large flattens it.")
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = 260.0
	box.add_child(note)
	add_section("Simplify", box, 280.0)
	reset_knobs()


func tol_px() -> float:
	return _spin.value


func set_tol_px(px: float) -> void:
	_set_px(px)
	params_changed.emit()


func fill_request(req: Dictionary) -> void:
	req["tol_px"] = tol_px()


func reset_knobs() -> void:
	_set_px(DEFAULT_PX)


func _set_px(px: float) -> void:
	_syncing = true
	var v := clampf(px, MIN_PX, MAX_PX)
	_spin.value = v
	_slider.value = log(v / MIN_PX) / log(MAX_PX / MIN_PX)
	_syncing = false


func _on_slider(t: float) -> void:
	if _syncing:
		return
	_syncing = true
	_spin.value = snappedf(MIN_PX * pow(MAX_PX / MIN_PX, t), 0.01)
	_syncing = false
	params_changed.emit()


func _on_spin(v: float) -> void:
	if _syncing:
		return
	_syncing = true
	_slider.value = log(clampf(v, MIN_PX, MAX_PX) / MIN_PX) / log(MAX_PX / MIN_PX)
	_syncing = false
	params_changed.emit()
