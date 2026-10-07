# Grid Filter

The grid (default) asset kind's counterpart to the SVG toolbar's Filter panel — see
`.claude/docs/SVG_ASSETS.md`'s own "Filter" section for the original. A persistent overlay toggle in
the grid tool column (`_grid_filter_btn`, built in `ToolBar._ready()` right after the Dup Scale
button, outside the exclusive `_group` like every other momentary/overlay action there since
joining it would unpress the active tool mode the moment it opens; `toggle_mode = true` since it's a
persistent overlay, not a momentary action; `ToolButton.Glyph.FILTER`, the same funnel glyph the SVG
button reuses) opens `ui/grid_filter_panel.gd` (`GridFilterPanel`, a page of the bottom dock —
see "Where it lives" below). It narrows the live face selection by fill colour, area
(cells²), vertex count, layer, role, paint kind, outline
(presence + colour) and side tag. Pure logic lives in `features/grid_filter.gd` (`GridFilter`), a
static, `AssetDocument`-in/report-out sibling of `SvgFilter`/`TopologyOps` — no UI, no Settings, no
document mutation, unit-testable alone.

## Why not a 1:1 port of SvgFilter

A grid face now has a real Outline of its own too (`FaceData.outline_width`/`_color`, see
`.claude/docs/SHAPE_OUTLINES.md`), so `outlines`/`outlined` below ARE a port of `SvgFilter.Criteria.strokes`
— presence via `outlined: Array[bool]` (the `Array` empty = any idiom every other axis uses) plus
colour via `outlines: Array[Color]`, sharing the FILL axis's own `color_tolerance`. Unlike
`SvgFilter`'s single OUTLINE chip section, the grid panel needs TWO sections for it — `OUTLINE`
(Outlined/Unoutlined presence, a `roles_in`-shaped summary via `GridFilter.outlines_in`) and
`OUTLINE COLOUR` (chips, a keyed/gated `GridFilter.palette(rows, tolerance, "outline", "has_outline")`
call) — because `_section_header`'s one clear button can only ever serve one selection group, and
presence/colour are genuinely two different selections a user might make independently. `GridFilter
.Criteria` also adds four axes that have no SVG counterpart at all:

- **`layers`** — `FaceData.layer`, paired with its layer's display name for the panel's chips.
- **`roles`** — `GridFilter.Role { NORMAL, INSTANCE }`, derived from `FaceData
  .instance_of`/`component_master` (`GridFilter._role_of`). (Role HOLE went with grid Holes at
  FORMAT_VERSION 55, Role BORDER with the per-shape Border at 56.)
- **`paints`** — `GridFilter.Paint { FLAT, GRADIENT, TEXTURED }`, the same axes `FaceData
  .tint_kind()`/`pattern_recipe` already expose, folded into one enum (`GridFilter._paint_of`).
- **`sides`** — the Layers panel's own side-tag vocabulary (CLAUDE.md "Directional duplicate
  naming"): `FaceData.side`/`side_v`/`side_r`.

**Axis-prefixed side tokens are load-bearing, not decoration.** `side` (horizontal) and `side_v`
(vertical) both use the bare string `"center"` for their own neutral midpoint — CLAUDE.md's
"Directional duplicate naming" says this outright ("'Center' appears in both the horizontal and
vertical group"). `GridFilter._sides_of` therefore never emits a bare tag: it prefixes each one by
its axis (`"h:left"`, `"v:center"`, `"r:inner"`, …) before it ever reaches `Criteria.sides` or
`GridFilterPanel`. Without the prefix, picking "Center" in the panel's horizontal row would also
match a face tagged vertically-center-only (and vice versa) — a real false-positive, not a cosmetic
one, since the two axes are independent `FaceData` fields with overlapping vocabulary. `GridFilter
.side_label(token)` strips the two-character prefix back to a display string.

**Area is fill-only, minus its own CUTTING holes only** — `GridFilter._face_area`. Reuses
`FaceBoundarySampler.face_polygon(doc, f)` (already public, already documented as usable outside
baking) to sample each edge's own curve the same way export does, so a bowed face reports its true
bulge rather than its straight vertex loop's area. The grid model has no holes, so a face's area is
just its own polygon's (a compound's parts are their own rows).

`TopologyOps.signed_area` was promoted from private (`_signed_area`) to public for this — the exact
same promotion `SvgFlatten.signed_area` got for `SvgFilter`'s own sake (see that function's doc
comment). Do not add a third shoelace implementation: SVG-side code (`SvgFilter`, `SvgPrepass`) uses
`SvgFlatten.signed_area`, grid-side code `TopologyOps.signed_area`.

## Scope: captured once, then pinned

