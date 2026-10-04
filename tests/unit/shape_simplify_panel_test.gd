extends "res://tests/framework/node_test_case.gd"
## ShapeSimplifyPanel -- the grid Simplify page of the bottom dock. Covers the strength slider and its debounce, the
## report readout fed straight from a ShapeSimplify.plan() dictionary, Apply's enablement, and the
## button signals. No document is involved: the panel holds no document reference at all.
## See .claude/docs/SIMPLIFY.md.


func _panel() -> ShapeSimplifyPanel:
	var p := ShapeSimplifyPanel.new()
	_mount(p)
	return p


# --- the slider ----------------------------------------------------------------

func test_the_slider_starts_at_the_default_strength_and_spans_zero_to_a_hundred() -> void:
	var p := _panel()
	assert_eq(p.strength(), ShapeSimplify.DEFAULT_STRENGTH)
	assert_eq(p.strength_slider().min_value, 0.0)
	assert_eq(p.strength_slider().max_value, 100.0)


## The panel shows a plain percentage; the log map onto a real cell tolerance lives in
## ShapeSimplify.tolerance_for, so the two can never disagree about what a strength means.
func test_the_slider_value_is_the_strength_the_planner_is_given() -> void:
	var p := _panel()
	p.strength_slider().value = 80.0
	assert_eq(p.strength(), 80.0)
	assert_lt(absf(ShapeSimplify.tolerance_for(p.strength())
		- ShapeSimplify.tolerance_for(80.0)), 0.0001)


## GridFilterPanel's generation-guarded debounce, including the synchronous fallback for a tree-less
## caller -- which is also what makes this testable unmounted. An HSlider never added to a tree does
## not emit value_changed at all, so the handler is called directly.
func test_the_slider_debounce_emits_once_when_there_is_no_tree() -> void:
	var p := ShapeSimplifyPanel.new()
	var got: Array[float] = []
	p.strength_changed.connect(func(s: float) -> void: got.append(s))
	p.strength_slider().value = 90.0
	p._on_strength_changed(90.0)
	assert_eq(got.size(), 1)
	assert_eq(got[0], 90.0)
	p.free()


## The shell seeds its sticky last-applied strength on open: the slider and its readout move, but no
## `strength_changed` fires -- the shell plans right after seeding, so an emit (even one the debounce
## delays) would only queue a duplicate plan.
func test_set_strength_seeds_the_slider_and_readout_without_emitting() -> void:
	var p := _panel()
	var got: Array[float] = []
	p.strength_changed.connect(func(s: float) -> void: got.append(s))
	p.set_strength(65.0)
	assert_eq(p.strength(), 65.0)
	assert_eq(p._strength_value.text, "65%")
	await tree.create_timer(ShapeSimplifyPanel.DEBOUNCE_SEC * 3.0).timeout
	assert_empty(got)


## A drag's debounce still pending when the shell re-seeds (drag, Cancel, reopen inside
## DEBOUNCE_SEC) must not fire afterwards -- it would re-plan a second time.
func test_set_strength_voids_a_pending_slider_debounce() -> void:
	var p := _panel()
	var got: Array[float] = []
	p.strength_changed.connect(func(s: float) -> void: got.append(s))
	p.strength_slider().value = 80.0  # mounted: arms a debounce timer
	p.set_strength(30.0)
	await tree.create_timer(ShapeSimplifyPanel.DEBOUNCE_SEC * 3.0).timeout
	assert_empty(got)
	assert_eq(p.strength(), 30.0)


# --- picks ---------------------------------------------------------------------

func test_set_picks_names_the_shape_count_and_clears_back_to_a_dash() -> void:
	var p := _panel()
	assert_contains(p.shapes_label().text, "--")
	p.set_picks(4)
	assert_contains(p.shapes_label().text, "4")
	p.set_picks(0)
	assert_contains(p.shapes_label().text, "--")


func test_set_picks_names_the_whole_asset_fallback() -> void:
	var p := _panel()
	p.set_picks(3, true)
	assert_eq(p.shapes_label().text, "3 shape(s), whole asset")
	p.set_picks(3)
	assert_eq(p.shapes_label().text, "3 shape(s)")


# --- the report ----------------------------------------------------------------

func test_apply_starts_disabled_and_stays_disabled_for_an_unchanged_plan() -> void:
	var p := _panel()
	assert_true(p.apply_button().disabled)
	p.set_report({"refusal": "", "changed": false})
	assert_true(p.apply_button().disabled)
	assert_contains(p.report_text(), "Nothing to simplify")


func test_a_changed_plan_enables_apply_and_shows_the_before_after_counts() -> void:
	var p := _panel()
	p.set_report({"refusal": "", "changed": true, "before": 248, "after": 61,
		"shapes": 3, "curved": 52})
	assert_false(p.apply_button().disabled)
	assert_contains(p.report_text(), "248 -> 61")
	assert_contains(p.report_text(), "75%")  # (248-61)/248
	assert_contains(p.report_text(), "3 shape(s)")
	assert_contains(p.report_text(), "52 curved edges")


