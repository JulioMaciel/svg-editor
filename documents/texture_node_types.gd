class_name TextureNodeTypes
extends RefCounted
## Pure registry of texture-graph node type definitions: each type's input ports, single output
## type, tunable params, and a GLSL code-generation function. ShaderCodegen looks up a node's
## TypeDef by its `type` id to emit that node's line(s) into a recipe function body. New node
## types extend this registry only — TextureGraph/ShaderCodegen never special-case a type by name.

enum PortType { FLOAT, VEC2, VEC4 }

const TYPE_UV := &"uv"
const TYPE_PAINT_COLOR := &"paint_color"
const TYPE_COLOR_CONSTANT := &"color_constant"
const TYPE_VALUE_NOISE := &"value_noise"
const TYPE_PERLIN := &"perlin"
const TYPE_VORONOI := &"voronoi"
const TYPE_GRADIENT := &"gradient"
const TYPE_CHECKER := &"checker"
const TYPE_STRIPES := &"stripes"
const TYPE_MIX := &"mix"
const TYPE_ADD := &"add"
const TYPE_MULTIPLY := &"multiply"
const TYPE_CLAMP := &"clamp"
const TYPE_REMAP := &"remap"
const TYPE_SMOOTHSTEP := &"smoothstep"
const TYPE_OUTPUT := &"output"

class PortDef:
	var name: StringName
	var port_type: int
	func _init(p_name: StringName, p_type: int) -> void:
		name = p_name
		port_type = p_type

class ParamDef:
	var name: StringName
	var param_type: int      # PortType.FLOAT or PortType.VEC4 (color)
	var default: Variant
	var min_value: float     # FLOAT params only — slider/spinbox range
	var max_value: float
	var step: float
	var description: String  # short tooltip text, shown on the param row's label
	func _init(p_name: StringName, p_type: int, p_default: Variant, p_min: float = 0.0,
			p_max: float = 1.0, p_step: float = 0.01, p_description: String = "") -> void:
		name = p_name
		param_type = p_type
		default = p_default
		min_value = p_min
		max_value = p_max
		step = p_step
		description = p_description

class NodeTypeDef:
	var id: StringName
	var label: String
	var inputs: Array[PortDef] = []
	var output_type: int             # the single output port "out"'s type
	var params: Array[ParamDef] = []
	var glsl: Callable                # (ins: Dictionary, params: Dictionary, out_var: String) -> String
	var description: String          # short tooltip text, shown on the node's title bar

	func _init(p_id: StringName, p_label: String, p_inputs: Array[PortDef], p_output_type: int,
			p_params: Array[ParamDef], p_glsl: Callable, p_description: String = "") -> void:
		id = p_id
		label = p_label
		inputs = p_inputs
		output_type = p_output_type
		params = p_params
		glsl = p_glsl
		description = p_description


static func glsl_type(port_type: int) -> String:
	match port_type:
		PortType.FLOAT:
			return "float"
		PortType.VEC2:
			return "vec2"
		_:
			return "vec4"


static func get_def(type_id: StringName) -> NodeTypeDef:
	_ensure_built()
	return _defs.get(type_id)


static func ids() -> Array[StringName]:
	_ensure_built()
	var out: Array[StringName] = []
	for k in _defs.keys():
		out.append(k)
	return out


# --- Registry construction (lazy, once) -------------------------------------
static var _defs: Dictionary[StringName, NodeTypeDef] = {}


