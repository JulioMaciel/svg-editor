extends "res://tests/framework/shell_test_case.gd"
## Outline: Wrap = Selection (the selection as ONE silhouette) and Outline mode's middle-click layer climb -- OutlineController / LayerOutlineFace.




# --- Wrap = Selection: the selection as ONE silhouette ----------------------------------------------------
# The Layer face's Wrap switch: [Layer] the active layer's generated outline, [Selection (N)] the current selection frozen
# as one silhouette that "Create Outline" mints once behind it (nothing is remembered on any layer).

func _select_shapes(shell: EditorShell, fids: Array[int]) -> void:
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	shell._selection.clear()
	for fid in fids:
		shell._selection.add(SelectionModel.Kind.FACE, fid)


func _two_shapes(shell: EditorShell) -> Array[int]:
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(20, 4), 2, layer_id, Color.BLUE)
	return [a, b] as Array[int]


## Face mode, `ids` selected, Outline mode on its Layer face, the Wrap switch pressed to Selection: the frozen selection page.
func _open_selection_page(shell: EditorShell, ids: Array[int]) -> void:
	_select_shapes(shell, ids)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	shell._outline.layer_face.panel.wrap_button(LayerOutlinePanel.Wrap.SELECTION).emit_signal("pressed")


func test_the_layer_face_opens_on_the_layer_and_the_wrap_switch_freezes_the_selection() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_select_shapes(shell, ids)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	assert_false(shell._outline.layer_face.session.is_selection(), "the Layer face opens on the layer")
	assert_eq(shell._outline.layer_face.panel.wrap(), LayerOutlinePanel.Wrap.LAYER)
	shell._outline.layer_face.panel.wrap_button(LayerOutlinePanel.Wrap.SELECTION).emit_signal("pressed")
	assert_true(shell._outline.layer_face.session.is_selection())
	assert_eq(shell._outline.layer_face.panel.wrap(), LayerOutlinePanel.Wrap.SELECTION)


func test_the_selection_button_counts_the_shapes_and_the_wrap_buttons_flip_the_page() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_select_shapes(shell, ids)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	var page: LayerOutlinePanel = shell._outline.layer_face.panel
	assert_eq(page.wrap_button(LayerOutlinePanel.Wrap.SELECTION).text, "Selection (2)")
	page.wrap_button(LayerOutlinePanel.Wrap.SELECTION).emit_signal("pressed")
	assert_true(shell._outline.layer_face.session.is_selection())
	assert_true(page.is_selection_mode())
	assert_eq(page.wrap(), LayerOutlinePanel.Wrap.SELECTION)
	assert_eq(page.apply_button().text, "Create Outline")
	page.wrap_button(LayerOutlinePanel.Wrap.LAYER).emit_signal("pressed")
	assert_false(shell._outline.layer_face.session.is_selection())
	assert_false(page.is_selection_mode())
	assert_eq(page.wrap(), LayerOutlinePanel.Wrap.LAYER)
	assert_eq(shell._outline.layer_face.session.layer_id, shell._active_layer)
	shell._selection.clear()
	assert_true(page.wrap_button(LayerOutlinePanel.Wrap.SELECTION).disabled)


## Create keeps the mode: the face comes back on the layer (the selection page was a one-shot).
func test_create_outline_mints_one_silhouette_behind_the_selection_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_open_selection_page(shell, ids)
	LogCapture.start()  # after the mount: booting the shell points the log elsewhere
	var layer_id: int = shell._doc.layers.order()[0]
	var before: int = shell._doc.faces.size()
	var v := shell._history.version()
	shell._outline.layer_face.on_apply()
	assert_eq(shell._history.version(), v + 1, "exactly one undo step")
	assert_eq(shell._doc.faces.size(), before + 2, "two shapes 16 cells apart: two pieces of silhouette")
	var order := shell._doc.faces.ids_in_layer(layer_id)
	var made: Array[int] = shell._selection.of_kind(SelectionModel.Kind.FACE)
	assert_eq(made.size(), 2)
	for fid in made:
		assert_false(shell._doc.faces.get_face(fid).layer_outline, "ordinary shapes, remembered nowhere")
		assert_lt(order.find(fid), order.find(ids[0]), "behind the backmost selected shape")
	assert_false(LayerOutline.has_outline(shell._doc, layer_id))
	assert_contains(shell._status._action_result.text, "Outline Selection: 2 shapes behind the selection")
	assert_eq(LogCapture.lines("[outline] silhouette").size(), 1)
	assert_true(shell._outline.in_mode())
	assert_true(shell._outline.layer_face.panel.visible)
	assert_false(shell._outline.layer_face.session.is_selection(), "back on the layer")
	shell._undo()
	assert_eq(shell._doc.faces.size(), before)


