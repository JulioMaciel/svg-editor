extends "res://tests/framework/node_test_case.gd"
## LayerOutlinePanel -- the Layer Outline settings page of the bottom dock. Covers seeding and reading back the draft recipe,
## the debounced `changed`, the ring rows (add / remove / colour), the corner and gap controls, the Apply
## button's wording, the exclusion row and the report. No document is involved: the panel holds no
## document reference at all. See .claude/docs/LAYER_OUTLINES.md "The settings panel".


func _panel() -> LayerOutlinePanel:
	var p := LayerOutlinePanel.new()
	_mount(p)
	return p


func _busy() -> OutlineRecipe:
	var r := OutlineRecipe.new()
	r.rings[0].width_cells = 0.25
	r.rings[0].color = Color.YELLOW
	r.rings.append(OutlineRecipe.Ring.new(0.5, Color.RED))
	r.join = FaceData.OutlineJoin.BEVEL
	r.gap_fill = OutlineRecipe.GapFill.UP_TO
	r.gap_fill_cells = 0.75
	r.cracks = OutlineRecipe.Cracks.UP_TO
	r.cracks_cells = 1.5
	r.merge_cells = 0.25
	r.min_piece_cells2 = 1.5
	r.smoothness = 0.75
	r.include_sublayers = false
	r.include_outlines = false
	r.include_lines = false
	return r


func _debounce() -> void:
	await tree.create_timer(LayerOutlinePanel.DEBOUNCE_SEC * 3.0).timeout


# --- seeding / reading back ----------------------------------------------------------

func test_open_seeds_every_control_and_recipe_reads_the_draft_back() -> void:
	var p := _panel()
	p.open("Hair", _busy(), false, 0)
	assert_true(p.recipe().equals(_busy()))
	assert_true(p.join_button(FaceData.OutlineJoin.BEVEL).button_pressed)
	assert_false(p.join_button(FaceData.OutlineJoin.ROUND).button_pressed)
	assert_true(p.gap_spin().visible)
	assert_true(p.cracks_spin().visible)
	assert_eq(p.cracks_spin().value, 1.5)
	assert_false(p.sublayers_box().button_pressed)
	assert_eq(p.ring_count(), 2)


## Every distance spin is in grid units: " u" suffix, typed values snap to 0.01, an arrow click is 0.05.
func test_the_distance_spins_are_in_grid_units() -> void:
	var p := _panel()
	p.open("Hair", OutlineRecipe.new(), false, 0)
	assert_true(is_equal_approx(p.ring_spin(0).value, OutlineRecipe.DEFAULT_WIDTH_CELLS))
	for spin: SpinBox in [p.ring_spin(0), p.gap_spin(), p.cracks_spin(), p.merge_spin(), p.min_spin()]:
		assert_true(spin.suffix.begins_with(OutlineRecipe.UNIT_SUFFIX), spin.suffix)
		assert_false(spin.suffix.contains("px"))
	assert_eq(p.ring_spin(0).step, OutlineRecipe.WIDTH_PRECISION)
	assert_eq(p.ring_spin(0).custom_arrow_step, OutlineRecipe.WIDTH_STEP_CELLS)
	assert_eq(p.ring_spin(0).min_value, OutlineRecipe.MIN_WIDTH_CELLS)
	assert_eq(p.ring_spin(0).max_value, OutlineRecipe.MAX_WIDTH_CELLS)


func test_a_default_recipe_reads_back_as_the_default() -> void:
	var p := _panel()
	p.open("Body", OutlineRecipe.new(), true, 0)
	assert_true(p.recipe().equals(OutlineRecipe.new()))
	assert_true(p.join_button(FaceData.OutlineJoin.ROUND).button_pressed)
	assert_false(p.gap_spin().visible)
	assert_false(p.cracks_spin().visible)
	assert_eq(p.cracks_option().get_selected_id(), OutlineRecipe.Cracks.OFF)


func test_the_draft_is_a_copy_of_what_it_was_opened_with() -> void:
	var p := _panel()
	var seed := _busy()
	p.open("Hair", seed, false, 0)
	p.ring_spin(0).value = 1.5
	assert_eq(seed.rings[0].width_cells, 0.25)  # editing the controls never edits the layer's own recipe


func test_open_never_emits_changed() -> void:
	var p := _panel()
	var got: Array[int] = []
	p.changed.connect(func() -> void: got.append(1))
	p.open("Hair", _busy(), false, 2)
	await _debounce()
	assert_empty(got)


