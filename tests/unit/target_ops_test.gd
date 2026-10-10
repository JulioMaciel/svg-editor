extends "res://tests/framework/test_case.gd"
## TargetOps: the ops that act around one picked target shape -- the panel text per op, the plan that
## drives both the panel's report and the commit, and apply. See .claude/docs/TARGET_PICK.md. Grow's own
## geometry is covered by shape_grow_test.gd; this pins what the target layer adds on top of it.

const KEEP := false
const DELETE := true

## One vertex per cell position, shared by every shape that names it.
var _at: Dictionary[Vector2, int] = {}


func before_test() -> void:
	_at.clear()


func _v(doc: AssetDocument, p: Vector2) -> int:
	if not _at.has(p):
		_at[p] = doc.vertices.add(p)
	return _at[p]


func _square(doc: AssetDocument, layer: int, x0: float, y0: float = 0.0, s: float = 4.0) -> int:
	var ids := PackedInt32Array()
	for p in PackedVector2Array([Vector2(x0, y0), Vector2(x0 + s, y0), Vector2(x0 + s, y0 + s), Vector2(x0, y0 + s)]):
		ids.append(_v(doc, p))
	for i in ids.size():
		TopologyOps.connect_vertices(doc, ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.BROWN)


func _plan(doc: AssetDocument, faces: Array[int], target: int, option: bool = KEEP) -> Dictionary:
	return TargetOps.plan(TargetOps.Op.GROW, doc, faces, [] as Array[int], target, option)


func test_spec_names_every_row_of_the_grow_panel() -> void:
	var s := TargetOps.spec(TargetOps.Op.GROW)
	assert_eq(s["title"], "Grow")
	assert_eq(s["target"], "Grows")
	assert_eq(s["others"], "Over")
	assert_eq(s["option"], "Also delete the others")
	assert_false(String(s["hint"]).is_empty())
	assert_empty(TargetOps.spec(-1))


func test_a_missing_document_is_a_refusal() -> void:
	var p := _plan(null, [] as Array[int], -1)
	assert_ne(p["refusal"], "")
	assert_false(p["guide"])


func test_without_a_target_the_plan_is_guidance_and_apply_stays_off() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	var p := _plan(doc, [a, b] as Array[int], -1)
	assert_eq(p["refusal"], "Pick the shape that grows")
	assert_true(p["guide"], "a missing step, not an error")
	assert_eq(p["others"], [a, b] as Array[int], "with no target every selected shape is an other")
	assert_eq(TargetOps.apply(doc, p), -1)


func test_a_target_whose_shape_is_gone_is_guidance_too() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var p := _plan(doc, [a] as Array[int], 99)
	assert_eq(p["refusal"], "Pick the shape that grows")
	assert_true(p["guide"])


func test_without_other_shapes_the_plan_asks_for_them() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var p := _plan(doc, [a] as Array[int], a)
	assert_eq(p["refusal"], "Select the shapes it grows over")
	assert_true(p["guide"])
	assert_empty(p["others"])


## The keeper is the TARGET: a is the lower id and listed first, yet picking b makes b the one that grows.
func test_the_target_is_the_keeper_whatever_the_selection_order() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	var p := _plan(doc, [a, b] as Array[int], b)
	assert_eq(p["refusal"], "")
	assert_false(p["guide"])
	assert_eq(p["raw"]["keep"], b)
	assert_eq(p["others"], [a] as Array[int])
	assert_eq(TargetOps.apply(doc, p), b)
	assert_eq(doc.faces.get_face(b).loop.size(), 6, "b grew over a")
	assert_eq(doc.faces.get_face(a).loop.size(), 4)


func test_the_target_is_never_one_of_its_own_others() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	var p := _plan(doc, [b, a, b] as Array[int], a)
	assert_eq(p["others"], [b] as Array[int], "the picked shape is left out, each other shape counts once")
	var q := _plan(doc, [a, b] as Array[int], a)
	assert_eq(q["others"], [b] as Array[int])


## The selection is the OTHER shapes, so a target that is not selected still takes part.
func test_a_target_outside_the_selection_still_takes_part() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	var p := _plan(doc, [b] as Array[int], a)
	assert_eq(p["refusal"], "")
	assert_eq(TargetOps.apply(doc, p), a)
	assert_eq(doc.faces.get_face(a).loop.size(), 6)


## Grow counts SHAPES: a part of the target's own compound in the selection is the target, not another shape.
func test_a_part_of_the_target_in_the_selection_is_not_another_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	var n := _square(doc, layer, 8.0)
	doc.faces.get_face(b).part_of = a
	var p := _plan(doc, [b, n] as Array[int], a)
	assert_eq(p["refusal"], "")
	assert_eq(p["others"], [n] as Array[int])
	assert_contains(p["info"], "grows over 1 shape(s)")
	assert_eq(TargetOps.apply(doc, p), a)
	assert_false(doc.faces.has(b), "the compound's part is absorbed")
	assert_eq(doc.faces.get_face(a).loop.size(), 8)


