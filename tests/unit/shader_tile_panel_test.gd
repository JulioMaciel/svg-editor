extends "res://tests/framework/node_test_case.gd"
## ShaderTilePanel: refresh builds one row per asset; "+ New Asset…" emits new_asset_requested with
## its own global rect (mirrors ToolBar.canvas_size_requested's payload shape, so the shell/workspace
## can anchor a size-picker popup right where the button is).


func test_refresh_builds_one_row_per_asset() -> void:
	var panel := ShaderTilePanel.new()
	_mount(panel)
	var lib := ShaderTileLibrary.new()
	lib.add("Rubble")
	lib.add("Grass")
	panel.refresh(lib, TextureLibrary.new())
	assert_eq(panel._list.get_child_count(), 2)


func test_new_asset_button_emits_its_own_global_rect() -> void:
	var panel := ShaderTilePanel.new()
	_mount(panel)
	var got: Array = []
	panel.new_asset_requested.connect(func(r: Rect2) -> void: got.append(r))
	# the "+ New Asset…" button is the panel's last child (after the header/divider/list)
	var new_btn: Button = panel.get_child(panel.get_child_count() - 1)
	new_btn.pressed.emit()
	assert_eq(got.size(), 1)
	assert_eq(got[0], new_btn.get_global_rect())
