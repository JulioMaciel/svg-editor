extends "res://tests/framework/test_case.gd"
## SelectionModel: toggle, select_only (clears other kinds), select_many (clears every kind, one
## emit), of_kind, clear. Also pins that Kind.FACE still reaches its own `_f` bucket now that a
## fourth kind (LINE) exists -- `_bucket`'s `_:` fallback used to BE the FACE case (see .claude/docs/
## LINES.md); an explicit `Kind.FACE: return _f` arm had to land before `_:` could become LINE's own.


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


## select_many is the grid Filter panel's own seam (see .claude/docs/FILTER.md): it replaces the
## WHOLE selection, across every kind, with the given ids of one kind, and must emit `changed`
## exactly once regardless of how many ids that is -- a per-id add() loop over a filter's match set
## would otherwise be one full EditorShell._on_selection_changed refresh cascade PER id.
func test_select_many_replaces_every_kind_and_emits_once() -> void:
	var s := SelectionModel.new()
	s.add(SelectionModel.Kind.VERTEX, 1)
	s.add(SelectionModel.Kind.EDGE, 2)
	# An Array, not a plain int -- GDScript lambdas capture a local int by value, so `count += 1`
	# inside the closure would mutate an internal copy, never the outer variable.
	var emits: Array[bool] = []
	s.changed.connect(func() -> void: emits.append(true))
	s.select_many(SelectionModel.Kind.FACE, PackedInt32Array([9, 10, 11]))
	assert_eq(emits.size(), 1)
	assert_true(s.is_empty() == false)
	assert_empty(s.of_kind(SelectionModel.Kind.VERTEX))
	assert_empty(s.of_kind(SelectionModel.Kind.EDGE))
	assert_size(s.of_kind(SelectionModel.Kind.FACE), 3)
	assert_true(s.has(SelectionModel.Kind.FACE, 9))
	assert_true(s.has(SelectionModel.Kind.FACE, 10))
	assert_true(s.has(SelectionModel.Kind.FACE, 11))


func test_select_many_with_empty_ids_clears_the_selection() -> void:
	var s := SelectionModel.new()
	s.add(SelectionModel.Kind.FACE, 5)
	s.select_many(SelectionModel.Kind.FACE, PackedInt32Array())
	assert_true(s.is_empty())


func test_face_kind_reaches_its_own_bucket_not_the_line_fallback() -> void:
	var s := SelectionModel.new()
	s.add(SelectionModel.Kind.FACE, 7)
	assert_true(s.has(SelectionModel.Kind.FACE, 7))
	assert_false(s.has(SelectionModel.Kind.LINE, 7))


func test_line_kind_has_its_own_bucket() -> void:
	var s := SelectionModel.new()
	s.add(SelectionModel.Kind.LINE, 3)
	assert_true(s.has(SelectionModel.Kind.LINE, 3))
	assert_false(s.has(SelectionModel.Kind.FACE, 3))
	assert_eq(s.count(), 1)


func test_select_only_line_clears_face_and_vice_versa() -> void:
	var s := SelectionModel.new()
	s.add(SelectionModel.Kind.FACE, 1)
	s.select_only(SelectionModel.Kind.LINE, 2)
	assert_empty(s.of_kind(SelectionModel.Kind.FACE))
	assert_true(s.has(SelectionModel.Kind.LINE, 2))


func test_clear_empties_the_line_bucket_too() -> void:
	var s := SelectionModel.new()
	s.add(SelectionModel.Kind.LINE, 4)
	s.clear()
	assert_true(s.is_empty())
	assert_empty(s.of_kind(SelectionModel.Kind.LINE))


## select_sets is LayerRowsController.on_panel_selection_changed's own seam: a single Layers-panel click can select a
## shape's own vertices, boundary edges AND face all at once, and must emit `changed` exactly once
## regardless -- a clear()-then-loop-add() there used to cost one full refresh cascade PER id (a
## session log showed 25 full Layers-panel rebuilds for one multi-shape click).
func test_select_sets_replaces_all_four_kinds_and_emits_once() -> void:
	var s := SelectionModel.new()
	s.add(SelectionModel.Kind.FACE, 99)
	var emits: Array[bool] = []
	s.changed.connect(func() -> void: emits.append(true))
	s.select_sets(PackedInt32Array([1, 2]), PackedInt32Array([3]), PackedInt32Array([4, 5, 6]), PackedInt32Array([7]))
	assert_eq(emits.size(), 1)
	assert_size(s.of_kind(SelectionModel.Kind.VERTEX), 2)
	assert_size(s.of_kind(SelectionModel.Kind.EDGE), 1)
	assert_size(s.of_kind(SelectionModel.Kind.FACE), 3)
	assert_size(s.of_kind(SelectionModel.Kind.LINE), 1)
	assert_false(s.has(SelectionModel.Kind.FACE, 99))


func test_select_sets_with_every_array_empty_clears_the_selection() -> void:
	var s := SelectionModel.new()
	s.add(SelectionModel.Kind.FACE, 5)
	s.select_sets(PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), PackedInt32Array())
	assert_true(s.is_empty())