Verbatim the SVG convention (`.claude/docs/SVG_ASSETS.md` "Filter" — "Scope is captured once, then
pinned"). Opening the panel calls `GridFilterController.open`, which reads
`_selection.of_kind(SelectionModel.Kind.FACE)` (selection if any, else every face in the document)
and snapshots it via `GridFilter.stats()` into `GridFilterController.rows`. Every criteria change from then
on re-runs `GridFilter.match_ids` against that SAME snapshot and calls `_selection.select_many(...)`
— it is **not** re-derived from the live selection on every tick, because the filter's own
`select_many` would otherwise collapse its own scope on the very first criteria change. **Re-scope**
(`GridFilterController.rescope`) pins to the CURRENT match set, enabling progressive drill-down
(fill colour first, then area within just that colour). **Reset** restores the scope captured at
OPEN time specifically (`GridFilterController._open_scope_ids`, untouched by any Re-scope since).

Instances are included in scope (they are real, paintable faces, and "Role"
is itself a criteria axis to separate them back out) — the same "a filter can find them too"
convention `SvgFilter.stats(include_hidden = true)` uses for a hidden SVG node. Hidden faces and
faces on locked/invisible layers are included too.

`GridFilterPanel.set_scope()` is the shell's seam for handing over a fresh snapshot — called on
open, Re-scope and Reset, and it resets every control back to "no constraint" (an all-default
`GridFilter.Criteria` matches every row in scope), which is what makes opening the panel with
nothing selected select the WHOLE document immediately. `GridFilterController.on_model_changed` (hooked into
`_after_model_change`, guarded on the panel being visible) instead re-stats the SAME pinned scope
WITHOUT touching the panel's own controls, so a tool edit or an undo/redo while the panel is open
updates the underlying colour/area/vertex data without wiping the user's already-picked criteria.
`_after_model_change` is the correct hook (not a paint-only one) because it is the single place both
a tool-driven edit and undo/redo land.

**`CanvasView.is_in_edit_scope` (the Layers-panel focus scope) is deliberately never consulted.**
Every other selection path (`EditTool._pick`, box-select) gates through it, but it unions with
`_selection` itself — the filter's own writes — so consulting it here would re-create exactly the
self-collapsing loop the pinned-scope design exists to prevent. Documented as the same class of
deliberate deviation as CLAUDE.md's "Layer mode snaps by bounding box" (which also ignores edit
focus for its own structural reason).

## Selection: faces, and why `SelectionModel.select_many` exists

Matches write **FACE**-kind ids into `SelectionModel` — the direct analogue of an SVG PATH row.
`GridFilterController.open` also sets `EditTool.Mode.FACE` once, on open (`_tools.set_edit_mode`) so the
next click acts on faces; later mode changes made while the panel stays open are left alone, since a
selected face draws its outline in every mode (`CanvasView._draw_faces_and_edges`'s
`SelectionModel.Kind.FACE` outline check), so the result stays visible regardless of which mode is
active.

`SelectionModel` had no bulk setter before this feature — every existing mutator (`add`/`remove`/
`toggle`/`select_only`/`clear`) emits `changed` per call, and `EditorShell._on_selection_changed`
does nine refreshes including `_queue_layers_refresh()`. A per-id `add()` loop over a filter's match
set (a converted SVG asset can reach 1447 faces) would be thousands of full refreshes per criteria
tick. `SelectionModel.select_many(kind, ids)` — the exact counterpart of `SvgSelection.select_many`
— replaces the whole selection with one kind's ids and emits `changed` exactly once.

**The Layers panel syncs on every live criteria tick, via a CHEAP path, not the full rebuild.**
`GridFilterController.apply_criteria` calls `LayersPanel.update_selection(matched, [], [], [])` right after
`select_many` — a highlight-only update that flips existing rows' active state via
`PanelRow.set_row_active` without freeing or rebuilding a single Control (see that method's own doc
comment in `ui/layers_panel.gd`). This is deliberately a SEPARATE, explicit call, not something
`_on_selection_changed`'s generic cascade does for every `_selection.changed` emission: a Layers-panel
row click is a multi-step operation under the hood (`ShapeRowsController.on_select`'s own `_selection.clear()`
fires and settles BEFORE the click's own `panel_selection_changed` round-trip repopulates it), so a
naive "reconcile `_selected_shape_keys` from whatever `_selection` holds on every `changed` signal"
transiently sees that intermediate empty state and wipes the row's own direct multi-select write
before it ever lands — a real bug, caught by
`test_selecting_layer_deselects_shape_and_vice_versa` regressing during development. A Filter tick's
`select_many` call has no such intermediate step (one atomic mutation), so calling
`update_selection` specifically from `GridFilterController.apply_criteria` is safe where a blanket
`_on_selection_changed` hook was not.

`update_selection`'s own bail conditions (falling back to the ordinary, `_queue_layers_refresh`-gated
full rebuild): a Vertex/Edge-mode selection — irrelevant to the Filter, which only ever writes FACE
ids — or a match landing in a currently-collapsed layer, whose row doesn't exist yet to flip. Neither
applies to the common Filter case, so a chip/slider tick reaches the Layers panel the same frame,
regardless of `Input.is_mouse_button_pressed`.

