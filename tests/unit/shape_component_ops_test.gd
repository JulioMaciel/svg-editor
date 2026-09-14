extends "res://tests/framework/test_case.gd"
## ShapeComponentOps: Shape Component master marking, Instance creation (always same-layer),
## live resync (position/vertex+edge mint-prune/curve), flip/offset transform, color-override
## eligibility + lock/reset lifecycle, detach, and the two same-layer invariant guards. See
## .claude/docs/COMPONENTS.md's "Shape Components" section -- this mirrors component_ops_test.gd
## wherever the two overlap, dropped down to single-face scope.


func _square(doc: AssetDocument, layer: int, center: Vector2i, half: int = 2, fill: Color = Color.RED) -> int:
	return TopologyOps.add_default_shape(doc, center, half, layer, fill)


## --- Eligibility / marking -------------------------------------------------------------------

func test_can_become_shape_component_true_for_plain_shape() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	assert_true(ShapeComponentOps.can_become_shape_component(doc, fid))


func test_can_become_shape_component_false_once_already_marked() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	assert_false(ShapeComponentOps.can_become_shape_component(doc, fid))


func test_can_become_shape_component_false_for_instance_member() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	assert_false(ShapeComponentOps.can_become_shape_component(doc, inst))


func test_can_become_shape_component_false_for_border_face() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	var border_id := TopologyOps.add_border(doc, fid)
	assert_false(ShapeComponentOps.can_become_shape_component(doc, border_id))


## See .claude/docs/HOLES.md's known gaps -- a shape-instance sync would need its own `_sync_hole`
## twin of `_sync_border`, not implemented.
func test_can_become_shape_component_false_for_hole_face() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	var hole_id := TopologyOps.add_hole(doc, fid)
	assert_false(ShapeComponentOps.can_become_shape_component(doc, hole_id))


## Cross-feature exclusion: a face whose owning layer is part of a layer-level Component
## INSTANCE tree is already fully geometry-derived by ComponentOps every tick -- a second
## independent shape-instance derivation on top of that would fight it.
func test_can_become_shape_component_false_inside_a_layer_instance_tree() -> void:
	var doc := AssetDocument.new()
	var master_layer := doc.layers.add("eye")
	_square(doc, master_layer, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master_layer, true)
	var inst_layer := ComponentOps.add_instance(doc, master_layer)
	var inst_fid: int = doc.faces.ids_in_layer(inst_layer)[0]
	assert_false(ShapeComponentOps.can_become_shape_component(doc, inst_fid))


func test_set_shape_component_master_toggles_on_and_off() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	assert_true(ShapeComponentOps.set_shape_component_master(doc, fid, true))
	assert_true(ShapeComponentOps.is_shape_component(doc, fid))
	assert_true(ShapeComponentOps.set_shape_component_master(doc, fid, false))
	assert_false(ShapeComponentOps.is_shape_component(doc, fid))


func test_set_shape_component_master_false_refused_while_instances_exist() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	ShapeComponentOps.add_shape_instance(doc, fid)
	assert_false(ShapeComponentOps.set_shape_component_master(doc, fid, false))
	assert_true(ShapeComponentOps.is_shape_component(doc, fid))


## --- Instance creation (always same-layer) ------------------------------------------------------

func test_add_shape_instance_refuses_non_master() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	assert_eq(ShapeComponentOps.add_shape_instance(doc, fid), -1)


func test_add_shape_instance_refuses_instance_as_master() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	assert_eq(ShapeComponentOps.add_shape_instance(doc, inst), -1)


## The whole point of this feature: the instance always lands on the master's own layer, never
## anywhere else -- no target parameter even exists.
func test_add_shape_instance_always_lands_on_masters_own_layer() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	assert_ne(inst, -1)
	assert_eq(doc.faces.get_face(inst).layer, l)


func test_add_shape_instance_clones_shape_offset_by_default() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	assert_true(ShapeComponentOps.is_shape_instance(doc, inst))
	var master_f := doc.faces.get_face(fid)
	var inst_f := doc.faces.get_face(inst)
	assert_ne(int(inst_f.loop[0]), int(master_f.loop[0]))  # genuinely new vertex ids, not shared
	var mp := doc.vertices.get_pos(int(master_f.loop[0]))
	var ip := doc.vertices.get_pos(int(inst_f.loop[0]))
	assert_lt(ip.distance_to(mp + Vector2(1, 1)), 0.001)  # default offset (1,1)