static func _ensure_built() -> void:
	if not _defs.is_empty():
		return
	_defs[TYPE_UV] = NodeTypeDef.new(TYPE_UV, "UV", [], PortType.VEC2, [],
		Callable(TextureNodeTypes, &"_glsl_uv"),
		"The pixel's own tile-space position. Feed this into scale/pattern nodes.")
	_defs[TYPE_PAINT_COLOR] = NodeTypeDef.new(TYPE_PAINT_COLOR, "Paint Color", [], PortType.VEC4, [],
		Callable(TextureNodeTypes, &"_glsl_paint_color"),
		"The color the user painted this shape with (hand-painted texture fill only — white/no-op elsewhere).")
	_defs[TYPE_COLOR_CONSTANT] = NodeTypeDef.new(TYPE_COLOR_CONSTANT, "Color", [], PortType.VEC4,
		[ParamDef.new(&"color", PortType.VEC4, Color.WHITE, 0.0, 1.0, 0.01, "The constant color")],
		Callable(TextureNodeTypes, &"_glsl_color_constant"),
		"A flat, unchanging color.")
	_defs[TYPE_GRADIENT] = NodeTypeDef.new(TYPE_GRADIENT, "Gradient",
		[PortDef.new(&"t", PortType.FLOAT)], PortType.VEC4,
		[ParamDef.new(&"color_a", PortType.VEC4, Color.BLACK, 0.0, 1.0, 0.01, "Color at t = 0"),
			ParamDef.new(&"color_b", PortType.VEC4, Color.WHITE, 0.0, 1.0, 0.01, "Color at t = 1")],
		Callable(TextureNodeTypes, &"_glsl_gradient"),
		"Blends between two colors by the incoming t value (0-1).")
	_defs[TYPE_CHECKER] = NodeTypeDef.new(TYPE_CHECKER, "Checker",
		[PortDef.new(&"uv", PortType.VEC2)], PortType.VEC4,
		[ParamDef.new(&"scale", PortType.FLOAT, 8.0, 1.0, 64.0, 1.0, "Tile repeat count across the pattern"),
			ParamDef.new(&"color_a", PortType.VEC4, Color.BLACK, 0.0, 1.0, 0.01, "First square color"),
			ParamDef.new(&"color_b", PortType.VEC4, Color.WHITE, 0.0, 1.0, 0.01, "Second square color")],
		Callable(TextureNodeTypes, &"_glsl_checker"),
		"Classic two-color checkerboard pattern.")
	_defs[TYPE_STRIPES] = NodeTypeDef.new(TYPE_STRIPES, "Stripes",
		[PortDef.new(&"uv", PortType.VEC2)], PortType.VEC4,
		[ParamDef.new(&"scale", PortType.FLOAT, 8.0, 1.0, 64.0, 1.0, "Tile repeat count across the pattern"),
			ParamDef.new(&"color_a", PortType.VEC4, Color.BLACK, 0.0, 1.0, 0.01, "First stripe color"),
			ParamDef.new(&"color_b", PortType.VEC4, Color.WHITE, 0.0, 1.0, 0.01, "Second stripe color")],
		Callable(TextureNodeTypes, &"_glsl_stripes"),
		"Alternating vertical stripes.")
	_defs[TYPE_VALUE_NOISE] = NodeTypeDef.new(TYPE_VALUE_NOISE, "Value Noise",
		[PortDef.new(&"uv", PortType.VEC2)], PortType.FLOAT,
		[ParamDef.new(&"scale", PortType.FLOAT, 8.0, 1.0, 64.0, 1.0, "Tile repeat count across the pattern"),
			ParamDef.new(&"seed", PortType.FLOAT, 0.0, -100.0, 100.0, 1.0, "Changes which random pattern is generated")],
		Callable(TextureNodeTypes, &"_glsl_value_noise"),
		"Blocky random noise (0-1), smoothly interpolated between grid cells.")
	_defs[TYPE_PERLIN] = NodeTypeDef.new(TYPE_PERLIN, "Perlin",
		[PortDef.new(&"uv", PortType.VEC2)], PortType.FLOAT,
		[ParamDef.new(&"scale", PortType.FLOAT, 8.0, 1.0, 64.0, 1.0, "Tile repeat count across the pattern"),
			ParamDef.new(&"seed", PortType.FLOAT, 0.0, -100.0, 100.0, 1.0, "Changes which random pattern is generated")],
		Callable(TextureNodeTypes, &"_glsl_perlin"),
		"Smooth, organic gradient noise (0-1) — less blocky than Value Noise.")
	_defs[TYPE_VORONOI] = NodeTypeDef.new(TYPE_VORONOI, "Voronoi",
		[PortDef.new(&"uv", PortType.VEC2)], PortType.FLOAT,
		[ParamDef.new(&"scale", PortType.FLOAT, 8.0, 1.0, 64.0, 1.0, "Tile repeat count across the pattern"),
			ParamDef.new(&"seed", PortType.FLOAT, 0.0, -100.0, 100.0, 1.0, "Changes which random pattern is generated")],
		Callable(TextureNodeTypes, &"_glsl_voronoi"),
		"Cellular noise — distance (0-1) to the nearest random point per tile.")
	_defs[TYPE_MIX] = NodeTypeDef.new(TYPE_MIX, "Mix",
		[PortDef.new(&"a", PortType.VEC4), PortDef.new(&"b", PortType.VEC4), PortDef.new(&"t", PortType.FLOAT)],
		PortType.VEC4, [], Callable(TextureNodeTypes, &"_glsl_mix"),
		"Blends colors a and b by t (0 = all a, 1 = all b).")
	_defs[TYPE_ADD] = NodeTypeDef.new(TYPE_ADD, "Add",
		[PortDef.new(&"a", PortType.VEC4), PortDef.new(&"b", PortType.VEC4)], PortType.VEC4, [],
		Callable(TextureNodeTypes, &"_glsl_add"),
		"Adds two colors together (channel-wise).")
	_defs[TYPE_MULTIPLY] = NodeTypeDef.new(TYPE_MULTIPLY, "Multiply",
		[PortDef.new(&"a", PortType.VEC4), PortDef.new(&"b", PortType.VEC4)], PortType.VEC4, [],
		Callable(TextureNodeTypes, &"_glsl_multiply"),
		"Multiplies two colors together (channel-wise) — darkens/tints.")
	_defs[TYPE_CLAMP] = NodeTypeDef.new(TYPE_CLAMP, "Clamp",
		[PortDef.new(&"value", PortType.FLOAT)], PortType.FLOAT,
		[ParamDef.new(&"min", PortType.FLOAT, 0.0, 0.0, 1.0, 0.01, "Lowest allowed value"),
			ParamDef.new(&"max", PortType.FLOAT, 1.0, 0.0, 1.0, 0.01, "Highest allowed value")],
		Callable(TextureNodeTypes, &"_glsl_clamp"),
		"Restricts a value to the min/max range.")
	_defs[TYPE_REMAP] = NodeTypeDef.new(TYPE_REMAP, "Remap",
		[PortDef.new(&"value", PortType.FLOAT)], PortType.FLOAT,
		[ParamDef.new(&"in_min", PortType.FLOAT, 0.0, 0.0, 1.0, 0.01, "Lower bound of the input range"),
			ParamDef.new(&"in_max", PortType.FLOAT, 1.0, 0.0, 1.0, 0.01, "Upper bound of the input range"),
			ParamDef.new(&"out_min", PortType.FLOAT, 0.0, 0.0, 1.0, 0.01, "Lower bound of the output range"),
			ParamDef.new(&"out_max", PortType.FLOAT, 1.0, 0.0, 1.0, 0.01, "Upper bound of the output range")],
		Callable(TextureNodeTypes, &"_glsl_remap"),
		"Rescales a value from one range to another.")
	_defs[TYPE_SMOOTHSTEP] = NodeTypeDef.new(TYPE_SMOOTHSTEP, "Smoothstep",
		[PortDef.new(&"value", PortType.FLOAT)], PortType.FLOAT,
		[ParamDef.new(&"edge0", PortType.FLOAT, 0.0, 0.0, 1.0, 0.01, "Value below which the result is 0"),
			ParamDef.new(&"edge1", PortType.FLOAT, 1.0, 0.0, 1.0, 0.01, "Value above which the result is 1")],
		Callable(TextureNodeTypes, &"_glsl_smoothstep"),
		"Smoothly curves a value from 0 to 1 between edge0 and edge1 — softens hard transitions.")
	_defs[TYPE_OUTPUT] = NodeTypeDef.new(TYPE_OUTPUT, "Output",
		[PortDef.new(&"color", PortType.VEC4)], PortType.VEC4, [],
		Callable(TextureNodeTypes, &"_glsl_output"),
		"The final color painted onto the texture. Every recipe needs exactly one of these.")


