class_name ColorEditPopup
extends PopupPanel
## A color editor popup with live preview + explicit confirm/cancel, used to recolor the selection
## (`edit`), edit a named border style's color/width/hand-drawn/dash/cap/join/multi-line look
## (`edit_border`), or edit a single gradient stop's color (`edit`, reused as-is — the shell seeds it
## with that stop's color and routes the result to a GradientEditSession instead of RecolorSession;
## see PaintTool's on-canvas stop editing, which owns add/remove/move — this popup only ever picks
## one RGBA color).
## Dragging the picker emits `color_previewed`; dragging the width spinbox emits `width_previewed`;
## dragging the roughness/bowing sliders or the passes spinbox emits `sketch_previewed`; picking a
## cap/join/dash-preset/line-count emits `cap_previewed`/`join_previewed`/`dash_previewed`/
## `lines_previewed` (the caller live-applies all of these, no undo); clicking a texture-recipe
## swatch just sets the color picker to that recipe's marker color, riding the existing
## `color_previewed` wiring unchanged — see CLAUDE.md "Textured Borders". Clicking outside the
## popup or pressing Enter commits — `edit()` sessions emit `color_committed`, `edit_border()`
## sessions emit `border_committed` instead; Esc cancels (`edit_cancelled` / `border_cancelled`, the
## caller rolls back). Exactly one committed/cancelled signal fires per session, matching the mode
## it was opened in. `edit_border()` mode also shows a "Delete style" button (`border_delete_requested`)
## — moved here off BordersPanel's row itself (see CLAUDE.md "Border styles"), since a real Button
## overlapping a hover-toggled row was a recurring Godot hover-recompute flicker/click bug.
## Solid opaque panel background (see `_ready`) — a PopupPanel over the canvas otherwise inherits
## the engine's semi-transparent default panel style, unreadable against art underneath.

signal color_previewed(c: Color)
signal color_committed(c: Color)
signal edit_cancelled
signal width_previewed(w: int)
signal sketch_previewed(roughness: float, bowing: float, passes: int)
signal cap_previewed(cap: int)
signal join_previewed(join: int)
signal dash_previewed(dash_length: float, dash_gap: float)
signal lines_previewed(line_count: int, line_gap: float)
signal border_committed(name: String, c: Color, w: int, roughness: float, bowing: float, passes: int,
	dash_length: float, dash_gap: float, cap: int, join: int, line_count: int, line_gap: float)
signal border_cancelled
signal border_delete_requested

enum { PENDING, CONFIRM, CANCEL, DELETE }

const SWATCH := 28
const _NONE_COLOR := Color(0.2, 0.2, 0.2, 1.0)
const _COLOR_DANGER := Color("e57373")
const _DASH_SOLID := 0
const _DASH_DASHED := 1
const _DASH_DOTTED := 2
const _DASH_CUSTOM := 3

var _picker := ColorPicker.new()
var _name := LineEdit.new()
var _width := SpinBox.new()
var _width_row: Control
var _roughness := HSlider.new()
var _bowing := HSlider.new()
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
var _lines_row: Control
var _line_gap_row: Control
var _texture_row := HBoxContainer.new()
var _texture_row_container: Control
var _texture_buttons: Dictionary[int, Button] = {}
var _none_button: Button
var _style_preview := _StylePreview.new()
var _texture_library: TextureLibrary
var _texture_baker: TextureBaker
var _delete_btn := Button.new()
var _result: int = PENDING
var _border_mode := false