# --- debounce ----------------------------------------------------------------------

func test_an_edit_emits_changed_once_after_the_debounce() -> void:
	var p := _panel()
	p.open("Hair", OutlineRecipe.new(), false, 0)
	var got: Array[int] = []
	p.changed.connect(func() -> void: got.append(1))
	p.merge_spin().value = 0.5
	assert_empty(got)  # not yet
	await _debounce()
	assert_eq(got.size(), 1)
	assert_eq(p.recipe().merge_cells, 0.5)


func test_a_burst_of_edits_emits_changed_once() -> void:
	var p := _panel()
	p.open("Hair", OutlineRecipe.new(), false, 0)
	var got: Array[int] = []
	p.changed.connect(func() -> void: got.append(1))
	p.merge_spin().value = 0.25
	p.min_spin().value = 2.0
	p.smooth_slider().value = 80.0
	await _debounce()
	assert_eq(got.size(), 1)


func test_with_no_tree_the_debounce_fires_synchronously() -> void:
	var p := LayerOutlinePanel.new()
	var got: Array[int] = []
	p.changed.connect(func() -> void: got.append(1))
	p._schedule()
	assert_eq(got.size(), 1)
	p.free()


func test_opening_voids_a_debounce_still_pending() -> void:
	var p := _panel()
	p.open("Hair", OutlineRecipe.new(), false, 0)
	var got: Array[int] = []
	p.changed.connect(func() -> void: got.append(1))
	p.merge_spin().value = 0.5  # arms a debounce
	p.open("Other", OutlineRecipe.new(), false, 0)  # reopened before it fires
	await _debounce()
	assert_empty(got)


# --- rings -------------------------------------------------------------------------

func test_a_ring_width_edit_updates_the_draft_at_once() -> void:
	var p := _panel()
	p.open("Hair", _busy(), false, 0)
	p.ring_spin(1).value = 1.5
	assert_eq(p.recipe().rings[1].width_cells, 1.5)
	assert_eq(p.recipe().rings[0].width_cells, 0.25)


func test_add_ring_appends_a_ring_and_stops_at_the_maximum() -> void:
	var p := _panel()
	p.open("Hair", OutlineRecipe.new(), false, 0)
	for i in OutlineRecipe.MAX_RINGS - 1:
		assert_false(p.add_ring_button().disabled)
		p.add_ring_button().pressed.emit()
	assert_eq(p.ring_count(), OutlineRecipe.MAX_RINGS)
	assert_true(p.add_ring_button().disabled)
	p.add_ring_button().pressed.emit()  # a press past the cap does nothing
	assert_eq(p.ring_count(), OutlineRecipe.MAX_RINGS)


func test_ring_zero_cannot_be_removed_and_a_later_ring_can() -> void:
	var p := _panel()
	p.open("Hair", _busy(), false, 0)
	assert_null(p.ring_remove_button(0))
	assert_not_null(p.ring_remove_button(1))
	p.ring_remove_button(1).pressed.emit()
	assert_eq(p.ring_count(), 1)
	assert_eq(p.recipe().rings.size(), 1)
	assert_false(p.add_ring_button().disabled)


func test_a_swatch_press_names_its_ring() -> void:
	var p := _panel()
	p.open("Hair", _busy(), false, 0)
	var got: Array[int] = []
	p.ring_color_pressed.connect(func(ring: int, _at: Vector2) -> void: got.append(ring))
	p.ring_swatch(1).pressed.emit()
	p.ring_swatch(0).pressed.emit()
	assert_eq(got, [1, 0] as Array[int])


func test_set_ring_color_updates_the_draft_and_counts_as_an_edit() -> void:
	var p := _panel()
	p.open("Hair", _busy(), false, 0)
	var got: Array[int] = []
	p.changed.connect(func() -> void: got.append(1))
	p.set_ring_color(1, Color.GREEN)
	assert_eq(p.recipe().rings[1].color, Color.GREEN)
	assert_eq(p.recipe().rings[0].color, Color.YELLOW)
	await _debounce()
	assert_eq(got.size(), 1)
	p.set_ring_color(7, Color.WHITE)  # no such ring: nothing happens
	assert_eq(p.ring_count(), 2)


# --- corners / gaps / sources --------------------------------------------------------

