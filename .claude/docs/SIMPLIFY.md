# Simplify Shapes

The grid toolbar's **Simplify** button: every selected shape loses the vertices whose detail a
curved edge can carry instead, previewed live on canvas with a Strength slider before Apply.

Files:

| file | role |
|---|---|
| `features/anchor_reduce.gd` | `AnchorReduce` — the greedy reducer, **shared with the SVG kind** |
| `features/shape_simplify.gd` | `ShapeSimplify` — the grid op: `plan()` / `apply()` / `refusal()` |
| `ui/shape_simplify_panel.gd` | `ShapeSimplifyPanel` — the fourth top-left overlay |
| `ui/canvas_view.gd` | `set_shape_ghost` / `_ghost_*` — the ghost, shared with Subtract |
| `ui/toolbar.gd` | the button, `simplify_toggled`, `set_simplify_enabled/_pressed` |
| `main/editor_shell.gd` | `_open_simplify` … `_on_simplify_apply_requested` |

Structurally this is **Subtract's twin** (`.claude/docs/SUBTRACT.md`): a pure `plan()` driving both
the ghost and the commit, a debounced re-plan, a persistent top-left panel, one undo step on Apply.
Everything below is where it deliberately differs.

---

## The defining choice: the loop is rewritten IN PLACE

Hull, Split and Subtract all **mint a replacement face and delete the original**. Simplify does not.

`AnchorReduce` keeps every surviving anchor's position **byte-exact** — it only deletes anchors and
rewrites the handles on the two segments adjacent to each deletion. So a survivor maps straight back
to the vertex id it came from, unmoved, and `apply()` can keep the face itself:

```
doc.faces.set_loop(fid, <the survivors' own vertex ids>)
```

That preserves for free everything a mint-and-delete has to hand-donate or deliberately drop: the
face id, `name`, side tags, `use_parent_name`, z-slot, layer, fill, gradient, stroke, pattern,
`tint_target`, `hidden`, `hole_of` / `part_of` links, and the live canvas selection and edit focus.

Two consequences worth stating plainly:

- **No vertex ever moves.** `snap_decimal`'s 0.1 grid is not involved at all — contrast
  `LayerBorder`'s 0.01 exception and `RingRefit.snap_anchors`, both of which exist only because
  those ops mint *new* anchor positions.
- **Eligibility is looser than Hull's.** Nothing is minted and nothing is deleted, so a Hole face
  and a compound `part_of` part are ordinary faces with their own loops and are fair game.
  `ShapeSimplify._is_target` refuses only: a loop under 4 vertices (already minimal), a Border
  (`border_of != -1` — its loop is index-parallel to its parent's), a Shape Component master or
  instance (an instance is rewritten from its master every tick), and a locked layer.

---

## `AnchorReduce`, and why not `BezierFit`

The reducer is `SvgSimplify`'s own Pass 3, factored out into `features/anchor_reduce.gd` so both
asset kinds share one implementation — the `RingRefit` / `SvgWeld._fit_ring` precedent.
`SvgSimplify._reduce_subpath` is now a thin wrapper that writes the result back onto its subpath;
`tests/unit/svg_simplify_test.gd` passing unchanged is the gate that the extraction was
behaviour-preserving.

It removes an anchor when one cubic can stand in for the two segments around it within `tol` of the
**original** artwork — never of the already-reduced curve, which is what stops error accumulating
across repeated removals. Each survivor's "evidence" (the dense original samples its segment now
stands in for) grows by concatenation as neighbours fold in.

**`BezierFit` (and therefore `RingRefit.fit_ring`) cannot do this job**, for two independent
reasons, and both are easy to rediscover the hard way:

1. Its **all-corner fast path** (`bezier_fit.gd:82`) returns the input byte-identical when every
   anchor turns more than 40°. A hand-authored grid polygon is exactly that shape, so a
   sample-and-refit Simplify would report "nothing changed" on the most ordinary input there is.
2. `_effective_tolerance` (`bezier_fit.gd:507`) **caps the caller's tolerance at 10% of the bbox
   diagonal**, so a "simplify harder" slider silently saturates.

