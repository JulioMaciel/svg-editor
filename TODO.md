# TODO — forward-looking candidates

Not started until explicitly discussed and planned. See `CLAUDE.md` for standing decisions and
`DEVLOG.md` for shipped history.

- **Mirror gradient geometry.** Mirror mode (see `CLAUDE.md` "Mirror mode") never mirrors a face's
  `FaceGradient` axis/stops — `mirror_across_axis` only copies a face's flat `fill` to its slave
  twin, so a gradient painted on a master-side face doesn't reflect onto the slave. Would need
  `_mirror_offset`-style reflection of `p0`/`p1` (they're absolute fractional points, not offsets,
  so the reflection math differs from edges' `cp1`/`cp2`).
- **Curated texture/border shortlist UI.** `Palette.texture_recipe_ids`/`.border_style_ids` (see
  `CLAUDE.md` "Per-entity Palette") already exist as data, but nothing edits them yet, and
  `TexturePanel`/`BordersPanel` don't filter by them — both docks still always show the full
  game-wide library regardless of which entries a given entity actually uses. Needs: a small
  checklist popup toggling membership, plus an optional filter param on `TexturePanel.refresh`/
  `BordersPanel.refresh` for the Draw workspace (the Textures *workspace*'s node-graph editor should
  keep showing everything, since recipe authoring is still game-wide).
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
- **Bulk/multi-canvas tag assignment.** Deferred during the 2026-07-07 Tags UX redesign (see
  `CLAUDE.md` "Variant tags") — `VariantsPanel` has no multi-select machinery at all today (single
  `_active_id`, no ctrl/shift range/toggle selection), and building real multi-select is a
  substantial, orthogonal feature (mixed-value display when selected rows disagree, redefining what
  delete/rename mean under multi-select). The inline "+ New value…" bridge added in that redesign
  already closes the dominant real pain (a never-before-used value requiring a multi-popup round
  trip); this would only help the smaller remaining case of assigning an *already-existing* value to
  many variants at once. Future shape: multi-select emits an id array, `VariantsPanel.tags_requested`
  opens `TagAssignPopup` in a "mixed" mode, and committing writes the key:value to every selected
  canvas.
