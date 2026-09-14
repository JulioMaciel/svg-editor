# TODO — forward-looking candidates

Not started until explicitly discussed and planned. See `CLAUDE.md` for standing decisions and
`DEVLOG.md` for shipped history.

- Grid Filter: add a stroke criterion (width/color chips) to `features/grid_filter.gd`/
  `ui/grid_filter_panel.gd`, mirroring the `Paint` axis rather than `Role` (a stroke is orthogonal
  to Border/Hole/Instance). Deferred from the initial Stroke feature — see `.claude/docs/STROKES.md`.
- `SvgExporter`'s grid branch: emit a stroked face's band as an extra `<path>` (fill = stroke
  colour, no `stroke=`/`stroke-width=` — SVG has no alignment concept, so those attributes would
  silently re-read INSIDE/OUTSIDE as CENTER on reimport). Low priority: `SvgExporter.to_svg`'s grid
  branch has no production caller today (only `tests/unit/svg_writer_test.gd`).
- `SvgToGrid._emit_border`: convert a filled+stroked SVG shape to a real Stroke property instead of
  a fixed-1.0-cell Border — would keep the imported stroke's real float width instead of snapping
  to 1 cell. Deliberately left alone for now; see `.claude/docs/STROKES.md`'s "known gaps".
- Stroke: gradient/textured stroke paint (currently flat colour only), a per-instance stroke
  override (Shape Component instances always follow their master's stroke, no override field like
  `instance_fill_override`), dash/cap styling (every grid face loop is closed, so there was no
  "open path" case to design caps for).
- A Hole's own stroke can only outline the hole's OWN rim; a parent face's stroke never reaches
  around a hole it cuts (resolved from the parent's own outer boundary only, deliberately not the
  bridged/keyhole polygon). Revisit if a hole ever needs its rim painted by the PARENT's stroke.


