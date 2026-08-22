## Test fixture standing in for a real, per-export-generated _render_common.gd (see
## documents/asset_class_writer.gd / documents/asset_class_writer_test.gd) -- not itself under test,
## just needs to expose the same shape StaticAssets'/DynamicAssets' generated inner classes call
## into, using only files this repo actually ships (res://icon.svg, res://tests/fixtures/dummy.gdshader).
## Must keep its KEY_PAGE/KEY_UV/VARIANT_WIND/PARAM_* constants in sync with
## build_render_common_source's own (2026-08-21 (4)/(6)) -- `DynamicAssets.Renderer`'s generated body
## reads through these (`spawn()` itself now uses same-file-local `_KEY_*` consts instead, see
## GAME_ASSET_CLASSES.md, so this fixture no longer needs KEY_VARIANT/KEY_FACINGS/KEY_DEFAULT_FACING).
extends RefCounted

const HIDDEN_XFORM := Transform2D(0.0, Vector2.ZERO, 0.0, Vector2.ZERO)

const KEY_PAGE := &"page"
const KEY_UV := &"uv"
const VARIANT_WIND := &"wind"
const PARAM_SDF_ATLAS := &"sdf_atlas"
const PARAM_COLOR_ATLAS := &"color_atlas"
const PARAM_SPREAD_CELLS := &"spread_cells"
const PARAM_ATLAS_UV_RECT := &"atlas_uv_rect"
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


static func get_dynamic_material_template(page: int) -> ShaderMaterial:
	return get_static_material(page, "base")
