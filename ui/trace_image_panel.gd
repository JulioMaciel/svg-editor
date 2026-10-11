class_name TraceImagePanel
extends ContextPage
## Operation page for Trace Image (.claude/docs/RASTER_TRACE.md): a raster off the OS clipboard becomes a new grid
## asset. One of the user-held pages of the bottom ContextDock (CONTEXT_DOCK.md); `editor_shell._close_op_pages` closes
## the others before this one opens.
##
## Holds no image and no plan: the controller pushes the source and the traced art in (`preview`) and the report
## (`set_report`), and reads the five knobs back. Built entirely in `_init()` (no .tscn), like its siblings.

## A knob moved: the controller re-plans (it coalesces, the page does not debounce itself).
signal params_changed

const SIDES: Array[int] = [256, 384, 512]

var preview := TracePreview.new()

var _colors_slider := HSlider.new()
var _colors_value := Label.new()
var _smooth_slider := HSlider.new()
var _smooth_value := Label.new()
var _detail_slider := HSlider.new()
var _detail_value := Label.new()
var _side := OptionButton.new()
var _drop_bg := CheckBox.new()
var _summary: Label
var _warn: Label
var _refusal: Label


func _init() -> void:
	super()
	set_title("Trace Image")
	set_body_height(TALL_BODY_H - 40.0)
	set_readout_width(220.0)
	add_section("Preview", preview, TracePreview.SIDE * 2.0 + TracePreview.GAP)
	_build_controls()
	_build_report()
	_add_apply_cancel("Create asset", "Convert the traced art to a new grid asset and open it", "Discard the trace and close")


func _build_controls() -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 4)
	col.add_child(_range_row("colours", _colors_slider, _colors_value, 2.0, 24.0, 1.0, 12.0,
		func(_v: float) -> void: _changed(), 52.0, 150.0, 30.0))
	_colors_slider.tooltip_text = "How many flat colours the picture is reduced to. Each becomes one stacked shape."
	col.add_child(_range_row("smooth", _smooth_slider, _smooth_value, 0.25, 2.0, 0.05, 0.75,
		func(_v: float) -> void: _changed(), 52.0, 150.0, 40.0))
	_smooth_slider.tooltip_text = "How far the curves may drift from the pixel edge (working px). Higher = smoother and rounder."
	col.add_child(_range_row("min detail", _detail_slider, _detail_value, 1.0, 40.0, 1.0, 6.0,
		func(_v: float) -> void: _changed(), 52.0, 150.0, 30.0))
	_detail_slider.tooltip_text = "Specks and slivers under this many working px merge into their neighbour."
	_refresh_values()
	add_section("Trace", col, 290.0)

	var opts := VBoxContainer.new()
	opts.add_theme_constant_override(&"separation", 6)
	_drop_bg.text = "Drop background"
	_drop_bg.button_pressed = true
	_drop_bg.focus_mode = Control.FOCUS_NONE
	_drop_bg.add_theme_font_size_override(&"font_size", 11)
	_drop_bg.tooltip_text = "Remove the colour that fills the image border (pieces of it inside the art stay)."
	_drop_bg.toggled.connect(func(_on: bool) -> void: _changed())
	opts.add_child(_drop_bg)
	for s in SIDES:
		_side.add_item("%d px" % s)
	_side.select(1)
	_side.focus_mode = Control.FOCUS_NONE
	_side.add_theme_font_size_override(&"font_size", 11)
	_side.tooltip_text = "The longest side the image is traced at. Bigger keeps finer detail but takes longer."
	_side.item_selected.connect(func(_i: int) -> void: _changed())
	opts.add_child(_dim_label("Working size"))
	opts.add_child(_side)
	add_section("Image", opts, 120.0)


func _build_report() -> void:
	_summary = _readout_label()
	_warn = _readout_label(true)
	_refusal = _readout_label(true)


func _changed() -> void:
	_refresh_values()
	params_changed.emit()


func _refresh_values() -> void:
	_colors_value.text = "%d" % colors()
	_smooth_value.text = "%.2f" % smooth()
	_detail_value.text = "%d" % min_area()


# --- Knobs ----------------------------------------------------------------------------------------------------

func colors() -> int:
	return roundi(_colors_slider.value)


func smooth() -> float:
	return _smooth_slider.value


func min_area() -> int:
	return roundi(_detail_slider.value)


func drop_background() -> bool:
	return _drop_bg.button_pressed


func working_side() -> int:
	return SIDES[clampi(_side.selected, 0, SIDES.size() - 1)]


## Seeds the knobs without emitting (the controller restores them from Settings on open).
func seed_knobs(colors_n: int, smooth_px: float, min_px: int, drop_bg: bool, side: int) -> void:
	_colors_slider.set_value_no_signal(clampf(colors_n, _colors_slider.min_value, _colors_slider.max_value))
	_smooth_slider.set_value_no_signal(clampf(smooth_px, _smooth_slider.min_value, _smooth_slider.max_value))
	_detail_slider.set_value_no_signal(clampf(min_px, _detail_slider.min_value, _detail_slider.max_value))
	_drop_bg.set_pressed_no_signal(drop_bg)
	_side.select(maxi(0, SIDES.find(side)) if SIDES.has(side) else 1)
	_refresh_values()


# --- Readout --------------------------------------------------------------------------------------------------

## `plan` is a `RasterTrace.plan` result (or {} while nothing has finished): the figures, or why it refused.
## `grid_warnings`: what the grid conversion dropped, as one line (empty = nothing).
func set_report(plan: Dictionary, grid_warnings: String = "") -> void:
	var report: Dictionary = plan.get("report", {})
	var refusal: String = plan.get("refusal", "")
	_refusal.text = ("Nothing to create: " + refusal) if not refusal.is_empty() else ""
	_refusal.visible = not refusal.is_empty()
	if report.is_empty() or not refusal.is_empty():
		_summary.text = ""
		_summary.visible = false
	else:
		_summary.visible = true
		_summary.text = "%d colours, %d shapes, %d rings, %s anchors\n%d x %d px traced at %d x %d (%d ms)" % [
			int(report["colors"]), int(report["shapes"]), int(report["rings"]), _short(int(report["anchors"])),
			int(report["src_w"]), int(report["src_h"]), int(report["w"]), int(report["h"]), int(report["ms"])]
	_warn.text = grid_warnings
	_warn.visible = not grid_warnings.is_empty()
	set_apply_enabled(refusal.is_empty() and not report.is_empty())


func set_apply_enabled(on: bool) -> void:
	if _apply_btn != null:
		_apply_btn.disabled = not on


func set_source_size(w: int, h: int) -> void:
	set_context("pasted %d x %d px" % [w, h])


static func _short(n: int) -> String:
	return "%.1fk" % (float(n) / 1000.0) if n >= 1000 else str(n)
