# Border shapes — a live-linked, one-per-shape outward-offset face painted behind its parent

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture
map and Standing decisions sections).

## What it is

Replaced the old named-template Outline Styles system entirely (see `documents/asset_document.gd`'s
`FORMAT_VERSION` 41 history comment, 2026-08-18, for the full removal record). A Border is not a
stroke — edges paint nothing of
their own anymore — it's an ordinary second **face**, offset 1 grid unit outward from its parent
shape's own boundary, painted immediately behind it, and kept in sync automatically as the parent is
edited. One per shape max. Added/removed via the parent shape's own Layers-panel row: right-click →
"Add Border" (once the shape has one, the same menu carries "Remove Border", "Reset Border Shape" and
"Hide / Show Border" instead), or from the **Outline section** of the Paint column (below). A Border has no
row or tile of its own -- see "Layers panel -- folded into its shape" below.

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
4. Builds a fresh closed face + boundary edges from those points (`doc.vertices.add` +
   `connect_vertices` per side, then `doc.faces.add`) — genuinely new vertex/edge ids, never sharing
   the parent's own, and deliberately NOT `vertex_at_or_create`: a border corner routinely lands on
   the exact cell another shape already occupies, and sharing that vertex would have two owners
   fighting over one position every tick (see "Hand-editable geometry" below).
5. Each new border edge then has the *corresponding* parent edge's curve carried onto it
   (`TopologyOps._copy_border_edge_curve`) if that parent edge is bowed — a straight-chord offset
   across a curved parent edge would cut inside the parent's own bulge, so a bowed parent edge makes
   its Border bow too. No real curve-offset math (Minkowski sum) is attempted: `cp1`/`cp2` are
   stored as *relative* offsets from the edge's own endpoints/chord-midpoint (see `EdgeData`'s class
   doc), so copying them verbatim reproduces the same relative bow at the border edge's own (offset)
   endpoints for free, already on the decimal grid the parent's handles were already snapped to —
   same "cheap approximation" every other offset helper in this file (`_inset_loop`) accepts.
   CUBIC's two handles are each anchored to a specific endpoint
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
`_inset_loop(pts, -border_width)` + `snap_decimal` offset math `add_border` used to create it (at the
default 1.0, see "Width" below), and
`doc.vertices.set_pos(...)` each border vertex to that freshly-derived position PLUS whatever the
user hand-edited on top of it (see "Hand-editable geometry" below) — same ids, same edges, same
face, only positions move. Cheap (small polygon math per border), so it's safe to call on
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
flag if it becomes a real workflow pain point. The default toolbar's **Split** button
(`TopologyOps.split_face`) hits the exact same wall — it refuses to run on a Border face itself
(`split_candidate_face` checks `border_of == -1`), but splitting a shape that *has* a Border leaves
the Border frozen on whichever half kept the original face id, same as this.

## Width — `FaceData.border_width` (2026-09-24)

A Border is offset 1 cell outward when it is added, and nothing in the UI changes that. Only a
whole-document scale does: `TopologyOps._scale_document_extras` multiplies `border_width` by the factor,
the same way it scales stroke widths and `border_offsets`, and `resync_borders` offsets by it. Before
this the offset was a hard-coded `-1.0`, so a shrunk asset kept a 1-cell rim whose miter spikes
(`_inset_loop` is a naive miter offset -- a sharp tip spikes by `1 / sin(half angle)`) no longer
shrank with the art. Fit Canvas's frame search then kept shrinking the art to make room for a rim that
could not shrink: maga_cc fitted to 8 cells at a factor of 0.0116 instead of ~0.31, dropping 81
shapes (FIT_CANVAS.md). Persisted only when it differs from 1.0 (`FaceData.to_json`), so every
existing Border serializes exactly as before, and no FORMAT_VERSION bump. Every copy path carries it:
paste (`ClipboardOps`), `duplicate_layer`, a Component instance (`ComponentOps`) and a Shape Component
instance's own Border (`ShapeComponentOps._sync_border`).

## Query predicates

- `TopologyOps.has_border(doc, face_id) -> bool` / `find_border(doc, face_id) -> int` (`-1` if none)
  — linear scan over `doc.faces.ids()` for a face whose `border_of == face_id`.
- `TopologyOps.is_border_face(doc, face_id) -> bool` — true if `face_id` itself has `border_of != -1`.

## Hand-editable geometry, fixed vertex count

A Border's vertices and edge curves **are** hand-editable — drag a border vertex in Vertex mode,
bend a border edge in Curve mode — and the live link keeps working underneath, because the edit is
stored as a delta layered *on top of* the derived shape rather than replacing it.

- **Vertex position** → `FaceData.border_offsets` (border vertex id → world-space delta, persisted).
  `resync_borders` writes `derived + offset` on every pass, so a tweaked Border still follows its
  parent everywhere the parent goes.