func test_the_selection_page_is_seeded_from_the_sticky_outline_and_remembers_what_create_used() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	shell._ctx.outline_default_width = 0.5
	shell._ctx.outline_default_color = Color.GREEN
	_open_selection_page(shell, [ids[0]] as Array[int])
	assert_eq(shell._outline.layer_face.panel.ring_spin(0).value, 0.5, "seeded from the sticky outline width")
	shell._outline.layer_face.panel.ring_spin(0).value = 0.25
	shell._outline.layer_face.on_apply()
	var made: Array[int] = shell._selection.of_kind(SelectionModel.Kind.FACE)
	assert_eq(shell._doc.faces.get_face(made[0]).fill, Color.GREEN, "seeded from the sticky outline colour")
	assert_eq(shell._outline.layer_face._selection_recipe.rings[0].width_cells, 0.25, "the page's draft is what the next one starts from")
	assert_false(shell._canvas.ghosts.is_armed() and shell._outline.layer_face.session.is_selection())


func test_the_selection_page_arms_the_ghost() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_open_selection_page(shell, ids)
	assert_true(shell._outline.layer_face.session.is_selection())
	assert_true(shell._canvas.ghosts.is_armed(), "the preview is armed")


func test_the_selection_page_is_frozen_on_its_shapes() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_open_selection_page(shell, ids)
	var src := shell._outline.layer_face.session.source
	shell._selection.clear()  # the selection changes under the open page ...
	var other: int = shell._doc.layers.add("other")
	shell._set_active_layer(other)  # ... and so does the active layer
	assert_true(shell._outline.layer_face.session.is_selection())
	assert_true(shell._outline.layer_face.session.source == src, "the page keeps the shapes it opened on")
	assert_true(shell._outline.layer_face.panel.visible)


func test_the_selection_page_prunes_dead_shapes_and_falls_back_to_the_layer_when_none_remain() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_open_selection_page(shell, ids)
	TopologyDelete.delete_shape(shell._doc, ids[0])
	shell._outline.layer_face.flush_replan()
	assert_true(shell._outline.layer_face.panel.visible)
	assert_eq(shell._outline.layer_face.session.source.face_ids, [ids[1]] as Array[int])
	TopologyDelete.delete_shape(shell._doc, ids[1])
	shell._outline.layer_face.flush_replan()
	assert_true(shell._outline.layer_face.panel.visible, "the mode keeps its face")
	assert_false(shell._outline.layer_face.session.is_selection(), "... on the layer again")
	assert_true(shell._outline.in_mode())


func test_a_layer_badge_request_wraps_the_layer_never_the_selection() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_open_selection_page(shell, ids)
	shell._layers.layer_outline_settings_requested.emit(shell._doc.layers.order()[0])
	assert_false(shell._outline.layer_face.session.is_selection())
	assert_eq(shell._outline.layer_face.panel.wrap(), LayerOutlinePanel.Wrap.LAYER)


func test_create_outline_refuses_a_selection_on_an_instance_layer_without_an_undo_step() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_open_selection_page(shell, ids)
	shell._doc.layers.get_layer(shell._doc.layers.order()[0]).instance_root = 3
	shell._outline.layer_face.flush_replan()  # the document changed under the open page: it re-plans
	assert_true(shell._outline.layer_face.panel.apply_button().disabled)
	var v := shell._history.version()
	shell._outline.layer_face.on_apply()
	assert_eq(shell._history.version(), v)
	assert_contains(shell._status._action_result.text, "Outline Selection: Instance layers are read-only")
	assert_true(shell._outline.layer_face.panel.visible, "a refusal leaves the page open")


## Leaving the mode ends the selection page too.
func test_leaving_outline_mode_cancels_the_selection_page() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_open_selection_page(shell, ids)
	shell._outline.on_close_requested()
	assert_false(shell._outline.layer_face.panel.visible)
	assert_false(shell._outline.layer_face.session.is_open())
	assert_false(shell._canvas.ghosts.is_armed())
	assert_false(shell._outline.in_mode())


