# Fit Canvas — resize the whole asset onto a smaller power-of-two frame

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps a pointer + a Standing decision).

**Replaces the wheel-driven Scale button** (2026-09-20). It had no target, no preview and no idea what size an
asset SHOULD be, and it silently mis-scaled outline widths and Component anchors; Fit fixes all of that. (Per-selection scaling is gone.)

## What it is

The grid toolbar's **Fit** button (same slot and `Glyph.RESIZE` as the old Scale) opens a page of the bottom dock
(`CONTEXT_DOCK.md`). The asset's current export frame is shown ("Now 48 x 37 cells, fits 64 x 64"), and:

- **Target frame** — a discrete slider over `FitCanvas.ladder(doc)`: every power of two from 8 up to,
  but excluding, the asset's longest side (`ExportBounds.compute`). Always smaller than the current
  size; the largest option (the mildest step down) is preselected.
- **Detail** — 0..100%, default 30. How many baked texels of the FINISHED sprite `ShapeSimplify` may
  give up (`FitCanvas.tolerance_for`); 0 = off, a pure resize.
- **Whole cells** — additionally rounds every vertex to a whole cell; a shape rounding would break keeps
  its 0.1 positions.

Moving any control re-plans (debounced) and the canvas shows the **whole asset at its new size**
(exclusive ghost, target frame outlined). **Apply** commits as ONE undo step; **Cancel**/Esc/X discard.
No selection or mode gate — a fit is whole-asset, so only the document enables the button
(`ladder` non-empty).

## Why the frame is the unit

The atlas bake is `bake_longest = clamp(longest_cells * 8, 1, 256)`
(`GamePreviewRenderer.sdf_bake_dims`):

| longest cells | baked texels/side | texels per cell | atlas area |
|---|---|---|---|
| 128 | 256 (capped) | 2.0 | 1x |
| 64 | 256 (capped) | 4.0 | 1x |
| **32** | 256 | **8.0** | 1x |
| 16 | 128 | 8.0 | 1/4x |
| 8 | 64 | 8.0 | 1/16x |

An asset over 32 cells pays for detail the bake cannot reconstruct. Fitting it down loses NO baked
resolution (the texture stays 256) and doubles/quadruples its per-cell density; below 32 the texture
itself shrinks. `doc.px_per_cell` has no influence on the atlas at all — it is the SVG export scale, the
pattern UV scale and Layer Outline's px-to-cell divisor.

## Pipeline — `features/fit_canvas.gd` (`FitCanvas`), all on a CLONE

`plan(doc, target, strength, whole_cells)` is **pure** — it restores `doc.snapshot()` into a scratch
`AssetDocument` (the same JSON round trip one undo push costs; the reference image is stripped from the
snapshot so the PNG is never decoded) and never touches `doc`. So the frame, the vertex counts and the
ghost are **measured, never predicted**: `ExportBounds` rounds outward and adds slack + outline reach,
which no formula on the unscaled art can foresee. This is not the document-clone RENDERING CLAUDE.md
rejects for Subtract — the canvas still only receives flat rings.

1. **Strip Layer Outlines.** A Layer Outline is generated once at 0.01-cell precision, a rim ~1/16 cell
   thick; it cannot survive the 0.1 snap (and Simplify would eat a band that thin). Its layers are
   remembered and the outline is **rebuilt from the layer's recipe** at the end (`LayerOutline.plan` +
   `apply`, exactly what "Update Outline" does). Hand edits to it are discarded; a hidden outline stays
   hidden.
2. **Simplify** (`ShapeSimplify.plan_tol` + `apply`) over every face outside a Component tree, at
   `tolerance_for(target, current, strength)`: the target frame's `sdf_bake_dims(...).cell_size`
   (target-cells per texel) times a log-mapped 0.25..6 texels, divided by the nominal scale factor to
   express it in the CURRENT cells the reducer measures in. Skipped past `MAX_TOTAL_ANCHORS` (3000
   loop vertices — the reducer costs ~0.5 ms/anchor) with a warning.
