extends "res://tests/framework/test_case.gd"
## SelectionModel: toggle, select_only (clears other kinds), of_kind, clear.


func test_toggle_adds_then_removes() -> void:
	var s := SelectionModel.new()
	s.toggle(SelectionModel.Kind.VERTEX, 5)
	assert_true(s.has(SelectionModel.Kind.VERTEX, 5))
	s.toggle(SelectionModel.Kind.VERTEX, 5)
	assert_false(s.has(SelectionModel.Kind.VERTEX, 5))


func test_select_only_clears_others() -> void:
	var s := SelectionModel.new()
	s.add(SelectionModel.Kind.EDGE, 1)
	s.add(SelectionModel.Kind.EDGE, 2)
	s.select_only(SelectionModel.Kind.FACE, 9)
	assert_true(s.has(SelectionModel.Kind.FACE, 9))
	assert_empty(s.of_kind(SelectionModel.Kind.EDGE))
	assert_eq(s.count(), 1)


func test_of_kind_and_clear() -> void:
	var s := SelectionModel.new()
	s.add(SelectionModel.Kind.VERTEX, 1)
	s.add(SelectionModel.Kind.VERTEX, 2)
	assert_size(s.of_kind(SelectionModel.Kind.VERTEX), 2)
	s.clear()
	assert_true(s.is_empty())
