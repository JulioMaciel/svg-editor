# Simplify Shapes

The grid toolbar's **Simplify** button: every selected shape loses the vertices whose detail a
curved edge can carry instead, previewed live on canvas with a Strength slider before Apply.

**It is the editor's one vertex optimizer** (user rule, 2026-09-28). The SVG kind has no
Merge/Weld/Simplify of its own any more: an imported SVG is optimized only after conversion, on its
grid copy, with this button, the Filter panel and Fit Canvas (`SVG_ASSETS.md` "No optimizing on the
SVG kind"). Two optimizing places meant nobody knew which to run or in what order.

Files:

| file | role |
|---|---|
| `features/curve_reduce.gd` | `CurveReduce` — the priority-queue reducer, the editor's only one |
| `features/shape_simplify.gd` | `ShapeSimplify` — the grid op: `plan()` / `apply()` / `refusal()` / `Cache` |
| `ui/shape_simplify_panel.gd` | `ShapeSimplifyPanel` — a compact page of the bottom dock; `set_strength` seeds the sticky strength |
| `ui/canvas_view.gd` | `set_shape_ghost_in_place` / `_ghost_in_place`, `set_selection_outline_hidden` |
| `ui/toolbar.gd` | the button, `simplify_toggled`, `set_simplify_enabled/_pressed` |
| `main/controllers/simplify_controller.gd` | `SimplifyController` — `open` … `apply`, owns the `Cache`; the shell only fans out `queue_replan` / `refresh_enabled` / `close` |
| `core/settings_keys.gd` | `UI_SIMPLIFY_STRENGTH` — the last APPLIED strength, see "Sticky strength" |

Structurally this is **Subtract's twin** (`.claude/docs/SUBTRACT.md`): a pure `plan()` driving both
the ghost and the commit, a debounced re-plan, a persistent op page of the bottom dock, one undo step on Apply.
Everything below is where it deliberately differs.

---

## The defining choice: the loop is rewritten IN PLACE

Hull, Split and Subtract all **mint a replacement face and delete the original**. Simplify does not.

`CurveReduce` keeps every surviving anchor's position **byte-exact** — it only deletes anchors and
rewrites the handles on the two segments adjacent to each deletion. So a survivor maps straight back
to the vertex id it came from, unmoved, and `apply()` can keep the face itself:

```
doc.faces.set_loop(fid, <the survivors' own vertex ids>)
```

That preserves for free everything a mint-and-delete has to hand-donate or deliberately drop: the
face id, `name`, side tags, `use_parent_name`, z-slot, layer, fill, gradient, outline, pattern,
`tint_target`, `hidden`, `part_of` links, and the live canvas selection and edit focus.

Two consequences worth stating plainly:

- **No vertex ever moves.** `snap_decimal`'s 0.1 grid is not involved at all — contrast
  `LayerOutline`'s 0.01 exception and `RingRefit.snap_anchors`, both of which exist only because
  those ops mint *new* anchor positions.
- **Eligibility is looser than Hull's.** Nothing is minted and nothing is deleted, so a compound
  `part_of` part is an ordinary face with its own loop and is fair game.
  `ShapeSimplify._is_target` refuses only: a face whose EVERY ring is under 4 vertices (already minimal), a Shape
  Component master or instance (an instance is rewritten from its master every tick), and a locked layer. A holed
  face is a target (see the next section).

---

## A holed face is reduced ring by ring (2026-10-10)

A face with hole rings (`FaceData.holes`, `HOLES.md`) is ONE shape but has several loops, and each is reduced on its
own: the plan holds one entry per ring that shrinks, `"slot"` 0 = the outer, `k` = hole `k - 1` (`"ring"` is already
the sampled reduction, so the index could not take that name). `_plan_face` walks `f.rings()`, `_plan_ring` is the old
per-loop body (pins, forbidden pairs, retry ladder, `is_simple_ring`), and `apply` writes each with
`FaceStore.set_ring(fid, slot, survivors)` after re-checking that ring's own `source_size`. The face id, every
survivor's vertex id and the holes' count never change; `"shapes"` counts faces, `"before"`/`"after"` count anchors
over every ring. `eligible_anchor_total` sums every ring.

- **The rings must still describe a region** (`_keep_rings_valid`, only for a face with 2+ rings): each simplified
  curve moves up to the tolerance, so a hole near the rim, or two holes near each other, can cross once both
  rings move. The pair of sampled rings is tested with `HoleFit.overlap_area` against `HoleFit.AREA_EPS` (a hole
  must lie inside the outer, no two holes over each other). The plan tries every ring it found, then the outer's
  entry alone, then the holes' alone, and keeps the first combination that holds -- none is the face exactly as it
  was, valid by construction. Each dropped entry counts as `refused`. Rings whose entries were dropped never touch
  the plan's counters or `claimed` pairs (`_commit_entry` runs after the check).
- **Seams look at every ring.** `seam_positions` counts the positions of EVERY ring of every face, so a hole ring
  lying flush on another face (a cutter twin with its own vertex ids) is pinned like a compound seam. `_pinned_indices`
  /`_foreign_edge_pairs` already worked per ring.
- `Cache` is keyed by `Vector2i(fid, slot)` so a hole's `Sequence` is never replayed for the outer.
- The ghost: a holed face's fill is `FillTriangulator.holed` over its reduced-or-original rings (`_ghost_rings`), and
  the thin outline covers every ring. A plain face keeps the triangle list `_plan_ring` already computed.
- `face_subpath(doc, f, slot = 0)` / `ring_subpath(doc, ring)` build the subpath of one ring; FitCanvas and the
  asset generator, which call `plan_tol`, get holed faces for free.

---

## `CurveReduce` — priority-queue reduction, and why it replaced the old greedy reducer

Before 2026-09-22 this kind shared a greedy reducer with the SVG kind, driven by an index-order
sweep with a 6-multiplier handle ladder and a `seed_tangents` flag to cope with a grid shape's
straight edges. Three problems were reported against real use, all traced to that design, and all
fixed by switching this kind's own reducer to `features/curve_reduce.gd` (`CurveReduce`). The old
reducer lived on as the SVG kind's own Simplify until that was removed (2026-09-28, see the top).

1. **Kinks.** The old reducer widened each surviving vertex's handle independently, per fold, from
   whatever direction the 6-rung ladder happened to accept that round — an unrelated, ad-hoc
   direction at every step. `CurveReduce` computes every anchor's tangent direction **once**, from
   the ORIGINAL geometry, before any removal starts, and never touches it again. A **smooth** anchor
   (turn angle under `CORNER_ANGLE_DEG`, 45°) gets ONE shared tangent for both its in- and out-side
   fits — G1-continuous by construction, not by luck. A **corner** anchor keeps its own two one-sided
   tangents, unchanged.
2. **Rounded corners.** Nothing in the old reducer protected a real corner — it went as soon as some
   cubic fit within tolerance. A corner candidate's cost in `CurveReduce` also includes its own
   shortest adjacent leg length (`_recost`'s `corner.has(i)` branch), so a corner between two legs
   longer than the tolerance can **never** be removed, however cheaply a cubic could stand in for it
   numerically. A sub-tolerance jaggy stair-step still smooths away — pinned by
   `test_a_dense_square_keeps_exactly_its_four_corners` / `test_a_corner_between_long_legs_survives`.
3. **Arbitrary placement.** Index-order removal means survivors land wherever a run of
   sub-tolerance vertices happened to end, not where the shape's own detail actually is — a
   symmetric input came out lopsided. `CurveReduce` runs a **binary min-heap** over every candidate's
   fit error and always removes the globally CHEAPEST one first, so survivors land at genuine
   curvature extrema and corners, spread by the shape's own geometry rather than its vertex order.
   Measured: a regular 48-gon circle at a tight tolerance keeps its survivors within 2x of the
   tightest gap of the loosest (`test_survivors_of_a_regular_polygon_are_evenly_spaced`) — and at a
   LOOSE tolerance, three well-placed survivors alone approximate a radius-10 circle within **0.056
   cells** of true (measured by hand while building this feature — a 3-arc cubic circle
   approximation is a known-tight construction, and the heap-driven placement finds it).

The 2x2 least-squares handle solve inside `CurveReduce._fit` is the same textbook system
(Graphics Gems I `GenerateBezier`) `BezierFit._generate_bezier` solves, refined by up to two
Newton-Raphson reparameterize passes — but it is a **small dedicated copy**, not a shared call:
`BezierFit` is tightly coupled to its own recursive run/corner bookkeeping (`_Seg`/`_Run`), built for
corner-to-corner traversal, not cheapest-candidate-first. Duplicating ~20 lines of linear algebra was
simpler and lower-risk than forcing the two very different structures to share one.

**The error metric is the TRUE max deviation** (`CurveReduce._max_deviation`, the old reducer's own
algorithm copied verbatim: every evidence point's distance to its closest point on the fitted curve,
densely sampled and walked segment by segment) — not the cheaper parametric distance (each point to
the curve at its own Newton-refined parameter). The parametric form is `O(evidence)` instead of
`O(evidence × dense-steps)`, but it is only an UPPER bound on the true distance (a poorly refined
parameter over-reports), so it would refuse removals the tolerance actually allows. The exact form
measures what the tolerance promises; a `bail` threshold (the old reducer's early-exit idiom)
keeps it from being needlessly expensive on a candidate that is already going to lose. (An earlier
draft of this note blamed the parametric form for collapsing a radius-10 circle to 3 points — wrong:
the exact metric keeps the same 3, and they really are within 0.056 cells of the circle.)

`CurveReduce.build()`/`at()` is a two-phase API — see "The plan is now built once, replayed many
times" below.

---

## Forbidden pairs replace whole-shape rejection

The old reducer's `_hijacks_a_foreign_edge` check ran **after** a full reduction at a given
tolerance: if the result would make two survivors adjacent that are already joined by a welded
neighbour's own edge, the WHOLE candidate was thrown away and the caller retried at a tighter
fraction (`RETRY_FRACTIONS`), landing on `blocked` — a shape that had 47 harmless vertices to give up
got NONE of them, because of the one vertex nearest the shared pair.

`CurveReduce`'s `forbidden` parameter (a set of anchor-INDEX pairs, `CurveReduce.pair_key`'s
currency) fixes this at the source: `ShapeSimplify._foreign_edge_pairs` walks every OTHER edge
already touching this loop's own vertices and marks the pair of loop-indices it connects. A
candidate whose CURRENT `(prev, next)` exactly matches a forbidden pair costs `INF` in `_recost`, so
the reducer simply never removes the one anchor that would create that adjacency — every OTHER
anchor around it still reduces normally. Two welded neighbours sharing `va`/`vb` (both already pinned
by `_pinned_indices`'s "shared with another face" rule) keep exactly one buffer vertex between them,
wherever it is cheapest to keep one; the rest of a 7-vertex face still collapses to 3. See
`test_a_reduction_still_simplifies_around_a_welded_neighbours_edge` in `shape_simplify_test.gd` and
`test_forbidden_pair_keeps_a_buffer_vertex_between_two_pinned_anchors` in `curve_reduce_test.gd`.

**Cross-plan claims fold into the same mechanism.** `plan()`'s `claimed` dict (every brand-new side
an already-accepted face in this SAME plan call reserved, `_claim_new_sides`) is translated into more
`forbidden` pairs for each later face (`_plan_face` resolves each claimed vertex-id pair back to
THIS face's own loop indices via `_loop_index_of`) — so a second welded neighbour in the same
multi-face plan gets the identical one-vertex-buffer treatment, not a wholesale skip either.

`ShapeSimplify.plan`'s `"blocked"` counter is now purely **informational**: it counts shapes that
DID simplify while a forbidden pair was in play, shown in the panel's detail line ("N kept a vertex
to protect a neighbour's edge"), not the warning line — nothing was refused.

---

## The plan is now built once, replayed many times

`CurveReduce.build(sp, pinned, forbidden, cap)` runs the FULL greedy reduction up to a loose `cap`
and records every removal in order, each entry carrying a **monotone running-max** `level`
(`level[k] = max(level[k-1], cost[k])` — non-decreasing by construction, even though the raw popped
`cost` is not, since a later candidate can legitimately cost less once its neighbours changed).
`CurveReduce.at(seq, tol)` then just replays the PREFIX of that recorded order whose `level <= tol` —
deterministic and `O(k)`, because the alive set at step `k` during a replay is identical to the alive
set at step `k` during the original build (same removals, same order, same recorded handles).

`ShapeSimplify.Cache` (an inner class, one instance owned per Simplify-panel *session* — created in
`SimplifyController.open`, discarded in `SimplifyController.close`) memoizes one `Sequence` per face,
keyed by `Vector2i(fid, ring slot)` (a holed face has one per ring) and a signature of its anchors/handles/pins **and the STATIC `forbidden` set only**
(`_foreign_edge_pairs` — every REAL foreign edge already touching this loop's own vertices, which
only changes when `doc.edges`/`f.loop` actually change). `plan(doc, ids, strength, cache)` passes it
through to `_plan_face`, which calls `cache.get_or_build` instead of `CurveReduce.build` directly:
the FIRST call after a geometry change pays the full build (`cache = MAX_TOL`, so the Sequence covers
the whole strength span), every call AFTER that — a slider tick at a different strength, the panel's
own debounce settling — is a cheap `CurveReduce.at()` replay.

**The plan-wide `claimed` set (cross-face reservations, see "Forbidden pairs" above) is deliberately
NOT folded into the cacheable `forbidden`, even though it is the same currency.** An earlier draft of
this feature did fold it in, on the reasoning that it was "just more forbidden pairs" — but `claimed`
is rebuilt fresh on every single `plan()` call and depends on which OTHER faces get accepted at THIS
tolerance (which strength alone decides), so folding it into the cache key made the signature change
on every strength tick, defeating the cache entirely: measured on `maga5_grid` (298 faces, a
converted-SVG asset), ticking through 10 strengths cost **32 SECONDS total**, each tick paying a full
rebuild across the whole selection (2026-09-22, reported as the editor becoming unresponsive after
Apply). The fix is to check `claimed` collisions SEPARATELY, after replay, on the already-computed
`keep` result — `ShapeSimplify._hijacks_claimed`, the direct sibling of the pre-`forbidden`-era
`_hijacks_a_foreign_edge` check, but scoped ONLY to `claimed` (a real foreign edge is already excluded
by the cached, static `forbidden` baked into the Sequence itself). A collision here is rare — it
needs two welded neighbours in the SAME plan call both wanting to drop their own last buffer vertex —
and is treated exactly like a self-crossing result: `rejected = true`, try the next `RETRY_FRACTIONS`
rung.

Measured (`tools/bench_simplify.gd`) with `claimed` correctly excluded from the cache key: a
2000-anchor face's cold build is ~2.1s (~1.0ms/anchor, comparable to the pre-2026-09-22 system's own
~0.5ms/anchor — the exact error metric costs more per candidate, the heap and no-ladder cost less,
they roughly cancel); a WARM tick at a DIFFERENT strength against the same cache is **~25ms — about
80× faster** for an ISOLATED single-face selection. For a whole-selection plan over hundreds of
faces, what remains per tick is the per-face simple-ring check (real ear clipping) — its triangle
list is KEPT on the plan entry (`"indices"`) and reused as the ghost's fill, never computed twice.
Measured on `maga5_grid`'s full 298-face / 3.3k-anchor selection: **~1.4s for the first tick** (every
face's cold build), **~0.3s per warm tick** after.

That number used to be 4.8s per tick: `_build_ghost` bridged a planned (since-removed) Hole's PARENT against every
one of its holes and ear-clipped the result, and the converted outline layer's 78-hole parent alone
was 4 of those seconds (2026-09-22); such faces got an outline-only ghost until grid Holes were
removed (FORMAT_VERSION 55) -- every planned face now gets its filled ghost. **Apply and FitCanvas skip the ghost entirely**
(`plan(..., with_ghost = false)`) — they never draw it.

**FitCanvas's own whole-document `plan_tol` calls pass no cache** (`ShapeSimplify.plan_tol(clone,
ids, tol)`, `features/fit_canvas.gd`) — a one-shot plan gets nothing from a cache that is discarded
before the next call could ever reuse it, so it always pays the cold cost, same as before.

`MAX_ANCHORS` (20000 since 2026-09-26, was 2000) still skips a loop past it with a warning rather than reduce it,
as a guard against one pathological face: the cost is linear, so the total-anchor live-preview
budget below is the real guard, and the old 2000 left a faithfully converted dense path unsimplifiable.

---

## The live-preview anchor budget

`ShapeSimplify.LIVE_PREVIEW_ANCHOR_BUDGET` (8000) is a second, coarser safety valve, in
`SimplifyController.refresh_preview` rather than in `plan()` itself: above this many total
anchors across the selection (`ShapeSimplify.eligible_anchor_total`, already a cheap O(faces) check
with no geometry work), the shell skips calling `plan()` at all while just previewing — no ghost, no
before/after counts, `ShapeSimplifyPanel.set_preview_skipped(total)` shows "Selection too large to
preview live" instead. **Apply is unaffected** — `SimplifyController.apply` always calls the real
`plan()`/`apply()`, regardless of size, a deliberate ONE-TIME wait when the user explicitly commits
rather than a live freeze while they are still deciding a strength.

It first shipped at 1500, while every tick still paid the 4s holed-parent ghost bridge — and then it
blocked exactly the preview the user needed on `maga5_grid` (3.3k anchors). With the ghost fixed the
cost is ~0.4ms per anchor for the first tick, so 8000 keeps a first tick around 3s; the shell reads
it through `_simplify_live_budget`, a var only so a test can lower it.

---

## Pinning is what makes vertex deletion safe

`ShapeSimplify._pinned_indices` marks a loop index whose vertex must survive whatever the tolerance
says:

| pinned when | why |
|---|---|
| `doc.faces.using_vertex(vid).size() > 1` | shared with another shape — dropping it tears a welded neighbour open |
| `ShapeSimplify.seam_positions(doc, drawn).has(pos)` | its POSITION lies on another face's ring (outer or hole) too, **among faces drawn alike** (see "Seam pins only count faces drawn alike") — a compound's pieces, a Split's halves and a flush Subtract share every cut/seam point by position with a DIFFERENT vertex id, so the id rule above never saw them. Dropping one side's copy re-routes that side's curve past the shared point, opening a hairline gap on one side of the seam and an overlap on the other (found reviewing the hole removal, 2026-09-25). `plan_tol` builds the two position sets ONCE per plan |
| `not doc.lines.using_vertex(vid).is_empty()` | a Line's chain rides on the same vertex store (`LINES.md`) |
| `doc.edges.using_vertex(vid).size() > 2` | more than this loop's own two sides meet here |
| `doc.vertices.has_color(vid)` | an explicit per-vertex colour override (`VERTEX_COLORS.md`) would be silently lost |

This is not only a correctness nicety for the *result* — it is what lets `apply()` delete a dropped
vertex with **no orphan check anywhere**. By construction a droppable vertex belongs to this face
alone and carries exactly its own two incident edges, so those edges are unshared too.

A face whose every vertex is pinned simply produces no change and never enters the plan.

### Seam pins only count faces drawn alike (2026-10-01)

A seam pin guards a crack in the DRAWN art, so `seam_positions(doc, drawn)` is a census **per
visibility class** — `drawn` true counts only `TopologyOps.face_visible` faces (not `hidden`, layer
shown), false only the rest — and `plan_tol` hands each planned face the set of its OWN class
(`seams[TopologyOps.face_visible(doc, fid)]`). Two rules follow:

- **A hidden face (or one on a hidden layer) never pins a drawn one.** It is neither drawn nor baked
  (`FaceBoundarySampler._visible_faces`), so no crack can open against it or show in it. Reported case:
  maga5.5 `f377`, a 32-vertex robe traced exactly over the vertices of the hidden imported outline
  compound (`f276`'s pieces), was pinned at **all 32** — Simplify said `refused:no-op` at every
  strength, 100% included. The same census pinned 169 of the asset's 172 visible shapes entirely
  (1952 of 1960 vertices); drawn-only it is 40 shapes / 1137 vertices, the genuine flush seams
  between visible shapes. f377 then goes 32 → 20 / 13 / 8 vertices at 30 / 44 / 100% (outline drift
  0.05 / 0.07 / 0.78 cells), still pinned at the 5 vertices a visible neighbour touches.
- **Hidden faces still pin EACH OTHER.** A whole-asset run simplifies hidden shapes too, and a
  compound hidden today must show no crack once it is shown again — dropping the hidden class from the
  census altogether (the naive fix) would break that, pinned by
  `test_hidden_twins_still_pin_each_other`.

Hiding or showing a face changes the pins, so the `Cache` signature (which keys on `pinned`) rebuilds
by itself; nothing else tracks visibility.

---

## Every minted loop must still be SIMPLE

The same hard invariant Subtract has (`SUBTRACT.md` "Every minted loop must be SIMPLE", CLAUDE.md
"Face polygons are tessellated and triangulated once"): a self-crossing loop is rejected by the
canvas's own ear clipping, so the shape loses its fill while its outline keeps drawing — and it
flickers back at some zoom levels, because the curve sample count decides whether the crossing
survives sampling.

Aggressive reduction across a thin neck is exactly how that happens, so `_plan_face` walks
`RETRY_FRACTIONS` (`[1.0, 0.5, 0.25]` — the OLD system's own granularity, kept deliberately coarse
rather than the finer ladder an earlier draft of this feature shipped with) and accepts the first
result whose sampled ring passes `RingRefit.is_simple_ring` — **ear clipping itself**, the renderer's
own criterion, never a separate geometric test that could disagree with it. A face that fails every
rung is left untouched and counted in `refused`, which the panel warns about.

Each rung IS a cheap `CurveReduce.at()` REPLAY of the one already-built `Sequence`, not a fresh
reduction — but `is_simple_ring`'s own ear clipping is NOT cheap, and runs once per rung actually
attempted. A finer 7-rung ladder was tried and reverted (2026-09-22): on a whole-selection plan over
hundreds of self-crossing-prone faces, MORE rungs means MORE ear-clip attempts per face, and that
cost multiplies by the selection size regardless of how fast the replay itself is. 3 rungs is the
same tradeoff the pre-CurveReduce system already made.

`RETRY_FRACTIONS` only ever **tightens** the monotone `level` prefix, so a rung that removed nothing
guarantees every later rung removes nothing either: the ladder breaks out immediately rather than
replaying further to reach the same answer, and — the bug this replaced — such a face is *not* a
refusal. It simply has no slack at this strength, and counting it as one made the panel warn "would
self-cross" about a plain square.

---

## The plan dictionary

`plan(doc, face_ids, strength, cache)` is **pure** — no mutation, no history — and drives both the
ghost and Apply. Keys the panel and the shell read:

```
{"refusal", "strength", "tolerance", "changed",
 "faces": [{"fid", "slot", "keep", "source_size", "in_handles", "out_handles", "corners", "ring", "indices", "sp"}],
 "shapes", "before", "after", "curved", "straight", "corners", "pinned",
 "refused", "blocked", "skipped_large",
 "rings", "colors", "hidden", "ring_fids", "indices", "outlines", "dots_smooth", "dots_corner"}
```

- `faces` has one entry per reduced RING (`slot` 0 = outer, `k` = hole `k - 1`); a holed face can have several.
- `keep` is **source ring indices**, ascending; `in_handles`/`out_handles`/`corners` are parallel to
  `keep`, not to the loop (`corners` holds POSITIONS within `keep` that are corner survivors).
- `source_size` is the loop length the plan was built against. `apply()` re-checks it per face and
  **rejects the whole plan** rather than partially applying if any face changed underneath.
- **A face whose loop does not shrink never enters `faces`.** That alone is the no-op guard, and it
  is what keeps an already-minimal shape from being rewritten for nothing (which would strip its
  edges' names — see below).
- `rings`/`colors`/`hidden`/`ring_fids`/`indices`/`outlines`/`dots_smooth`/`dots_corner` are the
  ghost, built inside `plan()` (`_build_ghost`) rather than reassembled by the shell — and left EMPTY
  by `plan(..., with_ghost = false)`, which Apply and FitCanvas pass since they never draw it.
- A face entry's `indices` is the triangle list its own simple-ring check already computed (the
  check IS ear clipping); the ghost reuses it rather than ear-clipping the same ring again.


---

## The preview: in-place ghost, and the selection outline gets out of the way

Two changes (2026-09-22) make the live preview actually readable, both from the same user report
("I can't see the result clearly").

**The ghost fill is drawn IN PLACE, not as a translucent overlay.** `CanvasView.set_shape_ghost_in_place`
arms the SAME shared ghost channel `ShapeSubtract` uses (`_ghost_armed`), but with `_ghost_in_place =
true`: instead of a separate 55%-alpha pass drawn after every real face, each replaced face's ring
draws **at that face's own paint-order slot**, right where its real fill would have gone inside
`_draw_faces_and_edges` (`_draw_ghost_ring_in_place`) — opaque, tinted by the source fill × layer
opacity, submitted through the plan's own pre-triangulated `indices` (never `draw_colored_polygon`,
CLAUDE.md "Face polygons are tessellated and triangulated once"). That buys TRUE z-order for free (a
back shape's ghost can never paint over a front shape's real fill, which a separate overlay pass
could) and reads as "this is the shape's new paint" rather than a translucent ghost floating over it.
It also closes a documented gap for free: `f.hidden`/layer-visibility are checked BEFORE the ghost
branch in the same loop that draws real fills, so a hidden-then-selected shape no longer gets a
ghost either (Subtract's own overlay-pass ghost still has this gap — see SUBTRACT.md).

`_draw_shape_ghost`'s OWN pass, still called once per redraw, now only adds the thin bits in
in-place mode: the unbridged `outlines` (never the bridged fill ring — a keyhole channel is not a
seam to draw) as a 1.5px preview-coloured polyline, plus a small circle per **smooth** survivor and a
small square per **corner** survivor (`dots_smooth`/`dots_corner`, `ThemeProvider.COLOR_SHAPE_PREVIEW_LINE`)
— so the reduced vertex count and placement read at a glance. Subtract's own look (a translucent
overlay + thin outline, `_ghost_in_place == false`) is completely unchanged.

**The amber selection outline is hidden while the panel is open.**
`CanvasView.set_selection_outline_hidden(true)` (called from `SimplifyController.open`, undone in
`SimplifyController.close` — which every close path already funnels through: Cancel, Close, Apply, Esc,
opening a sibling op page, a document-kind switch) gates ONLY the `selected` half of a
face's own outline, a Line's own outline, `_draw_one_edge`'s highlight, and the selected edges'
**pinned curve handles** — hover is untouched. The edge highlight is the one that actually mattered:
**Shape mode selects every edge of a shape** (CLAUDE.md's `CurveMatch` note), so before this fix the
whole boundary of the very shape being previewed drew in amber UNDER the ghost's own preview line,
fighting it for attention. The pinned handles are the same affordance one step further: they trace
the OLD geometry over the ghost, and with a whole converted asset selected (~3k curved edges) they
cost ~200ms per redraw. They are dropped from `CanvasView.curve_handle_scope_ids` itself, so what is
grabbable still matches what is visible. Hiding them is purely a viewing aid — no document field, no
undo entry, not reset in `set_document` (the shell owns its lifecycle the same way it owns the
ghost's).

### What crashed the app on Apply (2026-09-22)

Not Simplify's own code: Apply selects its result through `ToolContext.select_result`, which was a
per-id `_selection.add()` loop, and every `add()` re-ran `_on_selection_changed`'s whole refresh
cascade — including a Layers panel rebuild that `_queue_layers_refresh` claimed to coalesce but
actually ran INLINE whenever the mouse button was up. On a 125-shape Apply that was ~3k synchronous
panel rebuilds, enough queued deferred UI calls to overflow Godot's 32 MB message queue, and the app
died. The same loop shape made "select all" take seconds. Fixed at both ends — see CLAUDE.md
"Bulk selection changes emit `changed` ONCE".

---

## Writing the edges back

`_apply_face`, in order: tear out every side that spans a dropped vertex → `set_loop` → one edge per
new side → remove the dropped vertices.

Three rules:

- **A side between two survivors that were already adjacent, whose controls did not change, is left
  completely alone** (`_unchanged_side`), so its `name`, `hidden` flag and `extra_cp1/cp2` force
  handles survive.
- A rewritten side writes `curve`/`cp1`/`cp2` **directly** — `RingRefit.mint_loop`'s route, *not*
  `EdgeData.set_kind_converted`, which re-derives handles from a chord we already know exactly.
  `RingRefit.is_flat_segment` first, so a visually straight result is stored STRAIGHT rather than as
  a cubic that merely looks straight.
- `_write_side` **reuses whatever `doc.edges.find_between` returns** for the pair when there is one,
  rather than always minting. `find_between` is what every reader (`FaceBoundarySampler`,
  `CanvasView`, the bake) resolves for that side, so writing the curve onto any other edge would
  draw the wrong bow.

---

## UI

The panel is a sibling of `ShapeSubtractPanel` (both `ContextPage`s) — `_init()` not `_ready()` (the documented exception for
the dock pages), the generation-guarded debounce including its tree-less synchronous fallback,
the fixed page height (the report scrolls in the readout), Apply disabled until `plan.changed`, and warning
labels **cleared** rather than merely hidden. `DEBOUNCE_SEC` is `ShapeSubtractPanel`'s own 0.1s — an
earlier draft shortened it to 0.04s on the assumption that a warm cache tick is always cheap, which
does not hold for a whole-selection plan over hundreds of faces (see "The plan is now built once,
replayed many times" and "The live-preview anchor budget" above), so it was reverted alongside those.

The slider reads a plain **Strength 0–100%**; the log map onto a real max-drift tolerance in cells
(`MIN_TOL` 0.01 … `MAX_TOL` 2.0 at 16 px/cell) lives in `ShapeSimplify.tolerance_for`, not in the
panel, so the readout and the planner cannot disagree about what a strength means.

**A strength is a drift in EXPORT PIXELS, not cells** (2026-09-23): `tolerance_for(strength,
px_per_cell)` scales the cell span by `REF_PX_PER_CELL / px_per_cell` (0.16 px … 32 px). That is the
invariant `SvgToGrid`/`scale_grid_up` already rely on — coordinates ×N with `px_per_cell` ÷N draws and
bakes the same art — so a ×16 converted asset now simplifies exactly like its unscaled original
(pinned by `test_a_scaled_up_copy_simplifies_exactly_like_its_original`). In plain cells `maga5_grid`
(1 px/cell) got 1/16 of the effect: 60% dropped ~10% of its vertices; now 30/60/90% drop 28/56/68%. A
document at the default 16 px/cell is unchanged. Two things follow the same ratio: the cache build
cap (the document's own 100% tolerance, passed to `Cache.get_or_build`, which rebuilds if an entry was
built shorter) and the curve-sampling density of every planned ring (`sample_unit_for` —
`RingRefit.SAMPLE_UNIT` per cell at 16 px/cell; at 1 px/cell the plain per-cell unit produced ~106k
ring points per tick, two thirds of every warm tick spent ear-clipping them).

The detail line now also names
`corners` ("N corners kept") and `blocked` ("N kept a vertex to protect a neighbour's edge" —
informational, not a warning, see "Forbidden pairs" above). `set_preview_skipped(total)` replaces
`set_report` entirely while the live-preview budget is exceeded (see that section) — it names the
anchor count, clears any stale refusal/warning, and leaves Apply enabled.

The toolbar button uses `ToolButton.Glyph.DECIMAL_GRID` and is built outside `_add()` so it never
joins the exclusive tool `ButtonGroup`. **No new `ShortcutActions` id and no new `ToolBar.Btn`
value**, the Subtract precedent for an op driven by a selection, a slider and an Apply button.

### Sticky strength (2026-09-28)

The slider opens at the last APPLIED strength (`SettingsKeys.UI_SIMPLIFY_STRENGTH`, default
`ShapeSimplify.DEFAULT_STRENGTH` 30): `SimplifyController.open` seeds it through `ShapeSimplifyPanel
.set_strength` — `set_value_no_signal`, so seeding queues no second plan, and it bumps `_generation`
so a drag's debounce still pending from before the seed never fires — and
`SimplifyController.apply` saves it only once `apply()` has actually simplified something. A
cancelled experiment or a no-op Apply is not remembered. Only a FRESH open seeds: a Layer Outline
row's "Simplify" re-enters `SimplifyController.open` with the panel already open and keeps the live slider.
Why: "Update Grid Asset" replaces the grid copy with a fresh
conversion, discarding its simplification; with the strength remembered, redoing it is open + Apply.
(A reduction made on the SVG itself used to survive a re-conversion — the one thing the removed SVG
Simplify did better.)

### Scope: the face selection, the picked layers in Layer mode, or the whole asset

The button is enabled in **Face, Shape or Layer** mode (`editor_shell._simplify_mode_active` —
Subtract's own Face/Shape gate plus Layer; Subtract itself stays Face/Shape). Every consumer — the
enablement gate, the live re-plan and Apply — reads ONE scope, `SimplifyController.scope()`, so
the three can never disagree about what is being simplified:

- the raw FACE selection, which already holds a whole layer after a canvas Layer-mode click, a
  Layer-mode layer row click (`PanelSelection.resolve`) or a layer row's "Select All"
  (`TopologyOps.layer_component`);
- **else, in Layer mode only**, the Layers panel's own layer-row picks
  (`LayersPanel.selected_layer_ids()`), expanded to every face on each layer and its sub-layers
  (`TopologyOps.layer_faces`, deduped) — a pick whose selection was cleared since still scopes.
  Outside Layer mode the panel's layer picks are ignored, so a stale layer row can never widen a
  Face/Shape pick.

- **else, with NOTHING selected** (no vertex, edge, face or line — and in Layer mode no layer row
  picked either), **the whole asset**: every face of the document (`OpScope.whole_asset_fallback`,
  2026-09-27). This one works in ANY edit mode, so the button is enabled with no pick at all;
  the panel's count reads "N shape(s), whole asset". Any selection — even a lone vertex — keeps the
  scope to what is picked, and a picked but empty layer row stays an empty scope, never widening.

`ShapeSimplify._is_target` still filters the expanded set (Components, locked layers,
triangles), so picking a layer simplifies only what it can. Apply selects its result through the same
`OpScope.select_shapes`, which in Layer mode leaves the touched shapes selected — except a
whole-asset run, which leaves the selection empty so a re-run covers the whole asset again.

### The op pages share one slot (a QUARTET, since Fit Canvas a QUINTET — `FIT_CANVAS.md`)

Filter / Outline / Subtract / Simplify were all user-**held** toggles sharing one corner (now the bottom dock's one page slot, `CONTEXT_DOCK.md`), so exactly
one may be open. The hand-written 3×2 cross-close mesh would have become 4×3, so every opener now
funnels through **`editor_shell._close_op_pages(keep)`** — also the one place
`_apply_document_kind` tears all four down.

That refactor came with one trap worth remembering: **the canvas ghost is ONE shared channel**
(`CanvasView._ghost_armed`, renamed from `_subtract_preview` for exactly this reason). Since
`_close_op_pages` calls every closer, an unconditional `clear_shape_ghost()` inside
`SubtractController.close`/`SimplifyController.close` would wipe the ghost the sibling panel had just armed — both
closers therefore disarm only while their own panel is actually visible. Pinned by
`test_opening_simplify_over_subtract_keeps_its_own_ghost_armed`. `SimplifyController.close` also restores the
selection outline in that same guarded block, for the identical reason.

---

## Known gaps

- (The per-shape Border used to freeze on a simplified shape — `borders_frozen` and its panel warning went with
  the Border, 2026-10-06: a shape that had one now simplifies like any other, and its outline is just an outline.)
- A **rewritten** edge's `name`, `hidden` flag and `extra_cp1/cp2` force handles are lost. An
  untouched one keeps all three.
- A Shape Component master is refused outright rather than remapped onto its instances.
- **Lines are not simplified.** `CurveReduce` already handles an open subpath (an open path's two
  endpoints are always corners, never removed), but a Line is not in `SelectionModel.Kind.FACE`, so
  the gate, the plan and the ghost would each grow a second branch.
- The result is a *fit*, not the authored curve: re-simplifying an already-simplified shape drifts
  again, since each run measures against whatever is in the document now.
- **Cost is linear but not free** — ~1.0 ms per anchor COLD (`tools/bench_simplify.gd`), so the
  `MAX_ANCHORS` ceiling of 20000 is about 18 seconds for one extreme face's FIRST build; a
  selection of many large shapes multiplies it. WARM ticks (a `ShapeSimplify.Cache` hit) are ~80×
  faster and are what the debounced slider actually pays on every tick after the first.
- **The first preview tick on a whole converted asset is ~2.4s** (`maga5_grid`, 298 faces): every
  face's cold `CurveReduce.build()`, now reaching a 16× wider 100% tolerance than before the export-
  pixel scaling. Paid once per panel session; warm ticks are ~0.25s.

### Two canvas costs that were felt through Simplify (fixed 2026-09-23)

- **Apply/Undo re-paid a ~2.9s bridge** (history -- grid holes are gone since FORMAT_VERSION 55). `maga5_grid`'s 78-hole outline failed direct ear clipping
  after `SvgFlatten.bridged_polygon`, because some holes (and one parent outline) self-cross slightly
  at sample resolution — ear clipping happily triangulates such a ring ALONE, so "does it
  triangulate?" never flagged them. The fallback then planarized every hole and Clipper-subtracted
  them one by one. A self-union-first recovery (`FillTriangulator.bridge_planarized_rings`, since removed)
  now runs first: self-union every ring
  (native Clipper), assign each hole to the outer piece holding it, bridge directly again — 0.34s,
  identical filled area on all 8 holed parents. The chained carve stays behind it.
- **Every Edit-mode redraw cost ~150ms** on that asset: `_draw_decimal_grid` drew the 0.1-cell
  sub-grid with no density floor, ~18k full-height dashed lines at fit zoom. It now draws only while
  those lines are at least `DECIMAL_GRID_MIN_PX` apart (`decimal_grid_drawn`); snapping unchanged.

## Standing decision (moved from CLAUDE.md, 2026-09-26)

The full text CLAUDE.md carried before it was condensed; CLAUDE.md now keeps a one-to-three-line
invariant pointing here.

**Simplify rewrites a face's loop IN PLACE; a survivor keeps its vertex id.** The grid toolbar's
Simplify button (an op page of the bottom dock, see below) reduces every selected shape's vertex count,
moving the detail the deleted vertices carried into curved edges, previewed live with a Strength
slider before Apply. Unlike `hull_faces`/`split_face`/`ShapeSubtract.apply`, it **mints nothing and
deletes no face**: `CurveReduce` (the grid kind's own reducer, `features/curve_reduce.gd`) keeps
every surviving anchor's position byte-exact, so a survivor maps back to the vertex id it came from
and `apply()` just calls `doc.faces.set_loop(fid, survivors)` (`set_ring(fid, slot, survivors)` for each ring of a holed face, whose rings are reduced one by one: "A holed face is reduced ring by ring" above). That preserves for free everything a
mint-and-delete has to hand-donate or drop — face id, `name`, side tags, `use_parent_name`, z-slot,
layer, fill/gradient/outline/pattern/`tint_target`, `part_of`, and the live selection — and
means **no vertex ever moves**, so `snap_decimal`'s 0.1 grid is not involved at all. Eligibility is
correspondingly LOOSER than `hull_candidate_faces` (a compound part is fair game); only a
Shape Component master/instance, a locked layer and an already-minimal loop are refused.
Four rules are easy to break. (1) **`CurveReduce` is a PRIORITY-QUEUE reducer**, the editor's only
one (2026-09-22, replacing an earlier greedy, shared/`seed_tangents` design
that kinked survivors' handles, rounded real corners away, and placed survivors in vertex-index order
rather than by curvature) — fixed per-anchor tangents computed ONCE from the original geometry (a
smooth anchor shares one tangent both sides, G1 by construction; a corner keeps two, never blended),
a corner-guard cost term (a corner between legs longer than tolerance can never be removed), and a
binary min-heap that always removes the globally cheapest candidate first. **`BezierFit`/
`RingRefit.fit_ring` still cannot do this job**: its all-corner fast path returns a hand-authored
polygon byte-identical, and `_effective_tolerance` silently caps tolerance at 10% of the bbox
diagonal. (2) **A welded neighbour's edge is protected by `forbidden` anchor-pairs, not a whole-shape
refusal** — `ShapeSimplify._foreign_edge_pairs` marks the loop-index pairs an OTHER edge already
connects; a candidate whose current neighbours exactly match one costs `INF` in `CurveReduce
._recost`, so only that ONE vertex stays pinned while the rest of the shape reduces normally —
replacing the old design's all-or-nothing `RETRY_FRACTIONS`-driven `blocked` skip. **Cross-plan
`claimed` sides (a sibling face's own new side, reserved this same `plan()` call) are deliberately
checked SEPARATELY, by `_hijacks_claimed` on the replayed result, never folded into the cacheable
`forbidden` set** — `claimed` changes on every strength tick (it depends on which faces THIS
tolerance accepts), and folding it into the `ShapeSimplify.Cache` key busted the cache on every
single tick, measured at 32 SECONDS for a 10-tick slider drag over a real 298-face asset
(2026-09-22, reported as the editor hanging after Apply) — `forbidden` itself stays purely STATIC
(only real, already-existing foreign edges) so it is safe to cache. (3) **Pinning is what makes
deletion safe** — a vertex shared with another face (by id, or by POSITION: a seam twin — counted only
among faces DRAWN alike, `seam_positions(doc, drawn)`: a hidden face never pins a drawn one, hidden faces
still pin each other), used by a Line, carrying a third edge, or
holding an explicit vertex colour never drops, which by construction leaves a droppable vertex owned
by this face alone with exactly its own two edges, so `apply()` needs no orphan check. (4) **The
result must pass `RingRefit.is_simple_ring`** (ear clipping itself, never a separate test) or the
face loses its fill on canvas — `_plan_face` walks `RETRY_FRACTIONS` (kept at the OLD system's
3-rung granularity, not a finer ladder an earlier draft shipped with — ear clipping is real work
that runs once per rung ATTEMPTED, and that cost multiplies by the whole selection's size regardless
of how cheap each rung's own `CurveReduce.at()` REPLAY is) and leaves a face untouched rather than
mint a self-crossing loop. `ShapeSimplify.Cache`, owned per panel session by `editor_shell`,
memoizes each face's `CurveReduce.build()` across a slider's debounced ticks (~80× faster warm than
cold for an isolated face; a whole 298-face converted asset previews in ~2.4s first tick, ~0.25s
after). **A strength is a drift in EXPORT PIXELS**: `tolerance_for(strength, px_per_cell)` scales the
cell span by 16 / px_per_cell, the `scale_grid_up`/`SvgToGrid` invariant, so a ×16 converted asset
simplifies like its unscaled original (in plain cells it got 1/16 of the effect); the cache cap and
the ring sampling density (`sample_unit_for`) follow the same ratio. `SimplifyController.refresh_preview` skips calling `plan()` at all above
`ShapeSimplify.LIVE_PREVIEW_ANCHOR_BUDGET` (8000 total anchors); Apply always runs the real thing
regardless of that skip, and passes `with_ghost = false` (so does FitCanvas) since it never draws
it. The canvas ghost draws IN PLACE (`CanvasView.set_shape_ghost_in_place` — each replaced face's
ring at that face's own paint-order slot, opaque, true z-order, reusing the triangle list the
simple-ring check already computed, plus a thin outline and a dot per survivor). The panel hides the
amber selection outline AND the selected edges' pinned curve handles while open
(`CanvasView.set_selection_outline_hidden`) so the ghost's own preview reads clearly — both undone by
every close path (`SimplifyController.close`). The op-page trio became a QUARTET (a
QUINTET once Fit Canvas joined) routed through `editor_shell._close_op_pages` — which is why
`SubtractController.close`/`SimplifyController.close` must disarm the ghost (and, for Simplify, the outline hide) ONLY
while their own panel is visible, or the closer wipes state its sibling just armed. Full detail in
`.claude/docs/SIMPLIFY.md`.

**The one optimization entry point** (user rule, 2026-09-28): the SVG kind has no Merge/Weld/Simplify
of its own — an imported SVG is optimized only after conversion, with this button, the Filter panel
and Fit Canvas. The strength is sticky (the last APPLIED one, `SettingsKeys.UI_SIMPLIFY_STRENGTH`), so
a re-run after "Update Grid Asset" replaced the copy is open + Apply.

**A holed face is simplified ring by ring** (2026-10-10): one plan entry per ring (`"slot"`), the face and every survivor id kept, the pair of simplified rings re-validated (`_keep_rings_valid`) so no hole leaves the outer or crosses another.
