class_name ColorEditPopup
extends PopupPanel
## A color editor popup with live preview + explicit confirm/cancel, used to recolor the selection
## (`edit`), edit a named outline style's color/width/hand-drawn/dash/cap/join/multi-line look
## (`edit_outline`), edit one standalone line's raw stroke fields with no style-library link
## (`edit_segment` â€” same controls as `edit_outline` minus the name field/Delete button, since a raw
## segment isn't a named library entry; backs LineToolController's middle-click segment / shift+click
## whole-line editors, see CLAUDE.md "Line groups"), or edit a single gradient stop's color (`edit`,
## reused as-is â€” the shell seeds it with that stop's color and routes the result to a
## GradientEditSession instead of RecolorSession; see GradientHandleTool's on-canvas stop editing, which owns
## add/remove/move â€” this popup only ever picks one RGBA color).
## Dragging the picker emits `color_previewed`; dragging the width slider (grid-cell units, 0.0-2.0)
## emits `width_previewed`;
## dragging the roughness/bowing sliders or the passes spinbox emits `sketch_previewed`; picking a
## cap/join/dash-preset/line-count emits `cap_previewed`/`join_previewed`/`dash_previewed`/
## `lines_previewed` (the caller live-applies all of these, no undo). Clicking outside the
## popup or pressing Enter commits â€” `edit()` sessions emit `color_committed`, `edit_outline()`
## sessions emit `outline_committed`, `edit_segment()` sessions emit `segment_committed` instead;
## Esc cancels (`edit_cancelled` / `outline_cancelled` / `segment_cancelled`, the caller rolls back).
## Exactly one committed/cancelled signal fires per session, matching the mode it was opened in.
## `edit_outline()` mode also shows a "Delete style" button (`outline_delete_requested`)
## â€” moved here off OutlinePanel's row itself (see CLAUDE.md "Outline styles"), since a real Button
## overlapping a hover-toggled row was a recurring Godot hover-recompute flicker/click bug.
## Solid opaque panel background comes from `ThemeProvider.make_theme()`'s shared `PopupPanel`
## stylebox override (every popup in the app gets it, not just this one).
##
## `edit_outline()`/`edit_segment()` also show a collapsible "Gradient" section (an embedded
## `GradientPanel`, kind dropdown hidden -- an edge/line stroke gradient is always linear, its axis
## is never draggable, see `EdgeData.gradient_axis`) -- this is the ONLY place a stroke gradient is
## authored anywhere in the app; there is no Paint-column equivalent for edges. `gradient_previewed`
## fires on every stop edit (add/remove/move/reverse/drag), same "instant preview, single bundled
## commit at hide time" shape every other style field already has; the final `segment_committed`/
## `outline_committed` signal's trailing `gradient_stops` param is empty when the section is off
## (flat stroke) or the current stop list when it's on.

signal color_previewed(c: Color)
signal color_committed(c: Color)
signal edit_cancelled
signal width_previewed(w: float)
signal sketch_previewed(roughness: float, bowing: float, passes: int)
signal cap_previewed(cap: int)
signal join_previewed(join: int)
signal dash_previewed(dash_length: float, dash_gap: float)
signal lines_previewed(line_count: int, line_gap: float)
signal gradient_previewed(stops: Array[FaceGradient.Stop])
signal gradient_tip_fade_previewed(on: bool)
signal outline_committed(name: String, c: Color, w: float, roughness: float, bowing: float, passes: int,
	dash_length: float, dash_gap: float, cap: int, join: int, line_count: int, line_gap: float,
	gradient_stops: Array[FaceGradient.Stop], gradient_tip_fade: bool)
signal outline_cancelled
signal outline_delete_requested
signal segment_committed(c: Color, w: float, roughness: float, bowing: float, passes: int,
	dash_length: float, dash_gap: float, cap: int, join: int, line_count: int, line_gap: float,
	gradient_stops: Array[FaceGradient.Stop], gradient_tip_fade: bool)
signal segment_cancelled

enum { PENDING, CONFIRM, CANCEL, DELETE }

