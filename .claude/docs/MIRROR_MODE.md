# Mirror mode — live symmetry within a user-drawn region

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just a short pointer in its Standing
decisions section).

## What it is

Live symmetry within a user-drawn rectangle, addon-parity with `polygon_2d_plus`'s Mirror Modifier —
reworked 2026-07-19 from a fixed whole-canvas axis to a flexible, user-placed rectangle, then merged
same-day from two toolbar controls into one; the region itself moved off the document onto
`ToolContext` (transient, never persisted) 2026-07-20. (The original design mirrored the *entire*
infinite canvas across a fixed vertical line at world x=0; a first region-based pass kept a separate
`Btn.MIRROR_REGION` "draw the rectangle" tool alongside a persistent on/off toggle button — flagged
as redundant and merged into a single button the same day. See `../../DEVLOG.md` 2026-07-19 for both
passes.)

## Standing decision

`ToolContext.mirror_region: Rect2i` (grid cells; empty = undrawn) is a true bounded rectangle,
drawn/resized/moved via the single Mirror tool (toolbar `Btn.MIRROR_REGION`, key `M`, in the same
exclusive `ButtonGroup` as Vertex/Edge/Face/Shape/Curve) — press-drag on empty space draws it,
corner/edge-midpoint handles resize it (1-cell-per-axis floor, opposite anchor fixed), a body-press
moves it, right-click clears it. **It is transient session state, not `AssetDocument`'s** — never
saved to disk, not undo/redo-tracked, survives tool/asset switches within one running session (a
document reload always starts blank; `FORMAT_VERSION` 21 -> 22 dropped it from `to_json()`/
`from_json()` — see `../../DEVLOG.md` 2026-07-20). Only the *resulting mirrored geometry* is real,
persisted document data — drawing/resizing/moving/clearing the region isn't itself undo-tracked, but
the slave-geometry rebuild it triggers is (one undo step per gesture, same as before). **There is no
separate on/off flag** — `ToolContext.mirror_active()` is exactly
`TopologyOps.is_region_valid(mirror_region)`; clearing the region — right-click, or re-clicking the
active Mirror toolbar button (both call `MirrorRegionTool.clear_region()`, 2026-07-22) — is the only
way to turn mirroring off, redrawing/resizing it back is the only way to turn it back on. **Esc
deliberately does NOT clear it** (`editor_shell._on_escape()` exempts `ToolController.Id
.MIRROR_REGION` from its step-3 "deactivate active tool" fallback, 2026-07-22): clearing is a real,
undo-tracked document change (the wipe/rebuild it un-gates), so it should only happen via an
explicit action, never as a side effect of the same key that backs out of every other tool. An
in-progress drag still ends in place on Esc as before (`MirrorRegionTool.cancel()`, step 1 of the
cascade, unaffected). The
live-mirroring *effect* stays tool-independent exactly as before this change — gating it by "Mirror
tool currently selected" was considered and rejected, since authoring master-side points always
happens in Vertex/Curve mode, mutually exclusive with the Mirror tool itself; only persistence
changed, not runtime behavior. (An old file's `mirror_on` JSON key, from either pre-region design, is
simply never read again — no migration, same reasoning as the `canvas_cells`→`tile_period`
non-migration, see `INFINITE_CANVAS.md`.) Only geometry **fully inside** the region participates: its
left half is authored ("master"), its right half ("slave") is wiped and regenerated from it after
every change (`TopologyOps.mirror_across_axis(doc, axis_vertical, region)`, idempotent) — geometry
entirely outside the region, or an edge/face **straddling** its boundary (some vertices in, some
out), is left alone: ordinary, unmirrored, freely editable. `axis_vertical` stays a parameter
(`TopologyOps` itself is orientation-agnostic, still tested both ways) even though every real caller
passes `true` — region-mirroring is left/right only. The region's own left/top/bottom edges bound
"master" now too, not just its right edge capped by the midline. `editor_shell._sync_mirror_ui()`
pushes `mirror_active()` to every consumer (ctx, canvas guide+dimming, status bar) — called after
every model change and doc load; the toolbar button's own pressed-look comes from the ordinary
active-tool refresh (`_refresh_tool_ui`), not a separate sync path, since it's just a tool like any
other now.

**Integer-exact reflection at any region position/parity**: the doubled axis coordinate
`2*position + size` is always an integer regardless of whether the region's width/height is odd or
even, so `TopologyOps._mirror_cell`/`_is_slave`/`clamp_delta_to_master` do exact integer-doubled
comparisons — no float axis, even though the true midline can land on a half-cell (only the on-canvas
guide line, in `CanvasView._draw_mirror_region`, uses the float midline, purely cosmetic).

