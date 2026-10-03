# TODO — forward-looking candidates

Not started until explicitly discussed and planned. See `CLAUDE.md` for standing decisions and
`DEVLOG.md` for shipped history.

- Stroke/Line: gradient/textured stroke paint (currently flat colour only), a per-instance stroke
  override on a face (Shape Component instances always follow their master's stroke, no override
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
- Subtract (`.claude/docs/SUBTRACT.md`) doesn't re-derive a Border onto a cut target's successor region(s) — the original
  Border is deleted along with its parent (`delete_shape`'s existing cascade), same as
  `split_face`/`insert_vertex_on_edge`/`dissolve_vertex` already leave a bordered shape.
- Outline section (`.claude/docs/STROKES.md`) has no Border width control: `FaceData.border_width` (default 1.0,
  scaled by whole-document scale) has no UI, so a Border is always one cell unless a scale changed it. A width
  spin in the Border block would need `resync_borders` to re-derive on commit and a decision on the miter spikes
  `_inset_loop` produces at larger offsets.


- `RegionBool.union` on a big many-holed layer: ~29 s for `maga5_grid` layer 0's 204 content regions
  (the old x16 conversion; the Layer Border plan is ~48 s end to end). Every accepted merge re-keyholes
  the growing accumulated region, the same cost `grow` just shed (2026-09-23, see LAYER_BORDERS.md).
  Correct, only slow -- a candidate for the same treatment (merge outers natively, carry holes as
  rings, one `classify` at the end).
- Grid same-colour fuse: the successor of the SVG kind's removed Weld (2026-09-28, see
  `.claude/docs/SVG_ASSETS.md` "No optimizing on the SVG kind") -- overlapping/touching opaque
  shapes of one flat colour on one layer, with no other colour between them in paint order, fused
  into one outline, possibly as an option of the grid Simplify panel. Grid topology makes it a real
  feature, not a port: the union (`RegionBool`), `split_holes` if it encloses a gap, a refit
  (`RingRefit`) or an exact rebuild (`ExactSplit`/`BoundaryStitch`), minting, seam twins and pinned
  vertices shared with neighbours, and Borders/Components/`part_of` compounds.
