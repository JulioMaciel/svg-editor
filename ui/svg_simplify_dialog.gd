class_name SvgSimplifyDialog
extends PopupPanel
## Tolerance dialog for the SVG Simplify button (see .claude/docs/SVG_ASSETS.md "Merge and
## Simplify"). Modelled on ComponentDeleteDialog's PopupPanel/stylebox/Esc-cancels shape and
## PreviewAlphaPopup's floating-slider idiom. Unlike either of those, this one keeps recomputing a
## live before/after readout as the controls change (SvgSimplify.preview against a round-tripped
## clone -- the tree handed to `open()` is never mutated until the user actually presses Simplify),
## debounced with a SceneTreeTimer so dragging the slider doesn't re-run all four passes per pixel.
##
## Code-built in `_ready()` per the project's UI rule -- there are only two .tscn files in this
## whole codebase.

const PREVIEW_DEBOUNCE_SEC := 0.15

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

var _tree: SvgTree
var _scope := PackedInt32Array()
var _px_per_cell := SettingsKeys.DEFAULT_PX_PER_CELL
var _preview_generation := 0

enum { PENDING, CONFIRM, CANCEL }
var _outcome: int = PENDING


func _ready() -> void:
	var panel_style := ThemeProvider.make_theme().get_stylebox("panel", "PopupPanel").duplicate() as StyleBoxFlat
	panel_style.border_color = ThemeProvider.COLOR_ISLAND_BORDER
	panel_style.set_border_width_all(1)
	add_theme_stylebox_override("panel", panel_style)

	wrap_controls = false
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
	_result_label.custom_minimum_size = Vector2(280.0, 0.0)
	_result_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_box.add_child(_result_label)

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

	add_child(_box)
	popup_hide.connect(_on_hide)
	window_input.connect(_on_window_input)


## Opens the dialog against `tree` (read-only until Simplify is pressed -- never mutated by the
## live preview), `scope` (the current SVG selection; empty means the whole document, same
## convention SvgMerge follows), `px_per_cell` (for converting the slider's exported-texel value
## into a per-node local tolerance), and `start_tolerance` (the sticky value from Settings -- this
## view never touches Settings itself, same as every other UI panel in this codebase; the shell
## reads/writes it around open()/simplify_confirmed). Anchored at `at`, clamped to the screen; the
## sentinel default centers it.
func open(tree: SvgTree, scope: PackedInt32Array, px_per_cell: int,
		start_tolerance: float = SvgSimplify.DEFAULT_TOLERANCE_TEXELS,
		at: Vector2 = Vector2(-1, -1)) -> void:
	_outcome = PENDING
	_tree = tree
	_scope = scope
	_px_per_cell = px_per_cell
	if scope.is_empty():
		_scope_label.text = "Whole document: %d node(s)" % (tree.size() if tree != null else 0)
	else:
		_scope_label.text = "Selection: %d node(s)" % scope.size()
	_slider.set_value_no_signal(clampf(start_tolerance, _slider.min_value, _slider.max_value))
	_on_slider_changed(_slider.value, false)
	_result_label.text = ""
	_schedule_preview()
	_popup_sized(at)


## The dialog's current control state as an Options instance, for the shell to read after
## `simplify_confirmed` (also handed directly as the signal argument -- this exists so a caller that
## re-opens the same dialog instance can also just peek without waiting for a signal).
func options() -> SvgSimplify.Options:
	var opts := SvgSimplify.Options.new()
	opts.structure = _structure_check.button_pressed
	opts.degenerate = _degenerate_check.button_pressed
	opts.reduce_anchors = _reduce_check.button_pressed
	opts.drop_hidden = _hidden_check.button_pressed
	opts.tolerance_texels = _slider.value
	return opts


func _on_slider_changed(v: float, reschedule: bool = true) -> void:
	_slider_value_label.text = "%.2f texels" % v
	if reschedule:
		_schedule_preview()


func _schedule_preview() -> void:
	_preview_generation += 1
	var gen := _preview_generation
	var tree := get_tree()
	if tree == null:
		_refresh_preview()  # no live SceneTree (e.g. a unit test) -- just run it synchronously
		return
	tree.create_timer(PREVIEW_DEBOUNCE_SEC).timeout.connect(func() -> void:
		if gen == _preview_generation:
			_refresh_preview())


func _refresh_preview() -> void:
	if _tree == null:
		return
	var report := SvgSimplify.preview(_tree, _scope, _px_per_cell, options())
	if not bool(report.get("changed", false)):
		_result_label.text = "Nothing to simplify at this tolerance."
		return
	_result_label.text = "%d nodes, %d subpaths, %d anchors  ->  %d, %d, %d" % [
		int(report["nodes"]), int(report["subpaths"]), int(report["anchors"]),
		int(report["nodes_after"]), int(report["subpaths_after"]), int(report["anchors_after"])]
	for w in (report.get("warnings", []) as Array):
		_result_label.text += "\n" + String(w)


func _popup_sized(at: Vector2) -> void:
	var content_h := int(_box.get_combined_minimum_size().y) + 16
	var want := Vector2i(340, maxi(content_h, 260))
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))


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
