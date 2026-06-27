extends "res://tests/framework/node_test_case.gd"
## TextureBaker: pure parts only. The actual bake (Shader/ShaderMaterial -> SubViewport render)
## needs real GPU rendering; under the headless dummy renderer it never completes, and merely
## compiling a Shader still allocates RenderingServer RIDs that get reported "leaked at exit" once
## the test scene quits before they're released — so, like CanvasView, that path isn't exercised
## here; it's verified by running the EXE instead. Covered: the graph-content hash changes when the
## graph is edited, and the cache-hit / invalidate bookkeeping (neither falls through to a bake).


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
	baker._cache[r.id] = {"hash": TextureBaker._graph_hash(r), "texture": ImageTexture.new()}
	assert_not_null(baker.get_texture(r))


func test_invalidate_forgets_a_cached_entry() -> void:
	var baker := TextureBaker.new()
	_mount(baker)
	var r := _checker_recipe(3)
	baker._cache[r.id] = {"hash": TextureBaker._graph_hash(r), "texture": ImageTexture.new()}
	baker.invalidate(r.id)
	assert_false(baker._cache.has(r.id))
