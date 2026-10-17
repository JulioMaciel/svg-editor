extends "res://tests/framework/settings_test_case.gd"
## SettingsController: the app-wide Settings handlers and the signals they raise to the shell.

var _dirtied := 0
var _px := -1


func _count_dirty() -> void:
	_dirtied += 1


func _take_px(px: int) -> void:
	_px = px


func _fresh() -> SettingsController:
	_dirtied = 0
	_px = -1
	var c := SettingsController.new()
	c.dirtied.connect(_count_dirty)
	c.canvas_cell_px_changed.connect(_take_px)
	return c


func test_canvas_px_is_stored_and_signalled() -> void:
	var c := _fresh()
	c.on_canvas_px_changed(40)
	assert_eq(Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CANVAS_CELL_PX, 0), 40)
	assert_eq(_px, 40)
	c.free()


func test_atlas_fields_are_stored_and_dirty_the_export() -> void:
	var c := _fresh()
	c.on_page_size_changed(2048)
	c.on_target_dir_changed("res://atlas_out")
	c.on_res_path_prefix_changed("res://assets/")
	assert_eq(Settings.get_int(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_PAGE_SIZE, 0), 2048)
	assert_eq(Settings.get_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, ""), "res://atlas_out")
	assert_eq(Settings.get_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_RES_PATH_PREFIX, ""), "res://assets/")
	assert_eq(_dirtied, 3)
	c.free()
