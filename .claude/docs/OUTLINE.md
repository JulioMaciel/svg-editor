# Outline — one feature for "a rim around art"

Per-feature deep-dive doc. **Read it before touching the Outline page, `OutlineSource`, `OutlineMint`,
`OutlineSilhouette` or Expand to Shapes.** The two halves keep their own docs: `SHAPE_OUTLINES.md` (the live outline — a
face PROPERTY) and `LAYER_OUTLINES.md` (the generated Layer Outline).

## Why it exists

Three features used to paint "a rim around art" and overlapped: the face **Stroke**, the per-shape **Border**
(a derived live-linked face one cell out, `border_of`) and the **Layer Border** (a generated silhouette of a layer).
The Outline merge (2026-10-06, user-approved) kept the best of each, and the one-term rename (2026-10-07) gave all of it
the single word **Outline**:

| | What it is now |
|---|---|
| face **Stroke** -> **Outline** (Shape face) | live, a face property, `FaceOutline.resolve`; width in **export pixels**; true round corners |
| per-shape **Border** | **retired** into the live outline (Add Outline = an OUTSIDE band); a one-time migration turned the 11 stored ones into ordinary shapes |
| **Layer Border** -> **Layer Outline** (Layer face) | generated, `LayerOutline.plan` / `apply`; its settings page is today's dock page, the Outline's Layer face |

## Glossary — one word, "Outline"

"Border" and "stroke" are gone from the grid kind (user request, 2026-10-07: "unify everything to be called a single term"):

| Say | Means | Code |
|---|---|---|
| **Outline** (shape outline) | a live painted band along a face's / Line's own boundary — a face PROPERTY | `FaceData.outline_*`, `FaceOutline`, `CompoundOutline`, `OutlineEditSession`, `ShapeOutlinePanel`, `SHAPE_OUTLINES.md` |
| **Layer Outline** | the generated silhouette rim of a layer, one shape per separate piece | `LayerOutline`, `OutlineRecipe`, `LayerData.outline`, `LayerOutlinePanel`, `FaceData.layer_outline*`, `LAYER_OUTLINES.md` |
| **Selection outline** | the same generator on the current selection, minted once as ordinary shapes | `OutlineSilhouette`, Wrap = Selection |
| **piece / part** | a closed loop of a compound shape (what older text called an "outline" of a compound) | `FaceData.part_of`, `TopologyOps.delete_parts`, "N piece(s)" in reports |
| **Inner Edge** | the gradient kind that ramps toward a shape's boundary — a fill ramp, not an outline | `FaceGradient.Kind.INNER_EDGE`, `InnerEdgeGradientBaker` |

The **SVG kind keeps SVG's own vocabulary** — `SvgNode.stroke*`, `SvgFlatten._append_stroke`, `SvgToGrid._emit_stroke`, the
SVG panels and `SVG_ASSETS.md` say "stroke" because they mirror the SVG format; only `SvgToGrid`'s calls into the grid
model (`FaceData.outline_*`, `FaceOutline`) use the new word. The per-shape Border is retired history (`face_data_test`
pins its retired keys as ignored); a plain English "border" (a shared seam, Godot theme borders, `fix_alpha_border`) is
unrelated. Stored data: FORMAT 57 renamed the Layer Border keys and generated shape names (`border`, `border_2`,
`border_ring_2` became `outline`, `outline_2`, `outline_ring_2`), 58 the face/Line `stroke_*` keys (no stored data carried them).
Shortcut ids `layer_border` / `sel_stroke` became `layer_outline` / `sel_outline` and the sticky settings keys `stroke_default_*`
became `outline_default_*` (2026-10-06/07): the user's own `settings.cfg` was renamed once by hand, no conversion in code; the old
cell-valued `stroke_default_width_milli` / `line_default_width_milli` keys were dropped (the "No legacy code" rule, CLAUDE.md).

## One pipeline, several sources

Everything generated goes through the same four steps, so a preview, a commit and a refusal cannot drift:

1. **`OutlineSource`** (`features/outline_source.gd`) — what is wrapped: `of_layer(id)` (a layer family, the recipe's
   source toggles deciding what counts) or `of_faces(doc, face_ids, line_ids, whole_shapes)` (an explicit set, held
   back to front by `TopologyOps.paint_rank`, the backmost as the `anchor`; hidden / degenerate / Layer Outline faces
   dropped; the per-shape exclusion ignored — an explicit selection is an explicit request). It only dispatches;
   what counts as art stays in `OutlineContent` (`is_art_face`, `is_content_face`, `collect`, `collect_faces`).
