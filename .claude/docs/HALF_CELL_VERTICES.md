# Half-cell vertex snap — toolbar toggle + Ctrl+Wheel, and why it's integer doubling, not floats

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just a short pointer). Like
`PREVIEW_CRISP_EDGES.md`, the point of this doc is the discussion history — the design only makes
sense in light of what was considered and rejected first.

## What it is

A toolbar toggle (the "½ Snap" button, next to Curve mode) plus a Ctrl+MouseWheel shortcut
(wheel up = enable, wheel down = disable) that lets an `EditTool` vertex drag land on a half-cell
position instead of only whole grid cells — useful for refining a shape whose existing geometry
already uses the full grid resolution and needs a point somewhere in between.

## Discussion history

1. **Atlas export evaluation** (the trigger for this whole line of questioning) — is the atlas
   packed as tight as the SDF/crisp-edges technique allows, and is a 0.5-precision vertex worth
   adding? Confirmed per-asset bake dims already come from `ExportBounds.compute(doc)` (content
   bbox, not a fixed canvas) and `AtlasPacker` already shelf-packs tight — no waste there. The one
   real waste found was pages always being written at the full `page_size` square regardless of
   occupancy; fixed separately by `AtlasWriter.trim_pages` (see `ATLAS_EXPORT.md`, unrelated to this
   feature except for sharing the same conversation).
