extends "res://tests/framework/test_case.gd"
## ComponentOps: Component master marking, Instance creation, live resync (position/topology/
## sub-layers), flip/offset transform, color-override eligibility + lock/reset lifecycle, detach,
## and the delete-cascade helpers. See .claude/docs/COMPONENTS.md -- this mirrors the Border
## precedent (.claude/docs/BORDER_SHAPES.md) wherever the two overlap.


func _square(doc: AssetDocument, layer: int, center: Vector2i, half: int = 2, fill: Color = Color.RED) -> int:
	return TopologyOps.add_default_shape(doc, center, half, layer, fill)


## --- Eligibility / marking -------------------------------------------------------------------

func test_can_become_component_true_for_plain_layer() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("eye")
	assert_true(ComponentOps.can_become_component(doc, l))


func test_can_become_component_false_once_already_marked() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("eye")
	ComponentOps.set_component_master(doc, l, true)
	assert_false(ComponentOps.can_become_component(doc, l))


func test_can_become_component_false_for_instance_member() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	_square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	assert_false(ComponentOps.can_become_component(doc, inst))


func test_can_become_component_false_when_parent_is_a_master() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("body")
	ComponentOps.set_component_master(doc, master, true)
	var sub := doc.layers.add_sub_layer(master, "eye")
	assert_false(ComponentOps.can_become_component(doc, sub))


func test_can_become_component_false_when_a_child_is_already_a_master() -> void:
	var doc := AssetDocument.new()
	var top := doc.layers.add("body")
	var sub := doc.layers.add_sub_layer(top, "eye")
	ComponentOps.set_component_master(doc, sub, true)
	assert_false(ComponentOps.can_become_component(doc, top))


func test_set_component_master_toggles_on_and_off() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("eye")
	assert_true(ComponentOps.set_component_master(doc, l, true))
	assert_true(ComponentOps.is_component(doc, l))
	assert_true(ComponentOps.set_component_master(doc, l, false))
	assert_false(ComponentOps.is_component(doc, l))


func test_set_component_master_false_refused_while_instances_exist() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	_square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	ComponentOps.add_instance(doc, master)
	assert_false(ComponentOps.set_component_master(doc, master, false))
	assert_true(ComponentOps.is_component(doc, master))


## --- Instance creation -------------------------------------------------------------------------

func test_add_instance_refuses_non_master() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("eye")
	assert_eq(ComponentOps.add_instance(doc, l), -1)


func test_add_instance_refuses_instance_root_as_master() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	_square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	assert_eq(ComponentOps.add_instance(doc, inst), -1)


func test_add_instance_clones_shape_offset_by_default() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := _square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	assert_ne(inst, -1)
	assert_true(ComponentOps.is_instance(doc, inst))
	assert_eq(doc.layers.get_layer(inst).instance_root, inst)
	var inst_faces := doc.faces.ids_in_layer(inst)
	assert_eq(inst_faces.size(), 1)
	var master_f := doc.faces.get_face(fid)
	var inst_f := doc.faces.get_face(inst_faces[0])
	assert_ne(int(inst_f.loop[0]), int(master_f.loop[0]))  # genuinely new vertex ids, not shared
	var mp := doc.vertices.get_pos(int(master_f.loop[0]))
	var ip := doc.vertices.get_pos(int(inst_f.loop[0]))
	assert_lt(ip.distance_to(mp + Vector2(1, 1)), 0.001)  # default offset (1,1)


func test_find_instances_and_is_instance() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	_square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var a := ComponentOps.add_instance(doc, master)
	var b := ComponentOps.add_instance(doc, master)
	var found := ComponentOps.find_instances(doc, master)
	assert_eq(found.size(), 2)
	assert_true(found.has(a))
	assert_true(found.has(b))
	assert_false(ComponentOps.is_instance(doc, master))
	assert_eq(doc.layers.get_layer(master).instance_root, -1)


## --- First-instance directional naming (e.g. "eye L" -> "eye R") --------------------------------

func test_add_instance_plain_name_gets_instance_suffix() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	assert_eq(doc.layers.get_layer(inst).name, "eye instance")