**`MirrorRegionTool` always keeps the region's width (`size.x`) even (2026-07-22)**, even though the
math above tolerates either parity — a UX constraint, not a correctness one: an odd width puts the
midline on a half-cell (between two vertex columns), so no vertex column can ever land exactly on
the axis; an even width puts it exactly on a grid line/vertex column. Both the DRAW commit
(`on_released`) and `_resized_region` extend by 1 cell on whichever side is actually moving (never
the fixed anchor) whenever the result would be odd — height is unconstrained, since mirroring is
left/right-only. MOVE only translates the rect, so it can't break the invariant once established.

**Live during vertex/handle drags, but NOT during a region resize/move**: `ToolContext
.emit_live_change()` is the mid-drag counterpart of `end_change()` — re-mirrors before
`doc.emit_changed()` — so `EditTool`'s vertex/handle drags and insert-on-edge call it instead of a
bare `emit_changed()`. It reads its own `mirror_region`/`mirror_active()` (the only copy that exists,
since 2026-07-20). Went through a `ToolContext` hook rather than a `doc.changed` listener specifically
to dodge a reentrancy guard: the hook only ever fires once per motion event, by construction.
**`MirrorRegionTool`'s own resize/move drags deliberately do NOT call it** (`_apply_live()` in
`features/mirror_region_tool.gd`, 2026-07-19 perf fix) — `mirror_across_axis` is a full wipe+rebuild
whose underlying `VertexStore.find_at`/`EdgeStore.using_vertex`/`find_between`/`FaceStore.using_vertex`
are all linear scans (no reverse index), and a resize/move can flip classification for a large swath
of the document on every single motion event — measurably laggy on real assets (user-reported).
Instead, `_apply_live()` only writes `ctx.mirror_region` and pushes it to `CanvasView`'s own region
cache directly (`canvas.set_mirror_region(...)`, the same call `editor_shell._sync_mirror_ui()` makes
on commit) — cheap, since the rectangle guide/handles and every existing entity's slave/master
dimming (`view_is_slave`) all read that same cache, so they still preview live against the dragged
bounds. The actual slave geometry itself doesn't move/appear/disappear until release, where the
normal `end_change()` -> `_after_model_change()` -> `_apply_mirror_if_on()` path runs the one real
mirror pass. A narrower, lower-risk fix than adding real O(1) indices to the stores (considered,
deferred — would also speed up ordinary vertex-drag live-mirroring, not just this gesture, but
touches every mutator across all three stores). See `../../DEVLOG.md` 2026-07-19 for the fix; before
this, the rectangle guide itself was *also* stale mid-drag — `_apply_live()` didn't push to the
canvas cache at all, so the whole region visibly froze at its pre-drag position for the duration of
any resize/move (fixed in the same pass).

**Slave half is read-only and dimmed**: `TopologyOps.is_slave_vertex`/`_edge`/`_face` classify (a
vertex is slave only if it's *inside the region* **and** strictly past the midline — outside the
region entirely is neither master nor slave, i.e. ordinary geometry, which is what "master" means
"the region's own left half" rather than "everything left of an infinite line"; edge/face slave still
requires **ALL** vertices strictly slave); `Picker`'s entry points take a trailing
`mirror_region: Rect2i` and skip slave hits (its own `axis_vertical=true` stays hardcoded — region
mirroring is vertical-only), `EditTool` box-select filters the same way, and `CanvasView` dims slave
draws by `MIRROR_SLAVE_DIM` (0.45× alpha) — except **vertices**, which are skipped entirely
(`_draw_vertices`), not dimmed: a point handle always reads as grabbable regardless of alpha, so a
ghost dot there is just misleading.

**Master drags are clamped in 2D** (`TopologyOps.clamp_delta_to_master`, used by `EditTool`'s MOVE
drag and `editor_shell._nudge`): a dragged master vertex can't cross the midline (landing exactly on
it is allowed), **and** can't leave the region's own Y-range or its own outer X edge either —
"master" is a bounded half now, not an unbounded half-plane. An origin outside the region entirely is
ungoverned (unclamped); a slave-side origin is ignored, same reasoning as before (an axis-straddling
edge can still be dragged by its master end). Curve handles (`cp1`/`cp2`) are exempt from the clamp —
they're free-vector offsets, legitimately allowed to bow across the axis.

