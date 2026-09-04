# Border shapes — a live-linked, one-per-shape outward-offset face painted behind its parent

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture
map and Standing decisions sections).

## What it is

Replaced the old named-template Outline Styles system entirely (see CLAUDE.md's "Lines and Outlines
were fully removed" standing decision, 2026-08-18). A Border is not a stroke — edges paint nothing of
their own anymore — it's an ordinary second **face**, offset 1 grid unit outward from its parent
shape's own boundary, painted immediately behind it, and kept in sync automatically as the parent is
edited. One per shape max. Added/removed via the parent shape's own Layers-panel row: right-click →
"Add Border" (hidden once the shape already has one) / the Border's own row → "Remove Border".

## Data model

`FaceData.border_of: int` (default `-1` = not a border; otherwise the id of the parent face this face
is a live-linked Border for). No reverse-lookup field on the parent — "does face X already have a
border" is a cheap linear scan (`TopologyOps.find_border`), the same idiom `boundary_edge_ids` already
uses to scan for an edge's owning face. A Border's vertices/edges are ordinary `VertexStore`/
`EdgeStore` entries like any other face's — nothing about the store schema is Border-specific beyond
that one field.

## Creation — `TopologyOps.add_border(doc, face_id) -> int`

1. Refuses (`-1`, no-op) if `face_id` already has a border (`has_border`) or is itself a border
   (`is_border_face`) — enforces the one-per-shape cap and forbids a border-of-a-border.
2. Reads the parent's current boundary loop points and offsets them outward via
   `TopologyOps._inset_loop(pts, -1.0)` — the same polygon-offset helper Duplicate & Scale's INSET
   mode already uses for its own inward shrink; a *negative* distance grows the loop outward instead
   (see that function's own doc comment). Same caveat it always carried: not a general
   straight-skeleton/Clipper implementation, so a concave corner sharper than the offset distance can
   self-intersect — accepted for this project's grid-based shapes, same as everywhere else `_inset_loop`
   is used.
3. Each offset point is rounded to the nearest 0.1 grid cell (`TopologyOps.snap_decimal`) — a polygon
   offset's corners are generally irrational at unit distance, same "decimal grid, never finer" cap
   every other fractional-placement feature in this codebase follows (curve/gradient handles, Add-Line
   ribbon offsets).
4. Builds a fresh closed face + boundary edges from those points (`vertex_at_or_create` +
   `connect_vertices` per side, then `doc.faces.add`) — genuinely new vertex/edge ids, never sharing
   the parent's own.
5. Each new border edge then has the *corresponding* parent edge's curve carried onto it
   (`TopologyOps._copy_border_edge_curve`) if that parent edge is bowed — a straight-chord offset
   across a curved parent edge would cut inside the parent's own bulge, so a bowed parent edge makes
   its Border bow too. No real curve-offset math (Minkowski sum) is attempted: `cp1`/`cp2` are
   stored as *relative* offsets from the edge's own endpoints/chord-midpoint (see `EdgeData`'s class
   doc), so copying them verbatim reproduces the same relative bow at the border edge's own (offset)
   endpoints for free, already on the decimal grid the parent's handles were already snapped to —
   same "cheap approximation" every other offset helper in this file (`_inset_loop`,
   `ribbon_loop_points`) accepts. CUBIC's two handles are each anchored to a specific endpoint
   (Inkscape-style), so they're swapped when the parent and border edges disagree on which way
   they're stored relative to the shared loop-walk direction; QUAD's single handle is chord-midpoint-
   anchored and copies as-is either way.
6. Sets the new face's `border_of = face_id`, `name = "Border"`, and fill = a copy of the parent's
   current `fill` (simplest rule; refine later if a visually-distinct default is wanted).
7. `doc.faces.place_behind(border_id, face_id)` — an EXACT slot, not a step. This was
   `send_backward(border_id)` originally (a freshly-added face starts frontmost, one step back
   *usually* lands it directly behind its parent) — but "usually" fails the moment the layer holds
   any face added after the parent, e.g. a Shape Component instance created before the Border was:
   `[master, instance]` + a new border → one step back gives `[master, border, instance]`, i.e. the
   Border painting OVER its own parent. `FaceStore.place_behind` erases and re-inserts at the
   target's exact index instead, and `resync_borders` re-asserts it every tick (see below).

## Live link — `TopologyOps.resync_borders(doc) -> void`

**No single choke point exists for vertex-position mutation** in this codebase — `EditTool` drag,
arrow-key nudge, Mirror Shape/Flip Shape, Grid Scale Up/Down, and the alignment-snap magnet all write
straight to `VertexStore.set_pos` directly, none of them routed through one shared function a hook
could sit on. So Border's live-follow is a **full re-derive pass**, not an incremental per-vertex
update: for every face with `border_of != -1` whose parent still exists and still has the same loop
size, `resync_borders` recomputes the parent's current boundary points, re-runs the exact same
`_inset_loop(pts, -1.0)` + `snap_decimal` offset math `add_border` used to create it, and
`doc.vertices.set_pos(...)` each border vertex to its freshly-derived position — same ids, same
edges, same face, only positions move. Cheap (small polygon math per border), so it's safe to call on
every live-change tick, not just on commit — this is what makes a Border track its parent smoothly
*while* it's being dragged, not just snap into place after the drag ends (locked in as a deliberate
design choice, not a performance compromise: the recommended alternative — recompute only on commit —
was explicitly rejected in favor of live tracking).

