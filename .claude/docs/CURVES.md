# Curved edges

Everything about how an edge bows: the two control-point representations, how the user picks
between them, every Curve-mode gesture, and how curves read on canvas.

Read this when touching `documents/edge_data.gd`, `features/edit_tool.gd`'s `Mode.CURVE` paths,
`ui/curve_kind_panel.gd`, or `TopologyOps`' curve section.

---

## The two representations

An edge is straight by default, or bowed with a quadratic or cubic bezier. Control points are
stored as fractional grid-cell **offsets**, never absolute positions, so a curve rides along for
free when a vertex moves, mirrors, or scales — the same shared-vertex reason edges themselves
store no positions.

| `EdgeData.CurveKind` | handles | `cp1` | `cp2` |
|---|---|---|---|
| `STRAIGHT` | 1 (the chord midpoint, so there's always something to grab to start bending) | zero | zero |
| `QUAD` | 1 | offset from the chord midpoint `(pa+pb)/2` | unused |
| `CUBIC` | 2 | offset from endpoint `a` | offset from endpoint `b` |

Each handle "belongs" to the node it's nearest, Inkscape-style. `CUBIC` is the only kind that can
make an S-curve. `EdgeData.abs_controls()` is the single place that anchoring rule is encoded;
every other curve method (`sample`, `subdivide`, …) reads control points through it.

A straight edge serializes as the *absence* of the curve keys, so it costs nothing in the store.

### Multi-handle curves ("force" handles)

Each of `cp1`/`cp2` is a **slot** that can carry any number of extra offsets (`extra_cp1` /
`extra_cp2`, empty by default). The point actually fed to the bezier for a slot is the arithmetic
mean of its primary offset plus its extras (`effective_cp1`/`effective_cp2`) — mathematically
identical to averaging what each handle would draw alone, since a bezier is linear in its control
point. So a multi-handle edge is still an ordinary QUAD/CUBIC and still exports as exactly one
`Q`/`C`; there is no new curve type and no polyline flattening.

`handle_points()` exposes every individual handle for picking/dragging/drawing; only the blended
point feeds the curve. `_handle_layout()` is the one place that knows the flat-index ↔
`(slot, is_extra, extra_idx)` mapping, and `handle_points` / `handle_anchors` /
`set_control_from_world` / `add_extra_handle` / `remove_extra_handle` / `handle_is_extra` all read
it, so the ordering can never drift between them.

Extras are dropped, not split, by `subdivide()` — halving N averaged handles isn't well-defined.

---

## Converting between kinds

`EdgeData.set_kind_converted(pa, pb, kind)` is the user-facing switch. It moves the control points
so the drawn curve stays put:

- **QUAD → CUBIC** — exact degree elevation. With `Q` the quadratic's blended control point, each
  handle pulls ⅔ of the way from its own endpoint toward `Q`. Sampled points are unchanged.
- **CUBIC → QUAD** — least-squares degree reduction, `Q = (3(C1+C2) - (P0+P3))/4`. Necessarily
  approximate (a quadratic cannot be an S-curve); exact at the curve's own midpoint, worst
  deviation ~0.38 cells on a 4-deep bow across a 10-wide chord.
- **STRAIGHT → QUAD** — `cp1` stays zero, so the lone handle starts on the chord midpoint.
- **STRAIGHT → CUBIC** — handles at the ⅓ and ⅔ chord points. Deliberately **not** zero offsets,
  which would stack both handles exactly on the two vertices where `PICK_TOL` resolves the vertex
  first and they'd be unpickable.
- **→ STRAIGHT** — both offsets zeroed.

Every conversion **clears extra handles**: an extra is an offset from its slot's anchor, and every
conversion moves that anchor, so carrying one over would silently relocate it. Same call the
`continue_curve_to_neighbor` and `subdivide` paths already make.

A raw `curve` flip that leaves `cp1`/`cp2` untouched would reinterpret what `cp1` is an offset
*from* on a bent edge without moving it, so the curve would jump — kind changes always go through
`set_kind_converted`.

`TopologyOps` wraps it for selections: `set_edges_curve_kind(doc, ids, kind) -> int` (returns how
many actually changed), `common_curve_kind(doc, ids) -> int` (the shared kind, or -1 for empty or
mixed), and `any_edge_of_other_kind(doc, ids, kind) -> bool` (the read-only pre-check that lets a
caller skip `ctx.begin_change()`, which snapshots unconditionally).

---

## Picking a kind — the Curve panel

`ui/curve_kind_panel.gd` (`CurveKindPanel`) is an options strip of the bottom `ContextDock` (`CONTEXT_DOCK.md`),
visible only in Curve mode. One flow row — three pairs of icon buttons, then two checkboxes (it wraps on a narrow canvas):

| row | left | right |
|---|---|---|
| 1 | **Center** (QUAD) | **Ends** (CUBIC) — both radio-style, each filling half the row |
| 2 | **Mirror Ends** | **Match Vertices** (+ its `[N]` candidate badge) |
| 3 | **Copy Curve** | **Paste Curve** |
| 4-5 | **Snap Handle Angle** | **Snap Handle Grid** (one per line) |

**Every button is icon-only.** Each is a `RichTooltipButton` with a draw-only `_Icon` overlay child
(the same idiom `ReferencePanel`'s scale/move/crop row uses), and the naming the old text labels
carried moved into the rich hover tooltip — the panel floats over the artwork, so it stays small.
The `_Icon` tints itself from its parent's `disabled` / `button_pressed` state, which is why
`set_kind`/`_set_action_enabled` queue a redraw: `set_pressed_no_signal` and `disabled` fire no
signal to repaint on. There is **no title label** either — the panel is only ever on screen in
Curve mode, right next to the pressed Curve toolbar button.

There is deliberately **no Straight button**: right-clicking a curve already straightens it, so a
third button would only duplicate a gesture the user has. A straight edge shows neither button
pressed, the same way a mixed selection does.

One click on Center/Ends does two things (`CurveController._on_curve_kind_picked`):

1. **Converts the current edge selection** to that kind, via `set_edges_curve_kind`. With nothing
   selected this half is skipped.
2. **Becomes the sticky default** a freshly dragged bend settles into — `ctx.curve_default_kind`,
   persisted as `SettingsKeys.UI_CURVE_DEFAULT_KIND`.

The pressed button always reflects ground truth (`CurveController.sync_kind_panel`): the kind the selected
edges share, both up when they're mixed or straight, or the sticky default when nothing is
selected. Re-synced on selection change, model change, and mode switch.

### Mirror Ends

`CurveHandleGesture.mirror_to_other_end()` makes each selected CUBIC edge symmetric about its own
middle, by copying the **last-dragged** handle's bow onto the opposite endpoint reflected
(`EdgeData.mirror_slot` → `CurveEdgeOps.mirror_edge_curve_slots`). Only the component *along* the
chord is negated; the perpendicular one is copied as-is, so the result is a symmetric arc rather
than the S-curve that reflecting both would give.

The source slot comes from `CurveHandleGesture.last_bend_slot_for(sel)`: the slot whose handle was grabbed
most recently when that edge is still in the selection, else slot 0 (the `a` side). So "shape one
end, click Mirror" always reads as "copy what I just did across", and a selection the user hasn't
bent yet gets the predictable a → b direction.

Enabled only while the selection is entirely CUBIC — nothing else has a second slot to mirror onto,
which is also what makes the action read as belonging to the Ends option above it.

### Match Vertices

Next to Mirror Ends, "Match Vertices" copies a curve off some **other** edge of the document that
spans exactly the same two positions as the selected one (`features/curve_match.gd`, `CurveMatch`).

Coincident edges are routine and are never linked by topology: each shape owns its own vertices, so
a Layer Outline's boundary, a mirrored/duplicated layer landing back on its source, a Component Instance's
cloned geometry, and two shapes authored flush against each other all leave a second edge lying
exactly on top of the first — bending one left the other flat, with no way to say "bow like that
one". This is that way.

The match is purely positional (`Vector2.is_equal_approx` on both endpoints) and
orientation-agnostic: a coincident edge is normally stored a/b-reversed, since two adjacent shapes
walk their shared border in opposite directions. Control points are anchor-relative offsets and both
edges share those anchors exactly, so the copy is verbatim — only CUBIC's two endpoint-anchored
slots (and their extras) cross over when the orientation is reversed, the same swap
`mirror_edge_curves` needs; QUAD's lone chord-midpoint slot is the same point from either direction
and never swaps.

`CurveMatch.sources(doc, eid)` lists only **curved** candidates, id-sorted so the rotation is
stable: a straight coincident edge has no curve to match, and offering one would only be a second
way to straighten (right-click already does that).

**Runs across the whole edge selection** (`CurveMatch.apply_rotated`): every selected edge resolves
its own candidate list, and one with no coincident partner just sits the click out.

It was briefly scoped to a *single* selected edge, which made the button unreachable in the most
ordinary workflow there is — and that is exactly how it was reported broken. Picking a shape in
Shape mode selects **every** edge of it, and Curve mode's click-to-select is a no-op on an edge
that's already selected (`EditTool._select_target`'s `elif not ctx.selection.has(kind, id)`), so the
selection stayed multi-edge and the button stayed greyed out no matter which edge the user clicked.

The badge counts the **busiest** selected edge's candidates (`CurveMatch.max_source_count` →
`set_match_state`, read back by `match_badge()`), and each click advances one rotation step, wrapping
(`CurveController._curve_match_index`, reset by `_curve_match_count` whenever the edge selection
changes). Every edge wraps that step into its *own* list, so an edge with one candidate keeps
re-applying it while an edge with three alternates — they stay in step instead of one falling off
the end. The index advances even when nothing changed (the edges already carried those curves), so a
duplicate candidate is never a dead click, and `CurveMatch.would_change_any` is the read-only
pre-check that keeps such a no-op from pushing an undo step — same idiom as `any_edge_of_other_kind`
for the kind buttons. A whole selection matches in **one** undo step.

