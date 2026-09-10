class_name SvgSimplifyDialog
extends PopupPanel
## Tolerance dialog for the SVG Simplify button (see .claude/docs/SVG_ASSETS.md "Merge and
## Simplify" / "Preview state"). Modelled on ComponentDeleteDialog's PopupPanel/stylebox/
## Esc-cancels shape and PreviewAlphaPopup's floating-slider idiom.
##
## This is a PURE VIEW -- it holds no tree and runs no passes itself. Every control change (a
## checkbox flip or a debounced slider tick) emits `preview_requested(opts)`; the shell is the one
## that owns an SvgPreviewSession, runs SvgSimplify.preview_tree ONCE, points the canvas at the
## result, and calls `set_report()` here with the numbers to show. Running the four passes here
## AND separately for the canvas would mean doing the work twice per slider tick for no reason.
##
## Code-built in `_ready()` per the project's UI rule -- there are only two .tscn files in this
## whole codebase.

const PREVIEW_DEBOUNCE_SEC := 0.15

## Emitted on load and on any debounced control change -- the shell responds with `set_report()`.
signal preview_requested(opts: SvgSimplify.Options)
## Hold-to-compare: true while the "Hold to see original" button is pressed.
signal compare_held(on: bool)
## Emitted when the user presses Simplify. `opts` reflects the dialog's own checkbox/slider state at
## that moment.
signal simplify_confirmed(opts: SvgSimplify.Options)
signal cancelled

var _box := VBoxContainer.new()
var _scope_label := Label.new()
var _structure_check := CheckBox.new()
var _degenerate_check := CheckBox.new()
var _reduce_check := CheckBox.new()
var _hidden_check := CheckBox.new()
var _slider := HSlider.new()
var _slider_value_label := Label.new()
var _result_label := Label.new()
var _compare_btn := Button.new()

var _preview_generation := 0

enum { PENDING, CONFIRM, CANCEL }
var _outcome: int = PENDING


