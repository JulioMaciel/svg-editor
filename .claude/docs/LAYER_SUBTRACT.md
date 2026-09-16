# Subtract Layers

The grid toolbar's third top-left persistent overlay (joining Filter and Stroke — see
`FILTER.md`/`STROKES.md`). Pick a cutter layer and a target layer in the floating panel; every
eligible face on the target layer has the cutter layer's whole area boolean-subtracted out of it,
previewed live on the canvas before Apply. A slider drops resulting regions too small to be worth
minting a shape for.

There was no general-purpose boolean op on the grid model before this — every prior Clipper use in
this codebase was internal and incidental (a stroke band, an SVG clip path, a same-colour SVG
weld). `SVG_ASSETS.md` even records "a true general-purpose boolean union … remains out of scope"
for the SVG kind. This is a grid-model-only, cut-only (not union) op.

## What it is, and what it deliberately is not

- **The cutter layer is never touched.** Only the target's faces are replaced.
- **Cut, not union.** `A − (B ∪ C) ≡ (A − B) − C`, so the cutter's own faces are never pre-unioned —
  the accumulator (`FaceStroke.difference`) already iterates pieces.
- **One target layer, one cutter layer**, each optionally folding its own direct sub-layers (one
  level, the only nesting `LayerData.parent_id` allows). Not a multi-layer op.
- **A curved target face is flattened**, not refused — Clipper has no bezier boolean, and refusing
  curved faces would refuse most real art. The panel reports how many faces this happens to.
- **A cutter fully enclosed in a target face becomes a real Hole** (`FaceData.hole_of`, see
  `HOLES.md`), not an even-odd fill trick.

## `features/layer_subtract.gd` — the plan/apply split

`LayerSubtract.plan(doc, cutter_layer, target_layer, min_area)` is **pure** — it never mutates
`doc` and pushes no history — and drives **both** the live preview and Apply, so what the canvas
shows and what Apply commits can never drift apart. This is `FaceStroke.resolve`'s canvas-vs-bake
guarantee, applied to a preview-vs-commit pair instead; the plan/apply split itself is
`SvgMerge.plan` + `SvgWeld.apply` ported to the grid model.

`plan()` returns `{refusal, cutter_layer, target_layer, min_area, faces, changed, flattened,
outers, holes, discarded, vanished}`. Each `faces[i]` is `{fid, outers: Array[PackedVector2Array],
holes: Array, curved: bool, vanished: bool}` — rings already CW-normalized, `snap_decimal`'d, and
thresholded.

**A face the cutter does not touch never enters `faces`** — that alone is the no-op guard, and it
is what keeps a curved target face the cutter misses from being pointlessly flattened or stripped
of its Border. `changed` is simply `not faces.is_empty()`.

`LayerSubtract.apply(doc, p)` re-resolves every `faces[i].fid` before minting anything; if any is
gone or its loop changed size, the **whole plan is rejected and nothing is mutated** —
`SvgWeld.apply`'s "reject the group rather than partially mutate" rule. This is why Apply always
re-runs `plan()` itself rather than trusting a cached one (see "Apply" below).

## Legality: one function, one reason string

`LayerSubtract.refusal(doc, cutter_layer, target_layer) -> String` is the *only* legality check —
called by `plan()`, re-checked by `apply()` (via `plan.refusal`), and shown verbatim in the panel.
Deliberately a reason **string**, not a bool: a two-picker op has to say *which* pick is wrong,
which a greyed-out button cannot — the deliberate deviation from `split_candidate_face`/
`hull_candidate_faces`, both of which gate a single selection-driven button.

