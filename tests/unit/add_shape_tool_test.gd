extends "res://tests/framework/node_test_case.gd"
## AddShapeTool: a click drops a default square + emits shape_added; while active it previews a ghost
## square at the cursor (set on activate/hover, cleared on deactivate). Uses a mounted CanvasView.


func _setup() -> Dictionary:
	var canvas := CanvasView.new()
	_mount(canvas)
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var sel := SelectionModel.new()
	canvas.set_document(doc)
	canvas.set_selection(sel)
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.selection = sel
	ctx.canvas = canvas
	ctx.history = History.new()
	ctx.active_layer = doc.layers.order()[0]
	ctx.color = Color.RED
	return {"canvas": canvas, "doc": doc, "ctx": ctx, "add": AddShapeTool.new(ctx)}


func test_hover_shows_square_preview() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var canvas: CanvasView = s["canvas"]
	assert_false(canvas.has_shape_preview())
	add.on_hover(Vector2i(8, 8))
	assert_true(canvas.has_shape_preview())


func test_activate_previews_and_deactivate_clears() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var canvas: CanvasView = s["canvas"]
	add.activate()
	assert_true(canvas.has_shape_preview())  # preview appears at the cursor as soon as the tool is picked
	add.deactivate()
	assert_false(canvas.has_shape_preview())


func test_press_adds_shape_and_emits() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	var emitted := [false]
	add.shape_added.connect(func() -> void: emitted[0] = true)
	add.on_pressed(Vector2i(8, 8), false)
	assert_eq(doc.faces.size(), 1)
	assert_eq(doc.vertices.size(), 4)
	assert_true(emitted[0])


## A freshly dropped shape has no outline -- outlines are set explicitly afterward via the Layers
## panel's "Set Outline" action (TopologyOps.apply_outline_style), never at creation time.
func test_press_creates_shape_with_no_outline() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	add.on_pressed(Vector2i(8, 8), false)
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		assert_eq(e.stroke, Color.TRANSPARENT)
		assert_eq(e.width, 0.0)


func test_set_shape_type_changes_dropped_geometry() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	add.set_shape_type(ShapeTypes.Type.TRIANGLE)
	add.on_pressed(Vector2i(8, 8), false)
	assert_eq(doc.vertices.size(), 3)
	assert_eq(doc.edges.size(), 3)
	assert_eq(doc.faces.size(), 1)


func test_set_shape_type_refreshes_preview() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var canvas: CanvasView = s["canvas"]
	add.activate()  # square preview at the cursor
	add.set_shape_type(ShapeTypes.Type.TRIANGLE)
	assert_true(canvas.has_shape_preview())


func test_press_circle_creates_four_cubic_edges() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	add.set_shape_type(ShapeTypes.Type.CIRCLE)
	add.on_pressed(Vector2i(8, 8), false)
	assert_eq(doc.vertices.size(), 4)
	assert_eq(doc.edges.size(), 4)
	for eid in doc.edges.ids():
		assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.CUBIC)


func test_hover_circle_sets_sampled_preview() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var canvas: CanvasView = s["canvas"]
	add.set_shape_type(ShapeTypes.Type.CIRCLE)
	add.on_hover(Vector2i(8, 8))
	assert_true(canvas.has_shape_preview())
	assert_false(canvas._shape_sampled_pts.is_empty())


func test_press_capsule_creates_six_edges_two_straight_four_cubic() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	add.set_shape_type(ShapeTypes.Type.CAPSULE)
	add.on_pressed(Vector2i(8, 8), false)
	assert_eq(doc.vertices.size(), 6)
	assert_eq(doc.edges.size(), 6)
	var straight_count := 0
	var cubic_count := 0
	for eid in doc.edges.ids():
		var curve := doc.edges.get_edge(eid).curve
		if curve == EdgeData.CurveKind.STRAIGHT:
			straight_count += 1
		elif curve == EdgeData.CurveKind.CUBIC:
			cubic_count += 1
	assert_eq(straight_count, 2)
	assert_eq(cubic_count, 4)


func test_hover_capsule_sets_sampled_preview() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var canvas: CanvasView = s["canvas"]
	add.set_shape_type(ShapeTypes.Type.CAPSULE)
	add.on_hover(Vector2i(8, 8))
	assert_true(canvas.has_shape_preview())
	assert_false(canvas._shape_sampled_pts.is_empty())


func _placed_x_extent(doc: AssetDocument) -> Array:
	var xs: Array = []
	for id in doc.vertices.ids():
		xs.append(doc.vertices.get_pos(id).x)
	xs.sort()
	return [xs[0], xs[xs.size() - 1]]


func _placed_y_extent(doc: AssetDocument) -> Array:
	var ys: Array = []
	for id in doc.vertices.ids():
		ys.append(doc.vertices.get_pos(id).y)
	ys.sort()
	return [ys[0], ys[ys.size() - 1]]


