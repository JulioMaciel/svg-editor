# TODO — forward-looking candidates

Not started until explicitly discussed and planned. See `CLAUDE.md` for standing decisions and
`DEVLOG.md` for shipped history.

- Outline/Line: gradient/textured outline paint (currently flat colour only), a per-instance outline
  override on a face (Shape Component instances always follow their master's outline, no override
  field like `instance_fill_override`), dash pattern (no `Geometry2D` call dashes a polyline; a real
  chopping pass before the offset call, not attempted — caps themselves ARE designed now, see
  `.claude/docs/LINES.md`).
- `SvgToGrid` still leaves an open SVG stroke as the old baked-width ribbon face where a real Line
  would paint over a LATER shape of its layer (a Line draws above every face of its layer) or its node
  is hidden (a hidden Line still exports) — see `.claude/docs/SVG_ASSETS.md` "Strokes with no fill".
  Lifting it needs either per-Line paint order within a layer or an own-layer split.
- Grid Filter (`features/grid_filter.gd`/`ui/grid_filter_panel.gd`) has no Line rows at all yet —
  narrowing by fill/area/layer/etc. only ever matches faces, never lines.
- A Line has no side tags/badges, no `use_parent_name`, and `TopologyOps.duplicate_layer`/
  `ClipboardOps.copy_layer`/`paste_layer` don't carry a layer's own Lines along (only
  `ClipboardOps.copy_selection`/`paste_selection`, a direct Ctrl+C/Ctrl+V on a selected Line, does).
- Open Path (`TopologyOps.open_face`) has no canvas right-click arrange-menu entry — the Layers
  panel's shape-row context menu is the only entry point today (the canvas arrange menu is hard-
  gated to Face/Shape/Layer mode, and Open Path needs an Edge-mode selection; see
  `.claude/docs/LINES.md`'s "Close Path / Open Path" for why this was deferred rather than
  retrofitted).



- `RegionBool.union` on a big many-holed layer: ~29 s for `maga5_grid` layer 0's 204 content regions
  (the old x16 conversion; the Layer Outline plan is ~48 s end to end). Every accepted merge re-keyholes
  the growing accumulated region, the same cost `grow` just shed (2026-09-23, see LAYER_OUTLINES.md).
  Correct, only slow -- a candidate for the same treatment (merge outers natively, carry holes as
  rings, one `classify` at the end).
- Grid same-colour fuse: the successor of the SVG kind's removed Weld (2026-09-28, see
  `.claude/docs/SVG_ASSETS.md` "No optimizing on the SVG kind") -- overlapping/touching opaque
  shapes of one flat colour on one layer, with no other colour between them in paint order, fused
  into one outline, possibly as an option of the grid Simplify panel. Grid topology makes it a real
  feature, not a port: the union (`RegionBool`), a hole ring if it encloses a gap, a refit
  (`RingRefit`) or an exact rebuild (`BoundaryStitch`), minting, seam twins and pinned
  vertices shared with neighbours, and Components/`part_of` compounds.
- Outline (`.claude/docs/OUTLINE.md`): **Expand for Inside / Center outlines** — an Inside or Center band lies over the shape,
  so it cannot become "a solid shape behind"; it would have to mint the BAND pieces (the outline resolved to shapes above the
  parent). Expand to Shapes refuses them today with the reason.
- Outline: **stacked rings on a live outline** (N bands per face, like the Layer Outline's rings) — about 20 files plus a format
  change (every `FaceOutline` consumer, `CompoundOutline`, the bake, the thumbnails); not chosen in the Outline merge.
- Outline: a **live, auto-updating selection silhouette** (regenerated as the art changes) needs an owner field on the minted
  shapes; today a selection silhouette is generated once, like a Layer Outline without the layer.
- Outline: **per-instance outline override** — a Shape Component / Component instance's outline is always mirrored from its
  master (`outline_candidate_faces` refuses a direct edit).
- `ComponentOps` has no Lines handling: Lines on a master layer never reach its instances.
- Outline Layer scope follows the ACTIVE layer; a Layer-mode canvas pick does not change it (follow-up: let it).
- Outline: `LayerOutline.plan_source` / `plan_regions` serve the selection silhouette and Expand to Shapes too -- a
  source-agnostic home (`OutlinePlanner`) would stop the Layer face's class carrying them (left as is by the one-term
  rename, 2026-10-07; behaviour and digests are pinned).
- Holes (`HOLES.md`): Split, Bridge, Grow and Mirror refuse a holed face (`holed_refusal`) -- each could carry the hole rings
  through; and `CompoundMerge` could fold an OLD split compound back into one holed face, so old files shed their
  compounds over time (it refuses holed faces today).