**Hooked into `ToolContext.end_change()` and `emit_live_change()`** (`features/tool_context.gd`) —
the two places every real edit already funnels through to redraw the canvas and mark the document
dirty, so every tool that moves a vertex gets Border resync for free with zero per-tool wiring.

**Z-order is re-asserted on every pass too**, not just geometry: `doc.faces.place_behind(fid,
f.border_of)` runs before the loop-size guard, so anything that later lands a face between a Border
and its parent — a new sibling shape, a Shape Component instance, a Send Backward on the parent —
is corrected on the next tick. A Border has no independent z-order slot of its own by design (its
Layers-panel row isn't even draggable), so there's nothing user-authored for this to overwrite.

**Silently skips** a border whose parent is gone (deletion already cascades, see below — this is a
defensive fallback, not a real code path) or whose loop size no longer matches its parent's (e.g. a
vertex was inserted on the parent's boundary without a matching border rebuild) rather than guessing
at a mismatched vertex-to-vertex mapping. This is a known, accepted limitation: inserting a vertex on
a bordered shape's boundary desyncs its Border's loop size, and nothing currently re-derives the
Border's own vertex *count* to match — only existing-vertex positions get resynced. Not fixed here;
flag if it becomes a real workflow pain point.

## Query predicates

- `TopologyOps.has_border(doc, face_id) -> bool` / `find_border(doc, face_id) -> int` (`-1` if none)
  — linear scan over `doc.faces.ids()` for a face whose `border_of == face_id`.
- `TopologyOps.is_border_face(doc, face_id) -> bool` — true if `face_id` itself has `border_of != -1`.

## Locked geometry — selectable and deletable, never directly edited

A Border's vertices/edges are **derived**, not authored — `EditTool` never gates them explicitly
(there's no `TopologyOps.is_off_grid`-style lock predicate for a Border the way Free-mode geometry
has one), because `resync_borders` already overwrites any manual edit on the very next live-change
tick regardless of what the user just did to it. In practice this means a Border's vertices can be
dragged mid-gesture but snap back to the derived position the instant the gesture's `end_change()`/
`emit_live_change()` fires — the same effective "can't actually be moved" outcome, achieved by
overwrite-on-resync rather than an upfront refusal. Selection and delete are unaffected either way:
a Border stays fully selectable (so it can be picked to delete it directly, or so a parent-shape
Shape-mode click that floods through `connected_component` naturally includes it) and deletable —
deleting a Border directly just removes that one face + its own boundary edges, no cascade upward
onto its parent.

## Cascades

- **Parent delete cascades to its Border.** `TopologyOps.delete_shape(doc, seed_id)` collects the
  seed face's own `find_border` result alongside its own id before deleting faces, so deleting a
  bordered shape's Layers-panel row removes both faces together in one step (and reports the border's
  id in the returned `{"faces": [...]}` so the caller can reconcile `SelectionModel`).
- **Parent move-to-layer cascades to its Border.** `TopologyOps.move_shape_to_layer` re-layers the
  border face and its own boundary edges right after re-layering the parent's own shape unit.
- **Parent duplicate cascades to its Border, re-linked to the copy, not the original.**
  `TopologyOps.duplicate_layer` clones every face in a layer (borders included, since a Border is
  just an ordinary face to that loop) via a `fmap: Dictionary[int, int]` (old face id → new face id);
  a pass right after building `fmap` walks every newly-cloned face and, if its ORIGINAL's `border_of`
  pointed at another face that was ALSO cloned in this same pass, repoints the copy's `border_of` at
  the copy of the parent (`fmap[f.border_of]`) rather than leaving it pointing at the pre-duplicate
  original — otherwise `resync_borders` would keep re-deriving the new border's positions from the
  *old*, wrong-layer parent forever. The Layers-panel single-shape duplicate path
  (`editor_shell._on_layer_shape_duplicate`, via `ClipboardOps`) needs no equivalent fix: it already
  copies whichever faces are in the `shape_component`/clipboard blob verbatim including a Border's
  `border_of` field, and since clipboard-paste mints one fresh id per source id in the SAME blob (the
  border and its parent are always pasted together, sharing one `vmap`-equivalent), the copied
  border's `border_of` naturally lands on the copied parent already — no separate remap pass needed
  there the way `duplicate_layer`'s independent-per-face id minting requires one.