func test_add_instance_first_instance_swaps_directional_word() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye L")
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	assert_eq(doc.layers.get_layer(inst).name, "eye R")


func test_add_instance_swaps_full_word_directions_too() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("arm top")
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	assert_eq(doc.layers.get_layer(inst).name, "arm bottom")


## An explicit LayerData.side tag takes priority over name text: the instance keeps the master's
## own name (no " instance" suffix, icon carries the distinction) and gets the opposite tag.
func test_add_instance_first_instance_with_explicit_side_tag_keeps_name_swaps_tag() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	doc.layers.set_side(master, "left")
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	assert_eq(doc.layers.get_layer(inst).name, "eye")
	assert_eq(doc.layers.get_side(inst), "right")


## Explicit tag wins even when the untagged name would otherwise match the legacy regex.
func test_add_instance_first_instance_explicit_side_tag_ignores_name_text() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("Wing")
	doc.layers.set_side(master, "right")
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	assert_eq(doc.layers.get_layer(inst).name, "Wing")
	assert_eq(doc.layers.get_side(inst), "left")


## Vertical and radial axis tags swap the same way as the horizontal one -- and, unlike
## duplicate_layer, add_instance never flips geometry regardless of axis (see its own doc comment).
func test_add_instance_first_instance_swaps_side_v_and_side_r_without_flipping() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("panel")
	doc.layers.set_side_v(master, "top")
	doc.layers.set_side_r(master, "inner")
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	assert_eq(doc.layers.get_layer(inst).name, "panel")
	assert_eq(doc.layers.get_side_v(inst), "bottom")
	assert_eq(doc.layers.get_side_r(inst), "outer")


## A second instance of the same master can't also be "the opposite" -- falls back to the plain
## "<name> instance" suffix, same as a directionless name would.
func test_add_instance_second_instance_falls_back_to_plain_suffix() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye L")
	ComponentOps.set_component_master(doc, master, true)
	ComponentOps.add_instance(doc, master)
	var second := ComponentOps.add_instance(doc, master)
	assert_eq(doc.layers.get_layer(second).name, "eye L instance")


## "Opposite" only makes sense once even for an explicit tag -- a second instance of a tagged
## master also falls back to the plain "<name> instance" suffix, with no side tag of its own.
func test_add_instance_second_instance_with_explicit_side_tag_falls_back_to_plain_suffix() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	doc.layers.set_side(master, "left")
	ComponentOps.set_component_master(doc, master, true)
	ComponentOps.add_instance(doc, master)
	var second := ComponentOps.add_instance(doc, master)
	assert_eq(doc.layers.get_layer(second).name, "eye instance")
	assert_eq(doc.layers.get_side(second), "")


## --- Live resync ---------------------------------------------------------------------------------

## Moving the WHOLE master as a rigid translation must NOT move its instance -- instance_offset is
## an ABSOLUTE anchor, independent of the master's live position (see
## ComponentOps._transform_point / .claude/docs/COMPONENTS.md's "Moving an instance"). Only the
## master's own SHAPE changing (a reshape, see the next test) or an explicit instance move/nudge
## changes the instance's resolved position.
func test_resync_does_not_follow_pure_master_translation() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := _square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	var inst_fid: int = doc.faces.ids_in_layer(inst)[0]
	var before := doc.vertices.get_pos(int(doc.faces.get_face(inst_fid).loop[0]))
	for v in doc.faces.get_face(fid).loop:
		doc.vertices.set_pos(int(v), doc.vertices.get_pos(int(v)) + Vector2(10, 0))
	ComponentOps.resync_instances(doc)
	var after := doc.vertices.get_pos(int(doc.faces.get_face(inst_fid).loop[0]))
	assert_lt(after.distance_to(before), 0.001)


