extends "res://tests/framework/node_test_case.gd"
## TextureEditorDialog: add/connect/disconnect/delete update the working (cloned) graph; Save
## emits recipe_saved with the committed fields; a colliding marker color disables Save. The baker
## passed to `edit()` is always null here — live preview touches real shader compilation, which
## isn't exercised headlessly (see TextureBaker's own test for why).


## A hex-grid-aligned gray (128/255) so the JSON/hex round-trip `edit()` does when cloning a
## recipe doesn't quantize it away from the literal — see Color.to_html()/Color.html().
func _blank_recipe(id: int) -> TextureRecipe:
	return TextureRecipe.new(id, "Test", Color8(128, 128, 128, 255), 32.0)


func test_edit_seeds_name_marker_tiling_fields() -> void:
	var dlg := TextureEditorDialog.new()
	_mount(dlg)
	dlg.edit(_blank_recipe(1), TextureLibrary.new(), null, false)
	assert_eq(dlg._name_edit.text, "Test")
	assert_eq(dlg._marker_btn.color, Color8(128, 128, 128, 255))
	assert_eq(dlg._tiling_spin.value, 32.0)


func test_add_node_button_adds_to_working_graph() -> void:
	var dlg := TextureEditorDialog.new()
	_mount(dlg)
	dlg.edit(_blank_recipe(1), TextureLibrary.new(), null, false)
	dlg._on_add_node(TextureNodeTypes.TYPE_UV)
	assert_eq(dlg.working_recipe().graph.nodes.size(), 1)
	assert_eq(dlg._node_uis.size(), 1)


func test_connection_request_wires_named_input() -> void:
	var dlg := TextureEditorDialog.new()
	_mount(dlg)
	dlg.edit(_blank_recipe(1), TextureLibrary.new(), null, false)
	dlg._on_add_node(TextureNodeTypes.TYPE_UV)
	dlg._on_add_node(TextureNodeTypes.TYPE_CHECKER)
	var graph := dlg.working_recipe().graph
	var uv_id := graph.find_by_type(TextureNodeTypes.TYPE_UV)
	var checker_id := graph.find_by_type(TextureNodeTypes.TYPE_CHECKER)
	dlg._on_connection_request("n%d" % uv_id, 0, "n%d" % checker_id, 1)  # slot 1 = checker's "uv" input
	assert_eq(graph.get_node(checker_id).inputs[&"uv"], uv_id)


func test_disconnection_request_unwires_input() -> void:
	var dlg := TextureEditorDialog.new()
	_mount(dlg)
	dlg.edit(_blank_recipe(1), TextureLibrary.new(), null, false)
	dlg._on_add_node(TextureNodeTypes.TYPE_UV)
	dlg._on_add_node(TextureNodeTypes.TYPE_CHECKER)
	var graph := dlg.working_recipe().graph
	var uv_id := graph.find_by_type(TextureNodeTypes.TYPE_UV)
	var checker_id := graph.find_by_type(TextureNodeTypes.TYPE_CHECKER)
	dlg._on_connection_request("n%d" % uv_id, 0, "n%d" % checker_id, 1)
	dlg._on_disconnection_request("n%d" % uv_id, 0, "n%d" % checker_id, 1)
	assert_false(graph.get_node(checker_id).inputs.has(&"uv"))


func test_delete_nodes_request_removes_from_graph() -> void:
	var dlg := TextureEditorDialog.new()
	_mount(dlg)
	dlg.edit(_blank_recipe(1), TextureLibrary.new(), null, false)
	dlg._on_add_node(TextureNodeTypes.TYPE_UV)
	var graph := dlg.working_recipe().graph
	var uv_id := graph.find_by_type(TextureNodeTypes.TYPE_UV)
	dlg._on_delete_nodes_request(["n%d" % uv_id])
	assert_eq(graph.nodes.size(), 0)
	assert_eq(dlg._node_uis.size(), 0)


func test_save_emits_recipe_saved_with_committed_fields() -> void:
	var dlg := TextureEditorDialog.new()
	_mount(dlg)
	dlg.edit(_blank_recipe(1), TextureLibrary.new(), null, true)
	dlg._name_edit.text = "Lava"
	dlg._marker_btn.color = Color.RED
	dlg._tiling_spin.value = 48
	var got: Array = []
	dlg.recipe_saved.connect(func(r: TextureRecipe, is_new: bool) -> void: got.append([r.name, r.marker_color, r.tiling, is_new]))
	dlg._on_save()
	assert_eq(got, [["Lava", Color.RED, 48.0, true]])


func test_save_blocked_when_marker_color_collides() -> void:
	var lib := TextureLibrary.new()
	lib.add("Existing", Color.RED)
	var dlg := TextureEditorDialog.new()
	_mount(dlg)
	dlg.edit(_blank_recipe(1), lib, null, true)
	dlg._marker_btn.color = Color.RED
	dlg._validate()
	assert_true(dlg._save_btn.disabled)
	var got: Array = []
	dlg.recipe_saved.connect(func(_r: TextureRecipe, _n: bool) -> void: got.append(1))
	dlg._on_save()
	assert_empty(got)