const _COLOR_DANGER := Color("e57373")
const _DASH_SOLID := 0
const _DASH_DASHED := 1
const _DASH_DOTTED := 2
const _DASH_CUSTOM := 3
## Converts the width slider's grid-cell-unit value into an effective px width before deriving dash
## presets below -- dash_length/dash_gap stay in their own (unconverted) px-like unit, so presets
## computed straight off the raw 0.0-2.0 width would come out far too small. 16.0 matches
## SettingsKeys.DEFAULT_PX_PER_CELL, a reasonable fixed reference (this popup has no doc to read the
## real px_per_cell from).
const _DASH_WIDTH_SCALE := 16.0

var _picker := ColorPicker.new()
var _name := LineEdit.new()
var _width := HSlider.new()
var _width_value_label := Label.new()
var _width_row: Control
var _roughness := HSlider.new()
var _roughness_value_label := Label.new()
var _bowing := HSlider.new()
var _bowing_value_label := Label.new()
var _passes := SpinBox.new()
var _sketch_box: Control
var _cap_buttons: Array[Button] = []
var _cap_group := ButtonGroup.new()
var _cap_row: Control
var _join_buttons: Array[Button] = []
var _join_group := ButtonGroup.new()
var _join_row: Control
var _dash_preset := OptionButton.new()
var _dash_length := SpinBox.new()
var _dash_gap := SpinBox.new()
var _dash_row: Control
var _dash_custom_row: Control
var _line_count := SpinBox.new()
var _line_gap := HSlider.new()
var _line_gap_value_label := Label.new()
var _lines_row: Control
var _line_gap_row: Control
var _style_preview := _StylePreview.new()
var _gradient_check := CheckButton.new()
var _gradient_content := VBoxContainer.new()
var _gradient_panel := GradientPanel.new()
var _gradient_baker := GradientBaker.new()
var _gradient_section: Control
var _gradient_on := false
var _gradient_stops: Array[FaceGradient.Stop] = []
var _tip_fade_check := CheckButton.new()
var _gradient_tip_fade := false
var _delete_btn := Button.new()
var _result: int = PENDING
var _outline_mode := false
var _segment_mode := false
var _box := VBoxContainer.new()  # content root -- _popup_sized reads its live minimum size so the popup is always tall enough to skip the scrollbar