**A region resize/move can orphan a former slave edge** (impossible under the old fixed axis, which
never moved) — `mirror_across_axis` clears every surviving edge's `mirror_of` before regenerating each
pass, so a slave copy that falls outside a shrunk/moved region and survives (no longer fully slave)
doesn't keep pointing at a master it's no longer linked to. **A slave vertex shared by a kept
region-straddling edge/face is protected from the wipe** (only removed if nothing surviving step 1's
face/edge wipe still references it) — otherwise a dangling reference; and mirror-vertex creation
itself is **lazy**, only for a vertex actually used by an edge/face that ends up mirrored (plus a
standalone pass for genuinely isolated in-region vertices) — an eager unconditional pass would create
a stray, unreferenced mirror point for a vertex whose only edge is a straddling one that itself never
gets mirrored.

**Not mirrored**: `FaceGradient` axis/stop geometry (see `GRADIENTS.md`) — `mirror_across_axis` only
ever copies a face's flat `fill` to its slave twin, so a gradient's on-canvas handles stay purely
master-side (candidate follow-up, see `../../TODO.md`); nor can a texture-marker face's *pattern*
visually flip — `ShaderCodegen`'s UV is absolute world/pixel position, not shape-relative, so a
mirrored marker face just continues the pattern (this is inherent to the shared-shader architecture,
not something an editor-side raster trick could fix without also diverging from the real in-game
render — investigated and rejected, see `../../DEVLOG.md` 2026-07-03 (8)). **Is mirrored live
on-screen, but NOT at export time (since 2026-07-20)**: a slave edge's hand-drawn sketchy wobble
(`EdgeData.mirror_of` links it to its master edge) is reflected across the region's midline only in
`CanvasView` (which still has a session's live `ctx.mirror_region` to compute that midline from) —
`SvgExporter` can run standalone/headless via Atlas Export with no editor session, so once the region
stopped being persisted it lost the axis it used to reflect against; a former slave edge now exports
its own independently-seeded wobble, same as any ordinary edge (accepted regression, see
`../../DEVLOG.md` 2026-07-20). Before that change, both `CanvasView` and `SvgExporter` reflected it
identically, computing the midline from `AssetDocument.mirror_region` — see `OUTLINE_STYLES.md`
"Hand-drawn (sketchy) outline lines" for that era's independently-seeded-axis regression fix
(2026-07-19), now moot for export.

## File map

Feature (`features/`):
- `tool_context.gd` — `ToolContext.mirror_region: Rect2i`, `mirror_active()`, `emit_live_change()`
  (the mid-drag re-mirror hook).
- `topology_ops.gd` — `mirror_across_axis`, `is_slave_vertex`/`_edge`/`_face`, `is_region_valid`,
  `clamp_delta_to_master`, `_mirror_cell`/`_is_slave` (integer-doubled axis math).
- `mirror_region_tool.gd` — `MirrorRegionTool`, draws/resizes/moves the region; `_apply_live()`
  (cache-only push during a resize/move drag, no full remirror).
- `edit_tool.gd` — vertex/handle MOVE drag calls into `emit_live_change()` and
  `clamp_delta_to_master`.
- `picker.gd` — trailing `mirror_region: Rect2i` param on entry points, skips slave hits.

Data (`documents/`):
- `vertex_store.gd`/`edge_store.gd`/`face_store.gd` — linear-scan lookups (`find_at`,
  `using_vertex`, `find_between`) that make a per-motion-event full remirror too slow, the reason
  `MirrorRegionTool`'s own drags skip it.
- `edge_data.gd` — `EdgeData.mirror_of` (sketchy-wobble link to the master edge, live-only).
- `asset_document.gd` — `FORMAT_VERSION` history: `mirror_region` added at v19, `mirror_on` dropped
  at v20, `mirror_region` itself dropped at v22 (moved to `ToolContext`).

UI (`ui/`):
- `canvas_view.gd` — `_draw_mirror_region`, `set_mirror_region`, slave dimming (`MIRROR_SLAVE_DIM`),
  `view_is_slave`, `_draw_vertices`'s slave-skip.
- `toolbar.gd` / `tool_button.gd` — `Btn.MIRROR_REGION`, `Glyph.MIRROR`.

Coordinator (`main/`):
- `editor_shell.gd` — `_sync_mirror_ui()`, `_nudge` (clamp_delta_to_master usage).

## Related precedent this feature borrows from

- `GRADIENTS.md` — a gradient's axis/stop geometry is the one per-face thing mirroring doesn't
  reach.
- `OUTLINE_STYLES.md` "Hand-drawn (sketchy) outline lines" — the pre-2026-07-20 export-time reflection
  this feature used to have, and the independently-seeded-axis regression fix from that era.
