# TODO — forward-looking candidates

Not started until explicitly discussed and planned. See `CLAUDE.md` for standing decisions and
`DEVLOG.md` for shipped history.

- `SvgExporter`'s grid branch: emit a stroked face's band as an extra `<path>` (fill = stroke
  colour, no `stroke=`/`stroke-width=` — SVG has no alignment concept, so those attributes would
  silently re-read INSIDE/OUTSIDE as CENTER on reimport), and a Line's own band the same way. Low
  priority: `SvgExporter.to_svg`'s grid branch has no production caller today (only
  `tests/unit/svg_writer_test.gd`).
- Stroke/Line: gradient/textured stroke paint (currently flat colour only), a per-instance stroke
  override on a face (Shape Component instances always follow their master's stroke, no override
  field like `instance_fill_override`), dash pattern (no `Geometry2D` call dashes a polyline; a real
  chopping pass before the offset call, not attempted — caps themselves ARE designed now, see
  `.claude/docs/LINES.md`).
- A Stroke on a compound split around a hole (`RegionBool.split_holes` -- Subtract with an enclosed
  cutter on a stroked target, or a ported legacy Hole's stroked parent) is resolved per PIECE, so it
  also strokes the cut lines. SvgToGrid avoids it with rim ribbons; a compound-wide stroke resolver
  (union the pieces, stroke the union's rings) would fix it everywhere.
- `SvgToGrid._emit_ribbon` still produces the old `2N`-baked-offset ribbon-shape face for an
  unfilled/open SVG subpath — converting it to a real Line instead (live width, real caps) is a
  natural follow-up now that one exists (`.claude/docs/LINES.md`), not done when Lines shipped.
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


- `RegionBool.union` on a big many-holed layer: ~29 s for `maga5_grid` layer 0's 204 content regions
  (the old x16 conversion; the Layer Border plan is ~48 s end to end). Every accepted merge re-keyholes
  the growing accumulated region, the same cost `grow` just shed (2026-09-23, see LAYER_BORDERS.md).
  Correct, only slow -- a candidate for the same treatment (merge outers natively, carry holes as
  rings, one `classify` at the end).
