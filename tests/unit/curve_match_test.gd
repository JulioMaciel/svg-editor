extends "res://tests/framework/test_case.gd"
## CurveMatch: finding the coincident-by-position curved edges of the document (never by shared
## vertex id -- two flush shapes each own their own vertices), copying one's curve across in either
## a/b orientation, and the read-only would_change pre-check the shell gates its undo step on.


## Two edges spanning the same two positions through different vertices -- the case the whole
## feature exists for (a duplicated/mirrored shape, a border, or a flush neighbour).
func _doc_with_coincident_pair() -> Dictionary:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a1 := doc.vertices.add(Vector2i(0, 0))
	var b1 := doc.vertices.add(Vector2i(10, 0))
	var a2 := doc.vertices.add(Vector2i(0, 0))
	var b2 := doc.vertices.add(Vector2i(10, 0))
	return {
		"doc": doc,
		"target": doc.edges.add(a1, b1, layer),
		"source": doc.edges.add(a2, b2, layer),
		"layer": layer,
	}


func test_sources_finds_a_coincident_curved_edge() -> void:
	var d := _doc_with_coincident_pair()
	var doc: AssetDocument = d["doc"]
	var src := doc.edges.get_edge(d["source"])
	src.curve = EdgeData.CurveKind.QUAD
	src.cp1 = Vector2(0, 3)
	assert_eq(CurveMatch.sources(doc, d["target"]), [d["source"]])


## A straight coincident edge is not a curve to match -- right-click already straightens an edge, so
## offering one would only be a second way to do that.
func test_sources_skips_straight_and_non_coincident_edges() -> void:
	var d := _doc_with_coincident_pair()
	var doc: AssetDocument = d["doc"]
	var layer: int = d["layer"]
	# straight, but coincident
	assert_empty(CurveMatch.sources(doc, d["target"]))
	# curved, but somewhere else entirely
	var c := doc.vertices.add(Vector2i(0, 5))
	var e := doc.vertices.add(Vector2i(10, 5))
	var far := doc.edges.get_edge(doc.edges.add(c, e, layer))
	far.curve = EdgeData.CurveKind.QUAD
	far.cp1 = Vector2(0, 2)
	assert_empty(CurveMatch.sources(doc, d["target"]))


## Only one endpoint shared isn't a match -- both have to land on the same positions.
func test_sources_needs_both_endpoints() -> void:
	var d := _doc_with_coincident_pair()
	var doc: AssetDocument = d["doc"]
	var shared := doc.edges.get_edge(d["source"])
	doc.vertices.set_pos(shared.b, Vector2(12, 0))
	shared.curve = EdgeData.CurveKind.QUAD
	shared.cp1 = Vector2(0, 3)
	assert_empty(CurveMatch.sources(doc, d["target"]))


func test_sources_is_id_sorted_so_the_rotation_is_stable() -> void:
	var d := _doc_with_coincident_pair()
	var doc: AssetDocument = d["doc"]
	var layer: int = d["layer"]
	var first := doc.edges.get_edge(d["source"])
	first.curve = EdgeData.CurveKind.QUAD
	first.cp1 = Vector2(0, 3)
	var a3 := doc.vertices.add(Vector2i(10, 0))  # reversed a/b vs the target
	var b3 := doc.vertices.add(Vector2i(0, 0))
	var third_id := doc.edges.add(a3, b3, layer)
	var third := doc.edges.get_edge(third_id)
	third.curve = EdgeData.CurveKind.QUAD
	third.cp1 = Vector2(0, -3)
	assert_eq(CurveMatch.sources(doc, d["target"]), [d["source"], third_id])


func test_apply_copies_a_quad_verbatim() -> void:
	var d := _doc_with_coincident_pair()
	var doc: AssetDocument = d["doc"]
	var src := doc.edges.get_edge(d["source"])
	src.curve = EdgeData.CurveKind.QUAD
	src.cp1 = Vector2(0.5, 3)
	src.extra_cp1 = [Vector2(1, 1)] as Array[Vector2]
	assert_true(CurveMatch.apply(doc, d["target"], d["source"]))
	var tgt := doc.edges.get_edge(d["target"])
	assert_eq(tgt.curve, EdgeData.CurveKind.QUAD)
	assert_eq(tgt.cp1, Vector2(0.5, 3))
	assert_eq(tgt.extra_cp1, [Vector2(1, 1)])
	assert_true(tgt.border_authored)


