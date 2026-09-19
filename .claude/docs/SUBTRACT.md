# Subtract Shapes

The grid toolbar's third top-left persistent overlay (joining Filter and Stroke — see
`FILTER.md`/`STROKES.md`). Select 2+ shapes: the **front-most selected shape cuts every other
selected shape**, previewed live on the canvas before Apply. Every result region is refit back to
**curved edges**, and a slider drops regions too small to be worth minting a shape for.

Two buttons share that one panel. **"Subtract"** is the op above. **"Subtract Z"** instead trims
every selected shape by the selected shapes *in front of it*, so the art renders identically and
only hidden overdraw is removed — see "Subtract Z — trim by paint order" below. They share the
planner's output shape, the preview, Apply and undo; only the planner differs.

There was no general-purpose boolean op on the grid model before this — every prior Clipper use in
this codebase was internal and incidental (a stroke band, an SVG clip path, a same-colour SVG
weld). `SVG_ASSETS.md` even records "a true general-purpose boolean union … remains out of scope"
for the SVG kind. This is a grid-model-only, cut-only (not union) op.

**History**: shipped first as *Subtract Layers* (`LayerSubtract`, two `OptionButton` layer pickers,
flat results). Layer granularity turned out to be the wrong unit — it forced a throwaway layer just
to hold one cutter, and could not cut a single sibling out of a layer full of them — and flat
results lost every bow. Both were replaced outright; there is no layer-vs-layer mode any more.

## What it is, and what it deliberately is not

- **The cutter is never touched.** Only the other selected shapes are replaced.
- **Cut, not union.** One cutter, N targets, each cut independently.
- **Scope is the raw FACE selection**, not layers. Targets may span any number of layers; each
  result region stays on its own source layer and z-slot.
- **A curved target is refit, not flattened.** Clipper has no bezier boolean, so the op runs on
  sampled rings — but what gets minted is refit back to cubics (`RingRefit`). A fit that cannot be
  trusted falls back to the flat ring, and the panel says so.
- **A cutter fully enclosed in a target face becomes a real Hole** (`FaceData.hole_of`, see
  `HOLES.md`), not an even-odd fill trick.

## Picking: front-most cuts the rest

`ShapeSubtract.candidates(doc, face_ids) -> {"cutter": int, "targets": Array[int]}`.

**"Front-most" is TRUE paint order** — layer by layer (`doc.layers.order()`), then by z-slot within
a layer (`doc.faces.ids_in_layer`). That is `FaceBoundarySampler._visible_faces`' and `CanvasView`'s
own draw iteration, so the cutter is what the user actually sees on top. It is deliberately **not**
`FaceStore.ids()`, which is insertion order and ignores both layer order and `place_behind` — the
trap `hull_faces`' own frontmost-wins loop still sits in.

- The cutter may be a Border, a Hole or a Component instance: it is read-only, so nothing can
  desync. The one exception is a **cutting** Hole, which is skipped — a hole is a void, it has no
  area to cut with.
