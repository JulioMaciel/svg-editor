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
