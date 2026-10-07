# Outline — one feature for "a rim around art"

Per-feature deep-dive doc. **Read it before touching the Outline section, `OutlineSource`, `OutlineMint`,
`OutlineSilhouette` or Expand to Shapes.** The two halves keep their own docs: `STROKES.md` (the live stroke — a
face PROPERTY) and `LAYER_BORDERS.md` (the generated Layer Border).

## Why it exists

Three features used to paint "a rim around art" and overlapped: the face **Stroke**, the per-shape **Border**
(a derived live-linked face one cell out, `border_of`) and the **Layer Border** (a generated silhouette of a layer).
The Outline merge (2026-10-06, user-approved) kept the best of each:

| | What it is now |
|---|---|
| **Stroke** (Outline, Shape scope) | live, a face property, `FaceStroke.resolve`; width in **export pixels**; true round corners |
| per-shape **Border** | **retired** into the live stroke (Add Outline = an OUTSIDE band); a one-time migration turned the 11 stored ones into ordinary shapes |
| **Layer Border** (Outline, Layer scope) | generated, `LayerBorder.plan` / `apply`; its settings page is today's dock page, reached from the Outline's Layer block |

## One pipeline, several sources

Everything generated goes through the same four steps, so a preview, a commit and a refusal cannot drift:

1. **`OutlineSource`** (`features/outline_source.gd`) — what is wrapped: `of_layer(id)` (a layer family, the recipe's
   source toggles deciding what counts) or `of_faces(doc, face_ids, line_ids, whole_shapes)` (an explicit set, held
   back to front by `TopologyOps.paint_rank`, the backmost as the `anchor`; hidden / degenerate / Layer-Border faces
   dropped; the per-shape exclusion ignored — an explicit selection is an explicit request). It only dispatches;
   what counts as art stays in `LayerBorderContent` (`is_art_face`, `is_content_face`, `collect`, `collect_faces`).
2. **`LayerBorder.plan_source(doc, source, recipe, clamp)`** — pure: the union of the art, the recipe's merge and
   minimum-piece reshapes, then each ring grown, gap-filtered, split into hole-free pieces and refit
   (`plan_regions`). `LayerBorder.plan(doc, layer, recipe)` is its one-line layer entry. `clamp = false` skips the
   recipe's `normalized()` (Expand needs exact widths; the recipe clamps 0.25–32 px).
3. **`OutlineMint.mint_ring`** (`features/outline_mint.gd`) — mints one ring's regions as shapes on fresh vertices
   (a compound per gap-split piece, names deduped). Flagging (`layer_border`, `layer_border_ring`), stacking and
   what is deleted first are the caller's: `LayerBorder.apply` (back of the layer) and `OutlineSilhouette.apply`
   (directly behind the anchor).
4. The ghost / commit: one `plan` drives both.

The generator works below the 0.1 grid — every ring snaps to 0.01 cells (`LayerBorder.SNAP_PER_CELL`); see
`MOVE_LANDING.md` for the standing exception.

## Width in pixels

A face's `stroke_width` stays **grid cells** (`scale_whole_document` keeps a stroke's export-px width invariant), but
the Outline section's width spin shows and takes **export pixels** (`OutlinePanel.set_px_per_cell`; the signals still
emit cells). The sticky defaults (`ToolContext.stroke_default_width_px` / `line_default_width_px`, factory 5 px, the
Layer Border's own default) are pixels too, converted at use by `ToolContext.px_to_cells`. Details in `STROKES.md`.

## True round corners

`FaceStroke` refines a ROUND join's arcs (`FaceStroke._detail`, the Layer Border's own fit-tolerance rule at its
default Smoothness, through `RegionBool.offset_polygon` / `offset_polyline`), so a thin round-cornered outline is a
true arc instead of Clipper's one-segment chamfer. MITER and BEVEL are byte-identical to the plain call.
`AtlasManifest.VERSION` is 14 for it. Details in `STROKES.md` "True round corners".

## The selection silhouette — `OutlineSilhouette`