- A target must pass `_is_target`: a real loop, not a Border (`border_of != -1`), not a Hole
  (`hole_of != -1` — handled as its parent's own cut instead), not a Shape Component master or
  instance, and **not on a locked layer**. That is `hull_candidate_faces`' exact refusal set
  (`features/topology_ops.gd:2742`) plus the per-face lock check, for the same reason: each is either
  derived/seeded from another face or rewritten every tick, so replacing it directly would
  immediately desync.
- There is no Swap. The z-order decides the cutter, so "swap" is Bring to Front — an op the user
  already has.

### Two predicates, because one of them runs constantly

`eligible_count(doc, face_ids)` is the **cheap** gate (a loop-size check per id, no paint-order
scan) and is what `editor_shell._refresh_subtract_enabled` calls. `candidates()` is the precise
form and runs only when a plan is built. This matters: `EditTool._select_target` adds ids one at a
time in Shape mode, so a single click on a big shape emits `SelectionModel.changed` hundreds of
times — the same "no per-item whole-store sweep" rule CLAUDE.md states for the draw path.

## `features/shape_subtract.gd` — the plan/apply split

`ShapeSubtract.plan(doc, face_ids, min_area)` is **pure** — it never mutates `doc` and pushes no
history — and drives **both** the live preview and Apply, so what the canvas shows and what Apply
commits can never drift apart. This is `FaceStroke.resolve`'s canvas-vs-bake guarantee, applied to a
preview-vs-commit pair; the plan/apply split itself is `SvgMerge.plan` + `SvgWeld.apply` ported to
the grid model.

`plan()` returns `{refusal, cutter, targets, min_area, faces, changed, flattened, refit, outers,
holes, discarded, vanished}`. Each `faces[i]` is:

```gdscript
{"fid": int,
 "outers": Array[SvgSubpath],               # mint-ready: refit, anchors already snapped
 "outer_rings": Array[PackedVector2Array],  # sampled FROM "outers" -- preview + area
 "holes": Array,                            # Array[SvgSubpath] per outer
 "hole_rings": Array,                       # sampled twins
 "curved": bool, "vanished": bool}
```

**The rings are always derived from the subpaths**, never gathered separately — the same
single-source rule the whole feature lives by, extended to "the ghost shows the curve that will
actually be minted."

**A face the cutter does not touch never enters `faces`** — that alone is the no-op guard, and it
is what keeps a curved target face the cutter misses from being pointlessly re-minted or stripped
of its Border. `changed` is simply `not faces.is_empty()`.

`ShapeSubtract.apply(doc, p)` re-resolves every `faces[i].fid` before minting anything; if any is
gone, the **whole plan is rejected and nothing is mutated** — `SvgWeld.apply`'s "reject the group
rather than partially mutate" rule. This is why Apply always re-runs `plan()` itself rather than
trusting a cached one (see "Apply" below).

## Legality: one function, one reason string

`ShapeSubtract.refusal(doc, face_ids) -> String` is the *only* legality check — called by `plan()`,
re-checked by `apply()` (via `plan.refusal`), and shown verbatim in the panel. Deliberately a reason
**string**, not a bool: a greyed-out button cannot say that the front-most pick happens to be a
hole, or that every other pick is locked — the deliberate deviation from `split_candidate_face`/
`hull_candidate_faces`.

Checked in order: not a grid doc → `"Subtract needs a grid asset"`; fewer than 2 eligible faces →
`"Select 2+ shapes -- the front one cuts the rest"`; every pick is a cutting hole → `"The front
shape can't cut (it's a hole)"`; no eligible target → `"Nothing left to cut -- the other shapes are
locked or can't be replaced"`; a degenerate cutter polygon → `"The front shape has nothing to cut
with"`.

## The cutter's own holes are keyholed out

`cutter_polygon` samples the cutter through `FaceBoundarySampler.face_polygon` (so a bowed cutter
cuts its true bulge) and, when the cutter has cutting holes of its own, returns
`SvgFlatten.bridged_polygon(outer, holes)` — a zero-width bridge, which Clipper treats as the hole
it is. A donut cutter therefore leaves the donut's middle standing instead of punching straight
through it, and this reuses the very helper the preview already draws with rather than a second
representation.

## Winding and hole classification

The one fact worth writing down, since a future reader can't re-derive it from the code alone:
`Geometry2D.is_polygon_clockwise(p)` and `TopologyOps.signed_area(p)` are the same shoelace scaled
by a constant negative factor, so `is_polygon_clockwise(p) == true` ⟺ `signed_area(p) < 0`. This
repo authors grid loops CW-positive (`signed_area > 0`), so a repo loop reads as
`is_polygon_clockwise() == false`, which `SvgFlatten.split_outers_and_holes` classifies as an
**outer**. Clipper2 (under `Geometry2D.clip_polygons`) re-orients its own output — outers positive,
holes negative — rather than preserving input orientation. So a difference that returns anything
returns at least one positive-area ring, which reads as an outer, and
`split_outers_and_holes`'s all-clockwise escape branch (which exists for `offset_polygon`, which
*does* preserve input orientation — the reason `FaceStroke.resolve` needs that branch and this does
not) never actually fires here.

