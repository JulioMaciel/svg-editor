extends "res://tests/framework/test_case.gd"
## ToolContext's three undo contracts (see .claude/docs/UNDO.md): begin_change()/end_change() for
## anything touching geometry or paint, record_change() for a metadata-only edit the caller
## finalizes itself, and neither for a rejected or no-op edit. Also covers the ui_state_provider
## hook -- the shell-installed Callable that rides UI state along in every history entry, kept here
## rather than on AssetDocument so nothing session-scoped leaks into the saved file format.


func _setup() -> Dictionary:
	var doc := AssetDocument.new()
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.selection = SelectionModel.new()
	ctx.history = History.new()
	ctx.active_layer = doc.layers.order()[0]
	return {"doc": doc, "ctx": ctx}


func test_begin_change_pushes_the_document_snapshot() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	doc.name = "before"
	ctx.begin_change()
	doc.name = "after"
	assert_true(ctx.history.can_undo())
	var entry := ctx.history.undo(ctx.make_entry())
	assert_eq((entry["doc"] as Dictionary)["name"], "before")


func test_record_change_pushes_the_same_entry_as_begin_change() -> void:
	var s := _setup()
	var ctx: ToolContext = s["ctx"]
	ctx.record_change()
	assert_true(ctx.history.can_undo())
	var entry := ctx.history.undo(ctx.make_entry())
	assert_true(entry.has("doc"))
	assert_true(entry.has("ui"))


## record_change() is for handlers that own their own refresh -- it must not fire model_changed
## (which drives EditorShell._after_model_change -> a synchronous LayersService.refresh()).
func test_record_change_does_not_emit_model_changed() -> void:
	var s := _setup()
	var ctx: ToolContext = s["ctx"]
	var fired: Array[int] = []  # an Array, not an int: GDScript lambdas capture locals by value
	ctx.model_changed.connect(func() -> void: fired.append(1))
	ctx.record_change()
	assert_empty(fired)
	ctx.end_change()
	assert_size(fired, 1)


func test_entry_ui_is_empty_when_no_provider_is_set() -> void:
	var s := _setup()
	var ctx: ToolContext = s["ctx"]
	assert_true((ctx.make_entry()["ui"] as Dictionary).is_empty())


func test_entry_carries_ui_state_from_the_provider() -> void:
	var s := _setup()
	var ctx: ToolContext = s["ctx"]
	ctx.ui_state_provider = func() -> Dictionary: return {"faces": [4, 9], "active_layer": 2}
	ctx.begin_change()
	var entry := ctx.history.undo(ctx.make_entry())
	assert_eq((entry["ui"] as Dictionary)["faces"], [4, 9])
	assert_eq((entry["ui"] as Dictionary)["active_layer"], 2)


## begin_change() is a PRE-change hook, so the UI state it captures is the state as it stood BEFORE
## the mutation -- that is exactly what lets undoing a delete restore the old selection. The entry is
## therefore built (and the provider called) at push time, and never consulted again afterwards.
func test_provider_is_called_at_push_time_and_the_entry_then_stops_tracking() -> void:
	var s := _setup()
	var ctx: ToolContext = s["ctx"]
	var live: Array[int] = [1]
	var calls: Array[int] = []
	ctx.ui_state_provider = func() -> Dictionary:
		calls.append(1)
		return {"faces": live.duplicate()}
	ctx.begin_change()
	assert_size(calls, 1)  # called once, during the push
	live.append(2)         # the pushed entry must NOT see a later change to the same state
	var entry := ctx.history.undo({"doc": {}, "ui": {}})
	assert_eq((entry["ui"] as Dictionary)["faces"], [1])


func test_begin_change_is_a_noop_without_a_history() -> void:
	var s := _setup()
	var ctx: ToolContext = s["ctx"]
	ctx.history = null
	ctx.begin_change()  # must not crash
	ctx.record_change()
	assert_null(ctx.history)


## select_result takes an optional "lines" list too (Paste SVG into a grid asset lands Lines beside shapes).
func test_select_result_selects_lines() -> void:
	var s := _setup()
	var ctx: ToolContext = s["ctx"]
	ctx.canvas = CanvasView.new()
	ctx.select_result({"vertices": [], "edges": [], "faces": [], "lines": [4, 7]})
	assert_eq(ctx.selection.of_kind(SelectionModel.Kind.LINE).size(), 2)
	ctx.canvas.free()
