class_name LayerOutlinePanel
extends ContextPage
## The Layer face of the Outline page of the bottom ContextDock (see .claude/docs/OUTLINE.md and LAYER_OUTLINES.md "The
## settings panel"): a layer's Layer Outline settings -- or, with its Wrap switch on Selection, the current selection as one
## silhouette. Opened by the toolbar's Outline toggle (Layer scope), key 0, a layer row's badge or menu, or an outline row's
## width number; its title and Shape | Layer switch are the Shape face's (`ShapeOutlinePanel`). One of the user-held pages of the
## dock (CONTEXT_DOCK.md), the dense one: its sections run left to right (Rings | Corners and gaps | Merge, min piece, smoothness |
## Wrap, exclusions, style), the plan's report is the readout, and Reset / Cancel / the main button sit in
## the Actions column. A pure `LayerOutline.plan` of the DRAFT this page describes drives a live ghost on the
## canvas, and Apply commits that same plan. editor_shell closes the other op pages before opening it
## (`_close_op_pages`).
##
## The panel holds no document: the shell seeds it (`open`), reads the draft back (`recipe`), feeds it the
## report, and owns the colour popup (`ring_color_pressed` / `set_ring_color`). Every control edits the
## draft and, after a short debounce, emits `changed`; Apply, Cancel, the Preview button (shown only while
## the preview is manual -- see `OutlineSession`) and "Include all" are their own signals.
##
## Built entirely in _init() (no .tscn), like its siblings.

signal changed  ## debounced: some control moved -- the shell re-plans, or marks the preview stale
signal preview_requested  ## the Preview button
signal ring_color_pressed(ring: int, at: Vector2)  ## the shell opens its colour popup near `at`
signal clear_exclusions_requested
signal copy_style_requested  ## the Copy style button: the shell copies the DRAFT into its style clipboard
signal paste_style_requested  ## the Paste style button: the shell loads its clipboard into the draft (`load_recipe`)
signal remove_requested  ## the Remove button: the shell deletes the layer's outline
signal export_requested  ## the Export as Shape button: the shell turns the outline into ordinary shapes of the layer
signal scope_picked(scope: int)  ## the title bar's Shape | Layer switch (`OutlineScopeSwitch.Scope`): the shell shows the other face
signal wrap_picked(wrap: int)  ## the Wrap switch (`Wrap`): the whole layer, or the selection as one silhouette

## What the main button does, named by what the shell works out the draft would do to the layer's outline.
enum ApplyMode {
	ADD,  ## the layer has no outline yet
	UPDATE,  ## the draft is the layer's recipe already: regenerate the outline from the current art
	RECOLOR,  ## only ring colours changed: repaint, keeping any hand edits
	APPLY,  ## geometry settings changed: regenerate with them
	CREATE,  ## a SELECTION's outline (`open_selection`): mint it once, nothing remembered and nothing replaced
}

## What the page wraps: the active layer's whole family (the Layer Outline), or the CURRENT SELECTION as ONE silhouette
## (`OutlineSilhouette`, a one-shot outline that is not remembered on any layer -- `open_selection`).
enum Wrap { LAYER, SELECTION }

const DEBOUNCE_SEC := 0.15
const SPIN_W := 84.0
const TAG_W := 52.0  ## the dim tag left of a spin / slider ("Min piece" is the longest)
const READOUT_W_NARROW := 160.0  ## the dense page gives readout width back to its controls

var _rings_box := VBoxContainer.new()
var _add_ring_btn: Button
var _join_group := ButtonGroup.new()
var _join_buttons: Dictionary[int, Button] = {}
var _gap_option := OptionButton.new()
var _gap_spin := SpinBox.new()
var _cracks_option := OptionButton.new()
var _cracks_spin := SpinBox.new()
var _band_box := CheckBox.new()
var _merge_spin := SpinBox.new()
var _min_spin := SpinBox.new()
var _smooth_slider := HSlider.new()
var _smooth_value := Label.new()
var _sublayers_box := CheckBox.new()
var _outlines_box := CheckBox.new()
var _lines_box := CheckBox.new()
var _excluded_row := HBoxContainer.new()
var _excluded_label := Label.new()
var _clear_btn: Button
var _report: Label
var _preview_btn: Button
var _copy_btn: Button
var _paste_btn: Button
var _remove_btn: Button
var _reset_btn: Button
var _export_btn: Button