## set_capsule_vertical swaps the placed capsule's bounding extent (2*half wide/half tall becomes
## half wide/2*half tall) -- the alternate orientation reachable via the toolbar's Add Capsule
## right-click, see ToolBar.add_capsule_vertical_requested.
func test_capsule_vertical_swaps_placed_bounding_extent() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	add.set_shape_type(ShapeTypes.Type.CAPSULE)
	add.set_capsule_vertical(true)
	add.on_pressed(Vector2i(8, 8), false)
	var xs := _placed_x_extent(doc)
	var ys := _placed_y_extent(doc)
	assert_eq(xs[0], 4)    # 8 - DEFAULT_HALF(4)
	assert_eq(xs[1], 12)   # 8 + 4
	assert_eq(ys[0], 0)    # 8 - 2*4
	assert_eq(ys[1], 16)   # 8 + 2*4


func test_capsule_vertical_hover_sets_sampled_preview() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var canvas: CanvasView = s["canvas"]
	add.set_shape_type(ShapeTypes.Type.CAPSULE)
	add.set_capsule_vertical(true)
	add.on_hover(Vector2i(8, 8))
	assert_true(canvas.has_shape_preview())
	assert_false(canvas._shape_sampled_pts.is_empty())


## deactivate() resets capsule_vertical to false, same as it already resets _half -- a fresh
## activation (e.g. after switching tools and back) always starts horizontal. A horizontal capsule's
## unit corners span x in [-2,2]/y in [-1,1] (see ShapeTypes.unit_corners), so at DEFAULT_HALF(4) the
## placed shape is 16 wide / 8 tall.
func test_deactivate_resets_capsule_vertical() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	add.set_shape_type(ShapeTypes.Type.CAPSULE)
	add.set_capsule_vertical(true)
	add.deactivate()
	assert_false(add.capsule_vertical)
	add.activate()
	add.on_pressed(Vector2i(8, 8), false)
	var xs := _placed_x_extent(doc)
	var ys := _placed_y_extent(doc)
	assert_eq(xs[1] - xs[0], 16)  # horizontal again -- wide, not tall
	assert_eq(ys[1] - ys[0], 8)


func test_scroll_resizes_preview_and_placed_shape() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	add.activate()
	add.on_scroll(3)  # DEFAULT_HALF(4) + 3 = half 7
	add.on_pressed(Vector2i(8, 8), false)
	var ext := _placed_x_extent(doc)
	assert_eq(ext[0], 1)   # 8 - 7
	assert_eq(ext[1], 15)  # 8 + 7


func test_scroll_clamps_to_min_one() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	add.activate()
	add.on_scroll(-100)
	add.on_pressed(Vector2i(8, 8), false)
	var ext := _placed_x_extent(doc)
	assert_eq(ext[0], 7)  # 8 - 1
	assert_eq(ext[1], 9)  # 8 + 1


func test_scroll_clamps_to_max_half() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	add.activate()
	add.on_scroll(1000)
	add.on_pressed(Vector2i(16, 16), false)
	var ext := _placed_x_extent(doc)
	assert_eq(ext[0], 0)   # 16 - 64, clamped by tile_period=32 to 0
	assert_eq(ext[1], 32)  # 16 + 64, clamped to 32


## Regression: dropping a new shape while an unrelated shape is focused in the Layers panel used to
## leave the new shape's vertices out of CanvasView's edit-focus scope entirely (a stale snapshot
## from before this shape existed) -- unpickable from the moment of creation, breaking the
## hand-off-to-Vertex-mode-for-immediate-deforming this tool promises. See also LineTool's identical
## fix and EditTool's edge-insert fix, same bug class.
func test_press_keeps_new_shape_in_scope_when_another_shape_focused() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var layer := doc.layers.order()[0]
	var other_fid := TopologyOps.add_default_shape(doc, Vector2i(20, 20), 4, layer, Color.RED, Color.BLACK, 2)
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, other_fid)
	var other_verts: Array[int] = []
	for v in comp["vertices"]:
		other_verts.append(int(v))
	canvas.set_edit_focus(other_verts)  # as if the OTHER shape's row was clicked in the Layers panel
	add.on_pressed(Vector2i(8, 8), false)
	for id in doc.vertices.ids():
		if not other_verts.has(id):
			assert_true(canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, id))  # the new shape's own vertex


func test_deactivate_resets_half_to_default() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	add.activate()
	add.on_scroll(10)
	add.deactivate()
	add.activate()
	add.on_pressed(Vector2i(8, 8), false)
	var ext := _placed_x_extent(doc)
	assert_eq(ext[0], 4)   # back to DEFAULT_HALF=4: 8 - 4
	assert_eq(ext[1], 12)  # 8 + 4