func test_find_shape_instances_and_is_shape_instance() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var a := ShapeComponentOps.add_shape_instance(doc, fid)
	var b := ShapeComponentOps.add_shape_instance(doc, fid)
	var found := ShapeComponentOps.find_shape_instances(doc, fid)
	assert_eq(found.size(), 2)
	assert_true(found.has(a))
	assert_true(found.has(b))
	assert_false(ShapeComponentOps.is_shape_instance(doc, fid))


## --- First-instance directional naming (same convention as ComponentOps.add_instance) -----------

func test_add_shape_instance_plain_name_gets_instance_suffix() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	doc.faces.set_name(fid, "eye")
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	assert_eq(doc.faces.get_face(inst).name, "eye instance")


func test_add_shape_instance_first_instance_swaps_directional_word() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	doc.faces.set_name(fid, "eye L")
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	assert_eq(doc.faces.get_face(inst).name, "eye R")


## An explicit FaceData.side tag takes priority over name text: the instance keeps the master's
## own name (no " instance" suffix, badge carries the distinction) and gets the opposite tag.
func test_add_shape_instance_first_instance_with_explicit_side_tag_keeps_name_swaps_tag() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	doc.faces.set_name(fid, "eye")
	doc.faces.set_side(fid, "left")
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	assert_eq(doc.faces.get_face(inst).name, "eye")
	assert_eq(doc.faces.get_face(inst).side, "right")


func test_add_shape_instance_second_instance_falls_back_to_plain_suffix() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	doc.faces.set_name(fid, "eye L")
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	ShapeComponentOps.add_shape_instance(doc, fid)
	var second := ShapeComponentOps.add_shape_instance(doc, fid)
	assert_eq(doc.faces.get_face(second).name, "eye L instance")


## --- Live resync ---------------------------------------------------------------------------------

## Moving the WHOLE master as a rigid translation must NOT move its instance -- instance_offset is
## an ABSOLUTE anchor, independent of the master's live position (see
## ShapeComponentOps._transform_point / .claude/docs/COMPONENTS.md's "Moving an instance"). Only
## the master's own SHAPE changing (a reshape, see the next test) or an explicit instance
## move/nudge changes the instance's resolved position.
func test_resync_does_not_follow_pure_master_translation() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	var before := doc.vertices.get_pos(int(doc.faces.get_face(inst).loop[0]))
	for v in doc.faces.get_face(fid).loop:
		doc.vertices.set_pos(int(v), doc.vertices.get_pos(int(v)) + Vector2(10, 0))
	ShapeComponentOps.resync_shape_instances(doc)
	var after := doc.vertices.get_pos(int(doc.faces.get_face(inst).loop[0]))
	assert_lt(after.distance_to(before), 0.001)


## A RESHAPE (one vertex moves relative to the rest, changing the shape) DOES propagate, even
## though a pure translation (above) doesn't.
func test_resync_propagates_a_reshape() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8), 2)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	var moved_vid := int(doc.faces.get_face(fid).loop[0])
	var inst_vid := int(doc.faces.get_face(inst).instance_vertex_map[moved_vid])
	var before := doc.vertices.get_pos(inst_vid)
	doc.vertices.set_pos(moved_vid, doc.vertices.get_pos(moved_vid) + Vector2(4, 0))  # stretch just one corner
	ShapeComponentOps.resync_shape_instances(doc)
	var after := doc.vertices.get_pos(inst_vid)
	assert_gt(before.distance_to(after), 0.001)


func test_resync_propagates_fill_change() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8), 2, Color.RED)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	doc.faces.set_fill(fid, Color.GREEN)
	ShapeComponentOps.resync_shape_instances(doc)
	assert_eq(doc.faces.get_face(inst).fill, Color.GREEN)


func test_resync_propagates_stroke_change() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8), 2, Color.RED)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	doc.faces.set_stroke(fid, 1.5, Color.BLUE, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.ROUND)
	ShapeComponentOps.resync_shape_instances(doc)
	var inst_f := doc.faces.get_face(inst)
	assert_eq(inst_f.stroke_width, 1.5)
	assert_eq(inst_f.stroke_color, Color.BLUE)
	assert_eq(inst_f.stroke_align, FaceData.StrokeAlign.OUTSIDE)
	assert_eq(inst_f.stroke_join, FaceData.StrokeJoin.ROUND)