func _ready() -> void:
	# Solid opaque background — a PopupPanel over the canvas otherwise picks up the engine's
	# default (semi-transparent) panel style, making the controls hard to read against art.
	var bg := StyleBoxFlat.new()
	bg.bg_color = ThemeProvider.COLOR_PANEL_BG
	bg.set_corner_radius_all(4)
	bg.content_margin_left = 8.0
	bg.content_margin_right = 8.0
	bg.content_margin_top = 8.0
	bg.content_margin_bottom = 8.0
	add_theme_stylebox_override("panel", bg)

	# Gotcha (carried from the IDE): a ColorPicker can stretch a wrap_controls window off-screen.
	# Keep wrap_controls off, host the contents in a ScrollContainer, and size the popup explicitly.
	wrap_controls = false
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.placeholder_text = "Style name"
	_name.visible = false
	box.add_child(_name)
	_delete_btn.text = "Delete style"
	_delete_btn.focus_mode = Control.FOCUS_NONE
	_delete_btn.visible = false
	_delete_btn.add_theme_color_override("font_color", _COLOR_DANGER)
	_delete_btn.add_theme_color_override("font_hover_color", _COLOR_DANGER)
	_delete_btn.pressed.connect(_on_delete_pressed)
	box.add_child(_delete_btn)
	var width_row := HBoxContainer.new()
	var width_label := Label.new()
	width_label.text = "Width (px)"
	_width.min_value = 1
	_width.max_value = 32
	_width.value_changed.connect(_on_width_changed)
	width_row.add_child(width_label)
	width_row.add_child(_width)
	width_row.visible = false
	box.add_child(width_row)
	_width_row = width_row

	var sketch_box := VBoxContainer.new()
	_roughness.min_value = 0.0
	_roughness.max_value = 2.0
	_roughness.step = 0.05
	_roughness.value_changed.connect(_on_sketch_changed)
	sketch_box.add_child(_labeled_row("Roughness", _roughness))
	_bowing.min_value = 0.0
	_bowing.max_value = 2.0
	_bowing.step = 0.05
	_bowing.value_changed.connect(_on_sketch_changed)
	sketch_box.add_child(_labeled_row("Bowing", _bowing))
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
	line_gap_row.add_child(_labeled_row("Line gap", _line_gap))
	line_gap_row.visible = false
	box.add_child(line_gap_row)
	_line_gap_row = line_gap_row

	var texture_container := VBoxContainer.new()
	var texture_label := Label.new()
	texture_label.text = "Texture"
	texture_container.add_child(texture_label)
	texture_container.add_child(_texture_row)
	texture_container.visible = false
	box.add_child(texture_container)
	_texture_row_container = texture_container

	_style_preview.visible = false
	box.add_child(_style_preview)

	_picker.edit_alpha = true
	_picker.color_changed.connect(_on_picker_changed)
	box.add_child(_picker)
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


## Wires the game-wide TextureLibrary/TextureBaker so the border editor can show a texture-recipe
## swatch picker — clicking a swatch sets the color picker to that recipe's marker color (mirrors
## how a face's fill becomes texturized purely by color match; no separate "linked" field exists).
func set_texture_resolver(library: TextureLibrary, baker: TextureBaker) -> void:
	if _texture_baker != null and _texture_baker.baked.is_connected(_on_texture_baked):
		_texture_baker.baked.disconnect(_on_texture_baked)
	_texture_library = library
	_texture_baker = baker
	if _texture_baker != null:
		_texture_baker.baked.connect(_on_texture_baked)


func _on_texture_baked(recipe_id: int) -> void:
	var thumb: TiledPreviewRect = _texture_buttons[recipe_id].get_child(0) if _texture_buttons.has(recipe_id) else null
	if thumb != null and _texture_library != null:
		var r := _texture_library.get_recipe(recipe_id)
		if r != null:
			thumb.set_texture(_texture_baker.get_texture(r))
	_sync_preview()


