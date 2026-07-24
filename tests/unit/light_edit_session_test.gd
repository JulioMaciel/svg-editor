extends "res://tests/framework/test_case.gd"
## LightEditSession: live editing of a single light's fields. preview() mutates without history;
## commit() lands one undo step (reverting to the original first); cancel() restores the original
## with no history. Mirrors gradient_edit_session_test.gd's shape.


func _values(overrides: Dictionary = {}) -> Dictionary:
	var base := {
		"name": "Torch", "color": Color.RED, "intensity": 1.5, "shadow_weight": 0.4,
		"enabled": true, "inner_radius": 1.0, "outer_radius": 4.0, "target_layer": -1,
		"direction": 0.0,
	}
	for k in overrides:
		base[k] = overrides[k]
	return base


func _make() -> Dictionary:
	var doc := AssetDocument.new()
	var lid := doc.lights.add(LightData.Kind.POINT, "Original")
	var l := doc.lights.get_light(lid)
	l.color = Color.WHITE
	l.intensity = 1.0
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.history = History.new()
	return {"doc": doc, "ctx": ctx, "lid": lid, "les": LightEditSession.new(ctx)}


func test_begin_false_for_nonexistent_light() -> void:
	var doc := AssetDocument.new()
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.history = History.new()
	var les := LightEditSession.new(ctx)
	assert_false(les.begin(999))
	assert_false(les.active())


func test_seed_light_reflects_current_fields() -> void:
	var s := _make()
	var les: LightEditSession = s["les"]
	les.begin(int(s["lid"]))
	var seeded := les.seed_light()
	assert_eq(seeded.name, "Original")
	assert_eq(seeded.color, Color.WHITE)


func test_preview_applies_without_history() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var les: LightEditSession = s["les"]
	var lid := int(s["lid"])
	les.begin(lid)
	les.preview(_values({"name": "Campfire"}))
	assert_eq(doc.lights.get_light(lid).name, "Campfire")
	assert_false(ctx.history.can_undo())


func test_commit_lands_single_undo_step() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var les: LightEditSession = s["les"]
	var lid := int(s["lid"])
	les.begin(lid)
	les.preview(_values({"name": "Preview Name"}))
	les.commit(_values({"name": "Committed Name"}))
	assert_eq(doc.lights.get_light(lid).name, "Committed Name")
	assert_false(les.active())
	assert_true(ctx.history.can_undo())
	var snap := ctx.history.undo(doc.snapshot())
	doc.restore(snap)
	assert_eq(doc.lights.get_light(lid).name, "Original")  # one undo reverts the whole edit


func test_cancel_restores_original_no_history() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var les: LightEditSession = s["les"]
	var lid := int(s["lid"])
	les.begin(lid)
	les.preview(_values({"name": "Changed", "color": Color.BLUE}))
	les.cancel()
	assert_eq(doc.lights.get_light(lid).name, "Original")
	assert_eq(doc.lights.get_light(lid).color, Color.WHITE)
	assert_false(ctx.history.can_undo())
	assert_false(les.active())


func test_preview_no_op_before_begin() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var les: LightEditSession = s["les"]
	var lid := int(s["lid"])
	les.preview(_values({"name": "Should not apply"}))
	assert_eq(doc.lights.get_light(lid).name, "Original")
