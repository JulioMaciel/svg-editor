extends "res://tests/framework/node_test_case.gd"
## ShapeTile: the Layers grid view's per-shape tile -- art fitted to the square, eye corner, modifier
## clicks, drag payload, left/right drop halves, rename strip, tooltip.


func _click(pos: Vector2, button: int = MOUSE_BUTTON_LEFT) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = button
	mb.pressed = true
	mb.position = pos
	return mb


func _tile(side: float = 64.0) -> ShapeTile:
	var tile := ShapeTile.new()
	tile.setup(1, 7, "Head", false)
	_mount(tile)
	tile.size = Vector2(side, side)
	return tile


func _art(bbox: Rect2) -> FlatArt:
	var art := FlatArt.new()
	art.push_fill(PackedVector2Array([bbox.position, Vector2(bbox.end.x, bbox.position.y), bbox.end,
		Vector2(bbox.position.x, bbox.end.y)]), Color.RED)
	return art


func test_a_tile_has_no_row_height_floor() -> void:
	var tile := ShapeTile.new()
	assert_eq(tile.custom_minimum_size, Vector2.ZERO)
	tile.free()


## A wide shape fills the width; a tiny one scales UP to the same square -- the whole point.
func test_art_is_fitted_to_the_square_whatever_its_size() -> void:
	var tile := _tile(64.0)
	var big := Rect2(0, 0, 100, 50)
	tile.set_art(_art(big), big)
	var xf := tile.art_transform()
	var s: float = xf["scale"]
	var off: Vector2 = xf["offset"]
	assert_lt(absf(big.size.x * s - (64.0 - ShapeTile.INSET * 4.0)), 1e-3)  # width-bound
	assert_lt(absf(off.y + big.size.y * s * 0.5 - 32.0), 1e-3)  # vertically centred
	var tiny := Rect2(5, 5, 0.5, 0.5)
	tile.set_art(_art(tiny), tiny)
	var s2: float = tile.art_transform()["scale"]
	assert_lt(absf(tiny.size.x * s2 - (64.0 - ShapeTile.INSET * 4.0)), 1e-3)


func test_eye_corner_toggles_visibility_and_the_body_presses() -> void:
	var tile := _tile()
	var vis: Array[bool] = []
	var presses: Array[int] = []
	tile.toggled_visible.connect(func(on: bool) -> void: vis.append(on))
	tile.pressed.connect(func() -> void: presses.append(1))
	tile._gui_input(_click(Vector2(60.0, 4.0)))
	assert_eq(vis, [false])
	tile._gui_input(_click(Vector2(20.0, 40.0)))
	assert_eq(presses.size(), 1)


## Ctrl+click on the eye corner solos (keep this shape, hide everything else) instead of toggling.
func test_ctrl_click_on_the_eye_corner_asks_for_a_solo_not_a_toggle() -> void:
	var tile := _tile()
	var vis: Array[bool] = []
	var solos: Array[int] = []
	var multi: Array[int] = []
	tile.toggled_visible.connect(func(on: bool) -> void: vis.append(on))
	tile.solo_requested.connect(func() -> void: solos.append(1))
	tile.multi_toggle_requested.connect(func() -> void: multi.append(1))
	var mb := _click(Vector2(60.0, 4.0))
	mb.ctrl_pressed = true
	tile._gui_input(mb)
	assert_eq(solos.size(), 1)
	assert_empty(vis)
	assert_empty(multi)  # the eye wins over the body's ctrl-click multi-select
	assert_true(tile._visible_on)


func test_the_eye_corner_tooltip_hints_the_solo_and_the_preview_alpha() -> void:
	var tile := _tile()
	var tip := tile._get_tooltip(Vector2(60.0, 4.0))
	assert_contains(tip, "Ctrl+click")
	assert_contains(tip, "preview alpha")
	assert_eq(tile._get_tooltip(Vector2(20.0, 40.0)), tile.tooltip_text)  # off the eye: the body's own


func test_right_click_eye_asks_preview_alpha_and_body_asks_context() -> void:
	var tile := _tile()
	var alpha: Array[Vector2] = []
	var ctx: Array[Vector2] = []
	tile.preview_alpha_requested.connect(func(at: Vector2) -> void: alpha.append(at))
	tile.context_requested.connect(func(at: Vector2) -> void: ctx.append(at))
	tile._gui_input(_click(Vector2(60.0, 4.0), MOUSE_BUTTON_RIGHT))
	tile._gui_input(_click(Vector2(20.0, 40.0), MOUSE_BUTTON_RIGHT))
	assert_eq(alpha.size(), 1)
	assert_eq(ctx.size(), 1)


func test_modifier_clicks_emit_their_gestures() -> void:
	var tile := _tile()
	var got: Array[String] = []
	tile.multi_toggle_requested.connect(func() -> void: got.append("ctrl"))
	tile.range_select_requested.connect(func() -> void: got.append("shift"))
	tile.alt_select_requested.connect(func() -> void: got.append("alt"))
	var mb := _click(Vector2(20.0, 40.0))
	mb.ctrl_pressed = true
	tile._gui_input(mb)
	mb = _click(Vector2(20.0, 40.0))
	mb.shift_pressed = true
	tile._gui_input(mb)
	mb = _click(Vector2(20.0, 40.0))
	mb.alt_pressed = true
	tile._gui_input(mb)
	assert_eq(got, ["ctrl", "shift", "alt"])