3. **Solve the factor** (`_solve_factor`): the largest f whose realized frame still fits, found by
   evaluating the REAL pipeline. Seeded from a constant-slack model, then bracketed and bisected (M(f)
   is a monotone integer step function) until the bracket spans under a cell; at most `SEARCH_EVALS`
   evaluations, each a restore + scale + `ExportBounds`. A `tile_period` doc skips the search
   (`factor = target / tile_period`, frame exactly target x target) and scales about the ORIGIN so
   the frame stays `[0, tile_period]`; every other doc scales about its vertex bbox centre.
4. **Scale** — `ScaleOps.scale_whole_document`, see below. Optional **whole-cell snap**
   (`_snap_whole_cells`): round every vertex, then give the original position back to every vertex of
   any face that drew before and no longer does (judged by `RingRefit.is_simple_ring`, the renderer's
   own ear clipping), re-validating up to `SNAP_PASSES` times — vertices are shared between welded
   faces, so per-vertex backtracking has no local answer.
5. **Resync, clean up, audit, rebuild.** `_resync` runs what `ToolContext.end_change` would (Shape
   Instances, Layer Instances) so the clone is the true post-commit state. Then the snap
   repair on shapes about to collapse, `_merge_stacked_corners`, the snap repair on shapes that still
   do not draw (both below), an audit against the faces that drew before (`collapsed` / `degraded`),
   and the Layer Outline rebuild — skipped when the art alone already overshoots (the rebuild is a
   Clipper union per layer, ~0.5 s each on a big one) and, when layer outlines exist, the search reserves one
   cell of headroom so a rim rarely tips the frame over and forces a second rebuild.

