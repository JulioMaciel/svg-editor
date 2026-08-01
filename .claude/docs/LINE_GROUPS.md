# Line groups — per-segment/whole-line raw-stroke editing + Group layer children

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just a short pointer in its Standing
decisions section).

## What it is

Three additions on top of the pre-existing Line tool (`LineTool`, click-chain open polylines — see
Domain model / "Open lines" in `../../CLAUDE.md`, unchanged by this feature):

1. **Fixed default style.** A brand-new line always starts solid black, 1px, unlinked — its own
   fixed constant, independent of whatever color/border-style is currently active elsewhere (was:
   inherited `ctx.stroke_color`/`ctx.width`/`ctx.border_style`, shared with every other tool).
2. **Per-segment raw-stroke editing.** Middle-click a standalone line's edge (one that has no
   linked `BorderStyle`, i.e. `style == -1`) opens a full width/cap/join/dash/color editor scoped
   to just that one edge — not a shared library style. Scoped to standalone lines only: a shape's
   own unlinked boundary edge keeps the older color-only popup.
3. **Whole-line raw-stroke editing.** Shift+left-click a standalone line edge edits every segment
   in its whole connected chain (the same click-chained polyline) at once, with the same editor.
   Shift+click on a face's boundary edge is unaffected — behaves like a plain click there.
   Middle-click on a line's row in the Layers panel is the dock-side equivalent of shift+click —
   also whole-line, in contrast to middle-clicking one segment on canvas (single-segment). A
   FACE-kind row ignores middle-click.
4. **Groups.** Multiple standalone-line shapes can be grouped into a **Group** — a Layers-panel
   layer child, sibling to a plain shape row, that nests its member lines one indent level deeper.
   Created via Layers-panel multi-select (ctrl/shift-click shape rows) → right-click → "Group";
   "Ungroup" dissolves it, leaving the member lines untouched.

## Naming: a standalone line's fallback row label is "Line N", not "Shape N"