`AnchorReduce` has neither. `BezierFit` is still the right tool where a flat boolean-output ring has
to become curves again (Subtract, Weld, LayerBorder) — it is the wrong one for reducing a shape that
is *already* the authored geometry.

### `seed_tangents` — the grid kind's whole reason for existing

`_best_fit` scales the handles it already has. A **straight** edge has none, so with zero handles a
straight run can only ever collapse to a straight chord: a 48-gon becomes a coarser polygon, never a
curve. Every grid shape is authored out of straight edges, so without a fix the feature would have
delivered the opposite of what it is for.

`AnchorReduce.reduce(..., seed_tangents)` replaces a zero handle with the **evidence's own end
tangent** at the classic chord/3 length, then lets the multiplier ladder scale it. Off is the SVG
kind and the historical behaviour, preserved exactly (pinned by
`test_without_seeding_a_straight_polygon_stays_straight`); on is the grid kind. Measured: a
straight-edged 48-gon reduces to **under 9 curved edges** at strength 60% while its area moves under
5%.

---

## Pinning is what makes vertex deletion safe

`ShapeSimplify._pinned_indices` marks a loop index whose vertex must survive whatever the tolerance
says:

| pinned when | why |
|---|---|
| `doc.faces.using_vertex(vid).size() > 1` | shared with another shape — dropping it tears a welded neighbour open |
| `not doc.lines.using_vertex(vid).is_empty()` | a Line's chain rides on the same vertex store (`LINES.md`) |
| `doc.edges.using_vertex(vid).size() > 2` | more than this loop's own two sides meet here |
| `doc.vertices.has_color(vid)` | an explicit per-vertex colour override (`VERTEX_COLORS.md`) would be silently lost |

This is not only a correctness nicety for the *result* — it is what lets `apply()` delete a dropped
vertex with **no orphan check anywhere**. By construction a droppable vertex belongs to this face
alone and carries exactly its own two incident edges, so those edges are unshared too.

A face whose every vertex is pinned simply produces no change and never enters the plan.

---

## Every minted loop must still be SIMPLE

The same hard invariant Subtract has (`SUBTRACT.md` "Every minted loop must be SIMPLE", CLAUDE.md
"Face polygons are tessellated and triangulated once"): a self-crossing loop is rejected by the
canvas's own ear clipping, so the shape loses its fill while its outline keeps drawing — and it
flickers back at some zoom levels, because the curve sample count decides whether the crossing
survives sampling.

Aggressive reduction across a thin neck is exactly how that happens, so `_plan_face` walks a
tolerance ladder (`RETRY_FRACTIONS` = 1.0, 0.5, 0.25) and accepts the first result whose sampled
ring passes `RingRefit.is_simple_ring` — **ear clipping itself**, the renderer's own criterion,
never a separate geometric test that could disagree with it. A face that fails every rung is left
untouched and counted in `refused`, which the panel warns about.

`RETRY_FRACTIONS` only ever **tightens**, so a rung that removed nothing guarantees every later rung
removes nothing either: the ladder breaks out immediately rather than running the reducer twice more
to reach the same answer, and — the bug this replaced — such a face is *not* a refusal. It simply
has no slack at this strength, and counting it as one made the panel warn "would self-cross" about
a plain square.

---

## A welded neighbour's edge is never hijacked

Dropping a vertex can make two survivors adjacent that are **already joined by an edge this face
does not own** — a welded neighbour's own side. `apply` resolves every new side through
`EdgeStore.find_between`, so it would hand back that neighbour's edge and bow it, silently
deforming a shape the user never selected and that no ghost ever showed.

Minting a second, coincident edge instead is no better: `find_between` returns the **first** id for
a pair, so every reader would keep resolving the neighbour's straight one while this face drew the
wrong boundary (the coincident-edge ambiguity `CurveMatch` exists to reconcile, `CURVES.md`). Both
survivors are pinned by definition, so no tearing-out can free the pair either.