## A stroke has no per-instance override (unlike fill's instance_fill_override) -- a direct edit on
## the instance is silently reverted by the next resync, proving TopologyOps.stroke_candidate_faces'
## refusal of an instance is load-bearing and not just a UI nicety.
func test_resync_reverts_a_direct_stroke_edit_on_an_instance() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8), 2, Color.RED)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	doc.faces.set_stroke(inst, 3.0, Color.GREEN, FaceData.StrokeAlign.INSIDE, FaceData.StrokeJoin.MITER)
	ShapeComponentOps.resync_shape_instances(doc)
	var inst_f := doc.faces.get_face(inst)
	assert_eq(inst_f.stroke_width, 0.0)  # master had none -- the direct edit did not survive


func test_resync_propagates_edge_curve() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	var master_f := doc.faces.get_face(fid)
	var eid := doc.edges.find_between(int(master_f.loop[0]), int(master_f.loop[1]))
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.5, 0.5)
	ShapeComponentOps.resync_shape_instances(doc)
	var inst_f := doc.faces.get_face(inst)
	var inst_eid := doc.edges.find_between(int(inst_f.loop[0]), int(inst_f.loop[1]))
	var inst_e := doc.edges.get_edge(inst_eid)
	assert_eq(inst_e.curve, EdgeData.CurveKind.QUAD)
	assert_lt(inst_e.cp1.distance_to(Vector2(0.5, 0.5)), 0.001)


func test_resync_recreates_deleted_instance_vertex_and_edge() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	var inst_f := doc.faces.get_face(inst)
	var removed_vid := int(inst_f.loop[0])
	doc.vertices.remove(removed_vid)
	ShapeComponentOps.resync_shape_instances(doc)
	assert_false(doc.vertices.has(removed_vid))  # old id is gone, a fresh one was minted in its place
	assert_eq(doc.faces.get_face(inst).loop.size(), doc.faces.get_face(fid).loop.size())


## --- Self-healing (the "no gating code needed anywhere else" claim) -----------------------------

func test_self_healing_reverts_locked_instance_face_edit() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8), 2, Color.RED)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)  # readonly by default
	doc.faces.set_fill(inst, Color.BLUE)  # direct mutation, bypassing record_fill_override entirely
	ShapeComponentOps.resync_shape_instances(doc)
	assert_eq(doc.faces.get_face(inst).fill, Color.RED)


## A deleted master leaves the instance frozen as plain data instead of erroring -- same "silently
## skip a border whose parent is gone" precedent TopologyOps.resync_borders sets.
func test_resync_silently_skips_instance_whose_master_is_gone() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8), 2, Color.RED)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	TopologyOps.delete_shape(doc, fid)
	ShapeComponentOps.resync_shape_instances(doc)  # must not error
	assert_true(doc.faces.has(inst))
	assert_eq(doc.faces.get_face(inst).fill, Color.RED)


## --- Flip / offset transform ---------------------------------------------------------------------

func test_flip_reverses_face_loop_winding() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	ShapeComponentOps.set_shape_instance_flip(doc, inst, true)
	ShapeComponentOps.resync_shape_instances(doc)
	var mf := doc.faces.get_face(fid)
	var inst_f := doc.faces.get_face(inst)
	var vmap: Dictionary = inst_f.instance_vertex_map
	var n := mf.loop.size()
	var expected := PackedInt32Array()
	for i in n:
		expected.append(int(vmap[int(mf.loop[n - 1 - i])]))
	assert_eq(inst_f.loop, expected)


## anchor=(0,0), bbox min=(6,6), min.x+max.x=16 -- resolved = anchor + (local - bbox.min), where
## local.x = 16 - p.x when flipped -- i.e. Vector2(10 - p.x, p.y - 6).
func test_flip_mirrors_vertex_positions_about_master_bbox() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8), 2)  # corners (6,6)-(10,10)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	ShapeComponentOps.set_shape_instance_offset(doc, inst, Vector2.ZERO)
	ShapeComponentOps.set_shape_instance_flip(doc, inst, true)
	ShapeComponentOps.resync_shape_instances(doc)
	var vmap: Dictionary = doc.faces.get_face(inst).instance_vertex_map
	for v in doc.faces.get_face(fid).loop:
		var mp := doc.vertices.get_pos(int(v))
		var ip := doc.vertices.get_pos(int(vmap[int(v)]))
		assert_lt(ip.distance_to(Vector2(10.0 - mp.x, mp.y - 6.0)), 0.001)