func test_the_report_counts_the_shapes_and_the_seams() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	var c := _square(doc, layer, 8.0)
	var p := _plan(doc, [b, c] as Array[int], a)
	assert_eq(p["refusal"], "")
	assert_eq(p["info"], "grows over 2 shape(s), 2 seam(s)")


## A real refusal is not guidance, and it names the shape by its own name where it has one.
func test_a_real_refusal_is_not_guidance_and_names_the_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var far := _square(doc, layer, 40.0)
	doc.faces.get_face(far).name = "Hat"
	var p := _plan(doc, [far] as Array[int], a)
	assert_false(p["guide"])
	assert_contains(p["refusal"], "'Hat' shares no vertex or position")
	assert_eq(TargetOps.apply(doc, p), -1)
	assert_eq(doc.faces.get_face(a).loop.size(), 4, "a refused plan mutates nothing")


## The delete flag is part of the plan: keep mode refuses a shape on another layer, delete mode takes it.
func test_the_delete_flag_is_part_of_the_plan() -> void:
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var a := _square(doc, bottom, 0.0)
	var b := _square(doc, top, 4.0)
	var keep := _plan(doc, [b] as Array[int], a, KEEP)
	assert_contains(keep["refusal"], "another layer")
	var gone := _plan(doc, [b] as Array[int], a, DELETE)
	assert_eq(gone["refusal"], "")
	assert_eq(TargetOps.apply(doc, gone), a)
	assert_false(doc.faces.has(b), "delete mode removes the shape it grew over")


func test_named_swaps_ids_for_names_and_keeps_an_unnamed_id() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	doc.faces.get_face(a).name = "Body"
	var text := "f%d and f%d overlap, v%d" % [a, b, a]
	assert_eq(TargetOps.named(doc, text), "'Body' and f%d overlap, v%d" % [b, a])
	assert_eq(TargetOps.named(doc, "no ids here"), "no ids here")


# --- Hull: wraps the target and the selection, painted like the target ---------------------------------

func _hull_plan(doc: AssetDocument, faces: Array[int], target: int, delete_originals: bool = DELETE) -> Dictionary:
	return TargetOps.plan(TargetOps.Op.HULL, doc, faces, [] as Array[int], target, delete_originals)


func test_spec_names_every_row_of_the_hull_panel() -> void:
	var s := TargetOps.spec(TargetOps.Op.HULL)
	assert_eq(s["title"], "Hull")
	assert_eq(s["target"], "Paint from")
	assert_eq(s["others"], "Wraps")
	assert_eq(s["option"], "Delete the originals")
	assert_false(String(s["hint"]).is_empty())


func test_hull_without_a_target_or_others_is_guidance() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 20.0)
	var none := _hull_plan(doc, [a, b] as Array[int], -1)
	assert_eq(none["refusal"], "Pick the shape the hull takes its paint from")
	assert_true(none["guide"])
	var alone := _hull_plan(doc, [a] as Array[int], a)
	assert_eq(alone["refusal"], "Select the shapes to wrap")
	assert_true(alone["guide"])
	assert_eq(TargetOps.apply(doc, none), -1)


func test_hull_plan_reports_what_it_wraps_and_how_the_mode_reads() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 20.0)
	var c := _square(doc, layer, 40.0)
	var del := _hull_plan(doc, [b, c] as Array[int], a, DELETE)
	assert_eq(del["refusal"], "")
	assert_eq(del["info"], "wraps 3 shape(s) in all; they are replaced")
	var keep := _hull_plan(doc, [b, c] as Array[int], a, KEEP)
	assert_eq(keep["info"], "wraps 3 shape(s) in all; they stay in front of it")
	assert_eq(del["others"], [b, c] as Array[int])


func test_hull_plan_counts_an_ineligible_other_as_skipped() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 20.0)
	var master := _square(doc, layer, 40.0)
	doc.faces.get_face(master).component_master = true
	var p := _hull_plan(doc, [b, master] as Array[int], a, KEEP)
	assert_eq(p["refusal"], "")
	assert_contains(p["info"], "wraps 2 shape(s)")
	assert_contains(p["info"], "1 skipped")


