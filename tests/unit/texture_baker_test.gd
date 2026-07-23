extends "res://tests/framework/node_test_case.gd"
## TextureBaker: pure parts only. The actual bake (Shader/ShaderMaterial -> SubViewport render)
## needs real GPU rendering; under the headless dummy renderer it never completes, and merely
## compiling a Shader still allocates RenderingServer RIDs that get reported "leaked at exit" once
## the test scene quits before they're released — so, like CanvasView, that path isn't exercised
## here; it's verified by running the EXE instead. Covered: the graph-content hash changes when the
## graph is edited, and the cache-hit / invalidate bookkeeping (neither falls through to a bake) —
## for both the whole-recipe bake and the per-node preview bake (Vector2i(recipe id, node id) keyed).


func _checker_recipe(id: int) -> TextureRecipe:
	var r := TextureRecipe.new(id, "Test", Color.GREEN, 16.0)
	var uv := r.graph.add_node(TextureNodeTypes.TYPE_UV)
	var checker := r.graph.add_node(TextureNodeTypes.TYPE_CHECKER)
	var output := r.graph.add_node(TextureNodeTypes.TYPE_OUTPUT)
	r.graph.connect_input(checker, &"uv", uv)
	r.graph.connect_input(output, &"color", checker)
	return r


func test_graph_hash_changes_when_graph_edited() -> void:
	var r := _checker_recipe(1)
	var h1 := TextureBaker._graph_hash(r)
	r.graph.get_node(r.graph.find_by_type(TextureNodeTypes.TYPE_CHECKER)).params[&"scale"] = 99.0
	var h2 := TextureBaker._graph_hash(r)
	assert_ne(h1, h2)


func test_get_texture_is_a_cache_hit_when_hash_matches() -> void:
	var baker := TextureBaker.new()
	_mount(baker)
	var r := _checker_recipe(2)
	baker._cache[TextureBaker._key(r.id, Color(1, 1, 1, 1))] = {"hash": TextureBaker._graph_hash(r), "texture": ImageTexture.new()}
	assert_not_null(baker.get_texture(r))


func test_invalidate_forgets_a_cached_entry() -> void:
	var baker := TextureBaker.new()
	_mount(baker)
	var r := _checker_recipe(3)
	baker._cache[TextureBaker._key(r.id, Color(1, 1, 1, 1))] = {"hash": TextureBaker._graph_hash(r), "texture": ImageTexture.new()}
	baker.invalidate(r.id)
	assert_false(baker._cache.has(TextureBaker._key(r.id, Color(1, 1, 1, 1))))


func test_get_texture_with_different_tints_does_not_collide() -> void:
	var baker := TextureBaker.new()
	_mount(baker)
	var r := _checker_recipe(20)
	var h := TextureBaker._graph_hash(r)
	baker._cache[TextureBaker._key(r.id, Color.RED)] = {"hash": h, "texture": ImageTexture.new()}
	baker._cache[TextureBaker._key(r.id, Color.BLUE)] = {"hash": h, "texture": ImageTexture.new()}
	assert_not_null(baker.get_texture(r, Color.RED))
	assert_not_null(baker.get_texture(r, Color.BLUE))
	assert_ne(baker.get_texture(r, Color.RED), baker.get_texture(r, Color.BLUE))


func test_invalidate_sweeps_every_tint_variant_of_a_recipe() -> void:
	var baker := TextureBaker.new()
	_mount(baker)
	var r := _checker_recipe(21)
	var h := TextureBaker._graph_hash(r)
	baker._cache[TextureBaker._key(r.id, Color.RED)] = {"hash": h, "texture": ImageTexture.new()}
	baker._cache[TextureBaker._key(r.id, Color.BLUE)] = {"hash": h, "texture": ImageTexture.new()}
	baker.invalidate(r.id)
	assert_false(baker._cache.has(TextureBaker._key(r.id, Color.RED)))
	assert_false(baker._cache.has(TextureBaker._key(r.id, Color.BLUE)))


func test_node_hash_changes_when_that_node_or_any_upstream_param_changes() -> void:
	var r := _checker_recipe(4)
	var checker_id := r.graph.find_by_type(TextureNodeTypes.TYPE_CHECKER)
	var h1 := TextureBaker._node_hash(r, checker_id)
	r.graph.get_node(checker_id).params[&"scale"] = 99.0
	var h2 := TextureBaker._node_hash(r, checker_id)
	assert_ne(h1, h2)


func test_get_node_texture_is_a_cache_hit_when_hash_matches() -> void:
	var baker := TextureBaker.new()
	_mount(baker)
	var r := _checker_recipe(5)
	var checker_id := r.graph.find_by_type(TextureNodeTypes.TYPE_CHECKER)
	var key := Vector2i(r.id, checker_id)
	baker._node_cache[key] = {"hash": TextureBaker._node_hash(r, checker_id), "texture": ImageTexture.new()}
	assert_not_null(baker.get_node_texture(r, checker_id))


func test_invalidate_node_forgets_only_that_nodes_cached_entry() -> void:
	var baker := TextureBaker.new()
	_mount(baker)
	var r := _checker_recipe(6)
	var uv_id := r.graph.find_by_type(TextureNodeTypes.TYPE_UV)
	var checker_id := r.graph.find_by_type(TextureNodeTypes.TYPE_CHECKER)
	baker._node_cache[Vector2i(r.id, uv_id)] = {"hash": TextureBaker._node_hash(r, uv_id), "texture": ImageTexture.new()}
	baker._node_cache[Vector2i(r.id, checker_id)] = {"hash": TextureBaker._node_hash(r, checker_id), "texture": ImageTexture.new()}
	baker.invalidate_node(r.id, uv_id)
	assert_false(baker._node_cache.has(Vector2i(r.id, uv_id)))
	assert_true(baker._node_cache.has(Vector2i(r.id, checker_id)))


func test_invalidate_all_nodes_clears_every_entry_for_that_recipe_only() -> void:
	var baker := TextureBaker.new()
	_mount(baker)
	var r1 := _checker_recipe(7)
	var r2 := _checker_recipe(8)
	var r1_uv := r1.graph.find_by_type(TextureNodeTypes.TYPE_UV)
	var r2_uv := r2.graph.find_by_type(TextureNodeTypes.TYPE_UV)
	baker._node_cache[Vector2i(r1.id, r1_uv)] = {"hash": 1, "texture": ImageTexture.new()}
	baker._node_cache[Vector2i(r2.id, r2_uv)] = {"hash": 1, "texture": ImageTexture.new()}
	baker.invalidate_all_nodes(r1.id)
	assert_false(baker._node_cache.has(Vector2i(r1.id, r1_uv)))
	assert_true(baker._node_cache.has(Vector2i(r2.id, r2_uv)))
