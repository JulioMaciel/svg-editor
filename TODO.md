# TODO — forward-looking candidates

Not started until explicitly discussed and planned. See `CLAUDE.md` for standing decisions and
`DEVLOG.md` for shipped history.

- **O(1) reverse-index lookups on VertexStore/EdgeStore/FaceStore.** `VertexStore.find_at`,
  `EdgeStore.using_vertex`/`find_between`, `FaceStore.using_vertex` are all linear scans today — cheap
  for a single edit, but `TopologyOps.mirror_across_axis` calls them repeatedly per pass and runs on
  every motion event during a live-mirror drag (`ToolContext.emit_live_change()`), making it
  O(n²)-ish on real documents. `MirrorRegionTool`'s resize/move drags were changed (2026-07-19 (32))
  to skip live re-mirroring entirely rather than fix this at the root — ordinary vertex/handle drags
  under Mirror mode still pay the same per-tick cost and would benefit equally. Would need a
  `Dictionary[Vector2i, int]` position→id index on `VertexStore` and vertex→touching-ids reverse
  indices on `EdgeStore`/`FaceStore`, kept in sync in every mutator (`add`/`add_with_id`/`remove`/
  `set_pos`, plus wherever an edge's `.a`/`.b` gets reassigned after creation) — real but contained
  work, higher risk than the deferred-recompute workaround since it touches every mutation path
  across all three stores.
- **Mirror gradient geometry.** Mirror mode (see `CLAUDE.md` "Mirror mode") never mirrors a face's
  `FaceGradient` axis/stops — `mirror_across_axis` only copies a face's flat `fill` to its slave
  twin, so a gradient painted on a master-side face doesn't reflect onto the slave. Would need
  `_mirror_offset`-style reflection of `p0`/`p1` (they're absolute fractional points, not offsets,
  so the reflection math differs from edges' `cp1`/`cp2`).
- **Extend the Preview dock's SDF crisp-edges pass to strokes/open lines.** `PolygonSdf`/
  `FaceBoundarySampler` (see `DEVLOG.md` 2026-07-17 (8)/(11)) only model *face fills* — a stroked
  edge or a standalone open line (Line tool) is simply invisible under Crisp today (alpha is
  `face_coverage` alone; an earlier `max(face_coverage, original_alpha)` fallback was removed
  because it let the original raster's much-wider antialiasing band show through outside the SDF's
  tight one, see (11)). Would need a width-aware per-edge distance (distance-to-centerline vs.
  `edge.width/2`, not just inside/outside a closed loop) composited with the face SDF, not just a
  straight extension of the current point-in-polygon math.
- **Source Crisp-atlas `color_tex` from a real raster bake instead of a flat per-face swatch.**
  `PolygonSdf.bake_color` (see `.claude/docs/PREVIEW_CRISP_EDGES.md`) stores one flat representative
  color per face — a gradient or texture-recipe (procedural marker) fill degrades to that single
  swatch under both the Preview dock's Crisp toggle and the shipped Atlas Export pipeline, since the
  old flat-baked `CanvasBaker` (which rendered those correctly) was retired in favor of the SDF
  atlas (DEVLOG 2026-07-17 (16)). Would need `color_tex` sourced from an actual high-resolution
  raster bake (reusing `SvgExporter`/`ShaderCodegen`'s recipe shader, similar to the old
  `CanvasBaker`) instead of `bake_color`'s flat swatch, nearest-sampled carefully to avoid
  reintroducing the dark-fringe bug (DEVLOG (10)) — real, non-trivial work, not a small tweak.

------------------------

# lighting effect
not in runtime; can do both: a sun-light for the whole asset, but also do light for specific layers; user position a light node, then paint into a new linked layer how much shoud the light affect and refine it in app realtime. also, we could go further and also be able to define a shadow weight for each light.

# hand-painted texture
user can set a new handpainted style texture for layers or individual shapes, and then pick a color to be painted over the texture, which would result into a non plain solid color.
