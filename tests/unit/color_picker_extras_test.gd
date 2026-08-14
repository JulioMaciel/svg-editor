extends "res://tests/framework/node_test_case.gd"
## ColorPickerExtras: the app-wide ColorPicker flag set (CLAUDE.md's screenshot-derived config) plus
## the two additions the stock control doesn't offer -- a 10%-stepped Alpha slider and a "add to
## recent" button, appended as the picker's own last child by setup().

func _alpha_row_children(p: ColorPicker) -> Array:
	var row := p.get_child(p.get_child_count() - 1)
	return row.get_children()


func test_configure_sets_the_app_wide_flags() -> void:
	var p := ColorPicker.new()
	ColorPickerExtras.configure(p)
	assert_true(p.edit_alpha)
	assert_true(p.edit_intensity)
	assert_eq(p.color_mode, ColorPicker.MODE_RGB)
	assert_false(p.deferred_mode)
	assert_eq(p.picker_shape, ColorPicker.SHAPE_VHS_CIRCLE)
	assert_false(p.can_add_swatches)
	assert_true(p.sampler_visible)
	assert_false(p.color_modes_visible)
	assert_false(p.sliders_visible)
	assert_false(p.hex_visible)
	assert_false(p.presets_visible)


func test_setup_appends_alpha_slider_seeded_from_current_color() -> void:
	var p := ColorPicker.new()
	p.color = Color(1, 1, 1, 0.5)
	ColorPickerExtras.setup(p)
	_mount(p)
	var alpha := _alpha_row_children(p)[1] as HSlider
	assert_eq(alpha.value, 0.5)
	assert_eq(alpha.step, ColorPickerExtras.ALPHA_STEP)


func test_dragging_alpha_slider_updates_picker_color_and_emits() -> void:
	var p := ColorPicker.new()
	p.color = Color(1, 0, 0, 1.0)
	ColorPickerExtras.setup(p)
	_mount(p)
	var got: Array[Color] = []
	p.color_changed.connect(func(c: Color) -> void: got.append(c))
	var alpha := _alpha_row_children(p)[1] as HSlider
	alpha.value = 0.3
	assert_eq(p.color, Color(1, 0, 0, 0.3))
	assert_eq(got, [Color(1, 0, 0, 0.3)])


## A real color_changed (the picker's own widgets, not a plain `.color =` assignment -- see
## color_bar_test.gd's own note on that) keeps the Alpha slider in sync too.
func test_real_color_change_updates_alpha_slider() -> void:
	var p := ColorPicker.new()
	ColorPickerExtras.setup(p)
	_mount(p)
	var alpha := _alpha_row_children(p)[1] as HSlider
	p.color = Color(0, 1, 0, 0.7)
	p.color_changed.emit(Color(0, 1, 0, 0.7))
	assert_eq(alpha.value, 0.7)


## `p.color = x` alone does NOT emit color_changed, so resync() is the one that has to be called
## after a direct reseed (ColorBar.set_paint_color, ColorEditPopup.edit, ...) to keep this in sync.
func test_resync_updates_alpha_slider_after_silent_reseed() -> void:
	var p := ColorPicker.new()
	ColorPickerExtras.setup(p)
	_mount(p)
	var alpha := _alpha_row_children(p)[1] as HSlider
	p.color = Color(0, 0, 1, 0.4)
	assert_ne(alpha.value, 0.4)  # stale until resync -- documents the gap resync() closes
	ColorPickerExtras.resync(p)
	assert_eq(alpha.value, 0.4)


func test_recent_button_pushes_current_color() -> void:
	var p := ColorPicker.new()
	p.color = Color(0.2, 0.4, 0.6, 1.0)
	ColorPickerExtras.setup(p)
	_mount(p)
	var btn := _alpha_row_children(p)[3] as Button
	btn.pressed.emit()
	assert_eq(RecentColors.history(), PackedStringArray([Color(0.2, 0.4, 0.6, 1.0).to_html(true)]))