2. **`LayerOutline.plan_source(doc, source, recipe, clamp)`** — pure: the union of the art, the recipe's merge and
   minimum-piece reshapes, then each ring grown, gap-filtered, split into hole-free pieces and refit
   (`plan_regions`). `LayerOutline.plan(doc, layer, recipe)` is its one-line layer entry. `clamp = false` skips the
   recipe's `normalized()` (Expand needs exact widths; the recipe clamps 0.25–32 px).
3. **`OutlineMint.mint_ring`** (`features/outline_mint.gd`) — mints one ring's regions as shapes on fresh vertices
   (a compound per gap-split piece, names deduped). Flagging (`layer_outline`, `layer_outline_ring`), stacking and
   what is deleted first are the caller's: `LayerOutline.apply` (back of the layer) and `OutlineSilhouette.apply`
   (directly behind the anchor).
4. The ghost / commit: one `plan` drives both.

The generator works below the 0.1 grid — every ring snaps to 0.01 cells (`LayerOutline.SNAP_PER_CELL`); see
`MOVE_LANDING.md` for the standing exception.

## Width in pixels

A face's `outline_width` stays **grid cells** (`scale_whole_document` keeps an outline's export-px width invariant), but
the Outline page's width spin shows and takes **export pixels** (`ShapeOutlinePanel.set_px_per_cell`; the signals still
emit cells). The sticky defaults (`ToolContext.outline_default_width_px` / `line_default_width_px`, factory 5 px, the
Layer Outline's own default) are pixels too, converted at use by `ToolContext.px_to_cells`. Details in `SHAPE_OUTLINES.md`.

## True round corners

`FaceOutline` refines a ROUND join's arcs (`FaceOutline._detail`, the Layer Outline's own fit-tolerance rule at its
default Smoothness, through `RegionBool.offset_polygon` / `offset_polyline`), so a thin round-cornered outline is a
true arc instead of Clipper's one-segment chamfer. MITER and BEVEL are byte-identical to the plain call.
`AtlasManifest.VERSION` is 14 for it. Details in `SHAPE_OUTLINES.md` "True round corners".

## The selection silhouette — `OutlineSilhouette`

A ONE-SHOT outline of an explicit set of shapes (`OutlineSource.of_faces`): the generated silhouette — the art grown by
the recipe's rings — minted as ordinary solid shapes **directly behind the backmost shape** (`FaceStore.place_behind`,
exactly where a layer's outline sits at the back of its layer, so the art paints over the rim and only the rim shows).
Nothing is remembered on any layer: no flag, no recipe, no "Update" — they are just shapes (named `outline`,
`outline_ring_2`, …, deduped per layer). One pure `OutlineSilhouette.plan` (= `LayerOutline.plan_source` plus `host` /
`anchor`) drives ghost AND commit; the shell refuses BEFORE `begin_change()`. Known limit: shapes of OTHER layers that
paint between the anchor and the higher selected art can cover part of the rim.

## Expand to Shapes — `OutlineExpand`

The Outline page's **Expand to Shapes** turns a live OUTSIDE outline (a face outline) into an ordinary solid shape
behind its parent and clears the outline — what the retired Border was used for by hand (a rim you can then edit vertex by
vertex), one click from a live outline. A thin wrapper over the silhouette generator:

- **Outside only.** An Outside band IS the shape grown by the width minus the shape, so a solid grown shape behind the
  parent looks identical when both are opaque. An Inside or Center band lies over the shape itself and cannot be replaced
  by something behind it: refused with the reason (a band-piece Expand is in TODO.md).