func test_the_corner_buttons_set_the_join() -> void:
	var p := _panel()
	p.open("Hair", OutlineRecipe.new(), false, 0)
	p.join_button(FaceData.OutlineJoin.MITER).pressed.emit()
	assert_eq(p.recipe().join, FaceData.OutlineJoin.MITER)
	p.join_button(FaceData.OutlineJoin.BEVEL).pressed.emit()
	assert_eq(p.recipe().join, FaceData.OutlineJoin.BEVEL)


func test_up_to_shows_its_size_box_only_for_that_gap_mode() -> void:
	var p := _panel()
	p.open("Hair", OutlineRecipe.new(), false, 0)
	assert_false(p.gap_spin().visible)
	var up_to := p.gap_option().get_item_index(OutlineRecipe.GapFill.UP_TO)
	p.gap_option().item_selected.emit(up_to)
	assert_true(p.gap_spin().visible)
	assert_eq(p.recipe().gap_fill, OutlineRecipe.GapFill.UP_TO)
	var keep := p.gap_option().get_item_index(OutlineRecipe.GapFill.KEEP)
	p.gap_option().item_selected.emit(keep)
	assert_false(p.gap_spin().visible)
	assert_eq(p.recipe().gap_fill, OutlineRecipe.GapFill.KEEP)


func test_cracks_shows_its_size_box_only_for_up_to() -> void:
	var p := _panel()
	p.open("robe", OutlineRecipe.new(), true, 0)
	assert_false(p.cracks_spin().visible)
	p.cracks_option().item_selected.emit(p.cracks_option().get_item_index(OutlineRecipe.Cracks.UP_TO))
	assert_true(p.cracks_spin().visible)
	assert_eq(p.recipe().cracks, OutlineRecipe.Cracks.UP_TO)
	p.cracks_option().item_selected.emit(p.cracks_option().get_item_index(OutlineRecipe.Cracks.AUTO))
	assert_false(p.cracks_spin().visible)
	assert_eq(p.recipe().cracks, OutlineRecipe.Cracks.AUTO)
	p.cracks_option().item_selected.emit(p.cracks_option().get_item_index(OutlineRecipe.Cracks.OFF))
	assert_eq(p.recipe().cracks, OutlineRecipe.Cracks.OFF)


func test_a_cracks_edit_emits_changed() -> void:
	var p := _panel()
	p.open("robe", OutlineRecipe.new(), true, 0)
	var got: Array[int] = []
	p.changed.connect(func() -> void: got.append(1))
	p.cracks_option().item_selected.emit(p.cracks_option().get_item_index(OutlineRecipe.Cracks.AUTO))
	await _debounce()
	assert_eq(got.size(), 1)


func test_the_source_boxes_and_smoothness_round_trip() -> void:
	var p := _panel()
	p.open("Hair", OutlineRecipe.new(), false, 0)
	p.outlines_box().button_pressed = false
	p.smooth_slider().value = 20.0
	var r := p.recipe()
	assert_false(r.include_outlines)
	assert_true(r.include_sublayers and r.include_lines)
	assert_lt(absf(r.smoothness - 0.2), 1e-6)


# --- footer / report / exclusion ------------------------------------------------------

func test_the_apply_button_says_what_it_will_do() -> void:
	var p := _panel()
	p.open("Hair", OutlineRecipe.new(), true, 0)
	assert_eq(p.apply_button().text, "Add Outline")
	p.open("Hair", OutlineRecipe.new(), false, 0)
	assert_eq(p.apply_button().text, "Update Outline")  # an outlined layer's untouched draft regenerates from the art
	p.set_apply_mode(LayerOutlinePanel.ApplyMode.RECOLOR)
	assert_eq(p.apply_button().text, "Recolor")
	p.set_apply_mode(LayerOutlinePanel.ApplyMode.APPLY)
	assert_eq(p.apply_button().text, "Apply")
	assert_false(p.apply_button().disabled)


func test_the_main_button_can_be_disabled_when_there_is_nothing_to_wrap() -> void:
	var p := _panel()
	p.open("Layer 6", OutlineRecipe.new(), true, 0)
	p.set_apply_mode(LayerOutlinePanel.ApplyMode.ADD, false)
	assert_true(p.apply_button().disabled)
	assert_eq(p.apply_button().text, "Add Outline")
	p.set_apply_mode(LayerOutlinePanel.ApplyMode.ADD, true)
	assert_false(p.apply_button().disabled)


