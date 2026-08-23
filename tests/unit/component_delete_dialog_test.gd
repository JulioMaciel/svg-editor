extends "res://tests/framework/node_test_case.gd"
## ComponentDeleteDialog: open() seeds the message with the right singular/plural wording; only the
## explicit Cascade/Detach buttons commit to that path -- Cancel AND a simulated click-outside
## (hide() with no button pressed) both cancel, same convention as RenderCategoryPopup.


func _dialog() -> ComponentDeleteDialog:
	var d := ComponentDeleteDialog.new()
	_mount(d)
	return d


func test_open_seeds_message_with_plural_counts() -> void:
	var d := _dialog()
	d.open(2, 3)
	assert_contains(d._label.text, "2 components")
	assert_contains(d._label.text, "3 live instances")


func test_open_seeds_message_with_singular_counts() -> void:
	var d := _dialog()
	d.open(1, 1)
	assert_contains(d._label.text, "1 component ")
	assert_contains(d._label.text, "1 live instance.")


func test_cascade_button_emits_cascade_delete_confirmed() -> void:
	var d := _dialog()
	d.open(1, 1)
	var fired := [false]
	d.cascade_delete_confirmed.connect(func() -> void: fired[0] = true)
	d._on_cascade_pressed()
	assert_true(fired[0])


func test_detach_button_emits_detach_confirmed() -> void:
	var d := _dialog()
	d.open(1, 1)
	var fired := [false]
	d.detach_confirmed.connect(func() -> void: fired[0] = true)
	d._on_detach_pressed()
	assert_true(fired[0])


func test_cancel_button_emits_cancelled_not_the_others() -> void:
	var d := _dialog()
	d.open(1, 1)
	var cascade_fired := [false]
	var detach_fired := [false]
	var cancelled_fired := [false]
	d.cascade_delete_confirmed.connect(func() -> void: cascade_fired[0] = true)
	d.detach_confirmed.connect(func() -> void: detach_fired[0] = true)
	d.cancelled.connect(func() -> void: cancelled_fired[0] = true)
	d._on_cancel_pressed()
	assert_false(cascade_fired[0])
	assert_false(detach_fired[0])
	assert_true(cancelled_fired[0])


## Simulates a click-outside dismissal (hide() with no button pressed) -- must cancel, not silently
## pick either destructive path.
func test_hide_without_a_button_press_cancels() -> void:
	var d := _dialog()
	d.open(1, 1)
	var cascade_fired := [false]
	var cancelled_fired := [false]
	d.cascade_delete_confirmed.connect(func() -> void: cascade_fired[0] = true)
	d.cancelled.connect(func() -> void: cancelled_fired[0] = true)
	d.hide()
	assert_false(cascade_fired[0])
	assert_true(cancelled_fired[0])