- **Edge curve** → `EdgeData.border_authored` (persisted bool). Once true,
  `_copy_border_edge_curve` stops overwriting that edge from the parent and the user's own bow
  stands. Every user-facing curve mutator on `EdgeData` (`set_control_from_world`,
  `set_kind_converted`, `mirror_slot`, `add_extra_handle`/`remove_extra_handle`) sets
  it — that IS the choke point, living in the data class instead of scattered across gestures.
  `_copy_border_edge_curve` writes the fields directly, so it never marks its own writes.

### How a hand edit is detected without a choke point

Vertex positions have no single mutation choke point (the very reason `resync_borders` exists), so
`_resync_border_vertex` infers the edit instead. `FaceData.border_derived` — a **transient** dict,
deliberately never serialized — holds the pre-offset position the previous pass derived, so
`previous derived + current offset` is exactly what this function last wrote. Anything else found in
the store came from the user, and that difference is folded into the offset.

**Recording is skipped whenever the derived position itself changed this tick**, i.e. the parent
moved. That guard is what stops whole-document transforms (`scale_grid_up`/`_down`,
`scale_document_around` — each of which moves a Border's own vertices *and* its parent's) from being
mistaken for hand edits and baked in permanently. It costs exactly one case: a gesture dragging a
parent vertex and a border vertex in the same tick doesn't record the border half. Because
`border_derived` is transient, an undo (which round-trips the whole document through JSON) simply
reseeds it, so no spurious offset appears on the tick after an undo either.

**Known limitations**, accepted in the same spirit as the loop-size one below: an offset is a plain
world-space delta, so it does NOT scale with Grid Scale and does NOT mirror when the parent is
mirrored — the tweak keeps its absolute size and direction.

### Reset

The shape row's context menu carries **"Reset Border Shape"** (`TopologyOps.reset_border_edits`,
greyed out via `border_has_edits` when there's nothing to drop): clears every offset and every
`border_authored` flag, so the next pass re-derives the pure 1-unit offset again.

### What stays locked: the vertex COUNT

The live link is an index-for-index mapping onto the parent's loop, so adding or removing a border
vertex desyncs it permanently. `TopologyOps.is_border_vertex`/`is_border_edge` gate every path that
could: `insert_vertex_on_edge` returns -1 on a border edge (and `EditTool`'s Vertex- and Edge-mode
insert presses skip it outright, so no empty undo step even opens), `EditTool`'s right-click
dissolve skips a border vertex, and `editor_shell._delete_selected` skips border vertices/edges.
Selecting the Border **face** and deleting still removes the whole Border — the sanctioned way out,
unchanged. A Border also stays fully selectable, so a parent-shape Shape-mode click that floods
through `connected_component` still includes it.

