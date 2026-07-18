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
- **Per-pixel shape deformation for Shader Tiles.** Today a cell's shape is one of a fixed set
  (square/rect/circle SDF primitives). Longer-term idea (stated by the user while discussing the
  2026-07-17 (4) redesign, explicitly deferred, not scoped): let the user deform a cell's shape
  beyond those primitives for richer per-asset drawing — would need a new authored-deformation
  encoding (extra control-texture channels or a second pass) and GLSL support in
  `ShaderTileCodegen.shape_sdf`, neither of which exist yet.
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
