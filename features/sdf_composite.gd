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
	# Both samplers are filter_linear_mipmap: each texture is read at the level whose texels span one
	# output pixel, trilinearly -- a magnified composite reads level 0 alone, exactly bilinear.
	var sdf_mips := mip_chain(sdf)
	var color_mips := mip_chain(color)
	var sdf_lod := lod(sdf, sdf_uv.size, Vector2i(w, h))
	var color_lod := lod(color, color_uv.size, Vector2i(w, h))
	for py in h:
		for px in w:
			var quad := Vector2((px + 0.5) / float(w), (py + 0.5) / float(h))
			var uv_sdf := sdf_uv.position + quad * sdf_uv.size
			var uv_color := color_uv.position + quad * color_uv.size
			var fill := trilinear(color_mips, uv_color, color_lod)
			var straight := Color(fill.r, fill.g, fill.b) / maxf(fill.a, 0.0001)  # un-premultiply
			var d := _decode(trilinear(sdf_mips, uv_sdf, sdf_lod))
			var fw := absf(_decode(trilinear(sdf_mips, uv_sdf + Vector2(step.x, 0.0), sdf_lod)) - d) \
					+ absf(_decode(trilinear(sdf_mips, uv_sdf + Vector2(0.0, step.y), sdf_lod)) - d)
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
	return _decode(bilinear(sdf, uv))


static func _decode(texel: Color) -> float:
	return (texel.r - 0.5) * 2.0 * GamePreviewRenderer.SDF_SPREAD_CELLS


## `img` and its mip levels, halving down to 1x1 -- Godot's own `generate_mipmaps`, the same filter the
## game's importer runs on the atlas pages.
static func mip_chain(img: Image) -> Array[Image]:
	var chain: Array[Image] = [img]
	if img.get_width() <= 1 and img.get_height() <= 1:
		return chain
	var m: Image = img.duplicate()
	if m.generate_mipmaps() != OK:
		return chain
	var data := m.get_data()
	var count := m.get_mipmap_count()
	for level in range(1, count + 1):
		var from := m.get_mipmap_offset(level)
		var to := m.get_mipmap_offset(level + 1) if level < count else data.size()
		var size := Vector2i(maxi(1, img.get_width() >> level), maxi(1, img.get_height() >> level))
		chain.append(Image.create_from_data(size.x, size.y, false, img.get_format(), data.slice(from, to)))
	return chain


## The GPU's level of detail for a texture of `img`'s size, `uv_size` of which spans `out_size`
## output pixels: log2 of the texels per pixel along the busier axis, 0 when magnified.
static func lod(img: Image, uv_size: Vector2, out_size: Vector2i) -> float:
	var rho := maxf(uv_size.x * img.get_width() / float(maxi(1, out_size.x)),
		uv_size.y * img.get_height() / float(maxi(1, out_size.y)))
	return maxf(0.0, log(rho) / log(2.0)) if rho > 0.0 else 0.0


## `filter_linear_mipmap` by hand: bilinear on the two levels around `level_of_detail`, blended.
static func trilinear(mips: Array[Image], uv: Vector2, level_of_detail: float) -> Color:
	var top := mips.size() - 1
	var lo := mini(floori(level_of_detail), top)
	var t := level_of_detail - float(lo)
	if lo >= top or t <= 0.0:
		return bilinear(mips[lo], uv)
	return bilinear(mips[lo], uv).lerp(bilinear(mips[lo + 1], uv), t)


## One mip level of `filter_linear_mipmap` by hand (`trilinear` blends two) -- bilinear reconstruction is what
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
