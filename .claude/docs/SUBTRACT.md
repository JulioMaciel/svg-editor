# Subtract Shapes

The grid toolbar's top-left persistent overlay (joining Filter — see
`FILTER.md`; Stroke left the corner for the Paint column's Outline section, `STROKES.md`). Select the shapes to cut, press Pick and click the **cutter**: the picked
shape cuts every selected shape (`TARGET_PICK.md`), previewed live on the canvas before Apply. The cut is **flush and exact**: a
trimmed shape ends precisely on the cutter's own curve and keeps every edge the cut never touched —
the two share no area and nothing shows between them (see "Flush, exact seams" below). A slider
drops regions too small to be worth minting a shape for.

Two buttons share that one panel. **"Subtract"** is the op above. **"Subtract Z"** instead trims
every selected shape by the selected shapes *in front of it*, so the art renders identically and
only hidden overdraw is removed — see "Subtract Z — trim by paint order" below. They share the
planner's output shape, the exact rebuild, the preview, Apply and undo; only the job list differs.

There was no general-purpose boolean op on the grid model before this — every prior Clipper use in
this codebase was internal and incidental (a stroke band, an SVG clip path, a same-colour SVG
weld). `SVG_ASSETS.md` even records "a true general-purpose boolean union … remains out of scope"
for the SVG kind. This is a grid-model-only, cut-only (not union) op.

**History**: shipped first as *Subtract Layers* (`LayerSubtract`, two `OptionButton` layer pickers,
flat results). Layer granularity turned out to be the wrong unit — it forced a throwaway layer just
to hold one cutter, and could not cut a single sibling out of a layer full of them — and flat
results lost every bow. Both were replaced outright; there is no layer-vs-layer mode any more.

## What it is, and what it deliberately is not

- **The cutter keeps its shape.** Only the other selected shapes are replaced. The cutter gains a
  vertex wherever a trimmed shape's new seam ends on it — an exact split of its own curve, so its
  outline is the same one (see "Flush, exact seams").
- **Cut, not union.** One cutter, N targets, each cut independently.
- **Scope is the raw FACE selection**, not layers. Targets may span any number of layers; each
  result region stays on its own source layer and z-slot.
- **Curves are kept, not refit.** Clipper has no bezier boolean, so the op runs on sampled rings —
  but every result ring is rebuilt from the source shapes' own sides (`BoundaryStitch`). Only when
  that exact rebuild fails does plain Subtract fall back to a refit (`RingRefit`), and the panel
  says so when a curve was lost there.
- **A cutter fully enclosed in a target splits it into hole-free pieces of ONE compound shape** —
  the grid model has no holes (`COMPOUND_SHAPES.md` "Holes become pieces"; grid Holes were removed at
  FORMAT_VERSION 55). See "Enclosed cuts become compound pieces" below.

## Picking: the picked cutter cuts the selection

`ShapeSubtract.candidates(doc, cutter, face_ids) -> {"cutter": int, "cutters": Array[int], "targets":
Array[int]}`.

**The cutter is picked on the canvas** (user decision, 2026-10-03, `TARGET_PICK.md`; the panel's Cutter row
has a Pick button). This REVERSES the earlier rule that the front-most selected shape cut and that "there is
no Swap, the z-order decides the cutter, so swap is Bring to Front". That rule left the cutter implicit (the
panel only showed it, read-only) and made a back shape unable to cut at all. Now:

- The cutter need not be selected, and need not be in front. **A cutter behind a target cuts it all the
  same, and then the op is no longer render-invariant**: the hole in the target shows the cutter through it.
  Only Subtract Z keeps the "the art renders as before" promise.
- The cutter is a SHAPE: EVERY outline of its compound cuts (`cutters`: the picked outline first, then
  front-most first), selected or not, and none of them is ever a target. Until then only the SELECTED
  outlines of the front-most compound cut.
- The targets are every other selected face passing `_is_target`, in **TRUE paint order**: layer by layer
  (`doc.layers.order()`), then by z-slot within a layer (`doc.faces.ids_in_layer`). That is
  `FaceBoundarySampler._visible_faces`' and `CanvasView`'s own draw iteration. It is deliberately **not**
  `FaceStore.ids()`, which is insertion order and ignores both layer order and `place_behind`.
- The cutter may be a Border or a Component instance: it is read-only, so nothing can desync.
- A target must pass `_is_target`: a real loop, not a Border (`border_of != -1`), not a Shape
  Component master or instance, and **not on a locked layer**. That is `hull_candidate_faces`' exact refusal set
  (`features/topology_ops.gd`) plus the per-face lock check, for the same reason: each is either
  derived/seeded from another face or rewritten every tick, so replacing it directly would
  immediately desync.
- A shape on a locked or hidden layer cannot be PICKED as the cutter (`Picker.topmost_face` skips both), a
  small loss against the old rule, where a selected locked-layer shape could cut.

### Two predicates, because one of them runs constantly

`eligible_count(doc, face_ids)` is the **cheap** gate (a loop-size check per id, no paint-order
scan, now `>= 1` for plain Subtract since the cutter is picked in the panel) and is what
`editor_shell._refresh_subtract_enabled` calls. `candidates()` is the precise
form and runs only when a plan is built. This matters: `EditTool._select_target` adds ids one at a
time in Shape mode, so a single click on a big shape emits `SelectionModel.changed` hundreds of
times — the same "no per-item whole-store sweep" rule CLAUDE.md states for the draw path.

## `features/shape_subtract.gd` — the plan/apply split