## The draft's rings, edited in place by the ring rows (index-parallel with `_swatches`).
var _rings: Array[OutlineRecipe.Ring] = []
var _swatches: Array[Button] = []
var _join: int = OutlineRecipe.DEFAULT_JOIN
var _gap_fill: int = OutlineRecipe.GapFill.AUTO
var _cracks: int = OutlineRecipe.Cracks.OFF
var _generation := 0
var _layer_name := ""
var _selection_mode := false  ## `open_selection`: the page outlines a frozen selection, not a layer
var _switch: OutlineScopeSwitch
var _wrap: int = Wrap.LAYER
var _wrap_buttons: Dictionary[int, Button] = {}
var _scope_text := ""


func _init() -> void:
	super()
	set_title("Outline")
	set_body_height(TALL_BODY_H)
	set_readout_width(READOUT_W_NARROW)
	_switch = OutlineScopeSwitch.new(OutlineScopeSwitch.Scope.LAYER)
	_switch.scope_picked.connect(func(scope: int) -> void: scope_picked.emit(scope))
	add_title_control(_switch)
	_build_rings_section()
	_build_shape_section()
	_build_wrap_section()
	_build_report()
	_build_actions()


# --- Building --------------------------------------------------------------------------------------

func _build_rings_section() -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 4)
	_rings_box.add_theme_constant_override(&"separation", 4)
	col.add_child(_rings_box)
	_add_ring_btn = _small_button("Add ring", "Wrap another ring, with its own width and colour, round the last one (each ring wraps the one before it)")
	_add_ring_btn.pressed.connect(_on_add_ring)
	col.add_child(_add_ring_btn)
	add_section("Rings", col)