func test_a_refusal_is_shown_verbatim_and_blocks_apply() -> void:
	var p := _panel()
	p.set_report({"refusal": "Select 1+ shapes to simplify", "changed": false})
	assert_true(p.apply_button().disabled)
	assert_contains(p.report_text(), "Select 1+ shapes to simplify")


func test_the_border_freeze_warning_shows_and_is_cleared_again() -> void:
	var p := _panel()
	p.set_report({"refusal": "", "changed": true, "before": 20, "after": 8,
		"shapes": 1, "borders_frozen": 2})
	assert_contains(p.report_text(), "Border")
	# Cleared, not merely hidden -- a stale string on an invisible label still reads back out.
	p.set_report({"refusal": "", "changed": true, "before": 20, "after": 8, "shapes": 1})
	assert_false(p.report_text().contains("Border"))


func test_a_self_crossing_refusal_count_is_warned_about() -> void:
	var p := _panel()
	p.set_report({"refusal": "", "changed": true, "before": 20, "after": 8,
		"shapes": 1, "refused": 3})
	assert_contains(p.report_text(), "self-cross")


func test_an_unchanged_plan_clears_a_previous_warning() -> void:
	var p := _panel()
	p.set_report({"refusal": "", "changed": true, "before": 20, "after": 8,
		"shapes": 1, "refused": 3})
	p.set_report({"refusal": "", "changed": false})
	assert_false(p.report_text().contains("self-cross"))


# --- buttons -------------------------------------------------------------------

func test_apply_button_emits_apply_requested() -> void:
	var p := _panel()
	var got: Array[bool] = []
	p.apply_requested.connect(func() -> void: got.append(true))
	p.apply_button().emit_signal("pressed")
	assert_eq(got.size(), 1)


func test_cancel_and_close_emit_their_own_signals() -> void:
	var p := _panel()
	var got_cancel: Array[bool] = []
	var got_close: Array[bool] = []
	p.cancel_requested.connect(func() -> void: got_cancel.append(true))
	p.close_requested.connect(func() -> void: got_close.append(true))
	p.cancel_button().emit_signal("pressed")
	p.close_button().emit_signal("pressed")
	assert_eq(got_cancel.size(), 1)
	assert_eq(got_close.size(), 1)


# --- layout --------------------------------------------------------------------

## A compact operation page of the bottom dock: titled, fixed height, and the report never changes it
## (a wrapping warning scrolls inside the readout instead of growing the page under the user's slider).
func test_is_a_compact_page_whose_height_ignores_the_report() -> void:
	var col := VBoxContainer.new()
	col.size = Vector2(900, 400)
	_mount(col)
	var p := ShapeSimplifyPanel.new()
	col.add_child(p)
	await _await_frames(2)
	assert_true(p is ContextPage)
	assert_eq(p.title_label().text, "Simplify Shapes")
	assert_eq(p.body_height(), ContextPage.COMPACT_BODY_H)
	var h := p.get_combined_minimum_size().y
	p.set_report({"refusal": "x ".repeat(120), "changed": true, "before": 20, "after": 8, "shapes": 1,
		"refused": 3, "borders_frozen": 2, "blocked": 4})
	await _await_frames(2)
	assert_eq(p.get_combined_minimum_size().y, h)


## `blocked` is informational now (a protected-neighbour-edge vertex kept, not a whole shape
## skipped -- CurveReduce's forbidden-pair mechanism, .claude/docs/SIMPLIFY.md), so it belongs in the
## detail line, not the warning line, and must never read as a self-crossing refusal.
func test_a_blocked_count_names_the_protected_edge_reason_not_self_crossing() -> void:
	var p := _panel()
	p.set_report({"refusal": "", "changed": true, "before": 20, "after": 8,
		"shapes": 1, "blocked": 2})
	assert_contains(p.report_text(), "protect")
	assert_false(p.report_text().contains("self-cross"))
	assert_false(p.report_text().contains("skipped"))


func test_a_corners_count_is_named_in_the_detail_line() -> void:
	var p := _panel()
	p.set_report({"refusal": "", "changed": true, "before": 40, "after": 4,
		"shapes": 1, "corners": 4})
	assert_contains(p.report_text(), "corners kept")


# --- live preview skipped for a huge selection (editor_shell's own budget guard) ----

func test_preview_skipped_names_the_anchor_count_and_keeps_apply_enabled() -> void:
	var p := _panel()
	p.set_preview_skipped(4200)
	assert_contains(p.report_text(), "4200")
	assert_contains(p.report_text(), "too large")
	assert_false(p.apply_button().disabled)
	assert_false(p.report_text().contains("Border"))


func test_preview_skipped_clears_a_previous_refusal_and_warning() -> void:
	var p := _panel()
	p.set_report({"refusal": "some reason", "changed": false})
	p.set_preview_skipped(2000)
	assert_false(p.report_text().contains("some reason"))