`ShapeSubtract.plan(doc, cutter, face_ids, min_area)` is **pure** — it never mutates `doc` and pushes no
history — and drives **both** the live preview and Apply, so what the canvas shows and what Apply
commits can never drift apart. This is `FaceStroke.resolve`'s canvas-vs-bake guarantee, applied to a
preview-vs-commit pair (the split was first ported from the SVG kind's since-removed Weld).

`plan()` returns `{refusal, guide, cutter, targets, min_area, faces, changed, flattened, refit, outers,
parts, discarded, vanished, exact, kept_border, kept_stroke, kept_complex, splits}`. Each
`faces[i]` is:

```gdscript
{"fid": int,
 "outers": Array[SvgSubpath],               # mint-ready: the sources' own sides, exact, hole-free
 "outer_rings": Array[PackedVector2Array],  # sampled FROM "outers" -- preview + area
 "compound": PackedInt32Array,              # per outer: index of the outer it is a PART of, -1 = own shape
 "curved": bool, "vanished": bool, "exact": bool}
```

and each `splits[i]` is `{"fid", "va", "vb", "points", "curves"}` — one side of a face that SURVIVES
Apply (a cutter, a shape kept whole) and the exact pieces it is split into at the new junctions.

**The rings are always derived from the subpaths**, never gathered separately — the same
single-source rule the whole feature lives by, extended to "the ghost shows the curve that will
actually be minted."

**A face the cutter does not touch never enters `faces`** — that alone is the no-op guard, and it
is what keeps a curved target face the cutter misses from being pointlessly re-minted or stripped
of its Border. `changed` is simply `not faces.is_empty()`.

`ShapeSubtract.apply(doc, p)` re-resolves every `faces[i].fid` and every split side before touching
anything; if any is gone, the **whole plan is rejected and nothing is mutated** rather than
partially applied. This is why Apply always re-runs `plan()`
itself rather than trusting a cached one (see "Apply" below).

## Flush, exact seams (2026-09-25)

**The contract, both modes: a trimmed shape and the shape that cut it share NO area, and the art
renders as before.** Before this, Z cut with every front shape *shrunk* by a 2-texel underlap (so a
band of each trimmed shape stayed hidden under the one in front, and a front thinner than 4 texels
cut nothing), and plain Subtract refit and 0.1-snapped the whole result ring (moving edges the cut
never touched, and leaving the cut edge a sliver short of or past the cutter). Both are gone.

The shared planner is `ShapeSubtract._plan_exact(doc, jobs, ...)`, each job `{fid, cutters, cuts}`
— plain Subtract makes one job per target with the one cutter, Z one per target with every opaque
selected shape in front of it. Three passes:

1. **Sources.** Every face a result ring can run along — each target and each cutter — is sampled
   ONCE into a `BoundaryStitch.source` (the samples ARE
   `FaceBoundarySampler.face_polygon`'s, with each sample's side and t), and one
   `BoundaryStitch.Stitcher` indexes every source chord (a bucket grid, 64-bit codes — a 32-bit
   `source << 24` overflowed past 127 sources and failed 97 of maga5.5_grid's shapes).
2. **Cut and trace.** Each target is cut by the UNSHRUNK cut regions whose bbox touches it
   (`RegionBool.difference`), and every result ring is **traced**: each Clipper point is placed on
   the allowed sources (a sample, or a point on a chord), and each ring segment must FOLLOW one
   source — both ends on it, every sample it skips lying on the segment (Clipper drops collinear
   points). Maximal runs along one source are stretches; where one stretch hands over to the next
   is a **junction**, solved once as the true crossing of the two source CURVES (Newton on the two
   sides, seeded by Clipper's crossing; a crossing within `JOIN_EPS` of a vertex IS that vertex) and
   kept in the plan-wide registry, so every ring that passes the same crossing gets the same point.
3. **Build.** Only once every ring is traced is each trace built: every stretch becomes its source's
   own sub-curves (`Bezier.cubic_segment`), split at **every junction registered on that side** —
   whichever ring registered it. Then every source face that survives Apply lists its split sides
   in `splits` (`Stitcher.side_split`), the very same pieces.

`apply()` splits the surviving faces' sides FIRST (`TopologyOps.split_edge_exact` — new vertices
exactly at the junctions, pieces stored CUBIC or STRAIGHT, threaded into every face loop and Line
chain that walks the side), then mints the replacements (`EXACT_STRAIGHT_EPS`: only a genuinely
straight piece is stored straight), then deletes the originals. **Why split the survivors:** a seam
is watertight only when both of its sides are the SAME curve with the same ends, because both the
canvas (`_curve_steps`, flatness-driven per edge) and the bake (`face_polygon` per edge) sample
edge by edge. A trimmed shape's seam edge from junction to junction against the front's unsplit
side would sample differently — up to the 0.2 px flatness apart on the canvas, enough to drop
pixels along every curved seam. With both split at the same junctions, both sides are the same
numbers. **The bake needs one more thing**: its SDF is the min over shapes, which reads 0 along an
abutting seam and cracked a hairline there (the reason for the old underlap). `PolygonSdf.seam_masks`
now finds every segment two shapes share with their interiors on opposite sides and leaves it out of
each shape's inside distance — which only works because the seam IS the same segment on both sides
(`.claude/docs/PREVIEW_CRISP_EDGES.md` "Abutting seams").

What the trace has to tolerate, each found on real converted art (maga5.5_grid, maga_cc):
- **A source revisiting a point** — stacked corners (a zero-length side) or a pinched/spiked loop.
  Continuity across a run of samples on one point is allowed (`Stitcher._gap`), and a ring that
  leaves a source and picks it up again at the SAME point further along is a pinch hand-over
  (`_resolve_pinch`), a junction per position.
- **Zero-width spikes in Clipper's own output** — stripped before tracing (`_despiked`).
- **Two result regions sharing a keyhole-bridge edge** — Clipper sometimes splits a region along an
  input bridge instead of cancelling it; the edge lies on no source. The job's pieces are unioned
  (`RegionBool.union`) and traced once more.
- **A stretch whose two junctions resolve onto one point, or come out reversed by noise** — the
  trace records how far it actually walked (`walk`), and `build` walks nothing rather than a full
  lap.
- **A two-piece ring** (a lens between two curves) — one piece is split in half, preferably the
  target's own, since a face needs three corners.
- **A whole source ring** is minted as that loop verbatim,
  without the simple-ring test: it draws exactly as the face it came from already does.
- **A hand-over Clipper dropped as collinear** (2026-09-27) — one cutter's straight side running on
  in line into another's (maga56_grid's black line-art pieces F192/F196 at x = 35.7). Clipper
  merges the two into one result segment that follows neither. When `_follow` finds no source,
  `trace` puts the allowed sources' own samples lying on that segment back (`_samples_on`) and retries.
- **A micro-loop at a hand-over** (2026-09-27, `Stitcher.untangle`, called right after `trace`
  in `_trace_job`). Where a target's side and a cutter's run nearly tangent, the exact curves cross
  again within ~1e-3 cells of the junction Clipper saw, because the sampled chords did not cross there.
  The rebuilt ring then loops round the sliver and is not simple. `untangle` builds tentatively and,
  if the result is not simple, moves each hand-over to the LAST crossing of the two curves within
  `UNTANGLE_RADIUS`, provided the loop it cuts is at most `UNTANGLE_MAX_AREA` (1e-3 cells²). That
  crossing is solved and registered like any junction, BEFORE any ring is built, so every side still
  splits at the same junctions. On maga56_grid, this fix and the one above cut the shapes Z keeps
  whole from 7 to 4. The other 4 have self-crossing outlines from the conversion
  (`SVG_ASSETS.md` "Curves survive"); on a fresh conversion Z keeps 1. The tentative build costs
  ~6% of a whole-asset plan.

A junction registered by a ring that then fails stays registered: it lies ON the curves, so a split
there changes no geometry.

**Faces that are never split** (`_splittable`): a Border face, a face WITH a Border (`resync_borders`
tracks the parent index for index and freezes on a loop-size change), a Shape Component
master/instance, a face in a Component layer tree (`ComponentOps.in_component_tree`, now shared with
Fit Canvas), a locked layer. They still cut; their seams then match only to curve-sampling precision.
`_is_target` gained the Component-tree check too — re-minting a face whose vertices an instance map
addresses would desync the instance.

**No vertex is snapped anywhere on the exact path.** Junctions are curve intersections, and every
other anchor is a source vertex, so there is nothing to snap — the 0.1 grid applies only to the
refit fallback. (Such a junction is off-grid for good only until a hand move: dragging or nudging it
alone lands it on the grid — `MOVE_LANDING.md`.)

## Legality: one function, one reason string

`ShapeSubtract.refusal(doc, cutter, face_ids) -> String` is the *only* legality check — called by `plan()`,
re-checked by `apply()` (via `plan.refusal`), and shown verbatim in the panel. Deliberately a reason
**string**, not a bool: a greyed-out button cannot say that every other pick is locked — the
deliberate deviation from `split_candidate_face`/`hull_candidate_faces`.

Checked in order: not a grid doc → `"Subtract needs a grid asset"`; no cutter picked →
`GUIDE_PICK` `"Pick the shape that cuts"`; a degenerate cutter polygon → `"The cutter has nothing to cut
with"`; no shape selected besides the cutter's own outlines → `GUIDE_SELECT` `"Select the shapes to
cut"`; no eligible target → `"Nothing left to cut -- the other shapes are locked or can't be
replaced"`. The two `GUIDE_*` strings are only a missing step: `plan` sets `guide: true` for them and the
panel draws them dim instead of red.

## The cutter

`cutter_region` is the cutter as a `RegionBool` region — its outer ring, sampled through
`FaceBoundarySampler.face_polygon` (`cutter_polygon`) so a bowed cutter cuts its true bulge —
keyholed once (`RegionBool.with_key`). The cutter is a SHAPE: when the picked face belongs to a
compound, every other outline of that compound cuts with it, selected or not (`candidates`' `cutters`,
each keyholed once) and none of them is a target.

## Winding and hole classification

The one fact worth writing down, since a future reader can't re-derive it from the code alone:
`Geometry2D.is_polygon_clockwise(p)` and `TopologyOps.signed_area(p)` are the same shoelace scaled
by a constant negative factor, so `is_polygon_clockwise(p) == true` ⟺ `signed_area(p) < 0`. This
repo authors grid loops CW-positive (`signed_area > 0`). Clipper2 (under `Geometry2D.clip_polygons`)
re-orients its own output — outers positive, holes negative — and `RegionBool.classify` reads a
result ring's hole-ness straight off that orientation (see its own doc for why never a
nesting-depth probe), so a fully enclosed cutter comes back as a hole of the region around it.

