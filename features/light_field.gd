class_name LightField
extends RefCounted
## Pure per-texel authoring-time light/shadow bake — multiplies lit/shadowed brightness into the
## exported atlas color channel (never a game-runtime light, see CLAUDE.md "Lighting"). Sibling to
## PolygonSdf: same per-texel CPU loop shape, same FaceBoundarySampler.polygons(doc) topology
## input, reuses PolygonSdf.nearest_polygon_index for "which face owns this texel" (a light's
## target_layer test needs to know the owning face's layer). Occlusion (segment-intersection
## against the doc's own edges) is the one genuinely new primitive here — no raycast code existed
## anywhere in this codebase before this file. See .claude/docs/LIGHTING.md.

## Extra length (grid cells) past the bake bbox diagonal a SUN light's occlusion ray extends beyond
## — an honest finite proxy for "infinite distance" (nothing further out than the bake area itself
## can possibly occlude a SUN ray anyway).
const SUN_SHADOW_RAY_SLACK_CELLS := 4.0

## Soft warning threshold (total edge count across every polygon) past which a SUN light's
## necessarily-unculled occlusion test may start to feel slow — logged, never silently truncated
## (dropping edges would produce wrong shadows, strictly worse than slow ones).
const SUN_EDGE_WARN_THRESHOLD := 2000


## Bakes every enabled light in `lights` into a `width`x`height` multiplier image: neutral white
## (1,1,1,1) wherever nothing reaches a texel, brighter/tinted where a light does, darker in shadow.
## `polygons`/`layer_ids` are FaceBoundarySampler.polygons(doc)/.layer_ids(doc) (same index order —
## already translated into this bake's local coordinate space, same as PolygonSdf.bake's own
## `polygons` arg); `offset` is added to each POINT light's own (still doc-space) `position` to
## match, mirroring the -Vector2(bounds.position) translation callers already compute via
## ExportBounds.translate.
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
	if edge_a.size() > SUN_EDGE_WARN_THRESHOLD:
		for l in enabled:
			if l.kind == LightData.Kind.SUN and l.shadow_weight > 0.0:
				DebugLog.line("[light_field] SUN occlusion testing %d edges, unculled -- may be slow" % edge_a.size())
				break

	var light_edges: Array[PackedInt32Array] = []
	for l in enabled:
		light_edges.append(_candidate_edges(l, edge_a, edge_b, offset))

	var bake_diag := Vector2(width, height) * cell_size
	var sun_ray_len := bake_diag.length() + SUN_SHADOW_RAY_SLACK_CELLS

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
			for li in enabled.size():
				var l := enabled[li]
				if l.target_layer != -1 and owner_layer != l.target_layer:
					continue
				var f := 1.0
				if l.kind == LightData.Kind.POINT:
					var d := p.distance_to(l.position + offset)
					if d > l.outer_radius:
						continue
					var span := maxf(l.outer_radius - l.inner_radius, 0.0001)
					var t := clampf((d - l.inner_radius) / span, 0.0, 1.0)
					f = 1.0 - smoothstep(0.0, 1.0, t)
				var o := 1.0
				if l.shadow_weight > 0.0:
					var blocked := _blocked(p, owner_idx, l, edge_owner, edge_a, edge_b, light_edges[li], offset, sun_ray_len)
					if blocked:
						o = 1.0 - l.shadow_weight
				var w := f * o
				if w <= 0.0:
					continue
				total += (l.color * l.intensity - Color(1, 1, 1, 1)) * w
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


## Is `p` blocked from `light` by some other face's boundary edge? SUN rays look backward from `p`
## toward where the sun "is" (a finite `sun_ray_len` proxy for infinite distance); POINT rays go
## straight to `light.position + offset`. A face never shadows itself (`owner_idx`'s own edges are
## skipped — the ray starts strictly inside its own boundary, so testing against it would trivially
## self-intersect at t≈0). Early-exits on the first hit — "is there any occluder" needs no nearest-
## occluder bookkeeping.
static func _blocked(p: Vector2, owner_idx: int, light: LightData, edge_owner: Array[int],
		edge_a: Array[Vector2], edge_b: Array[Vector2], candidate_edges: PackedInt32Array,
		offset: Vector2, sun_ray_len: float) -> bool:
	var to: Vector2
	if light.kind == LightData.Kind.SUN:
		to = p - Vector2.from_angle(light.direction) * sun_ray_len
	else:
		to = light.position + offset
	for ei in candidate_edges:
		if edge_owner[ei] == owner_idx:
			continue
		if Geometry2D.segment_intersects_segment(p, to, edge_a[ei], edge_b[ei]) != null:
			return true
	return false


## Edge indices worth testing against `light`'s occlusion — a SUN has no radius to cull by (every
## edge is a candidate); a POINT is bounding-box culled against its own outer_radius circle, so the
## per-texel `_blocked` inner loop only ever walks edges that could plausibly matter for that light.
static func _candidate_edges(light: LightData, edge_a: Array[Vector2], edge_b: Array[Vector2],
		offset: Vector2) -> PackedInt32Array:
	var idxs := PackedInt32Array()
	if light.kind == LightData.Kind.SUN:
		idxs.resize(edge_a.size())
		for i in edge_a.size():
			idxs[i] = i
		return idxs
	var center := light.position + offset
	var r := light.outer_radius
	for i in edge_a.size():
		if _segment_bbox_intersects_circle_bbox(edge_a[i], edge_b[i], center, r):
			idxs.append(i)
	return idxs


static func _segment_bbox_intersects_circle_bbox(a: Vector2, b: Vector2, center: Vector2, radius: float) -> bool:
	var seg_min := Vector2(minf(a.x, b.x), minf(a.y, b.y))
	var seg_max := Vector2(maxf(a.x, b.x), maxf(a.y, b.y))
	var circ_min := center - Vector2(radius, radius)
	var circ_max := center + Vector2(radius, radius)
	return seg_min.x <= circ_max.x and seg_max.x >= circ_min.x and seg_min.y <= circ_max.y and seg_max.y >= circ_min.y
