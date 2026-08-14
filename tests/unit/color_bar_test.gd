extends "res://tests/framework/node_test_case.gd"
## ColorBar: the embedded ColorPicker's round-trip/emit, color-warning outline, the color_committed
## signal (fires once the commit-debounce timer elapses, or atomically with a history pick — drives
## Paint Selection's live-sync commit, see editor_shell), and the recent-colors strip mirroring the
## RecentColors autoload (push/dedupe/cap itself is covered by recent_colors_test.gd now — this file
## only covers ColorBar's own display/pick behavior). No gradient state lives here — see
## paint_tool_test.gd. Embedded in PaintPanel since the 2026-08-10 painting-tools reorg (was a
## floating bottom-center overlay with a small ColorPickerButton swatch before that — the picker
## itself is now permanently visible/fixed in the column per explicit user request, so there's no
## popup to open/close anymore).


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
	RecentColors.push(Color.RED)
	var changed: Array[Color] = []
	var committed: Array[Color] = []
	cb.color_changed.connect(func(c: Color) -> void: changed.append(c))
	cb.color_committed.connect(func(c: Color) -> void: committed.append(c))
	var swatch := cb._history_row.get_child(0) as Button
	swatch.pressed.emit()
	assert_eq(changed, [Color.RED])
	assert_eq(committed, [Color.RED])
	assert_true(cb._commit_timer.is_stopped())


## RecentColors.push() (e.g. from another ColorPicker's "+" button, see color_picker_extras_test.gd)
## rebuilds this strip too, via the changed signal -- ColorBar doesn't own the history anymore.
func test_history_strip_mirrors_recent_colors_pushed_elsewhere() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	assert_eq(cb._history_row.get_child_count(), 0)
	RecentColors.push(Color.RED)
	assert_eq(cb._history_row.get_child_count(), 1)


func test_clicking_history_swatch_emits_color_changed_and_updates_current() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	RecentColors.push(Color.RED)
	var got: Array[Color] = []
	cb.color_changed.connect(func(c: Color) -> void: got.append(c))
	var swatch := cb._history_row.get_child(0) as Button
	swatch.pressed.emit()
	assert_eq(got, [Color.RED])
	assert_eq(cb.get_paint_color(), Color.RED)