func _ready() -> void:
	# Solid opaque background comes from ThemeProvider.make_theme()'s shared PopupPanel stylebox,
	# plus a simple border on top of it, just for this popup (the shared style has none).
	var panel_style := ThemeProvider.make_theme().get_stylebox("panel", "PopupPanel").duplicate() as StyleBoxFlat
	panel_style.border_color = ThemeProvider.COLOR_ISLAND_BORDER
	panel_style.set_border_width_all(1)
	add_theme_stylebox_override("panel", panel_style)

	# Gotcha (carried from the IDE): a ColorPicker can stretch a wrap_controls window off-screen.
	# Keep wrap_controls off, host the contents in a ScrollContainer, and size the popup explicitly.
	wrap_controls = false
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Vertical-only â€” otherwise a wide child (the style preview) triggers a spurious horizontal
	# scrollbar alongside the (expected, content-driven) vertical one. Mirrors TexturePanel's own
	# ScrollContainer, same reasoning.
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := _box
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.placeholder_text = "Style name"
	_name.visible = false
	_name.text_changed.connect(TextFilters.dash_to_underscore.bind(_name))
	box.add_child(_name)
	_delete_btn.text = "Delete style"
	_delete_btn.focus_mode = Control.FOCUS_NONE
	_delete_btn.visible = false
	_delete_btn.add_theme_color_override("font_color", _COLOR_DANGER)
	_delete_btn.add_theme_color_override("font_hover_color", _COLOR_DANGER)
	_delete_btn.pressed.connect(_on_delete_pressed)
	box.add_child(_delete_btn)
	_width.min_value = 0.0
	_width.max_value = 2.0
	_width.step = 0.1
	_width.value_changed.connect(_on_width_changed)
	var width_row := _slider_row("Width", _width, _width_value_label)
	width_row.visible = false
	box.add_child(width_row)
	_width_row = width_row

	var sketch_box := VBoxContainer.new()
	_roughness.min_value = 0.0
	_roughness.max_value = 0.5
	_roughness.step = 0.01
	_roughness.value_changed.connect(_on_sketch_changed)
	sketch_box.add_child(_slider_row("Roughness", _roughness, _roughness_value_label))
	_bowing.min_value = 0.0
	_bowing.max_value = 2.0
	_bowing.step = 0.05
	_bowing.value_changed.connect(_on_sketch_changed)
	sketch_box.add_child(_slider_row("Bowing", _bowing, _bowing_value_label))
	_passes.min_value = 1
	_passes.max_value = 3
	_passes.value_changed.connect(_on_sketch_changed)
	sketch_box.add_child(_labeled_row("Passes", _passes))
	sketch_box.visible = false
	box.add_child(sketch_box)
	_sketch_box = sketch_box

	var cap_row := HBoxContainer.new()
	var cap_label := Label.new()
	cap_label.text = "Cap"
	cap_row.add_child(cap_label)
	var cap_labels: Array[String] = ["Butt", "Round", "Square"]
	for i in cap_labels.size():
		var b := _make_toggle(cap_labels[i], _cap_group)
		b.toggled.connect(_on_cap_toggled.bind(i))
		cap_row.add_child(b)
		_cap_buttons.append(b)
	cap_row.visible = false
	box.add_child(cap_row)
	_cap_row = cap_row

	var join_row := HBoxContainer.new()
	var join_label := Label.new()
	join_label.text = "Join"
	join_row.add_child(join_label)
	var join_labels: Array[String] = ["Miter", "Round", "Bevel"]
	for i in join_labels.size():
		var jb := _make_toggle(join_labels[i], _join_group)
		jb.toggled.connect(_on_join_toggled.bind(i))
		join_row.add_child(jb)
		_join_buttons.append(jb)
	join_row.visible = false
	box.add_child(join_row)
	_join_row = join_row

	var dash_row := HBoxContainer.new()
	var dash_label := Label.new()
	dash_label.text = "Dash"
	_dash_preset.add_item("Solid", _DASH_SOLID)
	_dash_preset.add_item("Dashed", _DASH_DASHED)
	_dash_preset.add_item("Dotted", _DASH_DOTTED)
	_dash_preset.add_item("Custom", _DASH_CUSTOM)
	_dash_preset.item_selected.connect(_on_dash_preset_selected)
	dash_row.add_child(dash_label)
	dash_row.add_child(_dash_preset)
	dash_row.visible = false
	box.add_child(dash_row)
	_dash_row = dash_row
	var dash_custom_row := HBoxContainer.new()
	_dash_length.min_value = 0.0
	_dash_length.max_value = 200.0
	_dash_length.value_changed.connect(_on_dash_value_changed)
	_dash_gap.min_value = 0.0
	_dash_gap.max_value = 200.0
	_dash_gap.value_changed.connect(_on_dash_value_changed)
	dash_custom_row.add_child(_labeled_row("Length", _dash_length))
	dash_custom_row.add_child(_labeled_row("Gap", _dash_gap))
	dash_custom_row.visible = false
	box.add_child(dash_custom_row)
	_dash_custom_row = dash_custom_row

	var lines_row := HBoxContainer.new()
	_line_count.min_value = 1
	_line_count.max_value = 3
	_line_count.value_changed.connect(_on_lines_value_changed)
	lines_row.add_child(_labeled_row("Lines", _line_count))
	lines_row.visible = false
	box.add_child(lines_row)
	_lines_row = lines_row
	var line_gap_row := HBoxContainer.new()
	_line_gap.min_value = 0.0
	_line_gap.max_value = 20.0
	_line_gap.step = 0.5
	_line_gap.value_changed.connect(_on_lines_value_changed)
	line_gap_row.add_child(_slider_row("Line gap", _line_gap, _line_gap_value_label))
	line_gap_row.visible = false
	box.add_child(line_gap_row)
	_line_gap_row = line_gap_row

	_style_preview.visible = false
	box.add_child(_style_preview)

	ColorPickerExtras.setup(_picker)
	_picker.color_changed.connect(_on_picker_changed)
	box.add_child(_picker)

	var gradient_section := VBoxContainer.new()
	var gradient_header := HBoxContainer.new()
	_gradient_check.text = "Gradient"
	_gradient_check.focus_mode = Control.FOCUS_NONE
	_gradient_check.toggled.connect(_on_gradient_toggled)
	gradient_header.add_child(_gradient_check)
	gradient_section.add_child(gradient_header)
	_gradient_panel.set_baker(_gradient_baker)
	_gradient_panel.set_kind_editable(false)
	_gradient_panel.reverse_requested.connect(_on_gradient_reverse_requested)
	_gradient_panel.stop_add_requested.connect(_on_gradient_stop_add_requested)
	_gradient_panel.stop_remove_requested.connect(_on_gradient_stop_remove_requested)
	_gradient_panel.stop_move_requested.connect(_on_gradient_stop_move_requested)
	_gradient_panel.stop_offset_previewed.connect(_on_gradient_offset_previewed)
	_gradient_panel.stop_offset_committed.connect(_on_gradient_offset_committed)
	_gradient_panel.stop_color_previewed.connect(_on_gradient_color_previewed)
	_gradient_panel.stop_color_committed.connect(_on_gradient_color_committed)
	_gradient_content.add_child(_gradient_panel)
	# Butt-cap-only (see EdgeGradient's own doc comment) -- an additional length-wise fade toward the
	# gradient's own first stop at each of a Butt cap's bare sharp corners, which otherwise show no
	# variation along the edge's length at all. Row visibility follows both the section toggle AND
	# the current cap (see _refresh_tip_fade_visibility), so it only ever shows where it applies.
	_tip_fade_check.text = "Fade corners"
	_tip_fade_check.focus_mode = Control.FOCUS_NONE
	_tip_fade_check.toggled.connect(_on_tip_fade_toggled)
	_gradient_content.add_child(_tip_fade_check)
	_gradient_content.visible = false
	gradient_section.add_child(_gradient_content)
	gradient_section.visible = false
	box.add_child(gradient_section)
	_gradient_section = gradient_section

	scroll.add_child(box)
	add_child(scroll)
	popup_hide.connect(_on_hide)
	window_input.connect(_on_window_input)


