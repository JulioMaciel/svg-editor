class_name SdfComposite
extends RefCounted
## CPU re-implementation of the shipped crisp_edges_atlas.gdshader's fragment()
## (GamePreviewRenderer._ATLAS_COMMON_SRC): reconstructs an asset's edge analytically from a baked
## SDF + color pair and composites it over a background, exactly the way the game will.
##
## Extracted from tools/sim_game_shader.gd, which now calls this instead of holding its own copy --
## CLAUDE.md forbids launching the EXE for a visual check, so the CPU mirror of that shader is the
## only way to see a render, and it is used from two places now (the atlas-page diagnostic and
## AssetPreviewRenderer's single-asset preview). One copy, hand-synced against the shader source;
## a third copy is exactly what this class exists to prevent.
##
## The UV rects exist because the two callers address their images differently: an atlas page needs
## the sub-rect of one packed asset, a freshly baked single asset is the whole image (the default).
## Keep the math below in sync with the shader by hand.


## Composites `sdf`+`color` into a `out_size` image over `bg`. `sdf_uv`/`color_uv` select the region
## of each source image to sample; both default to the whole image. The two rects are separate
## because the color texture is baked at an exact integer multiple of the SDF's resolution
## (GamePreviewRenderer.COLOR_BAKE_MULTIPLIER), so the same quad maps to differently-sized regions.
static func compose(sdf: Image, color: Image, out_size: Vector2i, bg: Color,
		sdf_uv: Rect2 = Rect2(0.0, 0.0, 1.0, 1.0),
		color_uv: Rect2 = Rect2(0.0, 0.0, 1.0, 1.0)) -> Image:
	var w := maxi(1, out_size.x)
	var h := maxi(1, out_size.y)
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	if sdf == null or color == null:
		return out
	# fwidth(d), measured by finite difference between adjacent OUTPUT pixels. The whole point of the
	# technique is that the antialiasing width is derived at DISPLAY resolution, so it has to be
	# measured here rather than baked -- see .claude/docs/PREVIEW_CRISP_EDGES.md.
	var step := Vector2(sdf_uv.size.x / float(w), sdf_uv.size.y / float(h))
	for py in h:
		for px in w:
			var quad := Vector2((px + 0.5) / float(w), (py + 0.5) / float(h))
			var uv_sdf := sdf_uv.position + quad * sdf_uv.size
			var uv_color := color_uv.position + quad * color_uv.size
			var fill := bilinear(color, uv_color)
			var straight := Color(fill.r, fill.g, fill.b) / maxf(fill.a, 0.0001)  # un-premultiply
			var d := distance(sdf, uv_sdf)
			var fw := absf(distance(sdf, uv_sdf + Vector2(step.x, 0.0)) - d) \
					+ absf(distance(sdf, uv_sdf + Vector2(0.0, step.y)) - d)
			var aa := maxf(fw * 0.25, 0.0001)
			var lit := Color(straight.r, straight.g, straight.b)
			out.set_pixel(px, py, bg.lerp(lit, coverage(d, aa) * fill.a))
	return out


## `1.0 - smoothstep(-aa, aa, d)`, the shader's own coverage term. 1 well inside the silhouette,
## 0 well outside, a smooth ramp `aa` wide across the boundary.
static func coverage(d: float, aa: float) -> float:
	var t := clampf((d + aa) / (2.0 * aa), 0.0, 1.0)
	return 1.0 - (t * t * (3.0 - 2.0 * t))


## The signed distance the shader decodes from the SDF page's red channel, in grid cells. The bake
## encodes 0.5 at the boundary, below inside (PolygonSdf.bake).
static func distance(sdf: Image, uv: Vector2) -> float:
	return (bilinear(sdf, uv).r - 0.5) * 2.0 * GamePreviewRenderer.SDF_SPREAD_CELLS


## `filter_linear` by hand -- both shader uniforms declare it, and bilinear reconstruction is what
## makes the distance field continuous between texels, so point-sampling here would simulate a
## different shader. Clamps at the edges, matching the sampler's own clamp mode.
static func bilinear(img: Image, uv: Vector2) -> Color:
	var w := img.get_width()
	var h := img.get_height()
	var x := uv.x * w - 0.5
	var y := uv.y * h - 0.5
	var x0 := floori(x)
	var y0 := floori(y)
	var fx := x - x0
	var fy := y - y0
	var c00 := img.get_pixel(clampi(x0, 0, w - 1), clampi(y0, 0, h - 1))
	var c10 := img.get_pixel(clampi(x0 + 1, 0, w - 1), clampi(y0, 0, h - 1))
	var c01 := img.get_pixel(clampi(x0, 0, w - 1), clampi(y0 + 1, 0, h - 1))
	var c11 := img.get_pixel(clampi(x0 + 1, 0, w - 1), clampi(y0 + 1, 0, h - 1))
	return c00.lerp(c10, fx).lerp(c01.lerp(c11, fx), fy)