func test_the_scope_line_shows_only_while_it_has_text() -> void:
	var p := _panel()
	p.open("robe", OutlineRecipe.new(), true, 0)
	assert_eq(p.scope_text(), "")
	p.set_scope("Wraps 14 shapes · robe")
	assert_eq(p.scope_text(), "Wraps 14 shapes · robe")
	p.set_scope("")
	assert_eq(p.scope_text(), "")


func test_the_style_buttons_follow_the_outline_and_the_clipboard() -> void:
	var p := _panel()
	p.open("robe", OutlineRecipe.new(), true, 0)  # no outline yet, nothing copied
	assert_true(p.remove_button().visible, "Remove Outline stays on the page, greyed")
	assert_true(p.remove_button().disabled)
	assert_true(p.paste_button().disabled)
	assert_false(p.copy_button().disabled)
	p.open("robe", OutlineRecipe.new(), false, 0, true)  # outlined, with a clipboard
	assert_true(p.remove_button().visible)
	assert_false(p.remove_button().disabled)
	assert_false(p.paste_button().disabled)
	p.set_style_state(false, false)
	assert_true(p.remove_button().disabled)
	assert_true(p.paste_button().disabled)


func test_remove_outline_is_an_action_button_beside_export_as_shape() -> void:
	var p := _panel()
	assert_eq(p.remove_button().text, "Remove Outline")
	assert_eq(p.remove_button().get_parent(), p.export_button().get_parent())  # both in the Actions column


func test_copy_paste_and_remove_emit_their_signals() -> void:
	var p := _panel()
	p.open("robe", OutlineRecipe.new(), false, 0, true)
	var got: Array[String] = []
	p.copy_style_requested.connect(func() -> void: got.append("copy"))
	p.paste_style_requested.connect(func() -> void: got.append("paste"))
	p.remove_requested.connect(func() -> void: got.append("remove"))
	p.copy_button().pressed.emit()
	p.paste_button().pressed.emit()
	p.remove_button().pressed.emit()
	assert_eq(got, ["copy", "paste", "remove"] as Array[String])


func test_export_as_shape_is_a_layer_button_that_follows_the_main_buttons_enablement() -> void:
	var p := _panel()
	var got: Array[String] = []
	p.export_requested.connect(func() -> void: got.append("export"))
	p.open("robe", OutlineRecipe.new(), true, 0)
	assert_true(p.export_button().visible)
	assert_eq(p.export_button().text, "Export as Shape")
	p.export_button().pressed.emit()
	assert_eq(got, ["export"] as Array[String])
	p.set_apply_mode(LayerOutlinePanel.ApplyMode.ADD, false)  # nothing to wrap: both buttons off
	assert_true(p.export_button().disabled)
	assert_true(p.apply_button().disabled)
	p.set_apply_mode(LayerOutlinePanel.ApplyMode.ADD, true)
	assert_false(p.export_button().disabled)
	p.open_selection("2 shapes", OutlineRecipe.new())  # Create Outline already mints plain shapes
	assert_false(p.export_button().visible)
	p.open("robe", OutlineRecipe.new(), false, 0)
	assert_true(p.export_button().visible)


func test_load_recipe_replaces_every_control_and_counts_as_an_edit() -> void:
	var p := _panel()
	p.open("robe", OutlineRecipe.new(), true, 0)
	var got: Array[int] = []
	p.changed.connect(func() -> void: got.append(1))
	p.load_recipe(_busy())
	assert_true(p.recipe().equals(_busy()))
	assert_eq(p.ring_count(), _busy().rings.size())
	await _debounce()
	assert_eq(got.size(), 1)


func test_apply_cancel_and_close_emit() -> void:
	var p := _panel()
	var got: Array[String] = []
	p.apply_requested.connect(func() -> void: got.append("apply"))
	p.cancel_requested.connect(func() -> void: got.append("cancel"))
	p.close_requested.connect(func() -> void: got.append("close"))
	p.apply_button().pressed.emit()
	p.cancel_button().pressed.emit()
	p.close_button().pressed.emit()
	assert_eq(got, ["apply", "cancel", "close"] as Array[String])


