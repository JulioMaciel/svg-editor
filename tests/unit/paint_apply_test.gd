extends "res://tests/framework/test_case.gd"
## PaintApply: the Paint/Texture columns' "Paint as Flat/Gradient/Texture" one-shot ops (2026-08-18:
## texture is an independent overlay, not a third alternative, see CLAUDE.md "Hand-painted texture
## fill"). Flat sets every selected face's fill and clears any gradient (tint stays exclusive), one
## undo step covering everything -- leaves a linked texture untouched. Gradient always fades current
## color -> solid black, fit to each face's OWN bounding box (curved-boundary-aware), same-kind
## repaint keeps existing axis geometry and just replaces stops, different-kind (or no prior
## gradient) repaint resets geometry to a fresh default -- covers every face in one undo step, also
## leaves a linked texture untouched. Texture links the armed recipe only, independent of tint,
## no-ops (no undo step) without one armed.


func _setup() -> Dictionary:
	var doc := AssetDocument.new()
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.selection = SelectionModel.new()
	ctx.history = History.new()
	ctx.active_layer = doc.layers.order()[0]
	ctx.color = Color.GREEN
	return {"doc": doc, "ctx": ctx}


## A triangle (0,0)-(4,0)-(4,4).
func _triangle_face(doc: AssetDocument) -> int:
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	return doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.WHITE)


# --- apply_flat ---------------------------------------------------------------
func test_apply_flat_sets_fill_in_one_undo_step() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var f := _triangle_face(doc)
	PaintApply.apply_flat(ctx, [f] as Array[int])
	assert_eq(doc.faces.get_face(f).fill, Color.GREEN)
	assert_true(ctx.history.can_undo())
	var snap: Dictionary = ctx.history.undo(ctx.make_entry())["doc"]
	doc.restore(snap)
	assert_eq(doc.faces.get_face(f).fill, Color.WHITE)


func test_apply_flat_clears_existing_gradient() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var f := _triangle_face(doc)
	doc.faces.set_gradient(f, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(4, 4))))
	PaintApply.apply_flat(ctx, [f] as Array[int])
	assert_null(doc.faces.get_face(f).gradient)
	assert_eq(doc.faces.get_face(f).fill, Color.GREEN)


func test_apply_flat_noop_when_nothing_selected() -> void:
	var s := _setup()
	var ctx: ToolContext = s["ctx"]
	PaintApply.apply_flat(ctx, [] as Array[int])
	assert_false(ctx.history.can_undo())


## Texture is an independent overlay now -- painting flat over a textured face must not unlink it.
func test_apply_flat_leaves_linked_texture_untouched() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var f := _triangle_face(doc)
	doc.faces.set_pattern(f, 9)
	PaintApply.apply_flat(ctx, [f] as Array[int])
	assert_eq(doc.faces.get_face(f).pattern_recipe, 9)
	assert_eq(doc.faces.get_face(f).fill, Color.GREEN)


# --- apply_gradient ------------------------------------------------------------
func test_apply_gradient_creates_gradient_from_current_color_and_black() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var f := _triangle_face(doc)
	ctx.color = Color.RED
	PaintApply.apply_gradient(ctx, [f] as Array[int])
	var g := doc.faces.get_face(f).gradient
	assert_not_null(g)
	assert_eq(g.stops.size(), 2)
	assert_eq(g.stops[0].color, Color.RED)  # current color...
	assert_eq(g.stops[1].color, Color.BLACK)  # ...fading to solid black, never a remembered template
	# geometry fit to the face's own bbox (0,0)-(4,4): LINEAR spans it horizontally through center
	assert_eq(g.p0, Vector2(0, 2))
	assert_eq(g.p1, Vector2(4, 2))


## Regression: a bowed boundary edge can bulge well beyond the straight vertex loop -- the default
## axis must be fit to that true rendered extent (doc.curved_faces on), not the undersized straight
## bbox, or the gradient looks clipped/off-center against the visible curved shape.
func test_apply_gradient_fits_curved_boundary_bulge() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	assert_true(doc.curved_faces)
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var f := doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.WHITE)
	var bc := doc.edges.add(b, c, doc.layers.order()[0])
	doc.edges.get_edge(bc).curve = EdgeData.CurveKind.QUAD
	doc.edges.get_edge(bc).cp1 = Vector2(2, 0)  # quad bezier peak at t=0.5: midpoint (4,2) + half the offset -> x=5
	PaintApply.apply_gradient(ctx, [f] as Array[int])
	var g := doc.faces.get_face(f).gradient
	assert_gt(g.p1.x, 4.0)  # straight bbox would cap this at x=4


func test_apply_gradient_is_one_undo_step_covering_every_face() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var f1 := _triangle_face(doc)
	var v1 := doc.vertices.add(Vector2i(10, 10))
	var v2 := doc.vertices.add(Vector2i(14, 10))
	var v3 := doc.vertices.add(Vector2i(14, 14))
	var f2 := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.WHITE)
	PaintApply.apply_gradient(ctx, [f1, f2] as Array[int])
	assert_not_null(doc.faces.get_face(f1).gradient)
	assert_not_null(doc.faces.get_face(f2).gradient)
	assert_true(ctx.history.can_undo())
	var snap: Dictionary = ctx.history.undo(ctx.make_entry())["doc"]
	doc.restore(snap)
	assert_null(doc.faces.get_face(f1).gradient)
	assert_null(doc.faces.get_face(f2).gradient)
	assert_false(ctx.history.can_undo())


