extends "res://tests/framework/test_case.gd"
## ToolContext.mirror_region/mirror_active(): Mirror mode's region is transient session state now,
## owned by ToolContext rather than AssetDocument (never saved, not undo/redo-tracked — see
## CLAUDE.md "Mirror mode"). emit_live_change() re-mirrors using ctx's own region.


func _setup() -> Dictionary:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.history = History.new()
	return {"doc": doc, "ctx": ctx}


func test_mirror_active_reflects_region_validity() -> void:
	var s := _setup()
	var ctx: ToolContext = s["ctx"]
	assert_false(ctx.mirror_active())   # no region drawn yet
	ctx.mirror_region = Rect2i(0, 0, 8, 8)
	assert_true(ctx.mirror_active())
	ctx.mirror_region = Rect2i()
	assert_false(ctx.mirror_active())   # cleared -- mirroring is off again


func test_emit_live_change_remirrors_using_own_region() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var layer := doc.layers.order()[0]
	ctx.mirror_region = Rect2i(0, 0, 32, 32)   # midline x=16
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(8, 4))
	doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	ctx.emit_live_change()
	assert_ne(doc.vertices.find_at(Vector2i(28, 4)), -1)   # mirrored slave counterpart appeared
	assert_ne(doc.vertices.find_at(Vector2i(24, 4)), -1)


func test_live_preview_requested_is_emittable() -> void:
	var s := _setup()
	var ctx: ToolContext = s["ctx"]
	var got := [false]
	ctx.live_preview_requested.connect(func() -> void: got[0] = true)
	ctx.live_preview_requested.emit()
	assert_true(got[0])


func test_emit_live_change_does_nothing_when_region_invalid() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(8, 4))
	doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var count_before := doc.vertices.size()
	ctx.emit_live_change()
	assert_eq(doc.vertices.size(), count_before)