Every minted ring is normalized to CW-positive (`ShapeSubtract._cw`).

### Enclosed cuts become compound pieces

The grid model has no holes (`COMPOUND_SHAPES.md` "Holes become pieces"). After the difference,
`_split_regions` walks each result region: a hole ring at most the mode's floor (`MIN_HOLE_AREA`,
`Z_MIN_HOLE_AREA`) is filled, any other splits its region through `RegionBool.split_holes`, every
piece tagged with the index of the region it came from (`group`, which `_compound_of` turns into the
entry's `compound`: the first surviving piece of a group — the largest — is the primary). Each cut
line is added to the Stitcher as `ExactSplit.cut_source` (a `BoundaryStitch.straight_source` of the
half-plane rectangle `RegionBool.cut_half`) — one of its sides the line, spanning past the region, fid -1 (`Stitcher.add` never registers it for `index_of`, and
`_splittable` skips it) — and allowed for the job. Both pieces either side of the cut trace onto that
ONE side, so they get the same junctions: the rebuild stays exact, and a junction on the cutter's
curve splits the cutter as usual. The `RegionBool.union` retry runs on the unsplit pieces, then
splits again. `apply` sets `part_of` from `compound` (when a root piece fails to mint, the first of
its parts that did becomes the primary). The slider thresholds piece by piece. The refit fallback
receives the same split rings and `groups`.

## The refit fallback (plain Subtract only): `features/ring_refit.gd`

When the exact rebuild cannot describe a plain-Subtract result (a ring following no source), that
target falls back to the pre-2026-09-25 path below: the flat Clipper ring normalized, thresholded,
refit to cubics and snapped. Z never falls back — it leaves the shape whole (`kept_complex`) rather
than trade visible art for overdraw.

`RingRefit` is the ONE shared "flat ring → curved grid loop" primitive:

- **`fit_ring(ring, tol)`** — strip near-duplicates at `tol * DEDUPE_FRACTION`, build a closed
  `SvgSubpath`, `BezierFit.fit_subpath`, then the area-drift verification (`within_drift`). The
  repo's one fitter entry point (Subtract, Layer Border, the SVG→grid hole split).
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
  0.001..1000 (`ShapeSubtract.MIN_AREA`/`MAX_AREA`; default `DEFAULT_AREA` 0.1, or the floor
  `Z_DEFAULT_AREA` in Z mode -- see "Nothing visible is dropped"), log-mapped by the
  panel (`ShapeSubtractPanel._slider_to_area`/`_area_to_slider`) since that span is four orders of
  magnitude — GridFilterPanel's own area-slider idiom, but over this FIXED absolute domain rather
  than the current selection's own range, matching "absolute" above. Needed because a
  foreground-perforated backdrop is a real Subtract Z outcome, not a bug (a fringe/tassel overlay
  cutting a solid arch into several disconnected leftover slivers, 2026-09-19): the slider has to
  reach a 50-cell sliver without also reaching the hundreds-of-cells² regions that are real content.
- **Applied per result piece, on its area** (a region split around a hole is thresholded piece
  by piece).
- **The exact path thresholds the flat Clipper ring's net area** before tracing it (nothing is
  snapped there); the refit fallback keeps its own order — **snap → dedupe → drop-degenerate →
  threshold** — since snapping can shrink a ring below the floor.
