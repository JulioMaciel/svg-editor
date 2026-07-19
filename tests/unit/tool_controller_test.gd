extends "res://tests/framework/test_case.gd"
## ToolController: set_active/set_edit_mode routing, and specifically that switching back to an
## edit mode after deactivate_all() (e.g. the app's off-by-default boot state, or Esc's "return to
## no tool" step) doesn't crash on the null _active it leaves behind.


func _ctx() -> ToolContext:
	var doc := AssetDocument.new()
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.selection = SelectionModel.new()
	ctx.history = History.new()
	ctx.active_layer = doc.layers.order()[0]
	return ctx


func test_deactivate_all_clears_active_id() -> void:
	var tc := ToolController.new(_ctx())
	tc.deactivate_all()
	assert_eq(tc.active_id(), -1)


func test_set_edit_mode_after_deactivate_all_does_not_crash() -> void:
	var tc := ToolController.new(_ctx())
	tc.deactivate_all()
	tc.set_edit_mode(EditTool.Mode.FACE)  # _active was null -- must not try to deactivate() it
	assert_eq(tc.active_id(), ToolController.Id.EDIT)
	assert_eq(tc.edit_mode(), EditTool.Mode.FACE)


func test_set_active_switches_between_edit_and_mirror_region() -> void:
	var tc := ToolController.new(_ctx())
	tc.set_edit_mode(EditTool.Mode.VERTEX)
	assert_eq(tc.active_id(), ToolController.Id.EDIT)
	tc.set_active(ToolController.Id.MIRROR_REGION)
	assert_eq(tc.active_id(), ToolController.Id.MIRROR_REGION)
	tc.set_edit_mode(EditTool.Mode.EDGE)  # switching back to a mode leaves Region inactive
	assert_eq(tc.active_id(), ToolController.Id.EDIT)
	assert_eq(tc.edit_mode(), EditTool.Mode.EDGE)
