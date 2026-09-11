class_name SvgMergeDialog
extends PopupPanel
## Confirmation for the SVG Merge button, shown while the canvas highlights the pending groups
## (CanvasView.set_svg_merge_preview) and, above the default tolerance, previews the actual
## recoloured result (CanvasView.set_svg_preview_tree) -- see .claude/docs/SVG_ASSETS.md "Preview
## state". Merge is pixel-lossless only at SvgMerge.DEFAULT_COLOR_TOLERANCE; the slider trades
## colour accuracy for fewer shapes above that, bounded by exactly the slider value (apply() always
## keeps the topmost member's own fill -- see SvgMerge's class doc).
##
## This is a PURE VIEW -- it holds no tree and runs no plan itself, same split
## SvgSimplifyDialog uses. Every control change (a debounced slider tick) emits
## `preview_requested(color_tolerance)`; the shell owns an SvgPreviewSession, runs
## SvgMerge.plan()+apply() against a throwaway clone ONCE, points the canvas at the result, and
## calls `set_report()` here with the numbers to show.
##
## Modelled directly on SvgSimplifyDialog (PopupPanel/stylebox/Esc-cancels shape, ScrollContainer +
## FLAG_POPUP-clear fix, debounced slider, "Hold to see original" compare button).
##
## Code-built in `_ready()` per the project's UI rule.

const PREVIEW_DEBOUNCE_SEC := 0.15

## Emitted on load and on any debounced slider change -- the shell responds with `set_report()`.
signal preview_requested(color_tolerance: float)
## Hold-to-compare: true while the "Hold to see original" button is pressed.
signal compare_held(on: bool)
## Emitted when the user presses Apply. `color_tolerance` reflects the slider's own value at that
## moment.
signal merge_confirmed(color_tolerance: float)
signal cancelled

var _box := VBoxContainer.new()
var _slider := HSlider.new()
var _slider_value_label := Label.new()
var _result_label := Label.new()
var _skipped_label := Label.new()
var _compare_btn := Button.new()

var _preview_generation := 0

enum { PENDING, CONFIRM, CANCEL }
var _outcome: int = PENDING


