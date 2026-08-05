extends "res://tests/framework/node_test_case.gd"
## OutlineStylesController: preview/commit/cancel round-trips carry the dash/cap/join/lines fields
## through to linked edges exactly like the pre-existing sketch fields. Uses an isolated Settings
## config (node_test_case) AND a throwaway library path (never the real stronghold
## outline_styles.json).

const _TEST_LIB_PATH := "user://test_outline_styles_controller_library.json"


func after_test() -> void:
	if FileAccess.file_exists(_TEST_LIB_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_TEST_LIB_PATH))
	super.after_test()


func _make() -> Dictionary:
	Settings.set_string(SettingsKeys.SECTION_OUTLINE, SettingsKeys.OUTLINE_LIBRARY_PATH, _TEST_LIB_PATH)
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var eid := doc.edges.add(doc.vertices.add(Vector2i(0, 0)), doc.vertices.add(Vector2i(4, 0)), layer, Color.BLACK, 1)
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.selection = SelectionModel.new()
	ctx.history = History.new()
	var panel := OutlinePanel.new()
	_mount(panel)
	var popup_host := Node.new()
	_mount(popup_host)
	var ctl := OutlineStylesController.new(1000.0)
	_mount(ctl)
	ctl.setup(ctx, panel, popup_host)
	return {"ctx": ctx, "doc": doc, "eid": eid, "ctl": ctl}


func test_setup_populates_library() -> void:
	var s := _make()
	var ctl: OutlineStylesController = s["ctl"]
	assert_not_null(ctl.library)


func test_dash_preview_resolves_to_linked_edges_without_history() -> void:
	var s := _make()
	var ctx: ToolContext = s["ctx"]
	var doc: AssetDocument = s["doc"]
	var eid: int = s["eid"]
	var ctl: OutlineStylesController = s["ctl"]
	var id := ctl.library.add("Fence", Color.RED, 2)
	doc.edges.get_edge(eid).style = id
	ctl.open_editor(id)
	ctl._on_dash_preview(4.0, 2.0)
	var e := doc.edges.get_edge(eid)
	assert_eq(e.dash_length, 4.0)
	assert_eq(e.dash_gap, 2.0)
	assert_false(ctx.history.can_undo())


func test_cap_and_lines_preview_resolve_to_linked_edges() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var eid: int = s["eid"]
	var ctl: OutlineStylesController = s["ctl"]
	var id := ctl.library.add("Fence", Color.RED, 2)
	doc.edges.get_edge(eid).style = id
	ctl.open_editor(id)
	ctl._on_cap_preview(StrokeRibbon.Cap.SQUARE)
	ctl._on_join_preview(StrokeRibbon.Join.MITER)
	ctl._on_lines_preview(2, 3.0)
	var e := doc.edges.get_edge(eid)
	assert_eq(e.cap, StrokeRibbon.Cap.SQUARE)
	assert_eq(e.join, StrokeRibbon.Join.MITER)
	assert_eq(e.line_count, 2)
	assert_eq(e.line_gap, 3.0)


func test_committed_updates_style_and_resolves_edges() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var eid: int = s["eid"]
	var ctl: OutlineStylesController = s["ctl"]
	var id := ctl.library.add("Fence", Color.RED, 2)
	doc.edges.get_edge(eid).style = id
	ctl.open_editor(id)
	ctl._on_committed("Fence++", Color.BLUE, 5, 0.0, 0.0, 1,
		6.0, 3.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.MITER, 2, 4.0)
	var style := ctl.library.get_style(id)
	assert_eq(style.name, "Fence++")
	assert_eq(style.dash_length, 6.0)
	assert_eq(style.line_count, 2)
	var e := doc.edges.get_edge(eid)
	assert_eq(e.dash_length, 6.0)
	assert_eq(e.cap, StrokeRibbon.Cap.SQUARE)
	assert_eq(e.line_count, 2)


func test_cancelled_restores_pre_edit_snapshot() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var eid: int = s["eid"]
	var ctl: OutlineStylesController = s["ctl"]
	var id := ctl.library.add("Fence", Color.RED, 2)
	doc.edges.get_edge(eid).style = id
	ctl.open_editor(id)
	ctl._on_dash_preview(6.0, 3.0)
	ctl._on_cap_preview(StrokeRibbon.Cap.SQUARE)
	ctl._on_cancelled()
	var style := ctl.library.get_style(id)
	assert_eq(style.dash_length, 0.0)
	assert_eq(style.cap, StrokeRibbon.Cap.ROUND)
	var e := doc.edges.get_edge(eid)
	assert_eq(e.dash_length, 0.0)
	assert_eq(e.cap, StrokeRibbon.Cap.ROUND)


func test_sync_active_from_selection_highlights_edges_own_style() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var eid: int = s["eid"]
	var ctl: OutlineStylesController = s["ctl"]
	var panel: OutlinePanel = ctl._panel
	var id := ctl.library.add("Fence", Color.RED, 2)
	doc.edges.get_edge(eid).style = id
	ctl.sync_active_from_selection([], [eid])
	assert_eq(panel._active_id, id)


func test_sync_active_from_selection_falls_back_to_none_for_unlinked_edge() -> void:
	var s := _make()
	var eid: int = s["eid"]
	var ctl: OutlineStylesController = s["ctl"]
	var panel: OutlinePanel = ctl._panel
	ctl.sync_active_from_selection([], [eid])
	assert_eq(panel._active_id, -1)


func test_sync_active_from_selection_falls_back_to_none_when_mixed() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var eid: int = s["eid"]
	var ctl: OutlineStylesController = s["ctl"]
	var panel: OutlinePanel = ctl._panel
	var id_a := ctl.library.add("Fence", Color.RED, 2)
	var id_b := ctl.library.add("Wall", Color.GREEN, 4)
	var eid_b := doc.edges.add(doc.vertices.add(Vector2i(0, 4)), doc.vertices.add(Vector2i(4, 4)), doc.layers.order()[0], Color.BLACK, 1)
	doc.edges.get_edge(eid).style = id_a
	doc.edges.get_edge(eid_b).style = id_b
	ctl.sync_active_from_selection([], [eid, eid_b])
	assert_eq(panel._active_id, -1)


func test_sync_active_from_selection_empty_selection_restores_active_style() -> void:
	var s := _make()
	var ctl: OutlineStylesController = s["ctl"]
	var panel: OutlinePanel = ctl._panel
	var id := ctl.library.add("Fence", Color.RED, 2)
	ctl.set_active_style(id)
	ctl.sync_active_from_selection([], [])
	assert_eq(panel._active_id, id)


func test_set_active_style_seeds_ctx_outline_extras() -> void:
	var s := _make()
	var ctx: ToolContext = s["ctx"]
	var ctl: OutlineStylesController = s["ctl"]
	var id := ctl.library.add("Fence", Color.RED, 2, 0.0, 0.0, 1,
		5.0, 2.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.BEVEL, 2, 3.0)
	ctl.set_active_style(id)
	assert_eq(ctx.dash_length, 5.0)
	assert_eq(ctx.cap, StrokeRibbon.Cap.SQUARE)
	assert_eq(ctx.line_count, 2)
	ctl.set_active_style(-1)
	assert_eq(ctx.dash_length, 0.0)
	assert_eq(ctx.cap, StrokeRibbon.Cap.ROUND)
	assert_eq(ctx.line_count, 1)