func _make_toggle(text: String, group: ButtonGroup) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.button_group = group
	return b


func _labeled_row(text: String, control: Control) -> Control:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	row.add_child(control)
	return row


## Same as _labeled_row, plus a live-updating numeric value label on the right (decimals derived
## from the slider's own step, see _slider_value_text) -- the SpinBox rows (_labeled_row's other
## callers) already show their own editable number, so they don't need this.
func _slider_row(text: String, slider: HSlider, value_label: Label) -> Control:
	var row := _labeled_row(text, slider)
	value_label.custom_minimum_size = Vector2(40.0, 0.0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	value_label.text = _slider_value_text(slider.value, slider.step)
	slider.value_changed.connect(func(v: float) -> void: value_label.text = _slider_value_text(v, slider.step))
	row.add_child(value_label)
	return row


## Decimal places follow the slider's own step (0.05 -> 2, 0.1/0.5 -> 1, 1.0 -> 0) so the label
## never shows more precision than the slider can actually produce.
func _slider_value_text(v: float, step: float) -> String:
	var decimals := 2
	if step >= 0.999:
		decimals = 0
	elif step >= 0.099:
		decimals = 1
	return "%.*f" % [decimals, v]  # String.num() strips trailing zeros even with an explicit decimals count


## Sets a slider's value without emitting (matches every other seed_* call in
## _seed_style_controls) and keeps its value label in sync -- set_value_no_signal alone would
## leave the label stale until the user actually drags the slider.
func _seed_slider(slider: HSlider, value_label: Label, v: float) -> void:
	slider.set_value_no_signal(v)
	value_label.text = _slider_value_text(v, slider.step)


## Opens the editor seeded with `start`, anchored at `at` (a global screen position â€” the
## middle-click/stop-click that triggered this) and clamped to the screen; `at` left at its
## sentinel default centers the popup instead. Plain fill/stroke color recolor (no width/name/
## outline-only fields). Also reused to edit a single gradient stop's color.
func edit(start: Color, at: Vector2 = Vector2(-1, -1)) -> void:
	_outline_mode = false
	_segment_mode = false
	_name.visible = false
	_delete_btn.visible = false
	_width_row.visible = false
	_sketch_box.visible = false
	_cap_row.visible = false
	_join_row.visible = false
	_dash_row.visible = false
	_dash_custom_row.visible = false
	_lines_row.visible = false
	_line_gap_row.visible = false
	_style_preview.visible = false
	_gradient_section.visible = false
	_picker.visible = true
	_result = PENDING
	_picker.color = start
	ColorPickerExtras.resync(_picker)
	_popup_sized(at)


## Opens the editor in outline-style mode: name/width/sketch/cap/join/dash/lines controls shown
## alongside the color picker and a live style-sample preview.
func edit_outline(start_name: String, start_color: Color, start_width: float,
		start_roughness: float, start_bowing: float, start_passes: int,
		start_dash_length: float, start_dash_gap: float, start_cap: int, start_join: int,
		start_line_count: int, start_line_gap: float, start_gradient_stops: Array[FaceGradient.Stop] = [],
		start_gradient_tip_fade: bool = false, at: Vector2 = Vector2(-1, -1)) -> void:
	_outline_mode = true
	_segment_mode = false
	_name.visible = true
	_delete_btn.visible = true
	_name.text = start_name
	_seed_style_controls(start_color, start_width, start_roughness, start_bowing, start_passes,
		start_dash_length, start_dash_gap, start_cap, start_join, start_line_count, start_line_gap,
		start_gradient_stops, start_gradient_tip_fade)
	_popup_sized(at)


## Opens the editor in raw-segment mode: same width/sketch/cap/join/dash/lines controls as
## edit_outline, minus the name field and Delete button (a raw standalone-line segment isn't a named
## OutlineStyle library entry) -- backs LineToolController's middle-click (one edge) / shift+click
## (whole chain) editors.
func edit_segment(start_color: Color, start_width: float, start_roughness: float, start_bowing: float,
		start_passes: int, start_dash_length: float, start_dash_gap: float, start_cap: int,
		start_join: int, start_line_count: int, start_line_gap: float,
		start_gradient_stops: Array[FaceGradient.Stop] = [], start_gradient_tip_fade: bool = false,
		at: Vector2 = Vector2(-1, -1)) -> void:
	_outline_mode = false
	_segment_mode = true
	_name.visible = false
	_delete_btn.visible = false
	_seed_style_controls(start_color, start_width, start_roughness, start_bowing, start_passes,
		start_dash_length, start_dash_gap, start_cap, start_join, start_line_count, start_line_gap,
		start_gradient_stops, start_gradient_tip_fade)
	_popup_sized(at)


## Shared control-seeding for edit_outline/edit_segment -- everything but the name field/Delete
## button, which only edit_outline shows.
func _seed_style_controls(start_color: Color, start_width: float, start_roughness: float, start_bowing: float,
		start_passes: int, start_dash_length: float, start_dash_gap: float, start_cap: int,
		start_join: int, start_line_count: int, start_line_gap: float,
		start_gradient_stops: Array[FaceGradient.Stop], start_gradient_tip_fade: bool = false) -> void:
	_width_row.visible = true
	_sketch_box.visible = true
	_cap_row.visible = true
	_join_row.visible = true
	_dash_row.visible = true
	_lines_row.visible = true
	_style_preview.visible = true
	_gradient_section.visible = true
	_result = PENDING
	_picker.color = start_color
	ColorPickerExtras.resync(_picker)
	_gradient_stops = FaceGradient.clone_stops(start_gradient_stops)
	_gradient_on = _gradient_stops.size() >= 2
	_gradient_check.set_pressed_no_signal(_gradient_on)
	_gradient_content.visible = _gradient_on
	_picker.visible = not _gradient_on
	_gradient_panel.set_gradient(FaceGradient.Kind.LINEAR, _gradient_stops)
	_seed_slider(_width, _width_value_label, start_width)
	_seed_slider(_roughness, _roughness_value_label, start_roughness)
	_seed_slider(_bowing, _bowing_value_label, start_bowing)
	_passes.set_value_no_signal(start_passes)
	for b in _cap_buttons:
		b.set_pressed_no_signal(false)
	_cap_buttons[clampi(start_cap, 0, _cap_buttons.size() - 1)].set_pressed_no_signal(true)
	_gradient_tip_fade = start_gradient_tip_fade
	_tip_fade_check.set_pressed_no_signal(_gradient_tip_fade)
	_refresh_tip_fade_visibility()
	for jb in _join_buttons:
		jb.set_pressed_no_signal(false)
	_join_buttons[clampi(start_join, 0, _join_buttons.size() - 1)].set_pressed_no_signal(true)
	_dash_length.set_value_no_signal(start_dash_length)
	_dash_gap.set_value_no_signal(start_dash_gap)
	var preset := _DASH_SOLID if start_dash_length <= 0.0 else _DASH_CUSTOM
	_dash_preset.select(preset)
	_dash_custom_row.visible = preset != _DASH_SOLID
	_line_count.set_value_no_signal(start_line_count)
	_seed_slider(_line_gap, _line_gap_value_label, start_line_gap)
	_line_gap_row.visible = start_line_count > 1
	_sync_preview()


## Sizes the popup to fit every currently-visible control with no scrollbar, up to screen height --
## `_box.get_combined_minimum_size()` reflects only visible children (Godot containers skip hidden
## ones), so this comes out different per mode (edit/edit_outline/edit_segment show different rows).
## Falls back to scrolling only if the content genuinely can't fit the screen.
func _popup_sized(at: Vector2) -> void:
	var content_h := int(_box.get_combined_minimum_size().y) + 16  # PopupPanel content margins (8 top + 8 bottom)
	var want := Vector2i(320, content_h)
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))