## Corners (the join), Gaps (what happens to an enclosed gap in the silhouette), Cracks (the thin V where two shapes
## meet), Smooth (how closely the outline's curves trace the art) and the style clipboard -- everything about the rim's
## own shape. Corners and the clipboard carry no header label: the column has no height to spare for them.
func _build_shape_section() -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 4)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 4)
	var tips: Dictionary[int, String] = {
		FaceData.OutlineJoin.ROUND: "Round -- the rim turns every corner of the art on an arc",
		FaceData.OutlineJoin.MITER: "Miter -- sharp corners (a very sharp one is squared off)",
		FaceData.OutlineJoin.BEVEL: "Bevel -- corners cut flat",
	}
	var names: Dictionary[int, String] = {
		FaceData.OutlineJoin.ROUND: "Round", FaceData.OutlineJoin.MITER: "Miter", FaceData.OutlineJoin.BEVEL: "Bevel"}
	for join: int in [FaceData.OutlineJoin.ROUND, FaceData.OutlineJoin.MITER, FaceData.OutlineJoin.BEVEL]:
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
	col.add_child(row)

	var gaps_label := _dim_label("Gaps")
	gaps_label.tooltip_text = "An enclosed gap in the silhouette"
	gaps_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var gaps_head := HBoxContainer.new()
	gaps_head.add_child(gaps_label)
	_band_box.text = "Band"
	_band_box.tooltip_text = "Mint each ring as a band around what it wraps instead of a solid silhouette behind it, so " 		+ "translucent art does not show the outline colour through it. The band's inner edge sits a pixel under the art."
	_band_box.focus_mode = Control.FOCUS_NONE
	_band_box.add_theme_font_size_override(&"font_size", 11)
	_band_box.toggled.connect(func(_on: bool) -> void: _schedule())
	gaps_head.add_child(_band_box)
	col.add_child(gaps_head)
	var gap_row := HBoxContainer.new()
	gap_row.add_theme_constant_override(&"separation", 6)
	_gap_option.add_item("Auto", OutlineRecipe.GapFill.AUTO)
	_gap_option.add_item("Keep all", OutlineRecipe.GapFill.KEEP)
	_gap_option.add_item("Fill all", OutlineRecipe.GapFill.FILL_ALL)
	_gap_option.add_item("Up to", OutlineRecipe.GapFill.UP_TO)
	_gap_option.focus_mode = Control.FOCUS_NONE
	_gap_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gap_option.tooltip_text = "Auto fills a gap narrower than the ring's own width. Keep all fills none, Fill all makes a " \
		+ "solid silhouette, Up to fills the gaps narrower than the size you give."
	_gap_option.item_selected.connect(func(index: int) -> void:
		_gap_fill = _gap_option.get_item_id(index)
		_gap_spin.visible = _gap_fill == OutlineRecipe.GapFill.UP_TO
		_schedule())
	gap_row.add_child(_gap_option)
	_setup_spin(_gap_spin, OutlineRecipe.MIN_WIDTH_CELLS, OutlineRecipe.MAX_GAP_FILL_CELLS,
		OutlineRecipe.WIDTH_STEP_CELLS, OutlineRecipe.UNIT_SUFFIX, "Gaps narrower than this are filled in")
	_gap_spin.value_changed.connect(func(_v: float) -> void: _schedule())
	_gap_spin.visible = false
	gap_row.add_child(_gap_spin)
	col.add_child(gap_row)

	var cracks_label := _dim_label("Cracks")
	cracks_label.tooltip_text = "A thin V in the rim where two shapes of the art meet"
	col.add_child(cracks_label)
	var crack_row := HBoxContainer.new()
	crack_row.add_theme_constant_override(&"separation", 6)
	_cracks_option.add_item("Off", OutlineRecipe.Cracks.OFF)
	_cracks_option.add_item("Auto", OutlineRecipe.Cracks.AUTO)
	_cracks_option.add_item("Up to", OutlineRecipe.Cracks.UP_TO)
	_cracks_option.focus_mode = Control.FOCUS_NONE
	_cracks_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cracks_option.tooltip_text = "Where two shapes of the art meet, the rim keeps a thin V of background. Auto bridges every " \
		+ "crack under 3x the ring's width with a straight edge, Up to the ones under the size you give. Off keeps every crease."
	_cracks_option.item_selected.connect(func(index: int) -> void:
		_cracks = _cracks_option.get_item_id(index)
		_cracks_spin.visible = _cracks == OutlineRecipe.Cracks.UP_TO
		_schedule())
	crack_row.add_child(_cracks_option)
	_setup_spin(_cracks_spin, OutlineRecipe.MIN_WIDTH_CELLS, OutlineRecipe.MAX_CRACKS_CELLS,
		OutlineRecipe.WIDTH_STEP_CELLS, OutlineRecipe.UNIT_SUFFIX, "Cracks opening up to this wide are bridged")
	_cracks_spin.value_changed.connect(func(_v: float) -> void: _schedule())
	_cracks_spin.visible = false
	crack_row.add_child(_cracks_spin)
	col.add_child(crack_row)

	col.add_child(_build_smooth_row())

	var styles := HBoxContainer.new()
	styles.add_theme_constant_override(&"separation", 4)
	_copy_btn = _small_button("Copy style", "Copy these settings, to paste onto another layer's outline")
	_copy_btn.pressed.connect(func() -> void: copy_style_requested.emit())
	styles.add_child(_copy_btn)
	_paste_btn = _small_button("Paste style", "Load the copied settings into this page -- previewed live, applied with the main button")
	_paste_btn.pressed.connect(func() -> void: paste_style_requested.emit())
	styles.add_child(_paste_btn)
	col.add_child(styles)
	_paste_btn.disabled = true  # nothing copied yet
	add_section("", col)


func _build_smooth_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var tag := _dim_label("Smooth")
	tag.custom_minimum_size.x = TAG_W - 8.0
	row.add_child(tag)
	_smooth_slider.min_value = 0.0
	_smooth_slider.max_value = 100.0
	_smooth_slider.step = 1.0
	_smooth_slider.value = OutlineRecipe.DEFAULT_SMOOTHNESS * 100.0
	_smooth_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_smooth_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_smooth_slider.custom_minimum_size.x = 60.0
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
	return row