## anchor=(5,-3), bbox min=(6,6) -- resolved = anchor + (p - bbox.min) = Vector2(p.x - 1, p.y - 9).
func test_offset_translates_every_vertex() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))  # corners (6,6)-(10,10)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	ShapeComponentOps.set_shape_instance_offset(doc, inst, Vector2(5, -3))
	ShapeComponentOps.resync_shape_instances(doc)
	var mf := doc.faces.get_face(fid)
	var inst_f := doc.faces.get_face(inst)
	for i in mf.loop.size():
		var mp := doc.vertices.get_pos(int(mf.loop[i]))
		var ip := doc.vertices.get_pos(int(inst_f.loop[i]))
		assert_lt(ip.distance_to(Vector2(mp.x - 1.0, mp.y - 9.0)), 0.001)


## --- Border integration (presence mirrored from the master, geometry left to resync_borders) -----

## The master's Border propagates to every instance: _sync_border mints the instance's own from the
## instance's OWN already-synced loop, and TopologyOps.resync_borders (which runs right after) then
## keeps its geometry derived from that face -- so a master edit never desyncs it.
func test_instance_inherits_the_masters_border_and_keeps_it_in_sync() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	assert_ne(TopologyOps.add_border(doc, fid), -1)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	var border_id := TopologyOps.find_border(doc, inst)
	assert_ne(border_id, -1)
	for v in doc.faces.get_face(fid).loop:
		doc.vertices.set_pos(int(v), doc.vertices.get_pos(int(v)) + Vector2(20, 0))
	ShapeComponentOps.resync_shape_instances(doc)
	TopologyOps.resync_borders(doc)
	var border_f := doc.faces.get_face(border_id)
	assert_eq(border_f.loop.size(), doc.faces.get_face(inst).loop.size())
	# every border corner sits strictly outside the instance's own bbox, i.e. it really is offset
	# from the INSTANCE, not left derived from the master.
	var inst_f := doc.faces.get_face(inst)
	var min_v := doc.vertices.get_pos(int(inst_f.loop[0]))
	var max_v := min_v
	for v in inst_f.loop:
		var p := doc.vertices.get_pos(int(v))
		min_v = Vector2(minf(min_v.x, p.x), minf(min_v.y, p.y))
		max_v = Vector2(maxf(max_v.x, p.x), maxf(max_v.y, p.y))
	for v in border_f.loop:
		var p := doc.vertices.get_pos(int(v))
		assert_true(p.x <= min_v.x or p.x >= max_v.x or p.y <= min_v.y or p.y >= max_v.y)


## The instance's Border paints behind the instance's own face, not over it (the reported bug: a
## one-step send_backward left the master's Border in front once an instance shared the layer).
func test_instance_border_paints_behind_both_faces() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	assert_ne(TopologyOps.add_border(doc, fid), -1)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	ShapeComponentOps.resync_shape_instances(doc)
	TopologyOps.resync_borders(doc)
	var order := doc.faces.ids_in_layer(l)
	assert_lt(order.find(TopologyOps.find_border(doc, fid)), order.find(fid))
	assert_lt(order.find(TopologyOps.find_border(doc, inst)), order.find(inst))


## Presence follows the master both ways: dropping the master's Border drops every instance's.
func test_removing_the_masters_border_removes_the_instances_border() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	var master_border := TopologyOps.add_border(doc, fid)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	var inst_border := TopologyOps.find_border(doc, inst)
	assert_ne(inst_border, -1)
	TopologyOps.delete_shape(doc, master_border)
	ShapeComponentOps.resync_shape_instances(doc)
	assert_false(doc.faces.has(inst_border))
	assert_eq(TopologyOps.find_border(doc, inst), -1)


## Border tint follows the master's Border every tick while the instance is locked, exactly like
## every other synced attribute.
func test_instance_border_fill_follows_the_masters_border() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	var master_border := TopologyOps.add_border(doc, fid)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	doc.faces.set_fill(master_border, Color.LIME)
	ShapeComponentOps.resync_shape_instances(doc)
	assert_eq(doc.faces.get_face(TopologyOps.find_border(doc, inst)).fill, Color.LIME)