## QUAD's lone slot is anchored at the chord midpoint -- the same point walked from either end -- so
## a reversed source copies across unswapped, unlike CUBIC below.
func test_apply_quad_from_a_reversed_edge_does_not_swap() -> void:
	var d := _doc_with_coincident_pair()
	var doc: AssetDocument = d["doc"]
	var src := doc.edges.get_edge(d["source"])
	doc.vertices.set_pos(src.a, Vector2(10, 0))
	doc.vertices.set_pos(src.b, Vector2(0, 0))
	src.curve = EdgeData.CurveKind.QUAD
	src.cp1 = Vector2(0, 3)
	assert_true(CurveMatch.apply(doc, d["target"], d["source"]))
	var tgt := doc.edges.get_edge(d["target"])
	assert_eq(tgt.cp1, Vector2(0, 3))
	assert_eq(tgt.cp2, Vector2.ZERO)


## CUBIC's two slots are endpoint-anchored (cp1 near a, cp2 near b), so a source stored back-to-front
## has to hand its slots over crossed or the bow lands on the wrong ends.
func test_apply_cubic_from_a_reversed_edge_swaps_slots() -> void:
	var d := _doc_with_coincident_pair()
	var doc: AssetDocument = d["doc"]
	var src := doc.edges.get_edge(d["source"])
	doc.vertices.set_pos(src.a, Vector2(10, 0))
	doc.vertices.set_pos(src.b, Vector2(0, 0))
	src.curve = EdgeData.CurveKind.CUBIC
	src.cp1 = Vector2(-2, 3)
	src.cp2 = Vector2(2, 1)
	src.extra_cp1 = [Vector2(0, 9)] as Array[Vector2]
	assert_true(CurveMatch.apply(doc, d["target"], d["source"]))
	var tgt := doc.edges.get_edge(d["target"])
	assert_eq(tgt.curve, EdgeData.CurveKind.CUBIC)
	assert_eq(tgt.cp1, Vector2(2, 1))
	assert_eq(tgt.cp2, Vector2(-2, 3))
	assert_eq(tgt.extra_cp1, [])
	assert_eq(tgt.extra_cp2, [Vector2(0, 9)])


## The copied curve draws exactly where the source's did -- the point of matching, and what makes
## the reversed-CUBIC swap above observable rather than a bookkeeping detail.
func test_apply_reproduces_the_same_absolute_curve() -> void:
	var d := _doc_with_coincident_pair()
	var doc: AssetDocument = d["doc"]
	var src := doc.edges.get_edge(d["source"])
	doc.vertices.set_pos(src.a, Vector2(10, 0))
	doc.vertices.set_pos(src.b, Vector2(0, 0))
	src.curve = EdgeData.CurveKind.CUBIC
	src.cp1 = Vector2(-3, 2)
	src.cp2 = Vector2(3, 4)
	CurveMatch.apply(doc, d["target"], d["source"])
	var tgt := doc.edges.get_edge(d["target"])
	var src_pts := src.sample(Vector2(10, 0), Vector2(0, 0), 8)
	var tgt_pts := tgt.sample(Vector2(0, 0), Vector2(10, 0), 8)
	# same curve, walked from the other end
	for i in src_pts.size():
		assert_true(src_pts[i].is_equal_approx(tgt_pts[src_pts.size() - 1 - i]))


func test_apply_rejects_a_non_coincident_or_missing_edge() -> void:
	var d := _doc_with_coincident_pair()
	var doc: AssetDocument = d["doc"]
	var src := doc.edges.get_edge(d["source"])
	src.curve = EdgeData.CurveKind.QUAD
	src.cp1 = Vector2(0, 3)
	doc.vertices.set_pos(src.b, Vector2(12, 0))
	assert_false(CurveMatch.apply(doc, d["target"], d["source"]))
	assert_false(CurveMatch.apply(doc, d["target"], 999))
	assert_false(CurveMatch.apply(doc, d["target"], d["target"]))
	assert_eq(doc.edges.get_edge(d["target"]).curve, EdgeData.CurveKind.STRAIGHT)


## The gate the shell uses to skip ctx.begin_change() (which snapshots unconditionally) on a click
## that would copy a curve the edge already carries.
func test_would_change_is_false_once_the_curve_already_matches() -> void:
	var d := _doc_with_coincident_pair()
	var doc: AssetDocument = d["doc"]
	var src := doc.edges.get_edge(d["source"])
	src.curve = EdgeData.CurveKind.QUAD
	src.cp1 = Vector2(0, 3)
	assert_true(CurveMatch.would_change(doc, d["target"], d["source"]))
	CurveMatch.apply(doc, d["target"], d["source"])
	assert_false(CurveMatch.would_change(doc, d["target"], d["source"]))
	src.extra_cp1 = [Vector2(0, 1)] as Array[Vector2]
	assert_true(CurveMatch.would_change(doc, d["target"], d["source"]))


