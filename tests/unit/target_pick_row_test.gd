extends "res://tests/framework/node_test_case.gd"
## TargetPickRow: "caption, the target's name, a Pick toggle" -- the row TargetPickPanel and
## ShapeSubtractPanel share. It holds no state beyond what it shows. See .claude/docs/TARGET_PICK.md.


func _row() -> TargetPickRow:
	var r := TargetPickRow.new("Cutter", "tip")
	_mount(r)
	return r


func test_starts_with_a_dash_and_an_unpressed_pick_button() -> void:
	var r := _row()
	assert_eq(r.caption_label().text, "Cutter")
	assert_eq(r.value_label().text, "--")
	assert_true(r.pick_button().toggle_mode)
	assert_false(r.pick_button().button_pressed)
	assert_eq(r.pick_button().text, "Pick")


func test_set_value_names_the_target_and_an_empty_name_is_a_dash() -> void:
	var r := _row()
	r.set_value("Body")
	assert_eq(r.value_label().text, "Body")
	r.set_value("")
	assert_eq(r.value_label().text, "--")


func test_set_caption_relabels_the_row() -> void:
	var r := _row()
	r.set_caption("Grows")
	assert_eq(r.caption_label().text, "Grows")


func test_pressing_pick_arms_it_and_emits_the_state() -> void:
	var r := _row()
	var seen: Array[bool] = []
	r.pick_toggled.connect(func(on: bool) -> void: seen.append(on))
	r.pick_button().button_pressed = true
	assert_eq(r.pick_button().text, TargetPickRow.PICKING_TEXT)
	r.pick_button().button_pressed = false
	assert_eq(r.pick_button().text, "Pick")
	assert_eq(seen, [true, false] as Array[bool])


## The shell drives the armed look from TargetPick; echoing it back as a signal would loop.
func test_set_picking_is_silent() -> void:
	var r := _row()
	var seen: Array[bool] = []
	r.pick_toggled.connect(func(on: bool) -> void: seen.append(on))
	r.set_picking(true)
	assert_true(r.pick_button().button_pressed)
	assert_eq(r.pick_button().text, TargetPickRow.PICKING_TEXT)
	r.set_picking(false)
	assert_false(r.pick_button().button_pressed)
	assert_eq(r.pick_button().text, "Pick")
	assert_empty(seen)


func test_set_enabled_greys_the_pick_button() -> void:
	var r := _row()
	r.set_enabled(false)
	assert_true(r.pick_button().disabled)
	r.set_enabled(true)
	assert_false(r.pick_button().disabled)


## Toggling must never shift the row: the button is as wide as its armed text needs from the start.
func test_the_button_reserves_room_for_the_armed_text() -> void:
	var r := _row()
	assert_eq(r.pick_button().custom_minimum_size.x, TargetPickRow.BUTTON_WIDTH)
