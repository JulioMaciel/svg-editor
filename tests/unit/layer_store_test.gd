extends "res://tests/framework/test_case.gd"
## LayerStore: ordered add, reorder (z-order), rename/visibility, remove, JSON round-trip.


func test_add_appends_in_order() -> void:
	var s := LayerStore.new()
	var a := s.add("Base")
	var b := s.add("Top")
	assert_eq(s.order(), [a, b])
	assert_eq(s.get_layer(a).name, "Base")


func test_default_name() -> void:
	var s := LayerStore.new()
	var a := s.add()
	assert_eq(s.get_layer(a).name, "Layer 1")


func test_reorder_moves_layer() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var b := s.add()
	var c := s.add()
	s.reorder(c, 0)
	assert_eq(s.order(), [c, a, b])


func test_visibility_and_rename() -> void:
	var s := LayerStore.new()
	var a := s.add("X")
	s.rename(a, "Y")
	s.set_visible(a, false)
	assert_eq(s.get_layer(a).name, "Y")
	assert_false(s.is_visible(a))


func test_remove() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var b := s.add()
	s.remove(a)
	assert_eq(s.order(), [b])


func test_json_round_trip() -> void:
	var s := LayerStore.new()
	s.add("Outline")
	s.add("Fill")
	var d := s.to_json()
	var s2 := LayerStore.new()
	s2.from_json(d)
	assert_eq(s2.count(), 2)
	assert_eq(s2.get_layer(s2.order()[0]).name, "Outline")


func test_default_opacity_is_one() -> void:
	var s := LayerStore.new()
	var a := s.add()
	assert_eq(s.get_opacity(a), 1.0)


func test_set_opacity_is_clamped() -> void:
	var s := LayerStore.new()
	var a := s.add()
	s.set_opacity(a, 1.5)
	assert_eq(s.get_opacity(a), 1.0)
	s.set_opacity(a, -0.5)
	assert_eq(s.get_opacity(a), 0.0)
	s.set_opacity(a, 0.4)
	assert_eq(s.get_opacity(a), 0.4)


func test_color_tag_default_none_then_set_and_clear() -> void:
	var s := LayerStore.new()
	var a := s.add()
	assert_false(s.has_color_tag(a))
	s.set_color_tag(a, Color(1.0, 0.0, 0.0, 1.0))
	assert_true(s.has_color_tag(a))
	assert_eq(s.get_color_tag(a), Color(1.0, 0.0, 0.0, 1.0))
	s.set_color_tag(a, Color(0, 0, 0, 0))
	assert_false(s.has_color_tag(a))


func test_get_opacity_and_color_tag_default_for_missing_layer() -> void:
	var s := LayerStore.new()
	assert_eq(s.get_opacity(999), 1.0)
	assert_eq(s.get_color_tag(999), Color(0, 0, 0, 0))


func test_side_default_empty_then_set() -> void:
	var s := LayerStore.new()
	var a := s.add()
	assert_eq(s.get_side(a), "")
	s.set_side(a, "left")
	assert_eq(s.get_side(a), "left")


func test_side_v_and_side_r_default_empty_then_set() -> void:
	var s := LayerStore.new()
	var a := s.add()
	assert_eq(s.get_side_v(a), "")
	assert_eq(s.get_side_r(a), "")
	s.set_side_v(a, "top")
	s.set_side_r(a, "inner")
	assert_eq(s.get_side_v(a), "top")
	assert_eq(s.get_side_r(a), "inner")


func test_get_side_default_for_missing_layer() -> void:
	var s := LayerStore.new()
	assert_eq(s.get_side(999), "")
	assert_eq(s.get_side_v(999), "")
	assert_eq(s.get_side_r(999), "")


func test_json_round_trip_includes_opacity_and_color_tag() -> void:
	var s := LayerStore.new()
	var a := s.add("Outline")
	s.set_opacity(a, 0.5)
	s.set_color_tag(a, Color(0.0, 1.0, 0.0, 1.0))
	var d := s.to_json()
	var s2 := LayerStore.new()
	s2.from_json(d)
	var id := s2.order()[0]
	assert_eq(s2.get_opacity(id), 0.5)
	assert_eq(s2.get_color_tag(id), Color(0.0, 1.0, 0.0, 1.0))