func test_repaint_same_kind_keeps_geometry_replaces_stops() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var f := _triangle_face(doc)
	PaintApply.apply_gradient(ctx, [f] as Array[int])  # first apply: default LINEAR geometry
	var g1 := doc.faces.get_face(f).gradient
	g1.p0 = Vector2(9, 9)  # simulate a manual handle drag after the first apply
	ctx.color = Color.PURPLE  # a different color picked before the repaint
	PaintApply.apply_gradient(ctx, [f] as Array[int])  # repaint: same LINEAR kind
	var g2 := doc.faces.get_face(f).gradient
	assert_eq(g2.p0, Vector2(9, 9))  # geometry kept
	assert_eq(g2.stops[0].color, Color.PURPLE)  # stops replaced with the now-current color...
	assert_eq(g2.stops[1].color, Color.BLACK)  # ...fading to black, same as any fresh gradient apply


func test_repaint_different_kind_resets_geometry() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var f := _triangle_face(doc)
	PaintApply.apply_gradient(ctx, [f] as Array[int])  # LINEAR default
	var g1 := doc.faces.get_face(f).gradient
	g1.p0 = Vector2(9, 9)
	ctx.gradient_kind = FaceGradient.Kind.RADIAL
	PaintApply.apply_gradient(ctx, [f] as Array[int])
	var g2 := doc.faces.get_face(f).gradient
	assert_eq(g2.kind, FaceGradient.Kind.RADIAL)
	assert_ne(g2.p0, Vector2(9, 9))  # geometry reset to a fresh bbox-fit default


func test_apply_gradient_noop_when_no_face_given() -> void:
	var s := _setup()
	var ctx: ToolContext = s["ctx"]
	PaintApply.apply_gradient(ctx, [] as Array[int])
	assert_false(ctx.history.can_undo())


## Texture is an independent overlay now -- painting a gradient over a textured face must not
## unlink it.
func test_apply_gradient_leaves_linked_texture_untouched() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var f := _triangle_face(doc)
	doc.faces.set_pattern(f, 9)
	PaintApply.apply_gradient(ctx, [f] as Array[int])
	assert_eq(doc.faces.get_face(f).pattern_recipe, 9)
	assert_not_null(doc.faces.get_face(f).gradient)


# --- apply_texture ---------------------------------------------------------------
func test_apply_texture_links_recipe_only() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var f := _triangle_face(doc)
	ctx.pattern_recipe = 9
	var applied := PaintApply.apply_texture(ctx, [f] as Array[int])
	assert_true(applied)
	assert_eq(doc.faces.get_face(f).pattern_recipe, 9)
	assert_true(ctx.history.can_undo())


## Texture is independent of tint now -- linking one must not touch an existing gradient (or fill).
func test_apply_texture_does_not_touch_existing_gradient() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var f := _triangle_face(doc)
	doc.faces.set_gradient(f, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(4, 4))))
	ctx.pattern_recipe = 9
	PaintApply.apply_texture(ctx, [f] as Array[int])
	assert_not_null(doc.faces.get_face(f).gradient)
	assert_eq(doc.faces.get_face(f).pattern_recipe, 9)


func test_apply_texture_noop_when_no_recipe_armed() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var f := _triangle_face(doc)
	ctx.pattern_recipe = -1
	var applied := PaintApply.apply_texture(ctx, [f] as Array[int])
	assert_false(applied)
	assert_eq(doc.faces.get_face(f).pattern_recipe, -1)
	assert_false(ctx.history.can_undo())


func test_apply_texture_noop_when_no_face_given() -> void:
	var s := _setup()
	var ctx: ToolContext = s["ctx"]
	ctx.pattern_recipe = 9
	var applied := PaintApply.apply_texture(ctx, [] as Array[int])
	assert_false(applied)
	assert_false(ctx.history.can_undo())


# --- apply_vertex_color / clear_vertex_color ------------------------------------
func test_apply_vertex_color_sets_override_in_one_undo_step() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(1, 0))
	PaintApply.apply_vertex_color(ctx, [a, b] as Array[int])
	assert_eq(doc.vertices.get_color(a), Color.GREEN)
	assert_eq(doc.vertices.get_color(b), Color.GREEN)
	assert_true(ctx.history.can_undo())
	var snap: Dictionary = ctx.history.undo(ctx.make_entry())["doc"]
	doc.restore(snap)
	assert_false(doc.vertices.has_color(a))


func test_apply_vertex_color_noop_when_nothing_selected() -> void:
	var s := _setup()
	var ctx: ToolContext = s["ctx"]
	PaintApply.apply_vertex_color(ctx, [] as Array[int])
	assert_false(ctx.history.can_undo())


func test_clear_vertex_color_removes_override() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var a := doc.vertices.add(Vector2i(0, 0))
	doc.vertices.set_color(a, Color.RED)
	PaintApply.clear_vertex_color(ctx, [a] as Array[int])
	assert_false(doc.vertices.has_color(a))
	assert_true(ctx.history.can_undo())


func test_clear_vertex_color_noop_when_nothing_selected() -> void:
	var s := _setup()
	var ctx: ToolContext = s["ctx"]
	PaintApply.clear_vertex_color(ctx, [] as Array[int])
	assert_false(ctx.history.can_undo())
