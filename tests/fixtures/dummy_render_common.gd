## Test fixture standing in for a real, per-export-generated _render_common.gd (see
## documents/asset_class_writer.gd / documents/asset_class_writer_test.gd) -- not itself under test,
## just needs to expose the same shape StaticAssets'/DynamicAssets' generated inner classes call
## into, using only files this repo actually ships (res://icon.svg, res://tests/fixtures/dummy.gdshader).
## DynamicAssets is MultiMesh-batched now too (2026-08-22, see .claude/docs/CREATURE_COLOR_VARIANTS.md)
## and calls `get_static_material` directly, same as StaticAssets -- no more separate per-instance-
## duplicated-material template function or `atlas_uv_rect` uniform.
extends RefCounted

const HIDDEN_XFORM := Transform2D(0.0, Vector2.ZERO, 0.0, Vector2.ZERO)

const KEY_PAGE := &"page"
const VARIANT_WIND := &"wind"
const PARAM_SDF_ATLAS := &"sdf_atlas"
const PARAM_COLOR_ATLAS := &"color_atlas"
const PARAM_SPREAD_CELLS := &"spread_cells"
const PARAM_WIND_SPEED := &"wind_speed"
const PARAM_WIND_STRENGTH := &"wind_strength"
const PARAM_WIND_PHASE_SCALE := &"wind_phase_scale"

static var _quad: QuadMesh
static var _materials: Dictionary[String, ShaderMaterial] = {}


static func shared_quad() -> QuadMesh:
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2.ONE
	return _quad


static func sdf_page(_page: int) -> Texture2D:
	return preload("res://icon.svg")


static func color_page(_page: int) -> Texture2D:
	return preload("res://icon.svg")


static func get_static_material(page: int, variant: String) -> ShaderMaterial:
	var key := "%d:%s" % [page, variant]
	if _materials.has(key):
		return _materials[key]
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://tests/fixtures/dummy.gdshader")
	_materials[key] = mat
	return mat