So `_hijacks_a_foreign_edge` rejects the candidate and the ladder retries tighter — which usually
stops the run collapsing that far at all. The count lands in `blocked`, deliberately separate from
`refused` so the panel can name the real reason.

Two faces in the **same plan** are the other half of this: `apply` commits face by face, so a pair
one face is about to mint does not exist yet when the next is planned and `find_between` cannot see
it. `plan` therefore carries a `claimed` set of every new side an accepted face has reserved, and a
later face colliding with it is `blocked` too. Without that, two welded neighbours collapsing onto
the same new side each wrote their own bow onto one edge and whichever applied last won.

---

## The plan dictionary

`plan(doc, face_ids, strength)` is **pure** — no mutation, no history — and drives both the ghost
and Apply. Keys the panel and the shell read:

```
{"refusal", "strength", "tolerance", "changed",
 "faces": [{"fid", "keep", "source_size", "in_handles", "out_handles", "ring"}],
 "shapes", "before", "after", "curved", "straight", "pinned",
 "refused", "skipped_large", "borders_frozen",
 "rings", "colors", "hidden"}
```

- `keep` is **source loop indices**, ascending; `in_handles`/`out_handles` are parallel to `keep`,
  not to the loop.
- `source_size` is the loop length the plan was built against. `apply()` re-checks it per face and
  **rejects the whole plan** rather than partially applying if any face changed underneath —
  `SvgWeld.apply`'s rule.