### Copy / Paste Curve

`features/curve_clipboard.gd` (`CurveClipboard`) — one session-scoped instance on the shell
(`CurveController._curve_clipboard`), never persisted and never per-document.

- **Copy** lifts the single selected edge's curve into the buffer. Read-only: nothing in the
  document changes, so it pushes no undo step.
- **Paste** stamps it onto *every* selected edge, one undo step, gated by
  `CurveClipboard.would_change`.

Unlike Match Vertices, Paste **retargets**: offsets are stored in the source edge's own local frame
(`u` along its chord, `v` perpendicular, both normalized by chord length) and rebuilt in each
target's frame, so the same bow lands proportional on a longer, shorter, or differently-angled edge
instead of comically over/undersized or pointing sideways — the same "scale by chord-length ratio"
reasoning `continue_curve_to_neighbor` applies to its tangent. The frame is direction-sensitive on
purpose: an edge stored back-to-front has a flipped `u` *and* `v`, so pasting onto the mirrored half
of a symmetric shape (whose loop walks the other way round) reproduces the bow mirrored. Copying a
STRAIGHT edge is allowed and stamps STRAIGHT; a degenerate zero-length chord has no frame, so copy
refuses and paste skips that target.

This pair **replaced the left toolbar's "Copy Curve" button** and its 4-direction
`DirectionPickerPopup` entirely. That button's action (`CurveEdgeOps.mirror_edge_curves` — copy each
keep-side edge's curve onto its already-existing mirrored counterpart) survives only as the four
`MIRROR_CURVE_*` shortcut actions, which ship unbound, so it is now keyboard-only and opt-in
(`ShapeOpsController.mirror_edge_curves`, still gated on Edge/Curve mode + 2 selected
edges). `ToolBar` no longer has `mirror_curve_menu_requested` / `set_mirror_curve_enabled` at all.