- Legal = outlined, `OUTSIDE`, a real loop, visible, `instance_of == -1`, not `component_master` (its outline propagates to
  every instance — clearing it would strip them all), not on a Component INSTANCE layer, not a Layer Outline shape
  (`OutlineExpand.targets` / `refusal` — ONE predicate for the button's enablement/tooltip and the op).
- One job per **outline group** (`CompoundOutline`'s grouping: a compound's members sharing one identical outline are
  outlined as their union, so the silhouette follows the union too — no slit at the cut; selecting one part expands the
  group). Per job the recipe is exactly the outline's: one ring of `outline_width * px_per_cell` px, the outline's colour and
  corner style, `gap_fill = KEEP` (`RegionBool.grow`'s plain Minkowski semantics), nothing merged or dropped, and the
  art's own outlines / Lines NOT wrapped (the band would be grown twice); planned with `clamp = false` (the recipe's
  0.25–32 px clamp must not alter an exact width).
- `plan` plans every job BEFORE `begin_change()`; a job that cannot run is skipped and named in the status line; the rest
  apply as ONE undo step and the new shapes are selected. A see-through shape or outline is flagged on the status line (the
  outline now shows behind it). Log `[outline] expand shapes=N out=M`.
- Fidelity: curves within the fit tolerance (`clamp(0.1 w, 0.001, 0.05)` cells), anchors on 0.01; an opaque band over an
  opaque parent looks identical.

## Outline mode — a select-only Edit mode, and its page of the bottom dock with two faces

Outline is the **seventh Edit mode** (user request, 2026-10-07: the toolbar's Outline toggle moved onto the Mode bar, key **0**,
non-numpad): `EditTool.Mode.OUTLINE`, the strip's last button (`ToolBar.Btn.OUTLINE`, `ShortcutActions.MODE_OUTLINE`; Curve's
"cycle kind" is Shift+0). It **only selects** — a press picks, a marquee boxes, nothing is dragged, nudged or arranged
(`EditTool._press` skips the move; `EditCommandsController.nudge` and the right-click arrange menu are inert) — and the Outline page edits what is
selected. The **page is open exactly while the mode is active** (`OutlineController.sync_mode`, called from
`_refresh_tool_ui`, so every way of changing the mode lands there): entering the mode opens it (the other op pages make room),
leaving the mode — another Edit mode, a second press of the button, a document swap — closes it, and the page's X, or any other
op page opening (`_close_op_pages`), leaves the mode for Shape mode (`OutlineController.leave_mode`).

The page is ONE page of the bottom `ContextDock` (`CONTEXT_DOCK.md`; it was a section of the Paint column 2026-10-03..07, then a
toolbar toggle). It has two **faces**, both titled **Outline**, both carrying the same **Shape | Layer** switch
(`OutlineScopeSwitch`, in the title bar through `ContextPage.add_title_control`); exactly one face shows, and both have the SAME
fixed height (`TALL_BODY_H`), so flipping scope never resizes the canvas. **The switch is also the mode's PICK UNIT**
(`ToolController.set_outline_layers` → `EditTool.outline_layers`; `EditTool.unit()`): Shape picks whole shapes like Shape mode,
Layer whole layers like Layer mode. `ToolController.edit_mode()` therefore answers the UNIT (SHAPE / LAYER) so every selection
rule in the shell (`PanelSelection.resolve`, `SelectionReport`, the Layers rows, the toolbar gates) just works; the Mode bar and
`_on_toolbar`'s re-click-to-toggle read `ui_edit_mode()` (OUTLINE).

- **Shape face** (`ShapeOutlinePanel`, `ShapeOutlineFace.panel`) — the live outline of the selected shapes: width (px), align, join, cap
  (Lines), colour in the Controls zone; the readout names what the selection is and why **Expand to Shapes** is off when it is;
  the Actions column holds **Add / Remove Outline** and **Expand to Shapes**. **Read-only until the selection has an outline**
  (`set_editable`, `ShapeOutlineFace.sync_panel`): with nothing selected, or shapes that carry none, every parameter field is greyed
  (showing the sticky look a fresh outline starts as) and **Add Outline** is the one way to start one. Applies live, so it has no
  Apply / Cancel.
- **Layer face** (`LayerOutlinePanel`, `LayerOutlineFace.panel`) — the Layer Outline page: rings, corners, gaps, cracks, smoothness, Merge / Min
  piece, Sub-layers / Outlines / Lines, per-shape exclusions, style Copy / Paste, Preview / Reset / **Export as Shape** (releases
  the outline as ordinary shapes of the layer, `LAYER_OUTLINES.md` "Export as Shape") / Cancel / the main button. It
  edits a DRAFT with a canvas ghost and plans on entry. The mode keeps its face, so **Apply / Create / Remove re-open it fresh**
  on the active layer (`LayerOutlineFace.reopen`; the main button then reads Update), **Cancel reverts the draft**, and **Esc** reverts
  an edited draft (a second Esc falls through to the usual cascade — deselect). An undo, or the layer vanishing, re-opens it too.
  Its **Wrap** switch (`LayerOutlinePanel.Wrap`, `[Layer][Selection (N)]`) picks what it wraps (below).

