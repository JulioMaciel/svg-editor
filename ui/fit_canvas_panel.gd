class_name FitCanvasPanel
extends ContextPage
## Operation page for Fit Canvas (see .claude/docs/FIT_CANVAS.md), toggled by the toolbar's Scale button.
## One of the user-held pages of the bottom ContextDock (CONTEXT_DOCK.md); editor_shell closes the other
## op pages before opening this one (`_close_op_pages`).
##
## Unlike its siblings it is NOT scoped by the selection: a fit resizes the whole asset, so the
## panel owns three controls of its own -- the Target frame (a discrete slider over
## FitCanvas.ladder), Detail (how many baked texels of the finished sprite Simplify may give up, 0 =
## off) and the Whole cells checkbox -- and REPORTS everything else from the plan. It holds no
## document reference at all, ShapeSubtractPanel's own rule: the shell pushes the ladder in
## (`set_ladder`) and the plan out (`set_report`).
##
## Built entirely in _init() (no .tscn) -- the shell seeds this panel while it is still part of a
## detached, not-yet-in-tree subtree during boot, same reasoning as its siblings.

## Debounced: the target, detail or whole-cells control moved -- the shell re-plans and re-arms the
## ghost. One signal for all three, since they share one plan.
signal params_changed

## A fit plan restores snapshots and can run the reducer over a whole document, so it debounces a
## touch longer than the per-selection panels do.
const DEBOUNCE_SEC := 0.15

var _now_label := Label.new()
var _target_slider := HSlider.new()
var _target_value := Label.new()
var _detail_slider := HSlider.new()
var _detail_value := Label.new()
var _whole_cells := CheckBox.new()
var _count_label: Label
var _detail_label: Label
var _warn_label: Label
var _refusal_label: Label
var _generation := 0
var _ladder := PackedInt32Array()


func _init() -> void:
	super()
	set_title("Fit Canvas")
	_build_controls()
	_build_report()
	_add_apply_cancel("Apply", "Fit the asset to the target frame", "Discard the preview and close")


func _build_controls() -> void:
	var frame := VBoxContainer.new()
	frame.add_theme_constant_override(&"separation", 4)
	_now_label.add_theme_font_size_override(&"font_size", 11)
	_now_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	frame.add_child(_now_label)
	frame.add_child(_range_row("size", _target_slider, _target_value, 0.0, 1.0, 1.0, 0.0,
		_on_target_changed, 28.0, 180.0, 64.0))
	_target_slider.editable = false
	_target_slider.ticks_on_borders = true  # a discrete slider: show the smallest and largest option too
	_target_value.text = "--"
	add_section("Target frame", frame, 300.0)

	var detail := VBoxContainer.new()
	detail.add_theme_constant_override(&"separation", 4)
	detail.add_child(_range_row("amt", _detail_slider, _detail_value, 0.0, 100.0, 1.0,
		FitCanvas.DEFAULT_STRENGTH, _on_detail_changed, 28.0, 180.0, 56.0))
	_detail_slider.tooltip_text = "How many baked texels of the finished sprite Simplify may give up. 0 = off (a pure resize)."
	_detail_value.text = _format_detail(FitCanvas.DEFAULT_STRENGTH)

	_whole_cells.text = "Whole cells"
	_whole_cells.focus_mode = Control.FOCUS_NONE
	_whole_cells.add_theme_font_size_override(&"font_size", 11)
	_whole_cells.tooltip_text = "Round every vertex to a whole cell. A shape rounding would break keeps its 0.1 positions."
	_whole_cells.toggled.connect(func(_on: bool) -> void: _schedule_update())
	detail.add_child(_whole_cells)
	add_section("Detail", detail, 290.0)


func _build_report() -> void:
	_count_label = _readout_label()
	_detail_label = _readout_label()
	_detail_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_warn_label = _readout_label(true)
	_warn_label.visible = false
	_refusal_label = _readout_label(true)
	_refusal_label.visible = false


func _on_target_changed(_v: float) -> void:
	_target_value.text = "%d cells" % target_cells() if target_cells() > 0 else "--"
	_schedule_update()


func _on_detail_changed(_v: float) -> void:
	_detail_value.text = _format_detail(strength())
	_schedule_update()


## The controls debounce -- GridFilterPanel._schedule_update's identical generation-guarded idiom,
## including the synchronous fallback for a tree-less unit test.
func _schedule_update() -> void:
	_generation += 1
	var gen := _generation
	# is_inside_tree() first: get_tree() on a detached node does not merely return null, it pushes an
	# engine error onto stderr -- which the project's headless parse check reads for real failures.
	var tree := get_tree() if is_inside_tree() else null
	if tree == null:
		params_changed.emit()
		return
	tree.create_timer(DEBOUNCE_SEC).timeout.connect(func() -> void:
		if gen == _generation:
			params_changed.emit())


func _format_detail(s: float) -> String:
	return "off" if s <= 0.0 else "%d%%" % int(round(s))


# --- Public API ----------------------------------------------------------------------------------

## The chosen target frame in cells, 0 when the asset offers none.
func target_cells() -> int:
	if _ladder.is_empty():
		return 0
	return _ladder[clampi(int(round(_target_slider.value)), 0, _ladder.size() - 1)]


func strength() -> float:
	return _detail_slider.value


## Silent seed of the detail slider (the sticky last-applied value); the shell re-plans after.
func set_strength(s: float) -> void:
	_detail_slider.set_value_no_signal(clampf(s, 0.0, 100.0))
	_detail_value.text = _format_detail(strength())


func whole_cells() -> bool:
	return _whole_cells.button_pressed