## Color is the one axis an UNLOCKED instance may diverge on -- its Border included, same rule the
## instance's own face already had. Locking discards it and snaps back to the master's Border.
func test_instance_border_fill_override_applies_only_while_unlocked() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	var master_border := TopologyOps.add_border(doc, fid)
	doc.faces.set_fill(master_border, Color.LIME)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	var inst_border := TopologyOps.find_border(doc, inst)
	# locked: the override is refused outright
	ShapeComponentOps.record_fill_override(doc, [inst_border], Color.BLUE)
	ShapeComponentOps.resync_shape_instances(doc)
	assert_eq(doc.faces.get_face(inst_border).fill, Color.LIME)
	# unlocked: it sticks across ticks
	ShapeComponentOps.set_shape_instance_unlocked(doc, inst, true)
	ShapeComponentOps.record_fill_override(doc, [inst_border], Color.BLUE)
	ShapeComponentOps.resync_shape_instances(doc)
	assert_eq(doc.faces.get_face(inst_border).fill, Color.BLUE)
	# re-locking discards it
	ShapeComponentOps.set_shape_instance_unlocked(doc, inst, false)
	ShapeComponentOps.resync_shape_instances(doc)
	assert_eq(doc.faces.get_face(inst_border).fill, Color.LIME)


## An instance's Border is derived from an already-derived face, so its handles are gated the same
## way the instance face's own are -- its vertices are never in instance_vertex_map, hence the
## dedicated predicate.
func test_instance_border_vertices_are_treated_as_locked_geometry() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	assert_ne(TopologyOps.add_border(doc, fid), -1)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	for v in doc.faces.get_face(TopologyOps.find_border(doc, inst)).loop:
		assert_true(ShapeComponentOps.is_instance_border_vertex(doc, int(v)))
	# the MASTER's own border stays editable-by-picking (it's authored geometry's derivative, not
	# an instance's -- see .claude/docs/BORDER_SHAPES.md's "Locked geometry" section)
	for v in doc.faces.get_face(TopologyOps.find_border(doc, fid)).loop:
		assert_false(ShapeComponentOps.is_instance_border_vertex(doc, int(v)))


## A hand edit on the MASTER's Border reaches every instance's Border -- an instance Border is
## readonly geometry, so the master's offsets/authored curves are the only source it has.
func test_master_border_hand_edits_propagate_to_the_instance_border() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	var master_border := TopologyOps.add_border(doc, fid)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	TopologyOps.resync_borders(doc)
	var mb := doc.faces.get_face(master_border)
	var mv := int(mb.loop[0])
	doc.vertices.set_pos(mv, doc.vertices.get_pos(mv) + Vector2(3, 0))
	doc.edges.get_edge(doc.edges.find_between(int(mb.loop[0]), int(mb.loop[1]))).border_authored = true
	TopologyOps.resync_borders(doc)  # records the master's offset
	ShapeComponentOps.resync_shape_instances(doc)
	TopologyOps.resync_borders(doc)
	var ib := doc.faces.get_face(TopologyOps.find_border(doc, inst))
	assert_eq(ib.border_offsets[int(ib.loop[0])], Vector2(3, 0))
	assert_true(doc.edges.get_edge(doc.edges.find_between(int(ib.loop[0]), int(ib.loop[1]))).border_authored)
	# and the instance's border vertex actually sits 3 units off its own derived position
	var plain := int(ib.loop[1])
	var tweaked := int(ib.loop[0])
	assert_eq(doc.vertices.get_pos(tweaked) - doc.vertices.get_pos(plain),
		doc.vertices.get_pos(mv) - doc.vertices.get_pos(int(mb.loop[1])))


## An instance Border never records hand edits of its own -- _sync_border_edits clears the derive
## reference every tick, so anything written onto it snaps back to the master's own version.
func test_instance_border_does_not_record_its_own_edits() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	assert_ne(TopologyOps.add_border(doc, fid), -1)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	TopologyOps.resync_borders(doc)
	var ib := doc.faces.get_face(TopologyOps.find_border(doc, inst))
	var bv := int(ib.loop[0])
	var before := doc.vertices.get_pos(bv)
	doc.vertices.set_pos(bv, before + Vector2(5, 5))
	ShapeComponentOps.resync_shape_instances(doc)
	TopologyOps.resync_borders(doc)
	assert_true(ib.border_offsets.is_empty())
	assert_eq(doc.vertices.get_pos(bv), before)