# --- GLSL generators (one per node type) -------------------------------------
static func _glsl_uv(_ins: Dictionary, _params: Dictionary, out_var: String) -> String:
	return "vec2 %s = uv;" % out_var


static func _glsl_paint_color(_ins: Dictionary, _params: Dictionary, out_var: String) -> String:
	return "vec4 %s = paint_color;" % out_var


static func _glsl_color_constant(_ins: Dictionary, params: Dictionary, out_var: String) -> String:
	return "vec4 %s = %s;" % [out_var, _color_literal(params[&"color"])]


static func _glsl_gradient(ins: Dictionary, params: Dictionary, out_var: String) -> String:
	return "vec4 %s = mix(%s, %s, clamp(%s, 0.0, 1.0));" % [
		out_var, _color_literal(params[&"color_a"]), _color_literal(params[&"color_b"]), ins[&"t"]]


static func _glsl_checker(ins: Dictionary, params: Dictionary, out_var: String) -> String:
	var lines := PackedStringArray()
	lines.append("vec2 %s_cell = floor(%s * %s);" % [out_var, ins[&"uv"], _n(params[&"scale"])])
	lines.append("float %s_parity = mod(%s_cell.x + %s_cell.y, 2.0);" % [out_var, out_var, out_var])
	lines.append("vec4 %s = mix(%s, %s, %s_parity);" % [
		out_var, _color_literal(params[&"color_a"]), _color_literal(params[&"color_b"]), out_var])
	return "\n".join(lines)