`LayersPanel._make_shape_row` used one shared `"Shape %d"` fallback for both FACE-kind and
EDGE-kind rows — misleading for a line, which isn't a "shape" in the everyday sense even though it
shares the same `layer_shapes`/`SelectionModel.Kind.EDGE` machinery. An EDGE-kind row without a
custom name now falls back to `"Line %d" % index` instead; a FACE-kind row is unaffected (still
`"Shape %d"`). Purely a display default — `index` is still the shared position counter
`refresh()`/`_make_group_row` already pass in (continuous across FACE/EDGE/GROUP entries in a
layer, and independently restarting inside each Group's own member list), and a custom rename
(`TopologyOps.set_shape_name`) always wins over either fallback, unchanged.

## Identifying "a standalone line edge"

`TopologyOps.is_standalone_edge(doc, edge_id)` / `standalone_chain_containing(doc, edge_id)`
(`features/topology_ops.gd`) generalize the private `_standalone_chain`/`layer_shapes` machinery so
callers outside the Layers panel can ask about one edge directly: an edge is "standalone" if it
isn't part of any face's `boundary_edge_ids` in its layer; the chain is the BFS-over-shared-vertices
connectivity `layer_shapes` already uses, just entry-pointed from one edge instead of a pre-scanned
layer pool.

## Segment / whole-line editing

- `features/raw_stroke_edit_session.gd` (`RawStrokeEditSession`) — same snapshot/preview/commit/
  cancel shape as `RecolorSession`/`BorderApplySession`, but writes literal `EdgeData` fields
  (`stroke, width, roughness, bowing, sketch_passes, dash_length, dash_gap, cap, join, line_count,
  line_gap`) directly onto every target edge instead of resolving a `BorderStyleLibrary` id — it
  never touches `style` (stays `-1`, unlinked). One edge id (middle-click) or a whole chain's ids
  (shift-click) both just go through `begin(edge_ids)`.
- `ui/color_edit_popup.gd` gained a third mode, `edit_segment(...)` — same width/sketch/cap/join/
  dash/lines controls as `edit_border(...)` (factored into a shared `_seed_style_controls` helper),
  minus the name field and "Delete style" button (a raw segment isn't a named library entry).
  Resolves to `segment_committed`/`segment_cancelled` instead of `border_committed`/
  `border_cancelled` — the existing granular `*_previewed` signals (color/width/sketch/cap/join/
  dash/lines) are reused as-is, mode-independent.
- `main/line_tool_controller.gd` (`LineToolController`) — a small coordinator mirroring
  `BorderStylesController`'s "own popup instance" pattern (see `../../CLAUDE.md`'s "The shell
  delegates whole feature clusters..."): owns its own `ColorEditPopup` (segment mode only) +
  `RawStrokeEditSession`, exposes `open_segment_editor(edge_id, at)` /
  `open_whole_line_editor(edge_ids, at)`, and accumulates the popup's per-field `*_previewed`
  signals into a local `_live` Dictionary re-sent to `RawStrokeEditSession.preview()` each tick
  (there's no persistent "style" object to mutate in place, unlike `BorderStylesController`).
- Wiring: `editor_shell._on_canvas_middle_clicked`'s `EDGE` branch gained a check — an unlinked
  edge that `is_standalone_edge` opens the segment editor instead of the plain color-only
  `RecolorSession` popup. `features/tool_controller.gd._on_pressed` gained a check ahead of its
  existing empty-space-deselect logic: an additive (shift) click hitting a standalone edge never
  reaches the active tool at all — it emits `line_whole_edit_requested(edge_ids)` instead (mirrors
  how middle-click is already a tool-independent gesture), which `editor_shell` routes to
  `LineToolController.open_whole_line_editor`, anchored at `_canvas.get_global_mouse_position()`
  (the signal itself only carries edge ids, not a screen position). `_ShapeRow` (Layers panel) gets
  the dock-side version the same way: middle-click on an EDGE-kind row emits
  `whole_line_edit_requested(screen_pos)` (gated on `kind == EDGE` right in `_pre_input`, a FACE-kind
  row ignores middle-click entirely) → `LayersPanel.shape_whole_edit_requested(kind, seed_id, at)` →
  `editor_shell._on_shape_whole_edit_requested` resolves the seed's chain via
  `standalone_chain_containing` and calls the same `open_whole_line_editor`.

## Groups — data model

- `EdgeData.group_id: int = -1` (`documents/edge_data.gd`) — which Group a standalone line's edges
  belong to, or -1 (ungrouped). Serializes like `hidden`/`name` (sparse — omitted when -1).
- `documents/group_data.gd` / `documents/group_store.gd` (`GroupData`/`GroupStore`) — mirrors
  `LayerData`/`LayerStore`'s minimal CRUD shape (`id, name, layer_id` + add/remove/rename/JSON),
  minus a `visible`/`order` field: a Group's visibility is derived from (and toggling cascades to)
  its member edges' own `hidden`, same as a shape row's eye toggle; its position among sibling rows
  is derived positionally from its members' own z-order, not stored separately.
  `AssetDocument.groups: GroupStore` is a new top-level field; `FORMAT_VERSION` → 30.
- `TopologyOps.create_group(doc, layer_id, member_seed_ids, name) -> int` — refuses (returns -1) if
  fewer than 2 members, any member isn't a standalone line, or spans a different layer (a Group is
  layer-scoped, same as a shape); stamps `group_id` on every edge in every member chain (cascade,
  same idiom `set_shape_hidden` already uses for `hidden`).
- `TopologyOps.ungroup(doc, group_id)` resets every member's `group_id` to -1 and removes the
  `GroupData` — the lines themselves are untouched.
- `TopologyOps.set_group_name`/`set_group_hidden`/`is_group_hidden` — name passthrough to
  `GroupStore.rename`; hidden cascades to every member edge (same shape as `set_shape_hidden`'s
  EDGE-kind branch); `is_group_hidden` is true only when every member is hidden (no separate stored
  flag — read-time derived, matching the no-`visible`-field decision above).

## Groups — `layer_shapes` nesting

`TopologyOps.layer_shapes(doc, layer_id)` (`features/topology_ops.gd`) walks standalone chains in
z-order same as before; a chain whose edges carry a `group_id != -1` is no longer emitted as its
own top-level `EDGE` entry — the *first* time any member of that group is encountered, one
`{"kind": SHAPE_KIND_GROUP, "seed_id": group_id, "member_shapes": Array[Dictionary]}` entry is
emitted at that position (marking every member chain visited so it's never re-emitted standalone),
nesting the same per-chain dicts the ungrouped case already produced. `SHAPE_KIND_GROUP` is a plain
sibling constant on `TopologyOps` (not a `SelectionModel.Kind` — Groups aren't SelectionModel-
selectable entities), used purely as a UI-dispatch tag.

## Groups — Layers panel UI (`ui/layers_panel.gd`)

- **Multi-select** on `_ShapeRow`: a local `_selected_shape_keys: Dictionary` (keyed by
  `"layer:kind:seed"`, UI-only, independent of the document's `SelectionModel`) — ctrl/shift-click
  toggles a row into it (repurposing `PanelRow`'s base `_is_active` field, unused by a bare shape
  row otherwise, as the "multi-selected" highlight) instead of selecting on canvas; a plain click
  still selects on canvas exactly as before and clears the set.
- **Right-click context menu** on a shape row (new — a bare shape row had none before): if the
  right-clicked row isn't already part of the multi-select, right-clicking it replaces the
  selection with just that row (mirrors common "right-click selects first" UX); only offers
  "Group" once the (possibly just-replaced) selection is ≥2 rows, all `EDGE`-kind, all on the same
  layer — otherwise no menu pops at all, same as today's no-context-menu default. A second,
  dedicated `_shape_popup` (mode-flagged `_ShapePopupMode.GROUP_LINES`/`UNGROUP`) is used instead of
  the layer row's own `_popup`, to avoid id collisions between the two menus' `_MenuId` enums.
- **`_GroupRow`** (new `PanelRow` subclass, same idiom as `_Row`/`_ShapeRow`): chevron expand/
  collapse (own `_group_expanded: Dictionary` in `LayersPanel`, mirrors `_expanded`'s layer-level
  pattern), eye toggle → `TopologyOps.set_group_hidden`, inline rename (free via `PanelRow`'s
  shared machinery) → `TopologyOps.set_group_name`, right-click → "Ungroup" →
  `TopologyOps.ungroup`. Expanded member rows are plain `_ShapeRow`s built via the same
  `_make_shape_row` helper, just with a nonzero `_indent` (`_GROUP_MEMBER_INDENT`) — `refresh()`
  adds the group row and its (if expanded) member rows as flat siblings directly into `_list`,
  matching the existing flat-list convention (no wrapper container), rather than nesting a
  sub-`VBoxContainer`.
- No drag-reorder for a whole Group as a unit in this pass — deliberately out of scope; add later
  if wanted, reusing the same z-order-cascade idiom `reorder_shape` already rides on.