func current() -> Color:
	return _picker.color


func _on_picker_changed(c: Color) -> void:
	color_previewed.emit(c)
	_sync_preview()


func _on_width_changed(w: float) -> void:
	width_previewed.emit(w)
	_sync_preview()


func _on_sketch_changed(_v: float) -> void:
	sketch_previewed.emit(_roughness.value, _bowing.value, int(_passes.value))
	_sync_preview()


func _on_cap_toggled(on: bool, idx: int) -> void:
	if not on:
		return
	cap_previewed.emit(idx)
	_refresh_tip_fade_visibility()
	_sync_preview()


func _on_join_toggled(on: bool, idx: int) -> void:
	if not on:
		return
	join_previewed.emit(idx)
	_sync_preview()


func _on_dash_preset_selected(idx: int) -> void:
	var w := _width.value * _DASH_WIDTH_SCALE
	match idx:
		_DASH_SOLID:
			_dash_length.set_value_no_signal(0.0)
			_dash_gap.set_value_no_signal(0.0)
			_dash_custom_row.visible = false
		_DASH_DASHED:
			_dash_length.set_value_no_signal(w * 3.0)
			_dash_gap.set_value_no_signal(w * 2.0)
			_dash_custom_row.visible = true
		_DASH_DOTTED:
			_dash_length.set_value_no_signal(maxf(1.0, w * 0.5))
			_dash_gap.set_value_no_signal(w * 1.5)
			_dash_custom_row.visible = true
		_:
			_dash_custom_row.visible = true
	dash_previewed.emit(_dash_length.value, _dash_gap.value)
	_sync_preview()