static func _glsl_stripes(ins: Dictionary, params: Dictionary, out_var: String) -> String:
	var lines := PackedStringArray()
	lines.append("float %s_t = step(0.5, fract(%s.x * %s));" % [out_var, ins[&"uv"], _n(params[&"scale"])])
	lines.append("vec4 %s = mix(%s, %s, %s_t);" % [
		out_var, _color_literal(params[&"color_a"]), _color_literal(params[&"color_b"]), out_var])
	return "\n".join(lines)


## Tiling-safe value noise: hashes the integer cell `floor(uv*scale)` modulo the period (== scale,
## itself an integer count of repeats) so the pattern wraps with zero seam, then bilerps the 4
## corner hashes by the fractional cell position. Quality is adequate for the "minimalist" textures
## this app targets; perlin/voronoi can register as additional node types later without any
## architecture change.
static func _glsl_value_noise(ins: Dictionary, params: Dictionary, out_var: String) -> String:
	var lines := PackedStringArray()
	var scale := _n(params[&"scale"])
	var seed := _n(params[&"seed"])
	lines.append("vec2 %s_p = %s * %s;" % [out_var, ins[&"uv"], scale])
	lines.append("vec2 %s_i = floor(%s_p);" % [out_var, out_var])
	lines.append("vec2 %s_f = fract(%s_p);" % [out_var, out_var])
	lines.append("vec2 %s_period = vec2(max(%s, 1.0));" % [out_var, scale])
	for suffix in ["00", "10", "01", "11"]:
		var dx := 1.0 if suffix[0] == "1" else 0.0
		var dy := 1.0 if suffix[1] == "1" else 0.0
		lines.append("float %s_h%s = fract(sin(dot(mod(%s_i + vec2(%s, %s), %s_period), vec2(127.1, 311.7)) + %s) * 43758.5453);" % [
			out_var, suffix, out_var, _n(dx), _n(dy), out_var, seed])
	lines.append("float %s = mix(mix(%s_h00, %s_h10, %s_f.x), mix(%s_h01, %s_h11, %s_f.x), %s_f.y);" % [
		out_var, out_var, out_var, out_var, out_var, out_var, out_var, out_var])
	return "\n".join(lines)


## Tiling-safe Perlin (gradient) noise: same `floor`/`fract`/`mod`-by-period cell scheme as
## value_noise, but each corner hashes to a gradient *angle* instead of a scalar — the bilerp uses
## the corner's gradient dotted with the offset to the sample point, then a quintic (Perlin
## "improved") fade curve instead of linear, giving smoother, less axis-aligned-looking noise.
## Theoretical range is ~[-0.707, 0.707]; remapped by *0.5+0.5 to land in ~[0, 1] like value_noise.
static func _glsl_perlin(ins: Dictionary, params: Dictionary, out_var: String) -> String:
	var lines := PackedStringArray()
	var scale := _n(params[&"scale"])
	var seed := _n(params[&"seed"])
	lines.append("vec2 %s_p = %s * %s;" % [out_var, ins[&"uv"], scale])
	lines.append("vec2 %s_i = floor(%s_p);" % [out_var, out_var])
	lines.append("vec2 %s_f = fract(%s_p);" % [out_var, out_var])
	lines.append("vec2 %s_period = vec2(max(%s, 1.0));" % [out_var, scale])
	for suffix in ["00", "10", "01", "11"]:
		var dx := 1.0 if suffix[0] == "1" else 0.0
		var dy := 1.0 if suffix[1] == "1" else 0.0
		lines.append("float %s_a%s = fract(sin(dot(mod(%s_i + vec2(%s, %s), %s_period), vec2(127.1, 311.7)) + %s) * 43758.5453) * 6.2831853;" % [
			out_var, suffix, out_var, _n(dx), _n(dy), out_var, seed])
		lines.append("float %s_d%s = dot(vec2(cos(%s_a%s), sin(%s_a%s)), %s_f - vec2(%s, %s));" % [
			out_var, suffix, out_var, suffix, out_var, suffix, out_var, _n(dx), _n(dy)])
	lines.append("vec2 %s_u = %s_f * %s_f * %s_f * (%s_f * (%s_f * 6.0 - 15.0) + 10.0);" % [
		out_var, out_var, out_var, out_var, out_var, out_var])
	lines.append("float %s = mix(mix(%s_d00, %s_d10, %s_u.x), mix(%s_d01, %s_d11, %s_u.x), %s_u.y) * 0.5 + 0.5;" % [
		out_var, out_var, out_var, out_var, out_var, out_var, out_var, out_var])
	return "\n".join(lines)


