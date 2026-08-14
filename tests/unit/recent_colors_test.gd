extends "res://tests/framework/settings_test_case.gd"
## RecentColors: the app-wide "add to recent" history shared by every ColorPicker (push/dedupe/cap,
## Settings persistence, changed signal). Moved here from color_bar_test.gd when the history storage
## moved off ColorBar and into this autoload — see ui/color_picker_extras.gd.

func test_history_starts_empty() -> void:
	assert_eq(RecentColors.history(), PackedStringArray())


func test_push_prepends_most_recent_first() -> void:
	RecentColors.push(Color.RED)
	RecentColors.push(Color.GREEN)
	assert_eq(RecentColors.history(), PackedStringArray([Color.GREEN.to_html(true), Color.RED.to_html(true)]))


func test_push_repeat_color_moves_to_front_not_duplicated() -> void:
	RecentColors.push(Color.RED)
	RecentColors.push(Color.GREEN)
	RecentColors.push(Color.RED)
	assert_eq(RecentColors.history(), PackedStringArray([Color.RED.to_html(true), Color.GREEN.to_html(true)]))


func test_push_caps_at_max() -> void:
	for i in RecentColors.MAX_HISTORY + 3:
		RecentColors.push(Color.from_hsv(float(i) / float(RecentColors.MAX_HISTORY + 3), 0.5, 0.5))
	assert_eq(RecentColors.history().size(), RecentColors.MAX_HISTORY)


func test_push_emits_changed() -> void:
	# A captured bool local is a by-value snapshot in a GDScript lambda -- an Array is a reference
	# type, so mutating element 0 inside the closure is actually visible out here.
	var emitted := [false]
	var listener := func() -> void: emitted[0] = true
	RecentColors.changed.connect(listener)
	RecentColors.push(Color.RED)
	assert_true(emitted[0])
	RecentColors.changed.disconnect(listener)
