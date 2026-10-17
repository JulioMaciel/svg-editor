extends "res://tests/framework/shell_test_case.gd"
## ReferenceController (.claude/docs/REFERENCE_IMAGE.md): the tracing reference image's edits -- each discrete edit is one undo step,
## an opacity drag collapses to one on release, and a refused edit pushes nothing.


func _with_reference(shell: EditorShell) -> ReferenceImage:
	var img := Image.create(8, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	shell._doc.reference.set_from_image(img, 16)
	return shell._doc.reference


func test_scale_up_grows_the_rect_around_its_center_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	var ref := _with_reference(shell)
	var before := ref.rect
	var v := shell._history.version()
	shell._ref._on_scale(true, false, false)
	assert_true(ref.rect.size.x > before.size.x)
	assert_eq(ref.rect.get_center().snapped(Vector2(0.001, 0.001)), before.get_center().snapped(Vector2(0.001, 0.001)))
	assert_eq(shell._history.version(), v + 1)


func test_scale_down_never_collapses_below_the_tool_minimum() -> void:
	var shell := await _mount_shell()
	var ref := _with_reference(shell)
	for i in 80:
		shell._ref._on_scale(false, true, false)
	assert_true(ref.rect.size.x >= ReferenceTool.MIN_SIZE - 0.0001)
	assert_true(ref.rect.size.y >= ReferenceTool.MIN_SIZE - 0.0001)


func test_scale_without_a_reference_pushes_no_undo_step() -> void:
	var shell := await _mount_shell()
	var v := shell._history.version()
	shell._ref._on_scale(true, false, false)
	assert_eq(shell._history.version(), v)


func test_opacity_drag_is_one_undo_step_on_release() -> void:
	var shell := await _mount_shell()
	var ref := _with_reference(shell)
	var orig := ref.opacity
	var v := shell._history.version()
	shell._ref._on_opacity(0.5)
	shell._ref._on_opacity(0.3)
	assert_eq(shell._history.version(), v)  # live ticks repaint only
	shell._ref._on_opacity_committed(0.3)
	assert_eq(ref.opacity, 0.3)
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_eq(shell._doc.reference.opacity, orig)


func test_opacity_release_without_a_change_pushes_no_undo_step() -> void:
	var shell := await _mount_shell()
	var ref := _with_reference(shell)
	var v := shell._history.version()
	shell._ref._on_opacity_committed(ref.opacity)
	assert_eq(shell._history.version(), v)


func test_cancel_live_forgets_a_half_finished_opacity_drag() -> void:
	var shell := await _mount_shell()
	_with_reference(shell)
	shell._ref._on_opacity(0.2)
	shell._ref.cancel_live()
	assert_eq(shell._ref._opacity_orig, -1.0)


func test_move_to_origin_is_one_undo_step_and_a_no_op_at_the_origin() -> void:
	var shell := await _mount_shell()
	var ref := _with_reference(shell)
	ref.rect = Rect2(Vector2(3, 2), ref.rect.size)
	var v := shell._history.version()
	shell._ref._on_move_to_origin()
	assert_eq(ref.rect.position, Vector2.ZERO)
	assert_eq(shell._history.version(), v + 1)
	shell._ref._on_move_to_origin()
	assert_eq(shell._history.version(), v + 1)


func test_clear_empties_the_reference_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	_with_reference(shell)
	var v := shell._history.version()
	shell._ref._on_clear()
	assert_true(shell._doc.reference.is_empty())
	assert_eq(shell._history.version(), v + 1)
	shell._ref._on_clear()
	assert_eq(shell._history.version(), v + 1)


func test_move_toggle_without_a_reference_reverts_itself() -> void:
	var shell := await _mount_shell()
	shell._ref._on_move_toggled(true)
	assert_ne(shell._tools.active_id(), ToolController.Id.REFERENCE)


func test_move_toggle_enters_the_reference_tool_and_off_leaves_it() -> void:
	var shell := await _mount_shell()
	_with_reference(shell)
	shell._ref._on_move_toggled(true)
	assert_eq(shell._tools.active_id(), ToolController.Id.REFERENCE)
	shell._ref._on_move_toggled(false)
	assert_ne(shell._tools.active_id(), ToolController.Id.REFERENCE)
