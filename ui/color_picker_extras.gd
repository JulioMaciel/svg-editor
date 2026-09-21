class_name ColorPickerExtras
extends RefCounted
## Shared setup for every Godot `ColorPicker` in the app -- the embedded pickers (`ColorBar`,
## `ColorEditPopup`) and every `ColorPickerButton`'s internal one (`GradientPanel`'s per-stop
## swatch, `TextureGraphEditor`'s marker swatch, `TextureNodeUI`'s per-param VEC4 swatch, via
## `get_picker()`), so every place a user picks a color looks and behaves the same.
##
## configure() applies the app's fixed minimal look: VHS-circle wheel + sampler + the native hex
## field (so a color code can be typed/pasted; RRGGBB or RRGGBBAA) -- no mode dropdown, raw
## R/G/B/H/S/V sliders, presets, or swatch tray.
##
## setup() also appends a small row as the picker's own last child (`ColorPicker extends
## VBoxContainer`, so this lines up under the wheel exactly like a native row would): a 10%-stepped
## Alpha slider -- the native alpha edit is a continuous drag strip with no way to configure a step,
## which is why this exists as a separate control rather than a picker property -- and a "+" button
## that pushes the picker's current color into the app-wide `RecentColors` history.
##
## `ColorPicker.color`'s setter does NOT emit `color_changed` on a plain assignment (only real user
## interaction with the picker's own widgets does -- see color_bar_test.gd's
## test_paint_color_round_trips_and_emits, which re-emits by hand after assigning) -- so a caller
## that reseeds `picker.color` directly after setup() (ColorBar.set_paint_color, ColorEditPopup.edit/
## _seed_style_controls, TextureGraphEditor's marker reseed) must call resync() right after, or this
## row's Alpha slider goes stale until the user next drags something on the picker itself.

const ALPHA_STEP := 0.1
const _META_ALPHA := &"_color_picker_extras_alpha"
const _META_LABEL := &"_color_picker_extras_alpha_label"


static func configure(p: ColorPicker) -> void:
	p.edit_alpha = true
	p.edit_intensity = true
	p.color_mode = ColorPicker.MODE_RGB
	p.deferred_mode = false
	p.picker_shape = ColorPicker.SHAPE_VHS_CIRCLE
	p.can_add_swatches = false
	p.sampler_visible = true
	p.color_modes_visible = false
	p.sliders_visible = false
	p.hex_visible = true
	p.presets_visible = false


## configure() + appends the Alpha/Recent-colors row. The one call every real usage site makes.
static func setup(p: ColorPicker) -> void:
	configure(p)
	p.add_child(_build_row(p))


## Re-reads `p.color.a` into the Alpha slider/% label setup() added -- call after reseeding
## `p.color` directly (see the class doc above for why this can't just happen automatically).
## No-op if `p` was never setup()'d.
static func resync(p: ColorPicker) -> void:
	var alpha: HSlider = p.get_meta(_META_ALPHA, null)
	if alpha == null:
		return
	alpha.set_value_no_signal(p.color.a)
	var label: Label = p.get_meta(_META_LABEL, null)
	if label != null:
		label.text = "%d%%" % int(round(p.color.a * 100.0))


static func _build_row(p: ColorPicker) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 4)

	var label := Label.new()
	label.text = "Alpha"
	row.add_child(label)

	var alpha := HSlider.new()
	alpha.min_value = 0.0
	alpha.max_value = 1.0
	alpha.step = ALPHA_STEP
	alpha.value = p.color.a
	alpha.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(alpha)

	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(36, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.text = "%d%%" % int(round(p.color.a * 100.0))
	row.add_child(value_label)

	var recent_btn := Button.new()
	recent_btn.text = "+"
	recent_btn.tooltip_text = "Add to Recent Colors"
	recent_btn.focus_mode = Control.FOCUS_NONE
	recent_btn.custom_minimum_size = Vector2(28, 0)
	recent_btn.pressed.connect(func() -> void: RecentColors.push(p.color))
	row.add_child(recent_btn)

	# A real user drag needs to read back as a genuine color_changed (live preview, gradient stop
	# preview, etc. all listen for it) -- plain `p.color = c` alone wouldn't (see the class doc), so
	# this manually emits, same idiom the picker's own internal widgets use for a real edit.
	alpha.value_changed.connect(func(v: float) -> void:
		var c := p.color
		c.a = v
		p.color = c
		p.color_changed.emit(c)
		value_label.text = "%d%%" % int(round(v * 100.0)))
	# Keeps Alpha in sync when the user changes color via the wheel/sampler instead (a real edit,
	# which DOES emit) -- set_value_no_signal so this can't loop back into the handler above.
	p.color_changed.connect(func(c: Color) -> void:
		alpha.set_value_no_signal(c.a)
		value_label.text = "%d%%" % int(round(c.a * 100.0)))

	p.set_meta(_META_ALPHA, alpha)
	p.set_meta(_META_LABEL, value_label)
	return row