## Hiding an instance shape then minting its Border must not leave the Border visible on its own.
func test_instance_border_minted_hidden_when_the_instance_is_hidden() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	TopologyOps.set_shape_hidden(doc, inst, true)
	assert_ne(TopologyOps.add_border(doc, fid), -1)
	ShapeComponentOps.resync_shape_instances(doc)
	assert_true(doc.faces.get_face(TopologyOps.find_border(doc, inst)).hidden)


## --- Color overrides + lock/reset lifecycle -------------------------------------------------------

func test_record_fill_override_ignored_while_locked_applied_once_unlocked() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8), 2, Color.RED)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	ShapeComponentOps.record_fill_override(doc, [inst], Color.BLUE)
	assert_false(doc.faces.get_face(inst).instance_fill_override)
	ShapeComponentOps.set_shape_instance_unlocked(doc, inst, true)
	ShapeComponentOps.record_fill_override(doc, [inst], Color.BLUE)
	assert_true(doc.faces.get_face(inst).instance_fill_override)
	ShapeComponentOps.resync_shape_instances(doc)
	assert_eq(doc.faces.get_face(inst).fill, Color.BLUE)


func test_record_fill_override_ignored_for_gradient_master_face() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	var stops: Array[FaceGradient.Stop] = []
	doc.faces.set_gradient(fid, FaceGradient.make_default(FaceGradient.Kind.LINEAR, stops, Rect2(Vector2(6, 6), Vector2(4, 4))))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	ShapeComponentOps.set_shape_instance_unlocked(doc, inst, true)
	ShapeComponentOps.record_fill_override(doc, [inst], Color.BLUE)
	assert_false(doc.faces.get_face(inst).instance_fill_override)


func test_lock_clears_fill_override_and_reverts_color_on_resync() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8), 2, Color.RED)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	ShapeComponentOps.set_shape_instance_unlocked(doc, inst, true)
	ShapeComponentOps.record_fill_override(doc, [inst], Color.BLUE)
	ShapeComponentOps.resync_shape_instances(doc)
	assert_eq(doc.faces.get_face(inst).fill, Color.BLUE)
	ShapeComponentOps.set_shape_instance_unlocked(doc, inst, false)
	assert_false(doc.faces.get_face(inst).instance_fill_override)
	ShapeComponentOps.resync_shape_instances(doc)
	assert_eq(doc.faces.get_face(inst).fill, Color.RED)


func test_record_and_clear_vertex_overrides() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	ShapeComponentOps.set_shape_instance_unlocked(doc, inst, true)
	var master_vid := int(doc.faces.get_face(fid).loop[0])
	var inst_vid := int(doc.faces.get_face(inst).instance_vertex_map[master_vid])
	ShapeComponentOps.record_vertex_overrides(doc, [inst_vid], Color.GREEN)
	ShapeComponentOps.resync_shape_instances(doc)
	assert_true(doc.vertices.has_color(inst_vid))
	assert_eq(doc.vertices.get_color(inst_vid), Color.GREEN)
	ShapeComponentOps.clear_vertex_overrides(doc, [inst_vid])
	ShapeComponentOps.resync_shape_instances(doc)
	assert_false(doc.vertices.has_color(inst_vid))  # master vertex was never painted either


func test_vertex_override_ignored_while_locked() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)  # readonly
	var master_vid := int(doc.faces.get_face(fid).loop[0])
	var inst_vid := int(doc.faces.get_face(inst).instance_vertex_map[master_vid])
	ShapeComponentOps.record_vertex_overrides(doc, [inst_vid], Color.GREEN)
	assert_false(doc.faces.get_face(inst).instance_vertex_color_overrides.has(master_vid))


## --- Detach ----------------------------------------------------------------------------------

func test_detach_shape_instance_freezes_geometry_and_stops_sync() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8), 2, Color.RED)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	ShapeComponentOps.detach_shape_instance(doc, inst)
	assert_false(ShapeComponentOps.is_shape_instance(doc, inst))
	assert_eq(doc.faces.get_face(inst).fill, Color.RED)  # frozen at whatever it last resolved to
	doc.faces.set_fill(fid, Color.BLUE)
	for v in doc.faces.get_face(fid).loop:
		doc.vertices.set_pos(int(v), doc.vertices.get_pos(int(v)) + Vector2(50, 0))
	ShapeComponentOps.resync_shape_instances(doc)
	assert_eq(doc.faces.get_face(inst).fill, Color.RED)  # no longer tracks the master at all