## What the outline wraps: the source toggles, how the art is prepared first (Merge, Min piece) and the
## shapes excluded from it.
func _build_wrap_section() -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 3)
	col.add_child(_build_wrap_switch())  # the switch is the column's header: it says what is wrapped
	_add_source_box(col, _sublayers_box, "Sub-layers", "Wrap the art of the layer's visible sub-layers too")
	_add_source_box(col, _outlines_box, "Outlines", "Wrap the painted outlines of shapes, not just their fill")
	_add_source_box(col, _lines_box, "Lines", "Wrap the layer's Lines")
	col.add_child(_spin_row("Merge", _merge_spin, 0.0, OutlineRecipe.MAX_MERGE_CELLS, 0.1, OutlineRecipe.UNIT_SUFFIX,
		"Pieces of art closer than this fuse into one outline, and notches narrower than it fill in. 0 = off. "
		+ "Slower on big layers."))
	col.add_child(_spin_row("Min piece", _min_spin, 0.0, OutlineRecipe.MAX_MIN_PIECE_CELLS2, 0.5, OutlineRecipe.UNIT_SUFFIX + "²",
		"A separate piece of art smaller than this gets no rim (after any merge). 0 = off."))

	_excluded_row.add_theme_constant_override(&"separation", 6)
	_excluded_label.add_theme_font_size_override(&"font_size", 11)
	_excluded_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_excluded_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_excluded_row.add_child(_excluded_label)
	_clear_btn = _small_button("Include all", "Stop excluding shapes from this outline")
	_clear_btn.pressed.connect(func() -> void: clear_exclusions_requested.emit())
	_excluded_row.add_child(_clear_btn)
	_excluded_row.visible = false
	col.add_child(_excluded_row)
	add_section("", col)


## The `[Layer | Selection (N)]` switch: wrap the layer's whole art, or outline the current selection as one silhouette.
func _build_wrap_switch() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 2)
	var group := ButtonGroup.new()
	for entry: Array in [[Wrap.LAYER, "Layer", "The layer's whole art: its outline, regenerated from the settings here"],
			[Wrap.SELECTION, "Selection", "The selected shapes as ONE silhouette, created once behind them as ordinary shapes"]]:
		var b := _small_button(entry[1], entry[2])
		b.toggle_mode = true
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		var wrap: int = entry[0]
		b.pressed.connect(func() -> void: wrap_picked.emit(wrap))
		_wrap_buttons[wrap] = b
		row.add_child(b)
	set_wrap(Wrap.LAYER)
	return row


func _add_source_box(parent: Container, box: CheckBox, text: String, tip: String) -> void:
	box.text = text
	box.tooltip_text = tip
	box.focus_mode = Control.FOCUS_NONE
	box.button_pressed = true
	box.add_theme_font_size_override(&"font_size", 11)
	box.toggled.connect(func(_on: bool) -> void: _schedule())
	parent.add_child(box)


## The plan's one-line report (or a refusal in warning colour) is the page's readout.
func _build_report() -> void:
	_report = _readout_label()
	_report.visible = false


## Preview (only while the preview is manual), Reset, then Cancel and the main button at the bottom.
func _build_actions() -> void:
	_preview_btn = _small_button("Preview", "Plan this outline and show it on the canvas")
	_preview_btn.visible = false
	_preview_btn.pressed.connect(func() -> void: preview_requested.emit())
	_add_action(_preview_btn)
	_reset_btn = _small_button("Reset", "Back to the plain 0.3-unit dark round rim")
	_reset_btn.pressed.connect(_on_reset)
	_add_action(_reset_btn)
	_export_btn = _small_button("Export as Shape", "Turn the outline into ordinary shapes of this layer: it looks the same, " \
		+ "but the layer keeps no outline and the shapes edit freely. An outline already on the layer is exported as it is " \
		+ "(hand edits stay); a new or changed one is generated first.")
	_export_btn.pressed.connect(func() -> void: export_requested.emit())
	_add_action(_export_btn)
	_remove_btn = _small_button("Remove Outline", "Delete this layer's outline shapes (the settings stay for next time)")
	_remove_btn.disabled = true  # the layer has no outline until `set_style_state` says so
	_remove_btn.pressed.connect(func() -> void: remove_requested.emit())
	_add_action(_remove_btn)
	_add_apply_cancel("Apply", "", "Discard the preview and close")
	set_apply_mode(ApplyMode.APPLY)