## A RESHAPE (one vertex moves relative to the rest, changing the shape) DOES propagate, even
## though a pure translation (above) doesn't -- the distinction is translation- vs shape-invariance,
## not "any vertex write reverts."
func test_resync_propagates_a_reshape() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := _square(doc, master, Vector2i(8, 8), 2)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	var moved_vid := int(doc.faces.get_face(fid).loop[0])
	var vmap: Dictionary = doc.layers.get_layer(inst).instance_vertex_map
	var inst_vid := int(vmap[moved_vid])
	var before := doc.vertices.get_pos(inst_vid)
	doc.vertices.set_pos(moved_vid, doc.vertices.get_pos(moved_vid) + Vector2(4, 0))  # stretch just one corner
	ComponentOps.resync_instances(doc)
	var after := doc.vertices.get_pos(inst_vid)
	assert_gt(before.distance_to(after), 0.001)


## A master layer's outline (the face stroke) reaches its layer-level instances, and clearing it clears
## theirs too -- the per-shape Border (a face, cloned for free) used to carry this; a stroke is a property
## and must be synced like pattern_recipe (the Outline merge, .claude/docs/STROKES.md).
func test_resync_mirrors_the_masters_stroke_and_its_removal() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := _square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	var inst_fid: int = doc.faces.ids_in_layer(inst)[0]
	assert_false(doc.faces.get_face(inst_fid).has_stroke())
	doc.faces.set_stroke(fid, 0.5, Color.BLUE, FaceData.StrokeAlign.INSIDE, FaceData.StrokeJoin.ROUND)
	ComponentOps.resync_instances(doc)
	var inst_f := doc.faces.get_face(inst_fid)
	assert_eq(inst_f.stroke_width, 0.5)
	assert_eq(inst_f.stroke_color, Color.BLUE)
	assert_eq(inst_f.stroke_align, FaceData.StrokeAlign.INSIDE)
	assert_eq(inst_f.stroke_join, FaceData.StrokeJoin.ROUND)
	doc.faces.clear_stroke(fid)
	ComponentOps.resync_instances(doc)
	assert_false(doc.faces.get_face(inst_fid).has_stroke())


## Bug regression: an instance's own shape name (FaceData.name, the Layers panel's shape-row custom
## name) must mirror the master's, same as every other non-overridable attribute -- it was silently
## never copied at all before this test was added.
func test_resync_syncs_shape_name_from_master() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := _square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	var inst_fid: int = doc.faces.ids_in_layer(inst)[0]
	assert_eq(doc.faces.get_face(inst_fid).name, "")
	doc.faces.set_name(fid, "iris")
	ComponentOps.resync_instances(doc)
	assert_eq(doc.faces.get_face(inst_fid).name, "iris")


func test_resync_propagates_new_face() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	_square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	assert_eq(doc.faces.ids_in_layer(inst).size(), 1)
	_square(doc, master, Vector2i(20, 20), 1, Color.BLUE)
	ComponentOps.resync_instances(doc)
	assert_eq(doc.faces.ids_in_layer(inst).size(), 2)


func test_resync_propagates_removed_face_and_prunes_override() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := _square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	ComponentOps.set_instance_unlocked(doc, inst, true)
	var inst_fid: int = doc.faces.ids_in_layer(inst)[0]
	ComponentOps.record_overrides(doc, [inst_fid], Color.GREEN)
	var l := doc.layers.get_layer(inst)
	assert_true(l.instance_color_overrides.has(fid))
	TopologyOps.delete_shape(doc, fid)
	ComponentOps.resync_instances(doc)
	assert_true(doc.faces.ids_in_layer(inst).is_empty())
	assert_false(l.instance_color_overrides.has(fid))


func test_resync_propagates_new_master_sub_layer() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("head")
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	assert_true(doc.layers.children_of(inst).is_empty())
	var sub := doc.layers.add_sub_layer(master, "iris")
	_square(doc, sub, Vector2i(8, 8))
	ComponentOps.resync_instances(doc)
	var inst_children := doc.layers.children_of(inst)
	assert_eq(inst_children.size(), 1)
	assert_eq(doc.faces.ids_in_layer(inst_children[0]).size(), 1)


