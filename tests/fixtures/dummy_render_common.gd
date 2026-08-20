## Test fixture standing in for a real, per-export-generated _render_common.gd (see
## documents/asset_class_writer.gd / documents/asset_class_writer_test.gd) -- not itself under test,
## just needs to expose the same shape StaticAssets'/DynamicAssets' generated inner classes call
## into, using only files this repo actually ships (res://icon.svg, res://tests/fixtures/dummy.gdshader).
extends RefCounted

const HIDDEN_XFORM := Transform2D(0.0, Vector2.ZERO, 0.0, Vector2.ZERO)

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
