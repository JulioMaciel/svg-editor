extends "res://tests/framework/test_case.gd"
## GamePreviewRenderer: pure SDF-bake dimension math shared with Atlas Export (see
## game_preview_renderer.gd's own class doc).


func test_sdf_bake_dims_supersamples_below_the_cap() -> void:
	var dims := GamePreviewRenderer.sdf_bake_dims(4, 4)
	assert_eq(int(dims["bake_w"]), 4 * GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE)
	assert_eq(int(dims["bake_h"]), 4 * GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE)
	assert_eq(float(dims["cell_size"]), 4.0 / float(4 * GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE))


func test_sdf_bake_dims_caps_for_a_large_frame() -> void:
	var dims := GamePreviewRenderer.sdf_bake_dims(64, 64)  # * 8 = 512, past the 256 cap
	assert_eq(int(dims["bake_w"]), GamePreviewRenderer.SDF_BAKE_MAX_CELLS)
	assert_eq(int(dims["bake_h"]), GamePreviewRenderer.SDF_BAKE_MAX_CELLS)


func test_sdf_bake_dims_guards_against_zero_cells() -> void:
	var dims := GamePreviewRenderer.sdf_bake_dims(0, 0)
	assert_eq(int(dims["bake_w"]), GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE)  # treated as 1 cell
	assert_eq(int(dims["bake_h"]), GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE)


## A non-square frame supersamples/caps off its longer side so both axes share one cell_size —
## texel density stays even rather than each axis being independently capped.
func test_sdf_bake_dims_non_square_shares_cell_size_from_longest_side() -> void:
	var dims := GamePreviewRenderer.sdf_bake_dims(8, 4)
	assert_eq(int(dims["bake_w"]), 8 * GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE)
	assert_eq(int(dims["bake_h"]), 4 * GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE)