func test_json_from_json_defaults_opacity_and_tag_when_absent() -> void:
	var s := LayerStore.new()
	s.from_json({"next_id": 1, "order": [{"id": 0, "name": "Old", "visible": true, "locked": false}]})
	assert_eq(s.get_opacity(0), 1.0)
	assert_false(s.has_color_tag(0))
	assert_eq(s.get_side(0), "")


func test_json_round_trip_includes_side() -> void:
	var s := LayerStore.new()
	var a := s.add("eye")
	s.set_side(a, "right")
	var d := s.to_json()
	var s2 := LayerStore.new()
	s2.from_json(d)
	var id := s2.order()[0]
	assert_eq(s2.get_side(id), "right")


func test_json_round_trip_includes_side_v_and_side_r() -> void:
	var s := LayerStore.new()
	var a := s.add("roof")
	s.set_side_v(a, "top")
	s.set_side_r(a, "outer")
	var d := s.to_json()
	var s2 := LayerStore.new()
	s2.from_json(d)
	var id := s2.order()[0]
	assert_eq(s2.get_side_v(id), "top")
	assert_eq(s2.get_side_r(id), "outer")


func test_force_children_names_default_false_then_set() -> void:
	var s := LayerStore.new()
	var a := s.add()
	assert_false(s.get_force_children_names(a))
	s.set_force_children_names(a, true)
	assert_true(s.get_force_children_names(a))


func test_json_round_trip_includes_force_children_names() -> void:
	var s := LayerStore.new()
	var a := s.add("Arm")
	s.set_force_children_names(a, true)
	var d := s.to_json()
	var s2 := LayerStore.new()
	s2.from_json(d)
	var id := s2.order()[0]
	assert_true(s2.get_force_children_names(id))


func test_add_sub_layer_inserts_directly_above_parent() -> void:
	var s := LayerStore.new()
	var a := s.add("A")
	var b := s.add("B")
	var sub := s.add_sub_layer(a, "Sub")
	assert_eq(s.order(), [a, sub, b])
	assert_eq(s.get_layer(sub).parent_id, a)
	assert_true(s.is_sub_layer(sub))
	assert_false(s.is_sub_layer(a))


func test_add_sub_layer_default_name() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var sub := s.add_sub_layer(a)
	assert_eq(s.get_layer(sub).name, "Layer 2")


func test_add_sub_layer_rejects_unknown_parent() -> void:
	var s := LayerStore.new()
	assert_eq(s.add_sub_layer(999), -1)


## One level only -- a sub-layer can't itself become a parent.
func test_add_sub_layer_rejects_nesting_under_a_sub_layer() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var sub := s.add_sub_layer(a)
	assert_eq(s.add_sub_layer(sub), -1)


func test_children_of_returns_direct_sub_layers_in_z_order() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var sub1 := s.add_sub_layer(a)
	var sub2 := s.add_sub_layer(a)  # inserted above a, so above sub1 too -- z-order [a, sub1, sub2]
	assert_eq(s.children_of(a), [sub1, sub2])
	assert_eq(s.children_of(sub1), [])


## --- Sub-layer Z-index: its position in the whole layer stack (1 = bottom) ------------------------

func test_stack_z_is_the_position_in_the_whole_stack_bottom_first() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var sub1 := s.add_sub_layer(a)
	var b := s.add()
	var sub2 := s.add_sub_layer(b)  # order: [a, sub1, b, sub2]
	assert_eq([s.stack_z(sub1), s.stack_z(sub2)], [2, 4])


func test_stack_z_is_zero_for_a_top_level_layer_and_an_unknown_id() -> void:
	var s := LayerStore.new()
	var a := s.add()
	s.add_sub_layer(a)
	for id in [a, 999]:
		assert_eq(s.stack_z(id), 0)