func test_reset_goes_back_to_the_defaults_and_counts_as_an_edit() -> void:
	var p := _panel()
	p.open("Hair", _busy(), false, 0)
	var got: Array[int] = []
	p.changed.connect(func() -> void: got.append(1))
	p.reset_button().pressed.emit()
	assert_true(p.recipe().equals(OutlineRecipe.new()))
	assert_eq(p.ring_count(), 1)
	await _debounce()
	assert_eq(got.size(), 1)


func test_the_exclusion_row_shows_a_count_and_a_clear_button() -> void:
	var p := _panel()
	p.open("Hair", OutlineRecipe.new(), false, 0)
	assert_eq(p.excluded_text(), "")  # nothing excluded: the row is hidden
	p.set_excluded_count(1)
	assert_eq(p.excluded_text(), "1 shape excluded")
	p.set_excluded_count(3)
	assert_eq(p.excluded_text(), "3 shapes excluded")
	var got: Array[int] = []
	p.clear_exclusions_requested.connect(func() -> void: got.append(1))
	p.clear_button().pressed.emit()
	assert_eq(got.size(), 1)


func test_the_report_and_the_manual_preview_button() -> void:
	var p := _panel()
	p.open("Hair", OutlineRecipe.new(), false, 0)
	assert_eq(p.report_text(), "")
	p.set_report("3 shapes, 5 pieces, 42 ms")
	assert_eq(p.report_text(), "3 shapes, 5 pieces, 42 ms")
	assert_false(p.preview_button().visible)
	p.set_preview_manual(true)
	assert_true(p.preview_button().visible)
	var got: Array[int] = []
	p.preview_requested.connect(func() -> void: got.append(1))
	p.preview_button().pressed.emit()
	assert_eq(got.size(), 1)
	p.open("Hair", OutlineRecipe.new(), false, 0)  # a fresh open starts with the preview automatic again
	assert_false(p.preview_button().visible)


## The dense page of the bottom dock: titled with the layer, a TALL fixed height, and neither a fifth-ring
## add nor an empty layer's several-line guidance changes it (they scroll inside their zone instead of
## resizing the canvas under the user's cursor).
func test_is_a_tall_page_whose_height_ignores_rings_and_the_report() -> void:
	var col := VBoxContainer.new()
	col.size = Vector2(1100, 500)
	_mount(col)
	var p := LayerOutlinePanel.new()
	col.add_child(p)
	p.open("Hair", OutlineRecipe.new(), false, 0)
	await _await_frames(2)
	assert_true(p is ContextPage)
	assert_eq(p.title_label().text, "Outline")
	assert_eq(p.body_height(), ContextPage.TALL_BODY_H)
	var h := p.get_combined_minimum_size().y
	p.add_ring_button().pressed.emit()
	p.add_ring_button().pressed.emit()
	p.set_report("An empty layer's guidance runs to several lines of wrapped text. ".repeat(8))
	await _await_frames(3)
	assert_eq(p.get_combined_minimum_size().y, h)


## The layer's name and what the outline wraps share the title bar's one dim line.
func test_the_title_bar_names_the_layer_and_what_it_wraps() -> void:
	var p := _panel()
	p.open("robe", OutlineRecipe.new(), true, 0)
	assert_eq(p.context_label().text, "robe")
	p.set_scope("Wraps 14 shapes")
	assert_eq(p.context_label().text, "robe · Wraps 14 shapes")
	p.set_scope("")
	assert_eq(p.context_label().text, "robe")


# --- the page must fit the dock it sits in --------------------------------------------
# The dense page's four 190-200 px sections (plus a 240 px readout) overflowed a ~900 px canvas column: the
# Controls zone scrolled sideways, clipping Merge / Min piece / Smooth and hiding Wrap and Style entirely.

const _NARROW_DOCK_W := 905.0  ## the canvas column of the screenshot that showed the page broken


## The page in a canvas-column-wide host, laid out.
func _docked(width: float) -> LayerOutlinePanel:
	var host := VBoxContainer.new()
	host.size = Vector2(width, 500.0)
	_mount(host)
	var p := LayerOutlinePanel.new()
	host.add_child(p)
	return p


## How far the Controls zone's content exceeds its viewport (x: sideways, y: down); <= 0 means nothing scrolls.
func _overflow(p: LayerOutlinePanel) -> Vector2:
	var scroll: ScrollContainer = p.controls_scroll()
	var content: Control = scroll.get_child(0)
	return content.get_combined_minimum_size() - scroll.size