Checked in order: not a grid doc → unknown layer → same layer twice → one layer is the other's
`parent_id` (the cut would eat the cutter's own siblings) → target layer locked → target has no
eligible faces → cutter has nothing to cut with. A **hidden** target is allowed (the "a filter
finds hidden faces too" convention, `FILTER.md`) — the panel shows a non-blocking hint instead.

`target_faces(doc, target_layer)` reuses `hull_candidate_faces`'s exact refusal set: a Border
(`border_of != -1`), a Hole (`hole_of != -1` — handled as its parent's own cut instead, see below),
a Shape Component master or instance. Each is either derived/seeded from another face or rewritten
every tick, so replacing it directly would immediately desync.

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
(`LayerSubtract._repair_enclosed_outers`) for the case that function returns 2+ outers with every
hole list empty: it nests the smaller ring into the larger one that contains it. Cheap (O(outers²)
point-in-polygon on a list that's almost always 1–3 long) and the difference between "a fully
enclosed cutter becomes a real hole" and "it silently becomes a second face stacked on top."

Every ring is normalized to CW-positive at mint time — **outers and holes alike**. A hole face's
stored loop is CW-positive like every other grid face; `SvgFlatten.bridged_polygon` and
`StrokeBoundarySampler` derive *relative* winding themselves, so storing a hole inverted would give
every reader of that loop the wrong answer for no gain.

### Turning an enclosed cutter into a real Hole

Per outer region, once its own outer face exists: mint fresh vertices
(`doc.vertices.add(snap_decimal(p))`, never `vertex_at_or_create` — a hole's corner can land on a
cell some other shape occupies), one edge per side, then `doc.faces.add(hole_loop, layer,
Color(parent_fill.r, parent_fill.g, parent_fill.b, 0.0))` — **alpha forced to 0 is load-bearing**,
it's what makes `TopologyOps.cutting_holes_by_parent` count it. Then `hole_of = new_outer_id`,
`name = "hole"`, and **no `place_behind`** — a Hole belongs on top, where `faces.add` already puts
it, the opposite of a Border. `add_hole`'s own sequence, minus the curve copy (a boolean result is
already flat, with no bow to copy from).

### Existing holes on the target

A target face's own **existing cutting holes** (`TopologyOps.cutting_holes_by_parent`, hoisted once
per `plan()` call — the batched-sweep rule) are folded into the cut set alongside the cutter's own
pieces, so a donut stays a donut: the old hole face dies with the target in `delete_shape`, and its
ring comes back out of the difference to be re-minted fresh. A **recolored** (non-cutting, opaque)
hole is left alone by the boolean op itself — it's not a target candidate (`hole_of != -1`) and its
polygon is never folded into the cut set — but it still rides away with its parent when the parent
is deleted, the same unconditional cascade any Border/Hole deletion in this app already has
(`delete_shape` takes every `hole_of`-linked face regardless of its own paint).

## The area threshold

- **Units: cells², absolute**, `GridFilter._face_area`'s own units. Slider span 0.1..1.0, step 0.1,
  default 0.1 (`LayerSubtract.MIN_AREA`/`MAX_AREA`/`AREA_STEP`/`DEFAULT_AREA`).
- **Applied per outer region, on its NET area** (its own area minus its own holes' area). Gross
  area would keep a large-but-hollow sliver, exactly the "quite small area" the slider exists to
  suppress.
- **Order matters: snap → dedupe → drop-degenerate → threshold.** Snapping can shrink a ring below
  the floor, so thresholding pre-snap would mint a shape whose real area is under the user's limit.
  Per ring: `snap_decimal` every point → drop consecutive (and wrap-around) near-duplicates at
  `DEDUPE_EPS` (half a decimal cell) → drop if `< 3` points or zero signed area → *then* compare net
  area against `min_area`.
- **Hole rings are exempt from the slider** — they only get the hard `MIN_HOLE_AREA` (0.01 cells²)
  degeneracy floor plus the same snap/dedupe/drop-degenerate steps. Dropping a small hole would
  *add* fill, the opposite of "ignore this region."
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
(`SvgFlatten.bridged_polygon`) ghost ring per planned region — the same draw-only keyhole a
committed holed face uses in `_draw_bridged_face_fill`, so preview and result look identical — and
hard-**skips** every real target face by id via `_subtract_hidden`, the exact app-only-per-face-id-
set precedent `_face_filter_dim` established (no document field, no undo entry, excluded from
export, cleared on document switch). A skip, not a dim: the ghost paints the replacement over the
same pixels, so dimming the original would show both at once. Drawn uncached
(`_draw_subtract_preview`, `_draw()`'s art pass), the same tradeoff `_draw_dup_scale_preview`
already accepts: one debounced whole-operation ghost rebuilt from scratch per tick, and these rings
have no face ids yet, so caching by id is impossible.

Cleared on: `CanvasView.set_document` (face ids restart per document), `_close_layer_subtract`,
`_cancel_live_sessions` (undo/redo replaces the document wholesale — every fid in the plan is
stale; the *panel* stays open, and `_after_model_change`'s own re-plan hook rebuilds a fresh ghost
against whatever document ends up restored), and `_apply_document_kind`.

## The panel — a third top-left overlay

`ui/layer_subtract_panel.gd`, `LayerSubtractPanel`, joins `GridFilterPanel` and `StrokePanel` as a
**mutually-exclusive trio** in the top-left corner. No other corner is free: bottom-left is the
tool-gated Dup Scale/Curve Kind/Gradient Snap trio plus the SVG Filter/Colors pair, top-right is
`ViewOptionsPanel`, bottom-right is `ChainSelectAnglePanel`. This panel is the same category as its
two neighbours on every axis that matters — grid-kind, toolbar-toggled, persistent, user-**held**
rather than tool-gated — so `STROKES.md`'s original two-way argument generalizes to three with no
new mechanism: each open path closes the other two. A second, independent reason to prefer
exclusion here: a Subtract ghost drawn under Filter's Isolate dim would be actively unreadable.

Two `OptionButton`s, not `MenuButton`s/`PopupMenu`s: an `OptionButton` is the one widget that
*displays its current choice*, the whole point of a panel holding two pinned picks. `LayerMenu.rows
(doc)` (split out of `LayerMenu.populate`, which is now a thin loop over it) supplies the identical
top-first, sub-layer-indented order the "Move to Layer" submenus already use, as plain data
(`{"id","label","depth"}`) rather than pointing at an `OptionButton`'s internal popup — that would
bypass its own selection bookkeeping.

Panel signals: `layers_changed` (immediate, no debounce — a discrete pick), `min_area_changed`
(debounced, `GridFilterPanel._schedule_update`'s exact generation-guarded idiom including the
synchronous fallback for a tree-less caller), `swap_requested`, `apply_requested`,
`cancel_requested`, `close_requested`. The report readout shows shape→region counts, hole/dropped/
removed clauses, a flatten-count warning (hidden when zero), and the refusal line verbatim — Apply
stays disabled until `plan.changed` is true.

## Shell wiring

`_open_layer_subtract()` closes Filter and Stroke, defaults the pickers to the topmost layer and
the one beneath it, and re-plans immediately. Deliberate deviation from `_open_grid_filter`: **no
`_tools.set_edit_mode(...)` call** — Subtract is scoped by its own two pickers, not by the
selection, so there is no mode to force. A single-layer document isn't blocked by a disabled
button; it opens and the panel explains itself ("Pick two different layers").

Every control (a picker change, the slider, Swap) funnels into one recompute path,
`_refresh_subtract_preview()`: re-run `plan()`, push the report into the panel, arm or clear the
ghost. `_after_model_change` re-syncs the pickers and re-plans while the panel is open (a layer
add/delete/rename, or an undo, may have moved the list) — the same hook, for the same reason,
`_refresh_grid_filter_stats` uses.

**Enablement is deliberately not gated on the selection or edit mode.** `_refresh_layer_subtract_enabled`
checks only "grid document, 2+ layers," called from `_refresh_for_document` and
`_after_model_change` — *not* `_on_selection_changed`/`_refresh_tool_ui`, since neither can change
the layer count (the reason Stroke's four-site refresh pattern exists — its own gate reads the
selection and the active mode — doesn't apply here). This is a deliberate deviation from the
Split/Hull/Stroke enablement pattern, not an oversight.

**ESC cancels, as the first arm of `_on_escape`'s cascade** — before the `_scale_armed` check —
because `_tools.cancel_active()` cannot see an armed Subtract preview: Subtract is not a tool.
Cancel closes the panel and disarms; it pushes nothing, since nothing was ever mutated.

**No new `ShortcutActions` id, no new `ToolBar.Btn` value.** The dispatch-coverage test only
requires every `ShortcutActions.order()` id to have a `_build_dispatch` entry; adding one for an op
driven entirely by two dropdowns and a slider would be five-plus touch points for no real gain —
`TOOL_DUP_SCALE`/`VIEW_GRADIENT_ANGLE_SNAP` already ship deliberately unbound for the milder version
of this reason. The toolbar button is built outside `_add()` (so it never joins the exclusive tool
`ButtonGroup`, matching Filter/Stroke), `ToolButton.Glyph.SUBTRACT` appended to the end of the enum.

## Apply

`_on_layer_subtract_apply_requested()` re-runs `plan()` itself rather than trusting the shell's
cached `_subtract_plan` — a slider drag can beat the panel's 0.1s debounce — and the precondition
check (`plan.changed`) runs **before** `_ctx.begin_change()`, which snapshots unconditionally, so a
no-op Apply leaves no dead undo step (CLAUDE.md "Every persisted document mutation is an undo
step"). Both rules are `_on_svg_weld_confirmed`'s own discipline. The panel closes and the preview
disarms **before** the mutation: `end_change()` fires `_after_model_change` synchronously, and its
own re-plan hook would otherwise rebuild a ghost over the geometry that was just committed.

The whole op — every touched face's replacement, every minted hole, every deleted original — sits
between one `begin_change()`/`end_change()` pair, so it is exactly one undo step regardless of how
many faces are touched (the `_on_hull_requested` precedent). The resulting outer faces are selected
afterward via `TopologyOps.shape_component` unioned per new face, then `_select_pasted` — the
"select the result" pattern `_on_hull_requested`/`_on_split_requested` use. Hole faces are
deliberately not selected: fresh vertices mean `shape_component` can't flood into them, the same
reason `_on_hull_requested` doesn't select a Border either.

## Known gaps

- **Curve loss is irreversible within the op.** Only Ctrl+Z recovers a bow; `plan.flattened` and
  the panel's warning are the whole mitigation. There is no flat-ring → `EdgeData.cp1`/`cp2` refit
  path in the grid model (only `SvgWeld`'s `BezierFit`, which targets `SvgSubpath`) — a TODO.
- **Vertex-count explosion on a curved target.** `FaceBoundarySampler.face_polygon`'s
  `CURVE_STEPS = 12` per edge means a bowed 8-gon becomes ~96 vertices+edges; across a many-faced
  target layer that's thousands of new elements in one undo step. Run `tools/bench_draw.gd` on a
  subtracted curved asset before trusting it at scale — see CLAUDE.md "the per-frame draw path must
  stay linear."
- **A target face's Border is lost, not re-derived.** `delete_shape` takes the Border with the face
  it was attached to; there is no "re-derive one Border for N successor regions" answer, matching
  `resync_borders`'s existing freeze on a loop-size change (`BORDER_SHAPES.md`). The user re-adds it.
- **A tiled pattern's UV origin may reseat per region** — `pattern_recipe`/`tint_target` copy
  verbatim onto every region, but a pattern's per-face UV anchor was never designed for "one face
  became three." Gradients don't have this problem: their axis points are world-space, so N regions
  share one continuous ramp.
- **`Picker` is unaware of the preview** — a click passes through the ghost to the suppressed real
  face underneath. Harmless: the plan derives from the two pickers, not the live selection, so a
  stray click during preview can't corrupt the pending op.
- **`grid → .svg` export still has no hole support** (`documents/svg_exporter.gd` writes one
  `<polygon>` per face) — a pre-existing `HOLES.md` gap this feature makes easier to hit, since it
  now mints holes from an ordinary editing action rather than only from "Add Hole."