## An only child has no siblings, but still ranks against every layer -- the case a sibling-only rank refused.
func test_set_stack_z_works_on_an_only_child() -> void:
	var s := LayerStore.new()
	var imported := s.add()
	var belt := s.add()
	var robe := s.add()
	var borded := s.add_sub_layer(robe)  # order: [imported, belt, robe, borded]
	assert_true(s.can_set_stack_z(borded, 2))
	assert_true(s.set_stack_z(borded, 2))
	assert_eq(s.order(), [imported, borded, belt, robe] as Array[int])
	assert_eq(s.stack_z(borded), 2)
	assert_eq(s.children_of(robe), [borded] as Array[int])  # still robe's sub-layer


func test_set_stack_z_can_go_to_the_very_bottom_and_top() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var sub := s.add_sub_layer(a)
	var b := s.add()
	assert_true(s.set_stack_z(sub, 1))
	assert_eq(s.order(), [sub, a, b] as Array[int])
	assert_true(s.set_stack_z(sub, 3))
	assert_eq(s.order(), [a, b, sub] as Array[int])


func test_set_stack_z_refuses_what_changes_nothing() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var sub := s.add_sub_layer(a)
	var order_before := s.order()
	assert_false(s.set_stack_z(sub, 2))   # already there
	assert_false(s.set_stack_z(sub, 0))   # below the range
	assert_false(s.set_stack_z(sub, 3))   # above the range
	assert_false(s.set_stack_z(a, 1))     # a top-level layer has no z-index
	assert_false(s.set_stack_z(999, 1))   # unknown id
	assert_eq(s.order(), order_before)
	assert_true(s.can_set_stack_z(sub, 1))


## A z-indexed order is stored data: it round-trips instead of being "repaired" back under its parent.
func test_a_z_indexed_sub_layer_survives_a_json_round_trip() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var sub := s.add_sub_layer(a)
	var b := s.add()
	s.set_stack_z(sub, 1)
	var s2 := LayerStore.new()
	s2.from_json(s.to_json())
	assert_eq(s2.order(), [sub, a, b] as Array[int])
	assert_eq(s2.children_of(a), [sub] as Array[int])


## A displaced sub-layer leaves its parent's drag alone, and a new sibling still lands in the parent's region.
func test_a_z_indexed_out_sub_layer_stays_put_when_its_parent_is_dragged() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var in_block := s.add_sub_layer(a)
	var out := s.add_sub_layer(a)
	var b := s.add()  # order: [a, in_block, out, b]
	s.set_stack_z(out, 4)  # [a, in_block, b, out]
	s.reorder(a, 4)        # the A family moves up as a unit: A + the sub-layer still in its region
	assert_eq(s.order(), [b, out, a, in_block] as Array[int])
	var fresh := s.add_sub_layer(a)  # lands on top of A's own region, not above the displaced one
	assert_eq(s.order(), [b, out, a, in_block, fresh] as Array[int])


## The region a drag-reorder or "Bring forward" works in: a sub-layer that was z-indexed away comes back to
## its parent's region the next time it is reordered there.
func test_reorder_brings_a_z_indexed_out_sub_layer_back_into_its_region() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var sub := s.add_sub_layer(a)
	var b := s.add()
	s.set_stack_z(sub, 3)  # [a, b, sub]
	s.reorder(sub, 99)
	assert_eq(s.order(), [a, sub, b] as Array[int])


func test_new_layer_defaults_to_top_level() -> void:
	var s := LayerStore.new()
	var a := s.add()
	assert_eq(s.get_layer(a).parent_id, -1)
	assert_false(s.is_sub_layer(a))


func test_set_parent_turns_a_top_level_layer_into_a_sub_layer() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var b := s.add()  # order: [a, b]
	assert_true(s.set_parent(b, a))
	assert_eq(s.get_layer(b).parent_id, a)
	assert_eq(s.children_of(a), [b])
	assert_eq(s.order(), [a, b])


