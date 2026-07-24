extends "res://tests/framework/node_test_case.gd"
## LightEditPopup: resolves each session to exactly one outcome — Esc -> cancelled, Enter ->
## committed, clicking outside (plain hide) -> committed; field changes relay as previewed. edit()
## shows POINT-only rows (radii/target-layer) or SUN-only rows (direction) per the light's kind, and
## populates the target-layer dropdown from the doc. (Actual popup rendering/input routing is
## exercised by running the EXE.)


func _key(code: int) -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = true
	return k


func _point_light() -> LightData:
	var l := LightData.new(3, "Torch", LightData.Kind.POINT)
	l.color = Color.RED
	l.intensity = 1.5
	l.shadow_weight = 0.4
	l.inner_radius = 1.0
	l.outer_radius = 4.0
	l.target_layer = -1
	return l


func test_esc_cancels() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	var committed := [false]
	var cancelled := [false]
	p.committed.connect(func(_v: Dictionary) -> void: committed[0] = true)
	p.cancelled.connect(func() -> void: cancelled[0] = true)
	p.edit(_point_light(), AssetDocument.new())
	p._on_window_input(_key(KEY_ESCAPE))
	assert_true(cancelled[0])
	assert_false(committed[0])


func test_enter_commits_current_values() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	var got: Array[Dictionary] = []
	p.committed.connect(func(v: Dictionary) -> void: got.append(v))
	p.edit(_point_light(), AssetDocument.new())
	p._on_window_input(_key(KEY_ENTER))
	assert_eq(got.size(), 1)
	assert_eq(got[0]["name"], "Torch")
	assert_eq(got[0]["color"], Color.RED)
	assert_eq(got[0]["intensity"], 1.5)
	assert_eq(got[0]["shadow_weight"], 0.4)
	assert_eq(got[0]["enabled"], true)
	assert_eq(got[0]["inner_radius"], 1.0)
	assert_eq(got[0]["outer_radius"], 4.0)
	assert_eq(got[0]["target_layer"], -1)


func test_click_outside_commits() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	var committed := [false]
	var cancelled := [false]
	p.committed.connect(func(_v: Dictionary) -> void: committed[0] = true)
	p.cancelled.connect(func() -> void: cancelled[0] = true)
	p.edit(_point_light(), AssetDocument.new())
	p.hide()  # plain hide (clicked outside the popup) -> commit, not cancel
	assert_true(committed[0])
	assert_false(cancelled[0])


func test_name_change_relays_as_previewed() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	var got: Array[Dictionary] = []
	p.previewed.connect(func(v: Dictionary) -> void: got.append(v))
	p.edit(_point_light(), AssetDocument.new())
	p._name.text = "Campfire"
	p._name.text_changed.emit("Campfire")
	assert_eq(got.size(), 1)
	assert_eq(got[0]["name"], "Campfire")


func test_intensity_change_relays_as_previewed() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	var got: Array[Dictionary] = []
	p.previewed.connect(func(v: Dictionary) -> void: got.append(v))
	p.edit(_point_light(), AssetDocument.new())
	p._intensity.value = 2.5
	assert_eq(got.size(), 1)
	assert_eq(got[0]["intensity"], 2.5)


func test_point_light_shows_radius_and_target_layer_rows_hides_direction() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	p.edit(_point_light(), AssetDocument.new())
	assert_true(p._radius_box.visible)
	assert_true(p._target_layer_row.visible)
	assert_false(p._direction_row.visible)


func test_sun_light_shows_direction_hides_radius_and_target_layer() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	var sun := LightData.new(1, "Sun", LightData.Kind.SUN)
	sun.direction = PI * 0.5
	p.edit(sun, AssetDocument.new())
	assert_false(p._radius_box.visible)
	assert_false(p._target_layer_row.visible)
	assert_true(p._direction_row.visible)
	assert_true(is_equal_approx(p._direction.value, 90.0))


func test_inner_radius_cannot_exceed_outer_radius() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	p.edit(_point_light(), AssetDocument.new())  # inner=1.0, outer=4.0
	p._inner_radius.value = 10.0
	assert_eq(p._outer_radius.value, 10.0)  # outer pushed up to match


func test_outer_radius_cannot_go_below_inner_radius() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	p.edit(_point_light(), AssetDocument.new())  # inner=1.0, outer=4.0
	p._outer_radius.value = 0.1
	assert_eq(p._inner_radius.value, 0.1)  # inner pulled down to match


func test_target_layer_dropdown_populated_and_seeded_from_doc() -> void:
	var p := LightEditPopup.new()
	_mount(p)
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var extra := doc.layers.add("Overlay")
	var l := _point_light()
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
	p.edit(_point_light(), doc)
	var got: Array[Dictionary] = []
	p.previewed.connect(func(v: Dictionary) -> void: got.append(v))
	for i in p._target_layer.item_count:
		if p._target_layer.get_item_id(i) == extra:
			p._target_layer.select(i)
			p._target_layer.item_selected.emit(i)
			break
	assert_eq(got.size(), 1)
	assert_eq(got[0]["target_layer"], extra)
