class_name ShaderTileCodegen
extends RefCounted
## Pure GLSL generator for Shader Tiles (see CLAUDE.md "Shader Tiles" plan) — one shared
## `canvas_item` shader (`tile_shader`) that turns a small per-chunk pair of control textures
## (ShaderTileGrid.to_json's two-texel-per-cell encoding — see ShaderTileCell) into real deformed
## square/rect/circle shapes at render time, magnified far beyond the control texture's own pixel
## size. Reuses `ShaderCodegen.recipe_function` unchanged for a cell linked to a TextureLibrary
## recipe (same "one procedural function per recipe" convention as the marker-match shader), rather
## than duplicating graph->GLSL emission.
##
## Every formula here (`sdf_rect`/`sdf_circle`/`_rotate`/`smooth_union`) is a direct GLSL port of
## `ShaderTileSdf`'s GDScript reference implementation, kept line-for-line equivalent on purpose so a
## mismatch between the two is a copy-paste bug, not two independently-derived formulas drifting
## apart. `ShaderTileCell.MAX_RADIUS_CELLS` is inlined as a GLSL literal for the same reason.
##
## Neighbor sampling is a fixed 3x3 window (matches `ShaderTileSdf`'s own reference usage) with integer
## cell-index wraparound (`mod`), so a chunk tiles seamlessly when the game's TileMap repeats it —
## see ShaderTileGrid.wrapped_cell for the GDScript-side equivalent.

const _AA := 0.06  # antialiased edge width, in grid-cell units either side of the surface


## The full shared shader source. `library` supplies every recipe a shader-tile cell might link to (same
## unconditional "emit every recipe" convention as ShaderCodegen.library_shader) plus the
## `blend_smoothing` uniform controlling how soft the blob union reads.
static func tile_shader(library: TextureLibrary) -> String:
	var lines := PackedStringArray()
	lines.append("shader_type canvas_item;")
	lines.append("")
	lines.append("uniform sampler2D shape_tex;")
	lines.append("uniform sampler2D color_tex;")
	lines.append("uniform float pattern_scale = 1.0;")
	lines.append("uniform float blend_smoothing = 0.12;")
	lines.append("uniform bool tiling = true;")
	lines.append("")
	lines.append("const float MAX_RADIUS_CELLS = %s;" % _n(ShaderTileCell.MAX_RADIUS_CELLS))
	lines.append("const float AA = %s;" % _n(_AA))
	lines.append("const float NO_SHAPE = 1e20;")
	lines.append("")
	for recipe in library.recipes():
		lines.append(ShaderCodegen.recipe_function(recipe))
		lines.append("")
	lines.append_array(_shape_math())
	lines.append("")
	lines.append_array(_fragment(library))
	return "\n".join(lines)


static func _shape_math() -> PackedStringArray:
	var lines := PackedStringArray()
	lines.append("float sdf_rect(vec2 local, vec2 half_extents) {")
	lines.append("    vec2 d = abs(local) - half_extents;")
	lines.append("    float outside = length(max(d, vec2(0.0)));")
	lines.append("    float inside = min(max(d.x, d.y), 0.0);")
	lines.append("    return outside + inside;")
	lines.append("}")
	lines.append("")
	lines.append("float sdf_circle(vec2 local, float radius) {")
	lines.append("    return length(local) - radius;")
	lines.append("}")
	lines.append("")
	lines.append("vec2 rotate(vec2 v, float turns) {")
	lines.append("    float a = -turns * 6.283185307;")
	lines.append("    float c = cos(a);")
	lines.append("    float s = sin(a);")
	lines.append("    return vec2(v.x * c - v.y * s, v.x * s + v.y * c);")
	lines.append("}")
	lines.append("")
	lines.append("float shape_sdf(float shape_id, vec2 size, float rotation, vec2 local) {")
	lines.append("    if (shape_id < 0.5) return NO_SHAPE;")
	lines.append("    vec2 r = rotate(local, rotation);")
	lines.append("    float radius_x = size.x * MAX_RADIUS_CELLS;")
	lines.append("    float radius_y = size.y * MAX_RADIUS_CELLS;")
	lines.append("    if (shape_id < 1.5) return sdf_rect(r, vec2(radius_x, radius_x));")  # SQUARE
	lines.append("    if (shape_id < 2.5) return sdf_rect(r, vec2(radius_x, radius_y));")  # RECT
	lines.append("    return sdf_circle(r, radius_x);")  # CIRCLE
	lines.append("}")
	lines.append("")
	lines.append("float smooth_union(float a, float b, float k) {")
	lines.append("    if (k <= 0.0) return min(a, b);")
	lines.append("    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);")
	lines.append("    return mix(b, a, h) - k * h * (1.0 - h);")
	lines.append("}")
	return lines