**Which face shows** (`OutlineController.scope`): the page's switch sets it (`OutlineController.on_scope_picked`) and it is
remembered across entries until a document swap resets it to Shape (a swap deactivates every tool, Outline mode included).
Explicit request — the layer row's badge or its menu's "Layer Outline…" (`OutlineController.show_on_layer`): the layer becomes active,
the scope Layer, the mode is entered if it was not active, and the face wraps that LAYER. Selection / model / undo-redo / px
changes never change the scope; on the Layer scope a canvas pick of one layer's art makes that layer active (`OutlineController.follow_selected_layer`); an active-layer change retargets an open Layer face (`LayerOutlineFace.follow_active_layer`, an
unapplied draft is dropped); a frozen selection page does not follow.

**Middle-click is the layer climb** (user request, 2026-10-07; Alt stays the marquee): a plain middle-click on a shape selects
its LAYER — the page flips to the Layer face, the layer becomes active, its art is selected like a Layer-mode click — and a second
click on the same spot (within `CLIMB_TOL_PX`, the selection untouched) climbs to the parent layer, selecting it with its
sub-layers; at the top it stays. Layers nest one level deep, so a climb is at most two steps. Moving the cursor or any other
selection starts over from the shape's own layer; empty space does nothing. It replaces the canvas hide click in this mode only
(`OutlineController.climb`, state `_climb_at` / `_climb_layer` / `_climb_faces`); Alt+middle-click is still the eyedrop.

The mode has **no gate** — live on every grid document (SVG documents have no Edit modes, the key is inert there); the
per-action buttons carry the real predicates (`outline_candidate_faces`, `outline_add/remove_targets`, `OutlineExpand.refusal`,
`LayerOutline.refusal`).

Logs: `[outline] open faces=N lines=M` (entering), `close`, `scope=shape|layer manual|request` (only when it changes), then the
existing `[outline]` and `[outline] layer` lines (`SESSION_LOG.md`).

## Wrap = Selection — the selection as ONE silhouette

The Layer face's **Wrap** switch (`[Layer][Selection (N)]`, `wrap_picked`) chooses what the face wraps: the active layer's whole
family (the Layer Outline above), or the CURRENT SELECTION as one silhouette (`OutlineSource.of_faces(…, whole_shapes = true)`:
every selected shape whole, a part widening to its compound, plus the selected Lines).

- **Default**: the Layer face always opens on the LAYER; Selection is one press of the switch away. The Selection button counts the
  shapes and is off with none (`LayerOutlineFace.refresh_wrap_count`, `LayerOutlineFace.selection_count`), but stays live on a page that is already
  frozen on a selection.
- **Flipping Wrap** re-opens the page on the other target (`LayerOutlineFace.on_wrap_picked`); a refused selection (an instance layer,
  nothing outlinable) leaves the page as it was and the switch on its real state.
- **The page** is `LayerOutlinePanel.open_selection`: Wrap reads Selection, the context line "Selection · N shapes", Sub-layers /
  the exclusion row / Remove hidden, the main button **Create Outline** (`ApplyMode.CREATE`), Copy / Paste style kept. It FREEZES
  the selection at open (`OutlineSession.open_selection` holds the `OutlineSource`; the page does not follow the active layer
  or the selection); `LayerOutlineFace.flush_replan` prunes dead ids (`LayerOutlineFace._prune_selection_source`) and, when none remain, falls back to the layer
  face. The ghost is `CanvasView.set_outline_selection_ghost`, drawn directly behind the anchor face — exactly where
  `OutlineSilhouette.apply` mints the real shapes.
- **Create Outline** mints from `LayerOutlineFace._selection_recipe` (`LayerOutlineFace.selection_recipe_seed`): sticky for the session, first seeded from the
  sticky outline width / colour / join, replaced by whatever the last Create used, never stored on a layer.
  `LayerOutlineFace._apply_selection`: planned BEFORE `begin_change()`, ONE undo step, the new shapes selected, the status line says
  what was made, the face comes back on the layer; a refusal (an instance layer, nothing to wrap) pushes nothing and leaves the
  page open. Log `[outline] silhouette shapes=N out=M rings=K`. (There is no one-click "Outline Selection" mint any more: the
  page's Create Outline is the one way, with the ghost shown first.)
- Same recipe, same generator as the Layer Outline: widths clamp to 0.25–32 px (`plan_source`'s `clamp`), rings stack outermost
  first, a gap-split piece is one compound of touching parts, the rim snaps to 0.01 cells.
