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