func test_resync_removes_deleted_master_sub_layer() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("head")
	var sub := doc.layers.add_sub_layer(master, "iris")
	_square(doc, sub, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	assert_eq(doc.layers.children_of(inst).size(), 1)
	TopologyOps.delete_layer(doc, sub)
	ComponentOps.resync_instances(doc)
	assert_true(doc.layers.children_of(inst).is_empty())


## --- Self-healing (the "no gating code needed anywhere else" claim) -----------------------------

func test_self_healing_reverts_locked_instance_face_edit() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	_square(doc, master, Vector2i(8, 8), 2, Color.RED)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)  # readonly by default
	var inst_fid: int = doc.faces.ids_in_layer(inst)[0]
	doc.faces.set_fill(inst_fid, Color.BLUE)  # direct mutation, bypassing record_overrides entirely
	ComponentOps.resync_instances(doc)
	assert_eq(doc.faces.get_face(inst_fid).fill, Color.RED)


func test_self_healing_recreates_deleted_instance_face() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	_square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	var inst_fid: int = doc.faces.ids_in_layer(inst)[0]
	doc.faces.remove(inst_fid)
	assert_true(doc.faces.ids_in_layer(inst).is_empty())
	ComponentOps.resync_instances(doc)
	assert_eq(doc.faces.ids_in_layer(inst).size(), 1)


## --- Flip / offset transform ---------------------------------------------------------------------

func test_flip_reverses_face_loop_winding() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := _square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	ComponentOps.set_instance_flip(doc, inst, true)
	ComponentOps.resync_instances(doc)
	var mf := doc.faces.get_face(fid)
	var inst_fid: int = doc.faces.ids_in_layer(inst)[0]
	var inst_f := doc.faces.get_face(inst_fid)
	var vmap: Dictionary = doc.layers.get_layer(inst).instance_vertex_map
	var n := mf.loop.size()
	var expected := PackedInt32Array()
	for i in n:
		expected.append(int(vmap[int(mf.loop[n - 1 - i])]))
	assert_eq(inst_f.loop, expected)


## anchor=(0,0), bbox min=(6,6), min.x+max.x=16 -- resolved = anchor + (local - bbox.min), where
## local.x = 16 - p.x when flipped -- i.e. Vector2(10 - p.x, p.y - 6).
func test_flip_mirrors_vertex_positions_about_master_bbox() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := _square(doc, master, Vector2i(8, 8), 2)  # corners (6,6)-(10,10)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	ComponentOps.set_instance_offset(doc, inst, Vector2.ZERO)
	ComponentOps.set_instance_flip(doc, inst, true)
	ComponentOps.resync_instances(doc)
	var vmap: Dictionary = doc.layers.get_layer(inst).instance_vertex_map
	for v in doc.faces.get_face(fid).loop:
		var mp := doc.vertices.get_pos(int(v))
		var ip := doc.vertices.get_pos(int(vmap[int(v)]))
		assert_lt(ip.distance_to(Vector2(10.0 - mp.x, mp.y - 6.0)), 0.001)


## anchor=(5,-3), bbox min=(6,6) -- resolved = anchor + (p - bbox.min) = Vector2(p.x - 1, p.y - 9).
func test_offset_translates_every_vertex() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := _square(doc, master, Vector2i(8, 8))  # corners (6,6)-(10,10)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	ComponentOps.set_instance_offset(doc, inst, Vector2(5, -3))
	ComponentOps.resync_instances(doc)
	var mf := doc.faces.get_face(fid)
	var inst_f := doc.faces.get_face(doc.faces.ids_in_layer(inst)[0])
	for i in mf.loop.size():
		var mp := doc.vertices.get_pos(int(mf.loop[i]))
		var ip := doc.vertices.get_pos(int(inst_f.loop[i]))
		assert_lt(ip.distance_to(Vector2(mp.x - 1.0, mp.y - 9.0)), 0.001)


## --- Border integration (.claude/docs/BORDER_SHAPES.md composition) -----------------------------