func test_set_parent_moves_an_existing_sub_layer_to_a_different_parent() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var sub := s.add_sub_layer(a)
	var c := s.add()  # order: [a, sub, c]
	assert_true(s.set_parent(sub, c))
	assert_eq(s.get_layer(sub).parent_id, c)
	assert_eq(s.children_of(a), [])
	assert_eq(s.children_of(c), [sub])
	assert_eq(s.order(), [a, c, sub])


func test_set_parent_rejects_self_and_unknown_ids() -> void:
	var s := LayerStore.new()
	var a := s.add()
	assert_false(s.set_parent(a, a))
	assert_false(s.set_parent(a, 999))
	assert_false(s.set_parent(999, a))


func test_set_parent_rejects_a_sub_layer_destination() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var sub := s.add_sub_layer(a)
	var b := s.add()
	assert_false(s.set_parent(b, sub))


func test_set_parent_rejects_a_source_that_has_its_own_children() -> void:
	var s := LayerStore.new()
	var a := s.add()
	s.add_sub_layer(a)  # a now has a child, can't be nested itself
	var b := s.add()
	assert_false(s.set_parent(a, b))


func test_set_parent_no_op_when_already_that_parent() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var sub := s.add_sub_layer(a)
	assert_false(s.set_parent(sub, a))


## "To root" (-1): the sub-layer becomes a top-level layer.
func test_set_parent_to_root_un_nests_a_sub_layer() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var sub := s.add_sub_layer(a)
	assert_true(s.set_parent(sub, -1))
	assert_eq(s.get_layer(sub).parent_id, -1)
	assert_false(s.is_sub_layer(sub))
	assert_eq(s.children_of(a), [])


## It lands directly above the family it leaves, so every family stays contiguous and no layer outside
## that family changes its paint position. The family's former topmost child does not move at all.
func test_set_parent_to_root_lands_directly_above_its_former_family() -> void:
	var s := LayerStore.new()
	var below := s.add()
	var a := s.add()
	var low := s.add_sub_layer(a)
	var mid := s.add_sub_layer(a)
	var high := s.add_sub_layer(a)
	var above := s.add()  # order: [below, a, low, mid, high, above]
	assert_true(s.set_parent(mid, -1))
	assert_eq(s.order(), [below, a, low, high, mid, above] as Array[int])
	assert_eq(s.children_of(a), [low, high] as Array[int])
	assert_true(s.set_parent(high, -1))  # the topmost child: its flat position is unchanged
	assert_eq(s.order(), [below, a, low, high, mid, above] as Array[int])
	assert_true(s.set_parent(low, -1))  # the last child out: lands right after its parent
	assert_eq(s.order(), [below, a, low, high, mid, above] as Array[int])


func test_set_parent_to_root_refuses_a_top_level_layer() -> void:
	var s := LayerStore.new()
	var a := s.add()
	s.add_sub_layer(a)
	var b := s.add()
	assert_false(s.set_parent(b, -1))
	assert_false(s.set_parent(a, -1))  # has its own children, and is already top level
	assert_false(s.set_parent(999, -1))
	assert_false(s.set_parent(-1, -1))


## The ONE legality rule `set_parent` refuses by -- the Layers panel's Move menu enables entries on it.
func test_can_set_parent_matches_what_set_parent_does() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var sub := s.add_sub_layer(a)
	var b := s.add()
	var c := s.add()
	assert_true(s.can_set_parent(b, a))      # a plain layer under another
	assert_true(s.can_set_parent(sub, c))    # a sub-layer to a different parent
	assert_true(s.can_set_parent(sub, -1))   # a sub-layer to root
	assert_false(s.can_set_parent(b, -1))    # already top level
	assert_false(s.can_set_parent(sub, a))   # already there
	assert_false(s.can_set_parent(b, sub))   # a sub-layer cannot hold layers
	assert_false(s.can_set_parent(a, b))     # a has children of its own
	assert_false(s.can_set_parent(b, b))
	assert_false(s.can_set_parent(b, 999))
	assert_false(s.can_set_parent(999, a))
	for id in s.order():
		for to in [-1, a, b, c, sub, 999]:
			var probe := LayerStore.new()
			probe.from_json(s.to_json())
			assert_eq(probe.set_parent(id, to), s.can_set_parent(id, to), "%d -> %d" % [id, to])


