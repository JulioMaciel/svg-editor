class_name ShaderTileCell
extends RefCounted
## One cell of a ShaderTileGrid: a shape id, an independent x/y size (fraction of MAX_RADIUS_CELLS,
## so a circle/square use size_x as their radius and a rect uses size_x/size_y as half-extents),
## a rotation (0..1 turns), and either a flat color or a linked TextureLibrary recipe id (-1:
## unlinked/flat, mirrors EdgeData.style / FaceData.palette_color_id's resolved-cache convention).
## See CLAUDE.md "Shader Tiles" plan for the full design. Plain data + RGBA-texel encode/decode —
## ShaderTileCodegen's shader decodes the exact same layout from the exported control texture.
##
## Encoding is two texels per cell (kept as two Colors here; ShaderTileGrid packs them into the actual
## control-texture Image): the "shape" texel is {r: shape_id/255, g: size_x, b: size_y,
## a: rotation}; the "color" texel is {r,g,b: flat color, a: 0} when unlinked, or
## {r: recipe_id/255, g:0, b:0, a: 1} when linked to a recipe — the color texel's alpha is the
## flat/recipe mode flag (mirrors marker-color-match being the one place this app overloads a plain
## color field, see ShaderCodegen). Every channel is quantized to the nearest 1/255 step on encode,
## matching what an actual RGBA8 Image will store, so round-tripping through encode/decode behaves
## exactly like round-tripping through a real exported PNG.

enum Shape { NONE, SQUARE, RECT, CIRCLE }

## Perf guardrail (see CLAUDE.md "Shader Tiles" — keeps a 3x3 neighbor sample sufficient for any
## shape's blob radius): size_x/size_y of 1.0 decodes to this many grid cells.
const MAX_RADIUS_CELLS := 1.5

var shape: int = Shape.NONE
var size_x: float = 0.5
var size_y: float = 0.5
var rotation: float = 0.0  # turns, 0..1
var color: Color = Color.WHITE
var recipe_id: int = -1  # -1: flat `color`; >=0: linked TextureLibrary recipe marker index


func _init(p_shape: int = Shape.NONE, p_size_x: float = 0.5, p_size_y: float = 0.5,
		p_rotation: float = 0.0, p_color: Color = Color.WHITE, p_recipe_id: int = -1) -> void:
	shape = p_shape
	size_x = p_size_x
	size_y = p_size_y
	rotation = p_rotation
	color = p_color
	recipe_id = p_recipe_id


static func _quantize(v: float) -> float:
	return roundf(clampf(v, 0.0, 1.0) * 255.0) / 255.0


func encode_shape_texel() -> Color:
	return Color(_quantize(float(shape) / 255.0), _quantize(size_x), _quantize(size_y), _quantize(rotation))


func encode_color_texel() -> Color:
	if recipe_id < 0:
		return Color(_quantize(color.r), _quantize(color.g), _quantize(color.b), 0.0)
	return Color(_quantize(float(recipe_id) / 255.0), 0.0, 0.0, 1.0)


static func decode(shape_texel: Color, color_texel: Color) -> ShaderTileCell:
	var cell := ShaderTileCell.new()
	cell.shape = roundi(shape_texel.r * 255.0)
	cell.size_x = shape_texel.g
	cell.size_y = shape_texel.b
	cell.rotation = shape_texel.a
	if color_texel.a < 0.5:
		cell.recipe_id = -1
		cell.color = Color(color_texel.r, color_texel.g, color_texel.b, 1.0)
	else:
		cell.recipe_id = roundi(color_texel.r * 255.0)
		cell.color = Color.WHITE
	return cell


func radius_x() -> float:
	return size_x * MAX_RADIUS_CELLS


func radius_y() -> float:
	return size_y * MAX_RADIUS_CELLS


func to_json() -> Dictionary:
	var d := {"shape": shape, "size_x": size_x, "size_y": size_y, "rotation": rotation}
	if recipe_id >= 0:
		d["recipe_id"] = recipe_id
	else:
		d["color"] = color.to_html(true)
	return d


static func from_json(d: Dictionary) -> ShaderTileCell:
	var cell := ShaderTileCell.new(
		int(d.get("shape", Shape.NONE)),
		float(d.get("size_x", 0.5)),
		float(d.get("size_y", 0.5)),
		float(d.get("rotation", 0.0)))
	if d.has("recipe_id"):
		cell.recipe_id = int(d["recipe_id"])
	else:
		cell.color = Color.html(String(d.get("color", "ffffffff")))
	return cell