func _refresh_texture_swatches() -> void:
	for c in _texture_row.get_children():
		c.queue_free()
	_texture_buttons.clear()
	_none_button = null
	if _texture_library == null:
		_texture_row_container.visible = false
		return
	_texture_row_container.visible = true
	var none_btn := Button.new()
	none_btn.text = "None"
	none_btn.focus_mode = Control.FOCUS_NONE
	none_btn.custom_minimum_size = Vector2(SWATCH * 2, SWATCH)
	none_btn.pressed.connect(func() -> void:
		_picker.color = _NONE_COLOR
		_on_picker_changed(_NONE_COLOR))
	_texture_row.add_child(none_btn)
	_none_button = none_btn
	for r in _texture_library.recipes():
		var btn := Button.new()
		btn.flat = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(SWATCH, SWATCH)
		btn.tooltip_text = r.name
		var thumb := TiledPreviewRect.new(SWATCH)
		thumb.fallback = r.marker_color
		if _texture_baker != null:
			var tex := _texture_baker.get_texture(r)
			if tex != null:
				thumb.set_texture(tex)
		thumb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		btn.add_child(thumb)
		var marker := r.marker_color
		btn.pressed.connect(func() -> void:
			_picker.color = marker
			_on_picker_changed(marker))
		_texture_row.add_child(btn)
		_texture_buttons[r.id] = btn
	_update_texture_swatch_highlight()


func _update_texture_swatch_highlight() -> void:
	if _texture_library == null:
		return
	var recipe := _texture_library.recipe_for_color(_picker.color)
	for rid in _texture_buttons:
		_texture_buttons[rid].modulate = ThemeProvider.COLOR_ACCENT if (recipe != null and recipe.id == rid) else Color.WHITE
	if _none_button != null:
		_none_button.modulate = ThemeProvider.COLOR_ACCENT if recipe == null else Color.WHITE


## Opens the editor seeded with `start`, anchored at `at` (a global screen position — the
## middle-click/stop-click that triggered this) and clamped to the screen; `at` left at its
## sentinel default centers the popup instead. Plain fill/stroke color recolor (no width/name/
## border-only fields). Also reused to edit a single gradient stop's color.
func edit(start: Color, at: Vector2 = Vector2(-1, -1)) -> void:
	_border_mode = false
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
	_texture_row_container.visible = false
	_style_preview.visible = false
	_result = PENDING
	_picker.color = start
	_popup_sized(at)


## Opens the editor in border-style mode: name/width/sketch/cap/join/dash/lines/texture controls
## shown alongside the color picker and a live style-sample preview.
func edit_border(start_name: String, start_color: Color, start_width: int,
		start_roughness: float, start_bowing: float, start_passes: int,
		start_dash_length: float, start_dash_gap: float, start_cap: int, start_join: int,
		start_line_count: int, start_line_gap: float, at: Vector2 = Vector2(-1, -1)) -> void:
	_border_mode = true
	_name.visible = true
	_delete_btn.visible = true
	_width_row.visible = true
	_sketch_box.visible = true
	_cap_row.visible = true
	_join_row.visible = true
	_dash_row.visible = true
	_lines_row.visible = true
	_texture_row_container.visible = _texture_library != null
	_style_preview.visible = true
	_result = PENDING
	_name.text = start_name
	_picker.color = start_color
	_width.set_value_no_signal(start_width)
	_roughness.set_value_no_signal(start_roughness)
	_bowing.set_value_no_signal(start_bowing)
	_passes.set_value_no_signal(start_passes)
	for b in _cap_buttons:
		b.set_pressed_no_signal(false)
	_cap_buttons[clampi(start_cap, 0, _cap_buttons.size() - 1)].set_pressed_no_signal(true)
	for jb in _join_buttons:
		jb.set_pressed_no_signal(false)
	_join_buttons[clampi(start_join, 0, _join_buttons.size() - 1)].set_pressed_no_signal(true)
	_dash_length.set_value_no_signal(start_dash_length)
	_dash_gap.set_value_no_signal(start_dash_gap)
	var preset := _DASH_SOLID if start_dash_length <= 0.0 else _DASH_CUSTOM
	_dash_preset.select(preset)
	_dash_custom_row.visible = preset != _DASH_SOLID
	_line_count.set_value_no_signal(start_line_count)
	_line_gap.set_value_no_signal(start_line_gap)
	_line_gap_row.visible = start_line_count > 1
	_refresh_texture_swatches()
	_sync_preview()
	_popup_sized(at)


