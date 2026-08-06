# Line groups — per-segment/whole-line raw-stroke editing + Group layer children

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just a short pointer in its Standing
decisions section).

## What it is

Three additions on top of the pre-existing Line tool (`LineTool`, click-chain open polylines — see
Domain model / "Open lines" in `../../CLAUDE.md`, unchanged by this feature):

1. **Fixed default style.** A brand-new line always starts solid black, thin — its own fixed
   constant, independent of the shared paint color (was: inherited `ctx.stroke_color`/`ctx.width`/
   `ctx.outline_style`, shared with every other tool — those `ToolContext` fields don't exist at
   all anymore, see `OUTLINE_STYLES.md`'s "Outline redesign": no tool auto-links or inherits an
   outline at creation time now, shapes included).
2. **Per-segment raw-stroke editing.** Middle-click a standalone line's edge opens a full width/
   cap/join/dash/color editor scoped to just that one edge. Scoped to standalone lines only: a
   FACE's boundary edge instead opens the same editor scoped to the WHOLE shape's boundary at once
   (generalized by the outline redesign, see `OUTLINE_STYLES.md`) — there's no more "unlinked"
   distinction to check, `EdgeData` has no style-link field at all.
3. **Whole-line raw-stroke editing.** Shift+left-click a standalone line edge edits every segment
   in its whole connected chain (the same click-chained polyline) at once, with the same editor.
   Shift+click on a face's boundary edge is unaffected — behaves like a plain click there.
   Middle-click on a line's row in the Layers panel is the dock-side equivalent of shift+click —
   also whole-line, in contrast to middle-clicking one segment on canvas (single-segment). A
   FACE-kind row ignores middle-click.