func _ready() -> void:
	var panel_style := ThemeProvider.make_theme().get_stylebox("panel", "PopupPanel").duplicate() as StyleBoxFlat
	panel_style.border_color = ThemeProvider.COLOR_ISLAND_BORDER
	panel_style.set_border_width_all(1)
	add_theme_stylebox_override("panel", panel_style)

	# Growable content (the readout gains a line per warning) hosted in a ScrollContainer, the same
	# fix ColorEditPopup/RenderCategoryPopup use -- an under-measure degrades to a scrollbar instead
	# of a clip. See ColorEditPopup's own comment: "Keep wrap_controls off, host the contents in a
	# ScrollContainer, and size the popup explicitly."
	wrap_controls = false
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override(&"separation", 8)

	var title := Label.new()
	title.text = "Simplify SVG"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_box.add_child(title)
	_box.add_child(_scope_label)

	_structure_check.text = "Structure cleanup"
	_structure_check.button_pressed = true
	_structure_check.focus_mode = Control.FOCUS_NONE
	_structure_check.toggled.connect(func(_on: bool) -> void: _schedule_preview())
	_box.add_child(_structure_check)

	_degenerate_check.text = "Degenerate geometry"
	_degenerate_check.button_pressed = true
	_degenerate_check.focus_mode = Control.FOCUS_NONE
	_degenerate_check.toggled.connect(func(_on: bool) -> void: _schedule_preview())
	_box.add_child(_degenerate_check)

	var reduce_row := HBoxContainer.new()
	reduce_row.add_theme_constant_override(&"separation", 8)
	_reduce_check.text = "Anchor reduction"
	_reduce_check.button_pressed = true
	_reduce_check.focus_mode = Control.FOCUS_NONE
	_reduce_check.toggled.connect(func(_on: bool) -> void: _schedule_preview())
	reduce_row.add_child(_reduce_check)
	_box.add_child(reduce_row)

	var slider_row := HBoxContainer.new()
	slider_row.add_theme_constant_override(&"separation", 8)
	_slider.min_value = 0.05
	_slider.max_value = 2.0
	_slider.step = 0.05
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.value_changed.connect(_on_slider_changed)
	slider_row.add_child(_slider)
	slider_row.add_child(_slider_value_label)
	_box.add_child(slider_row)

	_hidden_check.text = "Drop fully-hidden shapes"
	_hidden_check.button_pressed = true
	_hidden_check.focus_mode = Control.FOCUS_NONE
	_hidden_check.toggled.connect(func(_on: bool) -> void: _schedule_preview())
	_box.add_child(_hidden_check)

	_result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Room for ~3 lines up front (the common case: readout + at most a couple of warnings), so the
	# popup is sized right on the FIRST open and only an unusual pile of warnings ever needs the
	# resize _resize_to_content() does when set_report() lands.
	_result_label.custom_minimum_size = Vector2(280.0, 48.0)
	_result_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_box.add_child(_result_label)

	_compare_btn.text = "Hold to see original"
	_compare_btn.focus_mode = Control.FOCUS_NONE
	_compare_btn.tooltip_text = "Hold to see the artwork exactly as it is now, release to see the simplified result"
	_compare_btn.button_down.connect(func() -> void: compare_held.emit(true))
	_compare_btn.button_up.connect(func() -> void: compare_held.emit(false))
	_box.add_child(_compare_btn)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override(&"separation", 8)
	_box.add_child(footer)
	var cancel_btn := Button.new()
	cancel_btn.text = "Close"
	cancel_btn.focus_mode = Control.FOCUS_NONE
	cancel_btn.pressed.connect(_on_close_pressed)
	footer.add_child(cancel_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	var simplify_btn := Button.new()
	simplify_btn.text = "Simplify"
	simplify_btn.focus_mode = Control.FOCUS_NONE
	simplify_btn.pressed.connect(_on_simplify_pressed)
	footer.add_child(simplify_btn)

	scroll.add_child(_box)
	add_child(scroll)
	popup_hide.connect(_on_hide)
	window_input.connect(_on_window_input)


## Opens the dialog against a scope description (`scope_count`/`is_selection` -- the shell computes
## this from the tree it is about to preview, since this view holds no tree of its own) and seeds
## the slider from `start_tolerance` (the sticky value from Settings -- this view never touches
## Settings itself, same as every other UI panel in this codebase). Anchored at `at`, clamped to the
## screen; the sentinel default centers it. Fires the first `preview_requested` immediately (no
## debounce) so the shell can seed the canvas preview and `set_report()` before the popup is shown.
func open(scope_count: int, is_selection: bool,
		start_tolerance: float = SvgSimplify.DEFAULT_TOLERANCE_TEXELS,
		at: Vector2 = Vector2(-1, -1)) -> void:
	_outcome = PENDING
	_scope_label.text = ("Selection: %d node(s)" % scope_count) if is_selection \
		else ("Whole document: %d node(s)" % scope_count)
	_slider.set_value_no_signal(clampf(start_tolerance, _slider.min_value, _slider.max_value))
	_on_slider_changed(_slider.value, false)
	_result_label.text = ""
	preview_requested.emit(options())
	_popup_sized(at)
	if get_flag(Window.FLAG_POPUP):
		# A compare workflow that dies the moment the user pans/zooms the canvas isn't a compare
		# workflow -- same idiom SettingsDialog/AtlasExportProgressDialog use for the same reason.
		set_flag(Window.FLAG_POPUP, false)


## The dialog's current control state as an Options instance -- the argument every
## `preview_requested`/`simplify_confirmed` signal also carries, exposed here for a caller that
## wants to peek without waiting for a signal.
func options() -> SvgSimplify.Options:
	var opts := SvgSimplify.Options.new()
	opts.structure = _structure_check.button_pressed
	opts.degenerate = _degenerate_check.button_pressed
	opts.reduce_anchors = _reduce_check.button_pressed
	opts.drop_hidden = _hidden_check.button_pressed
	opts.tolerance_texels = _slider.value
	return opts


## The shell hands back what `SvgSimplify.preview_tree(tree, scope, px_per_cell, options())`
## reported, after running it exactly once for both the canvas and this label.
func set_report(report: Dictionary) -> void:
	if not bool(report.get("changed", false)):
		_result_label.text = "Nothing to simplify at this tolerance."
	else:
		_result_label.text = "%d nodes, %d subpaths, %d anchors  ->  %d, %d, %d" % [
			int(report["nodes"]), int(report["subpaths"]), int(report["anchors"]),
			int(report["nodes_after"]), int(report["subpaths_after"]), int(report["anchors_after"])]
		for w in (report.get("warnings", []) as Array):
			_result_label.text += "\n" + String(w)
	if visible:
		_resize_to_content()


func _on_slider_changed(v: float, reschedule: bool = true) -> void:
	_slider_value_label.text = "%.2f texels" % v
	if reschedule:
		_schedule_preview()


func _schedule_preview() -> void:
	_preview_generation += 1
	var gen := _preview_generation
	var tree := get_tree()
	if tree == null:
		preview_requested.emit(options())  # no live SceneTree (e.g. a unit test) -- fire synchronously
		return
	tree.create_timer(PREVIEW_DEBOUNCE_SEC).timeout.connect(func() -> void:
		if gen == _preview_generation:
			preview_requested.emit(options()))


func _popup_sized(at: Vector2) -> void:
	var content_h := int(_box.get_combined_minimum_size().y) + 16  # PopupPanel content margins (8 top + 8 bottom)
	var want := Vector2i(340, content_h)
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))


## Re-measures `_box` and grows the window's height to fit, called when `set_report()` lands a
## readout taller than what `_popup_sized` guessed on open -- the actual fix for the dialog cutting
## off its own content: the real text arrives only after the first debounced preview tick, well
## after `open()` already sized the window against an empty label.
func _resize_to_content() -> void:
	var content_h := int(_box.get_combined_minimum_size().y) + 16
	var room := get_tree().root.size
	var want_h := mini(content_h, room.y)
	if want_h <= size.y:
		return
	size = Vector2i(size.x, want_h)
	position.y = clampi(position.y, 0, maxi(0, room.y - size.y))


# Esc closes without confirming -- same convention ComponentDeleteDialog/RenderCategoryPopup use.
func _on_window_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
		_outcome = CANCEL
		hide()


func _on_close_pressed() -> void:
	_outcome = CANCEL
	hide()


func _on_simplify_pressed() -> void:
	_outcome = CONFIRM
	hide()


func _on_hide() -> void:
	var r := _outcome
	_outcome = PENDING
	if r == CONFIRM:
		simplify_confirmed.emit(options())
	else:
		cancelled.emit()  # CANCEL (Esc / Close button) and PENDING (clicked outside) both discard
