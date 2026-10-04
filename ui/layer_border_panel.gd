class_name LayerBorderPanel
extends PanelContainer
## Floating overlay for a layer's Layer Border settings (see .claude/docs/LAYER_BORDERS.md "The settings
## panel"), opened from a layer row's or a border row's menu, or by clicking a border row's width number.
## Anchors TOP-LEFT and joins the mutually-exclusive top-left overlays (editor_shell
## `_close_top_left_overlays`), ShapeSimplifyPanel's family: a pure `LayerBorder.plan` of the DRAFT this
## panel describes drives a live ghost on the canvas, and Apply commits that same plan.
##
## The panel holds no document: the shell seeds it (`open`), reads the draft back (`recipe`), feeds it the
## report, and owns the colour popup (`ring_color_pressed` / `set_ring_color`). Every control edits the
## draft and, after a short debounce, emits `changed`; Apply, Cancel, the Preview button (shown only while
## the preview is manual -- see `LayerBorderSession`) and "Include all" are their own signals.
##
## Built entirely in _init() (no .tscn), like its siblings.

signal changed  ## debounced: some control moved -- the shell re-plans, or marks the preview stale
signal preview_requested  ## the Preview button
signal ring_color_pressed(ring: int, at: Vector2)  ## the shell opens its colour popup near `at`
signal clear_exclusions_requested
signal apply_requested
signal cancel_requested
signal close_requested
signal copy_style_requested  ## the Copy style button: the shell copies the DRAFT into its style clipboard
signal paste_style_requested  ## the Paste style button: the shell loads its clipboard into the draft (`load_recipe`)
signal remove_requested  ## the Remove button: the shell deletes the layer's border

## What the main button does, named by what the shell works out the draft would do to the layer's border.
enum ApplyMode {
	ADD,  ## the layer has no border yet
	UPDATE,  ## the draft is the layer's recipe already: regenerate the border from the current art
	RECOLOR,  ## only ring colours changed: repaint, keeping any hand edits
	APPLY,  ## geometry settings changed: regenerate with them
}

const DEBOUNCE_SEC := 0.15
const CONTENT_W := 262.0
const BODY_H_FALLBACK := 380.0
## What the panel is taller than its scrolling body: header, scope line, report, style row, footer and the
## separators between.
const CHROME_H := 214.0

var _vb: VBoxContainer
var _body: ScrollContainer
var _body_vb := VBoxContainer.new()
var _layer_label := Label.new()
var _scope := Label.new()
var _rings_box := VBoxContainer.new()
var _add_ring_btn: Button
var _join_group := ButtonGroup.new()
var _join_buttons: Dictionary[int, Button] = {}
var _gap_option := OptionButton.new()
var _gap_spin := SpinBox.new()
var _merge_spin := SpinBox.new()
var _min_spin := SpinBox.new()
var _smooth_slider := HSlider.new()
var _smooth_value := Label.new()
var _sublayers_box := CheckBox.new()
var _strokes_box := CheckBox.new()
var _lines_box := CheckBox.new()
var _excluded_row := HBoxContainer.new()
var _excluded_label := Label.new()
var _clear_btn: Button
var _report := Label.new()
var _preview_btn: Button
var _copy_btn: Button
var _paste_btn: Button
var _remove_btn: Button
var _reset_btn: Button
var _cancel_btn: Button
var _apply_btn: Button
var _close_btn: Button

## The draft's rings, edited in place by the ring rows (index-parallel with `_swatches`).
var _rings: Array[LayerBorderRecipe.Ring] = []
var _swatches: Array[Button] = []
var _join: int = LayerBorderRecipe.DEFAULT_JOIN
var _gap_fill: int = LayerBorderRecipe.GapFill.AUTO
var _generation := 0
var _margin := 8.0
var _refit_queued := false


func _init() -> void:
	add_theme_stylebox_override(&"panel", ThemeProvider.make_floating_panel_style())
	_vb = VBoxContainer.new()
	_vb.add_theme_constant_override(&"separation", 6)
	add_child(_vb)
	_build_header()
	_build_scope()
	_vb.add_child(HSeparator.new())
	_build_body()
	_vb.add_child(HSeparator.new())
	_build_report()
	_build_footer()