A ONE-SHOT outline of an explicit set of shapes (`OutlineSource.of_faces`): the generated silhouette — the art grown by
the recipe's rings — minted as ordinary solid shapes **directly behind the backmost shape** (`FaceStore.place_behind`,
exactly where a layer's border sits at the back of its layer, so the art paints over the rim and only the rim shows).
Nothing is remembered on any layer: no flag, no recipe, no "Update" — they are just shapes (named `outline`,
`outline_ring_2`, …, deduped per layer). One pure `OutlineSilhouette.plan` (= `LayerBorder.plan_source` plus `host` /
`anchor`) drives ghost AND commit; the shell refuses BEFORE `begin_change()`. Known limit: shapes of OTHER layers that
paint between the anchor and the higher selected art can cover part of the rim.

## Expand to Shapes — `OutlineExpand`

The Outline section's **Expand to Shapes** turns a live OUTSIDE outline (a face stroke) into an ordinary solid shape
behind its parent and clears the stroke — what the retired Border was used for by hand (a rim you can then edit vertex by
vertex), one click from a live outline. A thin wrapper over the silhouette generator:

- **Outside only.** An Outside band IS the shape grown by the width minus the shape, so a solid grown shape behind the
  parent looks identical when both are opaque. An Inside or Center band lies over the shape itself and cannot be replaced
  by something behind it: refused with the reason (a band-piece Expand is in TODO.md).
- Legal = stroked, `OUTSIDE`, a real loop, visible, `instance_of == -1`, not `component_master` (its stroke propagates to
  every instance — clearing it would strip them all), not on a Component INSTANCE layer, not a Layer Border shape
  (`OutlineExpand.targets` / `refusal` — ONE predicate for the button's enablement/tooltip and the op).
- One job per **stroke group** (`CompoundStroke`'s grouping: a compound's members sharing one identical stroke are
  stroked as their union, so the silhouette follows the union too — no slit at the cut; selecting one part expands the
  group). Per job the recipe is exactly the stroke's: one ring of `stroke_width * px_per_cell` px, the stroke's colour and
  corner style, `gap_fill = KEEP` (`RegionBool.grow`'s plain Minkowski semantics), nothing merged or dropped, and the
  art's own strokes / Lines NOT wrapped (the band would be grown twice); planned with `clamp = false` (the recipe's
  0.25–32 px clamp must not alter an exact width).
- `plan` plans every job BEFORE `begin_change()`; a job that cannot run is skipped and named in the status line; the rest
  apply as ONE undo step and the new shapes are selected. A see-through shape or outline is flagged on the status line (the
  outline now shows behind it). Log `[stroke] expand shapes=N out=M`.
- Fidelity: curves within the fit tolerance (`clamp(0.1 w, 0.001, 0.05)` cells), anchors on 0.01; an opaque band over an
  opaque parent looks identical.

## Scopes — one section, two blocks

The Outline section (`OutlinePanel`, the last block of the Paint column, opened by the toolbar's **Outline** toggle or key
**0**) has a **Shape | Layer** switch:

- **Shape** — the live outline of the selected shapes: width (px), align, join, cap (Lines), colour, **Add / Remove Outline**,
  **Expand to Shapes**. Works on the current Face/Shape-mode selection (with nothing selected it is a pure default-picker).
- **Layer** — the ACTIVE layer's generated Layer Border: its name and recipe in words, **Add / Update Border** (one undo step;
  with the settings page open on that layer it applies the page's draft), **Settings…** (opens the Layer Border page of the
  bottom dock on the layer), **Remove Border**, and a hint (what it wraps, or why there is nothing to wrap).

**Which scope shows** (`editor_shell._outline_scope`, `_outline_scope_held`, `_outline_mode_seen`; mode = the Edit tool's mode
only while that tool is active):