### How the default is applied

A STRAIGHT edge exposes exactly one handle, so a drag can only ever produce QUAD — CUBIC has no
slot-1 handle to grab until it already *is* cubic. Honouring a CUBIC default at grab time would
mean changing what the user is dragging mid-gesture. Instead `CurveHandleGesture.try_grab` records
the intent and `on_released` (and Esc's `cancel()`, which commits in place) applies it by degree-
elevating the QUAD the drag produced. The elevation is exact, so the released curve is pixel-
identical to what was on screen mid-drag — it just gains the two endpoint handles. It rides inside
the drag's own already-open undo step, so the gesture stays one undo.

The strip lane is shared with `DupScalePanel` (Dup Scale tool) and `GradientSnapPanel` (Gradient
tool) — all three are gated to a different active tool/mode, so only one is ever visible; the angle pickers sit at the strip row's right end.

### Handle angle snap

The first of the panel's two checkboxes, "Snap Handle Angle" (`ctx.curve_angle_snap`, opt-in —
default **off**) makes a bend-handle drag round its angle around its own anchor (the chord midpoint
for a QUAD's one handle, or `a`/`b` for a CUBIC's two) to a fixed increment, instead of the
decimal-grid rounding below.

The increment itself is `ctx.handle_angle_snap_deg` — shared with `GradientSnapPanel`'s
identically-named checkbox for the gradient direction handle (`.claude/docs/GRADIENTS.md`'s own
"Handle angle snap" section) — adjustable via the `ChainSelectAnglePanel` strip's **second**
gauge (`set_handle_angle_snap_deg`, 5°..90° in steps of 5°, default 15° to match the fixed step
gradient snap always used before it became adjustable). That gauge row
(`ChainSelectAnglePanel.set_handle_row_visible`) is shown only while the Gradient tool is active or
Edit tool is in Curve mode — the two contexts a Snap Handle Angle checkbox exists in — independent
of the panel's own long-standing top row (the chain-select corner-turn threshold), which keeps its
own separate visibility rule (Edge or Curve mode) and expand/collapse state.

