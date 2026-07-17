extends "res://tests/framework/node_test_case.gd"
## ShaderTileWorkspace: per-chunk undo/redo — a paint stroke's pre-edit grid state is restorable, and
## history doesn't leak across switching to a different chunk. Uses a throwaway library path (never
## the real stronghold shader_tile_library.json), same idiom as border_styles_controller_test.gd.

const _TEST_LIB_PATH := "user://test_shader_tile_workspace_library.json"


func after_test() -> void:
	if FileAccess.file_exists(_TEST_LIB_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_TEST_LIB_PATH))
	super.after_test()


func _make() -> Dictionary:
	Settings.set_string(SettingsKeys.SECTION_SHADER_TILE, SettingsKeys.SHADER_TILE_LIBRARY_PATH, _TEST_LIB_PATH)
	var ws := ShaderTileWorkspace.new(1000.0)
	_mount(ws)
	var panel := ShaderTilePanel.new()
	_mount(panel)
	var view := ShaderTileGridView.new()
	_mount(view)
	ws.attach_ui(panel, view, TextureLibrary.new())
	return {"ws": ws, "view": view}


func test_paint_then_undo_restores_the_cell() -> void:
	var s := _make()
	var ws: ShaderTileWorkspace = s["ws"]
	var view: ShaderTileGridView = s["view"]
	var id := ws.library.add("Test", 2, 2)
	ws.edit_asset(id)
	view._on_cell_clicked(0, 0)
	assert_ne(ws.library.get_asset(id).grid.cell(0, 0).shape, ShaderTileCell.Shape.NONE)
	assert_true(ws.can_undo())
	ws.undo()
	assert_eq(ws.library.get_asset(id).grid.cell(0, 0).shape, ShaderTileCell.Shape.NONE)
	assert_true(ws.can_redo())


func test_redo_reapplies_the_undone_paint() -> void:
	var s := _make()
	var ws: ShaderTileWorkspace = s["ws"]
	var view: ShaderTileGridView = s["view"]
	var id := ws.library.add("Test", 2, 2)
	ws.edit_asset(id)
	view._on_cell_clicked(0, 0)
	ws.undo()
	ws.redo()
	assert_ne(ws.library.get_asset(id).grid.cell(0, 0).shape, ShaderTileCell.Shape.NONE)
	assert_false(ws.can_redo())


func test_undo_with_nothing_to_undo_is_a_no_op() -> void:
	var s := _make()
	var ws: ShaderTileWorkspace = s["ws"]
	var id := ws.library.add("Test", 2, 2)
	ws.edit_asset(id)
	assert_false(ws.can_undo())
	ws.undo()  # must not crash


func test_a_new_edit_after_undo_clears_the_redo_stack() -> void:
	var s := _make()
	var ws: ShaderTileWorkspace = s["ws"]
	var view: ShaderTileGridView = s["view"]
	var id := ws.library.add("Test", 2, 2)
	ws.edit_asset(id)
	view._on_cell_clicked(0, 0)
	ws.undo()
	assert_true(ws.can_redo())
	view._on_cell_clicked(1, 1)
	assert_false(ws.can_redo())


func test_switching_to_a_different_chunk_clears_history() -> void:
	var s := _make()
	var ws: ShaderTileWorkspace = s["ws"]
	var view: ShaderTileGridView = s["view"]
	var id1 := ws.library.add("A", 2, 2)
	var id2 := ws.library.add("B", 2, 2)
	ws.edit_asset(id1)
	view._on_cell_clicked(0, 0)
	assert_true(ws.can_undo())
	ws.edit_asset(id2)
	assert_false(ws.can_undo())


func test_undo_reediting_the_same_chunk_keeps_history() -> void:
	var s := _make()
	var ws: ShaderTileWorkspace = s["ws"]
	var view: ShaderTileGridView = s["view"]
	var id := ws.library.add("A", 2, 2)
	ws.edit_asset(id)
	view._on_cell_clicked(0, 0)
	ws.edit_asset(id)  # same chunk again — not a switch, history stays
	assert_true(ws.can_undo())
