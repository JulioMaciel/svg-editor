extends "res://tests/framework/node_test_case.gd"
## ColorBar: the embedded ColorPicker's round-trip/emit, color-warning outline, the color_committed
## signal (fires once the commit-debounce timer elapses, or atomically with a history pick — drives
## Paint Selection's live-sync commit, see editor_shell), and recent-colors history
## (push/dedupe/cap/pick). No gradient state lives here — see paint_tool_test.gd. Embedded in
## PaintPanel since the 2026-08-10 painting-tools reorg (was a floating bottom-center overlay with a
## small ColorPickerButton swatch before that — the picker itself is now permanently visible/fixed in
## the column per explicit user request, so there's no popup to open/close anymore).


func test_paint_color_round_trips_and_emits() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	cb.set_paint_color(Color(0.1, 0.2, 0.3, 1.0))
	assert_eq(cb.get_paint_color(), Color(0.1, 0.2, 0.3, 1.0))
	var got: Array[Color] = []
	cb.color_changed.connect(func(c: Color) -> void: got.append(c))
	cb._picker.color = Color(0.4, 0.5, 0.6, 1.0)
	cb._picker.color_changed.emit(Color(0.4, 0.5, 0.6, 1.0))
	assert_eq(got, [Color(0.4, 0.5, 0.6, 1.0)])


func test_set_paint_color_does_not_emit() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	var emitted := false
	cb.color_changed.connect(func(_c: Color) -> void: emitted = true)
	cb.set_paint_color(Color(0.7, 0.8, 0.9, 1.0))
	assert_false(emitted)


func test_color_warning_sets_and_clears_tooltip() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	cb.set_color_warning("Matches texture “Grass Patch”.")
	assert_eq(cb._picker_wrap.tooltip_text, "Matches texture “Grass Patch”.")
	cb.set_color_warning("")
	assert_eq(cb._picker_wrap.tooltip_text, "Paint color")


## color_changed restarts the commit-debounce timer on every tick -- color_committed doesn't fire
## until it actually elapses (a plain ColorPicker has no native popup-close/release signal to hook).
func test_color_changed_starts_debounce_timer_without_committing_yet() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	var got: Array[Color] = []
	cb.color_committed.connect(func(c: Color) -> void: got.append(c))
	cb._picker.color = Color(0.2, 0.3, 0.4, 1.0)
	cb._picker.color_changed.emit(Color(0.2, 0.3, 0.4, 1.0))
	assert_empty(got)
	assert_false(cb._commit_timer.is_stopped())


## Once the debounce timer actually elapses (simulated by firing its timeout directly, rather than
## waiting out the real COMMIT_DEBOUNCE_SEC), color_committed fires with the picker's current color.
func test_debounce_timeout_emits_color_committed() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	cb._picker.color = Color(0.2, 0.3, 0.4, 1.0)
	var got: Array[Color] = []
	cb.color_committed.connect(func(c: Color) -> void: got.append(c))
	cb._commit_timer.timeout.emit()
	assert_eq(got, [Color(0.2, 0.3, 0.4, 1.0)])


## A history-swatch pick is atomic (no drag to debounce) -- color_committed fires right alongside
## color_changed for that one gesture, and any stale in-flight debounce from a preceding drag is
## stopped so it can't fire a second, redundant commit right after.
func test_history_pick_emits_color_changed_and_color_committed() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	cb.push_history(Color.RED)
	var changed: Array[Color] = []
	var committed: Array[Color] = []
	cb.color_changed.connect(func(c: Color) -> void: changed.append(c))
	cb.color_committed.connect(func(c: Color) -> void: committed.append(c))
	var swatch := cb._history_row.get_child(0) as Button
	swatch.pressed.emit()
	assert_eq(changed, [Color.RED])
	assert_eq(committed, [Color.RED])
	assert_true(cb._commit_timer.is_stopped())


func test_history_starts_empty() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	assert_eq(cb.history(), PackedStringArray())


func test_push_history_prepends_most_recent_first() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	cb.push_history(Color.RED)
	cb.push_history(Color.GREEN)
	assert_eq(cb.history(), PackedStringArray([Color.GREEN.to_html(true), Color.RED.to_html(true)]))


func test_push_history_repeat_color_moves_to_front_not_duplicated() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	cb.push_history(Color.RED)
	cb.push_history(Color.GREEN)
	cb.push_history(Color.RED)
	assert_eq(cb.history(), PackedStringArray([Color.RED.to_html(true), Color.GREEN.to_html(true)]))


func test_push_history_caps_at_max() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	for i in ColorBar.MAX_HISTORY + 3:
		cb.push_history(Color.from_hsv(float(i) / float(ColorBar.MAX_HISTORY + 3), 0.5, 0.5))
	assert_eq(cb.history().size(), ColorBar.MAX_HISTORY)


func test_set_history_seeds_without_emitting() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	var emitted := false
	cb.color_changed.connect(func(_c: Color) -> void: emitted = true)
	cb.set_history(PackedStringArray([Color.RED.to_html(true), Color.BLUE.to_html(true)]))
	assert_false(emitted)
	assert_eq(cb.history(), PackedStringArray([Color.RED.to_html(true), Color.BLUE.to_html(true)]))


func test_clicking_history_swatch_emits_color_changed_and_updates_current() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	cb.push_history(Color.RED)
	var got: Array[Color] = []
	cb.color_changed.connect(func(c: Color) -> void: got.append(c))
	var swatch := cb._history_row.get_child(0) as Button
	swatch.pressed.emit()
	assert_eq(got, [Color.RED])
	assert_eq(cb.get_paint_color(), Color.RED)