A Border's vertices are also always **freshly minted**, never `vertex_at_or_create`-shared with a
coincident vertex belonging to another shape (a shape instance's border corner lands exactly on its
master's corner, for one) — sharing would let a border drag move an unrelated shape, and would have
the two owners fight over one position every tick.

An **instance's** Border is the exception to all of the above: it's readonly geometry, its edits
mirrored from its master's Border. See `.claude/docs/COMPONENTS.md`'s "Shape Components".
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

## Layers panel — folded into its shape (no row, no tile)

A Border has **no Layers-panel row or tile of its own** (user rule, 2026-10-03). It used to be an indented
child row in List and a dashed tile beside its shape in Grid, and both read as a same-level sibling of the
shape. It is part of its shape's row/tile now:

- **Picture.** `LayersPanel._fold_borders` (run once per layer per refresh, from `_refresh_layer_shapes`)
  adds the shape's Border face to the entry's `member_ids`, its boundary edges to `edge_ids`, and sets
  `border_id`. Every consumer reads that one list -- the row icon and grid tile art, the layer composite
  icon, auto-expand, `ShapeHighlight`, the thumbnail cache key -- so none can disagree (a consumer with a
  different list would make `ShapeThumbnail.Cache` rebuild the unit back and forth).
  `ShapeThumbnail.paint_order` already sorts the Border behind its parent (`place_behind`), and
  `ShapeThumbnail.build` groups a compound's shared stroke over the OTHER members only: the Border is an
  ordinary face and must not fuse into it. The picture's bbox includes the rim (about +2 cells), so the hover
  card's size text and the Grid's "Relative" extent are Border-inclusive. A thumbnail ignores `hidden`, so a
  hidden Border still draws; the badge shows its state.
- **Badge.** `ShapeItem.has_border` (`set_border(present, hidden)`) draws a square-in-square glyph -- a slot in
  `_ShapeRow` between the kind badge and the side letters, the top-left cluster in `ShapeTile` -- dimmed while
  the Border is hidden. The tooltip and the hover card say "Border" / "Border (hidden)".
- **Menu** (the shape row's own right-click, `LayersPanel._add_border_items`): "Add Border" while it has none;
  once it has one, "Remove Border", "Reset Border Shape" (greyed until a hand edit) and "Hide Border" / "Show
  Border" (`_ShapeMenuId.TOGGLE_BORDER_HIDDEN`). The signals (`shape_remove_border_requested`,
  `shape_reset_border_requested`, `shape_border_hidden_requested`) carry the SHAPE's seed; the shell wraps it into
  the plural handlers, which refuse BEFORE `begin_change()` through the shared `TopologyOps.border_*_targets`
  predicates (no Border, nothing to reset, already in that state, shape hidden), so no dead undo step. A Shape Component instance's Border is re-minted every tick, so it gets
  neither Add, Remove nor Reset -- only Hide / Show (its hidden flag is never re-synced). Hide / Show is greyed
  while the shape is hidden: hiding the shape already hid its Border, and a visible Border behind a hidden shape
  is not a state to offer. Logs: `[border] add|remove|reset|hide|show shapes=N` (the shared handlers, see
  "Outline section" below).
- **Lighting.** A Border face selected on the canvas, or one of its vertices / edges picked on its own, lights
  its SHAPE's row: `member_ids` / `edge_ids` carry it through `ShapeHighlight`, and `TopologyOps.panel_row_seed`
  (part -> primary, Border -> its shape's row) keys the cheap `update_selection` path and the canvas-hover light.
  The Border itself is picked on the canvas; a shape row's click still selects the shape alone
  (`shape_component`, "Only the picked shape draws handles").
- **Multi-select.** A Border is never a unit of its own, so `_multi_shape_targets` skips a key naming one (a
  persisted selection from before it lost its row).

**Hiding the PARENT cascades to its Border** (`TopologyOps.set_shape_hidden` → `find_border`, face + its own
boundary edges). A Border is fully opaque and sits directly behind its parent, so hiding only the parent just
swapped one flat fill for a slightly bigger one — the shape still looked painted; same reason the per-row
preview-alpha dim cascades (`editor_shell._set_shape_preview_alpha`, canvas-only now: no row to update).
One-way: the menu's "Hide Border" / "Show Border" (`editor_shell._on_shape_border_hidden_requested`,
`set_shape_hidden` on the Border's own seed) toggles only the Border, as one undo step.
`editor_shell._on_shape_visibility_set` fires a `_deferred_refresh_layers()` when a Border exists, so the badge's
hidden state follows. A middle-click on the Border's rim on the canvas still hides just the Border
(`CanvasHide`), restorable with "Show Border".

## Outline section (Paint column) -- the second entry point

The toolbar's **Outline** toggle expands `OutlinePanel` at the bottom of the Paint column (STROKES.md "UI"),
whose **Border** block holds four buttons: Add Border, Remove Border, Reset Shape, Hide|Show Border. They act
on the SHAPES of the selected faces (`TopologyOps.border_shape_seeds`: a picked Border or a compound part
counts as its shape's row; Layer Border shapes are skipped). The toggle's own gate is the Stroke one
(`stroke_candidate_faces`: Face/Shape mode, 1+ eligible face), so the section cannot open on an
instance-only selection -- an instance's Hide Border stays a Layers-menu item.

Legality is ONE set of pure predicates shared with the Layers shape menu (`_add_border_items`,
`_multi_shape_targets`): `border_add_targets` (no Border yet, not a Shape Component instance),
`border_remove_targets` (has one, not an instance), `border_reset_targets` (has a hand-edited one, not an
instance), `border_hide_targets(hide)` (has one not already in that state, shape itself visible; allowed on an
instance). A button is enabled while its predicate is non-empty (`editor_shell._sync_outline_panel`); the
Hide button reads "Show Border" once nothing is left to hide but something is hidden.

The actions are the plural shell handlers `_on_shapes_add_border` / `_remove_border` / `_reset_border` /
`_border_hidden` (the Layers menu's single-row signals wrap one seed): each re-filters through its predicate and
refuses BEFORE `begin_change()` (a no-op pushes no undo step), then applies the whole batch as ONE undo step.
Remove drops the deleted Border (and its vertices/edges) from the selection. Log: one `[border] add|remove|reset|
hide|show shapes=N` line per action (Verbose: `in=` shape ids, `out=` Border ids).

Not exposed yet: `FaceData.border_width` (see TODO.md).
## Rendering / export / atlas bake — a Border is just another face, no special-casing

Because a Border is an ordinary `FaceData` entry with an ordinary z-order slot (directly behind its
parent, `place_behind` at creation and again every resync tick — see above), every consumer that walks `doc.faces.ids_in_layer(...)`
in z-order already paints/exports/bakes it correctly with **zero Border-specific code**:
`CanvasView._draw_faces_and_edges`, `FaceBoundarySampler`, and
`StrokeBoundarySampler` (the atlas-bake sampler) all just see one more face at its own layer position.
The only places that DO special-case `border_of` are `TopologyOps.layer_shapes` — it excludes border faces
from the Layers-panel's per-shape entry list (`if f.border_of != -1: continue`), since a Border has no row
or tile of its own — and the panel's `_fold_borders`, which folds it back into its parent's entry (see the
Layers panel section above).
