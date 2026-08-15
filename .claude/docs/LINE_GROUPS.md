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
   can be grouped: Layers-panel multi-select (ctrl/shift-click shape rows) → right-click → "Group".
   A "Group" is a **sub-layer** (`LayerData.parent_id`), not a separate data concept — see "Groups
   are sub-layers" below. Originally line-only (hence this doc's name); generalized to accept FACE
   members too, then unified with sub-layers once those shipped.

## Naming: a standalone line's fallback row label is "Line N", not "Shape N"

`LayersPanel._make_shape_row` used one shared `"Shape %d"` fallback for both FACE-kind and
EDGE-kind rows — misleading for a line, which isn't a "shape" in the everyday sense even though it
shares the same `layer_shapes`/`SelectionModel.Kind.EDGE` machinery. An EDGE-kind row without a
custom name now falls back to `"Line %d" % index` instead; a FACE-kind row is unaffected (still
`"Shape %d"`). Purely a display default — `index` is still the shared position counter
`refresh()`/`_add_shape_rows` already pass in (continuous across FACE/EDGE entries in a layer, and
independently restarting inside each sub-layer's own shape list), and a custom rename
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

## Groups are sub-layers (2026-08-11 — reverses everything below this point's original design)

The original `GroupData`/`GroupStore` scheme (a Group as its own thin data concept, `group_id` on
member `FaceData`/`EdgeData`) was retired outright and replaced: **a "Group" is now literally a
sub-layer** (`LayerData.parent_id`, see the "Layers panel: ... sub-layers" standing decision in
`../../CLAUDE.md`), not a separate concept. Groups predate sub-layers (`FORMAT_VERSION` 30-32 vs.
36), so there was no sub-layer mechanism to reuse when Groups first shipped; once sub-layers landed,
having two parallel "container of shapes, nested one level under a layer" mechanisms was redundant —
and the old `GroupData` was strictly weaker (no `opacity`/`color_tag`, no real z-order slot, no
"Delete" menu item, `hidden` only ever cascaded to members instead of being a real stored field).

- **`TopologyOps.create_group(doc, layer_id, member_seeds: Array[Dictionary], name) -> int`** kept
  its signature and validation (refuses fewer than 2 members, a FACE member that doesn't exist or
  lives on a different layer, an EDGE member that isn't standalone or lives on a different layer),
  but now calls `doc.layers.add_sub_layer(layer_id, name)` and then
  `move_shape_to_layer(doc, kind, seed_id, new_sub_layer_id)` for each member, instead of minting a
  `GroupData` and stamping `group_id`. Returns the new sub-layer id. Also refuses (-1) when
  `layer_id` is already itself a sub-layer — the existing one-level-of-nesting cap
  `add_sub_layer` enforces carries straight through, so you can't group shapes that already live on
  a sub-layer (that would need a second nesting level).
- **`TopologyOps.ungroup(doc, sub_layer_id)`** moves every shape currently on `sub_layer_id` back to
  its `parent_id`, then deletes the now-empty sub-layer (`delete_layer`) — same "shapes untouched,
  container dissolved" behavior as before, just expressed as ordinary layer operations.
- **No more `duplicate_group`/`add_to_group`/`set_group_hidden`/`is_group_hidden`/`set_group_name`**
  — a "Group" sub-layer is duplicated via the ordinary `duplicate_layer` (same behavior any layer
  gets: the copy lands directly above the source in z-order with **no positional offset**, unlike
  the old `duplicate_group`'s deliberate (1,1) offset — an accepted behavior change, not a bug, since
  there's no marker left to distinguish "this sub-layer came from a Group action" from any other
  sub-layer to special-case the offset for), hidden/renamed via the ordinary `LayerStore.set_visible`/
  `rename`, and joined via the ordinary `TopologyOps.move_shape_to_layer` (dragging a shape row onto
  the sub-layer's own row) — no dedicated "add to group" entry point needed since a sub-layer's
  membership is just "whichever shapes have this `.layer` id", not a separately-tracked list.
- **`layer_shapes`** lost its whole `SHAPE_KIND_GROUP`/`member_shapes` nesting branch — a grouped
  shape simply no longer appears in its *original* layer's `layer_shapes` result at all once
  `move_shape_to_layer` reassigns it; it shows up in the new sub-layer's own `layer_shapes(doc,
  sub_layer_id)` result instead, rendered by the exact same recursive `_add_layer_row`/
  `_add_shape_rows` path any sub-layer's shapes already used. No `SHAPE_KIND_GROUP` constant, no
  `member_shapes` wrapper dict, anymore.
- **`features/picker.gd`** lost its `group_id`/`doc.groups.is_locked(...)` lock-gating branches in
  `nearest_edge`/`topmost_face` — the existing `doc.layers.is_locked(layer_id)` check right above
  each already covers a former group's members, since their `.layer` is now literally the (possibly
  locked) sub-layer's own id. Same for the `group_id`-based lock check `TopologyOps.enclosing_loop`
  used to have (Face-mode bucket-fill's candidate-edge scan) — the layer-lock check already there
  covers it now.
- **`ui/layers_panel.gd`** lost the `_GroupRow` class, `_ShapePopupMode.GROUP_ROW`/`_GroupMenuId`,
  `_selected_group_ids`/`_group_expanded`/`_auto_expanded_groups`, and every `group_*`/`ungroup_*`/
  `shape_group_join_requested` signal except `group_requested` itself (kept — right-click "Group" on
  ≥2 multi-selected same-layer shape rows still emits it, `layer_id` + `member_seeds`, same as
  before; `editor_shell._on_group_requested` just calls the rewritten `TopologyOps.create_group` and
  sets the resulting sub-layer active). A "Group" row IS a `_Row` now — it gets Delete/Opacity/
  Color-Tag/rename/reorder/merge-down/full drag-and-drop for free, the same as any other sub-layer,
  with zero Group-specific rendering code left to maintain. Dragging a shape onto an existing "Group"
  sub-layer's own row reuses the generic `_Row._can_drop_data`/`_drop_data` → `shape_layer_drop_requested`
  → `TopologyOps.move_shape_to_layer` path every layer row already had — no bespoke "join a group"
  drag-drop code needed anymore.
- **A legacy file's old `"groups"` block + any `"group_id"` key on a face/edge migrates into a real
  sub-layer on load**, rather than being silently dropped the way most retired fields are — see
  `AssetDocument._migrate_legacy_groups`/`FORMAT_VERSION` 38 in `documents/asset_document.gd`. Unlike
  most past removals, Groups had real production data (this project's own `library.svgartdb`), so a
  dropped-key migration would have silently ungrouped real assets.

The bug-history notes below predate this unification and describe the old `_GroupRow`-based
implementation; kept for the historical debugging lessons (the `_mark_dirty` sweep and the
kind-must-travel-with-seed gotcha both still apply verbatim to the current code).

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

## Convert to Lines (2026-08-13)

Layers-panel shape-row right-click, FACE-kind rows only: **"Convert to Lines"** discards a shape's
fill/topology-as-polygon outright and reborns its resolved boundary as fully independent standalone
lines on a fresh sub-layer of the shape's own layer — `TopologyOps.convert_shape_to_lines(doc,
face_id, name := "") -> int` (`features/topology_ops.gd`, next to `create_group`/`ungroup`).
Confirmed design choice (not a default worth revisiting lightly): each boundary edge becomes a
**fully independent** line, not one shared-vertex closed polyline — a 4-sided shape's boundary
splits into 8 fresh vertices (2 private ones per edge), not the 4 shared corners the original face
had, so the Layers panel shows N separate "Line N" rows for an N-edge shape and dragging one line's
endpoint no longer drags its former neighbor's. Same one-level-of-nesting cap `create_group`/
`add_sub_layer` already enforce — refuses (-1) if the face's own layer is already itself a
sub-layer (the context-menu item is hidden in that case, mirroring how "Add Sub-layer" only shows
on a top-level layer row).

Mechanically: builds every clone (fresh `a`/`b` vertices + a brand-new `EdgeStore.add(...)` copying
`stroke/width/roughness/bowing/sketch_passes/dash_length/dash_gap/cap/join/line_count/line_gap`,
then `curve/cp1/cp2/extra_cp1/extra_cp2` by hand afterward, same manual field list `duplicate_layer`
already uses — there's no shared "clone this EdgeData's style" helper in the codebase) *before*
touching the source face, then `delete_face` (removes only the `FaceData`, leaves the original
edges/vertices alone), then sweeps up the now-source-less original boundary edges — but **only**
those `TopologyOps.face_owning_boundary_edge` (re-evaluated post-delete) no longer reports any other
owner for. This is the exact same hazard `delete_shape` already guards against (see its own doc
comment, `features/topology_ops.gd:1211-1230`): two adjacent faces can share one literal boundary
edge id (`boundary_edge_ids`/`find_between` dedup by vertex pair, not by which face "asked"), so
ripping out a still-claimed original would corrupt the neighboring face's boundary even though its
own Layers-panel row survives. A shared original edge is left completely untouched (still on its
original layer, still serving its neighbor) — the new sub-layer still gets its own independent
cloned line for that segment regardless, since cloning always happens before the cleanup check.
New lines get a blank `name` (falls back to the auto "Line N" display, per "Naming" above) and
default `hidden`/`outline_hidden` — this is a fresh derived shape, not an exact duplicate, so
nothing carries over that isn't part of the edge's own resolved stroke/curve data.

No `FORMAT_VERSION` bump — reuses `add_sub_layer`/`EdgeStore.add`/ordinary vertex adds, all
already-covered mutation shapes.

## Merge Lines (2026-08-15)

Layers-panel multi-select right-click, ≥2 same-layer EDGE-kind rows only: **"Merge Lines"** sits
next to "Group" in the same popup (`LayersPanel._on_shape_context`'s `all_lines` check — offered
only when every selected row is a line, `Group` stays offered regardless of kind mix) and welds the
selected lines into one connected line, instead of nesting them into a sub-layer.

`TopologyOps.merge_lines(doc, seed_edge_ids: Array[int]) -> int` (`features/topology_ops.gd`, next
to `merge_vertices`): resolves each seed to its own chain (`standalone_chain_containing`) and keeps
only the ones that are a simple open polyline — exactly two chain-local degree-1 vertices (its free
ends); a closed loop (zero free ends) or a branching chain (more than two) is left untouched, since
there's nothing unambiguous to weld. Then repeatedly finds the globally closest pair of free ends
belonging to two still-separate chains and welds them via the existing `merge_vertices` (averages
position — same "Figma-style" merge the Vertex-mode Merge Vertices toolbar button already performs
on a plain vertex selection), until one chain remains. This is nearest-neighbor stitching, not a
fixed pairing order, so 3+ selected lines chain together by proximity rather than only ever joining
the first two. Returns an edge id from the final merged chain (an arbitrary survivor, just proof one
exists), or -1 if fewer than 2 mergeable (simple-polyline) chains were found.

`LayersPanel.merge_lines_requested(layer_id, member_seeds)` mirrors `group_requested`'s exact
`{"kind","seed_id"}` member-seed shape; `editor_shell._on_merge_lines_requested` resolves each
seed's own `seed_id` (already known to be `SelectionModel.Kind.EDGE`) and calls
`TopologyOps.merge_lines` inside one undo step (`_ctx.begin_change()`/`end_change()`), then
`_refresh_layers()` — the merge collapses N rows down to 1, same as any other topology change that
changes the Layers panel's row count.

## Whole-layer editing for a lines-only layer (2026-08-13)

Middle-click a layer or sub-layer row (`ui/layers_panel.gd`'s `_Row`, not `_ShapeRow`) whose own
shapes are ALL standalone lines — at least one, no FACE among them (`LayersPanel
._shapes_are_lines_only`, computed alongside `_has_shapes` in `_add_layer_row`, stored on the row
as `_Row._lines_only` and set via `setup()`'s new trailing param) — opens the same whole-line
raw-stroke editor a single line row's own middle-click does (`RawStrokeEditSession`/
`LineToolController.open_whole_line_editor`), but scoped to **every** line on that layer at once
(`doc.edges.ids_in_layer(layer_id)`) rather than just one line's chain. A layer holding any FACE
shape, or an empty one, ignores middle-click entirely — same "FACE-kind row ignores middle-click"
convention `_ShapeRow` already follows, just at the layer level.

This is the natural companion to "Convert to Lines" above: that action's whole point is producing a
sub-layer made entirely of independent single-edge lines, and without this, editing all of them
together would mean middle-clicking (or shift-clicking) every single one — tedious for anything past
a handful of edges. `RawStrokeEditSession.begin(edge_ids: Array[int])` already accepted an arbitrary,
non-chain-connected edge id list (it just snapshots whichever ids are passed — no connectivity
assumption anywhere in it), so no session/editor changes were needed, only a new call site
(`editor_shell._on_whole_layer_edit_requested(layer_id, at)`) feeding it every edge on the layer
instead of one shape's `shape_outline_edge_ids`/`boundary_edge_ids`. Editing an individual line (its
own middle-click/shift-click, on canvas or its own row) is completely unaffected — it still only
ever collects that one line's own edge ids, since it's a different call site building a different,
narrower `edge_ids` list into the same session machinery. No new signal payload beyond `layer_id` +
`at` (`LayersPanel.whole_layer_edit_requested`) — the handler resolves the edge set itself, same
"signal carries intent, shell resolves geometry" split every other Layers-panel action already uses.

### Per-layer outline swatch

A lines-only layer whose lines ALL happen to share the exact same resolved stroke style also gets
its own outline swatch on the row (`_Row._has_outline`/`_outline_color`/`_outline_width`, drawn/hit
-tested via `_draw_outline_toggle`/`_outline_rect`, positioned left of the color-tag dot) — the
layer-row counterpart to `_ShapeRow`'s own swatch each line child already has. Clicking it fires the
exact same `whole_layer_edit_requested` signal middle-click does; it's an additional visible
affordance, not a separate action. `TopologyOps.layer_lines_share_style(doc, layer_id)` compares
EVERY `RawStrokeEditSession` field (`stroke, width, roughness, bowing, sketch_passes, dash_length,
dash_gap, cap, join, line_count, line_gap`) across the layer's own edges, not just stroke/width —
a swatch that implied uniformity on, say, color/width alone while cap/dash actually differed would
be misleading. `TopologyOps.layer_outline_info(doc, layer_id)` is the layer-wide counterpart to
`shape_outline_info`, but — unlike that function's own "first edge is representative" simplification
— returns `has_outline=false` (blank swatch, no glyph, no hit target) outright unless
`layer_lines_share_style` is true first. `LayersPanel._add_layer_row` only even calls it when
`_shapes_are_lines_only` is already true, so a layer holding any FACE never shows a swatch no matter
what its edges' styles happen to look like — `layer_lines_share_style`/`layer_outline_info` operate
directly on `doc.edges.ids_in_layer(layer_id)` and trust the caller for that "lines-only" precondition
rather than re-deriving shape kind themselves.
