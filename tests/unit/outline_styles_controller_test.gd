extends "res://tests/framework/node_test_case.gd"
## OutlineStylesController: pure template CRUD over the OutlineStyleLibrary + the Outline dock's
## popup — no live-link/apply-to-edges machinery (that's TopologyOps.apply_outline_style/
## clear_outline now, driven from editor_shell's Layers-panel wiring, not this controller). Uses an
## isolated Settings config (node_test_case) AND a throwaway library path (never the real stronghold
## outline_styles.json).

const _TEST_LIB_PATH := "user://test_outline_styles_controller_library.json"


func after_test() -> void:
	if FileAccess.file_exists(_TEST_LIB_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_TEST_LIB_PATH))
	super.after_test()


func _make() -> Dictionary:
	Settings.set_string(SettingsKeys.SECTION_OUTLINE, SettingsKeys.OUTLINE_LIBRARY_PATH, _TEST_LIB_PATH)
	var panel := OutlinePanel.new()
	_mount(panel)
	var popup_host := Node.new()
	_mount(popup_host)
	var ctl := OutlineStylesController.new(1000.0)
	_mount(ctl)
	ctl.setup(panel, popup_host)
	return {"panel": panel, "ctl": ctl}


func test_setup_populates_library() -> void:
	var s := _make()
	var ctl: OutlineStylesController = s["ctl"]
	assert_not_null(ctl.library)


func test_new_style_adds_to_library_and_refreshes_panel() -> void:
	var s := _make()
	var ctl: OutlineStylesController = s["ctl"]
	var panel: OutlinePanel = s["panel"]
	var before := ctl.library.size()
	ctl._new_style()
	# _new_style()'s own panel.refresh() queue_free()s the row setup() built -- deferred, so await
	# before counting or the stale row is still physically present for one frame.
	await _await_frames(1)
	assert_eq(ctl.library.size(), before + 1)
	assert_eq(panel._list.get_child_count(), ctl.library.size())


func test_committed_updates_style_fields() -> void:
	var s := _make()
	var ctl: OutlineStylesController = s["ctl"]
	var id := ctl.library.add("Fence", Color.RED, 0.2)
	ctl.open_editor(id)
	ctl._on_committed("Fence++", Color.BLUE, 0.5, 0.0, 0.0, 1,
		6.0, 3.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.MITER, 2, 4.0, [] as Array[FaceGradient.Stop], false)
	var style := ctl.library.get_style(id)
	assert_eq(style.name, "Fence++")
	assert_eq(style.color, Color.BLUE)
	assert_eq(style.width, 0.5)
	assert_eq(style.dash_length, 6.0)
	assert_eq(style.cap, StrokeRibbon.Cap.SQUARE)
	assert_eq(style.line_count, 2)
	assert_empty(style.gradient_stops)


func test_committed_with_gradient_stops_sets_style_gradient() -> void:
	var s := _make()
	var ctl: OutlineStylesController = s["ctl"]
	var id := ctl.library.add("Fence", Color.RED, 0.2)
	ctl.open_editor(id)
	var stops: Array[FaceGradient.Stop] = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	ctl._on_committed("Fence", Color.RED, 0.2, 0.0, 0.0, 1, 0.0, 0.0,
		StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.ROUND, 1, 0.0, stops, false)
	var style := ctl.library.get_style(id)
	assert_eq(style.gradient_stops.size(), 2)
	assert_eq(style.gradient_stops[0].color, Color.RED)


func test_open_editor_seeds_popup_gradient_from_style() -> void:
	var s := _make()
	var ctl: OutlineStylesController = s["ctl"]
	var id := ctl.library.add("Fence", Color.RED, 0.2)
	var style := ctl.library.get_style(id)
	style.gradient_stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	ctl.open_editor(id)
	assert_true(ctl._popup._gradient_check.button_pressed)
	assert_eq(ctl._popup._gradient_stops.size(), 2)


func test_cancelled_leaves_style_untouched() -> void:
	var s := _make()
	var ctl: OutlineStylesController = s["ctl"]
	var id := ctl.library.add("Fence", Color.RED, 0.2)
	ctl.open_editor(id)
	ctl._on_cancelled()
	var style := ctl.library.get_style(id)
	assert_eq(style.name, "Fence")
	assert_eq(style.color, Color.RED)
	assert_eq(style.width, 0.2)


func test_delete_requested_removes_from_library() -> void:
	var s := _make()
	var ctl: OutlineStylesController = s["ctl"]
	var id := ctl.library.add("Fence", Color.RED, 0.2)
	ctl._on_delete_requested(id)
	assert_null(ctl.library.get_style(id))


func test_delete_from_popup_resolves_currently_editing_style() -> void:
	var s := _make()
	var ctl: OutlineStylesController = s["ctl"]
	var id := ctl.library.add("Fence", Color.RED, 0.2)
	ctl.open_editor(id)
	ctl._on_delete_from_popup()
	assert_null(ctl.library.get_style(id))
