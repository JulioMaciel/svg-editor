extends "res://tests/framework/test_case.gd"
## FaceFillMesh: the UVs and triangle batches behind a face fill (the canvas owns the draw calls).

const SQUARE := [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]


func _square() -> PackedVector2Array:
	return PackedVector2Array(SQUARE)


func test_face_uvs_are_pixels_over_the_tiling_period() -> void:
	var recipe := TextureRecipe.new()
	recipe.tiling = 32.0
	var uvs := FaceFillMesh.face_uvs(PackedVector2Array([Vector2(2, 4)]), recipe, 16.0)
	assert_eq(uvs[0], Vector2(1.0, 2.0))


func test_bbox_uvs_span_zero_to_one_and_a_flat_box_collapses() -> void:
	var uvs := FaceFillMesh.bbox_uvs(_square(), Rect2(0, 0, 4, 4))
	assert_eq(uvs[2], Vector2(1, 1))
	var flat := FaceFillMesh.bbox_uvs(_square(), Rect2(0, 0, 0, 0))
	assert_eq(flat[2], Vector2.ZERO)


func test_append_flat_batches_a_square_as_two_triangles_with_dimmed_alpha() -> void:
	var verts := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	FaceFillMesh.append_flat(verts, colors, indices, _square(), Color(1, 0, 0, 1), 0.5)
	assert_eq(verts.size(), 4)
	assert_eq(indices.size(), 6)
	assert_eq(colors[0].a, 0.5)


func test_append_flat_skips_a_degenerate_region_and_offsets_the_next_batch() -> void:
	var verts := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	FaceFillMesh.append_flat(verts, colors, indices, PackedVector2Array([Vector2.ZERO, Vector2.ONE]), Color.RED, 1.0)
	assert_true(verts.is_empty())
	FaceFillMesh.append_flat(verts, colors, indices, _square(), Color.RED, 1.0)
	FaceFillMesh.append_flat(verts, colors, indices, _square(), Color.RED, 1.0)
	assert_eq(verts.size(), 8)
	var lowest := 99
	for i in range(6, indices.size()):
		lowest = mini(lowest, indices[i])
	assert_eq(lowest, 4)  # the second batch indexes past the first one's vertices