func _popup_sized(at: Vector2) -> void:
	var want := Vector2i(320, 720)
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
	_update_texture_swatch_highlight()
	_sync_preview()


func _on_width_changed(w: float) -> void:
	width_previewed.emit(int(w))
	_sync_preview()


func _on_sketch_changed(_v: float) -> void:
	sketch_previewed.emit(_roughness.value, _bowing.value, int(_passes.value))
	_sync_preview()


func _on_cap_toggled(on: bool, idx: int) -> void:
	if not on:
		return
	cap_previewed.emit(idx)
	_sync_preview()


func _on_join_toggled(on: bool, idx: int) -> void:
	if not on:
		return
	join_previewed.emit(idx)
	_sync_preview()


func _on_dash_preset_selected(idx: int) -> void:
	var w := _width.value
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


## Keeps the live style-sample preview (a synthetic bent stroke exercising cap/join/dash/lines/
## texture together — a straight edge in this app never has an interior bend to show join on, so
## this widget draws one on demand) in sync with every control's current value.
func _sync_preview() -> void:
	if not _border_mode:
		return
	_style_preview.color = _picker.color
	_style_preview.width = int(_width.value)
	_style_preview.roughness = _roughness.value
	_style_preview.bowing = _bowing.value
	_style_preview.sketch_passes = int(_passes.value)
	_style_preview.dash_length = _dash_length.value
	_style_preview.dash_gap = _dash_gap.value
	_style_preview.cap = _current_cap()
	_style_preview.join = _current_join()
	_style_preview.line_count = int(_line_count.value)
	_style_preview.line_gap = _line_gap.value
	if _texture_library != null:
		var recipe := _texture_library.recipe_for_color(_picker.color)
		_style_preview.recipe = recipe
		_style_preview.tiling = recipe.tiling if recipe != null else 32.0
		_style_preview.texture = _texture_baker.get_texture(recipe) if (recipe != null and _texture_baker != null) else null
	else:
		_style_preview.recipe = null
		_style_preview.texture = null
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
	if _border_mode:
		if r == DELETE:
			border_delete_requested.emit()
		elif r == CANCEL:
			border_cancelled.emit()
		else:
			border_committed.emit(_name.text, _picker.color, int(_width.value),
				_roughness.value, _bowing.value, int(_passes.value),
				_dash_length.value, _dash_gap.value, _current_cap(), _current_join(),
				int(_line_count.value), _line_gap.value)
	elif r == CANCEL:
		edit_cancelled.emit()
	else:
		color_committed.emit(_picker.color)  # CONFIRM (Enter) or PENDING (clicked outside)


## Synthetic bent (L-shaped) sample stroke run through the exact same offset/dash/ribbon pipeline
## as CanvasView._draw_ribbon_edge, so cap/join/dash/multi-line/texture are all visible together —
## a real edge in this app is often a straight 2-point chord with nothing for "join" to act on, so
## this widget deliberately draws a bend to make that control visible while authoring a style.
class _StylePreview extends Control:
	var color := Color.WHITE
	var width := 2
	var roughness := 0.0
	var bowing := 0.0
	var sketch_passes := 1
	var dash_length := 0.0
	var dash_gap := 0.0
	var cap := StrokeRibbon.Cap.ROUND
	var join := StrokeRibbon.Join.ROUND
	var line_count := 1
	var line_gap := 0.0
	var recipe: TextureRecipe
	var texture: Texture2D
	var tiling := 32.0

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
					if recipe != null:
						var poly := StrokeRibbon.build_polygon(seg, float(width), cap, join)
						if poly.size() >= 3:
							if texture != null:
								var uvs := PackedVector2Array()
								for p in poly:
									uvs.append(p / maxf(tiling, 0.0001))
								draw_colored_polygon(poly, Color.WHITE, uvs, texture)
							else:
								draw_colored_polygon(poly, color)
					else:
						draw_polyline(seg, color, float(width))