Classification still goes through `SvgFlatten.split_outers_and_holes` — never a fourth copy of ring
classification, the rule `STROKES.md` states for `FaceStroke.resolve` — plus one local repair pass
(`ShapeSubtract._repair_enclosed_outers`) for the case that function returns 2+ outers with every
hole list empty: it nests the smaller ring into the larger one that contains it. Cheap (O(outers²)
point-in-polygon on a list that's almost always 1–3 long) and the difference between "a fully
enclosed cutter becomes a real hole" and "it silently becomes a second face stacked on top."

Every ring is normalized to CW-positive at mint time — **outers and holes alike**. A hole face's
stored loop is CW-positive like every other grid face; `SvgFlatten.bridged_polygon` and
`StrokeBoundarySampler` derive *relative* winding themselves, so storing a hole inverted would give
every reader of that loop the wrong answer for no gain.

### Turning an enclosed cutter into a real Hole

Per outer region, once its own outer face exists: mint the hole through the same
`RingRefit.mint_loop` the outer used (fresh vertices — never `vertex_at_or_create`, since a hole's
corner can land on a cell some other shape occupies), then `doc.faces.add(hole_loop, layer,
Color(parent_fill.r, parent_fill.g, parent_fill.b, 0.0))` — **alpha forced to 0 is load-bearing**,
it's what makes `TopologyOps.cutting_holes_by_parent` count it. Then `hole_of = new_outer_id`,
`name = "hole"`, and **no `place_behind`** — a Hole belongs on top, where `faces.add` already puts
it, the opposite of a Border. `add_hole`'s own sequence.

### Existing holes on the target

A target face's own **existing cutting holes** (`TopologyOps.cutting_holes_by_parent`, hoisted once
per `plan()` call — the batched-sweep rule) are folded into the cut set alongside the cutter, so a
donut stays a donut: the old hole face dies with the target in `delete_shape`, and its ring comes
back out of the difference to be re-minted fresh. A **recolored** (non-cutting, opaque) hole is left
alone by the boolean op itself — it's not a target candidate (`hole_of != -1`) and its polygon is
never folded into the cut set — but it still rides away with its parent when the parent is deleted,
the same unconditional cascade any Border/Hole deletion in this app already has (`delete_shape`
takes every `hole_of`-linked face regardless of its own paint).

## Curves: `features/ring_refit.gd`

`RingRefit` is the ONE shared "flat ring → curved grid loop" primitive, factored out of the two
places that each already did half of it:

- **`fit_ring(ring, tol, check_drift)`** — `SvgWeld._fit_ring`'s body (strip near-duplicates at
  `tol * DEDUPE_FRACTION`, build a closed `SvgSubpath`, `BezierFit.fit_subpath`) plus
  `SvgWeld._fit_and_check`'s area-drift verification. **`SvgWeld._fit_ring` now delegates to it**
  (with `check_drift = false`, since a weld measures in its target's local space and rejects the
  whole GROUP rather than one ring), so the repo has exactly one fitter entry point.
- **`snap_anchors(sp)`** — every anchor onto the 0.1 vertex grid, the rounding absorbed into the
  handles so the ABSOLUTE control points survive and only the endpoints move, by under half a
  decimal cell. `SvgToGrid._emit_loop`'s trick. Two anchors that snap onto the same point collapse.
- **`mint_loop(doc, sp, layer)`** — fresh vertices at the anchors, one edge per side, CUBIC
  `cp1`/`cp2` written directly (`SvgSubpath`'s handle frame IS `EdgeData`'s). `SvgToGrid._emit_loop`
  keeps its own copy: it rounds onto the INTEGER grid, labels SVG nodes and collects warnings, none
  of which a boolean result has.

**Straight stays straight**, from two directions. `BezierFit`'s fast path returns an all-corner
subpath byte-identical, so a rectangle cut out of a rectangle refits to itself; and
`mint_loop`'s `is_flat_segment` check stores a side whose controls lie on its own chord as STRAIGHT
rather than as a CUBIC that merely looks straight — the shape `BezierFit` leaves behind when it
compresses a collinear run. A test pins both.

### Every minted loop must be SIMPLE

Clipper's own output is simple; two later steps can break that, and a self-crossing loop is not
harmless — the canvas fills a face by ear clipping (`CanvasView._face_points`), which rejects it
outright, so the shape "loses its colour" while its outline still draws. Worse, it flickers back at
some zoom levels, because the curve sample count (`_quantized_unit`) decides whether a crossing
survives sampling. Real bug, 2026-09-19, on a trimmed hood: its main body (~60k cells²) and two
slivers. "Simple" is always judged by `RingRefit.is_simple_ring` — ear clipping itself, the
renderer's own criterion, never a separate geometric test that could disagree with it.