# --- Small builders ---------------------------------------------------------------------------------

## A SpinBox whose typed text counts at once (a click-away or Enter then commits what was typed). The
## caller connects `value_changed` -- a ring's width updates its ring BEFORE the debounce is armed.
func _setup_spin(spin: SpinBox, lo: float, hi: float, step: float, suffix: String, tip: String) -> void:
	spin.min_value = lo
	spin.max_value = hi
	spin.step = OutlineRecipe.WIDTH_PRECISION
	spin.custom_arrow_step = step
	spin.suffix = suffix
	spin.tooltip_text = tip
	spin.update_on_text_changed = true
	spin.custom_minimum_size = Vector2(SPIN_W, 0.0)


func _spin_row(label: String, spin: SpinBox, lo: float, hi: float, step: float, suffix: String, tip: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var tag := _dim_label(label)
	tag.custom_minimum_size.x = TAG_W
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
	_add_ring_btn.disabled = _rings.size() >= OutlineRecipe.MAX_RINGS


func _ring_row(i: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var tag := _dim_label("%d" % (i + 1))
	tag.custom_minimum_size.x = 14.0
	row.add_child(tag)
	var swatch := Button.new()
	swatch.custom_minimum_size = Vector2(36.0, 22.0)
	swatch.focus_mode = Control.FOCUS_NONE
	swatch.tooltip_text = "Ring colour"
	_paint_swatch(swatch, _rings[i].color)
	swatch.pressed.connect(func() -> void: ring_color_pressed.emit(i, swatch.get_global_rect().position))
	_swatches.append(swatch)
	row.add_child(swatch)
	var spin := SpinBox.new()
	_setup_spin(spin, OutlineRecipe.MIN_WIDTH_CELLS, OutlineRecipe.MAX_WIDTH_CELLS, OutlineRecipe.WIDTH_STEP_CELLS,
		OutlineRecipe.UNIT_SUFFIX, "Width of this ring, in grid units (cells)")
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.set_value_no_signal(_rings[i].width_cells)
	spin.value_changed.connect(func(v: float) -> void:
		_rings[i].width_cells = v
		_schedule())
	row.add_child(spin)
	if i > 0:  # the ring next to the art is always there
		var remove := _small_button("×", "Remove this ring")
		remove.pressed.connect(func() -> void: _on_remove_ring(i))
		row.add_child(remove)
	return row


func _on_add_ring() -> void:
	if _rings.size() >= OutlineRecipe.MAX_RINGS:
		return
	_rings.append(OutlineRecipe.Ring.new(2.0, Color.WHITE))
	_rebuild_rings()
	_schedule()


func _on_remove_ring(i: int) -> void:
	if i <= 0 or i >= _rings.size():
		return
	_rings.remove_at(i)
	_rebuild_rings()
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
## an earlier session. `adds`: the layer has no outline yet, so Apply adds one. `excluded`: how many shapes
## of the layer are excluded from the outline. `can_paste`: the shell's style clipboard holds a recipe.
func open(layer_name: String, p_recipe: OutlineRecipe, adds: bool, excluded: int, can_paste: bool = false) -> void:
	_selection_mode = false
	set_wrap(Wrap.LAYER)
	_sublayers_box.visible = true
	_export_btn.visible = true
	_remove_btn.visible = true
	_layer_name = layer_name
	_seed(p_recipe)
	set_excluded_count(excluded)
	set_apply_mode(ApplyMode.ADD if adds else ApplyMode.UPDATE)
	set_style_state(not adds, can_paste)
	set_scope("")
	set_report("")
	set_preview_manual(false)


## Opens the page as the outline of a SELECTION (`OutlineSilhouette`, a one-shot silhouette): the Wrap switch reads
## Selection and `context` ("Selection · 2 shapes") is the title bar's dim line; Sub-layers, the exclusion row and
## Remove are hidden (a selection has none of them) and the main button is "Create Outline" -- nothing is remembered on
## any layer and nothing is replaced. Seeds every control from `p_recipe` without emitting `changed`, like `open`.
func open_selection(context: String, p_recipe: OutlineRecipe, can_paste: bool = false) -> void:
	_selection_mode = true
	set_wrap(Wrap.SELECTION)
	_sublayers_box.visible = false
	_export_btn.visible = false  # Create Outline already mints ordinary shapes
	_remove_btn.visible = false  # a selection's outline is not remembered on any layer
	_layer_name = context
	_seed(p_recipe)
	set_excluded_count(0)
	set_apply_mode(ApplyMode.CREATE)
	set_style_state(false, can_paste)
	set_scope("")
	set_report("")
	set_preview_manual(false)


func is_selection_mode() -> bool:
	return _selection_mode


## Lights the Wrap switch's `wrap` without emitting `wrap_picked`.
func set_wrap(wrap: int) -> void:
	_wrap = wrap
	for w in _wrap_buttons:
		(_wrap_buttons[w] as Button).set_pressed_no_signal(w == wrap)


func wrap() -> int:
	return _wrap


## The Selection button names how many shapes are selected ("Selection (3)") and is off with none (unless the page is
## already outlining a frozen selection).
func set_wrap_selection(count: int) -> void:
	var b: Button = _wrap_buttons[Wrap.SELECTION]
	b.text = "Selection (%d)" % count if count > 0 else "Selection"
	b.disabled = count <= 0 and not _selection_mode


func wrap_button(wrap: int) -> Button:
	return _wrap_buttons.get(wrap, null)


func scope_switch() -> OutlineScopeSwitch:
	return _switch


func _seed(p_recipe: OutlineRecipe) -> void:
	_generation += 1
	var r := p_recipe.duplicate()
	_rings = r.rings
	_join = r.join
	for join: int in _join_buttons:
		_join_buttons[join].set_pressed_no_signal(join == _join)
	_gap_fill = r.gap_fill
	_gap_option.select(_gap_option.get_item_index(_gap_fill))
	_gap_spin.set_value_no_signal(r.gap_fill_cells)
	_gap_spin.visible = _gap_fill == OutlineRecipe.GapFill.UP_TO
	_cracks = r.cracks
	_cracks_option.select(_cracks_option.get_item_index(_cracks))
	_cracks_spin.set_value_no_signal(r.cracks_cells)
	_cracks_spin.visible = _cracks == OutlineRecipe.Cracks.UP_TO
	_band_box.set_pressed_no_signal(r.band)
	_merge_spin.set_value_no_signal(r.merge_cells)
	_min_spin.set_value_no_signal(r.min_piece_cells2)
	_smooth_slider.set_value_no_signal(r.smoothness * 100.0)
	_smooth_value.text = _smooth_text()
	_sublayers_box.set_pressed_no_signal(r.include_sublayers)
	_outlines_box.set_pressed_no_signal(r.include_outlines)
	_lines_box.set_pressed_no_signal(r.include_lines)
	_rebuild_rings()


## The draft the controls describe.
func recipe() -> OutlineRecipe:
	var r := OutlineRecipe.new()
	r.rings.clear()
	for ring in _rings:
		r.rings.append(ring.duplicate())
	r.join = _join
	r.gap_fill = _gap_fill
	r.gap_fill_cells = _gap_spin.value
	r.cracks = _cracks
	r.cracks_cells = _cracks_spin.value
	r.band = _band_box.button_pressed
	r.merge_cells = _merge_spin.value
	r.min_piece_cells2 = _min_spin.value
	r.smoothness = _smooth_slider.value / 100.0
	r.include_sublayers = _sublayers_box.button_pressed
	r.include_outlines = _outlines_box.button_pressed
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


## `text` in the readout (the plan's one-line report, or a refusal in warning colour). An empty layer's
## guidance runs to several wrapped lines; the page keeps its height and the readout scrolls.
func set_report(text: String, warn: bool = false) -> void:
	_report.text = text
	_report.add_theme_color_override(&"font_color", ThemeProvider.COLOR_WARNING if warn else ThemeProvider.COLOR_TEXT)
	_report.visible = not text.is_empty()


## Shows the Preview button: the preview is manual (a big layer, or the last plan was slow), so a change
## does not plan on its own.
func set_preview_manual(on: bool) -> void:
	_preview_btn.visible = on


## The main button's label and tooltip for what `mode` (an `ApplyMode`) will do, and whether it can be pressed
## at all (`enabled` false: the draft has nothing to wrap, or the layer takes no outline).
func set_apply_mode(mode: int, enabled: bool = true) -> void:
	match mode:
		ApplyMode.ADD:
			_apply_btn.text = "Add Outline"
			_apply_btn.tooltip_text = "Generate the outline with these settings"
		ApplyMode.UPDATE:
			_apply_btn.text = "Update Outline"
			_apply_btn.tooltip_text = "Regenerate the outline from the layer's current art (discards hand edits to it)"
		ApplyMode.CREATE:
			_apply_btn.text = "Create Outline"
			_apply_btn.tooltip_text = "Mint the outline as ordinary shapes directly behind the selection (nothing is remembered)"
		ApplyMode.RECOLOR:
			_apply_btn.text = "Recolor"
			_apply_btn.tooltip_text = "Only colours changed: repaint the outline, keeping any hand edits to it"
		_:
			_apply_btn.text = "Apply"
			_apply_btn.tooltip_text = "Regenerate the outline with these settings (discards hand edits to it)"
	_apply_btn.disabled = not enabled
	_export_btn.disabled = not enabled


## `outlined`: the layer has an outline, so Remove Outline can act (it stays visible, greyed, without one). `can_paste`:
## the shell's style clipboard holds a recipe, so Paste style does something.
func set_style_state(outlined: bool, can_paste: bool) -> void:
	_remove_btn.disabled = not outlined
	_paste_btn.disabled = not can_paste


## The dim line in the title bar after the layer's name -- what the outline wraps; "" leaves just the name.
func set_scope(text: String) -> void:
	_scope_text = text
	set_context(_layer_name if text.is_empty() else "%s · %s" % [_layer_name, text])


## Replaces every control with `r` -- Paste style, and Reset (the default recipe) -- as an edit: `changed`
## fires after the debounce, so the shell previews it.
func load_recipe(r: OutlineRecipe) -> void:
	_seed(r)
	_schedule()


func set_excluded_count(n: int) -> void:
	_excluded_row.visible = n > 0
	_excluded_label.text = "%d shape%s excluded" % [n, "" if n == 1 else "s"]


func _on_reset() -> void:
	load_recipe(OutlineRecipe.new())


# --- Test seams -------------------------------------------------------------------------------------

func ring_count() -> int:
	return _rings.size()


func ring_swatch(i: int) -> Button:
	return _swatches[i]


func ring_spin(i: int) -> SpinBox:
	return _rings_box.get_child(i).get_child(2) as SpinBox


func ring_remove_button(i: int) -> Button:
	var row := _rings_box.get_child(i)
	return row.get_child(3) as Button if row.get_child_count() > 3 else null


func add_ring_button() -> Button:
	return _add_ring_btn


func join_button(join: int) -> Button:
	return _join_buttons[join]


func gap_option() -> OptionButton:
	return _gap_option


func gap_spin() -> SpinBox:
	return _gap_spin


func cracks_option() -> OptionButton:
	return _cracks_option


func cracks_spin() -> SpinBox:
	return _cracks_spin


func band_box() -> CheckBox:
	return _band_box


func merge_spin() -> SpinBox:
	return _merge_spin


func min_spin() -> SpinBox:
	return _min_spin


func smooth_slider() -> HSlider:
	return _smooth_slider


func sublayers_box() -> CheckBox:
	return _sublayers_box


func outlines_box() -> CheckBox:
	return _outlines_box


func lines_box() -> CheckBox:
	return _lines_box


func reset_button() -> Button:
	return _reset_btn


func preview_button() -> Button:
	return _preview_btn


func clear_button() -> Button:
	return _clear_btn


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


func export_button() -> Button:
	return _export_btn


func scope_text() -> String:
	return _scope_text