## Composition holds even under the translation-invariant redesign: a pure rigid translation of the
## master (parent face + its own Border, both shift uniformly) leaves the instance's cloned Border
## exactly where it was -- same "doesn't follow pure translation" property as the plain-shape case
## (test_resync_does_not_follow_pure_master_translation), just proven through Border composition.
func test_border_on_master_is_cloned_and_does_not_follow_pure_parent_translation() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := _square(doc, master, Vector2i(8, 8))
	TopologyOps.add_border(doc, fid)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	var inst_faces := doc.faces.ids_in_layer(inst)
	assert_eq(inst_faces.size(), 2)
	var parent_fid := -1
	var border_fid := -1
	for f in inst_faces:
		if doc.faces.get_face(f).border_of != -1:
			border_fid = f
		else:
			parent_fid = f
	assert_ne(border_fid, -1)
	assert_eq(doc.faces.get_face(border_fid).border_of, parent_fid)
	var before: Array[Vector2] = []
	for v in doc.faces.get_face(border_fid).loop:
		before.append(doc.vertices.get_pos(int(v)))
	for v in doc.faces.get_face(fid).loop:
		doc.vertices.set_pos(int(v), doc.vertices.get_pos(int(v)) + Vector2(10, 0))
	TopologyOps.resync_borders(doc)
	ComponentOps.resync_instances(doc)
	var after: Array[Vector2] = []
	for v in doc.faces.get_face(border_fid).loop:
		after.append(doc.vertices.get_pos(int(v)))
	for i in before.size():
		assert_lt(after[i].distance_to(before[i]), 0.001)


## --- Color overrides + lock/reset lifecycle -------------------------------------------------------

func test_record_overrides_ignored_while_locked_applied_once_unlocked() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := _square(doc, master, Vector2i(8, 8), 2, Color.RED)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	var inst_fid: int = doc.faces.ids_in_layer(inst)[0]
	ComponentOps.record_overrides(doc, [inst_fid], Color.BLUE)
	assert_false(doc.layers.get_layer(inst).instance_color_overrides.has(fid))
	ComponentOps.set_instance_unlocked(doc, inst, true)
	ComponentOps.record_overrides(doc, [inst_fid], Color.BLUE)
	assert_eq(doc.layers.get_layer(inst).instance_color_overrides[fid], Color.BLUE)
	ComponentOps.resync_instances(doc)
	assert_eq(doc.faces.get_face(inst_fid).fill, Color.BLUE)


func test_record_overrides_ignored_for_gradient_master_face() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := _square(doc, master, Vector2i(8, 8))
	var stops: Array[FaceGradient.Stop] = []
	doc.faces.set_gradient(fid, FaceGradient.make_default(FaceGradient.Kind.LINEAR, stops, Rect2(Vector2(6, 6), Vector2(4, 4))))
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	ComponentOps.set_instance_unlocked(doc, inst, true)
	var inst_fid: int = doc.faces.ids_in_layer(inst)[0]
	ComponentOps.record_overrides(doc, [inst_fid], Color.BLUE)
	assert_false(doc.layers.get_layer(inst).instance_color_overrides.has(fid))


func test_lock_clears_overrides_and_reverts_colors_on_resync() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	_square(doc, master, Vector2i(8, 8), 2, Color.RED)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	var inst_fid: int = doc.faces.ids_in_layer(inst)[0]
	ComponentOps.set_instance_unlocked(doc, inst, true)
	ComponentOps.record_overrides(doc, [inst_fid], Color.BLUE)
	ComponentOps.resync_instances(doc)
	assert_eq(doc.faces.get_face(inst_fid).fill, Color.BLUE)
	ComponentOps.set_instance_unlocked(doc, inst, false)
	assert_true(doc.layers.get_layer(inst).instance_color_overrides.is_empty())
	ComponentOps.resync_instances(doc)
	assert_eq(doc.faces.get_face(inst_fid).fill, Color.RED)


func test_record_and_clear_vertex_overrides() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := _square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	ComponentOps.set_instance_unlocked(doc, inst, true)
	var master_vid := int(doc.faces.get_face(fid).loop[0])
	var inst_vid := int(doc.layers.get_layer(inst).instance_vertex_map[master_vid])
	ComponentOps.record_vertex_overrides(doc, [inst_vid], Color.GREEN)
	ComponentOps.resync_instances(doc)
	assert_true(doc.vertices.has_color(inst_vid))
	assert_eq(doc.vertices.get_color(inst_vid), Color.GREEN)
	ComponentOps.clear_vertex_overrides(doc, [inst_vid])
	ComponentOps.resync_instances(doc)
	assert_false(doc.vertices.has_color(inst_vid))  # master vertex was never painted either


