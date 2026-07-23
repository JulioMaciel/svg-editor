class_name HandPaintedDemoRecipes
extends RefCounted
## Builds 5 sample TextureRecipes meant for the hand-painted-texture fill (`FaceData.pattern_recipe`
## + Pattern paint mode — see `.claude/docs/HAND_PAINTED_TEXTURES.md`), not for marker-match
## painting like `DemoTextureRecipes`'s 22 recipes. Each graph references the new `paint_color`
## node (multiplied by a grayscale pattern mask), so linking one of these to a shape and picking
## any tint color actually varies the fill instead of rendering flat — the whole point of the
## feature. `add_to(lib)` is additive and idempotent: it loads into an existing (possibly
## user-modified) library and skips any recipe whose name already exists, so it's safe to re-run
## (same "safe to re-run" convention as `tools/migrate_projects_to_store.gd`).

const _NAMES := [
	"Canvas Weave", "Rough Plaster", "Hatched Ink", "Speckled Stone", "Soft Brush Strokes",
]
const _TILINGS := [24.0, 20.0, 28.0, 18.0, 22.0]
## Spread around the hue wheel, away from DemoTextureRecipes' two rings and the 0.5-gray stub
## recipe, at a fixed mid saturation/value so none of them are meant to be mistaken for a "real"
## marker color in normal use (these are picked via the id-link, not painted by color match).
const _MARKER_HUES := [0.08, 0.30, 0.52, 0.68, 0.86]


static func add_to(lib: TextureLibrary) -> int:
	var existing_names: Dictionary = {}
	for r in lib.recipes():
		existing_names[r.name] = true
	var builders: Array[Callable] = [
		_build_canvas_weave, _build_rough_plaster, _build_hatched_ink,
		_build_speckled_stone, _build_soft_brush_strokes,
	]
	var added := 0
	for i in _NAMES.size():
		var name: String = _NAMES[i]
		if existing_names.has(name):
			continue
		var marker := _free_marker(lib, _MARKER_HUES[i])
		var id := lib.add(name, marker, _TILINGS[i])
		builders[i].call(lib.get_recipe(id).graph)
		added += 1
	return added


static func _free_marker(lib: TextureLibrary, hue: float) -> Color:
	var c := Color.from_hsv(hue, 0.5, 0.5)
	var jitter := 0.0
	while not lib.is_marker_available(c) and jitter < 1.0:
		jitter += 0.05
		c = Color.from_hsv(fposmod(hue + jitter, 1.0), 0.5, 0.5)
	return c


static func _pos(col: int, row: int) -> Vector2:
	return Vector2(col * 220.0, row * 140.0)


## A grayscale "shade" node feeding a Gradient (black/white-ish, so it reads as pure brightness
## variation with zero hue of its own) that then Multiplies onto paint_color — the one idiom every
## recipe below shares: pattern mask x chosen tint, never a fixed hardcoded color.
static func _shade_multiply(g: TextureGraph, mask: int, dark: Color, light: Color, paint: int, out_col: int, out_row: int) -> int:
	var gradient := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {&"color_a": dark, &"color_b": light}, _pos(out_col - 1, out_row))
	g.connect_input(gradient, &"t", mask)
	var multiply := g.add_node(TextureNodeTypes.TYPE_MULTIPLY, {}, _pos(out_col, out_row))
	g.connect_input(multiply, &"a", gradient)
	g.connect_input(multiply, &"b", paint)
	return multiply