- **Snapping** (`_normalize_simple`): the 0.1 grid moves each point up to 0.05, so a neck narrower
  than one step collapses into crossing edges. The ring is normalized at the coarsest grid that keeps
  it simple — 0.1, then 0.01 (LayerBorder's resolution), then unsnapped. Every Subtract vertex is
  already off the INTEGER grid, so this changes nothing about EditTool's locking.
- **Refitting** (`_refit`): across a thin neck, a cubic within tolerance of the flat ring can still
  overshoot the neighbouring rim. Order: the default tolerance, then a tighter one
  (`TIGHT_FIT_FRACTION`), then `RingRefit.untangle` — straighten ONLY the segments that take part in
  a crossing, back onto the ring's own points, keeping every other curve (the hood body crossed at
  every tolerance; untangling kept 152 of its 166 edges curved instead of flattening all of it) —
  then the flat ring, counted in `flattened`.

The canvas keeps a fallback anyway, for loops minted before this or by other features:
`SvgFlatten.planarize` self-unions a ring that fails triangulation, then splits Clipper's
not-strictly-simple output at repeated vertices and keyholes any holes (`RegionBool.classify` +
`keyhole`), so every piece is fillable — see CLAUDE.md "Face polygons are tessellated and
triangulated once".

### Where the refit happens: in `plan()`, not `apply()`

The preview has to show the curve, so the fit is part of the plan. Order inside `_finish_regions`:
**normalize (snap → dedupe → drop-degenerate → CW) → threshold on the flat ring → `fit_ring` →
`snap_anchors` → `sample_ring` for the preview.** Thresholding *before* the fit keeps the slider's
meaning independent of whether a fit happened to succeed, with the drift gate bounding how far the
fit can move the area afterwards; snapping *before* thresholding is the pre-existing rule below.

Counters: `refit` counts faces that kept a bow, `flattened` counts faces that were curved on the way
in and came back straight (fit refused or drifted) — the only remaining way a curve is lost, and the
only thing the panel warns about.

## The area threshold

- **Units: cells², absolute**, `GridFilter._face_area`'s own units. Slider span
  0.1..1000 (`ShapeSubtract.MIN_AREA`/`MAX_AREA`, default `DEFAULT_AREA` 0.1), log-mapped by the
  panel (`ShapeSubtractPanel._slider_to_area`/`_area_to_slider`) since that span is four orders of
  magnitude — GridFilterPanel's own area-slider idiom, but over this FIXED absolute domain rather
  than the current selection's own range, matching "absolute" above. Needed because a
  foreground-perforated backdrop is a real Subtract Z outcome, not a bug (a fringe/tassel overlay
  cutting a solid arch into several disconnected leftover slivers, 2026-09-19): the slider has to
  reach a 50-cell sliver without also reaching the hundreds-of-cells² regions that are real content.