**`apply(doc, plan)` restores the plan's own snapshot** into the live document — the preview IS the
result, Apply costs no second reducer run, and preview == commit holds by construction. Guards: a
refused/no-op plan is rejected, and a **stale** one (`plan["stamp"]`, a fingerprint of vertices, edges,
face loops, line count, `tile_period` and `px_per_cell`) is refused whole. `doc.name` is pinned, and the
live `ReferenceImage` object is put back (with its scaled rect) because the snapshot carries none. The
shell wraps it in `begin_change`/`end_change`, filtering selection/edit focus/panel highlights through
`_apply_ui_state` (the undo path's dead-id filter) first.


## The whole-document scale — `ScaleOps.scale_whole_document`

`scale_whole_document(doc, factor, pivot := NO_PIVOT, checked := true)` was widened for this feature
(the old wheel Scale left all of it behind):

- **`pivot`** — the fixed point; `NO_PIVOT` (default) keeps the historical target-bbox centre, an
  explicit point (the origin, for a `tile_period` doc) overrides it.
- **`checked = false`** skips only the weld test (below); the frame search must not be refused
  mid-search. Fit never uses the checked form.
- **`_scale_document_extras`** — what `scale_target` does not walk: face and Line **outline widths**
  (grid cells — unscaled, a 4x shrink left every outline 4x too fat), Component/Shape-Component
  **`instance_offset`** (an ABSOLUTE anchor the instance is re-derived from every tick — unscaled, the
  resync lands the scaled master at the old anchor), and the **reference image rect** so a tracing guide stays under the drawing it traces.
- `px_per_cell` divides by the factor and `tile_period` multiplies (the old compensation, kept): it
  preserves the SVG export's pixel size and every pattern's on-shape scale (`uv = world * px_per_cell /
  tiling`). A Layer Outline recipe (`LayerData.outline`) is scaled too (`OutlineRecipe.scale`: every distance is in grid cells, min piece × factor²), BEFORE the rim is rebuilt.
- `scale_target` itself is unchanged for a partial selection (no doc-wide pixel contract to keep).

`can_scale_target` (still used by any checked caller, and pinned by tests) got two relaxations that a
real asset (`human`, 340 vertices) forced: it is keyed by SOURCE POSITION — two distinct vertices that
already share a position (a Split's twin cut vertices, the two sides of a split-hole cut) keep
sharing it and are no weld — and "same position" is within `COINCIDENT_EPS` (0.005), since mirror/
duplicate leave `26.3` next to `26.19999`. Before, one such pair refused every whole-document scale at
any factor.

### Why the whole-document case compensates px_per_cell

`ScaleOps.scale_whole_document(doc, factor)` is `whole_document_target` + `scale_target`, plus
`px_per_cell = maxi(1, roundi(px_per_cell / factor))` and (only when already `> 0`)
`tile_period = maxi(1, roundi(tile_period * factor))` — exactly what `scale_grid_up`/`scale_grid_down`
used to do, generalized from a fixed ×2/÷2 to an arbitrary `factor`. Two reasons this survives as its
own case rather than folding into plain `scale_target`:

- **A per-shape/per-layer scale has no document-wide pixel contract to preserve.** Resizing one
  shape is supposed to make it visibly bigger or smaller in the exported atlas — compensating
  `px_per_cell` for a partial selection would silently cancel out the very resize the user asked for.
- **The whole-document case is the one that inherits Grid+/Grid-'s original promise**: "make my
  editing grid finer/coarser without changing what ships." An arbitrary `factor` makes `px_per_cell`'s rounding drift possible (see the tradeoffs below); `ExportBounds`'s `SLACK_CELLS` padding absorbs sub-pixel concerns.

### Tradeoffs

- **`px_per_cell`/`tile_period` drift.** `scale_whole_document` rounds both to the nearest int via
  `roundi`, so a `factor` that doesn't divide/multiply them evenly loses a fraction of intended scale.
  Not guarded against; `ExportBounds`'s `SLACK_CELLS` padding absorbs sub-pixel concerns elsewhere in
  the pipeline.
- **A Shape Component instance's own geometry can't be scaled independently** — it is re-derived from
  its master every tick. A whole-document scale scales master, instance and the instance's absolute
  anchor together, so the pair stays consistent.

## Sub-grid detail is repaired or dropped, never refused

The first design refused a fit when two distinct vertices would land on one 0.1 point (the old Scale's
"minimum size" rule). Real assets killed it: `human` at its mildest step (67 -> 64, factor 0.955) had 13
such pairs — float-noise coincidences and genuinely
sub-cell detail shapes. One tiny shape must not block the fit of a 340-vertex creature, and a global weld
test is the wrong criterion anyway: two unrelated shapes' corners touching is harmless. The criterion
that matters is **does each shape still draw**, so:

- the scale always goes through; `_merge_stacked_corners` merges CONSECUTIVE corners of one face the
  scale left on a single point (`VertexEdgeOps.merge_vertices`), but only when both belong to that face
  alone and carry just its two sides, and never on a Component master/instance or anything in
  a Component tree — so a merge can never weld two shapes or desync a derived one;
- a face that falls below 3 distinct corners is removed and counted (`collapsed`, "N shape(s) shrank
  below the 0.1 grid and are dropped"); one that survives but no longer triangulates directly is counted
  (`degraded` -- the canvas may still fill it via `planarize`, or may not);
- the panel reports both. Raising Detail (drop the vertices first) or picking a larger target avoids them.

### The snap repair -- `features/snap_repair.gd` (`SnapRepair`), 2026-09-24

The 0.1 snap, not the shrink, is what breaks shapes: `scale_target` rounds every vertex on its own while
curve handles scale exactly. On `maga5.5_grid` (48x84 -> 19x31 cells) the same factor WITHOUT the snap
broke 0 of 294 faces; with it, 12 slivers collapsed and 8 faces self-crossed -- one (a collar with 3
holes) then failed every canvas recovery at zoom >= 1. So before anything is dropped, `_Job.commit` runs
`SnapRepair.repair` twice: on shapes about to fall below 3 distinct corners (BEFORE the merge, which
would delete them), then on shapes that still do not draw (AFTER it, which cleans up the stacked corners
of shapes that keep 3+). Per face: greedy vertex moves -- each end of a bad side (crossing the boundary,
folded back, or sitting on one point) tried at every OTHER corner of the 0.1 cell its exact position lies
in, the move that removes the most crossings taken, until the face draws; then the bad sides' bows scaled
toward straight (0.75, 0.5, 0.25, 0 -- 0 stores the edge STRAIGHT); else everything undone. It stays ON
the 0.1 grid (at most 0.14 cells, under a texel at 8 texels/cell), moves only vertices `_movable_positions`
hands it (no Shape Component instance, nothing in a Component INSTANCE tree -- all
derived, overwritten by the next resync) and refuses a move that stops a protected neighbour drawing. A
Component MASTER is movable, unlike for the merge and Simplify: those DELETE vertices an instance map
addresses by id, a move keeps every id and the resync carries it into the instance (maga_cc's eyebrow
master and instance both self-crossed until masters were allowed).

**Only shapes at least one TARGET texel big are repaired** (`min_rescue_area`, the target frame's
`cell_size` squared): a sub-texel speck is dropped rather than inflated to the grid, and nobody sees it
cross (the bake fills a self-crossing ring regardless). That gate also keeps the cost off an asset full
of specks: without it `maga_cc` at 8 cells spent +1.9 s failing to repair 32 invisible faces. On
`maga5.5_grid` at 32 cells the result is 12 dropped -> 4 (all under a texel), 8 self-crossing -> 0; the
panel reports "N shape(s) nudged on the 0.1 grid to stay intact" (`rescued` + `repaired`), and a
shape it could not fix as "cross themselves at this size and may not fill" (`degraded`).

**Twins move together** (2026-09-25). Two shapes meeting along a seam -- a compound's pieces, a Split's
halves, a flush Subtract -- share each seam point by POSITION with different vertex ids. Moving only the
bad shape's copy opened a gap on one side of the seam and an overlap on the other. `repair` groups every
movable vertex by its exact (pre-snap) position (`twin_groups`); a move takes the whole group
(`movers`), is guarded against every face any of them bounds (`_guard`), and the bow shrink scales a
twin face's matching edge (both ends among the movers) by the same factor, so both sides of the seam
stay one curve.
## Layer Outlines, Component trees, outlines

- **Layer Outlines** — stripped and rebuilt (step 1/5) from the layer's recipe, which `scale_whole_document` scaled with the art (`OutlineRecipe.scale`, grid cells), so the rim keeps its relative thickness; in the atlas it is a fraction of a texel at a small frame, so widen the recipe ("Outline Width...") after a big shrink if it should still read. The recipe's own clamp (0.02–4 cells) can cap a huge scale.
- **Component trees** — a Component layer's vertices are addressed by id from `instance_vertex_map`, so
  Simplify skips every face in one (`_in_component_layer`, master OR instance, including sub-layers) and
  the merge cleanup does too; the scale carries master and instance together and the resync keeps the
  instance consistent. (`ShapeSimplify._is_target` itself only guards the SHAPE-level component flags.)
- **Outlines scale with the art** (`FaceData.outline_width`, grid cells, scaled by `scale_whole_document`). History:
  the retired per-shape Border used a hard-coded 1-cell offset, so after a shrink its miter spikes did not
  shrink and the frame search chased them (maga_cc fitted to 8 cells at a factor of 0.0116 instead of ~0.31,
  2026-09-24); its width was made scalable then, and the Border itself was retired into the live Outline
  (2026-10-06).


## The ghost — `CanvasGhosts.set_asset`

The per-shape ghost (Subtract/Simplify) draws flat rings at 0.55 alpha over the original and hides only
the target faces. A whole-asset preview must replace everything, so the SAME channel gained an
**exclusive** mode: `ghosts.exclusive` makes `_draw()` return right after the grid — no faces, edges,
vertex handles, orphan marks or reference image under or over it — and draws the rings at their own
alpha plus the target `ghosts.target_frame` outline. `ghosts.ring_tris` are the rings' triangle lists computed
ONCE by the planner through the canvas's OWN fill chain (`FlatArt.push_fill` -> `FillTriangulator
.ring`, the very call `CanvasView._face_points` makes) -- a shorter
private chain here once dropped `maga5.5_grid`'s 77-hole black outline from EVERY fit preview while the
canvas filled it fine (2026-09-24), so a preview now cannot fill less than Apply will draw:
a whole-document ghost is not "small" the way a Subtract one is, so it must not pay ear clipping per
redraw. Paint order is true paint order (layers bottom to top; a face's fill, then its outline band; the
layer's Lines above its faces). One shared channel:
`ghosts.set_shape` and `ghosts.clear` both end exclusivity.

## UI wiring

- `ui/fit_canvas_panel.gd` — Simplify panel's shape (`_init()`-built, `anchor_top_left`, generation-
  guarded debounce with the tree-less synchronous fallback, warnings CLEARED not hidden); one
  `params_changed` signal for all three controls since they share one plan. Holds no document.
- `ui/toolbar.gd` — the Fit button keeps the Scale slot outside the exclusive tool group;
  `fit_toggled(on, rect)`, `set_fit_enabled`, `set_fit_pressed`.
- `main/controllers/fit_controller.gd` — `FitController`: `open`/`close`/`refresh_preview`/`_arm_ghost`/`apply`,
  `refresh_enabled` (document-only gate). The shell fans `queue_replan` out of `_after_model_change` (a fit plan
  is the heaviest of the five; live drags do not reach that hook — `emit_live_change` only emits `doc.changed` —
  so this runs once per committed edit or undo/redo).
- **The op pages are a QUARTET** (Filter / Subtract / Simplify / Fit; Outline became the Outline
  page, which joined them in the dock on 2026-10-07, `SHAPE_OUTLINES.md`), all routed
  through `_close_op_pages`; `FitController.close` disarms the ghost only while its own panel is visible.

## Per-selection scaling is gone

There is no way to resize one shape or one layer (Ctrl+Wheel is a plain zoom). `ScaleOps.scale_target`/`whole_document_target` stay: Fit and Mirror/Flip use them.

## Known gaps

- **No SVG-kind fit.** An SVG asset has its own transform, but no fit-to-frame — and, by design, no
  optimizer at all: it is optimized on its grid copy (`SVG_ASSETS.md` "No optimizing on the SVG kind").
- **The exclusive ghost is a size preview, not a renderer:** gradients are their mid-stop colour, a
  pattern its flat base colour, vertex colours are ignored. While it is up the canvas shows no hover or
  selection feedback, and clicks still reach the ORIGINAL geometry underneath.
- **A plan is synchronous.** ~3 s on the 1.7k-vertex, 739x1027-cell real asset (`tools/bench_fit.gd`:
  ~0.9 s reducer, ~0.65 s frame search, ~1 s per Layer Outline rebuild pair); the debounce means only
  the last tick of a slider drag runs. Everything else in the real store plans in under ~140 ms.
- Whole-cell snap is all-or-nothing per FACE (a stubborn face keeps its 0.1 positions) and can leave
  a shape off the integer grid; hand edits to a Layer Outline are discarded by the rebuild.
- `px_per_cell` rounds to an int, so a factor that does not divide it drifts (see "Tradeoffs" under the whole-document scale).
- Simplify's own gaps carry over (`SIMPLIFY.md`): lost edge names/force
  handles on a rewritten side, the result being a fit rather than the authored curve.

## Tests and tools

`tests/unit/fit_canvas_test.gd` (planner), `snap_repair_test.gd`, `fill_triangulator_test.gd`,
`fit_canvas_panel_test.gd`, the Fit block in
`editor_shell_test.gd`, `canvas_view_test.gd` (exclusive ghost), `toolbar_test.gd`, the pivot/extras/
weld tests in `topology_ops_test.gd`, `plan_tol`/`eligible_anchor_total` in `shape_simplify_test.gd`.
`tools/bench_fit.gd` plans every grid asset in the real store at its mildest step (`-- --whole-cells`
also exercises the snap) — the cheapest way to see, on real art, what a fit refuses, drops, nudges,
leaves self-crossing or freezes.

## Standing decision (moved from CLAUDE.md, 2026-09-26)

The full text CLAUDE.md carried before it was condensed; CLAUDE.md now keeps a one-to-three-line
invariant pointing here.

**Fit Canvas resizes the whole asset onto a smaller power-of-two cell frame; the plan runs on a clone
and Apply restores its snapshot.** The grid toolbar's Fit button (the old Scale's slot — the
wheel-driven Scale, its popup, F1/F2, Ctrl+Wheel and per-selection scaling were REMOVED outright) opens
an op page of the bottom dock: a target slider over `FitCanvas.ladder` (powers of two from 8 up to, but
excluding, the asset's longest side), a Detail slider, a Whole cells checkbox. The unit is the export
frame in cells because `sdf_bake_dims` (`longest*8`, capped at 256 texels) makes it decide both the
texture size and the texels per cell — an asset over 32 cells pays for detail the bake cannot
reconstruct, and fitting it down loses no baked resolution. Five rules are easy to break. (1)
**`FitCanvas.plan` is pure and runs on a scratch `AssetDocument`** (snapshot round trip, reference PNG
stripped), so the frame, vertex counts and ghost are MEASURED — `ExportBounds` rounds outward and adds
slack + outline reach, which no formula predicts — and **`apply` restores that very snapshot** (name
pinned, live `ReferenceImage` re-attached, a fingerprint `stamp` refuses a stale plan), so preview ==
commit by construction; the shell filters selection through `_apply_ui_state` before `end_change`. Not
the document-clone RENDERING rejected for Subtract — the canvas only ever receives flat rings. (2)
**Pipeline order: strip Layer Outlines -> `ShapeSimplify.plan_tol` at `tolerance_for(target)` (target-frame
texels, so Detail means "texels of the finished sprite") -> bisect the largest factor whose MEASURED frame
fits -> `scale_whole_document` -> optional whole-cell snap -> resync -> snap repair (collapsing slivers)
-> stacked-corner merge -> snap repair (self-crossings) -> audit -> rebuild Layer Outlines.** A Layer Outline
is a 0.01-precision rim that cannot survive the 0.1 snap, so it is rebuilt from the layer recipe, never
scaled. (3) **`scale_whole_document` is now complete**: a `pivot`
(the origin for a `tile_period` doc), face/Line outline widths, Component `instance_offset` anchors,
and the reference rect all scale — the old Scale left every one behind (an unscaled per-shape Border rim made
the frame search crush maga_cc 86x chasing miter spikes that never shrank; the Border is retired, the lesson
stands). (4) **A 0.1-grid
weld is never a reason to refuse**: a global weld test refused a real 340-vertex creature at a 4.5%
shrink. What the snap breaks is first REPAIRED ON the 0.1 grid (`SnapRepair`, `features/snap_repair.gd`: a
vertex moved to another corner of its own exact position's 0.1 cell, else a crossing bow shrunk toward
straight, a seam twin (same position, other id) always moved with it, never a move that stops a protected neighbour drawing, undone whole when it fails; a Component
MASTER's vertices may move -- ids survive and the resync carries the fix into its instances) -- the same
factor unsnapped broke 0 of maga5.5_grid's 294 faces, snapped it broke 20, the repair keeps all 16 that are
over a target texel (2026-09-24). Only faces at least one target texel big are repaired: a sub-texel speck
is dropped, never inflated to the grid. What is left is dropped -- consecutive stacked corners of one face
merged (only when that face alone owns both), a shape under 3 distinct corners removed and COUNTED, a
self-crossing one counted -- and `can_scale_target` is keyed by source position with a 0.005
coincidence epsilon, so a Split's twin vertices and float noise are no weld. (5) **The ghost is exclusive**,
and fills through the canvas's own `FillTriangulator`: `CanvasGhosts.set_asset` makes
`_draw()` stop after the grid so nothing draws under or over it, with triangle lists computed once by the
planner. Simplify skips faces in a Component tree (their vertices are addressed by id from the instances'
maps). Full detail, real-asset numbers and known gaps in `.claude/docs/FIT_CANVAS.md`.

## Sticky detail (2026-10-18)

The last APPLIED detail ("amt") is remembered (`UI_FIT_DETAIL`) and seeds the slider on open; the target frame is asset-specific and is never stored.
