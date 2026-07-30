extends "res://tests/framework/test_case.gd"
## ReferenceImage: adopting a pasted bitmap, aspect-fit placement, and the embedded-base64 JSON
## round-trip (the persistence path — no clipboard access here, just a synthetic Image).


func _square_image(w: int, h: int) -> Image:
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color.RED)
	return img


func test_starts_empty() -> void:
	var ref := ReferenceImage.new()
	assert_true(ref.is_empty())
	assert_eq(ref.to_json(), {})


func test_set_from_image_builds_texture_and_encoding() -> void:
	var ref := ReferenceImage.new()
	ref.set_from_image(_square_image(8, 8), 32)
	assert_false(ref.is_empty())
	assert_not_null(ref.texture)
	assert_true(ref.visible)
	assert_eq(ref.opacity, ReferenceImage.DEFAULT_OPACITY)


func test_set_from_image_aspect_fits_centered() -> void:
	# A 2:1 image inside a 32-cell canvas should fit the full width and be vertically centered.
	var ref := ReferenceImage.new()
	ref.set_from_image(_square_image(20, 10), 32)
	assert_eq(ref.rect.size.x, 32.0)
	assert_eq(ref.rect.size.y, 16.0)
	assert_eq(ref.rect.position, Vector2(0.0, 8.0))


func test_json_round_trip_preserves_placement() -> void:
	var ref := ReferenceImage.new()
	ref.set_from_image(_square_image(4, 4), 16)
	ref.rect = Rect2(2.5, 3.0, 9.0, 9.0)
	ref.opacity = 0.75
	ref.visible = false
	var snap := ref.to_json()

	var ref2 := ReferenceImage.new()
	ref2.from_json(snap)
	assert_false(ref2.is_empty())
	assert_eq(ref2.rect, Rect2(2.5, 3.0, 9.0, 9.0))
	assert_eq(ref2.opacity, 0.75)
	assert_false(ref2.visible)
	assert_not_null(ref2.texture)


func test_from_json_empty_dict_stays_empty() -> void:
	var ref := ReferenceImage.new()
	ref.from_json({})
	assert_true(ref.is_empty())
	assert_null(ref.texture)


func test_crop_px_rect_maps_cell_selection_to_pixel_space() -> void:
	var ref := ReferenceImage.new()
	ref.set_from_image(_square_image(20, 10), 32)  # rect = (0, 8, 32, 16)
	var px := ref.crop_px_rect(Rect2(8.0, 8.0, 16.0, 16.0))
	assert_eq(px, Rect2i(5, 0, 10, 10))


func test_crop_px_rect_floors_a_degenerate_selection_to_1x1() -> void:
	var ref := ReferenceImage.new()
	ref.set_from_image(_square_image(20, 10), 32)
	var px := ref.crop_px_rect(Rect2(0.0, 8.0, 0.0, 0.0))
	assert_eq(px.size, Vector2i(1, 1))


func test_crop_to_replaces_texture_and_encoding_with_the_region() -> void:
	var ref := ReferenceImage.new()
	ref.set_from_image(_square_image(20, 10), 32)
	var original_b64 := ref.png_b64
	ref.crop_to(Rect2i(5, 0, 10, 10))
	assert_not_null(ref.texture)
	assert_eq(ref.texture.get_size(), Vector2(10, 10))
	assert_ne(ref.png_b64, original_b64)