4. **Groups.** Multiple shape rows — FACE (shapes) and/or EDGE (standalone lines), freely mixed —
   can be grouped into a **Group** — a Layers-panel layer child, sibling to a plain shape row, that
   nests its members one indent level deeper. Created via Layers-panel multi-select (ctrl/shift-click
   shape rows) → right-click → "Group"; "Ungroup" dissolves it, leaving the members untouched.
   Originally line-only (hence this doc's name); generalized to accept FACE members too — see
   "Groups — data model" below.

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
  cancel shape as `RecolorSession`, writing literal `EdgeData` fields (`stroke, width, roughness,
  bowing, sketch_passes, dash_length, dash_gap, cap, join, line_count, line_gap`) directly onto
  every target edge — there's no style-library id to resolve instead, `EdgeData` never had one.
  One edge id (middle-click), a whole chain's ids (shift-click), or a FACE's whole boundary (see
  `OUTLINE_STYLES.md`'s "Outline redesign") all just go through `begin(edge_ids)`.
- `ui/color_edit_popup.gd` gained a third mode, `edit_segment(...)` — same width/sketch/cap/join/
  dash/lines controls as `edit_outline(...)` (factored into a shared `_seed_style_controls` helper),
  minus the name field and "Delete style" button (a raw segment isn't a named library entry).
  Resolves to `segment_committed`/`segment_cancelled` instead of `outline_committed`/
  `outline_cancelled` — the existing granular `*_previewed` signals (color/width/sketch/cap/join/
  dash/lines) are reused as-is, mode-independent.
- `main/line_tool_controller.gd` (`LineToolController`) — a small coordinator mirroring
  `OutlineStylesController`'s "own popup instance" pattern (see `../../CLAUDE.md`'s "The shell
  delegates whole feature clusters..."): owns its own `ColorEditPopup` (segment mode only) +
  `RawStrokeEditSession`, exposes `open_segment_editor(edge_id, at)` /
  `open_whole_line_editor(edge_ids, at)`, and accumulates the popup's per-field `*_previewed`
  signals into a local `_live` Dictionary re-sent to `RawStrokeEditSession.preview()` each tick
  (there's no persistent "style" object to mutate in place, unlike `OutlineStylesController`).
- Wiring: `editor_shell._on_canvas_middle_clicked`'s `EDGE` branch checks
  `TopologyOps.face_owning_boundary_edge` first — a face-owned edge opens the whole-shape editor
  (see `OUTLINE_STYLES.md`), everything else (`is_standalone_edge`) opens the segment editor; there
  is no third "plain color popup" case left, every edge is one or the other.
  `features/tool_controller.gd._on_pressed` gained a check ahead of its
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

- `EdgeData.group_id: int = -1` (`documents/edge_data.gd`) / `FaceData.group_id: int = -1`
  (`documents/face_data.gd`) — which Group a standalone line's edges, or a face, belongs to, or -1
  (ungrouped). Both serialize like `hidden`/`name` (sparse — omitted when -1). A grouped face's own
  `group_id` is the sole membership marker for that member — its boundary edges are **not** stamped
  (they've never been separate Layers-panel rows, grouped or not, so there's nothing to keep in
  sync at the storage level; see `set_group_hidden` below for how hide still cascades to them).
  Because `FaceStore`/`EdgeStore` have independent id counters, a face id and an edge id can
  collide — every place that identifies a group member therefore carries its `kind`
  (`SelectionModel.Kind.FACE`/`EDGE`) alongside the bare `seed_id`, as a `{"kind","seed_id"}` pair,
  not a bare int.
- `documents/group_data.gd` / `documents/group_store.gd` (`GroupData`/`GroupStore`) — mirrors
  `LayerData`/`LayerStore`'s minimal CRUD shape (`id, name, layer_id` + add/remove/rename/JSON),
  minus a `visible`/`order` field: a Group's visibility is derived from (and toggling cascades to)
  its members' own `hidden`, same as a shape row's eye toggle; its position among sibling rows
  is derived positionally from its members' own z-order, not stored separately. No member-list field
  either — membership stays *derived* by scanning `group_id` on both `FaceStore` and `EdgeStore`.
  `locked: bool = false` IS a real stored field (unlike visible/order) — mirrors `LayerData.locked`,
  since lock gates Picker hit-testing rather than something derivable from members (`GroupStore
  .set_locked`/`is_locked` mirror `LayerStore`'s own pair). `AssetDocument.groups: GroupStore` is a
  top-level field; `FORMAT_VERSION` → 32 (30 added `EdgeData.group_id`/`groups`, 31 added
  `FaceData.group_id`, 32 added `GroupData.locked`).
- `TopologyOps.create_group(doc, layer_id, member_seeds: Array[Dictionary], name) -> int` — each
  entry `{"kind", "seed_id"}`. Refuses (returns -1) if fewer than 2 members, a FACE member doesn't
  exist or lives on a different layer, an EDGE member isn't a standalone line or lives on a
  different layer (a Group is layer-scoped, same as a shape). Stamps `group_id` on the face itself
  for a FACE member, or on every edge in the member chain for an EDGE member (cascade, same idiom
  `set_shape_hidden` already uses for `hidden`).
- `TopologyOps.ungroup(doc, group_id)` resets every member face's/edge's `group_id` to -1 and
  removes the `GroupData` — the shapes themselves are untouched.
- `TopologyOps.duplicate_group(doc, group_id) -> int` — clones every member (FACE and/or EDGE) onto
  the same layer, offset by (1,1) cells (same offset `ClipboardOps.PASTE_OFFSET` uses for a
  single-shape duplicate, kept as a local literal since `topology_ops.gd` has no dependency on
  `ClipboardOps`), then wraps the clones in a brand-new Group named `"<original> copy"` via
  `create_group`. Self-contained (mirrors `duplicate_layer`, not `ClipboardOps`): a shared `_dup_vertex`
  map means two members sharing a vertex still share the clone, same as `duplicate_layer`'s own
  vertex-sharing behavior. Backs the Layers panel Group row's right-click "Duplicate".
- **Picker lock gating** (`features/picker.gd`) — `nearest_edge`/`topmost_face` skip a face/edge
  whose `group_id`'s Group is locked (`doc.groups.is_locked(group_id)`), the same "still drawn, just
  unpickable" treatment a locked layer already gets, checked independently of the entity's own
  layer lock state. Box-select (`EditTool._box_edges`/`_box_faces`) is untouched — it already only
  checks layer-level visible/locked, not per-shape `hidden` either, so this doesn't introduce a new
  inconsistency, just follows the existing one.
- `TopologyOps.set_group_name`/`set_group_hidden`/`is_group_hidden` — name passthrough to
  `GroupStore.rename`; hidden cascades to every member (a FACE member reuses
  `set_shape_hidden(doc, FACE, fid, hidden)`'s own face+boundary cascade, an EDGE member is hidden
  directly, same shape as `set_shape_hidden`'s EDGE-kind branch); `is_group_hidden` is true only
  when every member is hidden (no separate stored flag — read-time derived, matching the
  no-`visible`-field decision above; a FACE member's own `hidden` is a reliable proxy since
  `set_group_hidden` keeps its boundary in sync).

## Groups — `layer_shapes` nesting

`TopologyOps.layer_shapes(doc, layer_id)` (`features/topology_ops.gd`) walks faces then standalone
chains in z-order same as before; a face or chain whose `group_id != -1` is no longer emitted as its
own top-level `FACE`/`EDGE` entry — the *first* time any member of that group is encountered
(whichever kind, faces are walked first), one
`{"kind": SHAPE_KIND_GROUP, "seed_id": group_id, "member_shapes": Array[Dictionary]}` entry is
emitted at that position (marking the group as seen so it's never re-emitted), nesting the same
per-face/per-chain dicts the ungrouped case already produces — a `group_shapes` map is shared across
both the face and edge passes so a mixed group's members land in one entry regardless of which kind
is encountered first. `SHAPE_KIND_GROUP` is a plain sibling constant on `TopologyOps` (not a
`SelectionModel.Kind` — Groups aren't SelectionModel-selectable entities), used purely as a
UI-dispatch tag.

## Groups — Layers panel UI (`ui/layers_panel.gd`)

- **Multi-select** on `_ShapeRow`: a local `_selected_shape_keys: Dictionary` (keyed by
  `"layer:kind:seed"`, UI-only, independent of the document's `SelectionModel`) — ctrl/shift-click
  toggles a row into it (repurposing `PanelRow`'s base `_is_active` field, unused by a bare shape
  row otherwise, as the "multi-selected" highlight) instead of selecting on canvas; a plain click
  still selects on canvas exactly as before and clears the set.
- **Right-click context menu** on a shape row (new — a bare shape row had none before): if the
  right-clicked row isn't already part of the multi-select, right-clicking it replaces the
  selection with just that row (mirrors common "right-click selects first" UX); only offers
  "Group" once the (possibly just-replaced) selection is ≥2 rows, all on the same layer — FACE and
  EDGE rows freely mixed — otherwise no menu pops at all, same as today's no-context-menu default. A
  second, dedicated `_shape_popup` (mode-flagged `_ShapePopupMode.GROUP_LINES`/`GROUP_ROW`) is used
  instead of the layer row's own `_popup`, to avoid id collisions between the two menus' `_MenuId`
  enums.
- **`_GroupRow`** (new `PanelRow` subclass, same idiom as `_Row`/`_ShapeRow`): chevron expand/
  collapse (own `_group_expanded: Dictionary` in `LayersPanel`, mirrors `_expanded`'s layer-level
  pattern), eye toggle → `TopologyOps.set_group_hidden`, lock toggle → `doc.groups.set_locked`
  directly (no cascade to derive, unlike hidden) — both icons right-aligned in the same order as
  `_Row`'s own (eye left of lock), drawn at the same 6px radius `_ShapeRow`'s eye already used
  (unified with `_Row`'s eye/lock too, previously a slightly larger 7px — purely a visual-
  consistency pass, no behavior change), inline rename (free via `PanelRow`'s shared machinery) →
  `TopologyOps.set_group_name`, right-click → "Duplicate" (`group_duplicate_requested` →
  `TopologyOps.duplicate_group`) / "Ungroup" (`TopologyOps.ungroup`), both via the
  `_ShapePopupMode.GROUP_ROW`/`_GroupMenuId` pair. Expanded member rows are plain `_ShapeRow`s built
  via the same `_make_shape_row` helper, just with a nonzero `_indent` (`_GROUP_MEMBER_INDENT`) —
  `refresh()` adds the group row and its (if expanded) member rows as flat siblings directly into
  `_list`, matching the existing flat-list convention (no wrapper container), rather than nesting a
  sub-`VBoxContainer`.
- No drag-reorder for a whole Group as a unit in this pass — deliberately out of scope; add later
  if wanted, reusing the same z-order-cascade idiom `reorder_shape` already rides on.
- **Drag-and-drop into a Group** — a second, opt-in path onto an existing Group alongside the
  multi-select-then-right-click "Group" flow (which always mints a brand-new one). Any `_ShapeRow`
  (top-level, or already another Group's member) can be dragged and dropped either onto a
  `_GroupRow`'s own header, OR onto/between one of that Group's already-expanded member rows (see
  `_ShapeRow.set_member_of_group`/`group_member_drop_requested` below) — either way it joins (or
  moves it into, if it was already in a different Group) that Group —
  `TopologyOps.add_to_group(doc, group_id, kind, seed_id)`, the single-member counterpart to
  `create_group`. `_GroupRow` is a drop target only (no `_get_drag_data` override — a whole Group
  can't itself be dragged into another Group), gated same-layer-only like every other Group op, with
  an accent-outlined hover state (`_drop_hover`) while a valid drag is over it. Reuses the exact
  `{"shape_row": true, "layer_id", "kind", "seed_id"}` payload `_ShapeRow`'s own reorder drag already
  produces — no new drag-source code needed.

  **A Group's own member rows are ALSO a join-target, not just the header** (added same day as the
  fix below, once the header-only version shipped and a user reported dropping "inside" a Group —
  onto/between its member rows — silently doing nothing). `_ShapeRow` gained
  `_member_group_id`/`set_member_of_group(id)` (set only for member rows, by `_make_shape_row`'s
  optional trailing param, at the member-row construction call site in `refresh()`) and a
  `group_member_drop_requested(kind, seed_id)` signal; `_can_drop_data`/`_drop_data` branch on
  `_member_group_id != -1` to switch from sibling-reorder semantics (same layer AND same kind, shows
  the before/after line marker) to group-join semantics (same layer only, ANY kind — a Group mixes
  FACE/EDGE freely and `add_to_group` has no position concept, so no marker). **Real bug the
  regression test caught**: the self-drop guard (`dragged seed_id == this row's own seed_id`) has to
  be kind-aware in the group-join branch — FACE ids and EDGE ids are independent counters, so a
  dragged FACE can numerically collide with an unrelated member EDGE's id and get wrongly rejected as
  "dropped onto itself" if the kinds aren't compared too. `LayersPanel._make_shape_row`'s member-row
  call site wires `group_member_drop_requested` the same way `_GroupRow.member_drop_requested`
  already was, straight to `shape_group_join_requested.emit(kind, seed_id, member_of_group_id)`.

- **Shipping the header-only version above surfaced a real, pre-existing bug, and took three rounds
  to actually fix**: every row's drag never visibly started in the live app at all (invisible to unit
  tests, which call `_get_drag_data`/`_can_drop_data`/`_drop_data` directly rather than through
  Godot's real gesture detection — see CLAUDE.md's Gotchas entry on Control drag sources getting
  freed mid-gesture). Three refresh paths all independently rebuild the Layers panel's row list
  (`queue_free`s every row and creates fresh ones) synchronously enough to free the very row a
  press-and-hold gesture is using as its `Viewport.gui.mouse_focus` drag source, before the drag ever
  gets a chance to start:
  1. `LayersPanel`'s own row-press handlers (`_on_shape_row_selected` etc.) called `refresh()`
     directly — fixed first by deferring one idle-frame tick.
  2. That one-frame defer wasn't long enough for a *real* press-and-hold (many frames pass before the
     drag threshold triggers) — re-checking via a **self-requeuing `call_deferred`** was tried next,
     and looked right (parse-clean, full suite green), but Godot's `MessageQueue.flush()` drains a
     message a deferred call itself enqueues *within that same flush pass*, not the next real frame —
     so while the button stayed down the requeue spun synchronously, hanging then crashing the built
     EXE on any real hold. Fixed by switching to a coroutine that `await get_tree().process_frame`s in
     a loop instead — a genuine frame-boundary yield.
  3. Even with that fix in both `LayersPanel._deferred_refresh` and
     `editor_shell._deferred_refresh_layers`, the drag *still* never started — temporary `DebugLog`
     tracing at the row's own press/release/first-motion and at `_get_drag_data`/`_can_drop_data`/
     `_drop_data` showed a press logged and then total silence. Root cause: a *third*, independent
     refresh path nobody had touched — `editor_shell._on_layer_shape_select`/
     `_on_group_select_requested`/`_on_layer_select` all call `_selection.clear()` synchronously
     mid-press, which emits `SelectionModel.changed`, routed by `_on_selection_changed` to
     `_queue_layers_refresh()` — a *plain one-shot `call_deferred`* that never checked mouse-button
     state at all, rebuilding on the very next frame regardless of hold. Fixed by giving its flush
     (`_flush_layers_refresh`) the same `await get_tree().process_frame` wait as the other two paths.
- **`editor_shell` handlers that only ever called `_doc.emit_changed()` (redraw) without also
  calling `_mark_dirty()` (schedule the debounced disk write) silently didn't persist across a
  session** if that was the last edit before quit — a real bug first found in
  `_on_group_rename_requested`/`_on_group_visibility_set`, then swept for and fixed everywhere else
  the same gap existed: `_on_layer_rename`/`_on_layer_visibility`/`_on_layer_lock`/
  `_on_shape_rename_requested`/`_on_shape_visibility_set`/`_on_pattern_recipe_deleted`/
  `_on_ref_opacity`/`_on_layer_opacity_committed`/`_on_layer_color_tag_cleared`/the layer-color-tag
  branch of `_on_recolor_commit`. `_on_group_lock_set` (this pass' new handler) was written
  correctly from the start. Every other `_doc.emit_changed()` call site was checked and found to
  already reach `_mark_dirty()` some other way (mostly `ToolContext.end_change()` →
  `editor_shell._after_model_change()`, which calls it directly) — if a future handler adds a raw
  `_doc.<store>.set_*(...)` write outside that path, it needs its own explicit `_mark_dirty()` call,
  same as every fix above.
- **A member's `kind` travels with it end to end**, not just at `layer_shapes` — `group_requested`/
  `group_select_requested`'s `member_seeds: Array[Dictionary]` param, `_selected_group_ids[gid]
  ["seed_ids"]`, and `_emit_panel_selection`'s resolution back into `panel_selection_changed` all
  carry `{"kind","seed_id"}` per member rather than a bare seed id. This mattered less when Groups
  were EDGE-only (every member was implicitly the same kind); once a FACE member became possible,
  a bare int became ambiguous (a face id and an edge id can collide) — `_emit_panel_selection` used
  to hardcode `SelectionModel.Kind.EDGE` for every group member, which would have silently resolved
  a FACE member through `TopologyOps.connected_component` with the wrong kind.