# --- Building --------------------------------------------------------------------------------------

func _build_header() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var title := Label.new()
	title.text = "Layer Border"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	row.add_child(title)
	_layer_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_layer_label.add_theme_font_size_override(&"font_size", 11)
	_layer_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layer_label.clip_text = true
	row.add_child(_layer_label)
	_close_btn = Button.new()
	_close_btn.text = "X"
	_close_btn.flat = true
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.tooltip_text = "Close"
	_close_btn.pressed.connect(func() -> void: close_requested.emit())
	row.add_child(_close_btn)
	_vb.add_child(row)


## One dim line under the title: what this border wraps ("Wraps 14 shapes · robe, borded"), set by the shell
## from `LayerBorderText.scope_line`. Hidden while there is nothing to say (an empty layer's guidance goes in
## the report line, where a refusal would).
func _build_scope() -> void:
	_scope.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_scope.add_theme_font_size_override(&"font_size", 11)
	_scope.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_scope.custom_minimum_size.x = CONTENT_W
	_scope.visible = false
	_vb.add_child(_scope)


func _build_body() -> void:
	_body = ScrollContainer.new()
	_body.custom_minimum_size = Vector2(CONTENT_W, BODY_H_FALLBACK)
	_body.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body_vb.add_theme_constant_override(&"separation", 8)
	_body_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(_body_vb)
	_build_rings_section()
	_build_corner_row()
	_build_gap_row()
	_build_merge_row()
	_build_min_row()
	_build_smooth_row()
	_build_sources_row()
	_build_excluded_row()
	_vb.add_child(_body)


func _build_rings_section() -> void:
	_body_vb.add_child(_dim_label("Rings -- each wraps the one before it"))
	_rings_box.add_theme_constant_override(&"separation", 4)
	_body_vb.add_child(_rings_box)
	_add_ring_btn = _small_button("Add ring", "Wrap another ring, with its own width and colour, round the last one")
	_add_ring_btn.pressed.connect(_on_add_ring)
	_body_vb.add_child(_add_ring_btn)


