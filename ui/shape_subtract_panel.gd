class_name ShapeSubtractPanel
extends PanelContainer
## Floating overlay for the grid Subtract tool (see .claude/docs/SUBTRACT.md), toggled by the
## toolbar's Subtract button. Anchors TOP-LEFT, joining GridFilterPanel and StrokePanel as a
## mutually-exclusive TRIO -- all three are user-held toggles rather than tool/mode-gated overlays
## like the bottom-left Dup Scale/Curve/Gradient trio, so they'd otherwise have nothing to arbitrate
## their shared corner; editor_shell closes whichever of the other two is open before opening this
## one, same precedent SvgFilterPanel/SvgColorsPanel already set for their shared bottom-left corner.
##
## One picker, the CUTTER (a TargetPickRow, TARGET_PICK.md): the shapes to cut are the canvas SELECTION, and
## the cutter is the shape the user picks on the canvas (it used to be the front-most selected one, shown
## read-only). The panel REPORTS what the current selection resolved to and owns the one other control that
## is genuinely its own, the area slider. That readout is fed from the plan, never re-derived here --
## the panel has no document reference at all.
##
## Serves BOTH toolbar Subtract buttons -- `set_mode(z)` relabels it for the Z (trim-by-paint-order)
## op, whose plan dictionary is the same shape, so the slider, the report and Apply are shared
## rather than duplicated into a second panel.
##
## Built entirely in _init() (no .tscn) -- the shell seeds this panel while it's still part of a
## detached, not-yet-in-tree subtree during boot, same reasoning as StrokePanel/GridFilterPanel.

signal min_area_changed(area: float)  ## debounced slider
signal pick_toggled(on: bool)  ## the cutter row's Pick button
signal apply_requested
signal cancel_requested
signal close_requested

const DEBOUNCE_SEC := 0.1
## Raw HSlider resolution the min-area slider drags over -- mapped log-scale onto
## [ShapeSubtract.MIN_AREA, MAX_AREA] by `_slider_to_area`, GridFilterPanel's own area-slider idiom
## (`ui/grid_filter_panel.gd`'s `_slider_to_area`/`AREA_STEPS`) since MIN_AREA..MAX_AREA now spans
## four orders of magnitude -- a fixed linear step could not reach both a 0.5-cell sliver and a
## 500-cell one. Unlike GridFilterPanel's own slider, this one's domain is the FIXED absolute
## MIN_AREA..MAX_AREA span, not the current selection's own area range -- see SUBTRACT.md "Units:
## cells², absolute".
const AREA_LOG_STEPS := 1000.0

var _vb: VBoxContainer
var _title := Label.new()
var _cutter_row: TargetPickRow
var _hint_label: Label
var _targets_label := Label.new()
## false = "the picked shape cuts the rest" (ShapeSubtract.plan), true = "every shape loses what
## the ones in front of it cover" (ShapeSubtract.plan_z). Display only -- the shell owns the mode and
## picks the planner; this just relabels, since the two reports are the same shape.
var _z := false
var _area_slider := HSlider.new()
var _area_value := Label.new()
var _count_label := Label.new()
var _detail_label := Label.new()
var _flatten_label := Label.new()
var _refusal_label := Label.new()
var _apply_btn: Button
var _cancel_btn: Button
var _close_btn: Button
var _margin := 8.0
var _generation := 0


func _init() -> void:
	add_theme_stylebox_override(&"panel", ThemeProvider.make_floating_panel_style())
	_vb = VBoxContainer.new()
	_vb.add_theme_constant_override(&"separation", 6)
	add_child(_vb)

	_build_header()
	_vb.add_child(HSeparator.new())
	_build_pick_rows()
	_vb.add_child(HSeparator.new())
	_build_slider_row()
	_vb.add_child(HSeparator.new())
	_build_report()
	_vb.add_child(HSeparator.new())
	_build_footer()


func _build_header() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	_title.text = "Subtract Shapes"
	_title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	row.add_child(_title)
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


