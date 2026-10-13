# Topology ops — stray-geometry cleanup, Split, Hull, Bridge, Grow

Standalone topology operations with no feature doc of their own. Moved verbatim from CLAUDE.md's
Standing decisions (2026-09-26); CLAUDE.md keeps a short invariant pointing here. Grow takes its main
shape from an explicit canvas pick (`TARGET_PICK.md`), and so do Hull (its paint donor) and Bridge (its keeper).

## Stray geometry (orphan edges/vertices)

**Stray geometry (orphan edges/vertices) is detected on open and on every model change, offered for
clean-up as an UNDOABLE step, and marked red in Vertex/Edge mode.** `OrphanScan.scan` (pure,
`features/orphan_scan.gd`, ~2ms on the biggest real asset) is the one definition: an edge is stray when
no face loop and no Line chain has its endpoint PAIR adjacent (by pair, never edge id — a same-pair
duplicate is kept), a vertex when no face/Line touches it and every edge on it is stray. Origin: the
pre-2026-09-20 `TopologyOps.delete_shape` deleted a (since-retired) Border's/(since-removed) Hole's FACES but not their fresh edges/
vertices (fixed — it now collects every cascaded face's boundary edges). Second source (fixed 2026-10-13): Delete on a FACE-only selection (Grid Filter, Face-mode box) — `EditCommandsController.delete_selected` now goes through `TopologyOps.delete_faces`, which also removes the boundary edges (holes included) no surviving face/Line uses and prunes the vertices. `editor_shell._adopt_document`
defers `_prompt_orphan_cleanup` (advisory `OrphanCleanupDialog`: only "Clear Up" edits — Keep/Esc/
outside-click leave the doc alone); Clear Up is `begin_change`+`OrphanScan.clear`+`end_change`, ONE
undo step, precondition-checked first so a clean doc pushes none. `_refresh_orphans` re-scans in
`_after_model_change`, which undo/redo also reach — so undoing the Clear Up brings the stray geometry
AND its marks back for a manual cleanup, and marks are never tied to the prompt having been shown.
`CanvasView._draw_orphans` paints them (`COLOR_ORPHAN`) only while `set_orphan_highlight_capable`
(Edit tool in Vertex/Edge mode, pushed from `_refresh_tool_ui`), ignoring the vertex View Option, edit
scope and layer visibility on purpose.

## Split

**Split cuts one shape into two along a straight chord; a shared predicate is the only way in.**
The default toolbar's Split button (Vertex mode, exactly 2 selected vertices) calls
`TopologyOps.split_face(doc, face_id, a, b)` — the only op that divides a face. Legality (`a`/`b`
both on the face's loop, non-adjacent both ways so both halves keep 3+ vertices,
not a Shape Component master/instance) lives in ONE function, `TopologyOps.split_candidate_face(doc,
a, b) -> int`, used by BOTH the toolbar's enablement refresh (`ShapeOpsController.refresh_enabled`)
and `split_face` itself — the button can never be enabled on a cut the op then refuses. The original
face id survives on the arc it already had (name, side tags, z-order all untouched, `a`/`b` stay
exactly the vertices selected); the new arc gets a fresh face directly behind it (`place_behind`)
inheriting fill/gradient/pattern/hidden/`part_of` but **not** name/side tags/`use_parent_name` —
copying those would immediately collide under the parent-name pattern (see below), so the new half
comes up plain and the user retags it. **The new half's own cut-line vertices are ALWAYS freshly
minted, never `a`/`b` reused** — same reasoning `add_border` always mints fresh vertices
rather than share a coincident one: the two halves must end up sharing NO vertex or edge, or
Shape-mode's click-select (`connected_component`, which floods through any shared vertex) would keep
treating them as one shape, and dragging one half's cut corner would drag the other's along with it.
The resulting two coincident-but-unlinked chord edges are an ordinary instance of the state
`CurveMatch` already exists to reconcile (`.claude/docs/CURVES.md`) — bending one half's cut line and
running Match Vertices copies it onto the other. `ShapeOpsController.split` selects both resulting shapes
afterward (`ToolContext.select_result` over each half's own `shape_component`), the same "select the result"
pattern `ShapeOpsController.make_shape` uses. An outlined shape splits like any other (the new half inherits the outline).

**A holed shape splits too (2026-10-10).** `split_hole_sides(doc, f, a, b)` sorts each hole ring: 0 = the half keeping the face id,
1 = the new half, -1 = the chord crosses or touches it (hole sampled along its real curve, tested against the straight
 chord, `HoleFit.RIM_EPS`). A -1 hole makes `split_candidate_face` return -1 and `split_face` refuse -- a cut never goes
through a hole (cutting one open is a different op, not built). The hole rings keep their vertex ids and go to their half via
`set_holes`; the chord's corners stay on the outer ring (a hole vertex is never a candidate).

## Hull

**Hull wraps the target and the selected shapes in one convex boundary, filling the gaps between them; a
shared predicate is the only way in.** The toolbar's Hull button (Face or Shape mode, a shape selected)
opens the shared `TargetPickPanel` (`TARGET_PICK.md`): select the shapes to wrap, press Pick, click the
shape whose PAINT the hull should take (the **target**; it is wrapped too and need not be selected), Apply.
That calls `TopologyOps.hull_faces(doc, target, others, delete_originals)`, which replaces every eligible
face with ONE new face whose loop is their convex hull (`Geometry2D.convex_hull`, normalized to this repo's
CW winding via `signed_area`). The legality is ONE function, `TopologyOps.hull_refusal(doc, target,
others) -> String` (a reason the panel shows verbatim, "" = runnable): the target exists and is hullable,
`TopologyOps.hull_candidate_faces` (real loop, not a Shape-Component master-or-instance, 2+
survivors) keeps at least one other, and the hull is not degenerate. An ineligible OTHER is skipped as it
always was (the panel counts the skipped ones); an ineligible TARGET refuses. `hull_faces` re-checks it, so
Apply can never run on a set the panel refused, and an all-collinear hull is now reported BEFORE Apply
instead of failing as -1 at the end. Every hull corner is a **freshly minted vertex** (never one of the
doomed originals' ids) — the originals are deleted outright via `TopologyOps.delete_parts` once the new
face and edges exist, so a compound member takes only itself (its
unselected siblings stay a compound). The **target** donates fill/gradient (cloned)/outline (user decision,
2026-10-03; before it the donor was implied, and in delete mode it was the LAST candidate in
`doc.faces.ids()`: insertion order, not paint order), and in delete mode the layer and z-slot too: the new
face is placed where the target sat (`place_behind`). Name/side tags are deliberately NOT inherited from
anyone — collapsing several shapes' tags has no single right answer, and copying the target's would collide
under the parent-name pattern the moment a sibling shares its layer. A hull side that exactly retraces one
candidate's own boundary edge (both endpoints survive as adjacent hull corners) copies that edge's curve
across (`_copy_edge_curve`, the same helper `split_face` uses) **only when it bows OUTWARD** of the straight
hull (`_hull_edge_bows_outward`, a one-point midpoint-vs-polygon probe) — so two circles hull into a true
round-ended capsule (both of a circle's near-swallowed-corner arcs survive since its OTHER two corners keep
both their adjacent boundary edges), while an inward bow between two surviving hull corners is deliberately
clipped to a straight chord rather than carving a bite out of what must stay convex.

**The delete mode is ONE state with two controls** (user decision, 2026-09-29, the sticky right-click, now
also the panel's "Delete the originals" checkbox since 2026-10-03; Settings `UI_HULL_DELETES`, app-only,
never an undo step). It flips Hull between replacing the originals and keeping them, and the glyph shows it:
the delete variant hollows the dots. The default stays Hull's original replace. The right-click works on a
disabled button; the shared wiring is `ToolBar._wire_right_click_mode`; both controls go through
`TargetOpController.set_hull_delete`. Legality is the same in both modes.

In keep mode (`hull_faces(..., delete_originals = false)`) nothing is deleted, and the hull becomes a
BACKDROP. It takes the layer and slot of the BACKMOST candidate (true paint order, `TopologyOps.paint_rank`)
and sits directly behind it, so every original still shows on top and only the gaps between them fill; only
the PAINT comes from the target. The target's own slot (the delete mode's rule) could bury every original
behind it. The hull's vertices are fresh as ever, so the originals stay separate shapes.

Logged `[hull] open sel=N`, `target fN`, `close` / `cancel`, `[hull] K faces -> fNEW mode=keep|delete` /
`refused: <reason>` (verbose `in=`, `paint=` the target) and a mode flip `[hull] mode=keep|delete`. Tests:
`topology_ops_test.gd` (target paint/outline/slot/layer in both modes, `hull_refusal`), `target_ops_test.gd`,
and the shell/toolbar cases in `editor_shell_test.gd` and `toolbar_test.gd`.
## Bridge

**Bridge joins two shapes into one across the gap between them: the reverse of Split** (user decision,
2026-09-29). Vertex mode, the Bridge button after Hull: the user picks the gap's 2 corner vertices on each
of the 2 shapes (4 in all). `ShapeBridge` (`features/shape_bridge.gd`) deletes each shape's edges between
its two corners that face the gap, adds two straight bridge edges across it, and splices the two loops
into one. The result is exact: no vertex moves, nothing is minted or refit, and every kept edge keeps its
curve.

**Why not Hull, or a Hull parameter.** The case that prompted it was `untitled_svg_grid` `f366` (a banner
with a concave curved top) plus `f194`, a small triangle beside its top-right corner with a thin wedge
between them. Hull's result is convex, and the triangle sits higher than the body's corner, so every
convex rule runs its top side from the body's far-left corner to the triangle. That includes a "local
hull" walking tangents out from the closest approach. The result flattens the whole concave top. A
concavity/closing parameter can't tell the space BETWEEN two shapes from a concavity OF one shape either:
it would also fill the body's own top-left slits and polygonize the curves. The gap is defined by the
user's corners, never inferred. An automatic Shape-mode variant (a sticky "max gap" plus ghost preview)
was offered and deferred; it would reuse the same splice.

**Which shape keeps is picked** (user decision, 2026-10-03, `TARGET_PICK.md`). Vertex mode, press Bridge:
the shared `TargetPickPanel` opens ("Keeps" / "Joins"), the 4 corners stay selected, press Pick and click
the shape that keeps its name, paint and paint-order slot, Apply. The target must be one of the two shapes.

**One plan, one predicate.** `ShapeBridge.plan(doc, vids, keep)` is the legality predicate AND the plan the
op runs (`TargetOps.plan` feeds it to the panel's report and to Apply); `apply(doc, plan)` does nothing on a
refused plan. The toolbar gate is the cheap structural half, `ShapeBridge.pair(doc, vids)` (it used to run
the whole plan on every selection change). Every geometric refusal below is SYMMETRIC in the two shapes, so
who keeps never changes whether a bridge is legal; with no target yet (`keep == -1`) `plan` runs against the
backmost shape and comes back `provisional`, so a real refusal is on screen before anything is picked, and
`apply` refuses a provisional plan. The refusals are checked in this order:
- Not exactly 4 vertices (`pair`).
- A vertex not on exactly one face (`pair`).
- Not 2 picks on each of 2 faces (`pair`).
- A Shape Component master/instance or a Component layer tree, a compound
  member (`part_of` or parts; v1), or a locked layer. A HOLED shape is fine (2026-10-10): the corners are outer-ring
  vertices (a hole-ring corner is not on the outer, so `plan` refuses it), the overlap test reads outer polygons, and
  `apply` hands the absorbed shape's hole rings to the keeper (`set_holes`, their edges moved to the keeper's layer).
  Joining an island to a hole's rim is deferred (`TODO.md`).
- `keep` is not one of the two shapes.
- Overlapping faces (native `Geometry2D.intersect_polygons`).
- No valid arc choice.
- Doomed geometry shared with anything else: a Line along a doomed edge, or a doomed vertex with a third
  edge, a Line, a per-vertex colour or another face. This is `CompoundMerge._safe_to_rewrite`'s guard.

**Arc choice.** The second loop is walked the way the first winds. Each shape then gives up one of its two
arcs between its corners (2×2 combos). The merged loop is A's kept path (arc end → arc start, forward),
then B's the same way. The bridges are arcA.start→arcB.end and arcB.start→arcA.end, which is
`CompoundMerge._try_merge`'s splice. A combo counts only if all of these hold:
- No two loop vertices share a position (a zero-length bridge or a pinch is not one ring).
- The merged ring and the gap ring (both arcs plus the bridges) are simple (`RingRefit.is_simple_ring`).
- The merged ring winds like A.
- area(merged) = area(A) + area(B) + area(gap) within `AREA_TOL`, with a real gap.

All sides are sampled through `FaceBoundarySampler.side`; a bridge has no edge yet, so it samples
straight. Of the valid combos the smallest gap wins, so non-adjacent corners drop the arc facing the gap,
not the long way round.

**The picked shape keeps.** It keeps its id, name, tags, paint and z-slot; the other face is removed, its
kept sides join the loop (moved onto the keeper's layer) and its vertex ids survive. Until 2026-10-03 the
BACKMOST (true paint order: layer order, then z-slot) always kept, on purpose: in the motivating asset the
body sits at slot 61 and the triangle at 144, with the body's detail shapes painted between. A front keeper
lifts the merged shape to the front slot and can cover those in-between shapes, while the back slot only
sinks the small piece. The pick makes that the user's call (the panel hint says the keeper keeps its
paint-order slot); the backmost is still what a provisional plan assumes. Name and tags come from the keeper
alone.

Logged `[bridge] open sel=N` (the corners), `target fN`, `close` / `cancel`, then on Apply
`[bridge] fKEEP+fGONE -> fKEEP gap=<cells²>` / `refused: <reason>` (verbose `v=`). One undo step; the refusal
is checked before `begin_change` and keeps the panel open. Tests: `tests/unit/shape_bridge_test.gd` (includes
the banner + triangle case as stored, either shape keeping, provisional plans, refusals independent of who
keeps), `target_ops_test.gd` and the shell/toolbar cases.

## Grow

**Grow makes the TARGET shape cover every selected shape linked to it** (user decision, 2026-09-29; the
target is picked on the canvas since 2026-10-03, `TARGET_PICK.md`). Linked means sharing a vertex id, the
link `connected_component` floods through, OR sitting on a vertex at the same position (twins, below; user
decision 2026-10-01). A chain counts: C may touch only B, and B the target. Face or Shape mode, the Grow
button after Bridge opens the shared `TargetPickPanel`. `ShapeGrow` (`features/shape_grow.gd`) rewrites the
keeper's loop to the union's outline. It keeps its id, name, tags, paint, layer and z-slot. No vertex is
minted or moved and every edge keeps its curve; the only new edges are the junction copies below.

**The target keeps, picked on the canvas** (user decision, 2026-10-03, replacing 2026-10-01's "always the
first item selected is the one to grow", which nothing on screen ever showed). Select the shapes it grows
over, press Grow, press Pick, click the target, Apply. The target starts empty on every open, need not be
selected, and is outlined green; the selection is the OTHER shapes. `TargetOps.plan` passes
`[target] + others` to `ShapeGrow.plan`, whose first shape was always the keeper, so the pure planner did not
change. `SelectionModel.face_anchor()` stays, but only seeds the Layers panel's edit focus now. The
id-order keeper that once deleted the shape the user had clicked (review, 2026-09-29) cannot happen: nothing
is implied. The keeper is chosen by the user, not by paint order: in keep mode the keeper may land in
front of the others
and hide them, which is what was asked. A keeper wholly inside the others (the middle of a grid) still takes
the outline; the walk just starts elsewhere.

**Topological, not a boolean.** Every loop is walked the way the keeper winds. A side that one shape walks
one way and another walks the other way is a seam and drops out. The sides left must form ONE cycle.
This is exact because the seam's two ends are already vertices of both shapes; a real boolean would
have to mint junctions and refit curves.

**Twins: shapes that meet by position** (2026-10-01). A flush Subtract neighbour (the cutter keeps its
own ids and the cut shape is re-minted on fresh ones, at exact junctions), a Split's other half and any
two shapes authored flush meet on vertices at the SAME position with different ids (`CURVES.md` Match
Vertices, `SeamTwins`). `_canonical_ids` makes one position one vertex for the plan: the keeper's own id
wins a position it holds (so its loop keeps its ids), else the first shape's in selection order. Positions
are matched exactly, like every twin in the model; a cut is minted once for both sides. Everything above
then runs on those ids unchanged, with four additions:
- **A seam must be one curve.** Two sides over the same two positions that are not the same edge must
  agree on both cubic controls (`SeamTwins.same_curve_reversed`, shared with `CompoundMerge`), else it is
  a gap or an overlap and the plan refuses ("meet along different curves").
- **Junction copies.** A loop side whose shape walks it between other ids than the loop's (a twin stands
  in for one end) needs an edge between the loop's two vertices: `plan.mint` lists them, `apply` copies the
  shape's own edge (curve, extra handles and all, same a/b order so the offsets copy verbatim) onto the
  keeper's layer. Two per piece of art at most, one where a piece touches the body at both ends of its
  free side. The ring is sampled through the source edge until it exists
  (`FaceBoundarySampler.loop_polygon`'s `via`). An edge already joining the two vertices refuses the plan.
- **The keeper's own sides that drop out are cleaned up** (`_drop_strays`): after `set_loop`, each of its
  old sides no face or Line runs along goes (`TopologyOps.delete_edge`, which prunes vertices it
  orphans). With shared ids a neighbour still owns the seam edge, so nothing is dropped and this is a no-op;
  with twins only the keeper owned its copy of the seam.
- **A shape may not touch itself**: two of one shape's own vertices at one position can't be told apart
  once a position is a vertex ("touches itself").

Measured on the converted robe that prompted this (maga5.5: the body f374 plus four flush pieces cut from
it): 19 exact twin groups, 15 seam sides, each pair of controls identical; Grow keeps the body's id and
covers exactly the sum of the five areas, in both modes and whichever shape is picked first; plan ~3 ms.

**Compounds** (user report, 2026-10-10: the head of maga5.5, a primary + 2 parts left by hole splitting). Grow takes
SHAPES, so a compound counts with every outline (`pieces` in `ShapeGrow.plan`): a part given stands for its primary
(`_shapes`), the link test and the seam/outline walk run over all the outlines (the parts' seams with each other cancel
like any seam), and refusals name the shape (`compound_primary`), never a part. **The keeper's own parts are absorbed in
BOTH modes** (`plan.absorb`; the new loop covers them, so keeping them would overlap it): they are deleted with
`delete_parts` and the keeper ends as a plain shape. A compound among the OTHERS stays whole (keep) or goes whole
(delete). `plan.others` lists SHAPES (primaries), which is what the panel counts. A Line along a seam an absorbed part
owns refuses, in either mode. A selected shape that touches nothing (floating over another one, no shared
vertex or position) is refused as unlinked, which is the right answer: deselect it. The pick resolves a click on a part to
the primary (`editor_shell._on_canvas_face_picked`, `TARGET_PICK.md`).

**Right-click is a sticky mode** (Settings `UI_GROW_DELETES`, app-only, never an undo step). It flips the
button between "keep the others" and "also delete the others", and the glyph shows it: in the delete
mode the square being grown over is drawn dashed. The right-click works on a disabled button, so the mode
can be armed before anything is selected. Since 2026-10-03 the panel carries the same mode as a visible
"Also delete the others" checkbox: ONE state (`TargetOpController.set_grow_delete`), two controls, kept in sync.
- **Keep mode:** the others stay exactly as they were. They still own the seam edges, so nothing strays.
  All the shapes must share the keeper's layer: the keeper's outline runs over the others' own edges,
  and on another layer a later `delete_layer` / move-to-layer would take them from under it.
- **Delete mode:** `TopologyOps.delete_parts(others)`. That takes every edge of theirs no face owns any
  more (the seam, and with twins the original of each side the keeper now runs over by copy), and every
  vertex left unused (one a Line still uses stays). The whole outline then moves onto the keeper's layer
  (`TopologyOps.move_loop_edges_to_layer`, shared with Bridge). A Line running along an edge that goes
  refuses it; the keeper's own twin seam edge is not one (it stays with its Line).

**One plan, one predicate.** `ShapeGrow.plan(doc, fids, delete_others)` is both the legality predicate and
the plan the op runs: `TargetOps.plan` wraps it, and that one plan feeds the panel's report AND Apply
(`TargetOpController.apply`). The toolbar gate (`TargetOpController.refresh_enabled`) is coarse now, Face or Shape mode
with a shape selected, because the real legality needs a target; the refusal shows in the panel. The mode is
part of the plan, since the two modes refuse different selections. `apply(doc, plan)` does nothing on a
refused plan. The refusals are checked in this order, cheap and local first:
- A grid asset, 2+ faces, each existing. (`TargetOps` answers a missing target or missing others first, as
  guidance: "Pick the shape that grows", "Select the shapes it grows over".)
- Every face reachable from the target through a shared vertex id or position. The user's own gate: an
  unlinked pick keeps Apply off, with the reason in the panel. Checked before the whole-store sweeps below. A vertex lying on the
  MIDDLE of another shape's side (a T-junction, no vertex there) is not a link: Grow never splits a side
  and mints nothing on one, so such shapes stay unlinked until a vertex is added at that point.
- Each outline of each shape eligible (`TopologyOps.plain_shape_refusal`, shared with Bridge, with
  `allow_compound` for Grow): a loop of 3+, not in a Component, not on a locked layer. Keep mode: on the
  keeper's layer. A compound is NOT refused (see "Compounds" below).
- No shape touches itself (two of its own vertices at one position).
- No directed side twice: the shapes overlap. This also refuses growing again over a keep-mode result.
- A seam is one curve (twins only; the same edge is trivially one).
- No vertex with two outgoing sides: a pinch, for example two shapes touching only at a corner.
- The sides left close into cycles (2026-10-10): the one winding like the keeper is the outline, every other is a HOLE of the grown
  shape (`plan.holes`; a gap the shapes enclose, or a hole one of them already had). Two outline-winding cycles = "falls apart"; a hole
  must be simple, inside the outline and clear of the others (`HoleFit.rings_fit`).
- A loop side that needs a copy has an edge to copy, and none already joins its two vertices.
- Delete mode: no Line along an edge that goes with the others (their seam edges and the original of each
  copied side).
- No two shapes overlap (native `Geometry2D.intersect_polygons`, bbox-prefiltered). Sharing a seam says
  nothing about the rest of two shapes. The union's area can't tell either: with the seams cancelled it
  always equals the sum (review fix, 2026-09-29; the first version relied on it and accepted a shape
  reaching into its neighbour).
- The outline has no repeated position and passes `RingRefit.is_simple_ring`.

Logged `[grow] open sel=N`, `[grow] target fN`, `[grow] close` / `cancel`, then on Apply
`[grow] fKEEP <- N faces mode=keep|delete seams=S` / `refused: <reason>` (verbose `in=`, the shapes grown
over, and `minted=` the junction copies; 0 means every shape shared its vertices), and a mode flip (the
right-click or the checkbox) `[grow] mode=keep|delete`. One undo step; the refusal is checked before
`begin_change` and keeps the panel open. Tests: `tests/unit/shape_grow_test.gd` (the twin cases are its
second half, including a real Subtract round trip), `target_ops_test.gd` (what the target layer adds),
`target_pick_*_test.gd`, the canvas pick-mode cases in `canvas_view_test.gd`, plus the shell/toolbar cases in
`editor_shell_test.gd` and `toolbar_test.gd`, `SeamTwins.same_curve_reversed` in `seam_twins_test.gd` and
`loop_polygon`'s `via` in `face_boundary_sampler_test.gd`.

## Rings (holes, 2026-10-10)

A face can carry hole rings (`FaceData.holes`). Every op here that walks a face's boundary walks `rings()`, not `loop`; the per-op cascade table is in `HOLES.md` "Cascades". Ops that cannot keep holes refuse via `TopologyOps.holed_refusal`.