func _on_dash_value_changed(_v: float) -> void:
	dash_previewed.emit(_dash_length.value, _dash_gap.value)
	_sync_preview()


func _on_lines_value_changed(_v: float) -> void:
	_line_gap_row.visible = _line_count.value > 1.0
	lines_previewed.emit(int(_line_count.value), _line_gap.value)
	_sync_preview()


## The stops to actually preview/commit right now -- empty (flat) when the section is collapsed,
## even if `_gradient_stops` still holds cached data from a prior toggle-on in this same session.
func _effective_gradient_stops() -> Array[FaceGradient.Stop]:
	return _gradient_stops if _gradient_on else []


## Same idea as _effective_gradient_stops -- false whenever the checked box wouldn't currently show
## (section collapsed, or cap changed away from Butt after the box was checked), even if
## `_gradient_tip_fade` itself still holds a stale true from before. RawStrokeEditSession._apply
## re-derives this same gate independently too (the actual choke point that matters for what gets
## written to the document) -- this copy just keeps the live preview signal honest as well.
func _effective_gradient_tip_fade() -> bool:
	return _gradient_tip_fade and _gradient_on and _current_cap() == StrokeRibbon.Cap.BUTT


func _on_gradient_toggled(on: bool) -> void:
	_gradient_on = on
	_gradient_content.visible = on
	_picker.visible = not on  # the flat color picker is meaningless once stops drive the color
	if on and _gradient_stops.size() < 2:
		_gradient_stops = [FaceGradient.Stop.new(0.0, _picker.color), FaceGradient.Stop.new(1.0, Color.BLACK)]
		_gradient_panel.set_gradient(FaceGradient.Kind.LINEAR, _gradient_stops)
	_refresh_tip_fade_visibility()
	gradient_previewed.emit(_effective_gradient_stops())


## The "Fade corners" row only ever shows while the Gradient section is open AND Cap is Butt --
## ROUND/SQUARE already get their own end treatment (the cap fan), so the setting wouldn't do
## anything there. Called after every cap/gradient-toggle change and once at seed time.
func _refresh_tip_fade_visibility() -> void:
	_tip_fade_check.visible = _gradient_on and _current_cap() == StrokeRibbon.Cap.BUTT