func test_the_controls_fit_a_narrow_dock_without_scrolling() -> void:
	var p := _docked(_NARROW_DOCK_W)
	p.open("robe", OutlineRecipe.new(), true, 0)
	await _await_frames(3)
	var o := _overflow(p)
	assert_lt(o.x, 1.0)
	assert_lt(o.y, 1.0)
	assert_false(p.controls_scroll().get_h_scroll_bar().visible)


## Every optional row at once: four rings, the Up to gap box, the manual Preview button, an exclusions row.
func test_the_worst_case_still_fits_without_scrolling_sideways_or_down() -> void:
	var p := _docked(_NARROW_DOCK_W)
	var r := _busy()
	r.rings.append(OutlineRecipe.Ring.new(1.0, Color.BLUE))
	r.rings.append(OutlineRecipe.Ring.new(1.0, Color.GREEN))
	p.open("robe", r, false, 3, true)
	p.set_preview_manual(true)
	p.set_report("An empty layer's guidance runs to several lines of wrapped text. ".repeat(8))
	await _await_frames(3)
	assert_eq(p.ring_count(), OutlineRecipe.MAX_RINGS)
	var o := _overflow(p)
	assert_lt(o.x, 1.0)
	assert_lt(o.y, 1.0)


## Wrap and Style were the two things the sideways scroll hid: both must sit inside the page's own width.
func test_wrap_and_style_are_inside_the_page() -> void:
	var p := _docked(_NARROW_DOCK_W)
	p.open("robe", OutlineRecipe.new(), false, 0)
	await _await_frames(3)
	var page: Rect2 = p.get_global_rect()
	for c: Control in [p.sublayers_box(), p.outlines_box(), p.lines_box(), p.merge_spin(), p.min_spin(),
			p.smooth_slider(), p.copy_button(), p.paste_button()]:
		var r: Rect2 = c.get_global_rect()
		assert_true(page.encloses(r))
		assert_true(p.controls_scroll().get_global_rect().encloses(r))


## Merge's box was cut to "0.0" and Min piece's to "0 p": each keeps room for its number and suffix.
func test_the_spin_boxes_keep_their_full_width() -> void:
	var p := _docked(_NARROW_DOCK_W)
	p.open("robe", OutlineRecipe.new(), false, 0)
	await _await_frames(3)
	assert_gt(p.merge_spin().size.x, LayerOutlinePanel.SPIN_W - 1.0)
	assert_gt(p.min_spin().size.x, LayerOutlinePanel.SPIN_W - 1.0)
	assert_gt(p.smooth_slider().size.x, 50.0)


func test_the_readout_is_narrower_than_the_default_so_the_controls_get_the_room() -> void:
	var p := _panel()
	assert_eq(p.readout_scroll().custom_minimum_size.x, LayerOutlinePanel.READOUT_W_NARROW)
	assert_lt(LayerOutlinePanel.READOUT_W_NARROW, ContextPage.READOUT_W)
	p.set_report("x")
	assert_eq(p._report.custom_minimum_size.x, LayerOutlinePanel.READOUT_W_NARROW - ContextPage.READOUT_TEXT_MARGIN)


# --- open_selection: the page as the outline of a frozen selection ----------------------------------------

func test_open_selection_retitles_the_page_and_offers_create_outline() -> void:
	var p := LayerOutlinePanel.new()
	_mount(p)
	p.open_selection("2 shapes", OutlineRecipe.new(), true)
	assert_true(p.is_selection_mode())
	assert_eq(p.title_label().text, "Outline")
	assert_eq(p.apply_button().text, "Create Outline")
	assert_false(p.apply_button().disabled)
	assert_false(p.sublayers_box().visible, "a selection has no sub-layers")
	assert_false(p.remove_button().visible)
	assert_false(p.paste_button().disabled, "the style clipboard still pastes into a draft")
	assert_eq(p.excluded_text(), "", "no exclusion row for a selection")


func test_open_selection_seeds_the_controls_from_the_recipe() -> void:
	var p := LayerOutlinePanel.new()
	_mount(p)
	var r := OutlineRecipe.new()
	r.rings[0].width_cells = 1.75
	r.join = FaceData.OutlineJoin.MITER
	p.open_selection("1 shape", r)
	assert_eq(p.ring_spin(0).value, 1.75)
	assert_true(p.join_button(FaceData.OutlineJoin.MITER).button_pressed)
	assert_eq(p.recipe().rings[0].width_cells, 1.75)