func test_json_round_trip_includes_parent_id() -> void:
	var s := LayerStore.new()
	var a := s.add("Base")
	var sub := s.add_sub_layer(a, "Sub")
	var d := s.to_json()
	var s2 := LayerStore.new()
	s2.from_json(d)
	assert_eq(s2.get_layer(sub).parent_id, a)
	assert_true(s2.is_sub_layer(sub))


## Reorder is family-aware -- see LayerStore.reorder's own doc comment for why (a plain drag used
## to be able to desync paint order from what the Layers panel's tree display implied).
func test_reorder_sub_layer_confined_to_own_parent_block() -> void:
	var s := LayerStore.new()
	var a := s.add("A")
	var sub1 := s.add_sub_layer(a, "Sub1")
	var sub2 := s.add_sub_layer(a, "Sub2")  # order: [a, sub1, sub2]
	var b := s.add("B")
	s.reorder(sub2, 0)  # try to drag sub2 below its own parent -- should clamp inside the block
	assert_eq(s.order(), [a, sub2, sub1, b])
	s.reorder(sub2, 99)  # try to drag sub2 past B -- should clamp to the block's top
	assert_eq(s.order(), [a, sub1, sub2, b])


func test_reorder_top_level_layer_carries_its_children() -> void:
	var s := LayerStore.new()
	var a := s.add("A")
	var sub := s.add_sub_layer(a, "Sub")  # order: [a, sub]
	var b := s.add("B")
	s.reorder(a, 3)  # drag the A family above B
	assert_eq(s.order(), [b, a, sub])


func test_reorder_cannot_split_another_family() -> void:
	var s := LayerStore.new()
	var a := s.add("A")
	var sub := s.add_sub_layer(a, "Sub")  # order: [a, sub]
	var b := s.add("B")
	s.reorder(b, 1)  # try to drop B between A and its own sub-layer -- must snap outside
	assert_eq(s.order(), [b, a, sub])


## Hiding/locking a parent cascades to its sub-layers WITHOUT touching either sub-layer's own
## stored flag -- re-showing the parent restores each child's independent state.
func test_is_visible_cascades_from_hidden_parent() -> void:
	var s := LayerStore.new()
	var a := s.add("A")
	var sub := s.add_sub_layer(a, "Sub")
	assert_true(s.is_visible(sub))
	s.set_visible(a, false)
	assert_false(s.is_visible(sub))
	assert_true(s.get_layer(sub).visible)  # own flag untouched
	s.set_visible(a, true)
	assert_true(s.is_visible(sub))  # restored


func test_is_visible_still_false_when_sub_layer_itself_is_hidden() -> void:
	var s := LayerStore.new()
	var a := s.add("A")
	var sub := s.add_sub_layer(a, "Sub")
	s.set_visible(sub, false)
	assert_false(s.is_visible(sub))
	assert_true(s.is_visible(a))  # parent unaffected


func test_is_locked_cascades_from_locked_parent() -> void:
	var s := LayerStore.new()
	var a := s.add("A")
	var sub := s.add_sub_layer(a, "Sub")
	assert_false(s.is_locked(sub))
	s.set_locked(a, true)
	assert_true(s.is_locked(sub))
	assert_false(s.get_layer(sub).locked)  # own flag untouched


