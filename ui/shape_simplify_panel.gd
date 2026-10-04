class_name ShapeSimplifyPanel
extends ContextPage
## Operation page for the grid Simplify tool (see .claude/docs/SIMPLIFY.md), toggled by the toolbar's
## Simplify button. One of the user-held pages of the bottom ContextDock (CONTEXT_DOCK.md): the shell
## closes the other op pages before opening this one (`_close_op_pages`), and the page is shown by setting
## `visible`, which the dock follows.
##
## No pickers: the op is scoped by the canvas SELECTION, so the page only REPORTS what that
## selection resolved to and owns the one control that is genuinely its own, the strength slider.
## The readout is fed from the plan and never re-derived here -- the panel holds no document
## reference at all, ShapeSubtractPanel's own rule.
##
## Built entirely in _init() (no .tscn) -- the shell seeds this panel while it's still part of a
## detached, not-yet-in-tree subtree during boot, same reasoning as GridFilterPanel.

signal strength_changed(strength: float)  ## debounced slider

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

var _shapes_label := Label.new()
var _hint_label: Label
var _strength_slider := HSlider.new()
var _strength_value := Label.new()
var _count_label: Label
var _detail_label: Label
var _warn_label: Label
var _refusal_label: Label
var _generation := 0


func _init() -> void:
	super()
	set_title("Simplify Shapes")
	_build_pick_rows()
	_build_slider_row()
	_build_report()
	_add_apply_cancel("Apply", "Commit the simplification", "Discard the preview and close")


## Read-only: the selection decides the scope, so there is nothing to edit here.
func _build_pick_rows() -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 4)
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
	col.add_child(row)
	_hint_label = _dim_label("Vertices are merged into curved edges")
	_hint_label.add_theme_font_size_override(&"font_size", 10)
	col.add_child(_hint_label)
	add_section("", col, 230.0)
	_clear_picks()


func _build_slider_row() -> void:
	var row := _range_row("amt", _strength_slider, _strength_value,
		0.0, STRENGTH_STEPS, 1.0, ShapeSimplify.DEFAULT_STRENGTH, _on_strength_changed, 28.0, 200.0)
	add_section("Strength", row, 300.0)
	_strength_value.text = _format_strength(ShapeSimplify.DEFAULT_STRENGTH)


func _build_report() -> void:
	_count_label = _readout_label()
	_detail_label = _readout_label()
	_warn_label = _readout_label(true)
	_warn_label.visible = false
	_refusal_label = _readout_label(true)
	_refusal_label.visible = false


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


# --- Test seams ------------------------------------------------------------------------------------

func shapes_label() -> Label:
	return _shapes_label


func strength_slider() -> HSlider:
	return _strength_slider


func report_text() -> String:
	return "\n".join([_count_label.text, _detail_label.text, _warn_label.text, _refusal_label.text])
