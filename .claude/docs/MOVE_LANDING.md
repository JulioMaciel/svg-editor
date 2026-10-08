# Move landing — hand moves put vertices ON the 0.1 grid

Found 2026-10-03 from a Log to Clipboard report: maga5.5's `v6842` (24.568562,58.369026) was off-grid.
It was minted by Subtract Z (an exact junction, by design — `SUBTRACT.md` "No vertex is snapped anywhere
on the exact path"), but every later hand move kept it off: a drag added a 0.1-snapped DELTA to the start
position, so the offset survived, and smart-align could pull a vertex onto an off-grid neighbour's
coordinate (`d=0.231438,-0.3` in the session log is that magnet).

## Rules

- **A lone vertex is PLACED** (`MoveLanding`, pure). When every dragged vertex starts on ONE position
  (`MoveLanding.is_one_point`: a vertex plus seam twins stacked on it), the drag/nudge delta is replaced by
  `landing_delta` — the step to the nearest 0.1 grid point (`TopologyOps.snap_decimal`). A grid vertex keeps
  its step; an off-grid one is repaired. `EditTool.on_dragged` (once `_move_one_point` is set at gesture
  start, in both places `_orig_pos` is built) and `EditCommandsController.nudge` both call it.
- **Anything else is a rigid translation** and keeps its delta: an edge, face, shape or layer drag carries its
  own off-grid vertices (Subtract junctions) unchanged, so seams stay shared and the art is not distorted.
- **A press that never drags changes nothing** — the repair applies on the first real drag step, after the
  zero-delta early return.
- **Smart-align matches only on-grid coordinates** (`TopologyOps.on_decimal_grid`): `_apply_alignment` skips an
  off-grid candidate coordinate and an off-grid dragged coordinate (per axis); Layer mode drops off-grid
  candidate coordinates when gathering and off-grid moving anchors per frame (`BboxAlign.on_grid_only`).
  A centre anchor on a 0.05 therefore no longer matches — the price of never leaving the grid.
- `TopologyOps.on_decimal_grid` is the one predicate; `SelectionReport`'s `offgrid` flag uses it too.

## Not covered (by design)

Subtract's exact junctions, the outline generator (Layer Outline rings, a selection's silhouette, Expand to Shapes) and
Mirror's on-axis splits still place sub-grid vertices —
only a hand move repairs them, and only when a single vertex is moved. The Hull / Grow / Duplicate copies of
an off-grid vertex stay off-grid until it is moved.

## Tests

`move_landing_test.gd` (the math), `edit_tool_test.gd` ("lone off-grid vertex lands on the grid", "align
ignores an off-grid candidate", rigid-end and Layer-mode variants, click costs no undo step),
`editor_shell_test.gd` (nudge lone / rigid), `bbox_align_test.gd`, `topology_ops_test.gd`.

## Standing decision

A hand move never leaves a lone vertex off the 0.1 grid: a drag or nudge of a single position lands it on a
grid point (`MoveLanding`), a multi-vertex move stays rigid, and smart-align matches only on-grid
coordinates (user request, 2026-10-03). Subtract's junction placement is unchanged.