func test_hull_refusal_is_named_and_not_guidance() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 20.0)
	doc.faces.get_face(b).name = "Hat"
	doc.faces.get_face(b).component_master = true
	var p := _hull_plan(doc, [a] as Array[int], b)
	assert_false(p["guide"])
	assert_contains(p["refusal"], "can't be hulled")
	assert_eq(TargetOps.apply(doc, p), -1)
	assert_eq(doc.faces.size(), 2, "a refused plan mutates nothing")


func test_hull_apply_takes_the_targets_paint_and_returns_the_new_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 20.0)
	doc.faces.get_face(a).fill = Color.RED
	doc.faces.get_face(b).fill = Color.BLUE
	var p := _hull_plan(doc, [a] as Array[int], b)
	var nfid := TargetOps.apply(doc, p)
	assert_ne(nfid, -1)
	assert_eq(doc.faces.get_face(nfid).fill, Color.BLUE, "the target's paint, though it is not the selection")
	assert_false(doc.faces.has(a) or doc.faces.has(b))
	var kept := _hull_plan(doc, [] as Array[int], nfid, KEEP)
	assert_eq(kept["refusal"], "Select the shapes to wrap")


# --- Bridge: the two shapes the picked corners sit on; the target keeps ----------------------------------

## Two 4x4 squares 2 cells apart on their own vertices; returns [face a, face b, then the 4 gap corners].
func _bridge_pair(doc: AssetDocument, layer: int) -> Array[int]:
	var out: Array[int] = []
	var corners: Array[int] = []
	for x0: float in [0.0, 6.0]:
		var ids := PackedInt32Array()
		for p: Vector2 in [Vector2(x0, 0), Vector2(x0 + 4, 0), Vector2(x0 + 4, 4), Vector2(x0, 4)]:
			ids.append(doc.vertices.add(p))
		for i in 4:
			TopologyOps.connect_vertices(doc, ids[i], ids[(i + 1) % 4], layer)
		out.append(doc.faces.add(ids, layer, Color.BROWN))
		corners.append(ids[1] if x0 == 0.0 else ids[0])
		corners.append(ids[2] if x0 == 0.0 else ids[3])
	out.append_array(corners)
	return out


func _bridge_plan(doc: AssetDocument, verts: Array[int], target: int) -> Dictionary:
	return TargetOps.plan(TargetOps.Op.BRIDGE, doc, [] as Array[int], verts, target, false)


func test_spec_names_every_row_of_the_bridge_panel() -> void:
	var s := TargetOps.spec(TargetOps.Op.BRIDGE)
	assert_eq(s["title"], "Bridge")
	assert_eq(s["target"], "Keeps")
	assert_eq(s["others"], "Joins")
	assert_eq(s["option"], "", "Bridge has no option")
	assert_false(String(s["hint"]).is_empty())


## Before a target is picked a LEGAL bridge asks for one (dim), and a real geometry refusal shows at once.
func test_bridge_without_a_target_is_guidance_when_the_geometry_is_legal() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var s := _bridge_pair(doc, layer)
	var verts: Array[int] = [s[2], s[3], s[4], s[5]]
	var p := _bridge_plan(doc, verts, -1)
	assert_eq(p["refusal"], "Pick the shape that keeps its name and paint")
	assert_true(p["guide"])
	assert_eq(p["others"], [s[0], s[1]] as Array[int], "both shapes are still in play")
	assert_eq(TargetOps.apply(doc, p), -1)


func test_bridge_structural_refusal_is_not_guidance() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var s := _bridge_pair(doc, layer)
	var p := _bridge_plan(doc, [s[2], s[3], s[4]] as Array[int], s[0])
	assert_false(p["guide"])
	assert_contains(p["refusal"], "select 4 vertices")
	assert_empty(p["others"])


func test_bridge_target_keeps_and_the_other_is_the_only_other() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var s := _bridge_pair(doc, layer)
	var verts: Array[int] = [s[2], s[3], s[4], s[5]]
	var p := _bridge_plan(doc, verts, s[1])
	assert_eq(p["refusal"], "")
	assert_eq(p["others"], [s[0]] as Array[int])
	assert_contains(p["info"], "filling a 8.00 cells² gap")
	assert_eq(TargetOps.apply(doc, p), s[1], "the picked shape keeps, though it is not the backmost")
	assert_eq(doc.faces.ids(), [s[1]] as Array[int])


func test_bridge_target_outside_the_two_shapes_is_a_refusal() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var s := _bridge_pair(doc, layer)
	var far := TopologyOps.add_default_shape(doc, Vector2i(40, 40), 2, layer, Color.RED)
	var p := _bridge_plan(doc, [s[2], s[3], s[4], s[5]] as Array[int], far)
	assert_false(p["guide"])
	assert_contains(p["refusal"], "not one of the two shapes")
	assert_eq(TargetOps.apply(doc, p), -1)