| Event | Effect |
|---|---|
| Open (toolbar / `SEL_STROKE`) | scope = rule(mode) unless a hold is set; **closing clears the hold** |
| Edit-mode change (`_refresh_tool_ui`, mode ≠ last seen) | a mode WITH an opinion releases the hold and applies the rule; one without leaves everything |
| Manual flip | scope = pick, hold = true |
| Explicit request (layer-row badge, layer menu's "Layer Border…", border-row menu / number, key 0) | `_show_outline_on_layer`: active layer = that layer, scope = Layer, hold = true |
| Document adoption (`_apply_document_kind`) | reset: Shape, no hold, mode-seen = never |
| Selection / model / undo-redo / active-layer / px change | NEVER changes the scope; content resync only (the Layer block's active-layer retarget is coalesced, `_queue_outline_layer_sync`) |

The rule (`_outline_scope_for_mode`): Face / Shape → Shape, Layer → Layer, Vertex / Edge / Curve / no Edit tool → no opinion.
The toggle itself has **no gate** — live on every grid document; the per-action buttons carry the real predicates
(`stroke_candidate_faces`, `outline_add/remove_targets`, `OutlineExpand.refusal`, `LayerBorder.refusal`). SVG documents refuse
it (`_on_outline_toggled`).

**The page hand-off.** Leaving the Layer scope (a flip to Shape, or a mode with an opinion) and closing the section both
cancel the Layer Border page; the page's own Apply / Cancel / Esc leave the section open (Esc is the page's, the section is a
persistent block). Another op page closes the page only. An active-layer change retargets the block and the page
(`_follow_active_layer_in_border_panel`, an unapplied draft is dropped). Key 0 (`ShortcutActions.LAYER_BORDER`, id kept):
closed → open on Layer (held); open on Shape → flip to Layer; open on Layer → close the section and the page. The old Mode-bar
Layer Border button is gone (the strip holds the six modes).

Logs: `[outline] scope=shape|layer auto|manual|request` (only when the scope changes), then the existing `[stroke]` and
`[lborder]` lines (`SESSION_LOG.md`).

## Wrap = Selection — the selection as ONE silhouette

The Layer block's **Wrap** switch (`OutlinePanel.Wrap`, `[Layer][Selection (N)]`) chooses what the Layer scope wraps: the active
layer's whole family (the Layer Border above), or the CURRENT SELECTION as one silhouette (`OutlineSource.of_faces(…,
whole_shapes = true)`: every selected shape whole, a part widening to its compound, plus the selected Lines).

- **Default** (`_reset_outline_wrap`, when the Layer scope shows): Selection in Face / Shape mode with something selected, Layer
  otherwise; a layer-row badge / menu / key 0 request always wraps the LAYER. It reverts silently to Layer when the selection
  empties (`_sync_outline_layer_block`; the Selection button counts the shapes and is off with none, `_outline_selection_count`).
- **The main button reads "Outline Selection"** and mints at once from `_selection_recipe` (`_selection_recipe_seed`): sticky for
  the session, first seeded from the sticky outline width / colour / join, replaced by whatever the last Create used, never stored
  on a layer. `_apply_selection_outline`: planned BEFORE `begin_change()`, ONE undo step, the new shapes selected, the status line
  says what was made; a refusal (an instance layer, nothing to wrap) pushes nothing. Log `[lborder] silhouette shapes=N out=M rings=K`.
- **Settings…** opens the SAME Layer Border page in selection mode (`LayerBorderPanel.open_selection`): title "Outline Selection",
  Sub-layers / the exclusion row / Remove hidden, the main button "Create Outline" (`ApplyMode.CREATE`), Copy / Paste style kept.
  The page FREEZES the selection at open (`LayerBorderSession.open_selection` holds the `OutlineSource`; the page does not follow the
  active layer or the selection); `_flush_lb_replan` prunes dead ids (`_prune_selection_source`) and closes it when none remain. The
  ghost is `CanvasView.set_outline_selection_ghost`, drawn directly behind the anchor face — exactly where `OutlineSilhouette.apply`
  mints the real shapes. Flipping Wrap, leaving the Layer scope or closing the section cancels the page.
- Same recipe, same generator as the Layer Border: widths clamp to 0.25–32 px (`plan_source`'s `clamp`), rings stack outermost
  first, a gap-split piece is one compound of touching parts, the rim snaps to 0.01 cells.