func test_a_layer_open_restores_the_layer_page_after_a_selection_one() -> void:
	var p := LayerOutlinePanel.new()
	_mount(p)
	p.open_selection("1 shape", OutlineRecipe.new())
	p.open("robe", OutlineRecipe.new(), true, 0)
	assert_false(p.is_selection_mode())
	assert_eq(p.title_label().text, "Outline")
	assert_true(p.sublayers_box().visible)
	assert_eq(p.apply_button().text, "Add Outline")


# --- the Outline identity: the title, the Shape | Layer switch and the Wrap switch -------------------------

func _press(b: Button) -> void:
	b.button_pressed = true
	b.emit_signal("pressed")


func test_the_title_bar_carries_the_scope_switch_on_layer() -> void:
	var p := _panel()
	assert_eq(p.title_label().text, "Outline")
	assert_eq(p.scope_switch().get_parent(), p.title_label().get_parent())
	assert_eq(p.scope_switch().scope(), OutlineScopeSwitch.Scope.LAYER)


func test_pressing_the_shape_scope_button_emits_scope_picked() -> void:
	var p := _panel()
	var got: Array[int] = []
	p.scope_picked.connect(func(s: int) -> void: got.append(s))
	_press(p.scope_switch().scope_button(OutlineScopeSwitch.Scope.SHAPE))
	assert_eq(got, [OutlineScopeSwitch.Scope.SHAPE])


func test_the_wrap_switch_defaults_to_layer_and_follows_set_wrap_silently() -> void:
	var p := _panel()
	assert_eq(p.wrap(), LayerOutlinePanel.Wrap.LAYER)
	assert_true(p.wrap_button(LayerOutlinePanel.Wrap.LAYER).button_pressed)
	var got: Array[int] = []
	p.wrap_picked.connect(func(w: int) -> void: got.append(w))
	p.set_wrap(LayerOutlinePanel.Wrap.SELECTION)
	assert_empty(got)
	assert_eq(p.wrap(), LayerOutlinePanel.Wrap.SELECTION)
	assert_true(p.wrap_button(LayerOutlinePanel.Wrap.SELECTION).button_pressed)
	assert_false(p.wrap_button(LayerOutlinePanel.Wrap.LAYER).button_pressed)


func test_pressing_a_wrap_button_emits_wrap_picked() -> void:
	var p := _panel()
	p.set_wrap_selection(2)
	var got: Array[int] = []
	p.wrap_picked.connect(func(w: int) -> void: got.append(w))
	_press(p.wrap_button(LayerOutlinePanel.Wrap.SELECTION))
	assert_eq(got, [LayerOutlinePanel.Wrap.SELECTION])


func test_the_selection_button_counts_shapes_and_is_off_with_none() -> void:
	var p := _panel()
	p.set_wrap_selection(0)
	assert_true(p.wrap_button(LayerOutlinePanel.Wrap.SELECTION).disabled)
	assert_eq(p.wrap_button(LayerOutlinePanel.Wrap.SELECTION).text, "Selection")
	p.set_wrap_selection(3)
	assert_false(p.wrap_button(LayerOutlinePanel.Wrap.SELECTION).disabled)
	assert_eq(p.wrap_button(LayerOutlinePanel.Wrap.SELECTION).text, "Selection (3)")


func test_open_selection_lights_the_selection_wrap_and_open_lights_the_layer_one() -> void:
	var p := _panel()
	p.open_selection("Selection · 2 shapes", OutlineRecipe.new(), false)
	assert_eq(p.wrap(), LayerOutlinePanel.Wrap.SELECTION)
	assert_false(p.wrap_button(LayerOutlinePanel.Wrap.SELECTION).disabled, "a frozen selection keeps its own button live")
	p.open("robe", OutlineRecipe.new(), true, 0)
	assert_eq(p.wrap(), LayerOutlinePanel.Wrap.LAYER)


func test_band_box_round_trips_the_draft() -> void:
	var p := _panel()
	p.open("robe", OutlineRecipe.new(), true, 0)
	assert_false(p.band_box().button_pressed)
	assert_false(p.recipe().band)
	p.band_box().button_pressed = true
	assert_true(p.recipe().band)
	var r := OutlineRecipe.new()
	p.load_recipe(r)
	assert_false(p.band_box().button_pressed)
