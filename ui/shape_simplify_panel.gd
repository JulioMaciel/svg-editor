class_name ShapeSimplifyPanel
extends PanelContainer
## Floating overlay for the grid Simplify tool (see .claude/docs/SIMPLIFY.md), toggled by the
## toolbar's Simplify button. Anchors TOP-LEFT, joining GridFilterPanel, StrokePanel and
## ShapeSubtractPanel as a mutually-exclusive QUARTET -- all four are user-HELD toggles rather than
## tool/mode-gated overlays like the bottom-left Dup Scale/Curve/Gradient trio, so they'd otherwise
## have nothing to arbitrate their shared corner; editor_shell closes the other three before opening
## this one (`_close_top_left_overlays`).
##
## No pickers: the op is scoped by the canvas SELECTION, so the panel only REPORTS what that
## selection resolved to and owns the one control that is genuinely its own, the strength slider.
## The readout is fed from the plan and never re-derived here -- the panel holds no document
## reference at all, ShapeSubtractPanel's own rule.
##
## Built entirely in _init() (no .tscn) -- the shell seeds this panel while it's still part of a
## detached, not-yet-in-tree subtree during boot, same reasoning as StrokePanel/GridFilterPanel.

signal strength_changed(strength: float)  ## debounced slider
signal apply_requested
signal cancel_requested
signal close_requested

## ShapeSubtractPanel's own value. A CurveReduce.at() replay off the editor_shell-owned
## ShapeSimplify.Cache is cheap once warm, but `plan()`'s per-face SIMPLE-ring check
## (RingRefit.is_simple_ring, real ear clipping) and ghost triangulation are not, and neither
## scales down for a whole-selection plan over hundreds of faces -- a shorter debounce here
## measured seconds of extra, avoidable full-selection replans on a real large asset
## (2026-09-22). See editor_shell._refresh_simplify_preview's own anchor-budget guard for the
## rest of that fix.
const DEBOUNCE_SEC := 0.1
## Raw HSlider resolution the strength slider drags over. The slider itself is LINEAR in strength
## (0..100 is what the user reads); the log map onto a real max-drift tolerance lives in
## ShapeSimplify.tolerance_for, so `plan()` and this readout can never disagree about what a
## strength means.
const STRENGTH_STEPS := 100.0

var _vb: VBoxContainer
var _title := Label.new()
var _shapes_label := Label.new()
var _hint_label: Label
var _strength_slider := HSlider.new()
var _strength_value := Label.new()
var _count_label := Label.new()
var _detail_label := Label.new()
var _warn_label := Label.new()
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
	_title.text = "Simplify Shapes"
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


## Read-only: the selection decides the scope, so there is nothing to edit here.
func _build_pick_rows() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var tip := "Every selected shape. Each keeps its name, tags, paint and z-order."
	var label := _dim_label("Shapes")
	label.custom_minimum_size.x = 48.0
	label.tooltip_text = tip
	row.add_child(label)
	_shapes_label.add_theme_font_size_override(&"font_size", 11)
	_shapes_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_shapes_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shapes_label.clip_text = true
	_shapes_label.tooltip_text = tip
	row.add_child(_shapes_label)
	_vb.add_child(row)
	_hint_label = _dim_label("Vertices are merged into curved edges")
	_hint_label.add_theme_font_size_override(&"font_size", 10)
	_vb.add_child(_hint_label)
	_clear_picks()


func _build_slider_row() -> void:
	_vb.add_child(_dim_label("Strength"))
	_vb.add_child(_range_row("amt", _strength_slider, _strength_value,
		0.0, STRENGTH_STEPS, 1.0, ShapeSimplify.DEFAULT_STRENGTH, _on_strength_changed))
	_strength_value.text = _format_strength(ShapeSimplify.DEFAULT_STRENGTH)


func _build_report() -> void:
	_vb.add_child(_count_label)
	_vb.add_child(_detail_label)
	_warn_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_WARNING)
	_warn_label.add_theme_font_size_override(&"font_size", 11)
	_warn_label.visible = false
	_vb.add_child(_warn_label)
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
	_apply_btn = _small_button("Apply", "Commit the simplification")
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


## GridFilterPanel._range_row's shape, copied not promoted -- see ShapeSubtractPanel's class doc.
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


func _on_strength_changed(_v: float) -> void:
	_strength_value.text = _format_strength(strength())
	_schedule_update()


## The slider debounces -- GridFilterPanel._schedule_update's identical generation-guarded idiom,
## including the synchronous fallback for a tree-less unit test.
func _schedule_update() -> void:
	_generation += 1
	var gen := _generation
	# is_inside_tree() first: get_tree() on a detached node does not merely return null, it pushes an
	# engine error onto stderr -- which the project's headless parse check reads for real failures.
	var tree := get_tree() if is_inside_tree() else null
	if tree == null:
		strength_changed.emit(strength())
		return
	tree.create_timer(DEBOUNCE_SEC).timeout.connect(func() -> void:
		if gen == _generation:
			strength_changed.emit(strength()))