func _ready() -> void:
	var panel_style := ThemeProvider.make_theme().get_stylebox("panel", "PopupPanel").duplicate() as StyleBoxFlat
	panel_style.border_color = ThemeProvider.COLOR_ISLAND_BORDER
	panel_style.set_border_width_all(1)
	add_theme_stylebox_override("panel", panel_style)

	wrap_controls = false
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override(&"separation", 8)

	var title := Label.new()
	title.text = "Merge Shapes"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_box.add_child(title)

	var slider_row := HBoxContainer.new()
	slider_row.add_theme_constant_override(&"separation", 8)
	_slider.min_value = SvgMerge.MIN_COLOR_TOLERANCE
	_slider.max_value = SvgMerge.MAX_COLOR_TOLERANCE
	_slider.step = 0.005
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.value_changed.connect(_on_slider_changed)
	slider_row.add_child(_slider)
	slider_row.add_child(_slider_value_label)
	_box.add_child(slider_row)

	_result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_label.custom_minimum_size = Vector2(280.0, 0.0)
	_box.add_child(_result_label)

	_skipped_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_skipped_label.custom_minimum_size = Vector2(280.0, 0.0)
	_skipped_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_box.add_child(_skipped_label)

	_compare_btn.text = "Hold to see original"
	_compare_btn.focus_mode = Control.FOCUS_NONE
	_compare_btn.tooltip_text = "Hold to see the artwork exactly as it is now, release to see the merged result"
	_compare_btn.button_down.connect(func() -> void: compare_held.emit(true))
	_compare_btn.button_up.connect(func() -> void: compare_held.emit(false))
	_box.add_child(_compare_btn)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override(&"separation", 8)
	_box.add_child(footer)
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.focus_mode = Control.FOCUS_NONE
	cancel_btn.pressed.connect(_on_cancel_pressed)
	footer.add_child(cancel_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	var apply_btn := Button.new()
	apply_btn.text = "Apply"
	apply_btn.focus_mode = Control.FOCUS_NONE
	apply_btn.pressed.connect(_on_apply_pressed)
	footer.add_child(apply_btn)

	scroll.add_child(_box)
	add_child(scroll)
	popup_hide.connect(_on_hide)
	window_input.connect(_on_window_input)


## Opens the dialog, seeded from `start_tolerance` (the sticky value from Settings -- this view
## never touches Settings itself, same as SvgSimplifyDialog). Anchored at `at`, clamped to the
## screen; the sentinel default centers it. Fires the first `preview_requested` immediately (no
## debounce) so the shell can arm the preview and call `set_report()` before the popup is sized.
func open(start_tolerance: float = SvgMerge.DEFAULT_COLOR_TOLERANCE,
		at: Vector2 = Vector2(-1, -1)) -> void:
	_outcome = PENDING
	_slider.set_value_no_signal(clampf(start_tolerance, _slider.min_value, _slider.max_value))
	_on_slider_changed(_slider.value, false)
	_result_label.text = ""
	_skipped_label.text = ""
	preview_requested.emit(_slider.value)
	_popup_sized(at)
	if get_flag(Window.FLAG_POPUP):
		set_flag(Window.FLAG_POPUP, false)


## The shell hands back what arming the preview produced: `report` is SvgMerge.apply()'s own report
## (against the throwaway clone), `max_shift` is SvgMerge.plan()'s largest fill distance from any
## non-target member to its group's target, and `skipped` is plan()'s own z-order-split log.
func set_report(report: Dictionary, max_shift: float, skipped: Array[String]) -> void:
	var group_count := int(report.get("groups", 0))
	if group_count <= 0:
		_result_label.text = "Nothing to merge at this tolerance."
	else:
		var removed := int(report.get("removed", 0))
		var pruned := int(report.get("pruned_groups", 0))
		_result_label.text = "%d group(s), %d shape(s) -> %d" % \
			[group_count, removed + group_count, group_count]
		if pruned > 0:
			_result_label.text += ", %d empty group(s) removed" % pruned
		if max_shift > 0.0:
			_result_label.text += "\nmax colour shift %.1f%%" % (max_shift * 100.0)
	_skipped_label.text = "\n".join(skipped)
	if visible:
		_resize_to_content()


func _on_slider_changed(v: float, reschedule: bool = true) -> void:
	_slider_value_label.text = "%.1f%%" % (v * 100.0)
	if reschedule:
		_schedule_preview()


func _schedule_preview() -> void:
	_preview_generation += 1
	var gen := _preview_generation
	var tree := get_tree()
	if tree == null:
		preview_requested.emit(_slider.value)  # no live SceneTree (e.g. a unit test) -- fire synchronously
		return
	tree.create_timer(PREVIEW_DEBOUNCE_SEC).timeout.connect(func() -> void:
		if gen == _preview_generation:
			preview_requested.emit(_slider.value))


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


## Re-measures `_box` and grows the window's height to fit, same fix SvgSimplifyDialog needed --
## the real text only arrives after the first debounced preview tick, well after `open()` already
## sized the window against an empty label.
func _resize_to_content() -> void:
	var content_h := int(_box.get_combined_minimum_size().y) + 16
	var room := get_tree().root.size
	var want_h := mini(content_h, room.y)
	if want_h <= size.y:
		return
	size = Vector2i(size.x, want_h)
	position.y = clampi(position.y, 0, maxi(0, room.y - size.y))


# Esc cancels, same as ComponentDeleteDialog.
func _on_window_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
		_outcome = CANCEL
		hide()


func _on_cancel_pressed() -> void:
	_outcome = CANCEL
	hide()


func _on_apply_pressed() -> void:
	_outcome = CONFIRM
	hide()


func _on_hide() -> void:
	var r := _outcome
	_outcome = PENDING
	if r == CONFIRM:
		merge_confirmed.emit(_slider.value)
	else:
		cancelled.emit()  # CANCEL (Esc / Cancel button) and PENDING (clicked outside) both discard