# 1. Canvas Weave — a fine checker grid, barely brighter/dimmer than flat, multiplied onto
#    paint_color: reads as woven canvas/linen fabric in whatever color it's painted (4 nodes).
static func _build_canvas_weave(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var checker := g.add_node(TextureNodeTypes.TYPE_CHECKER, {
		&"scale": 40.0, &"color_a": Color(0.82, 0.82, 0.82), &"color_b": Color(1.0, 1.0, 1.0),
	}, _pos(1, 0))
	var paint := g.add_node(TextureNodeTypes.TYPE_PAINT_COLOR, {}, _pos(1, 1))
	var multiply := g.add_node(TextureNodeTypes.TYPE_MULTIPLY, {}, _pos(2, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(3, 0))
	g.connect_input(checker, &"uv", uv)
	g.connect_input(multiply, &"a", checker)
	g.connect_input(multiply, &"b", paint)
	g.connect_input(output, &"color", multiply)


# 2. Rough Plaster — blocky value-noise brightness mottling multiplied onto paint_color: reads as
#    a hand-troweled plaster/stucco coat in whatever color it's painted (6 nodes).
static func _build_rough_plaster(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var noise := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 9.0, &"seed": 15.0}, _pos(1, 0))
	var remap := g.add_node(TextureNodeTypes.TYPE_REMAP, {
		&"in_min": 0.25, &"in_max": 0.75, &"out_min": 0.0, &"out_max": 1.0,
	}, _pos(2, 0))
	g.connect_input(noise, &"uv", uv)
	g.connect_input(remap, &"value", noise)
	var paint := g.add_node(TextureNodeTypes.TYPE_PAINT_COLOR, {}, _pos(2, 1))
	var multiply := _shade_multiply(g, remap, Color(0.72, 0.72, 0.72), Color(1.0, 1.0, 1.0), paint, 4, 0)
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(5, 0))
	g.connect_input(output, &"color", multiply)


# 3. Hatched Ink — parallel hatch lines multiplied onto paint_color: reads as ink/pencil crosshatch
#    shading in whatever color it's painted (4 nodes).
static func _build_hatched_ink(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var stripes := g.add_node(TextureNodeTypes.TYPE_STRIPES, {
		&"scale": 26.0, &"color_a": Color(0.20, 0.20, 0.20), &"color_b": Color(1.0, 1.0, 1.0),
	}, _pos(1, 0))
	var paint := g.add_node(TextureNodeTypes.TYPE_PAINT_COLOR, {}, _pos(1, 1))
	var multiply := g.add_node(TextureNodeTypes.TYPE_MULTIPLY, {}, _pos(2, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(3, 0))
	g.connect_input(stripes, &"uv", uv)
	g.connect_input(multiply, &"a", stripes)
	g.connect_input(multiply, &"b", paint)
	g.connect_input(output, &"color", multiply)


# 4. Speckled Stone — voronoi cell-distance sharpened into a mottled fleck mask multiplied onto
#    paint_color: reads as speckled/pebbled stone in whatever color it's painted (6 nodes).
static func _build_speckled_stone(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var voronoi := g.add_node(TextureNodeTypes.TYPE_VORONOI, {&"scale": 11.0, &"seed": 8.0}, _pos(1, 0))
	var smoothstep := g.add_node(TextureNodeTypes.TYPE_SMOOTHSTEP, {&"edge0": 0.15, &"edge1": 0.4}, _pos(2, 0))
	g.connect_input(voronoi, &"uv", uv)
	g.connect_input(smoothstep, &"value", voronoi)
	var paint := g.add_node(TextureNodeTypes.TYPE_PAINT_COLOR, {}, _pos(2, 1))
	var multiply := _shade_multiply(g, smoothstep, Color(0.6, 0.6, 0.6), Color(1.0, 1.0, 1.0), paint, 4, 0)
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(5, 0))
	g.connect_input(output, &"color", multiply)


# 5. Soft Brush Strokes — smooth perlin-driven contrast (organic, not blocky) multiplied onto
#    paint_color: reads as visible loose hand-brushed strokes in whatever color it's painted (6 nodes).
static func _build_soft_brush_strokes(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var perlin := g.add_node(TextureNodeTypes.TYPE_PERLIN, {&"scale": 5.0, &"seed": 44.0}, _pos(1, 0))
	var smoothstep := g.add_node(TextureNodeTypes.TYPE_SMOOTHSTEP, {&"edge0": 0.35, &"edge1": 0.65}, _pos(2, 0))
	g.connect_input(perlin, &"uv", uv)
	g.connect_input(smoothstep, &"value", perlin)
	var paint := g.add_node(TextureNodeTypes.TYPE_PAINT_COLOR, {}, _pos(2, 1))
	var multiply := _shade_multiply(g, smoothstep, Color(0.68, 0.68, 0.68), Color(1.0, 1.0, 1.0), paint, 4, 0)
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(5, 0))
	g.connect_input(output, &"color", multiply)