`update_selection` also reconciles `LayersPanel._selected_shape_keys`/`_selected_line_keys` — the
dock's own persistent multi-select, previously written ONLY by a row click and never touched by a
canvas-only selection change (Filter, marquee-select). That was a second, related bug: right-clicking
a Filter-matched row saw itself as "not selected" (the dict was stale), collapsed the whole match down
to that one row, and every batch action (Group, Move to Layer, Duplicate, Delete...) silently acted on
a single shape instead of the filtered set. `_selected_layer_ids` is NOT reconciled by
`update_selection` — a layer pick has no `SelectionModel` twin to rebuild it from (the selection
holds only the Edit mode's handles of it, `LAYERS_PANEL.md` "Edit focus ≠ selection"), so it stays
exclusively click-driven; `update_selection` only clears it when the
reconciled shape/line dicts come out non-empty, keeping the existing "layer vs. shape/line selection
are mutually exclusive" invariant every row-click handler already enforces.

## The panel: `ui/grid_filter_panel.gd`

Structural clone of `ui/svg_filter_panel.gd`, carrying over its three load-bearing layout rules
verbatim (see that file's own doc comment for the two real bugs each one was learned from):

1. Every chip/toggle row lives in a `GridContainer`/`HBoxContainer` with a fixed size, never an
   `HFlowContainer` — a `ScrollContainer` sizes its child to that child's own minimum width along
   the axis it doesn't scroll, and a flow container's minimum width is a single chip.
2. The scrolling body's height is set explicitly (`_apply_body_height`) — a vertically-scrolling
   `ScrollContainer` reports zero minimum height on its own.
3. A rebuild must `remove_child` **before** `queue_free` — `queue_free` is deferred, so a stale
   child otherwise lingers for the rest of the frame and the rebuilt row draws doubled.

Layout, top to bottom: header (title, live match count, close) · scope line · Re-scope/Reset/Invert
· FILL (round colour chips + tolerance slider, `GridFilter.palette`) · LAYER (text toggles, one per
layer in scope, hidden when the scope spans only one layer) · ROLE · PAINT (each hidden unless the
scope spans 2+ distinct values) · SIDE (three independent rows — H/V/R — each hidden when its own
axis is untagged across the whole scope, via `GridFilter.sides_in`'s axis-prefixed tokens) · AREA
(two log-mapped sliders) · ANCHORS (two linear sliders, meaning vertex count here) · Slivers/Complex
presets · Isolate (footer).

Every new section (`_rebuild_layer_toggles`/`_rebuild_role_toggles`/`_rebuild_paint_toggles`/
`_rebuild_side_toggles`) follows FILL's own shape: any-of within the axis, ANDed across axes, a
right-aligned `clear` button disabled until something is picked, one shared
`_clear_toggle_group(containers, selected, clear_btn)` helper doing the un-press-without-re-emitting
dance for all five toggle groups (FILL's chips included).

### Where it lives: a page of the bottom dock

It is a page of the bottom `ContextDock` (`CONTEXT_DOCK.md`), shown while the toolbar's Filter toggle is on. It used
to be a floating **top-left** card, because the bottom-left corner was taken by the tool-scoped trio (Dup Scale /
Curve Kind / Gradient Snap) and a persistent op cannot share a corner with tools a user may want active while
Filter stays open. The dock removed that arbitration: pages sit over the options strips, so Filter, Curve mode and
the angle pickers can all be open at once. Its facets are columns of the page's Controls zone (FILL | LAYER and ROLE |
PAINT and OUTLINE | OUTLINE COLOUR | SIDE | AREA, ANCHORS and the presets); a column hides itself once its facets have
(`ContextPage.add_group`), the match count is the title bar's badge, the scope line its context, and Re-scope /
Reset / Invert / Isolate are the Actions column. The page keeps a fixed height, so many layers or colours scroll
inside their column instead of growing it.

## Isolate: a separate dim channel

`CanvasView._face_filter_dim` / `GRID_FILTER_DIM` (0.15) is a **separate** dictionary from
`_face_preview_alpha` (CLAUDE.md "Layers panel per-row preview alpha") — reusing that one would let
the filter's Isolate toggle silently clobber a user's own per-row preview-alpha setting. The two
multiply together in `_draw_faces_and_edges` instead:
`face_dim = layer_opacity * _face_preview_alpha.get(fid, 1.0)`, then `face_dim *= GRID_FILTER_DIM`
when the id is in `_face_filter_dim`. App-only view state: no document field, no undo entry,
excluded from export, cleared on every document switch (`CanvasView.set_document`) the same way
`_svg_filter_dim` already is.

## No history at all

Narrowing a selection has never been an undo step (CLAUDE.md "Every persisted document mutation is
an undo step" — a selection change was never a persisted field to begin with), and Isolate is
app-only view state. Neither `GridFilterController.apply_criteria` nor `GridFilterController._apply_isolate` calls
`ToolContext.begin_change()`/`end_change()`/`record_change()` anywhere.

## Document-kind switching

`EditorShell._apply_document_kind` calls `GridFilterController.close()` alongside its existing
`SvgFilterController.close()`/`SvgColorsController.close()` calls. Unlike the tool-scoped Curve/Dup Scale/Gradient
panels — already collapsed for free by `_tools.deactivate_all()`, since their visibility is driven
by the active tool and there is none mid-switch — a persistent op page has no tool driving it, so it
needs this explicit close. `ToolBar.set_kind()` hides `_grid_filter_btn` for an SVG document for
free, since the button lives inside `_grid_group`.