func _on_tip_fade_toggled(on: bool) -> void:
	_gradient_tip_fade = on
	gradient_tip_fade_previewed.emit(_effective_gradient_tip_fade())


## Rebuilds the embedded panel's stop-row list (index-sensitive -- add/remove/move/reverse/a
## post-drag resort all need this, not just the cheap bar-only refresh_bar) and re-emits the preview
## signal. Mirrors editor_shell.gd's _refresh_gradient_panel, scoped to this popup's own local array.
func _refresh_gradient_ui() -> void:
	_gradient_panel.set_gradient(FaceGradient.Kind.LINEAR, _gradient_stops)
	gradient_previewed.emit(_effective_gradient_stops())


## Keeps `_gradient_stops` offset-ascending, same invariant FaceGradient/EdgeGradient's own
## _sort_stops enforce -- any handler whose edit can change relative offset order (drag, add-mid-bar,
## reverse) must re-sort before refreshing, or the Stops list's row order falls out of sync with the
## bar's actual left-to-right marker order.
func _sort_gradient_stops() -> void:
	_gradient_stops.sort_custom(func(a: FaceGradient.Stop, b: FaceGradient.Stop) -> bool: return a.offset < b.offset)


func _on_gradient_reverse_requested() -> void:
	for s in _gradient_stops:
		s.offset = 1.0 - s.offset
	_gradient_stops.reverse()
	_sort_gradient_stops()
	_refresh_gradient_ui()


func _on_gradient_stop_add_requested(at_t: float) -> void:
	var throwaway := EdgeGradient.new()
	throwaway.stops = _gradient_stops
	var t := throwaway.next_stop_offset() if at_t < 0.0 else at_t
	var color: Color = throwaway.to_gradient().sample(t)
	_gradient_stops.append(FaceGradient.Stop.new(t, color))
	_sort_gradient_stops()
	_refresh_gradient_ui()


func _on_gradient_stop_remove_requested(idx: int) -> void:
	if _gradient_stops.size() <= 2 or idx < 0 or idx >= _gradient_stops.size():
		return
	_gradient_stops.remove_at(idx)
	_refresh_gradient_ui()


## Swaps stop `idx`'s color with its neighbor at `idx + delta` -- offsets are left untouched, same
## semantics as editor_shell.gd's face-gradient handler of the same name.
func _on_gradient_stop_move_requested(idx: int, delta: int) -> void:
	var other := idx + delta
	if idx < 0 or idx >= _gradient_stops.size() or other < 0 or other >= _gradient_stops.size():
		return
	var tmp := _gradient_stops[idx].color
	_gradient_stops[idx].color = _gradient_stops[other].color
	_gradient_stops[other].color = tmp
	_refresh_gradient_ui()


func _on_gradient_offset_previewed(idx: int, t: float) -> void:
	if idx < 0 or idx >= _gradient_stops.size():
		return
	_gradient_stops[idx].offset = t
	_gradient_panel.refresh_bar(_gradient_stops)
	gradient_previewed.emit(_effective_gradient_stops())


func _on_gradient_offset_committed(idx: int, t: float) -> void:
	if idx < 0 or idx >= _gradient_stops.size():
		return
	var dragged := _gradient_stops[idx]
	dragged.offset = t
	_sort_gradient_stops()
	_gradient_panel.select_stop(_gradient_stops.find(dragged))
	_refresh_gradient_ui()


func _on_gradient_color_previewed(idx: int, c: Color) -> void:
	if idx < 0 or idx >= _gradient_stops.size():
		return
	_gradient_stops[idx].color = c
	_gradient_panel.refresh_bar(_gradient_stops)
	gradient_previewed.emit(_effective_gradient_stops())


func _on_gradient_color_committed(idx: int, c: Color) -> void:
	if idx < 0 or idx >= _gradient_stops.size():
		return
	_gradient_stops[idx].color = c
	_refresh_gradient_ui()


func _current_cap() -> int:
	for i in _cap_buttons.size():
		if _cap_buttons[i].button_pressed:
			return i
	return StrokeRibbon.Cap.ROUND


func _current_join() -> int:
	for i in _join_buttons.size():
		if _join_buttons[i].button_pressed:
			return i
	return StrokeRibbon.Join.ROUND