- **Result hole rings get only a hard degeneracy floor** before splitting
  (`MIN_HOLE_AREA` 0.01 cells², Z's `Z_MIN_HOLE_AREA` 1e-4): one at most that big is filled rather
  than split around.
- **A ring that will not rebuild exactly but covers no more than one baked texel²**
  (`texel_for(doc)`, the base bake's cell size — capped at `SPECK_MAX_AREA`, 0.01 cells², since on an
  unfitted asset a texel is several cells) is dropped as a speck and counted in `discarded`.
- **When every region of a face falls under threshold, the face is deleted outright** (`vanished`),
  as is a face the cutter fully covers. Leaving it untouched would mean "subtract everything except
  the crumbs" — visible leftovers exactly where the user asked for none. Never silent: `plan()`
  counts `vanished`/`discarded`, the panel shows both, and the post-Apply status line repeats them.

## The preview: an additive ghost, not a document clone

A clone-and-redirect preview (the art pass drawing a throwaway copy of the document, which the SVG
kind's since-removed Merge/Weld/Simplify used) was rejected here — building one would mean
redirecting five stores (vertices/edges/faces/layers/lines) plus `Picker` and duplicating four content-keyed caches (`_face_poly_cache`,
`_stroke_poly_cache`, `_line_poly_cache`, `_svg_poly_cache`), each of whose signature is content-
derived with nothing identifying which document it came from. The rewind idiom
(`RecolorSession`/`GradientEditSession`/`StrokeEditSession`) doesn't fit either: rewinding a
*structural* change means full reconstruction (minted vertices/edges, cascaded Border
deletion), not a value restore, and a live `emit_live_change()` would run the resync trio and churn
the Layers panel on every slider notch.

Instead: `CanvasView.set_shape_ghost(rings, colors, hidden_fids)` draws one
ghost ring per planned piece — built from the plan's `outer_rings`,
i.e. the sampled result curve — and hard-**skips** every real target face by id via
`_ghost_hidden`, the exact app-only-per-face-id-set precedent `_face_filter_dim` established (no
document field, no undo entry, excluded from export, cleared on document switch). A skip, not a dim:
the ghost paints the replacement over the same pixels, so dimming the original would show both at
once. Drawn uncached (`_draw_shape_ghost`, `_draw()`'s art pass), the same tradeoff
`_draw_dup_scale_preview` already accepts: one debounced whole-operation ghost rebuilt from scratch
per tick, and these rings have no face ids yet, so caching by id is impossible.

Cleared on: `CanvasView.set_document` (face ids restart per document), `_close_subtract`,
`_cancel_live_sessions` (undo/redo replaces the document wholesale — every fid in the plan is
stale; the *panel* stays open, and `_after_model_change`'s own re-plan hook rebuilds a fresh ghost
against whatever document ends up restored), and `_apply_document_kind`.

## The panel — a third top-left overlay

`ui/shape_subtract_panel.gd`, `ShapeSubtractPanel`, joins `GridFilterPanel` as a
**mutually-exclusive pair** (later joined by Simplify, Fit and the target-op panel) in the top-left corner. No other corner is free: bottom-left is the
tool-gated Dup Scale/Curve Kind/Gradient Snap trio plus the SVG Filter/Colors pair, top-right is
free (`ViewOptionsPanel` moved into the toolbar's bottom grid, 2026-10-03), bottom-right is
`ChainSelectAnglePanel`. This panel is the same category as its
two neighbours on every axis that matters — grid-kind, toolbar-toggled, persistent, user-**held**
rather than tool-gated — so `STROKES.md`'s original two-way argument generalizes to three with no
new mechanism: each open path closes the other two. A second, independent reason to prefer
exclusion here: a Subtract ghost drawn under Filter's Isolate dim would be actively unreadable.

It holds **one picker, the cutter** — a `TargetPickRow` (`TARGET_PICK.md`: caption, the cutter's name, a
Pick toggle; hidden in Z mode, which has no single cutter). The shapes to cut are still the canvas
selection, so the panel otherwise only *reports* what that selection resolved to (`set_picks(cutter_name,
target_count)`, fed by the shell, which owns the document) plus a dim hint ("Select the shapes to cut, then
pick the cutter"). It has no document reference at all. Signals: `pick_toggled` (the cutter row's Pick
button), `min_area_changed`
(debounced, `GridFilterPanel._schedule_update`'s exact generation-guarded idiom including the
synchronous fallback for a tree-less caller), `apply_requested`, `cancel_requested`,
`close_requested`. The report readout shows shape→region counts, hole/kept-curve/dropped/removed
clauses, a curve-loss warning (hidden AND cleared when zero — a stale string on an invisible label
still reads back out of `report_text()`), and the refusal line verbatim (dim for a `guide` refusal, red
otherwise); Apply stays disabled until `plan.changed` is true.

## Shell wiring

`_open_subtract()` closes the other top-left overlays, clears the pick (**the cutter starts EMPTY on every
open**, a mode switch included), shows the panel and re-plans. **No
`_tools.set_edit_mode(...)` call** (the deliberate deviation from `_open_grid_filter`): the button's
own gate already requires Face or Shape mode, and forcing one over the other would fight the user —
Face mode is how a single face of a multi-face shape gets cut, Shape mode how a whole shape does.

Every control funnels into one recompute path, `_refresh_subtract_preview()`: re-run `plan()` over the
picked cutter and `_selection.of_kind(FACE)`, push the picks + report into the panel, outline the cutter's
whole shape green (`CanvasView.set_target_faces`), arm or clear the ghost. The pick is the shared
`TargetPick` session; `_on_target_pick_changed` re-plans only when the cutter really changed, not when the
pick merely armed or disarmed. A cutter lost to undo or a delete is dropped synchronously
(`_target_pick.sync`) before the re-plan.
`_after_model_change` re-plans while the panel is open (a geometry edit or an undo may have
invalidated every fid in it) — the same hook, for the same reason, `_refresh_grid_filter_stats` uses.

**Enablement follows Hull**, not the old layer count: `_refresh_subtract_enabled` checks
`_subtract_mode_active()` (Edit tool, Face or Shape mode) and `eligible_count(...) >= 1` (one shape to
cut is enough: the cutter is picked in the panel), called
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
Apply leaves no dead undo step (CLAUDE.md "Every persisted document mutation is an undo step"). Grid
Simplify's Apply follows both rules too. The panel closes and the preview disarms
**before** the mutation: `end_change()` fires `_after_model_change` synchronously, and its own
re-plan hook would otherwise rebuild a ghost over the geometry that was just committed.

The whole op — every surviving face's junction splits, every touched face's replacement pieces,
every deleted original — sits between one `begin_change()`/`end_change()` pair, so it
is exactly one undo step regardless of how many faces are touched (the `_on_hull_requested`
precedent). Order inside `apply()`: splits, then mints, then deletes. The source donates fill/gradient
(cloned)/stroke/pattern/`tint_target`/hidden/layer/z-slot but NOT name/side tags/`use_parent_name`
(the parent-name-pattern collision), and every original is deleted via `delete_shape` LAST so its own
Border rides along. The resulting faces are selected afterward via
`TopologyOps.shape_component` unioned per new face, then `_select_pasted` — the "select the result"
pattern `_on_hull_requested`/`_on_split_requested` use (a compound's parts ride along with their
primary through `part_of`); a Border is not selected, the same as `_on_hull_requested`.

## Subtract Z — trim by paint order

The toolbar's second Subtract button, sharing this panel, this preview and this `apply()`. Where
plain Subtract asks "cut everything with the picked shape", Z asks **"cut every shape with whatever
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

- **Only a shape that really hides what is behind it may cut** (`_z_cutter`):
  `TopologyOps.face_visible`, `doc.layers.get_opacity(layer) >= 1` (CanvasView's own read), and an
  opaque paint — `fill.a >= 1`, or every gradient stop opaque when the face carries a gradient.
  This is the **deliberate difference from plain Subtract**, where any shape may cut: trimming to a
  see-through or hidden shape would remove art the user can see, which is exactly the thing this op
  promises not to do.
- **Targets use `_is_target`, minus two more**: a shape with a per-shape **Border** or a **Stroke**
  cuts but is never trimmed (`kept_border`/`kept_stroke`). Replacing a shape re-mints it and
  `delete_shape` takes its Border along — human lost the black outline round its ears and braid —
  and a Stroke would stroke the new cut edge, a seam the art never had.
- **A front shape a target fully encloses splits the target into compound pieces** (see "Enclosed
  cuts become compound pieces"), so a trimmed shape never shares area with it.

### The render must not change

The first version (2026-09-19) did not keep the contract: on maga5.5_grid a whole-asset trim changed
~2700 pixels by more than 15% at 16 px per cell, because it refit and 0.1-snapped every result ring
(moving edges the cut never touched) and approximated the cut. The 2026-09-24 repair kept untouched
edges exact but cut with every front shape SHRUNK by a 2-texel underlap, keeping a band of each
trimmed shape under the one in front — so the shapes still shared area, and a front thinner than 4
texels cut nothing. The user rejected that (2026-09-25): the shapes must not share area either. Now:

- **The cut is flush and exact** — see "Flush, exact seams" above. Kept edges are the target's own
  sides, the seam is the front's own curve, both split at the same junctions.
- **Nothing visible is dropped.** Every region Z keeps is visible by construction, so the area
  slider starts at its floor in Z mode (`Z_DEFAULT_AREA` = `MIN_AREA`, 0.001 cells²; the panel's
  `set_mode` moves the slider on a mode switch). Result holes keep a degeneracy floor only
  (`Z_MIN_HOLE_AREA`). A ring the stitch cannot rebuild is dropped if it covers at most one baked
  texel, and otherwise the whole shape is **left untrimmed** (`kept_complex`) — never refit.

Measured with `tools/bench_subtract_z.gd -- --audit <asset...>` (Apply on a scratch copy; the
area the opaque shapes still share, summed pairwise; the pixels `AssetPreviewRenderer` changed by
more than 15%, every bake and image capped at 128 px a side per CLAUDE.md "Headless render"; stored
Borders resynced first on both sides). Every small asset (grass, rock, rock_large, tree, terrain,
terrain_dirt, dirt_a, grass_a/b) goes to 0 cells² shared with 0 px changed; human 0 px (its shared
area is its Borders, which stay). maga5.5_grid: 53.4 -> 1.6 cells² shared (2 shapes kept whole), 4
px of 73x128 changed; maga_cc 687 -> 203 (its locked, Component and bordered shapes are no targets),
15 px; maga4_copy_grid 0 px (most of its overlap is Component-tree and compound shapes). The changed
pixels are edges, not art: a surviving shape split at junctions is sampled into a slightly different
polyline by the bake (within its own flatness, ~0.07 cells at that cap) — the same curve, a different
antialiased pixel; every surviving face's own area is unchanged. The seam masks alone cut maga5.5's
changed pixels from 12 to 4 and maga_cc's from 23 to 15. Once compound members became targets (2026-09-25)
more shapes trim and more seams exist: maga5.5_grid 11 trimmed, 0 cells² shared, 8 px of 128x128;
maga_cc 36 trimmed, 234 cells², 12 px -- again edge pixels only (the seam mask drops a front shape's
inside falloff at a shared segment, moving its antialiased edge a fraction of a pixel).
maga56_grid (2026-09-27) audited at 1044 px of 72x128, but its geometry was identical (91 of 110k
exact point samples differed, all on boundaries). The export FRAME had flipped from 87 to 86 cells
on float32 noise (`ExportBounds.ROUND_EPS`, `INFINITE_CANVAS.md`), so the two renders were scaled
differently. With the frame fixed it is 11 px, edge pixels like the rest. **A big audit number is
first a frame check**: compare `ExportBounds.compute` before and after.

### Why `RegionBool.difference`, not `FaceStroke.difference`

Overlapping front cutters make intermediate results with holes routine rather than exotic, and
`FaceStroke.difference` iterates ring by ring — it treats a hole ring as a standalone polygon the
moment one appears (see `features/region_bool.gd`'s class doc). `RegionBool` re-classifies and
re-keyholes between cuts, so an accumulating chain of cuts stays correct. Its output regions go
straight into the trace (`_trace_job`), whose counters (`_commit_stitched`) match `_add_entry`'s.

### Cost

Each picked face is sampled **once**; each target is bbox-tested against each accumulated front
region before any Clipper call. A selection whose shapes do not overlap therefore costs N² rect
tests and nothing else. The no-op guard is a net-area comparison (`_same_area`), not a ring compare:
Clipper re-orients and renumbers its output even when it removes nothing. **Each front region is
keyholed ONCE** (`RegionBool.with_key`, which `difference` reuses): re-bridging maga5.5_grid's
77-hole outline for every one of the ~170 shapes behind it was 27 s of a 27.4 s plan; it now plans in
~0.75 s (the exact rebuild — tracing every ring onto the sources, solving junctions — brings it to
~1.8 s, 2026-09-25). With grid holes gone that outline is compound pieces, and Z over a WHOLE fresh
conversion plans in 1.24 s (maga5, 239 faces, 211 trimmed) and 1.45 s (maga3_copy, 204 faces) --
no slower than the one holed face was. `tools/bench_subtract_z.gd` plans every grid asset in the
store with everything selected.
A hang it once hid: `RingRefit.untangle` mapped anchors onto the ring by first occurrence, so on a
self-touching ring a straightening walk lapped the ring and each pass multiplied the anchor count —
the plan never returned. It now maps anchors as an in-order subsequence (`_ring_indices`) and refuses
a fit that would lap (Layer Border and plain Subtract share the fix).

### Refusals

`refusal_z` mirrors `refusal`: not a grid asset; fewer than 2 eligible faces → "Select 2+ shapes --
each one cuts the ones behind it"; no eligible target; and one of its own — "Nothing can cut -- the
shapes in front are hidden or see-through", for a selection where *every* pick fails `_z_cutter`. A
legal selection whose shapes simply do not overlap is **not** a refusal: it reports "Nothing to
subtract" and leaves Apply disabled, like any other no-op plan.

### UI

One extra `ToolButton` sharing a half-width row with Subtract (the SVG group's `overlay_row` idiom),
reusing `Glyph.SUBTRACT`. `ToolBar.set_subtract_enabled(enabled, z_enabled)` drives both (separate gates, see below), and
`set_subtract_pressed(on, z)` presses the one that matches the open mode and unpresses the other,
so one panel can never read as two open ones. `editor_shell._subtract_z` is the whole of the mode
state; `_subtract_plan_for()` is the ONE place the two planners are chosen between, used by both the
preview and Apply so they can never diverge. Pressing the other button while the panel is open is a
**mode switch**, not a close (`_open_subtract(z)` re-points the panel and re-plans). After Apply, Z
also keeps the untouched front picks selected alongside the new regions — they are as much part of
the result as the shapes that were replaced. No new `ShortcutActions` id, for the reason below.

**With NOTHING selected, Z covers the whole asset** (2026-09-27, Simplify's own fallback —
`editor_shell._whole_asset_fallback`, shared with it): no vertex, edge, face or line selected (and in
Layer mode no layer row picked) → `_subtract_scope(true)` is every face of the document, in ANY edit
mode, so Z's button is live with no pick at all while plain Subtract (which needs a shape selected to cut,
and a cutter picked in the panel) stays grey — that is why the two now have separate gates. The panel's count reads "N shape(s), whole
asset"; Apply leaves the selection empty (no survivors re-selected) so a re-run covers the asset
again. Any selection, even a lone vertex, keeps the scope to the face picks.

### Preview

Z draws each trimmed shape **opaque at its own paint-order slot** (`set_shape_ghost_in_place`,
Simplify's channel; `editor_shell._arm_subtract_z_preview`), meshed through `FillTriangulator` — the
canvas's own fill chain — with the edges the trim creates traced on top. The translucent overlay
plain Subtract uses is drawn above everything, the shapes behind showing through, which for Z showed
a picture the result would never have. A gradient face previews at its mid-stop colour.

**The outline is the new edges only** (2026-09-27): each plan entry's `cut_runs`, open polylines
drawn with `outlines_open`. It used to trace every result piece's whole ring. On maga56_grid, a
converted raster trace with 96 holes split into pieces, that drew three things that are not cuts:

- the hole-split seams between pieces of one shape (straight lines across the face and hood);
- the whole outline of a barely-nicked shape, such as the black line art, where the eyes overlap it;
- no line at all on an untouched neighbouring piece, so its outline looked "ignored".

The user read all of it as a conversion bug. `_cut_runs` keeps a side only when a CUTTER donated
it (`Stitcher.build_tagged` names each side's source). It skips the target's own sides, a
split's cut line (a fid -1 source) and a cutter piece identical to one of the target's own pieces
(`_own_piece`, the same curve either way round). That last case happens because the trace may follow
a shared seam on the sibling's side: the sibling is an earlier job's source and wins the tie.
Gap: a seam shared with a shape whose side is the same curve but with different anchors (not a twin)
is still drawn.

### Z-specific gaps

- **A Border, a Stroke or an unrebuildable ring keeps a shape whole** (`kept_*`, named in the panel
  as "N kept as is") — its overdraw stays, so it still shares area with what is in front of it.
- **A seam against a face that cannot be split** (`_splittable`: a Border, a bordered shape, a
  Component) matches only to curve-sampling precision, on the canvas and in the bake (no seam mask).
- **A split surface samples a little differently.** Splitting keeps the curve, but the bake (and the
  canvas) sample each piece on its own, so an antialiased edge pixel can move — a few pixels on a
  whole-asset trim of a converted asset, never a colour region.
- **A ring that will not rebuild and covers at most one baked texel² (never more than
  `SPECK_MAX_AREA`, 0.01 cells²) is dropped** — on an unfitted asset a texel is several cells, so
  the cap keeps a visible piece from vanishing.
- **Translucency is detected, not simulated.** `_z_cutter` refuses a see-through cutter outright
  rather than reasoning about what shows through it, and a pattern-filled (`pattern_recipe`) face
  counts as opaque — a hand-painted pattern with transparent texels would trim what shows through it.
- **Silhouette corners can shift a pixel of antialiasing**: where a front and a back outline meet on
  the silhouette, the union SDF's interior values change even though the covered area does not.

## Known gaps

- **A target face's Border is lost, not re-derived** (plain Subtract -- Z leaves a bordered shape
  whole). `delete_shape` takes the Border with the face
  it was attached to; there is no "re-derive one Border for N successor regions" answer, matching
  `resync_borders`'s existing freeze on a loop-size change (`BORDER_SHAPES.md`). The user re-adds it.
- **The refit fallback is not the original curve** (plain Subtract, only for a result the exact
  rebuild cannot describe). Anchors land where the fitter puts them, on the 0.1 grid — the bow is
  visually preserved within tolerance, not the exact `cp1`/`cp2` the user authored — and that
  target's seam is not flush with its cutter. A ring the fitter can't hold within
  `AREA_DRIFT_SLACK` comes back straight and is counted in `flattened`.
- **Cutters gain vertices.** Every junction a seam ends on becomes a vertex on the face that cut
  (an exact split, so its outline does not change) — visible in Vertex mode, and a later edit of
  that shape moves more handles than before.
- **A tiled pattern's UV origin may reseat per region** — `pattern_recipe`/`tint_target` copy
  verbatim onto every region, but a pattern's per-face UV anchor was never designed for "one face
  became three." Gradients don't have this problem: their axis points are world-space, so N regions
  share one continuous ramp.
- **`Picker` is unaware of the preview** — a click passes through the ghost to the suppressed real
  face underneath. It can change the selection, and therefore the plan, on the next deferred tick;
  harmless, since nothing is committed until Apply.
- **A compound member is cut one outline at a time** (2026-09-25; it used to be refused outright):
  its pieces join its own compound, and `TopologyOps.delete_outlines` keeps the compound standing when
  its primary is replaced (`COMPOUND_SHAPES.md` "Subtract and Hull work per outline"). A seam it shares
  with a sibling -- or any other face sharing a side by position (a Split's twin) -- is split at the
  same junctions (`BoundaryStitch` twin sides, `_add_seam_twins`), so the bake keeps the seam shared.

## Standing decision (moved from CLAUDE.md, 2026-09-26)

The full text CLAUDE.md carried before it was condensed; CLAUDE.md now keeps a one-to-three-line
invariant pointing here.

**Subtract removes the PICKED cutter's area from the selected shapes -- flush and exact: afterwards they
share NO area** (user decision, 2026-10-03: the cutter was the front-most selected shape before, which
nothing on screen named; a cutter that is not in front now makes the result no longer render as before --
only Subtract Z keeps that promise). The grid toolbar's Subtract button/panel (a top-left overlay, one of the
mutually-exclusive group) is scoped by the raw FACE selection plus the cutter picked in the panel
(`TARGET_PICK.md`) — which replaced the original layer-vs-layer `LayerSubtract` outright (layer
granularity forced a throwaway layer just to hold one cutter, and could not cut one sibling out of a
layer full of them). `ShapeSubtract.plan(doc, cutter, face_ids, min_area)` — pure, mutates nothing, pushes no
history — drives BOTH the live canvas preview and `ShapeSubtract.apply`, so what the preview shows
and what Apply commits can never drift apart (`FaceStroke.resolve`'s canvas-vs-bake guarantee,
applied to a preview-vs-commit pair). **The targets come back in TRUE paint order** —
`doc.layers.order()` then `doc.faces.ids_in_layer`, `CanvasView`'s own draw iteration —
deliberately NOT `FaceStore.ids()`, which is insertion order and ignores both layer order and
`place_behind`. Legality is ONE
function, `ShapeSubtract.refusal`, returning a reason STRING rather than a bool — called by `plan`,
re-checked by `apply`, shown verbatim in the panel, since a greyed-out button can't say that the
every other pick is locked (the deliberate deviation from
`split_candidate_face`/`hull_candidate_faces`). Enablement itself follows Hull (Face/Shape mode,
1+ selected face, the cutter being picked in the panel) but through the CHEAP `ShapeSubtract.eligible_count`, never `candidates()`'s
paint-order scan: it runs on every `SelectionModel.changed`, and Shape-mode select emits once PER
id — the same reason `editor_shell._queue_subtract_replan` defers the re-plan through
`call_deferred` instead of running one Clipper plan per emission. Every result
region is a brand-new face with FRESHLY MINTED vertices (`hull_faces`'s own rule); the source donates
fill/gradient(cloned)/stroke/pattern/tint_target/hidden/layer/z-slot but NOT name/side tags/
`use_parent_name`, and the original is deleted via `delete_outlines` LAST so its own Border rides
along. **A compound takes part as ONE shape**: as the cutter, EVERY outline of the picked face's
compound cuts, selected or not (`candidates`' `cutters`); as a target, each outline is cut alone and every
piece joins that compound -- then any compound the cut left in islands is split, one shape per island
(`TopologyOps.split_disconnected_compound`: a shape is one connected piece), and two pieces whose union
the cut left hole-free are merged back into one (`CompoundMerge`, `.claude/docs/COMPOUND_SHAPES.md`
"Re-merging after a cut"). A seam two faces share by position (a compound's pieces, a Split's halves)
must split at the SAME junctions on both sides or the bake loses the shared segment: the Stitcher
registers every junction on TWIN sides too, and `_add_seam_twins` adds an unselected twin face as a
passive source (`.claude/docs/COMPOUND_SHAPES.md` "Subtract and Hull work per outline"). A result region with a hole (a cutter fully enclosed in a target) is split into hole-free
pieces minted as ONE compound (`plan` entries' `compound`, see "The grid model has NO holes"); each
cut line is a straight BoundaryStitch source of its own (`BoundaryStitch.straight_source` +
`Stitcher.add`), so both pieces trace onto one shared side and the rebuild stays exact; result
rings are classified by `RegionBool.classify` (orientation), every stored loop CW-positive. The
log-mapped 0.001..1000 cells² slider (`ShapeSubtractPanel._slider_to_area`, GridFilterPanel's own
area-slider idiom over a FIXED absolute domain -- a foreground-perforated backdrop can legitimately
fragment into disconnected slivers spanning orders of magnitude, real case 2026-09-19) is an absolute
cells² floor on each result piece's area;
when every region of a face falls under the floor the face is deleted outright, counted as
`vanished`. **The cut is exact (2026-09-25, `ShapeSubtract._plan_exact`, both modes)**: Clipper has no
bezier boolean, so the cut runs on sampled rings, but every result ring is rebuilt by
`BoundaryStitch.Stitcher` ONLY from the source shapes' own sides -- the target's untouched edges and,
along the cut, the cutter's own curve -- each segment of Clipper's ring placed on the source it
follows, and every hand-over solved once as the true crossing of the two source curves (a plan-wide
junction registry). Every side is split at EVERY junction registered on it, and the faces that
survive Apply (the cutter, a shape kept whole) are split at the same junctions first
(`TopologyOps.split_edge_exact`, `plan.splits`): both sides of a seam are then the SAME curve pieces,
which is the only way the canvas (flatness-driven sampling per edge) and the bake draw a flush seam
without dropping pixels. No vertex is snapped on this path. The cutter therefore gains vertices (on
its own curve -- its outline does not change); a Border face, a bordered shape, a Component and a
locked layer are never split (their seams match only to sampling precision). A plain-Subtract result
the exact rebuild cannot describe falls back to the old refit (`_finish_regions` → `RingRefit`,
counted in `flattened`); Z leaves that shape whole. The preview is an additive ghost (`CanvasView.set_shape_ghost`,
bridged rings drawn uncached like `_draw_dup_scale_preview`) plus an app-only per-face hard-SKIP
(`_ghost_hidden`, the `_face_filter_dim` precedent) — NOT a document clone: building one would mean
redirecting five stores plus `Picker` and duplicating four content-keyed caches. Apply re-runs `plan()` itself (a slider can beat the
panel's debounce) and is exactly one undo step, precondition-checked BEFORE `begin_change()` so a
no-op Apply pushes no dead step; the panel closes and the
preview disarms BEFORE the mutation, since `end_change()`'s synchronous `_after_model_change` would
otherwise re-plan a ghost over geometry that was just committed. ESC cancels as the FIRST arm of
`_on_escape`'s cascade (`_tools.cancel_active()` can't see it — Subtract is not a tool); no new
`ShortcutActions` id and no new `ToolBar.Btn` value exist for it. **A second button on the same row,
"Subtract Z", runs `ShapeSubtract.plan_z` instead**: every selected shape loses what the selected
shapes IN FRONT of it cover (Illustrator's Pathfinder "Trim"), so the art renders identically and
only the hidden overdraw underneath — the stacked, mostly-invisible paths an `SvgToGrid` conversion
leaves behind — is removed. It returns the SAME plan dictionary (`cutter = -1`), which is what lets
the panel, ghost, `apply()`, undo and result-selection stay shared rather than forked;
`editor_shell._subtract_z` is the whole of the mode state and `_subtract_plan_for()` the ONE place
the two planners are chosen between, so preview and Apply can never diverge. Its own rules:
only a shape that genuinely HIDES what is behind it may cut (`_z_cutter` — visible, opaque layer,
opaque fill or all-opaque gradient stops; the deliberate opposite of plain Subtract, where any shape
may cut, because trimming to a see-through shape would delete art the user can see), and the
accumulating cuts run through `RegionBool.difference`, never `FaceStroke.difference`'s ring-by-ring
loop (overlapping front cutters make a hole-bearing intermediate result routine — the same reason
`LayerBorder` needs `RegionBool`). **Never go back to an underlap**: 2026-09-24 cut with every front
shape shrunk by 2 texels so a trimmed shape kept a hidden band under it (a flush seam cracked the
bake) -- the shapes still shared area and a thin front cut nothing, which the user rejected; the
crack is now fixed in the bake itself (`PolygonSdf.seam_masks`, see "Bake math"). Nothing visible
is dropped (`Z_DEFAULT_AREA` is the slider floor), and a shape with a Border or Stroke, or one whose
result will not rebuild, is left whole (`kept_*`) -- replacing it would drop the Border or stroke the
new seam. Its preview is the in-place ghost (opaque, at each shape's own paint slot, meshed by
`FillTriangulator`). Each front region is keyholed once (`RegionBool.with_key`): 27s -> 0.75s on a
77-hole outline (~1.8s with the exact rebuild); that outline is compound pieces now, and a whole
converted asset (maga5 239 faces, maga3_copy 204) plans in 1.2-1.5s. `tools/bench_subtract_z.gd -- --audit <asset...>`
measures the contract on real art (shared area and changed pixels after Apply). Full detail,
including every known gap (the refit fallback is not the authored curve, plain Subtract drops a cut
target's Border, pattern UV reseating), in `.claude/docs/SUBTRACT.md`.
