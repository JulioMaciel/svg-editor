class_name LightField
extends RefCounted
## Pure per-texel authoring-time light/shadow bake — multiplies lit/shadowed brightness into the
## exported atlas color channel (never a game-runtime light, see CLAUDE.md "Lighting"). Sibling to
## PolygonSdf: same per-texel CPU loop shape, same FaceBoundarySampler.polygons(doc) topology
## input, reuses PolygonSdf.nearest_polygon_index for "which face owns this texel" (a light's
## target_layer test needs to know the owning face's layer). Occlusion (segment-intersection
## against the doc's own edges) is the one genuinely new primitive here — no raycast code existed
## anywhere in this codebase before this file. See .claude/docs/LIGHTING.md.

## Extra length (grid cells) past the bake bbox diagonal a light's occlusion ray extends beyond —
## an honest finite proxy for "infinite distance" (nothing further out than the bake area itself
## can possibly occlude a ray anyway).
const SHADOW_RAY_SLACK_CELLS := 4.0

## Soft warning threshold (total edge count across every polygon) past which a light's
## necessarily-unculled occlusion test may start to feel slow — logged, never silently truncated
## (dropping edges would produce wrong shadows, strictly worse than slow ones).
const EDGE_WARN_THRESHOLD := 2000


## Bakes every enabled light in `lights` into a `width`x`height` multiplier image: neutral white
## (1,1,1,1) wherever nothing reaches a texel, brighter/tinted where a light does, darker in shadow.
## `polygons`/`layer_ids` are FaceBoundarySampler.polygons(doc)/.layer_ids(doc) (same index order —
## already translated into this bake's local coordinate space, same as PolygonSdf.bake's own
## `polygons` arg). `offset` is unused by the light math itself (a directional light has no position
## to translate) but kept for call-shape parity with PolygonSdf.bake's other callers.
static func bake_multiplier(polygons: Array[PackedVector2Array], layer_ids: Array[int],
		lights: Array[LightData], width: int, height: int, cell_size: float,
		offset: Vector2 = Vector2.ZERO) -> Image:
	# FORMAT_RGBAF (32-bit float), not RGBA8: a bright light legitimately encodes above 1.0 here
	# (see the final-texel clamp to 2.0 below) -- an 8-bit-per-channel image silently clamps/
	# quantizes every set_pixel to [0,1], discarding that headroom before apply_to_color_image ever
	# gets to multiply it in. The final exported color_img stays RGBA8 and clamps for real at that
	# point, which is the correct place for it (LDR saturation is expected in the shipped texture).
	var img := Image.create(width, height, false, Image.FORMAT_RGBAF)
	var enabled: Array[LightData] = []
	for l in lights:
		if l.enabled:
			enabled.append(l)
	if enabled.is_empty() or polygons.is_empty():
		img.fill(Color.WHITE)
		return img

	var edge_owner: Array[int] = []
	var edge_a: Array[Vector2] = []
	var edge_b: Array[Vector2] = []
	for pi in polygons.size():
		var poly := polygons[pi]
		var n := poly.size()
		for i in n:
			edge_owner.append(pi)
			edge_a.append(poly[i])
			edge_b.append(poly[(i + 1) % n])
	if edge_a.size() > EDGE_WARN_THRESHOLD:
		for l in enabled:
			if l.shadow_weight > 0.0:
				DebugLog.line("[light_field] occlusion testing %d edges, unculled -- may be slow" % edge_a.size())
				break

	var bake_diag := Vector2(width, height) * cell_size
	var ray_len := bake_diag.length() + SHADOW_RAY_SLACK_CELLS

	for y in height:
		for x in width:
			var p := Vector2((x + 0.5) * cell_size, (y + 0.5) * cell_size)
			# nearest_polygon_index always resolves to a real index here (never -1) -- `polygons` is
			# guaranteed non-empty past the early-return above, and its own nearest-boundary fallback
			# means every texel, even just outside every face's silhouette, still gets attributed to
			# whichever face is nearest (same "no dark fringe past the edge" contract bake_color relies on).
			var owner_idx := PolygonSdf.nearest_polygon_index(p, polygons)
			var owner_layer := layer_ids[owner_idx]
			var total := Color(0, 0, 0, 0)
			for l in enabled:
				if l.target_layer != -1 and owner_layer != l.target_layer:
					continue
				var o := 1.0
				if l.shadow_weight > 0.0:
					var blocked := _blocked(p, owner_idx, l, edge_owner, edge_a, edge_b, ray_len)
					if blocked:
						o = 1.0 - l.shadow_weight
				if o <= 0.0:
					continue
				total += (l.color * l.intensity - Color(1, 1, 1, 1)) * o
			var final := Color(1, 1, 1, 1) + total
			final.r = clampf(final.r, 0.0, 2.0)
			final.g = clampf(final.g, 0.0, 2.0)
			final.b = clampf(final.b, 0.0, 2.0)
			final.a = 1.0
			img.set_pixel(x, y, final)
	return img


## `bake_multiplier(...)`, then multiplies it channel-wise into `color_img` in place (alpha
## untouched). Same size/cell_size/offset as `color_img` was itself baked at — see
## AtlasExportCoordinator/GamePreviewRenderer, both of which already bake sdf_img/color_img on this
## identical grid.
static func apply_to_color_image(polygons: Array[PackedVector2Array], layer_ids: Array[int],
		lights: Array[LightData], color_img: Image, cell_size: float,
		offset: Vector2 = Vector2.ZERO) -> Image:
	var w := color_img.get_width()
	var h := color_img.get_height()
	var mult := bake_multiplier(polygons, layer_ids, lights, w, h, cell_size, offset)
	for y in h:
		for x in w:
			var c := color_img.get_pixel(x, y)
			var m := mult.get_pixel(x, y)
			color_img.set_pixel(x, y, Color(c.r * m.r, c.g * m.g, c.b * m.b, c.a))
	return color_img


## Is `p` blocked from `light` by some other face's boundary edge? Rays look backward from `p`
## toward where the light "is" (a finite `ray_len` proxy for infinite distance). A face never
## shadows itself (`owner_idx`'s own edges are skipped — the ray starts strictly inside its own
## boundary, so testing against it would trivially self-intersect at t≈0). Early-exits on the first
## hit — "is there any occluder" needs no nearest-occluder bookkeeping.
static func _blocked(p: Vector2, owner_idx: int, light: LightData, edge_owner: Array[int],
		edge_a: Array[Vector2], edge_b: Array[Vector2], ray_len: float) -> bool:
	var to := p - Vector2.from_angle(light.direction) * ray_len
	for ei in edge_a.size():
		if edge_owner[ei] == owner_idx:
			continue
		if Geometry2D.segment_intersects_segment(p, to, edge_a[ei], edge_b[ei]) != null:
			return true
	return false
