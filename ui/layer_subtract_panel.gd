class_name LayerSubtractPanel
extends PanelContainer
## Floating overlay for the grid Subtract tool (see .claude/docs/LAYER_SUBTRACT.md), toggled by the
## toolbar's Subtract button. Anchors TOP-LEFT, joining GridFilterPanel and StrokePanel as a
## mutually-exclusive TRIO -- all three are user-held toggles rather than tool/mode-gated overlays
## like the bottom-left Dup Scale/Curve/Gradient trio, so they'd otherwise have nothing to arbitrate
## their shared corner; editor_shell closes whichever of the other two is open before opening this
## one, same precedent SvgFilterPanel/SvgColorsPanel already set for their shared bottom-left corner.
##
## Two OptionButtons (not MenuButtons/PopupMenus): an OptionButton is the one widget that displays
## its CURRENT choice, the whole point of a panel holding two pinned picks. Items are added via
## `add_item(label, id)` so the item id IS the layer id -- LayerMenu.rows() supplies the identical
## top-first, sub-layer-indented order the "Move to Layer" submenus already use, without going
## through LayerMenu.populate's own PopupMenu (which would bypass an OptionButton's own selection
## bookkeeping).
##
## Built entirely in _init() (no .tscn) -- the shell seeds this panel while it's still part of a
## detached, not-yet-in-tree subtree during boot, same reasoning as StrokePanel/GridFilterPanel.

signal layers_changed(cutter_layer: int, target_layer: int)  ## a picker changed -- immediate, no debounce
signal min_area_changed(area: float)                          ## debounced slider
signal swap_requested
signal apply_requested
signal cancel_requested
signal close_requested

const _INDENT := "      "  # LayerMenu._INDENT's own width, so sub-layer rows line up the same way
const DEBOUNCE_SEC := 0.1

var _vb: VBoxContainer
var _cutter_option := OptionButton.new()
var _target_option := OptionButton.new()
var _area_slider := HSlider.new()
var _area_value := Label.new()
var _count_label := Label.new()
var _detail_label := Label.new()
var _flatten_label := Label.new()
var _refusal_label := Label.new()
var _apply_btn: Button
var _cancel_btn: Button
var _close_btn: Button
var _swap_btn: Button
var _margin := 8.0
var _generation := 0


func _init() -> void:
	add_theme_stylebox_override(&"panel", ThemeProvider.make_floating_panel_style())
	_vb = VBoxContainer.new()
	_vb.add_theme_constant_override(&"separation", 6)
	add_child(_vb)

	_build_header()
	_vb.add_child(HSeparator.new())
	_build_picker_row("Cutter", _cutter_option, "The layer whose area is removed. Left completely untouched.")
	_build_picker_row("Target", _target_option, "The layer that gets cut. Its shapes are replaced by the result.")
	_build_swap_row()
	_vb.add_child(HSeparator.new())
	_build_slider_row()
	_vb.add_child(HSeparator.new())
	_build_report()
	_vb.add_child(HSeparator.new())
	_build_footer()


func _build_header() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var title := Label.new()
	title.text = "Subtract Layers"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	row.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_close_btn = Button.new()
	_close_btn.text = "X"
	_close_btn.flat = true
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.tooltip_text = "Close"
	_close_btn.pressed.connect(func() -> void: close_requested.emit())
	row.add_child(_close_btn)
	_vb.add_child(row)


func _build_picker_row(text: String, option: OptionButton, tip: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var label := _dim_label(text)
	label.custom_minimum_size.x = 48.0
	row.add_child(label)
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.tooltip_text = tip
	option.item_selected.connect(func(_idx: int) -> void: _emit_layers_changed())
	row.add_child(option)
	_vb.add_child(row)


func _build_swap_row() -> void:
	var row := HBoxContainer.new()
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_swap_btn = _small_button("Swap", "Exchange Cutter and Target")
	_swap_btn.pressed.connect(func() -> void: swap_requested.emit())
	row.add_child(_swap_btn)
	_vb.add_child(row)


func _build_slider_row() -> void:
	_vb.add_child(_dim_label("Drop regions under (cells^2)"))
	_vb.add_child(_range_row("min", _area_slider, _area_value,
		LayerSubtract.MIN_AREA, LayerSubtract.MAX_AREA, LayerSubtract.AREA_STEP, LayerSubtract.DEFAULT_AREA,
		_on_area_changed))
	_area_value.text = "%.1f" % LayerSubtract.DEFAULT_AREA


func _build_report() -> void:
	_vb.add_child(_count_label)
	_vb.add_child(_detail_label)
	_flatten_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_WARNING)
	_flatten_label.add_theme_font_size_override(&"font_size", 11)
	_flatten_label.visible = false
	_vb.add_child(_flatten_label)
	_refusal_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_WARNING)
	_refusal_label.add_theme_font_size_override(&"font_size", 11)
	_refusal_label.visible = false
	_vb.add_child(_refusal_label)
	_count_label.add_theme_font_size_override(&"font_size", 11)
	_detail_label.add_theme_font_size_override(&"font_size", 11)
	_detail_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)