## Component/Instance fields (see .claude/docs/COMPONENTS.md) round-trip through LayerData's own
## to_json/from_json, the same choke point LayerStore's own JSON already funnels through.
func test_json_round_trip_includes_component_and_instance_fields() -> void:
	var s := LayerStore.new()
	var master := s.add("eye")
	s.get_layer(master).component_master = true
	var inst := s.add("eye instance")
	var l := s.get_layer(inst)
	l.instance_of = master
	l.instance_root = inst
	l.instance_offset = Vector2(3, -2)
	l.instance_flip_h = true
	l.instance_unlocked = true
	l.instance_layer_map = {master: inst}
	l.instance_vertex_map = {10: 20}
	l.instance_edge_map = {11: 21}
	l.instance_face_map = {12: 22}
	l.instance_color_overrides = {12: Color.RED}
	l.instance_vertex_color_overrides = {10: Color.BLUE}
	var d := s.to_json()
	var s2 := LayerStore.new()
	s2.from_json(d)
	assert_true(s2.get_layer(master).component_master)
	var l2 := s2.get_layer(inst)
	assert_eq(l2.instance_of, master)
	assert_eq(l2.instance_root, inst)
	assert_eq(l2.instance_offset, Vector2(3, -2))
	assert_true(l2.instance_flip_h)
	assert_true(l2.instance_unlocked)
	assert_eq(int(l2.instance_layer_map[master]), inst)
	assert_eq(int(l2.instance_vertex_map[10]), 20)
	assert_eq(int(l2.instance_edge_map[11]), 21)
	assert_eq(int(l2.instance_face_map[12]), 22)
	assert_eq(l2.instance_color_overrides[12], Color.RED)
	assert_eq(l2.instance_vertex_color_overrides[10], Color.BLUE)


## A plain layer with none of the fields touched omits every Component/Instance key entirely
## (sparse, same convention part_of/gradient already use) -- verified via a fresh default-field
## round trip rather than inspecting to_json()'s dict directly, so this stays robust to key renames.
func test_json_round_trip_plain_layer_has_no_component_instance_state() -> void:
	var s := LayerStore.new()
	var a := s.add("plain")
	var d := s.to_json()
	var s2 := LayerStore.new()
	s2.from_json(d)
	var l2 := s2.get_layer(a)
	assert_false(l2.component_master)
	assert_eq(l2.instance_of, -1)
	assert_eq(l2.instance_root, -1)


func test_outline_recipe_is_sparse_and_round_trips() -> void:
	var l := LayerData.new(0, "Arm")
	var d := l.to_json()
	assert_false(d.has("outline_width_cells"))
	assert_false(d.has("outline_color"))
	assert_eq(l.outline.rings[0].width_cells, 0.3)
	assert_eq(l.outline.rings[0].color, Color("0a0906"))
	assert_eq(LayerData.from_json(d).outline.rings[0].width_cells, 0.3)
	assert_eq(LayerData.from_json(d).outline.rings[0].color, Color("0a0906"))
	l.outline.rings[0].width_cells = 0.25
	l.outline.rings[0].color = Color.YELLOW
	var l2 := LayerData.from_json(l.to_json())
	assert_eq(l2.outline.rings[0].width_cells, 0.25)
	assert_eq(l2.outline.rings[0].color, Color.YELLOW)


func _two_cycle_json() -> Dictionary:
	return {"next_id": 2, "order": [
		{"id": 0, "name": "A", "parent_id": 1},
		{"id": 1, "name": "B", "parent_id": 0},
	]}


func test_from_json_breaks_a_parent_cycle() -> void:
	var s := LayerStore.new()
	s.from_json(_two_cycle_json())
	assert_true(s.is_visible(0), "the walk up ends instead of recursing forever")
	assert_false(s.is_locked(1))
	assert_eq(s.get_layer(0).parent_id == -1 or s.get_layer(1).parent_id == -1, true)


func test_from_json_roots_a_self_parent() -> void:
	var s := LayerStore.new()
	s.from_json({"next_id": 1, "order": [{"id": 0, "name": "A", "parent_id": 0}]})
	assert_eq(s.get_layer(0).parent_id, -1)


func test_valid_parent_chain_is_untouched() -> void:
	var s := LayerStore.new()
	s.from_json({"next_id": 2, "order": [
		{"id": 0, "name": "A", "parent_id": -1},
		{"id": 1, "name": "B", "parent_id": 0},
	]})
	assert_eq(s.get_layer(1).parent_id, 0)
	assert_eq(s.break_parent_cycles(), 0)
