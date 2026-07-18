# TODO — forward-looking candidates

Not started until explicitly discussed and planned. See `CLAUDE.md` for standing decisions and
`DEVLOG.md` for shipped history.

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
