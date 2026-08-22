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


func test_color_bake_dims_multiplies_the_sdf_bake_size() -> void:
	var sdf_dims := GamePreviewRenderer.sdf_bake_dims(64, 64)  # capped, bake_w/h == SDF_BAKE_MAX_CELLS
	var color_dims := GamePreviewRenderer.color_bake_dims(sdf_dims)
	assert_eq(int(color_dims["bake_w"]), int(sdf_dims["bake_w"]) * GamePreviewRenderer.COLOR_BAKE_MULTIPLIER)
	assert_eq(int(color_dims["bake_h"]), int(sdf_dims["bake_h"]) * GamePreviewRenderer.COLOR_BAKE_MULTIPLIER)


func test_color_bake_dims_shrinks_cell_size_by_the_same_multiplier() -> void:
	var sdf_dims := GamePreviewRenderer.sdf_bake_dims(64, 64)
	var color_dims := GamePreviewRenderer.color_bake_dims(sdf_dims)
	var expected_cell_size: float = float(sdf_dims["cell_size"]) / float(GamePreviewRenderer.COLOR_BAKE_MULTIPLIER)
	assert_eq(float(color_dims["cell_size"]), expected_cell_size)


## The whole point: a texel's world position (texel_index + 0.5) * cell_size must land on the exact
## same point whether computed from the SDF dims or the color dims -- otherwise the two textures'
## shared per-asset geometry would sample at subtly different world points, not just different
## density, for no reason.
func test_color_bake_dims_keeps_world_extent_identical_to_the_sdf_bake() -> void:
	var sdf_dims := GamePreviewRenderer.sdf_bake_dims(20, 20)
	var color_dims := GamePreviewRenderer.color_bake_dims(sdf_dims)
	var sdf_world_w: float = int(sdf_dims["bake_w"]) * float(sdf_dims["cell_size"])
	var color_world_w: float = int(color_dims["bake_w"]) * float(color_dims["cell_size"])
	assert_eq(sdf_world_w, color_world_w)


# --- Shader variants (AssetClassWriter's generated StaticAssets/DynamicAssets consumers) ---------
# Content assertions only -- this codebase's own established precedent is that actual shader
# correctness (crispness, sway direction/pivot) is EXE-build-verified, not headless-unit-tested;
# see .claude/docs/PREVIEW_CRISP_EDGES.md.

func test_wind_and_base_shaders_share_the_common_fragment_logic() -> void:
	assert_contains(GamePreviewRenderer.CRISP_EDGE_ATLAS_WIND_SHADER_SRC, "face_coverage")
	assert_contains(GamePreviewRenderer.CRISP_EDGE_ATLAS_SHADER_SRC, "face_coverage")


func test_wind_shader_reads_instance_custom_and_adds_sway_uniforms() -> void:
	assert_contains(GamePreviewRenderer.CRISP_EDGE_ATLAS_WIND_SHADER_SRC, "INSTANCE_CUSTOM")
	assert_contains(GamePreviewRenderer.CRISP_EDGE_ATLAS_WIND_SHADER_SRC, "wind_strength")
	assert_contains(GamePreviewRenderer.CRISP_EDGE_ATLAS_WIND_SHADER_SRC, "wind_speed")


## DynamicAssets (creatures) is MultiMesh-batched now too (see
## .claude/docs/CREATURE_COLOR_VARIANTS.md) and reuses the plain base shader directly -- there is no
## separate single-sprite, per-node-uniform shader variant anymore.
func test_base_shader_reads_instance_custom() -> void:
	assert_contains(GamePreviewRenderer.CRISP_EDGE_ATLAS_SHADER_SRC, "INSTANCE_CUSTOM")