func _build_footer() -> void:
	var row := HBoxContainer.new()
	_cancel_btn = _small_button("Cancel", "Discard the preview and close")
	_cancel_btn.pressed.connect(func() -> void: cancel_requested.emit())
	row.add_child(_cancel_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_apply_btn = _small_button("Apply", "Commit the subtraction")
	_apply_btn.disabled = true
	_apply_btn.pressed.connect(func() -> void: apply_requested.emit())
	row.add_child(_apply_btn)
	_vb.add_child(row)


# --- Small builders (StrokePanel/GridFilterPanel's own idiom -- each panel owns its own copy) ----

func _dim_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	l.add_theme_font_size_override(&"font_size", 11)
	return l


func _small_button(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.add_theme_font_size_override(&"font_size", 11)
	return b


## GridFilterPanel._range_row's shape, copied not promoted -- see the class doc.
func _range_row(tag: String, slider: HSlider, value_label: Label, lo: float, hi: float,
		step: float, start: float, on_changed: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var tag_label := _dim_label(tag)
	tag_label.custom_minimum_size.x = 22.0
	row.add_child(tag_label)
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.value = start
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(on_changed)
	row.add_child(slider)
	value_label.add_theme_font_size_override(&"font_size", 11)
	value_label.custom_minimum_size.x = 48.0
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)
	return row


func _on_area_changed(v: float) -> void:
	_area_value.text = "%.1f" % v
	_schedule_update()


func _emit_layers_changed() -> void:
	_generation += 1  # a discrete pick cancels any pending debounced slider emit
	layers_changed.emit(cutter_layer(), target_layer())


## Sliders debounce -- GridFilterPanel._schedule_update's identical generation-guarded idiom,
## including the synchronous fallback for a tree-less unit test.
func _schedule_update() -> void:
	_generation += 1
	var gen := _generation
	var tree := get_tree()
	if tree == null:
		min_area_changed.emit(_area_slider.value)
		return
	tree.create_timer(DEBOUNCE_SEC).timeout.connect(func() -> void:
		if gen == _generation:
			min_area_changed.emit(_area_slider.value))


# --- Public API ----------------------------------------------------------------------------------

## Rebuilds both pickers from `rows` (LayerMenu.rows' own shape: {"id","label","depth"}) and selects
## `cutter_layer`/`target_layer`, falling back to index 0/1 when a requested id no longer exists.
## Wrapped in set_block_signals so a programmatic resync never re-emits layers_changed back into
## the shell -- the same set_pressed_no_signal-style discipline every other panel here follows.
func set_layers(rows: Array[Dictionary], cutter_layer_id: int, target_layer_id: int) -> void:
	_cutter_option.set_block_signals(true)
	_target_option.set_block_signals(true)
	_cutter_option.clear()
	_target_option.clear()
	for row in rows:
		var label := _INDENT.repeat(int(row["depth"])) + String(row["label"])
		_cutter_option.add_item(label, int(row["id"]))
		_target_option.add_item(label, int(row["id"]))
	_select_or_fallback(_cutter_option, cutter_layer_id, 0)
	_select_or_fallback(_target_option, target_layer_id, mini(1, rows.size() - 1))
	_cutter_option.set_block_signals(false)
	_target_option.set_block_signals(false)


func _select_or_fallback(option: OptionButton, id: int, fallback_index: int) -> void:
	var idx := option.get_item_index(id)
	if idx == -1:
		idx = clampi(fallback_index, 0, maxi(option.item_count - 1, 0))
	if option.item_count > 0:
		option.select(idx)


func cutter_layer() -> int:
	return _cutter_option.get_selected_id()


func target_layer() -> int:
	return _target_option.get_selected_id()


func min_area() -> float:
	return _area_slider.value


## Pushes a LayerSubtract.plan() result into the readout + Apply's enablement.
func set_report(p: Dictionary) -> void:
	var refusal := String(p.get("refusal", ""))
	_refusal_label.text = refusal
	_refusal_label.visible = not refusal.is_empty()
	var changed := bool(p.get("changed", false))
	_apply_btn.disabled = not changed
	if not changed:
		_count_label.text = "" if not refusal.is_empty() else "Nothing to subtract"
		_detail_label.text = ""
		_flatten_label.visible = false
		return
	var faces: Array = p.get("faces", [])
	var outers := int(p.get("outers", 0))
	_count_label.text = "%d shape(s) -> %d region(s)" % [faces.size(), outers]
	var clauses: Array[String] = []
	var holes := int(p.get("holes", 0))
	if holes > 0:
		clauses.append("%d hole(s)" % holes)
	var discarded := int(p.get("discarded", 0))
	if discarded > 0:
		clauses.append("%d dropped" % discarded)
	var vanished := int(p.get("vanished", 0))
	if vanished > 0:
		clauses.append("%d shape(s) removed" % vanished)
	_detail_label.text = " -- ".join(clauses)
	var flattened := int(p.get("flattened", 0))
	_flatten_label.text = "%d curved shape(s) will be flattened" % flattened
	_flatten_label.visible = flattened > 0


## Anchors to the parent's TOP-left corner -- StrokePanel.anchor_top_left's exact sizing math (size
## from `_vb`'s combined minimum size plus the panel stylebox's OWN get_minimum_size(), never
## get_combined_minimum_size() on self). No ScrollContainer/host clamp needed -- this panel is short.
func anchor_top_left(margin: float = 8.0) -> void:
	_margin = margin
	var panel_margin := get_theme_stylebox(&"panel").get_minimum_size()
	var target_size := _vb.get_combined_minimum_size() + panel_margin
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 0.0
	anchor_bottom = 0.0
	offset_left = margin
	offset_right = margin + target_size.x
	offset_top = margin
	offset_bottom = margin + target_size.y


# --- Test seams ------------------------------------------------------------------------------------

func cutter_option() -> OptionButton:
	return _cutter_option


func target_option() -> OptionButton:
	return _target_option


func area_slider() -> HSlider:
	return _area_slider


func apply_button() -> Button:
	return _apply_btn


func cancel_button() -> Button:
	return _cancel_btn


func close_button() -> Button:
	return _close_btn


func swap_button() -> Button:
	return _swap_btn


func report_text() -> String:
	return "\n".join([_count_label.text, _detail_label.text, _flatten_label.text, _refusal_label.text])
