class_name SvgMergeDialog
extends PopupPanel
## Confirmation for the SVG Merge button, shown while the canvas highlights the pending groups
## (CanvasView.set_svg_merge_preview) -- see .claude/docs/SVG_ASSETS.md "Preview state". Merge is
## pixel-lossless, so this dialog carries no live-recompute readout the way SvgSimplifyDialog does:
## the plan is already final the moment plan() ran, only Apply/Cancel remain.
##
## Same PopupPanel/stylebox/Esc-cancels shape as ComponentDeleteDialog, plus the ScrollContainer +
## FLAG_POPUP-clear fix SvgSimplifyDialog also needed (a "skipped" pile can grow past the guessed
## height, and clicking the canvas to compare the highlight shouldn't dismiss the dialog).
##
## Code-built in `_ready()` per the project's UI rule.

signal merge_confirmed
signal cancelled

var _box := VBoxContainer.new()
var _stats_label := Label.new()
var _skipped_label := Label.new()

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

	_stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stats_label.custom_minimum_size = Vector2(280.0, 0.0)
	_box.add_child(_stats_label)

	_skipped_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_skipped_label.custom_minimum_size = Vector2(280.0, 0.0)
	_skipped_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_box.add_child(_skipped_label)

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


## Opens the confirmation for `groups` (SvgMerge.plan()'s own return shape), anchored at `at`
## (clamped to the screen; the sentinel default centers it).
func open(groups: Array[PackedInt32Array], skipped: Array[String], at: Vector2 = Vector2(-1, -1)) -> void:
	_outcome = PENDING
	var shape_count := 0
	for g in groups:
		shape_count += g.size()
	_stats_label.text = "%d group(s), %d shape(s) -> %d" % [groups.size(), shape_count, groups.size()]
	_skipped_label.text = "\n".join(skipped)
	_popup_sized(at)
	if get_flag(Window.FLAG_POPUP):
		set_flag(Window.FLAG_POPUP, false)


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
		merge_confirmed.emit()
	else:
		cancelled.emit()  # CANCEL (Esc / Cancel button) and PENDING (clicked outside) both discard
