extends "res://tests/framework/test_case.gd"
## LayerBorderSession: the Layer Border panel's draft, its cached and timed plan, the "may this preview run
## unasked" guard and the paint-only test. See .claude/docs/LAYER_BORDERS.md "The settings panel".


func _doc16() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.px_per_cell = 16
	return doc


func _rect(doc: AssetDocument, layer: int, x0: float, y0: float, x1: float, y1: float) -> int:
	var corners: Array[Vector2] = [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]
	var ids := PackedInt32Array()
	for c in corners:
		ids.append(doc.vertices.add(c))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.RED)


func _opened(doc: AssetDocument, layer: int) -> LayerBorderSession:
	var s := LayerBorderSession.new()
	s.open(layer, doc.layers.get_layer(layer).border)
	return s


func test_a_session_starts_closed_and_open_copies_the_recipe() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var s := LayerBorderSession.new()
	assert_false(s.is_open())
	s.open(layer, doc.layers.get_layer(layer).border)
	assert_true(s.is_open())
	assert_true(s.draft.equals(doc.layers.get_layer(layer).border))
	assert_false(s.draft == doc.layers.get_layer(layer).border)  # a copy: editing the draft never edits the layer
	s.close()
	assert_false(s.is_open())
	assert_null(s.draft)


func test_the_plan_is_cached_until_the_draft_or_the_document_changes() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var s := _opened(doc, layer)
	var first := s.plan(doc)
	assert_true(String(first["refusal"]).is_empty())
	assert_true(is_same(s.plan(doc), first))  # same draft: the cache
	var changed := s.draft.duplicate()
	changed.rings[0].width_px = 3.0
	s.set_draft(changed)
	var second := s.plan(doc)
	assert_false(is_same(second, first))
	assert_true(is_same(s.plan(doc), second))
	s.invalidate()
	assert_false(is_same(s.plan(doc), second))


func test_a_plan_is_timed() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var s := _opened(doc, layer)
	assert_eq(s.last_ms, 0.0)
	s.plan(doc)
	assert_gt(s.last_ms, 0.0)


func test_a_preview_runs_unasked_only_for_small_art_after_a_fast_plan() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var s := LayerBorderSession.new()
	assert_false(s.auto_ok(doc))  # not open
	s.open(layer, doc.layers.get_layer(layer).border)
	assert_true(s.auto_ok(doc))
	s.last_ms = LayerBorderSession.PREVIEW_BUDGET_MS + 1.0
	assert_false(s.auto_ok(doc))  # the last plan was too slow


func test_art_of_too_many_regions_is_never_previewed_unasked() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	for i in LayerBorderSession.AUTO_PREVIEW_REGIONS + 1:
		_rect(doc, layer, i * 3.0, 0, i * 3.0 + 2.0, 2)
	var s := _opened(doc, layer)
	assert_gt(LayerBorderContent.stats(doc, layer, s.draft, 0.01).x, LayerBorderSession.AUTO_PREVIEW_REGIONS)
	assert_false(s.auto_ok(doc))
	var narrow := s.draft.duplicate()
	narrow.include_sublayers = false  # not what makes it big, still over
	s.set_draft(narrow)
	assert_false(s.auto_ok(doc))


func test_art_of_too_many_sampled_points_is_never_previewed_unasked() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var ring := PackedVector2Array()
	var points := LayerBorderSession.AUTO_PREVIEW_POINTS + 500
	for i in points:  # one face with a very finely sampled outline
		var t := TAU * float(i) / float(points)
		ring.append(Vector2(50, 50) + Vector2(cos(t), sin(t)) * 40.0)
	var ids := PackedInt32Array()
	for p in ring:
		ids.append(doc.vertices.add(p))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	doc.faces.add(ids, layer, Color.RED)
	var s := _opened(doc, layer)
	assert_gt(LayerBorderContent.stats(doc, layer, s.draft, 0.01).y, LayerBorderSession.AUTO_PREVIEW_POINTS)
	assert_false(s.auto_ok(doc))


func test_only_a_colour_change_on_a_bordered_layer_is_paint_only() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var s := _opened(doc, layer)
	var recoloured := s.draft.duplicate()
	recoloured.rings[0].color = Color.GREEN
	s.set_draft(recoloured)
	assert_false(s.paint_only(doc))  # no border yet: Apply would ADD one
	LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))
	assert_true(s.paint_only(doc))
	var wider := recoloured.duplicate()
	wider.rings[0].width_px = 7.0
	s.set_draft(wider)
	assert_false(s.paint_only(doc))
	s.set_draft(doc.layers.get_layer(layer).border)
	assert_true(s.unchanged(doc))
	assert_false(s.paint_only(doc))  # nothing changed at all: Apply UPDATES, it does not recolour


func test_unchanged_means_the_draft_is_the_layers_own_recipe() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var s := _opened(doc, layer)
	assert_true(s.unchanged(doc))
	var other := s.draft.duplicate()
	other.rings[0].color = Color.GREEN
	s.set_draft(other)
	assert_false(s.unchanged(doc))


# --- a SELECTION's page (the Outline merge): a frozen source instead of a layer ---------------------------

func test_a_selection_session_plans_the_frozen_source_and_is_never_a_layer_border_edit() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 10, 0, 12, 2)  # not part of the selection
	var s := LayerBorderSession.new()
	var src := OutlineSource.of_faces(doc, [a] as Array[int])
	s.open_selection(src, layer, LayerBorderRecipe.new())
	assert_true(s.is_open())
	assert_true(s.is_selection())
	assert_eq(s.layer_id, layer, "the host layer")
	var p := s.plan(doc)
	assert_eq(String(p["refusal"]), "")
	assert_eq((p["regions"] as Array).size(), 1, "only the selected shape is wrapped")
	assert_eq(int(p["anchor"]), a)
	assert_eq(int(p["host"]), layer)
	assert_false(s.paint_only(doc))
	assert_false(s.unchanged(doc))


func test_open_and_close_drop_the_selection_source() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, 0, 0, 2, 2)
	var s := LayerBorderSession.new()
	s.open_selection(OutlineSource.of_faces(doc, [a] as Array[int]), layer, LayerBorderRecipe.new())
	s.open(layer, doc.layers.get_layer(layer).border)
	assert_false(s.is_selection(), "opening a layer ends the selection page")
	s.open_selection(OutlineSource.of_faces(doc, [a] as Array[int]), layer, LayerBorderRecipe.new())
	s.close()
	assert_false(s.is_selection())
	assert_false(s.is_open())


func test_a_selection_session_judges_the_unasked_preview_by_its_own_art() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, 0, 0, 2, 2)
	for i in range(1, 100):  # a crowd on the layer that is NOT selected must not stop the preview
		_rect(doc, layer, 5 * i, 0, 5 * i + 2, 2)
	var s := LayerBorderSession.new()
	s.open_selection(OutlineSource.of_faces(doc, [a] as Array[int]), layer, LayerBorderRecipe.new())
	assert_true(s.auto_ok(doc))
	var layer_session := _opened(doc, layer)
	assert_false(layer_session.auto_ok(doc), "the whole layer is too big to preview unasked")
