class_name ShaderCodegen
extends RefCounted
## Pure TextureGraph -> GLSL. `recipe_function` topo-sorts a graph from its Output node and emits
## one `vec4 recipe_<id>(vec2 uv) { ... }` function. `library_shader` wraps every TextureLibrary
## recipe's function plus a `fragment()` that matches the sprite's own sampled albedo against each
## recipe's marker color (within EPSILON) and substitutes that recipe's procedural color — one
## shared shader covers every textured asset, in both the game and the editor's live bake preview.

const EPSILON := 0.02  # marker-color match tolerance (absorbs SVG anti-aliasing / import compression)


## One recipe's `vec4 recipe_<id>(vec2 uv)` function body. `uv` is expected to already be in
## source-pixel units (see `library_shader`) so a pattern's scale is consistent at any sprite size.
static func recipe_function(recipe: TextureRecipe) -> String:
	var graph := recipe.graph
	var root := graph.find_by_type(TextureNodeTypes.TYPE_OUTPUT)
	var lines := PackedStringArray()
	lines.append("vec4 recipe_%d(vec2 uv) {" % recipe.id)
	if root == -1:
		lines.append("    return vec4(1.0, 0.0, 1.0, 1.0);")  # no Output node — magenta error color
		lines.append("}")
		return "\n".join(lines)
	var order := graph.topo_sort_from(root)
	if order.is_empty():
		lines.append("    return vec4(1.0, 0.0, 1.0, 1.0);")  # cycle — same error color
		lines.append("}")
		return "\n".join(lines)
	var var_names: Dictionary = {}
	for id in order:
		var_names[id] = "n%d" % id
	for id in order:
		var n: TextureGraph.NodeEntry = graph.get_node(id)
		var def := TextureNodeTypes.get_def(n.type)
		if def == null:
			continue
		var ins: Dictionary = {}
		for port_def in def.inputs:
			var src_id: int = n.inputs.get(port_def.name, -1)
			ins[port_def.name] = var_names.get(src_id, _zero_literal(port_def.port_type))
		var body: String = def.glsl.call(ins, n.params, var_names[id])
		for body_line in body.split("\n"):
			lines.append("    " + body_line)
	lines.append("    return %s;" % var_names[root])
	lines.append("}")
	return "\n".join(lines)


## The full `textures.gdshader` source for every recipe in `library` — one canvas_item shader
## shared by every textured game sprite.
static func library_shader(library: TextureLibrary) -> String:
	var lines := PackedStringArray()
	lines.append("shader_type canvas_item;")
	lines.append("")
	lines.append("uniform float pattern_scale = 1.0;")  # lets a re-rasterized preview match the canvas/native density
	lines.append("")
	for recipe in library.recipes():
		lines.append(recipe_function(recipe))
		lines.append("")
	lines.append("void fragment() {")
	lines.append("    vec4 src = texture(TEXTURE, UV);")
	lines.append("    vec2 pixel_uv = UV / TEXTURE_PIXEL_SIZE;")  # source-pixel coords, zoom-independent
	lines.append("    vec4 result = src;")
	for recipe in library.recipes():
		var c := recipe.marker_color
		lines.append("    if (distance(src, vec4(%s, %s, %s, %s)) < %s) {" % [
			_n(c.r), _n(c.g), _n(c.b), _n(c.a), _n(EPSILON)])
		lines.append("        result = recipe_%d((pixel_uv * pattern_scale) / %s);" % [recipe.id, _n(maxf(recipe.tiling, 0.0001))])
		lines.append("    }")
	lines.append("    COLOR = result;")
	lines.append("}")
	return "\n".join(lines)


## One recipe rendered standalone (not marker-matched): `COLOR = recipe_<id>(UV)` over the full
## 0..1 quad — used by TextureBaker to render exactly one tile period for a live canvas preview.
static func preview_shader(recipe: TextureRecipe) -> String:
	var lines := PackedStringArray()
	lines.append("shader_type canvas_item;")
	lines.append("")
	lines.append(recipe_function(recipe))
	lines.append("")
	lines.append("void fragment() {")
	lines.append("    COLOR = recipe_%d(UV);" % recipe.id)
	lines.append("}")
	return "\n".join(lines)


static func _zero_literal(port_type: int) -> String:
	match port_type:
		TextureNodeTypes.PortType.FLOAT:
			return "0.0"
		TextureNodeTypes.PortType.VEC2:
			return "vec2(0.0)"
		_:
			return "vec4(0.0)"


static func _n(v: float) -> String:
	return String.num(v, 6)