- **A face whose loop does not shrink never enters `faces`.** That alone is the no-op guard, and it
  is what keeps an already-minimal shape from being rewritten for nothing (which would strip its
  edges' names and freeze its Border — see below).
- `rings`/`colors`/`hidden` are the ghost, built inside `plan()` rather than reassembled by the
  shell (the one place `_arm_simplify_ghost` is simpler than `_arm_subtract_preview`).

`MAX_ANCHORS` (2000) skips an enormous loop with a warning rather than running the reducer
unbounded: its evidence spans grow as anchors fold together, so the cost is O(n²)-shaped and the
plan re-runs on every debounced slider tick.

### The ghost and holes

A planned face that is itself a **cutting** Hole gets no ring of its own — its **parent** is drawn
instead, bridged (`SvgFlatten.bridged_polygon`) against the hole's new ring, and both are hidden. A
hole is transparent, so a ghost of one would paint nothing while the parent kept showing its old
cutout. Holes are looked up through the batched `TopologyOps.cutting_holes_by_parent`, once per
plan.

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

The panel is a copy of `ShapeSubtractPanel` — `_init()` not `_ready()` (the documented exception for
the top-left panels), the generation-guarded debounce including its tree-less synchronous fallback,
`anchor_top_left()`'s stylebox-minimum sizing, Apply disabled until `plan.changed`, and warning
labels **cleared** rather than merely hidden.

The slider reads a plain **Strength 0–100%**; the log map onto a real max-drift tolerance in cells
(`MIN_TOL` 0.01 … `MAX_TOL` 2.0) lives in `ShapeSimplify.tolerance_for`, not in the panel, so the
readout and the planner cannot disagree about what a strength means.

The toolbar button reuses `ToolButton.Glyph.DECIMAL_GRID` — the SVG column's own Simplify button
already carries it, same op, other asset kind — and is built outside `_add()` so it never joins the
exclusive tool `ButtonGroup`. **No new `ShortcutActions` id and no new `ToolBar.Btn` value**, the
Subtract precedent for an op driven by a selection, a slider and an Apply button.

### Second entry point: a Layer Border row's "Simplify"

Right-clicking a Layer Border shape's own Layers-panel row (`LAYER_BORDERS.md`) offers **Simplify**
(`layer_border_simplify_requested` → `editor_shell._on_layer_border_simplify_requested`). It is the
row's "Select Shape" (whole `part_of` compound, Shape mode) followed by `_open_simplify()` — the same
panel, ghost, Strength slider and one-undo-step Apply as the toolbar button, not a second path. A Layer
Border is an ordinary shape (`layer_border`, not `border_of`), so `_is_target` accepts it; a derived
Border row (`border_of`) has no such item because it is refused. Simplifying does not touch
`LayerData.border_width_px`; a later "Update Border" regenerates it and discards the simplification.

### The top-left corner is now a QUARTET (and, since Fit Canvas, a QUINTET — `FIT_CANVAS.md`)

Filter / Stroke / Subtract / Simplify are all user-**held** toggles sharing that corner, so exactly
one may be open. The hand-written 3×2 cross-close mesh would have become 4×3, so every opener now
funnels through **`editor_shell._close_top_left_overlays(keep)`** — also the one place
`_apply_document_kind` tears all four down.

That refactor came with one trap worth remembering: **the canvas ghost is ONE shared channel**
(`CanvasView._ghost_armed`, renamed from `_subtract_preview` for exactly this reason). Since
`_close_top_left_overlays` calls every closer, an unconditional `clear_shape_ghost()` inside
`_close_subtract`/`_close_simplify` would wipe the ghost the sibling panel had just armed — both
closers therefore disarm only while their own panel is actually visible. Pinned by
`test_opening_simplify_over_subtract_keeps_its_own_ghost_armed`.

---

## Known gaps

- **A Border on a simplified shape freezes.** `resync_borders` skips a Border whose loop size no
  longer matches its parent's, so it stops tracking — the same documented outcome
  `insert_vertex_on_edge` and `dissolve_vertex` already have (`BORDER_SHAPES.md`). The plan counts
  it in `borders_frozen` and the panel warns; re-deriving the Border was left out of v1.
- A **rewritten** edge's `name`, `hidden` flag and `extra_cp1/cp2` force handles are lost. An
  untouched one keeps all three.
- A Shape Component master is refused outright rather than remapped onto its instances.
- **Lines are not simplified.** `AnchorReduce` already handles an open subpath, but a Line is not in
  `SelectionModel.Kind.FACE`, so the gate, the plan and the ghost would each grow a second branch.
- The result is a *fit*, not the authored curve: re-simplifying an already-simplified shape drifts
  again, since each run measures against whatever is in the document now.
- **A hidden shape still gets a ghost.** `_is_target` gates on the layer's LOCK, not on visibility,
  so a selected-then-hidden shape previews as if it were showing. Subtract's `_is_target` has the
  same hole; fixing one without the other would leave the two siblings disagreeing.
- **Cost is linear but not free** — ~0.5 ms per anchor (`tools/bench_simplify.gd`), so the
  `MAX_ANCHORS` ceiling of 2000 is still about a second for one extreme face, and the budget is
  per-face rather than per-plan: a selection of many large shapes multiplies it. The debounce's
  generation guard means only the last tick of a slider drag actually runs.

---

## Performance

The reducer runs over **every selected face on every debounced slider tick**, so its cost against
loop size is the difference between a smooth drag and a freeze. `tools/bench_simplify.gd` is the
regression check — the shape of the curve matters more than any single number, because super-linear
growth is what makes a big import unusable.

`AnchorReduce`'s evidence grows by **concatenation** as anchors fold together, and `_max_deviation`
is `O(|evidence| × DENSE_STEPS)`, which made the whole reducer super-linear: a 2000-anchor loop
measured **21 seconds** per plan, and `MAX_ANCHORS` explicitly permitted exactly that. Three fixes,
now ~0.5 ms per anchor and flat across the whole range (24× at the top end):

- **`MAX_EVIDENCE` (128)** caps one segment's accumulated evidence by uniform stride, keeping both
  endpoints exact (`_best_fit`'s tangent seeding reads them). The cap is set against the
  *candidate's* own resolution, not the source's: a candidate is one cubic flattened to
  `DENSE_STEPS` segments, so it cannot express — nor be faulted for missing — finer detail. This is
  the fix that made the cost linear.
- **`_max_deviation` bails** once the running max passes the tolerance. Output-identical: the gate
  only ever accepts a candidate at or under it, so one already past can never win.
- **A failed candidate is not retried** until a neighbour moves (the `dirty` flags). Exactly
  output-preserving, and it stops every sweep after the first re-running the full ladder over every
  survivor just to reject it again.
