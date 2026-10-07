extends "res://tests/framework/shell_test_case.gd"
## GridFilterController: the grid toolbar Filter page (Layers-panel sync on a criteria tick).


## A live criteria tick (chip/slider) narrows _selection (and canvas draws from it directly) but
## deliberately does NOT rebuild the -- possibly large -- Layers panel on every one; only Open/
## Re-scope/Reset do, via _capture_grid_filter_scope's own explicit LayersService.refresh() call.
## Bug: a Filter criteria tick narrowed _selection (canvas draws from it directly) but the Layers
## panel highlight only caught up once the mouse happened to come up elsewhere -- _selection.changed
## defers the Layers-panel rebuild behind a "mouse button still down" gate (_queue_layers_refresh)
## meant for a row's own press/drag gesture, which a filter chip/slider click can itself still be
## holding when criteria_changed fires. _apply_grid_filter_criteria now also calls
## LayersPanel.update_selection() directly -- cheap (frees no Controls), so no gate needed -- to sync
## the SAME tick, with no dependency on real mouse-button timing.
func test_grid_filter_criteria_tick_immediately_updates_layers_panel_highlight() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid_red := TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 1, layer_id, Color.RED)
	var fid_blue := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 1, layer_id, Color.BLUE)
	shell._grid_filter.open()
	var c := GridFilter.Criteria.new()
	c.fills = [Color.RED]
	shell._grid_filter.apply_criteria(c)
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE), [fid_red])
	assert_eq(shell._layers._last_sel_faces, [fid_red])
	assert_false(shell._layers._last_sel_faces.has(fid_blue))
	assert_true(shell._layers._selected_shape_keys.has("%d:%d" % [layer_id, fid_red]))
	assert_false(shell._layers._selected_shape_keys.has("%d:%d" % [layer_id, fid_blue]))


## The corollary bug: since the Layers panel's own `_selected_shape_keys` never reflected a
## Filter-driven (or any canvas-only) selection, right-clicking a filtered row saw an "unselected"
## row, collapsed the whole match down to that ONE row, and every batch action (Group, Move to
## Layer, Duplicate, Delete...) silently acted on a single shape instead of the filtered set.
func test_grid_filter_match_right_click_offers_the_multi_row_menu() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 1, layer_id, Color.RED)
	var fid_b := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 1, layer_id, Color.RED)
	TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 1, layer_id, Color.BLUE)
	shell._grid_filter.open()
	var c := GridFilter.Criteria.new()
	c.fills = [Color.RED]
	shell._grid_filter.apply_criteria(c)
	shell._layers._on_shape_context(layer_id, fid_a, Vector2(10, 10))
	assert_eq(shell._layers._shape_popup_mode, LayersPanel._ShapePopupMode.MULTI)
	assert_eq(shell._layers._selected_shape_keys.size(), 2)
	assert_true(shell._layers._selected_shape_keys.has("%d:%d" % [layer_id, fid_a]))
	assert_true(shell._layers._selected_shape_keys.has("%d:%d" % [layer_id, fid_b]))


