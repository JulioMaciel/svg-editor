extends "res://tests/framework/node_test_case.gd"
## LightEditPopup: resolves each session to exactly one outcome — Esc -> cancelled, Enter ->
## committed, clicking outside (plain hide) -> committed; field changes relay as previewed. edit()
## populates the target-layer dropdown from the doc. (Actual popup rendering/input routing is
## exercised by running the EXE.)


func _key(code: int) -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = true
	return k


func _light() -> LightData:
	var l := LightData.new(3, "Torch")
	l.color = Color.RED
	l.intensity = 1.5
	l.shadow_weight = 0.4
	l.target_layer = -1
	return l


func test_esc_cancels() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	var committed := [false]
	var cancelled := [false]
	p.committed.connect(func(_v: Dictionary) -> void: committed[0] = true)
	p.cancelled.connect(func() -> void: cancelled[0] = true)
	p.edit(_light(), AssetDocument.new())
	p._on_window_input(_key(KEY_ESCAPE))
	assert_true(cancelled[0])
	assert_false(committed[0])


func test_enter_commits_current_values() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	var got: Array[Dictionary] = []
	p.committed.connect(func(v: Dictionary) -> void: got.append(v))
	p.edit(_light(), AssetDocument.new())
	p._on_window_input(_key(KEY_ENTER))
	assert_eq(got.size(), 1)
	assert_eq(got[0]["name"], "Torch")
	assert_eq(got[0]["color"], Color.RED)
	assert_eq(got[0]["intensity"], 1.5)
	assert_eq(got[0]["shadow_weight"], 0.4)
	assert_eq(got[0]["enabled"], true)
	assert_eq(got[0]["target_layer"], -1)


func test_click_outside_commits() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	var committed := [false]
	var cancelled := [false]
	p.committed.connect(func(_v: Dictionary) -> void: committed[0] = true)
	p.cancelled.connect(func() -> void: cancelled[0] = true)
	p.edit(_light(), AssetDocument.new())
	p.hide()  # plain hide (clicked outside the popup) -> commit, not cancel
	assert_true(committed[0])
	assert_false(cancelled[0])


func test_name_change_relays_as_previewed() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	var got: Array[Dictionary] = []
	p.previewed.connect(func(v: Dictionary) -> void: got.append(v))
	p.edit(_light(), AssetDocument.new())
	p._name.text = "Campfire"
	p._name.text_changed.emit("Campfire")
	assert_eq(got.size(), 1)
	assert_eq(got[0]["name"], "Campfire")


func test_intensity_change_relays_as_previewed() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	var got: Array[Dictionary] = []
	p.previewed.connect(func(v: Dictionary) -> void: got.append(v))
	p.edit(_light(), AssetDocument.new())
	p._intensity.value = 2.5
	assert_eq(got.size(), 1)
	assert_eq(got[0]["intensity"], 2.5)


func test_edit_seeds_direction_and_target_layer_rows() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	var l := _light()
	l.direction = PI * 0.5
	p.edit(l, AssetDocument.new())
	assert_true(p._direction_row.visible)
	assert_true(p._target_layer_row.visible)
	assert_true(is_equal_approx(p._direction.value, 90.0))


func test_target_layer_dropdown_populated_and_seeded_from_doc() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var extra := doc.layers.add("Overlay")
	var l := _light()
	l.target_layer = extra
	p.edit(l, doc)
	assert_eq(p._target_layer.item_count, 3)  # "Whole document" + base + extra
	assert_eq(p._target_layer.get_selected_id(), extra)
	assert_true(base >= 0)  # base id used only to keep the layer alive for the count above


func test_target_layer_selection_relays_as_previewed() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	var doc := AssetDocument.new()
	var extra := doc.layers.add("Overlay")
	p.edit(_light(), doc)
	var got: Array[Dictionary] = []
	p.previewed.connect(func(v: Dictionary) -> void: got.append(v))
	for i in p._target_layer.item_count:
		if p._target_layer.get_item_id(i) == extra:
			p._target_layer.select(i)
			p._target_layer.item_selected.emit(i)
			break
	assert_eq(got.size(), 1)
	assert_eq(got[0]["target_layer"], extra)