Both `CurveHandleGesture.drag` (curve bend handles) and `GradientHandleTool._drag_handle` (the
gradient's p1 handle) round through the same `HandleAlign.snap_angle(origin, world, step_deg)`
helper — a dragged point's angle around `origin` rounds to the nearest multiple of `step_deg`,
preserving its distance from `origin`. When the snap fires, it replaces the decimal-grid rounding
*and* the magnet-align guide entirely (not layered on top of either) — an already-precise trig
position would otherwise fight both.

Because a STRAIGHT edge exposes only its chord-midpoint handle, turning this on doesn't change what
a fresh bend can be dragged into (still QUAD, same as `ctx.curve_default_kind`'s own promotion
path) — it only changes how that drag rounds. The two features compose freely: a CUBIC default plus
angle snap on gives a bend whose degree-elevation-on-release (see "Picking a kind" above) starts
from an already angle-snapped QUAD.

### Handle grid snap

The second checkbox, "Snap Handle Grid" (`ctx.curve_handle_decimal_grid`, **on** by default,
persisted as `SettingsKeys.UI_CURVE_HANDLE_DECIMAL_GRID`), rounds a dragged bend handle to the
nearest 0.1 cell. That rounding was unconditional before the checkbox existed — a curve handle's
exact grid alignment matters far less than a vertex's, so it was never opted into — and turning it
off is now the only way to place a handle at a genuinely free position.

It only governs the grid rounding: the magnet-align onto a neighbouring handle's x/y still applies
either way (it snaps onto real handles, not a grid), and Snap Handle Angle above still replaces both
entirely while it's on, which makes this checkbox moot in that state.

The gradient tool's own handle keeps rounding to 0.1 unconditionally — this checkbox is
curve-handle-only (`CurveHandleGesture.drag`), and `GradientHandleTool` has no counterpart.

---

## Curve mode gestures

Curve editing is a sub-mode of `EditTool` (`Mode.CURVE`), not a separate tool. Toolbar button or
key `5`. Handles are shown for the hovered edge, else the lone selected one
(`_curve_handle_target`), so they don't vanish while the cursor travels off the chord —
**plus, always, every selected edge** (`CurveHandleGesture.handle_pins` →
`CanvasView.set_curve_handle_pins`, a second id list drawn on top of the hover-driven one). The
pins are what keep a selected edge's handles on screen when the cursor wanders over some *other*
curve, which used to replace the single overlay edge and blank them mid-edit; they also refresh on
selection changes that no hover follows (`CurveHandleGesture.refresh_handles`, called from
`editor_shell._on_selection_changed` — Layers-panel select, Select All, Esc). The union is
`CanvasView.curve_handle_scope_ids()` (hovered first, deduped), which doubles as the press
hit-test scope for `_try_grab_handle`/`_try_remove_extra_handle`: any handle the user can see is
one they can drag or right-click off. `curve_handle_edge_id()` still returns just the primary —
`_try_add_extra_handle`'s Ctrl+click stays scoped to the edge actually under the cursor.
**Edge mode never shows or grabs a handle** — pressing at a handle's exact spot there just moves
the edge body.

`on_pressed` dispatch order:

1. **Alt+press** (any edit mode, and `SvgSelectTool`) is never a gesture on what is under the cursor: it
   skips every step below and starts the marquee, even over a shape or a handle (user rule, 2026-10-03).
   `EditTool._press(cell, additive, alt_held)`; a plain press still drops the selection, Shift keeps it,
   and Face mode's click-to-fill is skipped (`_box_forced`). This replaced the old Alt+click "continue
   the neighbour's curve" gesture — step 4 below (`continue_curve_to_neighbor`) now does that alone.
2. **Press on a handle** — starts the drag, and **selects that edge** (unless it's already part of
   the selection, so grabbing one handle of a multi-edge selection doesn't collapse it). Handles
   show for the merely *hovered* edge too, so without this a bend on an unselected edge left
   nothing selected: the handles vanished as soon as the cursor left the chord after release and
   the panel fell back to the default — it read as the bend deselecting the curve.
3. **Ctrl+click** an already-curved edge's body — `_try_add_extra_handle` adds a force handle at
   the nearest slot and immediately drags it, one undo.
4. **Plain click** a still-straight edge next to an already-bowed neighbour —
   `CurveEdgeOps.auto_fit_curve_from_neighbors` continues the bow with no extra input. One curved
   neighbour delegates to `continue_curve_to_neighbor` (→ QUAD); both endpoints curved → CUBIC with
   each slot fitted independently. Gated on the read-only `has_curved_neighbor` so a plain click
   that changes nothing costs no undo step.
5. Otherwise **select only** — Curve mode never drags the edge body.

Other gestures:

- **Right-click** on an extra handle removes just that handle; anywhere else it straightens the
  whole edge.
- **Double-click** chain-selects along the shape's boundary through "smooth" corners only (turn <
  `ctx.chain_select_angle_deg`, the `ChainSelectAnglePanel` gauge). The angle is read from the true
  tangent via `EdgeData.sample()`'s end pairs, not the chord, so a bow's real curvature decides it.
- **Key `Shift+0`** (bare `0` is Outline mode since 2026-10-07; both rebindable) cycles STRAIGHT → QUAD → CUBIC across the *whole* edge selection, converting as it
  goes. A mixed selection restarts at STRAIGHT, the one kind that means the same thing for every
  edge in it.
- **Middle-click** on an edge cycles that same STRAIGHT → QUAD → CUBIC sequence on **just the edge
  under the cursor** (`CurveHandleGesture.cycle_kind_at_cursor`, one undo step) — the pointer twin of
  key `0`. It deliberately ignores the selection and leaves it untouched, so retyping a neighbour
  mid-edit can't collapse a multi-edge selection; picking goes through the normal `_pick()`, so an
  instance's cloned geometry is out of reach here exactly as it is for hover/grab. Scoped to Curve
  mode: everywhere else middle-click keeps its canvas-wide "hide the shape under the cursor and the
  selection" meaning (`LAYERS_PANEL.md` "Canvas middle-click hides"; `editor_shell._on_canvas_middle_clicked`
  runs this first and falls through when it returns false), and an edge always sits next to a face,
  so a stray bend would be a surprising answer to a hide click. Alt+middle-click never cycles — it is
  the eyedrop everywhere. A middle-button *drag* still pans — the click only fires
  when the button came back up within `CanvasInput.MIDDLE_CLICK_MOVE_TOL`.