func _format_strength(s: float) -> String:
	return "%d%%" % int(round(s))


# --- Public API ----------------------------------------------------------------------------------

func strength() -> float:
	return _strength_slider.value


## Seeds the slider with the shell's sticky last-applied strength WITHOUT emitting
## `strength_changed` -- the shell plans right after seeding, so an emit would only queue a
## duplicate plan. Bumping `_generation` also voids a debounce still pending from before the seed
## (a drag, then Cancel and reopen inside DEBOUNCE_SEC).
func set_strength(s: float) -> void:
	_generation += 1
	_strength_slider.set_value_no_signal(clampf(s, 0.0, STRENGTH_STEPS))
	_strength_value.text = _format_strength(strength())


## How many shapes the current selection resolved to. Fed by the shell, which owns the document.
## `whole_asset` names the nothing-selected fallback, so the readout says what is covered.
func set_picks(eligible: int, whole_asset: bool = false) -> void:
	if eligible <= 0:
		_clear_picks()
		return
	_shapes_label.text = ("%d shape(s), whole asset" if whole_asset else "%d shape(s)") % eligible


func _clear_picks() -> void:
	_shapes_label.text = "--"


## Pushes a ShapeSimplify.plan() result into the readout + Apply's enablement.
func set_report(p: Dictionary) -> void:
	var refusal := String(p.get("refusal", ""))
	_refusal_label.text = refusal
	_refusal_label.visible = not refusal.is_empty()
	var changed := bool(p.get("changed", false))
	_apply_btn.disabled = not changed
	if not changed:
		_count_label.text = "" if not refusal.is_empty() else "Nothing to simplify at this strength"
		_detail_label.text = ""
		_warn_label.text = ""
		_warn_label.visible = false
		return
	var before := int(p.get("before", 0))
	var after := int(p.get("after", 0))
	var pct := 0
	if before > 0:
		pct = int(round(100.0 * float(before - after) / float(before)))
	_count_label.text = "%d -> %d vertices (-%d%%)" % [before, after, pct]
	var clauses: Array[String] = []
	clauses.append("%d shape(s)" % int(p.get("shapes", 0)))
	var curved := int(p.get("curved", 0))
	if curved > 0:
		clauses.append("%d curved edges" % curved)
	var corners := int(p.get("corners", 0))
	if corners > 0:
		clauses.append("%d corners kept" % corners)
	var pinned := int(p.get("pinned", 0))
	if pinned > 0:
		clauses.append("%d pinned" % pinned)
	# Informational, not a warning: CurveReduce's forbidden-pair mechanism (.claude/docs/SIMPLIFY.md)
	# keeps ONE vertex around a shared edge rather than skipping the whole shape, so this just names
	# that it happened -- nothing was refused.
	var blocked := int(p.get("blocked", 0))
	if blocked > 0:
		clauses.append("%d kept a vertex to protect a neighbour's edge" % blocked)
	_detail_label.text = " -- ".join(clauses)

	# Cleared, not just hidden, when there is nothing to warn about -- a stale string on an
	# invisible label still reads back out of report_text().
	var warnings: Array[String] = []
	var frozen := int(p.get("borders_frozen", 0))
	if frozen > 0:
		warnings.append("%d Border(s) will stop tracking their shape" % frozen)
	var refused := int(p.get("refused", 0))
	if refused > 0:
		warnings.append("%d shape(s) skipped -- would self-cross" % refused)
	var skipped := int(p.get("skipped_large", 0))
	if skipped > 0:
		warnings.append("%d shape(s) too large to simplify" % skipped)
	_warn_label.text = "\n".join(warnings)
	_warn_label.visible = not warnings.is_empty()


## Shown instead of `set_report` when `editor_shell` skips the live `plan()` call outright because
## the selection is over `ShapeSimplify.LIVE_PREVIEW_ANCHOR_BUDGET` (see that constant's own doc
## comment) -- no ghost, no before/after counts, but Apply stays enabled: pressing it always runs the
## real `plan()`/`apply()` regardless of this skip, a deliberate one-time wait rather than a
## live-dragging freeze.
func set_preview_skipped(anchor_total: int) -> void:
	_refusal_label.text = ""
	_refusal_label.visible = false
	_apply_btn.disabled = false
	_count_label.text = "Selection too large to preview live (%d anchors)" % anchor_total
	_detail_label.text = "Apply will still simplify"
	_warn_label.text = ""
	_warn_label.visible = false


## Anchors to the parent's TOP-left corner -- ShapeSubtractPanel.anchor_top_left's exact sizing math
## (size from `_vb`'s combined minimum size plus the panel stylebox's OWN get_minimum_size(), never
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

func shapes_label() -> Label:
	return _shapes_label


func strength_slider() -> HSlider:
	return _strength_slider


func apply_button() -> Button:
	return _apply_btn


func cancel_button() -> Button:
	return _cancel_btn


func close_button() -> Button:
	return _close_btn


func report_text() -> String:
	return "\n".join([_count_label.text, _detail_label.text, _warn_label.text, _refusal_label.text])