## The same payload a list row carries, so a layer row accepts a dropped tile unchanged.
func test_drag_carries_the_shape_row_payload_but_not_from_the_eye() -> void:
	var tile := _tile()
	var started: Array[int] = []
	tile.drag_started.connect(func() -> void: started.append(1))
	assert_null(tile._get_drag_data(Vector2(60.0, 4.0)))
	var data: Variant = tile._get_drag_data(Vector2(20.0, 40.0))
	assert_eq(data, {"shape_row": true, "layer_id": 1, "seed_id": 7})
	assert_eq(started.size(), 1)


## A shape that owns a Border carries its badge (the Border has no tile of its own): the tooltip names it,
## a hidden Border says so, and the tile drags like any shape. No Border, no mention -- whatever the hidden flag.
func test_a_bordered_shapes_tile_badges_it_and_still_drags() -> void:
	var tile := _tile()
	tile.set_border(true, false)
	assert_contains(tile.tooltip_body(), "Border")
	assert_not_null(tile._get_drag_data(Vector2(20.0, 40.0)))
	tile.set_border(true, true)
	assert_contains(tile._badge_tooltip(), "hidden")
	tile.set_border(false, true)
	assert_eq(tile._badge_tooltip(), "")
	assert_false(tile.has_border)


## The Border's note joins the other badges' (tint, component, side, auto-name) in the one tooltip.
func test_the_border_note_joins_the_other_badge_notes() -> void:
	var tile := _tile()
	tile.setup(1, 7, "Head", false, false, true)  # tint target
	tile.set_border(true, false)
	assert_contains(tile._badge_tooltip(), "Tint target")
	assert_contains(tile._badge_tooltip(), "Border")


func test_a_sibling_drop_lands_before_on_the_left_half_after_on_the_right() -> void:
	var tile := _tile()
	var got: Array[bool] = []
	tile.reorder_drop.connect(func(_dl: int, _ds: int, _tl: int, _ts: int, before: bool) -> void: got.append(before))
	var sibling := {"shape_row": true, "layer_id": 1, "seed_id": 9}
	assert_true(tile._can_drop_data(Vector2(10.0, 30.0), sibling))
	tile._drop_data(Vector2(10.0, 30.0), sibling)
	tile._drop_data(Vector2(50.0, 30.0), sibling)
	assert_eq(got, [true, false])
	assert_false(tile._can_drop_data(Vector2(10.0, 30.0), {"shape_row": true, "layer_id": 2, "seed_id": 9}))
	assert_false(tile._can_drop_data(Vector2(10.0, 30.0), {"shape_row": true, "layer_id": 1, "seed_id": 7}))


## The rename field is a strip over the tile's bottom edge, wide enough to type in on a small tile --
## and TOP-LEVEL, so its overhang is picked above the neighbouring tiles instead of losing clicks to
## them.
func test_rename_edits_in_a_top_level_bottom_strip() -> void:
	var tile := _tile(40.0)
	tile.begin_rename()
	assert_true(tile._edit.top_level)
	assert_eq(tile._edit.global_position.y, tile.global_position.y + 40.0 - ShapeTile.RENAME_H)
	assert_eq(tile._edit.size.x, ShapeTile.RENAME_MIN_W)
	assert_eq(tile._edit.text, "Head")


## In the last column the field shifts left to stay inside the dock; scrolling the dock commits it.
func test_rename_stays_inside_the_dock_and_a_scroll_commits_it() -> void:
	var scroll := ScrollContainer.new()
	scroll.size = Vector2(200.0, 100.0)
	var host := Control.new()
	host.custom_minimum_size = Vector2(200.0, 400.0)
	scroll.add_child(host)
	var tile := ShapeTile.new()
	tile.setup(1, 7, "Head", false)
	host.add_child(tile)
	_mount(scroll)
	tile.position = Vector2(160.0, 0.0)
	tile.size = Vector2(40.0, 40.0)
	var names: Array[String] = []
	tile.rename_committed.connect(func(t: String) -> void: names.append(t))
	tile.begin_rename()
	var dock := scroll.get_global_rect()
	assert_lt(tile._edit.global_position.x + tile._edit.size.x, dock.end.x + 0.5)
	assert_gt(tile._edit.global_position.x + 0.5, dock.position.x)
	tile._edit.text = "Eye"
	tile._on_scrolled_while_renaming(10.0)
	assert_false(tile._renaming)
	assert_eq(names, ["Eye"])


func test_tooltip_carries_the_name_and_size_in_cells() -> void:
	var tile := _tile()
	var box := Rect2(0, 0, 12, 8.5)
	tile.set_art(_art(box), box)
	assert_eq(tile.tooltip_body(), "Head  ·  12×8.5 cells")


func test_hover_is_tracked_like_a_row() -> void:
	var tile := _tile()
	var hovered: Array[int] = []
	tile.hover_entered.connect(func() -> void: hovered.append(1))
	tile.mouse_entered.emit()
	assert_true(tile._hovered)
	assert_eq(hovered.size(), 1)