## --- selection-wide rotation (apply_rotated / max_source_count) -----------------------------------

## The badge counts the busiest edge's candidates, so a selection mixing a 2-candidate edge with a
## 1-candidate one still advertises that a second click goes somewhere.
func test_max_source_count_reports_the_busiest_edge() -> void:
	var d := _doc_with_coincident_pair()
	var doc: AssetDocument = d["doc"]
	var layer: int = d["layer"]
	var first := doc.edges.get_edge(d["source"])
	first.curve = EdgeData.CurveKind.QUAD
	first.cp1 = Vector2(0, 3)
	var extra := doc.edges.get_edge(doc.edges.add(doc.vertices.add(Vector2i(0, 0)), doc.vertices.add(Vector2i(10, 0)), layer))
	extra.curve = EdgeData.CurveKind.QUAD
	extra.cp1 = Vector2(0, -3)
	var solo := doc.edges.add(doc.vertices.add(Vector2i(0, 20)), doc.vertices.add(Vector2i(10, 20)), layer)
	var solo_partner := doc.edges.get_edge(doc.edges.add(doc.vertices.add(Vector2i(0, 20)), doc.vertices.add(Vector2i(10, 20)), layer))
	solo_partner.curve = EdgeData.CurveKind.QUAD
	solo_partner.cp1 = Vector2(0, 1)
	assert_eq(CurveMatch.max_source_count(doc, [d["target"], solo] as Array[int]), 2)
	assert_eq(CurveMatch.max_source_count(doc, [solo] as Array[int]), 1)
	assert_eq(CurveMatch.max_source_count(doc, [] as Array[int]), 0)


## Each edge takes its OWN candidate at the rotation step, wrapped into its own list -- so an edge
## with one candidate keeps re-applying it while an edge with two alternates, instead of falling off
## the end. An edge with no coincident curve is skipped, not an error.
func test_apply_rotated_advances_each_edge_within_its_own_candidates() -> void:
	var d := _doc_with_coincident_pair()
	var doc: AssetDocument = d["doc"]
	var layer: int = d["layer"]
	var first := doc.edges.get_edge(d["source"])
	first.curve = EdgeData.CurveKind.QUAD
	first.cp1 = Vector2(0, 3)
	var second := doc.edges.get_edge(doc.edges.add(doc.vertices.add(Vector2i(0, 0)), doc.vertices.add(Vector2i(10, 0)), layer))
	second.curve = EdgeData.CurveKind.QUAD
	second.cp1 = Vector2(0, -3)
	var solo := doc.edges.add(doc.vertices.add(Vector2i(0, 20)), doc.vertices.add(Vector2i(10, 20)), layer)
	var solo_partner := doc.edges.get_edge(doc.edges.add(doc.vertices.add(Vector2i(0, 20)), doc.vertices.add(Vector2i(10, 20)), layer))
	solo_partner.curve = EdgeData.CurveKind.QUAD
	solo_partner.cp1 = Vector2(0, 1)
	var lonely := doc.edges.add(doc.vertices.add(Vector2i(0, 40)), doc.vertices.add(Vector2i(10, 40)), layer)
	var sel: Array[int] = [d["target"], solo, lonely]

	assert_true(CurveMatch.would_change_any(doc, sel, 0))
	assert_eq(CurveMatch.apply_rotated(doc, sel, 0), 2)  # the lonely edge sits it out
	assert_eq(doc.edges.get_edge(d["target"]).cp1, Vector2(0, 3))
	assert_eq(doc.edges.get_edge(solo).cp1, Vector2(0, 1))
	assert_eq(doc.edges.get_edge(lonely).curve, EdgeData.CurveKind.STRAIGHT)

	# step 1: the 2-candidate edge moves on, the 1-candidate one re-applies what it already has
	assert_eq(CurveMatch.apply_rotated(doc, sel, 1), 1)
	assert_eq(doc.edges.get_edge(d["target"]).cp1, Vector2(0, -3))
	assert_eq(doc.edges.get_edge(solo).cp1, Vector2(0, 1))
	assert_false(CurveMatch.would_change_any(doc, sel, 1))