## Tiling-safe Voronoi (F1 cellular) noise: hashes a feature point inside each of the current cell's
## 3x3 neighbors — neighbor cell *coordinates* wrap by the period before hashing (same trick as
## value_noise/perlin) so feature points repeat with zero seam, while the spatial offset used for
## the distance itself stays unwrapped. Outputs the distance to the nearest feature point, clamped
## to [0, 1] (typical F1 distances stay well under 1 for scale >= ~4).
static func _glsl_voronoi(ins: Dictionary, params: Dictionary, out_var: String) -> String:
	var lines := PackedStringArray()
	var scale := _n(params[&"scale"])
	var seed := _n(params[&"seed"])
	lines.append("vec2 %s_p = %s * %s;" % [out_var, ins[&"uv"], scale])
	lines.append("vec2 %s_i = floor(%s_p);" % [out_var, out_var])
	lines.append("vec2 %s_f = fract(%s_p);" % [out_var, out_var])
	lines.append("vec2 %s_period = vec2(max(%s, 1.0));" % [out_var, scale])
	lines.append("float %s_d = 8.0;" % out_var)
	lines.append("for (int %s_y = -1; %s_y <= 1; %s_y++) {" % [out_var, out_var, out_var])
	lines.append("    for (int %s_x = -1; %s_x <= 1; %s_x++) {" % [out_var, out_var, out_var])
	lines.append("        vec2 %s_n = vec2(float(%s_x), float(%s_y));" % [out_var, out_var, out_var])
	lines.append("        vec2 %s_cell = mod(%s_i + %s_n, %s_period);" % [out_var, out_var, out_var, out_var])
	lines.append("        vec2 %s_h = vec2(fract(sin(dot(%s_cell, vec2(127.1, 311.7)) + %s) * 43758.5453), fract(sin(dot(%s_cell, vec2(269.5, 183.3)) + %s) * 43758.5453));" % [
		out_var, out_var, seed, out_var, seed])
	lines.append("        vec2 %s_diff = %s_n + %s_h - %s_f;" % [out_var, out_var, out_var, out_var])
	lines.append("        %s_d = min(%s_d, length(%s_diff));" % [out_var, out_var, out_var])
	lines.append("    }")
	lines.append("}")
	lines.append("float %s = clamp(%s_d, 0.0, 1.0);" % [out_var, out_var])
	return "\n".join(lines)


static func _glsl_mix(ins: Dictionary, _params: Dictionary, out_var: String) -> String:
	return "vec4 %s = mix(%s, %s, clamp(%s, 0.0, 1.0));" % [out_var, ins[&"a"], ins[&"b"], ins[&"t"]]


static func _glsl_add(ins: Dictionary, _params: Dictionary, out_var: String) -> String:
	return "vec4 %s = %s + %s;" % [out_var, ins[&"a"], ins[&"b"]]


static func _glsl_multiply(ins: Dictionary, _params: Dictionary, out_var: String) -> String:
	return "vec4 %s = %s * %s;" % [out_var, ins[&"a"], ins[&"b"]]


static func _glsl_clamp(ins: Dictionary, params: Dictionary, out_var: String) -> String:
	return "float %s = clamp(%s, %s, %s);" % [out_var, ins[&"value"], _n(params[&"min"]), _n(params[&"max"])]


static func _glsl_remap(ins: Dictionary, params: Dictionary, out_var: String) -> String:
	var in_min := _n(params[&"in_min"])
	var in_max := _n(params[&"in_max"])
	var out_min := _n(params[&"out_min"])
	var out_max := _n(params[&"out_max"])
	return "float %s = %s + (%s - %s) * ((%s - %s) / max(%s - %s, 1e-6));" % [
		out_var, out_min, out_max, out_min, ins[&"value"], in_min, in_max, in_min]


static func _glsl_smoothstep(ins: Dictionary, params: Dictionary, out_var: String) -> String:
	return "float %s = smoothstep(%s, %s, %s);" % [out_var, _n(params[&"edge0"]), _n(params[&"edge1"]), ins[&"value"]]


static func _glsl_output(ins: Dictionary, _params: Dictionary, out_var: String) -> String:
	return "vec4 %s = %s;" % [out_var, ins[&"color"]]


static func _color_literal(c: Color) -> String:
	return "vec4(%s, %s, %s, %s)" % [_n(c.r), _n(c.g), _n(c.b), _n(c.a)]


static func _n(v: float) -> String:
	return String.num(v, 6)
