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
- A Hole's own stroke can only outline the hole's OWN rim; a parent face's stroke never reaches
  around a hole it cuts (resolved from the parent's own outer boundary only, deliberately not the
  bridged/keyhole polygon). Revisit if a hole ever needs its rim painted by the PARENT's stroke.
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


- SVG import: "underlay" hole elimination (`.claude/docs/SVG_ASSETS.md` "The pipeline") -- drop a
  converted face's holes and send it behind the opaque fills that cover them, per face, falling back
  to keeping the hole wherever that would change a pixel (`RegionBool` coverage test). Only worth it
  if `tools/asset_gen.gd to-grid`'s hole-bridge proxy still shows holes costing real time after the
  2026-09-23 frame/texel-tolerance change. NOT a split into hole-free pieces (SDF seams, cut-edge
  strokes -- rejected, same doc).
- `RegionBool.grow`/`difference` on a many-holed region: on `maga3`'s 75-hole line-art ring, growing
  by 0.05 cells returned the inset of a 55-cell² hole as a FILLED island -- the chained keyhole
  bridging (`SvgFlatten.bridged_polygon` re-run on an ever-holier piece) is not reliable at that size.
  Found while fixing SvgMerge/SvgSimplify (both now avoid keyholing big rings, see
  `.claude/docs/SVG_ASSETS.md`); `LayerBorder` still builds on `RegionBool` and could fill a real gap
  on complex art. Reproduce with `RegionBool.grow(<maga3 node 160 region>, 0.05)` and look for a
  hole-less region whose bbox matches a hole's.
