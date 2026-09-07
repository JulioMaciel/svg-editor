extends SceneTree
## Renders an exported atlas the way the GAME will, headlessly: a CPU re-implementation of the
## shipped crisp_edges_atlas.gdshader's fragment() (GamePreviewRenderer._ATLAS_COMMON_SRC), run over
## a real atlas dir's manifest + pages. Exists because CLAUDE.md forbids launching the built EXE (or
## the game) for a visual check, yet a rendering bug like 2026-09-07's pixel-art internal seams (see
## .claude/docs/PREVIEW_CRISP_EDGES.md "Internal seams") is invisible in every other artifact --
## neither the SDF page nor the color page looks wrong on its own, only their combination does.
## Keep the fragment math below in sync with that shader by hand; it is a diagnostic mirror of it.
##
## Run: Godot_v4.7.1-stable_win64.exe --headless --path <project> --script res://tools/sim_game_shader.gd
## Edit DIRS/ASSETS/ZOOM below to pick what to render. Writes user://atlas_sim/<tag>_<asset>.png.

## Every atlas dir to render, "<tag>": "<absolute dir holding atlas_manifest.json>". Two entries
## (e.g. the game's live folder and a fresh tools/export_atlas_headless.gd run) give a before/after.
const DIRS := {"live": "C:/Users/User/Documents/Godot/stronghold/assets/atlas"}
## Asset names as recorded in the manifest; an absent one is skipped with a printed note.
const ASSETS: Array[String] = ["human", "chef_svg"]
## Screen pixels per world unit. The generated demo places a sprite at exactly its manifest rect
## size, so 1.0 is the game's own 1:1 and >1 is a zoomed-in camera.
const ZOOM := 3.0
const OUT_DIR := "user://atlas_sim"
## A mid-brown ground to composite over, so partial coverage is actually visible in the PNG.
const BG := Color(0.35, 0.22, 0.14)


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	for tag: String in DIRS:
		for asset in ASSETS:
			_render(String(DIRS[tag]), asset, tag)
	quit()


func _render(dir: String, asset: String, tag: String) -> void:
	var m := AtlasManifest.read(dir.path_join("atlas_manifest.json"))
	if not m["ok"]:
		print("no readable manifest in ", dir)
		return
	var entries: Dictionary = m["entries"]
	if not entries.has(asset):
		print("no asset '%s' in %s" % [asset, dir])
		return
	var e: AtlasManifest.Entry = entries[asset]
	var sdf := Image.load_from_file(dir.path_join((m["sdf_pages"] as PackedStringArray)[e.page]))
	var color := Image.load_from_file(dir.path_join((m["color_pages"] as PackedStringArray)[e.page]))
	if sdf == null or color == null:
		print("missing page image for ", asset)
		return
	# The manifest records rects in packing space; each page ships at its own known multiple of it
	# (see GamePreviewRenderer.hi_res_sdf_dims / color_bake_dims), which is exactly why one UV works
	# for both in the real shader.
	var sdf_rect := Rect2i(e.rect.position * GamePreviewRenderer.SDF_RENDER_MULTIPLIER, e.rect.size * GamePreviewRenderer.SDF_RENDER_MULTIPLIER)
	var color_rect := Rect2i(e.rect.position * GamePreviewRenderer.COLOR_BAKE_MULTIPLIER, e.rect.size * GamePreviewRenderer.COLOR_BAKE_MULTIPLIER)
	var size := Vector2i(maxi(1, roundi(e.rect.size.x * ZOOM)), maxi(1, roundi(e.rect.size.y * ZOOM)))
	var sdf_page := Vector2(sdf.get_size())
	var color_page := Vector2(color.get_size())
	var out := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	for py in size.y:
		for px in size.x:
			var quad := Vector2((px + 0.5) / size.x, (py + 0.5) / size.y)
			var uv_sdf := Vector2(sdf_rect.position) / sdf_page + quad * (Vector2(sdf_rect.size) / sdf_page)
			var uv_color := Vector2(color_rect.position) / color_page + quad * (Vector2(color_rect.size) / color_page)
			var fill := _bilinear(color, uv_color)
			var straight := Color(fill.r, fill.g, fill.b) / maxf(fill.a, 0.0001)  # un-premultiply
			# fwidth(d), by finite difference between adjacent output pixels -- the whole point of the
			# technique is that the AA width is derived at DISPLAY resolution, so it has to be
			# measured here rather than baked.
			var step := Vector2(sdf_rect.size.x / sdf_page.x / size.x, sdf_rect.size.y / sdf_page.y / size.y)
			var d := _distance(sdf, uv_sdf)
			var fwidth := absf(_distance(sdf, uv_sdf + Vector2(step.x, 0.0)) - d) + absf(_distance(sdf, uv_sdf + Vector2(0.0, step.y)) - d)
			var aa := maxf(fwidth * 0.25, 0.0001)
			out.set_pixel(px, py, BG.lerp(Color(straight.r, straight.g, straight.b), _smoothstep_coverage(d, aa) * fill.a))
	var path := OUT_DIR.path_join("%s_%s.png" % [tag, asset])
	out.save_png(path)
	print("wrote %s  (%dx%d)" % [ProjectSettings.globalize_path(path), size.x, size.y])


## 1.0 - smoothstep(-aa, aa, d), the shader's own coverage term.
func _smoothstep_coverage(d: float, aa: float) -> float:
	var t := clampf((d + aa) / (2.0 * aa), 0.0, 1.0)
	return 1.0 - (t * t * (3.0 - 2.0 * t))


## The signed distance the shader decodes from the SDF page's red channel, in grid cells.
func _distance(sdf: Image, uv: Vector2) -> float:
	return (_bilinear(sdf, uv).r - 0.5) * 2.0 * GamePreviewRenderer.SDF_SPREAD_CELLS


## `filter_linear` by hand -- both uniforms declare it, and bilinear reconstruction is what makes the
## distance field continuous between texels, so point-sampling here would simulate a different shader.
func _bilinear(img: Image, uv: Vector2) -> Color:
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