## add_sets is the ADDITIVE sibling of select_sets: every bulk gesture that extends a selection (a
## box select, Shift+click on a shape, Layer mode) goes through it so a big pick costs ONE
## `changed` emission. A per-id add() loop over a 298-shape converted asset's ~7k ids overflowed
## Godot's message queue and crashed the app (2026-09-22).
func test_add_sets_unions_into_the_current_selection_and_emits_once() -> void:
	var s := SelectionModel.new()
	s.add(SelectionModel.Kind.FACE, 99)
	var emits: Array[bool] = []
	s.changed.connect(func() -> void: emits.append(true))
	s.add_sets(PackedInt32Array([1, 2]), PackedInt32Array([3]), PackedInt32Array([4]), PackedInt32Array([7]))
	assert_eq(emits.size(), 1)
	assert_true(s.has(SelectionModel.Kind.FACE, 99))  # kept -- additive, not a replace
	assert_true(s.has(SelectionModel.Kind.FACE, 4))
	assert_size(s.of_kind(SelectionModel.Kind.VERTEX), 2)
	assert_size(s.of_kind(SelectionModel.Kind.EDGE), 1)
	assert_size(s.of_kind(SelectionModel.Kind.LINE), 1)


func test_add_sets_with_nothing_to_add_emits_nothing() -> void:
	var s := SelectionModel.new()
	s.add(SelectionModel.Kind.FACE, 5)
	var emits: Array[bool] = []
	s.changed.connect(func() -> void: emits.append(true))
	s.add_sets(PackedInt32Array(), PackedInt32Array(), PackedInt32Array())
	assert_empty(emits)
	assert_true(s.has(SelectionModel.Kind.FACE, 5))


# --- face anchor: the face a multi-face pick grew from (Grow's keeper) -------------------------------

func test_face_anchor_is_the_face_picked_alone_before_the_others() -> void:
	var s := SelectionModel.new()
	assert_eq(s.face_anchor(), -1)
	s.select_only(SelectionModel.Kind.FACE, 9)
	s.toggle(SelectionModel.Kind.FACE, 3)
	s.add_sets(PackedInt32Array(), PackedInt32Array(), PackedInt32Array([1, 2]))
	assert_eq(s.face_anchor(), 9, "later additions never move it")
	assert_eq(s.of_kind(SelectionModel.Kind.FACE)[0], 9)


func test_face_anchor_is_the_first_face_added_to_none() -> void:
	var s := SelectionModel.new()
	s.add(SelectionModel.Kind.VERTEX, 1)
	s.toggle(SelectionModel.Kind.FACE, 4)
	s.add(SelectionModel.Kind.FACE, 7)
	assert_eq(s.face_anchor(), 4)
	var t := SelectionModel.new()
	t.add_sets(PackedInt32Array(), PackedInt32Array(), PackedInt32Array([6]))
	assert_eq(t.face_anchor(), 6, "a lone face added to none")


func test_face_anchor_clears_when_deselected() -> void:
	var s := SelectionModel.new()
	s.select_only(SelectionModel.Kind.FACE, 9)
	s.add(SelectionModel.Kind.FACE, 3)
	s.toggle(SelectionModel.Kind.FACE, 9)
	assert_eq(s.face_anchor(), -1, "the one left was never picked first")
	s.select_only(SelectionModel.Kind.FACE, 9)
	s.remove(SelectionModel.Kind.FACE, 9)
	assert_eq(s.face_anchor(), -1)
	s.select_only(SelectionModel.Kind.FACE, 9)
	s.clear()
	assert_eq(s.face_anchor(), -1)
	s.select_only(SelectionModel.Kind.FACE, 9)
	s.select_only(SelectionModel.Kind.EDGE, 2)
	assert_eq(s.face_anchor(), -1)


## A box or a Shape-mode flood selects 2+ faces at once: none of them was picked first.
func test_a_bulk_pick_of_several_faces_has_no_anchor() -> void:
	var s := SelectionModel.new()
	s.select_many(SelectionModel.Kind.FACE, PackedInt32Array([4, 2]))
	assert_eq(s.face_anchor(), -1)
	s.select_sets(PackedInt32Array(), PackedInt32Array(), PackedInt32Array([4, 2]), PackedInt32Array())
	assert_eq(s.face_anchor(), -1)
	s.clear()
	s.add_sets(PackedInt32Array(), PackedInt32Array(), PackedInt32Array([4, 2]))
	assert_eq(s.face_anchor(), -1)
	s.select_sets(PackedInt32Array([1]), PackedInt32Array(), PackedInt32Array([8]), PackedInt32Array())
	assert_eq(s.face_anchor(), 8, "a lone face (a Layers row) is picked first")
	s.select_many(SelectionModel.Kind.FACE, PackedInt32Array([5]))
	assert_eq(s.face_anchor(), 5)


## A Shape-mode click floods several shapes in at once but names the one clicked.
func test_a_named_anchor_survives_a_bulk_pick() -> void:
	var s := SelectionModel.new()
	var none := PackedInt32Array()
	s.select_sets(none, none, PackedInt32Array([2, 4, 7]), none, 4)
	assert_eq(s.face_anchor(), 4)
	s.add_sets(none, none, PackedInt32Array([9, 11]), none, 11)
	assert_eq(s.face_anchor(), 4, "an addition never moves it")
	s.clear()
	s.add_sets(none, none, PackedInt32Array([2, 4, 7]), none, 7)
	assert_eq(s.face_anchor(), 7, "named on an empty selection")
	s.select_sets(none, none, PackedInt32Array([2, 4]), none, 99)
	assert_eq(s.face_anchor(), -1, "an anchor outside the picked faces is ignored")