## --- Same-layer invariant guards (TopologyOps.move_shape_to_layer / delete_shape gating lives in
## main/editor_shell.gd -- these test the pure ShapeComponentOps predicates that gate them) --------

func test_move_to_layer_guard_predicate_true_for_master_and_instance() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	assert_true(ShapeComponentOps.is_shape_component(doc, fid))
	assert_true(ShapeComponentOps.is_shape_instance(doc, inst))


func test_delete_guard_predicate_nonempty_while_instances_exist() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	ShapeComponentOps.add_shape_instance(doc, fid)
	assert_false(ShapeComponentOps.find_shape_instances(doc, fid).is_empty())


## --- instances_intersecting_vertex_set (backs EditTool drag / editor_shell nudge redirect) -------

func test_instances_intersecting_vertex_set_matches_whole_face() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	var vertex_ids: Array[int] = doc.faces.get_face(inst).instance_vertex_map.values()
	assert_eq(ShapeComponentOps.instances_intersecting_vertex_set(doc, vertex_ids), [inst])


func test_instances_intersecting_vertex_set_matches_partial_subset() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)
	var full: Array = doc.faces.get_face(inst).instance_vertex_map.values()
	var partial: Array[int] = [int(full[0])]
	assert_eq(ShapeComponentOps.instances_intersecting_vertex_set(doc, partial), [inst])


func test_instances_intersecting_vertex_set_matches_both_across_two_instances() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("head")
	var fid := _square(doc, l, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var a := ShapeComponentOps.add_shape_instance(doc, fid)
	var b := ShapeComponentOps.add_shape_instance(doc, fid)
	var combined: Array[int] = []
	for v in doc.faces.get_face(a).instance_vertex_map.values():
		combined.append(int(v))
	for v in doc.faces.get_face(b).instance_vertex_map.values():
		combined.append(int(v))
	assert_has_all(ShapeComponentOps.instances_intersecting_vertex_set(doc, combined), [a, b])


# --- instance_locked_vertices -----------------------------------------------
# The batched form CanvasView._draw_vertices uses instead of asking the three per-vertex predicates
# once per vertex per frame (which made a redraw O(vertices x faces x loop) -- ~8.75ms/frame on a
# 251-vertex asset). It must answer identically to the predicates it replaced, for every vertex.

func _per_vertex_locked(doc: AssetDocument, vid: int) -> bool:
	return not ComponentOps.owning_instance_vertex(doc, vid).is_empty() \
		or not ShapeComponentOps.owning_instance_vertex(doc, vid).is_empty() \
		or ShapeComponentOps.is_instance_border_vertex(doc, vid)


func _assert_agrees(doc: AssetDocument) -> void:
	var batch := ShapeComponentOps.instance_locked_vertices(doc)
	for vid in doc.vertices.ids():
		assert_eq(batch.has(vid), _per_vertex_locked(doc, vid),
			"disagreement on vertex %d" % vid)


func test_locked_vertices_agree_with_the_per_vertex_predicates_shape_instance() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var master := _square(doc, layer, Vector2i(8, 8))
	_assert_agrees(doc)
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	ShapeComponentOps.add_shape_instance(doc, master)
	_assert_agrees(doc)


func test_locked_vertices_agree_with_the_per_vertex_predicates_layer_instance() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("head")
	_square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	ComponentOps.add_instance(doc, master)
	_assert_agrees(doc)


## The case the batch form has to reproduce without a using_vertex walk: a shape INSTANCE's own
## Border, whose vertices are minted fresh by add_border and never enter instance_vertex_map.
func test_locked_vertices_cover_a_shape_instances_border() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var master := _square(doc, layer, Vector2i(8, 8))
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, master)
	TopologyOps.add_border(doc, master)
	ShapeComponentOps.resync_shape_instances(doc)
	TopologyOps.resync_borders(doc)
	var inst_border := TopologyOps.find_border(doc, inst)
	if inst_border != -1:
		var batch := ShapeComponentOps.instance_locked_vertices(doc)
		for vid in doc.faces.get_face(inst_border).loop:
			assert_true(batch.has(int(vid)))
	_assert_agrees(doc)


## A plain document with no components at all locks nothing -- the batch form must not over-report.
func test_locked_vertices_is_empty_without_any_instances() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := _square(doc, layer, Vector2i(8, 8))
	TopologyOps.add_border(doc, fid)
	assert_empty(ShapeComponentOps.instance_locked_vertices(doc))
	_assert_agrees(doc)