# --- Outline mode: middle-click selects the shape's layer, again climbs to the parent ----------------------

## A top-level layer holding one shape near cell (4,4), with a sub-layer holding one near (20,4). Returns {parent, kid, a, b}.
func _nested_layers_with_art(shell: EditorShell) -> Dictionary:
	var parent: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, parent, Color.RED)
	var kid: int = shell._doc.layers.add_sub_layer(parent, "kid")
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(20, 4), 2, kid, Color.GREEN)
	return {"parent": parent, "kid": kid, "a": a, "b": b}


func _climb_click(shell: EditorShell, cell: Vector2i, at: Vector2 = Vector2(100, 100)) -> void:
	shell._canvas.set_cursor_for_test(shell._canvas.view_cell_to_screen(cell))
	shell._on_canvas_middle_clicked(at, false)


func test_outline_mode_middle_click_selects_the_shapes_layer_then_climbs_to_the_parent_and_stops() -> void:
	var shell := await _mount_shell()
	var s := _nested_layers_with_art(shell)
	_enter_outline(shell)
	assert_eq(shell._outline.scope, OutlineScopeSwitch.Scope.SHAPE)
	var v := shell._history.version()
	_climb_click(shell, Vector2i(20, 4))
	# 1st click: the shape's own layer (the sub-layer), the page flips to its Layer face
	assert_eq(shell._outline.scope, OutlineScopeSwitch.Scope.LAYER)
	assert_true(shell._outline.layer_face.panel.visible)
	assert_eq(shell._active_layer, s["kid"])
	assert_eq(shell._outline.layer_face.session.layer_id, s["kid"])
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE), [s["b"]] as Array[int])
	# 2nd click on the same spot: the parent layer with its sub-layers
	_climb_click(shell, Vector2i(20, 4))
	assert_eq(shell._active_layer, s["parent"])
	assert_eq(shell._outline.layer_face.session.layer_id, s["parent"])
	var faces := shell._selection.of_kind(SelectionModel.Kind.FACE)
	assert_true(faces.has(s["a"]) and faces.has(s["b"]))
	# 3rd: already at the top -- it stays
	_climb_click(shell, Vector2i(20, 4))
	assert_eq(shell._active_layer, s["parent"])
	assert_eq(shell._history.version(), v, "picking costs no undo step and hides nothing")
	assert_false(shell._doc.faces.get_face(s["b"]).hidden)


func test_the_climb_starts_over_when_the_cursor_moves_or_the_selection_changes() -> void:
	var shell := await _mount_shell()
	var s := _nested_layers_with_art(shell)
	_enter_outline(shell)
	_climb_click(shell, Vector2i(20, 4))
	_climb_click(shell, Vector2i(20, 4))
	assert_eq(shell._active_layer, s["parent"])
	_climb_click(shell, Vector2i(4, 4), Vector2(300, 300))  # elsewhere: the parent-level shape's own layer
	assert_eq(shell._active_layer, s["parent"])
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE), [s["a"]] as Array[int])
	_climb_click(shell, Vector2i(20, 4), Vector2(500, 500))  # a new spot: back to the sub-layer
	assert_eq(shell._active_layer, s["kid"])
	shell._selection.clear()  # any other selection ends the climb
	_climb_click(shell, Vector2i(20, 4), Vector2(500, 500))
	assert_eq(shell._active_layer, s["kid"], "restarted from the shape's layer, not climbed")


func test_alt_middle_click_still_eyedrops_in_outline_mode_and_empty_space_does_nothing() -> void:
	var shell := await _mount_shell()
	var s := _nested_layers_with_art(shell)
	_enter_outline(shell)
	_climb_click(shell, Vector2i(12, 12))  # nothing there
	assert_eq(shell._outline.scope, OutlineScopeSwitch.Scope.SHAPE)
	assert_true(shell._selection.is_empty())
	shell._canvas.set_cursor_for_test(shell._canvas.view_cell_to_screen(Vector2i(4, 4)))
	shell._on_canvas_middle_clicked(Vector2.ZERO, true)  # Alt: the select + eyedrop
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE), [s["a"]] as Array[int])
	assert_eq(shell._outline.scope, OutlineScopeSwitch.Scope.SHAPE)