- **Handle drags snap to the nearest 0.1 cell** — on by default, and now switchable off via
  CurveKindPanel's "Snap Handle Grid" (`ctx.curve_handle_decimal_grid`); a handle's exact grid
  alignment matters far less than a vertex's, which is why it was unconditional for so long. They
  also magnet-snap x/y onto another handle of the same kind within the same shape
  (`HandleAlign.snap`, drawn by CanvasGuides' separate `paint_handle_alignment` overlay) —
  that half is unaffected by the checkbox. Turning on CurveKindPanel's "Snap Handle Angle"
  (`ctx.curve_angle_snap`, opt-in) replaces both of those with an angle snap around the handle's own
  anchor instead — see "Handle angle snap" above.

---

## On canvas

An edge has no outline of its own — every visible rim comes from a face's fill, a ribbon-shape
line, or a Layer Outline shape. `CanvasView.highlights.paint_one_edge` draws only the selection/hover highlight, so an
edge stays locatable while editing.

`CanvasHighlights.edge_color(e, selected)` picks it:

| state | colour |
|---|---|
| selected, CUBIC | `COLOR_EDGE_SELECTED_CUBIC` `ff7a2f` — its own deeper orange |
| selected, STRAIGHT/QUAD | `COLOR_EDGE_SELECTED` `ffb454` — the shared selection amber |
| hovered | `COLOR_EDGE_HOVER` `33e1ff` — one cyan for every kind, hover means one thing canvas-wide |

So the two curve approaches are distinguishable without opening the panel. Handle dots are
unaffected: `COLOR_CURVE_HANDLE` `ffe066` for a primary, `COLOR_CURVE_HANDLE_EXTRA` `c792ea` for an
extra. There is no per-handle hover state.

`AssetDocument.curved_faces` (Settings-seeded default + per-doc override, SettingsDialog checkbox,
**on** by default) bows a face's fill to match its boundary curves.

## Elsewhere

- **Circle and Capsule are not new primitives** — `ShapeTypes.unit_corners(CIRCLE)` literally
  returns the diamond's corners; the roundness is four real `CUBIC` boundary arcs with magic-kappa
  offsets (`circle_edge_curves`, `kappa = 4/3·tan(π/8) ≈ 0.5522847498`), applied through
  `add_polygon_shape`'s optional `edge_curves` param. Capsule reuses those same four entries
  unchanged — a quarter-arc offset depends only on angle and radius, and offsets are
  translation-invariant.
- **Mirror-curve shortcuts** (`CurveEdgeOps.mirror_edge_curves`) mirror curves across a ≥2-edge
  selection in Edge or Curve mode, via the four `MIRROR_CURVE_*` actions. Keyboard-only and unbound
  by default since the toolbar's Copy Curve trigger + popup were removed — see "Copy / Paste Curve".
- **A Line's chain edges are ordinary `EdgeData`** (`.claude/docs/LINES.md`) — ordinary boundary
  edges of an open chain instead of a closed loop, but otherwise identical, so every gesture on this
  page already works on them with zero special-casing: Curve mode bends a Line's segments,
  Match Vertices/Copy-Paste Curve/Mirror-curve shortcuts all apply unchanged.

## Tests

`curve_match_test.gd` covers the Match Vertices op (coincidence search, both orientations,
`would_change`) and `curve_clipboard_test.gd` the Copy/Paste buffer (frame round-trip, scaling,
rotation, reversed targets, degenerate chords); everything else has no dedicated `curve_*_test.gd`
— coverage lives in each owning module's suite:
`tests/unit/edge_data_test.gd` (the data model + conversions), `edit_tool_test.gd` (every gesture,
the sticky default, the cycle), `topology_ops_test.gd` (the multi-edge ops, mirror, continue,
auto-fit), `curve_kind_panel_test.gd`, `picker_test.gd` (handle hit-testing), `canvas_view_test.gd`
(highlight colour + curved-face sampling), `shape_types_test.gd` (circle/capsule arcs),
`svg_exporter_test.gd`, `face_boundary_sampler_test.gd`.