func test_vertex_override_ignored_while_locked() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := _square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)  # readonly
	var master_vid := int(doc.faces.get_face(fid).loop[0])
	var inst_vid := int(doc.layers.get_layer(inst).instance_vertex_map[master_vid])
	ComponentOps.record_vertex_overrides(doc, [inst_vid], Color.GREEN)
	assert_false(doc.layers.get_layer(inst).instance_vertex_color_overrides.has(master_vid))


## --- Detach ----------------------------------------------------------------------------------

func test_detach_instance_freezes_geometry_and_stops_sync() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := _square(doc, master, Vector2i(8, 8), 2, Color.RED)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	var inst_fid: int = doc.faces.ids_in_layer(inst)[0]
	ComponentOps.detach_instance(doc, inst)
	assert_false(ComponentOps.is_instance(doc, inst))
	assert_eq(doc.faces.get_face(inst_fid).fill, Color.RED)  # frozen at whatever it last resolved to
	doc.faces.set_fill(fid, Color.BLUE)
	for v in doc.faces.get_face(fid).loop:
		doc.vertices.set_pos(int(v), doc.vertices.get_pos(int(v)) + Vector2(50, 0))
	ComponentOps.resync_instances(doc)
	assert_eq(doc.faces.get_face(inst_fid).fill, Color.RED)  # no longer tracks the master at all


## --- Delete-cascade helpers ---------------------------------------------------------------------

func test_masters_removed_by_layer_delete_and_instances_of_any() -> void:
	var doc := AssetDocument.new()
	var body := doc.layers.add("body")
	var eye := doc.layers.add_sub_layer(body, "eye")
	_square(doc, eye, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, eye, true)
	var inst := ComponentOps.add_instance(doc, eye)
	var masters := ComponentOps.masters_removed_by_layer_delete(doc, body)
	assert_eq(masters, [eye])
	assert_eq(ComponentOps.instances_of_any(doc, masters), [inst])


func test_masters_removed_by_layer_delete_empty_when_no_instances() -> void:
	var doc := AssetDocument.new()
	var l := doc.layers.add("plain")
	assert_true(ComponentOps.masters_removed_by_layer_delete(doc, l).is_empty())


## --- instances_intersecting_vertex_set (backs EditTool drag / editor_shell nudge redirect) -------

func test_instances_intersecting_vertex_set_matches_whole_tree() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	_square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	var vertex_ids: Array[int] = doc.layers.get_layer(inst).instance_vertex_map.values()
	assert_eq(ComponentOps.instances_intersecting_vertex_set(doc, vertex_ids), [inst])


func test_instances_intersecting_vertex_set_matches_partial_subset() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	_square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	var full: Array = doc.layers.get_layer(inst).instance_vertex_map.values()
	var partial: Array[int] = [int(full[0])]
	assert_eq(ComponentOps.instances_intersecting_vertex_set(doc, partial), [inst])


func test_instances_intersecting_vertex_set_matches_both_across_two_instances() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	_square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	var a := ComponentOps.add_instance(doc, master)
	var b := ComponentOps.add_instance(doc, master)
	var combined: Array[int] = []
	for v in doc.layers.get_layer(a).instance_vertex_map.values():
		combined.append(int(v))
	for v in doc.layers.get_layer(b).instance_vertex_map.values():
		combined.append(int(v))
	assert_has_all(ComponentOps.instances_intersecting_vertex_set(doc, combined), [a, b])


func test_instances_intersecting_vertex_set_empty_for_unrelated_vertices() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	_square(doc, master, Vector2i(8, 8))
	ComponentOps.set_component_master(doc, master, true)
	ComponentOps.add_instance(doc, master)
	var plain := doc.layers.add("plain")
	var fid := _square(doc, plain, Vector2i(20, 8))
	var vertex_ids: Array[int] = []
	for v in doc.faces.get_face(fid).loop:
		vertex_ids.append(int(v))
	assert_empty(ComponentOps.instances_intersecting_vertex_set(doc, vertex_ids))