## Keeps the live style-sample preview (a synthetic bent stroke exercising cap/join/dash/lines
## together â€” a straight edge in this app never has an interior bend to show join on, so this
## widget draws one on demand) in sync with every control's current value.
func _sync_preview() -> void:
	if not _outline_mode and not _segment_mode:
		return
	_style_preview.color = _picker.color
	_style_preview.width = _width.value
	_style_preview.roughness = _roughness.value
	_style_preview.bowing = _bowing.value
	_style_preview.sketch_passes = int(_passes.value)
	_style_preview.dash_length = _dash_length.value
	_style_preview.dash_gap = _dash_gap.value
	_style_preview.cap = _current_cap()
	_style_preview.join = _current_join()
	_style_preview.line_count = int(_line_count.value)
	_style_preview.line_gap = _line_gap.value
	_style_preview.queue_redraw()


# Esc cancels (rollback), Enter confirms. Click-outside is handled by _on_hide (PENDING -> commit).
func _on_window_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if k.keycode == KEY_ESCAPE:
		_result = CANCEL
		hide()
	elif k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER:
		_result = CONFIRM
		hide()


func _on_delete_pressed() -> void:
	_result = DELETE
	hide()


func _on_hide() -> void:
	var r := _result
	_result = PENDING
	if _outline_mode:
		if r == DELETE:
			outline_delete_requested.emit()
		elif r == CANCEL:
			outline_cancelled.emit()
		else:
			outline_committed.emit(_name.text, _picker.color, _width.value,
				_roughness.value, _bowing.value, int(_passes.value),
				_dash_length.value, _dash_gap.value, _current_cap(), _current_join(),
				int(_line_count.value), _line_gap.value, _effective_gradient_stops(),
				_effective_gradient_tip_fade())
	elif _segment_mode:
		if r == CANCEL:
			segment_cancelled.emit()
		else:
			segment_committed.emit(_picker.color, _width.value,
				_roughness.value, _bowing.value, int(_passes.value),
				_dash_length.value, _dash_gap.value, _current_cap(), _current_join(),
				int(_line_count.value), _line_gap.value, _effective_gradient_stops(),
				_effective_gradient_tip_fade())
	elif r == CANCEL:
		edit_cancelled.emit()
	else:
		color_committed.emit(_picker.color)  # CONFIRM (Enter) or PENDING (clicked outside)


## Synthetic bent (L-shaped) sample stroke run through the exact same offset/dash pipeline as
## CanvasView._draw_ribbon_edge, so cap/join/dash/multi-line are all visible together â€” a real edge
## in this app is often a straight 2-point chord with nothing for "join" to act on, so this widget
## deliberately draws a bend to make that control visible while authoring a style.
class _StylePreview extends Control:
	## Local px-per-cell reference for scaling `width` (grid-cell units, like EdgeData.width) into
	## this widget's own raw-pixel drawing space -- roughness/bowing sample points are already raw
	## px here (unlike OutlinePanel._Preview, which converts through its own CELL_PX), so only width
	## needs this scale applied.
	const CELL_PX := 24.0

	var color := Color.WHITE
	var width := 0.1
	var roughness := 0.0
	var bowing := 0.0
	var sketch_passes := 1
	var dash_length := 0.0
	var dash_gap := 0.0
	var cap := StrokeRibbon.Cap.ROUND
	var join := StrokeRibbon.Join.ROUND
	var line_count := 1
	var line_gap := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(280, 140)

	func _draw() -> void:
		var pad := 28.0
		var base := PackedVector2Array([
			Vector2(pad, pad), Vector2(pad, size.y - pad), Vector2(size.x - pad, size.y - pad)])
		var lc := maxi(1, line_count)
		for pass_pts in SketchStroke.passes(base, roughness, bowing, sketch_passes, 1):
			for k in lc:
				var offset_dist := (float(k) - float(lc - 1) * 0.5) * line_gap
				var offset_pts := StrokeRibbon.offset(pass_pts, offset_dist)
				for seg in DashSplitter.split(offset_pts, dash_length, dash_gap):
					var poly := StrokeRibbon.build_polygon(seg, width * CELL_PX, cap, join)
					if poly.size() >= 3:
						draw_colored_polygon(poly, color)
					else:
						draw_polyline(seg, color, width * CELL_PX)
