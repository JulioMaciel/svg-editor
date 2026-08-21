## Test fixture standing in for a real, per-export-generated _render_common.gd (see
## documents/asset_class_writer.gd / documents/asset_class_writer_test.gd) -- not itself under test,
## just needs to expose the same shape StaticAssets'/DynamicAssets' generated inner classes call
## into, using only files this repo actually ships (res://icon.svg, res://tests/fixtures/dummy.gdshader).
## Must keep its KEY_*/PARAM_*/VARIANT_WIND constants in sync with build_render_common_source's own
## (2026-08-21 (4)) -- both static_assets.gd's/dynamic_assets.gd's generated `spawn()`/`Renderer`
## bodies read `_ROWS` entries and set shader parameters through these, not raw string literals.
extends RefCounted

const HIDDEN_XFORM := Transform2D(0.0, Vector2.ZERO, 0.0, Vector2.ZERO)

const KEY_PAGE := &"page"
const KEY_VARIANT := &"variant"
const KEY_UV := &"uv"
const KEY_FACINGS := &"facings"
const KEY_DEFAULT_FACING := &"default_facing"
const VARIANT_WIND := &"wind"
const PARAM_SDF_ATLAS := &"sdf_atlas"
const PARAM_COLOR_ATLAS := &"color_atlas"
const PARAM_SPREAD_CELLS := &"spread_cells"
const PARAM_ATLAS_UV_RECT := &"atlas_uv_rect"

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
