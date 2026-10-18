extends "res://tests/framework/shell_test_case.gd"
## WindowStateController (.claude/docs/SHELL_CONTROLLERS.md): the persisted window geometry and the zoom fit.


func test_save_persists_the_windowed_size_and_position() -> void:
	var shell := await _mount_shell()
	var win := shell.get_window()
	win.mode = Window.MODE_WINDOWED
	shell._window_state.save()
	assert_false(Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_MAXIMIZED, true))
	assert_eq(Settings.get_vector2i(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_SIZE, Vector2i.ZERO), win.size)
	assert_eq(Settings.get_vector2i(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_POSITION, Vector2i(-9, -9)), win.position)


func test_fit_zoom_refits_a_bounded_document() -> void:
	var shell := await _mount_shell()
	shell._doc.tile_period = 16
	shell._canvas.set_zoom(0.05)
	shell._window_state.fit_zoom()
	assert_ne(shell._canvas.get_zoom(), 0.05)


func test_fit_zoom_leaves_a_freeform_document_alone() -> void:
	var shell := await _mount_shell()
	shell._doc.tile_period = 0
	shell._canvas.set_zoom(0.05)
	shell._window_state.fit_zoom()
	assert_eq(shell._canvas.get_zoom(), 0.05)


func test_onscreen_position_keeps_a_visible_window() -> void:
	var screens: Array[Rect2i] = [Rect2i(0, 0, 1920, 1080)]
	assert_eq(WindowStateController.onscreen_position(Vector2i(100, 80), Vector2i(1200, 800), screens), Vector2i(100, 80))


func test_onscreen_position_recenters_a_window_left_on_a_missing_monitor() -> void:
	var screens: Array[Rect2i] = [Rect2i(0, 0, 1920, 1080)]
	var p := WindowStateController.onscreen_position(Vector2i(2600, 100), Vector2i(1200, 800), screens)
	assert_eq(p, Vector2i(360, 140))


func test_onscreen_position_accepts_a_window_on_a_second_screen() -> void:
	var screens: Array[Rect2i] = [Rect2i(0, 0, 1920, 1080), Rect2i(1920, 0, 1920, 1080)]
	assert_eq(WindowStateController.onscreen_position(Vector2i(2600, 100), Vector2i(1200, 800), screens), Vector2i(2600, 100))
