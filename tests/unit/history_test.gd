extends "res://tests/framework/test_case.gd"
## History: undo/redo cycle, redo cleared by a new push, empty-stack safety.


func test_undo_redo_cycle() -> void:
	var h := History.new()
	assert_false(h.can_undo())
	h.push({"v": 1})
	assert_true(h.can_undo())
	var restored := h.undo({"v": 2})
	assert_eq(restored["v"], 1)
	assert_true(h.can_redo())
	var re := h.redo({"v": 1})
	assert_eq(re["v"], 2)


func test_push_clears_redo() -> void:
	var h := History.new()
	h.push({"a": 1})
	h.undo({"a": 2})
	assert_true(h.can_redo())
	h.push({"a": 3})
	assert_false(h.can_redo())


func test_undo_empty_returns_empty() -> void:
	var h := History.new()
	assert_true(h.undo({"x": 1}).is_empty())


func test_redo_empty_returns_empty() -> void:
	var h := History.new()
	assert_true(h.redo({"x": 1}).is_empty())


## Entries are opaque to History -- ToolContext stores {"doc", "ui"} in them (see
## .claude/docs/UNDO.md), and nothing here may flatten, merge or otherwise touch that shape.
func test_entry_dicts_are_opaque() -> void:
	var h := History.new()
	var entry := {"doc": {"name": "a", "faces": {"items": {}}}, "ui": {"faces": [3, 7]}}
	h.push(entry)
	var back := h.undo({"doc": {}, "ui": {}})
	assert_eq(back["doc"]["name"], "a")
	assert_eq(back["ui"]["faces"], [3, 7])


func test_limit_keeps_the_newest_hundred() -> void:
	var h := History.new()
	for i in History.LIMIT + 10:
		h.push({"i": i})
	# The oldest 10 were dropped by push()'s pop_front, so unwinding the whole stack lands on #10.
	var last := {}
	for i in History.LIMIT:
		assert_true(h.can_undo())
		last = h.undo({"i": -1})
	assert_false(h.can_undo())
	assert_eq(last["i"], 10)


func test_version_advances_on_every_stack_movement() -> void:
	var h := History.new()
	var v0 := h.version()
	h.push({"a": 1})
	var v1 := h.version()
	assert_ne(v1, v0)
	h.undo({"a": 2})
	var v2 := h.version()
	assert_ne(v2, v1)
	h.redo({"a": 1})
	var v3 := h.version()
	assert_ne(v3, v2)
	h.clear()
	assert_ne(h.version(), v3)


## A refused undo/redo is not a stack movement -- _nudge's coalescing reads version() to decide
## whether anything happened between two taps, so a no-op must not look like an edit.
func test_version_unchanged_by_a_refused_undo_or_redo() -> void:
	var h := History.new()
	var v := h.version()
	h.undo({"a": 1})
	h.redo({"a": 1})
	assert_eq(h.version(), v)


func test_labels_name_the_step_undo_and_redo_act_on() -> void:
	var h := History.new()
	assert_eq(h.undo_label(), "")
	h.push({"label": "Simplify"})
	h.push({"label": "Delete"})
	assert_eq(h.undo_label(), "Delete")
	h.undo({"label": "Delete"})  # the caller stamps the redo entry with the step's label
	assert_eq(h.redo_label(), "Delete")
	assert_eq(h.undo_label(), "Simplify")


func test_an_unlabelled_entry_has_an_empty_label() -> void:
	var h := History.new()
	h.push({"v": 1})
	assert_eq(h.undo_label(), "")