- **Applied per outer region, on its NET area** (its own area minus its own holes' area). Gross
  area would keep a large-but-hollow sliver, exactly the "quite small area" the slider exists to
  suppress.
- **Order matters: snap → dedupe → drop-degenerate → threshold.** Snapping can shrink a ring below
  the floor, so thresholding pre-snap would mint a shape whose real area is under the user's limit.
- **Hole rings are exempt from the slider** — they only get the hard `MIN_HOLE_AREA` (0.01 cells²)
  degeneracy floor. Dropping a small hole would *add* fill, the opposite of "ignore this region."
- **When every region of a face falls under threshold, the face is deleted outright** (`vanished`),
  as is a face the cutter fully covers. Leaving it untouched would mean "subtract everything except
  the crumbs" — visible leftovers exactly where the user asked for none. Never silent: `plan()`
  counts `vanished`/`discarded`, the panel shows both, and the post-Apply status line repeats them.

## The preview: an additive ghost, not a document clone

There is no grid twin of `CanvasView._svg_art_tree()` (the SVG kind's clone-and-redirect preview,
`SVG_ASSETS.md`) — building one would mean redirecting five stores (vertices/edges/faces/layers/
lines) plus `Picker` and duplicating four content-keyed caches (`_face_poly_cache`,
`_face_hole_cache`, `_stroke_poly_cache`, `_line_poly_cache`), each of whose signature is content-
derived with nothing identifying which document it came from. The rewind idiom
(`RecolorSession`/`GradientEditSession`/`StrokeEditSession`) doesn't fit either: rewinding a
*structural* change means full reconstruction (minted vertices/edges, cascaded Border/Hole
deletion), not a value restore, and a live `emit_live_change()` would run the resync trio and churn
the Layers panel on every slider notch.

Instead: `CanvasView.set_subtract_preview(rings, colors, hidden_fids)` draws one already-bridged
(`SvgFlatten.bridged_polygon`) ghost ring per planned region — built from the plan's `outer_rings`/
`hole_rings`, i.e. the sampled refit curve — and hard-**skips** every real target face by id via
`_subtract_hidden`, the exact app-only-per-face-id-set precedent `_face_filter_dim` established (no
document field, no undo entry, excluded from export, cleared on document switch). A skip, not a dim:
the ghost paints the replacement over the same pixels, so dimming the original would show both at
once. Drawn uncached (`_draw_subtract_preview`, `_draw()`'s art pass), the same tradeoff
`_draw_dup_scale_preview` already accepts: one debounced whole-operation ghost rebuilt from scratch
per tick, and these rings have no face ids yet, so caching by id is impossible.

Cleared on: `CanvasView.set_document` (face ids restart per document), `_close_subtract`,
`_cancel_live_sessions` (undo/redo replaces the document wholesale — every fid in the plan is
stale; the *panel* stays open, and `_after_model_change`'s own re-plan hook rebuilds a fresh ghost
against whatever document ends up restored), and `_apply_document_kind`.

## The panel — a third top-left overlay

`ui/shape_subtract_panel.gd`, `ShapeSubtractPanel`, joins `GridFilterPanel` and `StrokePanel` as a
**mutually-exclusive trio** in the top-left corner. No other corner is free: bottom-left is the
tool-gated Dup Scale/Curve Kind/Gradient Snap trio plus the SVG Filter/Colors pair, top-right is
`ViewOptionsPanel`, bottom-right is `ChainSelectAnglePanel`. This panel is the same category as its
two neighbours on every axis that matters — grid-kind, toolbar-toggled, persistent, user-**held**
rather than tool-gated — so `STROKES.md`'s original two-way argument generalizes to three with no
new mechanism: each open path closes the other two. A second, independent reason to prefer
exclusion here: a Subtract ghost drawn under Filter's Isolate dim would be actively unreadable.

It holds **no pickers** — the selection is the scope, so the panel only *reports* what that
selection resolved to (`set_picks(cutter_name, target_count)`, fed by the shell, which owns the
document) plus a dim hint spelling out the front-cuts-the-rest rule. Signals: `min_area_changed`
(debounced, `GridFilterPanel._schedule_update`'s exact generation-guarded idiom including the
synchronous fallback for a tree-less caller), `apply_requested`, `cancel_requested`,
`close_requested`. The report readout shows shape→region counts, hole/kept-curve/dropped/removed
clauses, a curve-loss warning (hidden AND cleared when zero — a stale string on an invisible label
still reads back out of `report_text()`), and the refusal line verbatim; Apply stays disabled until
`plan.changed` is true.

## Shell wiring

`_open_subtract()` closes Filter and Stroke, shows the panel and re-plans. **No
`_tools.set_edit_mode(...)` call** (the deliberate deviation from `_open_grid_filter`): the button's
own gate already requires Face or Shape mode, and forcing one over the other would fight the user —
Face mode is how a single face of a multi-face shape gets cut, Shape mode how a whole shape does.

Every control funnels into one recompute path, `_refresh_subtract_preview()`: re-run `plan()` over
`_selection.of_kind(FACE)`, push the picks + report into the panel, arm or clear the ghost.
`_after_model_change` re-plans while the panel is open (a geometry edit or an undo may have
invalidated every fid in it) — the same hook, for the same reason, `_refresh_grid_filter_stats` uses.

**Enablement follows Hull**, not the old layer count: `_refresh_subtract_enabled` checks
`_subtract_mode_active()` (Edit tool, Face or Shape mode) and `eligible_count(...) >= 2`, called
from `_on_selection_changed`, the mode-change site, `_refresh_for_document` and
`_after_model_change`.

**Selection-driven re-planning is deferred.** `_queue_subtract_replan` sets a flag and
`call_deferred`s, so the hundreds of `SelectionModel.changed` emissions one Shape-mode click
produces collapse into ONE plan per frame. Without it, a click on a 200-face shape would run 200
Clipper plans.

**ESC cancels, as the first arm of `_on_escape`'s cascade** — before the `_scale_armed` check —
because `_tools.cancel_active()` cannot see an armed Subtract preview: Subtract is not a tool.
Cancel closes the panel and disarms; it pushes nothing, since nothing was ever mutated.

**No new `ShortcutActions` id, no new `ToolBar.Btn` value.** The dispatch-coverage test only
requires every `ShortcutActions.order()` id to have a `_build_dispatch` entry; adding one for an op
driven by a selection, a slider and an Apply button would be five-plus touch points for no real gain
— `TOOL_DUP_SCALE`/`VIEW_GRADIENT_ANGLE_SNAP` already ship deliberately unbound for the milder
version of this reason. The toolbar button is built outside `_add()` (so it never joins the
exclusive tool `ButtonGroup`, matching Filter/Stroke), `ToolButton.Glyph.SUBTRACT` appended to the
end of the enum.

## Apply

`_on_subtract_apply_requested()` re-runs `plan()` itself rather than trusting the shell's cached
`_subtract_plan` — a slider drag can beat the panel's 0.1s debounce — and the precondition check
(`plan.changed`) runs **before** `_ctx.begin_change()`, which snapshots unconditionally, so a no-op
Apply leaves no dead undo step (CLAUDE.md "Every persisted document mutation is an undo step"). Both
rules are `_on_svg_weld_confirmed`'s own discipline. The panel closes and the preview disarms
**before** the mutation: `end_change()` fires `_after_model_change` synchronously, and its own
re-plan hook would otherwise rebuild a ghost over the geometry that was just committed.

The whole op — every touched face's replacement, every minted hole, every deleted original — sits
between one `begin_change()`/`end_change()` pair, so it is exactly one undo step regardless of how
many faces are touched (the `_on_hull_requested` precedent). The source donates fill/gradient
(cloned)/stroke/pattern/`tint_target`/hidden/layer/z-slot but NOT name/side tags/`use_parent_name`
(the parent-name-pattern collision), and every original is deleted via `delete_shape` LAST so its own
Border and Holes ride along. The resulting outer faces are selected afterward via
`TopologyOps.shape_component` unioned per new face, then `_select_pasted` — the "select the result"
pattern `_on_hull_requested`/`_on_split_requested` use. Hole faces are deliberately not selected:
fresh vertices mean `shape_component` can't flood into them, the same reason `_on_hull_requested`
doesn't select a Border either.

## Subtract Z — trim by paint order

The toolbar's second Subtract button, sharing this panel, this preview and this `apply()`. Where
plain Subtract asks "cut everything with the front shape", Z asks **"cut every shape with whatever
is already painted over it"** — Illustrator's Pathfinder *Trim*. The art renders **identically**
afterwards; what goes away is the overdraw hidden underneath it. That is the whole contract, and it
is what every rule below follows from.

It exists because an SVG-converted asset (`SVG_ASSETS.md`) is typically a stack of overlapping
paths: a backing silhouette, then a lighter shape over most of it, then highlights over that. Every
hidden square of that stack is baked into the atlas and exported for nothing.

`ShapeSubtract.plan_z(doc, face_ids, min_area)` returns the **same dictionary** `plan` does (with
`cutter = -1` — there is no single one), which is what lets the ghost, the panel report, Apply,
undo and the selection-of-the-result all be shared verbatim rather than forked.

### The rule

Walk the selection **front to back** (the same `doc.layers.order()` → `doc.faces.ids_in_layer`
sweep `candidates` uses, via `candidates_z`), accumulating the cutter regions seen so far. Each
target loses the union of everything already accumulated, i.e. every selected shape in front of it.
The front-most pick is cut by nothing and so never enters `faces` at all — `plan`'s own "an
untouched face is absent from the plan" no-op guard, reached from the other end.

- **Only a shape that really hides what is behind it may cut** (`_z_cutter`): not a cutting hole,
  `TopologyOps.face_visible`, `doc.layers.get_opacity(layer) >= 1` (CanvasView's own read), and an
  opaque paint — `fill.a >= 1`, or every gradient stop opaque when the face carries a gradient.
  This is the **deliberate difference from plain Subtract**, where any shape may cut: trimming to a
  see-through or hidden shape would remove art the user can see, which is exactly the thing this op
  promises not to do.
- **Targets use the unchanged `_is_target`** — Border/Hole/Component/locked shapes are refused as
  targets but may still *cut*, since a cutter is read-only.
- **A front shape's own cutting holes are keyholed out** (`cutter_region` → `RegionBool.make(outer,
  holes)`), so whatever shows through a donut in front survives on the shape behind it.
- A target's own existing cutting holes are folded into its cut set, `plan`'s rule unchanged.

### Why `RegionBool.difference`, not `FaceStroke.difference`

Overlapping front cutters make intermediate results with holes routine rather than exotic, and
`FaceStroke.difference` iterates ring by ring — it treats a hole ring as a standalone polygon the
moment one appears (see `features/region_bool.gd`'s class doc). `RegionBool` re-classifies and
re-keyholes between cuts, so an accumulating chain of cuts stays correct. Its output regions map
straight onto `_finish_regions`' `{"outers", "holes"}` input, so thresholding, the `RingRefit` refit
and every counter are shared with plain Subtract through `_add_entry`.

### Cost

Each picked face is sampled **once**; each target is bbox-tested against each accumulated front
region before any Clipper call. A selection whose shapes do not overlap therefore costs N² rect
tests and nothing else. The no-op guard is a net-area comparison (`_same_area`), not a ring compare:
Clipper re-orients and renumbers its output even when it removes nothing.

### Refusals

`refusal_z` mirrors `refusal`: not a grid asset; fewer than 2 eligible faces → "Select 2+ shapes --
each one cuts the ones behind it"; no eligible target; and one of its own — "Nothing can cut -- the
shapes in front are hidden or see-through", for a selection where *every* pick fails `_z_cutter`. A
legal selection whose shapes simply do not overlap is **not** a refusal: it reports "Nothing to
subtract" and leaves Apply disabled, like any other no-op plan.

### UI

One extra `ToolButton` sharing a half-width row with Subtract (the SVG group's `cleanup_row` idiom),
reusing `Glyph.SUBTRACT`. `ToolBar.set_subtract_enabled` drives both — same gate — and
`set_subtract_pressed(on, z)` presses the one that matches the open mode and unpresses the other,
so one panel can never read as two open ones. `editor_shell._subtract_z` is the whole of the mode
state; `_subtract_plan_for()` is the ONE place the two planners are chosen between, used by both the
preview and Apply so they can never diverge. Pressing the other button while the panel is open is a
**mode switch**, not a close (`_open_subtract(z)` re-points the panel and re-plans). After Apply, Z
also keeps the untouched front picks selected alongside the new regions — they are as much part of
the result as the shapes that were replaced. No new `ShortcutActions` id, for the reason below.

### Z-specific gaps

- **A trimmed shape's own Stroke now also strokes the new cut edge.** `stroke_*` copies onto every
  region (`apply`, unchanged), and a cut edge is boundary like any other — so a stroked shape trimmed
  under another one gains a visible stroke along the seam. Strokes and Z mode do not mix yet; the
  fix would be a per-edge stroke suppression the model has no field for.
- **Translucency is detected, not simulated.** `_z_cutter` refuses a see-through cutter outright
  rather than reasoning about what shows through it, and a pattern-filled (`pattern_recipe`) face
  counts as opaque — a hand-painted pattern with transparent texels would trim what shows through it.
- **Borders are lost on a trimmed shape**, exactly as in plain Subtract (`delete_shape` takes them).

## Known gaps

- **A target face's Border is lost, not re-derived.** `delete_shape` takes the Border with the face
  it was attached to; there is no "re-derive one Border for N successor regions" answer, matching
  `resync_borders`'s existing freeze on a loop-size change (`BORDER_SHAPES.md`). The user re-adds it.
- **A refit is not the original curve.** Anchors land where the fitter puts them, on the 0.1 grid —
  the bow is visually preserved within tolerance, not the exact `cp1`/`cp2` the user authored. A
  ring the fitter can't hold within `AREA_DRIFT_SLACK` comes back straight and is counted in
  `flattened`; only Ctrl+Z recovers the original.
- **A tiled pattern's UV origin may reseat per region** — `pattern_recipe`/`tint_target` copy
  verbatim onto every region, but a pattern's per-face UV anchor was never designed for "one face
  became three." Gradients don't have this problem: their axis points are world-space, so N regions
  share one continuous ramp.
- **`Picker` is unaware of the preview** — a click passes through the ghost to the suppressed real
  face underneath. It can change the selection, and therefore the plan, on the next deferred tick;
  harmless, since nothing is committed until Apply.
- **`grid → .svg` export still has no hole support** (`documents/svg_exporter.gd` writes one
  `<polygon>` per face) — a pre-existing `HOLES.md` gap this feature makes easier to hit, since it
  mints holes from an ordinary editing action rather than only from "Add Hole."
