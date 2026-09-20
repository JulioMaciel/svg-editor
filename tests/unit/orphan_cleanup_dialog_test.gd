extends "res://tests/framework/node_test_case.gd"
## OrphanCleanupDialog: the message counts read right (singular/plural, a zero half omitted), and only
## the explicit Clear Up button asks for a cleanup -- Keep, Esc and a click outside all leave the
## document alone (the dialog is advisory, an accidental dismissal must not edit anything).


func _dialog() -> OrphanCleanupDialog:
	var d := OrphanCleanupDialog.new()
	_mount(d)
	return d


func test_open_describes_plural_edges_and_vertices() -> void:
	var d := _dialog()
	d.open(3, 5)
	assert_contains(d._label.text, "3 stray edges and 5 stray vertices")


func test_open_describes_singular_counts() -> void:
	var d := _dialog()
	d.open(1, 1)
	assert_contains(d._label.text, "1 stray edge and 1 stray vertex ")


func test_a_zero_half_is_omitted() -> void:
	var d := _dialog()
	d.open(0, 2)
	assert_contains(d._label.text, "2 stray vertices that")
	assert_false(d._label.text.contains("edge"))


func test_clear_button_emits_cleanup_confirmed_only() -> void:
	var d := _dialog()
	d.open(1, 1)
	var cleared := [false]
	var kept := [false]
	d.cleanup_confirmed.connect(func() -> void: cleared[0] = true)
	d.kept.connect(func() -> void: kept[0] = true)
	d._on_clear_pressed()
	assert_true(cleared[0])
	assert_false(kept[0])


func test_keep_button_emits_kept_not_cleanup() -> void:
	var d := _dialog()
	d.open(1, 1)
	var cleared := [false]
	var kept := [false]
	d.cleanup_confirmed.connect(func() -> void: cleared[0] = true)
	d.kept.connect(func() -> void: kept[0] = true)
	d._on_keep_pressed()
	assert_false(cleared[0])
	assert_true(kept[0])


## A click outside hides the popup with no button pressed -- must NOT clear anything.
func test_dismissing_without_a_button_keeps() -> void:
	var d := _dialog()
	d.open(1, 1)
	var cleared := [false]
	var kept := [false]
	d.cleanup_confirmed.connect(func() -> void: cleared[0] = true)
	d.kept.connect(func() -> void: kept[0] = true)
	d.hide()
	assert_false(cleared[0])
	assert_true(kept[0])
