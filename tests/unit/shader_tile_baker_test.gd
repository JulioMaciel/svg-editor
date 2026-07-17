extends "res://tests/framework/node_test_case.gd"
## MosaicBaker: pure parts only — same headless-renderer limitation as texture_baker_test.gd (the
## actual Shader/ShaderMaterial -> SubViewport render needs real GPU rendering, verified by running
## the EXE instead). Covered: the asset-content hash changes when the grid or library is edited,
## and the cache-hit / invalidate bookkeeping never falls through to a bake.


func _asset(id: int) -> MosaicAsset:
	var a := MosaicAsset.new(id, "Test", MosaicGrid.new(2, 2))
	a.grid.set_cell(0, 0, MosaicCell.new(MosaicCell.Shape.SQUARE, 0.5, 0.5))
	return a


func test_asset_hash_changes_when_grid_edited() -> void:
	var a := _asset(1)
	var lib := TextureLibrary.new()
	var h1 := MosaicBaker._asset_hash(a, lib, 32)
	a.grid.set_cell(1, 1, MosaicCell.new(MosaicCell.Shape.CIRCLE, 0.3, 0.3))
	var h2 := MosaicBaker._asset_hash(a, lib, 32)
	assert_ne(h1, h2)


func test_asset_hash_changes_when_library_edited() -> void:
	var a := _asset(2)
	var lib := TextureLibrary.new()
	var h1 := MosaicBaker._asset_hash(a, lib, 32)
	lib.add("Grass", Color.GREEN, 16.0)
	var h2 := MosaicBaker._asset_hash(a, lib, 32)
	assert_ne(h1, h2)


func test_asset_hash_changes_with_px_per_cell() -> void:
	var a := _asset(3)
	var lib := TextureLibrary.new()
	var h1 := MosaicBaker._asset_hash(a, lib, 32)
	var h2 := MosaicBaker._asset_hash(a, lib, 64)
	assert_ne(h1, h2)


func test_get_texture_is_a_cache_hit_when_hash_matches() -> void:
	var baker := MosaicBaker.new()
	_mount(baker)
	var a := _asset(4)
	var lib := TextureLibrary.new()
	baker._cache[a.id] = {"hash": MosaicBaker._asset_hash(a, lib, 32), "texture": ImageTexture.new()}
	assert_not_null(baker.get_texture(a, lib))


func test_invalidate_forgets_a_cached_entry() -> void:
	var baker := MosaicBaker.new()
	_mount(baker)
	var a := _asset(5)
	var lib := TextureLibrary.new()
	baker._cache[a.id] = {"hash": MosaicBaker._asset_hash(a, lib, 32), "texture": ImageTexture.new()}
	baker.invalidate(a.id)
	assert_false(baker._cache.has(a.id))