## Live link also re-derives curves, not just positions

`resync_borders` re-runs `_copy_border_edge_curve` for every parent/border edge pair on each pass
too (right after re-deriving vertex positions), so bending a parent edge mid-drag (or cycling its
curve kind, or letting Grid Scale/Mirror move it) keeps the Border's matching edge in sync the same
tick, not just re-snapped straight-line geometry.

## Layers panel — a nested, always-visible child row

`LayersPanel._add_shape_rows` (`ui/layers_panel.gd`) checks `TopologyOps.find_border` for every shape
row it builds; if found, it appends one more row entry immediately after the shape's own, indented one
further tree-depth step (`indent + _SUBLAYER_INDENT`, the same 16px step every other nesting level in
this panel uses), with `fallback_name = "Border"`. Unlike a layer's own shape-row list (which only
appears once its parent layer's chevron is expanded) or a sub-layer's own children, a Border row has
**no separate expand/collapse of its own** — it's simply always present right under its parent
whenever the parent's own row is visible, since there's at most one and nothing to disclose.

`_ShapeRow.is_border: bool` (set via `setup`'s trailing param) drives three behavior differences from
an ordinary shape row:
- **Not draggable** (`_get_drag_data` returns `null` outright) — a Border always renders directly
  under its parent; there's no independent z-order slot for it to be dragged into.
- **Context menu offers "Remove Border" instead of "Select .../Add Border"** — right-clicking a
  Border's own row (`LayersPanel._on_shape_context`, single-selection branch) checks
  `TopologyOps.is_border_face(doc, seed_id)` first and swaps in `_ShapeMenuId.REMOVE_BORDER` in place
  of the ordinary `ADD_BORDER` item the ✕ Delete/Select-family items above it are unaffected either
  way — `shape_remove_border_requested(seed_id)` just deletes that one face like any other shape
  delete would.
- **The parent's own row's context menu offers "Add Border" only when it has none yet** — the same
  `_on_shape_context` branch checks `TopologyOps.has_border` on a non-border seed and only appends
  `ADD_BORDER` when it's false, so a shape that already has a Border shows neither Add nor Remove on
  its OWN row (only its Border child's row offers Remove) — enforces the one-per-shape rule visibly,
  not just functionally.

Rename (double-click, `set_shape_name`) and the eye-toggle (`FaceData.hidden`, `set_shape_hidden`) are
both left fully enabled on a Border row — reusing the exact same per-shape mechanisms every ordinary
shape row already has, no Border-specific visibility/naming plumbing needed.

**Hiding the PARENT cascades to its Border** (`TopologyOps.set_shape_hidden` → `find_border`, face +
its own boundary edges). A Border is fully opaque and sits directly behind its parent, so hiding only
the parent just swapped one flat fill for a slightly bigger one — the shape still looked painted;
same reason the per-row preview-alpha dim cascades (CLAUDE.md's "Layers panel per-row preview
alpha"). One-way: a Border's own row eye hides only the Border (it has no border of its own).
`editor_shell._on_shape_visibility_set` fires a `_deferred_refresh_layers()` when a Border exists, so
its row's eye icon follows.

## Rendering / export / atlas bake — a Border is just another face, no special-casing

Because a Border is an ordinary `FaceData` entry with an ordinary z-order slot (one step behind its
parent, via `send_backward` at creation time — see above), every consumer that walks `doc.faces.ids_in_layer(...)`
in z-order already paints/exports/bakes it correctly with **zero Border-specific code**:
`CanvasView._draw_faces_and_edges`, `SvgExporter.to_svg`, `FaceBoundarySampler`, and
`StrokeBoundarySampler` (the atlas-bake sampler) all just see one more face at its own layer position.
The only place that DOES special-case `border_of` is `TopologyOps.layer_shapes` — it explicitly
excludes border faces from the Layers-panel's top-level per-shape row list (`if f.border_of != -1:
continue`), since a Border isn't its own top-level row, it's rendered as a nested child of its
parent's row (see the Layers panel section above).