func _build_corner_row() -> void:
	_body_vb.add_child(_dim_label("Corners"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 4)
	var tips: Dictionary[int, String] = {
		FaceData.StrokeJoin.ROUND: "Round -- the rim turns every corner of the art on an arc",
		FaceData.StrokeJoin.MITER: "Miter -- sharp corners (a very sharp one is squared off)",
		FaceData.StrokeJoin.BEVEL: "Bevel -- corners cut flat",
	}
	var names: Dictionary[int, String] = {
		FaceData.StrokeJoin.ROUND: "Round", FaceData.StrokeJoin.MITER: "Miter", FaceData.StrokeJoin.BEVEL: "Bevel"}
	for join: int in [FaceData.StrokeJoin.ROUND, FaceData.StrokeJoin.MITER, FaceData.StrokeJoin.BEVEL]:
		var b := _small_button(names[join], tips[join])
		b.toggle_mode = true
		b.button_group = _join_group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_stylebox_override(&"pressed", ThemeProvider.make_tool_active_style())
		b.add_theme_stylebox_override(&"hover_pressed", ThemeProvider.make_tool_active_style())
		b.pressed.connect(func() -> void:
			_join = join
			_schedule())
		_join_buttons[join] = b
		row.add_child(b)
	_body_vb.add_child(row)


func _build_gap_row() -> void:
	_body_vb.add_child(_dim_label("Gaps -- an enclosed gap in the silhouette"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	_gap_option.add_item("Auto", LayerBorderRecipe.GapFill.AUTO)
	_gap_option.add_item("Keep all", LayerBorderRecipe.GapFill.KEEP)
	_gap_option.add_item("Fill all", LayerBorderRecipe.GapFill.FILL_ALL)
	_gap_option.add_item("Up to", LayerBorderRecipe.GapFill.UP_TO)
	_gap_option.focus_mode = Control.FOCUS_NONE
	_gap_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gap_option.tooltip_text = "Auto fills a gap narrower than the ring's own width. Keep all fills none, Fill all makes a " \
		+ "solid silhouette, Up to fills the gaps narrower than the size you give."
	_gap_option.item_selected.connect(func(index: int) -> void:
		_gap_fill = _gap_option.get_item_id(index)
		_gap_spin.visible = _gap_fill == LayerBorderRecipe.GapFill.UP_TO
		_schedule())
	row.add_child(_gap_option)
	_setup_spin(_gap_spin, LayerBorderRecipe.MIN_WIDTH_PX, LayerBorderRecipe.MAX_GAP_FILL_PX,
		LayerBorderRecipe.WIDTH_STEP_PX, "px", "Gaps narrower than this are filled in")
	_gap_spin.value_changed.connect(func(_v: float) -> void: _schedule())
	_gap_spin.visible = false
	row.add_child(_gap_spin)
	_body_vb.add_child(row)


func _build_merge_row() -> void:
	_body_vb.add_child(_spin_row("Merge", _merge_spin, 0.0, LayerBorderRecipe.MAX_MERGE_PX, 0.5, "px",
		"Pieces of art closer than this fuse into one outline, and notches narrower than it fill in. 0 = off. "
		+ "Slower on big layers."))


func _build_min_row() -> void:
	_body_vb.add_child(_spin_row("Min piece", _min_spin, 0.0, LayerBorderRecipe.MAX_MIN_PIECE_PX2, 1.0, "px²",
		"A separate piece of art smaller than this gets no rim (after any merge). 0 = off."))


func _build_smooth_row() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var tag := _dim_label("Smooth")
	tag.custom_minimum_size.x = 56.0
	row.add_child(tag)
	_smooth_slider.min_value = 0.0
	_smooth_slider.max_value = 100.0
	_smooth_slider.step = 1.0
	_smooth_slider.value = LayerBorderRecipe.DEFAULT_SMOOTHNESS * 100.0
	_smooth_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_smooth_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_smooth_slider.tooltip_text = "How closely the outline's curves trace the art: low = as exact as the fitter gets (more " \
		+ "anchors), high = smoother (fewer)."
	_smooth_slider.value_changed.connect(func(_v: float) -> void:
		_smooth_value.text = _smooth_text()
		_schedule())
	row.add_child(_smooth_slider)
	_smooth_value.add_theme_font_size_override(&"font_size", 11)
	_smooth_value.custom_minimum_size.x = 40.0
	_smooth_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_smooth_value.text = _smooth_text()
	row.add_child(_smooth_value)
	_body_vb.add_child(row)


func _build_sources_row() -> void:
	_body_vb.add_child(_dim_label("Wrap"))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override(&"h_separation", 8)
	_add_source_box(flow, _sublayers_box, "Sub-layers", "Wrap the art of the layer's visible sub-layers too")
	_add_source_box(flow, _strokes_box, "Strokes", "Wrap the painted strokes of shapes, not just their fill")
	_add_source_box(flow, _lines_box, "Lines", "Wrap the layer's Lines")
	_body_vb.add_child(flow)


func _add_source_box(parent: Container, box: CheckBox, text: String, tip: String) -> void:
	box.text = text
	box.tooltip_text = tip
	box.focus_mode = Control.FOCUS_NONE
	box.button_pressed = true
	box.add_theme_font_size_override(&"font_size", 11)
	box.toggled.connect(func(_on: bool) -> void: _schedule())
	parent.add_child(box)


func _build_excluded_row() -> void:
	_excluded_row.add_theme_constant_override(&"separation", 6)
	_excluded_label.add_theme_font_size_override(&"font_size", 11)
	_excluded_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_excluded_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_excluded_row.add_child(_excluded_label)
	_clear_btn = _small_button("Include all", "Stop excluding shapes from this border")
	_clear_btn.pressed.connect(func() -> void: clear_exclusions_requested.emit())
	_excluded_row.add_child(_clear_btn)
	_excluded_row.visible = false
	_body_vb.add_child(_excluded_row)


func _build_report() -> void:
	_report.add_theme_font_size_override(&"font_size", 11)
	_report.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_report.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_report.custom_minimum_size.x = CONTENT_W
	_vb.add_child(_report)
	_preview_btn = _small_button("Preview", "Plan this border and show it on the canvas")
	_preview_btn.visible = false
	_preview_btn.pressed.connect(func() -> void: preview_requested.emit())
	_vb.add_child(_preview_btn)


func _build_footer() -> void:
	var styles := HBoxContainer.new()
	styles.add_theme_constant_override(&"separation", 6)
	_copy_btn = _small_button("Copy style", "Copy these settings, to paste onto another layer's border")
	_copy_btn.pressed.connect(func() -> void: copy_style_requested.emit())
	styles.add_child(_copy_btn)
	_paste_btn = _small_button("Paste style", "Load the copied settings into this panel -- previewed live, applied with the main button")
	_paste_btn.pressed.connect(func() -> void: paste_style_requested.emit())
	styles.add_child(_paste_btn)
	_remove_btn = _small_button("Remove", "Delete this layer's border shapes (the settings stay for next time)")
	_remove_btn.pressed.connect(func() -> void: remove_requested.emit())
	styles.add_child(_remove_btn)
	_vb.add_child(styles)
	set_style_state(false, false)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	_reset_btn = _small_button("Reset", "Back to the plain 5px dark round rim")
	_reset_btn.pressed.connect(_on_reset)
	row.add_child(_reset_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_cancel_btn = _small_button("Cancel", "Discard the preview and close")
	_cancel_btn.pressed.connect(func() -> void: cancel_requested.emit())
	row.add_child(_cancel_btn)
	_apply_btn = _small_button("Apply", "")
	_apply_btn.pressed.connect(func() -> void: apply_requested.emit())
	row.add_child(_apply_btn)
	_vb.add_child(row)
	set_apply_mode(ApplyMode.APPLY)


# --- Small builders (each panel owns its copies, the Simplify/Fit panels' own idiom) -------------------

func _dim_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	l.add_theme_font_size_override(&"font_size", 11)
	return l


func _small_button(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.add_theme_font_size_override(&"font_size", 11)
	return b


## A SpinBox whose typed text counts at once (a click-away or Enter then commits what was typed). The
## caller connects `value_changed` -- a ring's width updates its ring BEFORE the debounce is armed.
func _setup_spin(spin: SpinBox, lo: float, hi: float, step: float, suffix: String, tip: String) -> void:
	spin.min_value = lo
	spin.max_value = hi
	spin.step = step
	spin.suffix = suffix
	spin.tooltip_text = tip
	spin.update_on_text_changed = true
	spin.custom_minimum_size = Vector2(92.0, 0.0)


func _spin_row(label: String, spin: SpinBox, lo: float, hi: float, step: float, suffix: String, tip: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var tag := _dim_label(label)
	tag.custom_minimum_size.x = 56.0
	tag.tooltip_text = tip
	row.add_child(tag)
	_setup_spin(spin, lo, hi, step, suffix, tip)
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.value_changed.connect(func(_v: float) -> void: _schedule())
	row.add_child(spin)
	return row


func _paint_swatch(swatch: Button, c: Color) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = c
	style.corner_radius_top_left = 3
	style.corner_radius_top_right = 3
	style.corner_radius_bottom_left = 3
	style.corner_radius_bottom_right = 3
	for state: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
		swatch.add_theme_stylebox_override(state, style)


func _smooth_text() -> String:
	return "%d%%" % int(round(_smooth_slider.value))


# --- Rings ------------------------------------------------------------------------------------------

func _rebuild_rings() -> void:
	for child in _rings_box.get_children():
		_rings_box.remove_child(child)
		child.queue_free()
	_swatches.clear()
	for i in _rings.size():
		_rings_box.add_child(_ring_row(i))
	_add_ring_btn.disabled = _rings.size() >= LayerBorderRecipe.MAX_RINGS


func _ring_row(i: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var tag := _dim_label("%d" % (i + 1))
	tag.custom_minimum_size.x = 14.0
	row.add_child(tag)
	var swatch := Button.new()
	swatch.custom_minimum_size = Vector2(40.0, 22.0)
	swatch.focus_mode = Control.FOCUS_NONE
	swatch.tooltip_text = "Ring colour"
	_paint_swatch(swatch, _rings[i].color)
	swatch.pressed.connect(func() -> void: ring_color_pressed.emit(i, swatch.get_global_rect().position))
	_swatches.append(swatch)
	row.add_child(swatch)
	var spin := SpinBox.new()
	_setup_spin(spin, LayerBorderRecipe.MIN_WIDTH_PX, LayerBorderRecipe.MAX_WIDTH_PX, LayerBorderRecipe.WIDTH_STEP_PX,
		"px", "Width of this ring, in export pixels")
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.set_value_no_signal(_rings[i].width_px)
	spin.value_changed.connect(func(v: float) -> void:
		_rings[i].width_px = v
		_schedule())
	row.add_child(spin)
	if i > 0:  # the ring next to the art is always there
		var remove := _small_button("×", "Remove this ring")
		remove.pressed.connect(func() -> void: _on_remove_ring(i))
		row.add_child(remove)
	return row


func _on_add_ring() -> void:
	if _rings.size() >= LayerBorderRecipe.MAX_RINGS:
		return
	_rings.append(LayerBorderRecipe.Ring.new(2.0, Color.WHITE))
	_rebuild_rings()
	anchor_top_left(_margin)
	_schedule()


func _on_remove_ring(i: int) -> void:
	if i <= 0 or i >= _rings.size():
		return
	_rings.remove_at(i)
	_rebuild_rings()
	anchor_top_left(_margin)
	_schedule()


# --- Debounce ---------------------------------------------------------------------------------------

## Generation-guarded debounce -- ShapeSimplifyPanel._schedule_update's identical idiom, including the
## synchronous fallback for a tree-less unit test.
func _schedule() -> void:
	_generation += 1
	var gen := _generation
	# is_inside_tree() first: get_tree() on a detached node does not merely return null, it pushes an
	# engine error onto stderr -- which the project's headless parse check reads for real failures.
	var tree := get_tree() if is_inside_tree() else null
	if tree == null:
		changed.emit()
		return
	tree.create_timer(DEBOUNCE_SEC).timeout.connect(func() -> void:
		if gen == _generation:
			changed.emit())


# --- Public API -------------------------------------------------------------------------------------

## Seeds every control from `recipe` WITHOUT emitting `changed` -- the shell plans right after opening, so
## an emit would only queue a duplicate plan; bumping `_generation` also voids a debounce still pending from
## an earlier session. `adds`: the layer has no border yet, so Apply adds one. `excluded`: how many shapes
## of the layer are excluded from the border. `can_paste`: the shell's style clipboard holds a recipe.
func open(layer_name: String, p_recipe: LayerBorderRecipe, adds: bool, excluded: int, can_paste: bool = false) -> void:
	_layer_label.text = layer_name
	_seed(p_recipe)
	set_excluded_count(excluded)
	set_apply_mode(ApplyMode.ADD if adds else ApplyMode.UPDATE)
	set_style_state(not adds, can_paste)
	set_scope("")
	set_report("")
	set_preview_manual(false)
	anchor_top_left(_margin)


func _seed(p_recipe: LayerBorderRecipe) -> void:
	_generation += 1
	var r := p_recipe.duplicate()
	_rings = r.rings
	_join = r.join
	for join: int in _join_buttons:
		_join_buttons[join].set_pressed_no_signal(join == _join)
	_gap_fill = r.gap_fill
	_gap_option.select(_gap_option.get_item_index(_gap_fill))
	_gap_spin.set_value_no_signal(r.gap_fill_px)
	_gap_spin.visible = _gap_fill == LayerBorderRecipe.GapFill.UP_TO
	_merge_spin.set_value_no_signal(r.merge_px)
	_min_spin.set_value_no_signal(r.min_piece_px2)
	_smooth_slider.set_value_no_signal(r.smoothness * 100.0)
	_smooth_value.text = _smooth_text()
	_sublayers_box.set_pressed_no_signal(r.include_sublayers)
	_strokes_box.set_pressed_no_signal(r.include_strokes)
	_lines_box.set_pressed_no_signal(r.include_lines)
	_rebuild_rings()


## The draft the controls describe.
func recipe() -> LayerBorderRecipe:
	var r := LayerBorderRecipe.new()
	r.rings.clear()
	for ring in _rings:
		r.rings.append(ring.duplicate())
	r.join = _join
	r.gap_fill = _gap_fill
	r.gap_fill_px = _gap_spin.value
	r.merge_px = _merge_spin.value
	r.min_piece_px2 = _min_spin.value
	r.smoothness = _smooth_slider.value / 100.0
	r.include_sublayers = _sublayers_box.button_pressed
	r.include_strokes = _strokes_box.button_pressed
	r.include_lines = _lines_box.button_pressed
	return r


## The shell's colour popup picked `c` for ring `ring` (a live preview tick or the commit): repaints the
## swatch and counts as an edit.
func set_ring_color(ring: int, c: Color) -> void:
	if ring < 0 or ring >= _rings.size():
		return
	_rings[ring].color = c
	_paint_swatch(_swatches[ring], c)
	_schedule()


## `text` under the controls (the plan's one-line report, or a refusal in warning colour).
func set_report(text: String, warn: bool = false) -> void:
	_report.text = text
	_report.add_theme_color_override(&"font_color", ThemeProvider.COLOR_WARNING if warn else ThemeProvider.COLOR_TEXT)
	_report.visible = not text.is_empty()
	_queue_refit()


## A panel only GROWS by itself when a label gains a line; it never shrinks back. The report and the scope line
## change length with every retarget (an empty layer's guidance is five lines, a plan's report two), so the
## panel re-fits once, after the layout has settled, instead of keeping the tallest size it ever had.
func _queue_refit() -> void:
	if _refit_queued or not is_inside_tree():
		return
	_refit_queued = true
	call_deferred("_refit")


func _refit() -> void:
	_refit_queued = false
	if is_inside_tree() and visible:
		anchor_top_left(_margin)


## Shows the Preview button: the preview is manual (a big layer, or the last plan was slow), so a change
## does not plan on its own.
func set_preview_manual(on: bool) -> void:
	_preview_btn.visible = on


## The main button's label and tooltip for what `mode` (an `ApplyMode`) will do, and whether it can be pressed
## at all (`enabled` false: the draft has nothing to wrap, or the layer takes no border).
func set_apply_mode(mode: int, enabled: bool = true) -> void:
	match mode:
		ApplyMode.ADD:
			_apply_btn.text = "Add Border"
			_apply_btn.tooltip_text = "Generate the border with these settings"
		ApplyMode.UPDATE:
			_apply_btn.text = "Update Border"
			_apply_btn.tooltip_text = "Regenerate the border from the layer's current art (discards hand edits to it)"
		ApplyMode.RECOLOR:
			_apply_btn.text = "Recolor"
			_apply_btn.tooltip_text = "Only colours changed: repaint the border, keeping any hand edits to it"
		_:
			_apply_btn.text = "Apply"
			_apply_btn.tooltip_text = "Regenerate the border with these settings (discards hand edits to it)"
	_apply_btn.disabled = not enabled


## `bordered`: the layer has a border, so Remove is offered. `can_paste`: the shell's style clipboard holds a
## recipe, so Paste style does something.
func set_style_state(bordered: bool, can_paste: bool) -> void:
	_remove_btn.visible = bordered
	_paste_btn.disabled = not can_paste


## The dim line under the title -- what the border wraps; "" hides it.
func set_scope(text: String) -> void:
	_scope.text = text
	_scope.visible = not text.is_empty()
	_queue_refit()


## Replaces every control with `r` -- Paste style, and Reset (the default recipe) -- as an edit: the panel
## re-fits to the new ring count and `changed` fires after the debounce, so the shell previews it.
func load_recipe(r: LayerBorderRecipe) -> void:
	_seed(r)
	anchor_top_left(_margin)
	_schedule()


func set_excluded_count(n: int) -> void:
	_excluded_row.visible = n > 0
	_excluded_label.text = "%d shape%s excluded" % [n, "" if n == 1 else "s"]


func _on_reset() -> void:
	load_recipe(LayerBorderRecipe.new())


## The body gets its natural content height, capped to what the parent can show -- GridFilterPanel's rule
## (a vertically scrolling ScrollContainer has no minimum height of its own).
func _apply_body_height(margin: float) -> void:
	var natural := _body_vb.get_combined_minimum_size().y
	var cap := BODY_H_FALLBACK
	var host := get_parent() as Control
	if host != null and host.size.y > 0.0:
		cap = maxf(160.0, host.size.y - 2.0 * margin - CHROME_H)
	_body.custom_minimum_size = Vector2(CONTENT_W, minf(natural, cap))


## Anchors to the parent's TOP-left corner -- ShapeSimplifyPanel.anchor_top_left's exact sizing math (size
## from `_vb`'s combined minimum size plus the panel stylebox's OWN get_minimum_size(), never
## get_combined_minimum_size() on self), with GridFilterPanel's body-height cap on top since this panel
## scrolls. Re-called whenever a ring is added or removed.
func anchor_top_left(margin: float = 8.0) -> void:
	_margin = margin
	_apply_body_height(margin)
	var panel_margin := get_theme_stylebox(&"panel").get_minimum_size()
	var target_size := _vb.get_combined_minimum_size() + panel_margin
	var host := get_parent() as Control
	if host != null and host.size.y > 0.0:
		target_size.y = minf(target_size.y, host.size.y - 2.0 * margin)
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 0.0
	anchor_bottom = 0.0
	offset_left = margin
	offset_right = margin + target_size.x
	offset_top = margin
	offset_bottom = margin + target_size.y


# --- Test seams -------------------------------------------------------------------------------------

func ring_count() -> int:
	return _rings.size()


func ring_swatch(i: int) -> Button:
	return _swatches[i]


## Ring `i`'s width SpinBox (the second child of its row).
func ring_spin(i: int) -> SpinBox:
	return (_rings_box.get_child(i) as HBoxContainer).get_child(2) as SpinBox


## Ring `i`'s remove button, null on ring 0.
func ring_remove_button(i: int) -> Button:
	var row := _rings_box.get_child(i) as HBoxContainer
	return row.get_child(3) as Button if row.get_child_count() > 3 else null


func add_ring_button() -> Button:
	return _add_ring_btn


func join_button(join: int) -> Button:
	return _join_buttons[join]


func gap_option() -> OptionButton:
	return _gap_option


func gap_spin() -> SpinBox:
	return _gap_spin


func merge_spin() -> SpinBox:
	return _merge_spin


func min_spin() -> SpinBox:
	return _min_spin


func smooth_slider() -> HSlider:
	return _smooth_slider


func sublayers_box() -> CheckBox:
	return _sublayers_box


func strokes_box() -> CheckBox:
	return _strokes_box


func lines_box() -> CheckBox:
	return _lines_box


func apply_button() -> Button:
	return _apply_btn


func cancel_button() -> Button:
	return _cancel_btn


func reset_button() -> Button:
	return _reset_btn


func preview_button() -> Button:
	return _preview_btn


func clear_button() -> Button:
	return _clear_btn


func close_button() -> Button:
	return _close_btn


func report_text() -> String:
	return _report.text


func excluded_text() -> String:
	return _excluded_label.text if _excluded_row.visible else ""


func copy_button() -> Button:
	return _copy_btn


func paste_button() -> Button:
	return _paste_btn


func remove_button() -> Button:
	return _remove_btn


func scope_text() -> String:
	return _scope.text if _scope.visible else ""