2. **Decimal vertices vs. rescaling the grid** — the original framing of "how would I even place a
   point at half a cell." Decimal (float) vertex storage was flagged as invasive: `VertexStore
   .find_at`'s exact `Vector2i` equality (vertex dedup/reuse), Mirror mode's integer-exact
   `_axis2`/`_is_slave`/`clamp_delta_to_master` doubled-axis math, a format version bump, and touching
   every consumer of a vertex position. Rescaling the whole grid (multiply every coordinate by a
   factor, keep everything integer) was cheaper architecturally but, if applied broadly across many
   assets, inflates every scaled asset's SDF-bake texel footprint for a project-wide adoption that
   was never asked for.
3. **Re-evaluation from the shipped shader/atlas pipeline's runtime perspective** — the crisp-edges
   fragment shader does zero per-vertex work; its cost is purely a function of on-screen pixel
   coverage, completely decoupled from authoring precision. The real runtime lever is SDF-bake texel
   footprint (`bake_longest = clampi(longest_cells * 8, 1, 256)`,
   `features/game_preview_renderer.gd:252`) — quadratic in an asset's content-bbox cell count, capped
   at 256 texels/side. Checked `ExportBounds.compute` (`features/export_bounds.gd:44-47`): its bbox
   always rounds outward to whole cells regardless of whether a vertex sits at an integer or
   fractional position — so *true* fractional vertices add precision with **zero** bake-footprint
   cost, while a grid-scale doubling roughly **quadruples** an asset's footprint (up to the cap) for
   the same visual size, since it doubles the content bbox's cell count on both axes. On pure
   runtime-cost grounds, decimal vertices won this round.

## Why we still built it as integer doubling, not float storage

The runtime-focused conclusion favored true decimal vertices — but this feature is implemented as
per-document coordinate doubling anyway (`TopologyOps.elevate_half_cell`), for two reasons:

- **None of decimal storage's editor-side correctness risk.** Confirmed by direct code reads before
  building: `VertexStore` (`documents/vertex_store.gd`), `TopologyOps`'s mirror math
  (`features/topology_ops.gd:520-622`), and `Picker` (`features/picker.gd`, already tolerance-based
  throughout, never relies on exact vertex equality) need **zero** type changes. A "half cell" is
  just an ordinary odd integer once a document's coordinate space has been doubled — the mirror
  math's `2 * p.x` doubling trick (`_axis2`/`_is_slave`) stays exact under this scheme for free,
  since doubling an already-doubled integer is still an integer.
- **The atlas-footprint cost that made grid-scaling look bad in the runtime discussion was about
  *blanket*, project-wide adoption — not a deliberate, per-asset opt-in.** `elevate_half_cell` only
  ever runs once, on the specific document the user turns the toggle on for (`main/editor_shell.gd`'s
  `_on_vertex_half_snap_changed`), never automatically and never for every asset in the project. A
  document that never uses this feature never pays any part of the cost.

In short: the runtime analysis picked a winner in the abstract, but the concrete engineering
tradeoff (safety and simplicity of integer doubling vs. the correctness risk of real floats) plus
making the atlas cost strictly opt-in reversed that pick for the actual implementation. If a future
need genuinely requires *many* assets to carry half-cell precision, re-read this section before
reaching for a blanket rescale — that's exactly the scenario this design avoids, not the one it
optimizes.

## Mechanism

- `TopologyOps.elevate_half_cell(doc)` (`features/topology_ops.gd`) — one-time, unconditional:
  doubles every vertex position, every edge's `cp1`/`cp2` curve control offset (confirmed in
  `edge_data.gd` these are raw offsets added straight to `pa`/`pb`, not normalized — they must scale
  alongside the vertices or a curve goes half as bowed), and `doc.tile_period` if set; halves
  `doc.px_per_cell` so the exported pixel size is unchanged. Sets `doc.vertex_elevated = true`. (No
  longer touches a mirror region — since 2026-07-20 that's transient `ToolContext` state, not the
  document's; see `../../CLAUDE.md` "Mirror mode".)
- `AssetDocument.vertex_elevated: bool` — persistent, sticky per-doc fact recording whether
  elevation has happened. Never reverts.
- `ToolContext.vertex_half_snap: bool` — global/session toggle state (Settings-backed, mirrors
  `curve_snap`'s exact shape — not per-document), controlling live snap granularity for whichever
  doc is open.
- The toggle (toolbar button or Ctrl+Wheel) both call `editor_shell._on_vertex_half_snap_changed`,
  which persists the Settings flag and — only the first time it flips on for a document that isn't
  yet elevated — runs `elevate_half_cell` as one normal undoable step (`ctx.begin_change()`/
  `end_change()`).
- `EditTool._snap_cell` (`features/edit_tool.gd`) — the only new drag-time logic. Confirmed the
  existing drag pipeline (`GridSnapper.screen_to_cell` always rounds to the nearest whole native
  unit) needs no change at all for "half-snap ON": once a doc is elevated, its native unit is already
  twice as fine, so ordinary rounding already lands on half-cell positions. The only new behavior is
  the reverse case — an elevated doc with the toggle OFF coarsens the incoming cell to the nearest
  even integer, so a drag can't accidentally leave a stray half-cell vertex.
- Ctrl+Wheel could not go through `ShortcutActions`/`ShortcutMap` — confirmed that system is
  keyboard-`InputEventKey`-only end to end (`editor_shell._unhandled_key_input` filters out non-key
  events before `ShortcutMap.resolve` is ever reached, and its persistence round-trips through a
  `Key`-enum-only string codec). Hand-wired directly in `CanvasView._handle_button`, mirroring the
  `f63f2ba` "Scroll to resize the Add tool's shape preview" precedent: a boolean-state gate inside
  the existing wheel branches, checked first so it takes priority over both zoom and the
  shape-preview-resize routing.

## Known accepted tradeoffs

- **SDF-bake footprint growth.** An elevated asset's content bbox doubles in cell count on both
  axes, so its baked SDF/color texel footprint grows roughly 4× (up to the 256-texel/side cap) —
  exactly the cost flagged in the runtime discussion above, now scoped to only the assets that
  actually opt in.
- **`px_per_cell` floor-division drift.** An odd `px_per_cell` loses at most half a pixel of intended
  scale on elevation — not guarded against; `ExportBounds`'s existing `SLACK_CELLS` padding already
  absorbs sub-pixel concerns elsewhere in this pipeline.
- **No un-elevation.** Toggling off only coarsens future drags back to whole-cell positions; it does
  not undo an existing half-cell vertex or shrink the coordinate space back down. Consistent with
  other one-way data facts in this codebase (e.g. a curve's bow data survives being straightened).

## File map

- `features/topology_ops.gd` — `elevate_half_cell`.
- `documents/asset_document.gd` — `vertex_elevated` field, JSON round-trip, `FORMAT_VERSION` 21.
- `core/settings_keys.gd` — `EDITOR_VERTEX_HALF_SNAP` / `DEFAULT_VERTEX_HALF_SNAP`.
- `features/tool_context.gd` — `vertex_half_snap`.
- `features/edit_tool.gd` — `_snap_cell`/`_round_even`, applied in `on_pressed`/`on_dragged`.
- `ui/tool_button.gd` — `Glyph.HALF_SNAP` + its `_Glyph._draw()` case.
- `ui/toolbar.gd` — the button itself, `half_snap_toggled` signal, `set_half_snap_pressed`.
- `ui/canvas_view.gd` — `vertex_half_snap_requested` signal, the Ctrl+Wheel branches in
  `_handle_button`.
- `main/editor_shell.gd` — wiring + `_on_vertex_half_snap_changed` (the one-time elevation call
  site).