## The cutter is picked (Pick, then a click on a shape); the shapes it cuts are the selection, read-only.
## The hint spells out the rule a greyed-out control could not.
func _build_pick_rows() -> void:
	_cutter_row = TargetPickRow.new("Cutter",
		"The shape picked on the canvas. Its area is removed from the selected shapes. Left completely untouched.")
	_cutter_row.pick_toggled.connect(func(on: bool) -> void: pick_toggled.emit(on))
	_vb.add_child(_cutter_row)
	_vb.add_child(_pick_row("Cuts", _targets_label,
		"Every selected shape except the cutter. Each is replaced by what survives the cut."))
	_hint_label = _dim_label("Select the shapes to cut, then pick the cutter")
	_hint_label.add_theme_font_size_override(&"font_size", 10)
	_vb.add_child(_hint_label)
	_clear_picks()


func _pick_row(text: String, value: Label, tip: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var label := _dim_label(text)
	label.custom_minimum_size.x = 48.0
	label.tooltip_text = tip
	row.add_child(label)
	value.add_theme_font_size_override(&"font_size", 11)
	value.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.clip_text = true
	value.tooltip_text = tip
	row.add_child(value)
	return row


func _build_slider_row() -> void:
	_vb.add_child(_dim_label("Drop regions under (cells^2)"))
	_vb.add_child(_range_row("min", _area_slider, _area_value,
		0.0, AREA_LOG_STEPS, 1.0, _area_to_slider(ShapeSubtract.DEFAULT_AREA),
		_on_area_changed))
	_area_value.text = _format_area(ShapeSubtract.DEFAULT_AREA)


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


func _on_area_changed(_v: float) -> void:
	_area_value.text = _format_area(min_area())
	_schedule_update()


## The slider debounces -- GridFilterPanel._schedule_update's identical generation-guarded idiom,
## including the synchronous fallback for a tree-less unit test.
func _schedule_update() -> void:
	_generation += 1
	var gen := _generation
	var tree := get_tree()
	if tree == null:
		min_area_changed.emit(min_area())
		return
	tree.create_timer(DEBOUNCE_SEC).timeout.connect(func() -> void:
		if gen == _generation:
			min_area_changed.emit(min_area()))


## Maps the raw 0..AREA_LOG_STEPS slider position onto [ShapeSubtract.MIN_AREA, MAX_AREA], log-scaled
## so both ends of a four-order-of-magnitude span stay reachable -- GridFilterPanel's own
## `_slider_to_area` idiom, over a fixed absolute domain instead of the current selection's range
## (this floor is absolute cells², not selection-relative -- see SUBTRACT.md). MIN_AREA > 0.0 here,
## unlike GridFilterPanel's own area_min which can be exactly 0.0, so no epsilon offset is needed to
## keep `log()` finite.
func _slider_to_area(v: float) -> float:
	var t := v / AREA_LOG_STEPS
	return exp(lerp(log(ShapeSubtract.MIN_AREA), log(ShapeSubtract.MAX_AREA), t))


## `_slider_to_area`'s inverse, so a caller can seed the slider from a real area value (the default,
## here) and the panel shows the same number back.
func _area_to_slider(a: float) -> float:
	var lo := log(ShapeSubtract.MIN_AREA)
	var hi := log(ShapeSubtract.MAX_AREA)
	var t := (log(clampf(a, ShapeSubtract.MIN_AREA, ShapeSubtract.MAX_AREA)) - lo) / (hi - lo)
	return clampf(t, 0.0, 1.0) * AREA_LOG_STEPS


## GridFilterPanel._format_area's own tiering, so the two area readouts in this app agree on how
## a number reads at a glance.
func _format_area(a: float) -> String:
	if a >= 100.0:
		return "%.0f" % a
	if a >= 10.0:
		return "%.1f" % a
	if a >= 0.1:
		return "%.2f" % a
	return "%.3f" % a


# --- Public API ----------------------------------------------------------------------------------

func min_area() -> float:
	return _slider_to_area(_area_slider.value)


## Which of the two ops this panel is currently reporting on -- see `_z`. Z mode has no single
## cutter, so its row is hidden outright rather than left showing a stale "--": every selected shape
## both cuts and is cut, and the only thing worth naming is how many were replaced.
func set_mode(z: bool) -> void:
	if z != _z and _area_slider != null:
		# Each op has its own sensible floor -- Z keeps every visible region by default (see
		# ShapeSubtract.Z_DEFAULT_AREA) -- so a mode SWITCH moves the slider to it. Silent: the shell
		# re-plans right after any mode change anyway.
		var area := ShapeSubtract.Z_DEFAULT_AREA if z else ShapeSubtract.DEFAULT_AREA
		_area_slider.set_value_no_signal(_area_to_slider(area))
		_area_value.text = _format_area(min_area())
	_z = z
	_title.text = "Subtract Z" if z else "Subtract Shapes"
	if _cutter_row != null:
		_cutter_row.visible = not z
	if _hint_label != null:
		_hint_label.text = ("Each shape loses what the selected shapes in front of it cover"
			if z else "Select the shapes to cut, then pick the cutter")


func is_z_mode() -> bool:
	return _z


## The armed look of the cutter row's Pick button, silent (the shell drives it from TargetPick).
func set_picking(on: bool) -> void:
	_cutter_row.set_picking(on)


## A Pick button outside the op's mode gate (Face or Shape mode) is greyed.
func set_pick_enabled(on: bool) -> void:
	_cutter_row.set_enabled(on)


## Names the resolved pick. `cutter_name` is already the shell's display text for that face (its own
## name, or its "Shape N" fallback) -- the panel holds no document reference and never derives one.
## `whole_asset` names Subtract Z's nothing-selected fallback, so the readout says what is covered.
func set_picks(cutter_name: String, target_count: int, whole_asset: bool = false) -> void:
	if cutter_name.is_empty() and target_count == 0:
		_clear_picks()
		return
	_cutter_row.set_value(cutter_name)
	_targets_label.text = ("%d shape(s), whole asset" if whole_asset else "%d shape(s)") % target_count


func _clear_picks() -> void:
	_cutter_row.set_value("")
	_targets_label.text = "--"


## Pushes a ShapeSubtract.plan() result into the readout + Apply's enablement.
func set_report(p: Dictionary) -> void:
	var refusal := String(p.get("refusal", ""))
	_refusal_label.text = refusal
	_refusal_label.visible = not refusal.is_empty()
	# A missing step (no cutter picked yet, nothing selected to cut) reads dim; a real reason stays red.
	_refusal_label.add_theme_color_override(&"font_color",
		ThemeProvider.COLOR_TEXT if bool(p.get("guide", false)) else ThemeProvider.COLOR_WARNING)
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
	var parts := int(p.get("parts", 0))
	if parts > 0:
		clauses.append("%d split around a hole" % parts)
	var refit := int(p.get("refit", 0))
	if refit > 0:
		clauses.append("%d kept curves" % refit)
	var discarded := int(p.get("discarded", 0))
	if discarded > 0:
		clauses.append("%d dropped" % discarded)
	var vanished := int(p.get("vanished", 0))
	if vanished > 0:
		clauses.append("%d shape(s) removed" % vanished)
	# Z leaves a shape untrimmed rather than change how it renders: a Border or Stroke would lose or
	# gain an edge, and a ring that will not rebuild exactly is not refit (ShapeSubtract.plan_z).
	var kept := int(p.get("kept_border", 0)) + int(p.get("kept_stroke", 0)) + int(p.get("kept_complex", 0))
	if kept > 0:
		clauses.append("%d kept as is" % kept)
	_detail_label.text = " -- ".join(clauses)
	var flattened := int(p.get("flattened", 0))
	# Cleared, not just hidden, when there is nothing to warn about -- a stale string on an invisible
	# label still reads back out of report_text().
	_flatten_label.text = "%d curved shape(s) could not keep their curves" % flattened if flattened > 0 else ""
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

func cutter_label() -> Label:
	return _cutter_row.value_label()


func cutter_row() -> TargetPickRow:
	return _cutter_row


func targets_label() -> Label:
	return _targets_label


func area_slider() -> HSlider:
	return _area_slider


func apply_button() -> Button:
	return _apply_btn


func cancel_button() -> Button:
	return _cancel_btn


func close_button() -> Button:
	return _close_btn


func report_text() -> String:
	return "\n".join([_count_label.text, _detail_label.text, _flatten_label.text, _refusal_label.text])