## Pushes the asset's own ladder (FitCanvas.ladder, ascending) into the target slider. The previous
## target is kept when it is still on the ladder, else the LARGEST option is chosen -- the mildest
## step down. Never emits: the shell calls this from inside its own re-plan.
func set_ladder(ladder: PackedInt32Array, current: Vector2i, fitting: int) -> void:
	var previous := target_cells()
	_ladder = ladder
	_now_label.text = "Now %d x %d cells (fits %d x %d)" % [current.x, current.y, fitting, fitting]
	if ladder.is_empty():
		_target_slider.editable = false
		_target_slider.tick_count = 0
		_target_slider.set_value_no_signal(0.0)
		_target_value.text = "--"
		return
	_target_slider.editable = true
	_target_slider.min_value = 0.0
	_target_slider.max_value = float(ladder.size() - 1)
	_target_slider.tick_count = ladder.size() if ladder.size() > 1 else 0
	var idx := ladder.find(previous)
	if idx == -1:
		idx = ladder.size() - 1
	_target_slider.set_value_no_signal(float(idx))
	_target_value.text = "%d cells" % ladder[idx]


## Pushes a FitCanvas.plan() result into the readout + Apply's enablement.
func set_report(p: Dictionary) -> void:
	var refusal := String(p.get("refusal", ""))
	_refusal_label.text = refusal
	_refusal_label.visible = not refusal.is_empty()
	var changed := bool(p.get("changed", false))
	_apply_btn.disabled = not changed
	if not changed:
		_count_label.text = "" if not refusal.is_empty() else "Already fits at this size"
		_detail_label.text = ""
		_warn_label.text = ""
		_warn_label.visible = false
		return
	var bf: Vector2i = p.get("before_frame", Vector2i.ZERO)
	var af: Vector2i = p.get("after_frame", Vector2i.ZERO)
	_count_label.text = "%d x %d -> %d x %d cells" % [bf.x, bf.y, af.x, af.y]

	var lines: Array[String] = []
	lines.append("%.1f -> %.1f texels/cell, atlas area %d%%" % [
		float(p.get("before_texels", 0.0)), float(p.get("after_texels", 0.0)), _atlas_pct(p)])
	var before_v := int(p.get("before_vertices", 0))
	var after_v := int(p.get("after_vertices", 0))
	var pct := 0
	if before_v > 0:
		pct = int(round(100.0 * float(before_v - after_v) / float(before_v)))
	lines.append("%d -> %d vertices (-%d%%)" % [before_v, after_v, pct])
	var clauses: Array[String] = []
	var shapes := int(p.get("shapes_simplified", 0))
	if shapes > 0:
		clauses.append("%d shape(s) simplified" % shapes)
	var curved := int(p.get("curved", 0))
	if curved > 0:
		clauses.append("%d curved edges" % curved)
	var rebuilt := int(p.get("outlines_rebuilt", 0))
	if rebuilt > 0:
		clauses.append("%d Layer Outline(s) rebuilt" % rebuilt)
	var nudged := int(p.get("rescued", 0)) + int(p.get("repaired", 0))
	if nudged > 0:
		clauses.append("%d shape(s) nudged on the 0.1 grid to stay intact" % nudged)
	if not clauses.is_empty():
		lines.append(" -- ".join(clauses))
	_detail_label.text = "\n".join(lines)

	# Cleared, not just hidden, when there is nothing to warn about -- a stale string on an
	# invisible label still reads back out of report_text().
	var warnings: Array[String] = []
	if bool(p.get("budget_exceeded", false)):
		warnings.append("Too many vertices to simplify -- scaled only")
	var refused := int(p.get("simplify_refused", 0))
	if refused > 0:
		warnings.append("%d shape(s) not simplified -- would self-cross or share an edge" % refused)
	var skipped := int(p.get("skipped_large", 0))
	if skipped > 0:
		warnings.append("%d shape(s) too large to simplify" % skipped)
	var kept := int(p.get("snap_reverted", 0))
	if kept > 0:
		warnings.append("%d shape(s) kept off the whole-cell grid -- rounding would break them" % kept)
	var lost := int(p.get("outlines_lost", 0))
	if lost > 0:
		warnings.append("%d Layer Outline(s) could not be rebuilt -- add them again" % lost)
	var collapsed := int(p.get("collapsed", 0))
	if collapsed > 0:
		warnings.append("%d shape(s) shrank below the 0.1 grid and are dropped" % collapsed)
	var degraded := int(p.get("degraded", 0))
	if degraded > 0:
		warnings.append("%d shape(s) cross themselves at this size and may not fill" % degraded)
	_warn_label.text = "\n".join(warnings)
	_warn_label.visible = not warnings.is_empty()


## The baked atlas footprint after the fit as a percentage of before (area of the SDF/colour page).
func _atlas_pct(p: Dictionary) -> int:
	var b: Vector2i = p.get("before_bake", Vector2i.ZERO)
	var a: Vector2i = p.get("after_bake", Vector2i.ZERO)
	var before_area := b.x * b.y
	if before_area <= 0:
		return 100
	return int(round(100.0 * float(a.x * a.y) / float(before_area)))




# --- Test seams ------------------------------------------------------------------------------------

func now_text() -> String:
	return _now_label.text


func target_text() -> String:
	return _target_value.text


func target_slider() -> HSlider:
	return _target_slider


func detail_slider() -> HSlider:
	return _detail_slider


func whole_cells_box() -> CheckBox:
	return _whole_cells


func report_text() -> String:
	return "\n".join([_count_label.text, _detail_label.text, _warn_label.text, _refusal_label.text])