static func _fragment(library: TextureLibrary) -> PackedStringArray:
	var lines := PackedStringArray()
	lines.append("void fragment() {")
	lines.append("    ivec2 dims = textureSize(shape_tex, 0);")
	lines.append("    vec2 cell_pos = UV * vec2(dims);")
	lines.append("    ivec2 base_cell = ivec2(floor(cell_pos));")
	lines.append("    vec2 local_in_cell = fract(cell_pos) - 0.5;")
	lines.append("")
	lines.append("    float blended = NO_SHAPE;")
	lines.append("    float best_dist = NO_SHAPE;")
	lines.append("    vec4 best_color_texel = vec4(0.0);")
	lines.append("    for (int dy = -1; dy <= 1; dy++) {")
	lines.append("        for (int dx = -1; dx <= 1; dx++) {")
	lines.append("            ivec2 offset = ivec2(dx, dy);")
	lines.append("            ivec2 unwrapped = base_cell + offset;")
	lines.append("            ivec2 nc = ((base_cell + offset) % dims + dims) % dims;")
	lines.append("            bool in_range = unwrapped.x >= 0 && unwrapped.x < dims.x && unwrapped.y >= 0 && unwrapped.y < dims.y;")
	lines.append("            vec4 shape_texel = (tiling || in_range) ? texelFetch(shape_tex, nc, 0) : vec4(0.0);")
	lines.append("            float shape_id = shape_texel.r * 255.0;")
	lines.append("            vec2 local = local_in_cell - vec2(offset);")
	lines.append("            float d = shape_sdf(shape_id, shape_texel.gb, shape_texel.a, local);")
	lines.append("            blended = smooth_union(blended, d, blend_smoothing);")
	lines.append("            if (d < best_dist) {")
	lines.append("                best_dist = d;")
	lines.append("                best_color_texel = (tiling || in_range) ? texelFetch(color_tex, nc, 0) : vec4(0.0);")
	lines.append("            }")
	lines.append("        }")
	lines.append("    }")
	lines.append("")
	lines.append("    vec4 resolved = vec4(1.0, 0.0, 1.0, 1.0);")  # no cell won (shouldn't happen) — magenta error color
	lines.append("    if (best_color_texel.a < 0.5) {")
	lines.append("        resolved = vec4(best_color_texel.rgb, 1.0);")
	lines.append("    } else {")
	lines.append("        int recipe_idx = int(round(best_color_texel.r * 255.0));")
	for recipe in library.recipes():
		lines.append("        if (recipe_idx == %d) { resolved = recipe_%d((cell_pos * pattern_scale) / %s); }" % [
			recipe.id, recipe.id, _n(maxf(recipe.tiling, 0.0001))])
	lines.append("    }")
	lines.append("")
	lines.append("    float alpha = 1.0 - smoothstep(-AA, AA, blended);")
	lines.append("    COLOR = vec4(resolved.rgb, resolved.a * alpha);")
	lines.append("}")
	return lines


static func _n(v: float) -> String:
	return String.num(v, 6)
