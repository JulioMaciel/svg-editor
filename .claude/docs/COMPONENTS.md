# Components & Instances — reusable, live-synced layer/sub-layer trees

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just a short pointer). Mirrors the Border
precedent (`.claude/docs/BORDER_SHAPES.md`) wherever the two overlap — read that doc too if you haven't;
this feature reuses its central idea (a full-re-derive live-sync pass, hooked into the same two
chokepoints) and extends it from "one derived face" to "a whole cloned layer tree with a persisted id
map."

## What it is

A Figma-Component-style reuse mechanism, scoped to one asset. Any top-level layer or sub-layer can be
marked a **Component** (`LayerData.component_master`); once marked, "Add Instance" clones it — and,
if it's a top-level layer with its own sub-layers, the whole tree — into a new **Instance** elsewhere
in the same asset. An instance stays live-synced to its master's topology (points/edges/faces, and any
of the master's own sub-layers) on every tool tick, the same way a Border stays synced to its parent
face. Each instance has its own independent position offset and horizontal-flip flag. An instance
starts **readonly** (position/flip only); "Allow Color Overrides" unlocks it so its own faces' flat-fill
color and vertex-paint color can be edited independently of the master and every other instance — but
**never its texture**, which always follows the master (mirrors `FaceData`'s own TINT-vs-TEXTURE axis
split, see `documents/face_data.gd`'s header comment). Re-locking an instance discards its color
overrides outright, snapping back to the master's own colors on the next resync.

Nesting is deliberately shallow: a component master can't itself be an instance, an instance's own
tree can never be marked a component, and a layer already inside one component/instance tree can't
independently join another — components never nest or overlap.

## Data model — new fields on `LayerData` (`documents/layer_data.gd`)

```gdscript
var component_master: bool = false        # explicit marker: this layer is a reusable component root
var instance_of: int = -1                 # ROOT-only: the master ROOT layer id this tree instances
var instance_root: int = -1               # every layer in an instance tree (root points at itself,
                                           # a cloned sub-layer points at its tree's root)
var instance_offset: Vector2 = Vector2.ZERO     # root-only, an ABSOLUTE anchor -- see below
var instance_flip_h: bool = false               # root-only
var instance_unlocked: bool = false             # root-only: false = readonly (position/flip only)
var instance_layer_map: Dictionary[int, int] = {}   # root-only: master layer id -> this tree's layer id
var instance_vertex_map: Dictionary[int, int] = {}  # root-only, global across the tree
var instance_edge_map: Dictionary[int, int] = {}    # root-only
var instance_face_map: Dictionary[int, int] = {}    # root-only
var instance_color_overrides: Dictionary[int, Color] = {}        # root-only: master face id -> flat-fill override
var instance_vertex_color_overrides: Dictionary[int, Color] = {} # root-only: master vertex id -> paint override
```

No new Store class — every prior schema bump added fields to the existing owning data class
(`border_of`, `tint_target`, ...); Component/Instance isn't a new entity kind, it's an annotation on an
existing Layer, so `LayerData` is the right owner. `instance_of == -1` gates everything else exactly
like `border_of == -1` gates a Border face's own fields.

**Why a persisted id map, unlike Border's stateless re-derivation:** a Border recomputes one small
offset polygon fresh every tick with nothing to remember between ticks. An instance's geometry is an
arbitrary multi-face/multi-layer clone, so resync needs to tell "this instance element already exists,
just update it" apart from "the master grew a new one, mint it" — that's what the four `instance_*_map`
dictionaries are for, keyed master-id → instance-id (ids are global per-store in this codebase, so one
flat map per element kind covers the whole tree, not one per layer).

## Sync engine — `features/component_ops.gd` (`class_name ComponentOps`)

New file rather than growing `features/topology_ops.gd` (already ~2000 lines) — the same SRP call this
codebase already made for `features/clipboard_ops.gd`, a comparably-scoped `TopologyOps`-dependent
feature.

### Creation — `ComponentOps.add_instance(doc, master_root_id) -> int`

Refuses (`-1`) if the master isn't `component_master`, or is itself instance-linked (no nested
instancing). Creates the instance root as a sibling directly above the master (`doc.layers.add`/
`add_sub_layer` + `reorder`, same placement `TopologyOps.duplicate_layer` uses), sets the link fields,
default anchor = the master's own current bbox top-left corner + `(1, 1)` (visible by default,
mirrors `ClipboardOps.PASTE_OFFSET`) via `_default_instance_anchor`, then calls
`_resync_one_instance` once — creation and every later tick share one code path.

**Naming**: if this is the FIRST instance of this master and the master's name carries a lone
directional word (`left`/`right`/`l`/`r`/`up`/`down`/`top`/`bottom`, case-preserving), the instance is
named with the opposite term instead of `"<name> instance"` — e.g. `"eye L"` → `"eye R"` — via
`ComponentOps._opposite_directional_name`, a wider-word-set OWN COPY of `TopologyOps
.opposite_directional_name` (that one stays left/right/l/r-only, since it also drives
`duplicate_layer`'s automatic horizontal flip on a match — a vertical up/down/top/bottom pair would
need a different flip axis there, out of scope for that call site). `add_instance` never auto-flips —
unlike `duplicate_layer`'s pairing of name-swap + flip, an instance's flip stays a separate, manually-
set transform (`set_instance_flip`/"Swap Horizontally") -- position instead moves via ordinary
canvas drag/nudge, see "Moving an instance" below. A SECOND instance of the same master
can't also be "the opposite," so it falls back to the plain `"<name> instance"` suffix, same as a
directionless name would from the first instance onward.

### Live link — `ComponentOps.resync_instances(doc) -> void`

Hooked into **`features/tool_context.gd`'s `end_change()` and `emit_live_change()`**, right alongside
`TopologyOps.resync_borders` (borders resync first — see "Composes with Border" below). A full
re-derive pass over every instance-root layer, for the same reason `resync_borders` is one: there's no
single choke point for vertex-position mutation in this codebase.

Per instance, `_resync_one_instance` does, in order:
1. **Layer reconciliation** (`_sync_layers`): computes the master's current tree (`[master_root] +
   children_of(master_root)`), mints a cloned sub-layer for any master sub-layer not yet mapped (or
   whose mapped instance layer was deleted by hand — self-healing), and deletes any instance-side
   layer whose master sub-layer no longer exists.
2. **Vertex/edge/face reconciliation**: for each element kind, prunes any instance-side element whose
   master counterpart is gone (also pruning any stale override entry), then mints any missing one.
3. **Attribute sync**, every surviving mapped element, unconditionally overwritten from the master (or
   an override dict) every tick:
   - Vertex position: reflected about the tree's own **live** bounding-box midline when
     `instance_flip_h`, then re-expressed as a coordinate LOCAL to that live bbox (`local -
     bbox.min`) before adding `instance_offset` — see "Moving an instance" below for why this
     local-coordinate step (not a plain translate) is what keeps an instance's position
     independent of the master's own translation.
   - Edge curve/`cp1`/`cp2`/`extra_cp1`/`extra_cp2`: copied from master, X-negated when flipped (an
     offset, so translation never applies to it — already fully captured by the transformed endpoints).
   - Face loop: rebuilt through the vertex map, **reversed when flipped** (winding correctness, same as
     `TopologyOps.flip_shape`'s `reversed_loop`). `name` (the Layers panel's shape-row custom name) and
     `pattern_recipe` are both always copied verbatim — never overridable. A gradient is cloned with
     `p0`/`p1` transformed the same way — never overridable either. A flat-filled master resolves to
     `instance_color_overrides[master_fid]` if present, else the master's own `fill`.
   - Vertex-color paint: `instance_vertex_color_overrides[master_vid]` if present, else mirrors the
     master's own `has_color`/`get_color`/`clear_color` state verbatim.
4. **`border_of` remap, in a SEPARATE pass after every face is minted** — not inline in step 3's loop.
   `master_face_ids` is z-order (a Border sits BEHIND its parent, see `TopologyOps.add_border`'s
   `send_backward`), so on a fresh instance's first resync the border is very often minted before its
   own parent — remapping `border_of` inline there would read a not-yet-populated map entry. A second
   pass, after the whole tree is mapped, reads `instance_face_map` once it's complete instead.

### Self-healing = free protection for locked instances

Because every mapped attribute is unconditionally overwritten from the master (or an override dict)
every tick, a **locked** instance's geometry/texture/gradient/vertex-paint are already protected with
**zero gating code anywhere else in the codebase** — `EditTool`, `PaintApply`, `RecolorSession` need no
awareness that a face/vertex might belong to a locked instance; any attempted edit just reverts on the
next `end_change()`/`emit_live_change()`. The only two things that must persist across ticks beyond the
id maps are the two override dicts, and those are written ONLY by the two `record_*` entry points below
— and only while that instance is unlocked.

**Geometry is never editable regardless of lock state, so its handles are never even offered.** Since
self-healing reverts a vertex/edge edit either way (position/flip stay readonly even when
`instance_unlocked` — only color overrides gate on that flag), letting Vertex/Edge/Curve mode show a
grabbable handle on an instance's own cloned vertex/edge was pure UX noise: the drag would silently
revert next tick with no error, which read as a bug. `EditTool._pick()`'s two picking calls run through
`_reject_instance_handle` (checks `ComponentOps.owning_instance_vertex`/`ShapeComponentOps
.owning_instance_vertex` on the hit vertex, or an edge's `a` endpoint), and `_curve_handle_target`
applies the same check to its selected-edge fallback — all three gated only in Vertex/Edge/Curve mode.
`CanvasView._draw_vertices` mirrors it on the rendering side (`_vertex_is_instance_locked`) so the dot
itself is never drawn in Vertex mode. **Shape mode is deliberately exempt** — dragging an instance
shape there moves the whole thing via `instance_offset` (see "Moving an instance" below), which is a
real, supported edit, not a deformation self-heal would fight.

## Override flow — 3 one-line hooks, everything else is self-healing

- `features/paint_apply.gd`'s `apply_flat` and `features/recolor_session.gd`'s `commit()`, right before
  `end_change()`: `ComponentOps.record_overrides(doc, face_ids, color)`.
- `features/paint_apply.gd`'s `apply_vertex_color`, right before `end_change()`:
  `ComponentOps.record_vertex_overrides(doc, vertex_ids, color)`.
- `features/paint_apply.gd`'s `clear_vertex_color`, right before `end_change()`:
  `ComponentOps.clear_vertex_overrides(doc, vertex_ids)`.

Each resolves the given ids via `owning_instance_face`/`owning_instance_vertex` (a linear scan, same
idiom `TopologyOps.find_border` uses) and writes only when that instance is unlocked — for a face
override, additionally only when the master face is itself flat-filled (`gradient == null`), mirroring
`FaceStore.set_tint_target`'s own flat-fill-only eligibility. Everything else (locked instance,
non-instance element, gradient-filled master) is silently ignored, the same "no-op rather than refuse"
idiom this codebase's other paint ops already use. `RecolorSession._restore()` (the cancel path) is
deliberately left untouched — it must stay a pure transient `set_fill`, never write the override dict,
or a cancelled preview would bake a spurious override outside any undo bracket.

`ComponentOps.set_instance_unlocked(doc, id, false)` clears **both** override dicts outright — locking
isn't just "stop accepting new edits," it snaps back to the master's own colors (both axes) the next
time resync runs.

## Detach — `ComponentOps.detach_instance(doc, instance_root_id) -> void`

Clears every `instance_*` field on the root back to defaults, and `instance_root = -1` on every cloned
member sub-layer. **No geometry/color copying needed** — resync always writes real, resolved values
into the instance's own `FaceData`/`EdgeData`/`VertexStore` entries every tick (never references), so
"freeze as plain data" is already true the instant the link is cleared — an emergent property of the
self-healing design, not extra code.

## Delete cascade — `masters_removed_by_layer_delete` / `instances_of_any` + `ComponentDeleteDialog`

Deleting a layer cascades into its own sub-layers (`TopologyOps.delete_layer`); if that would remove a
Component master with live instances, silently proceeding would orphan them. `main/editor_shell.gd`'s
`_on_layer_delete` calls `ComponentOps.masters_removed_by_layer_delete(doc, id)` first — `id` plus every
direct sub-layer that currently `find_instances`-has at least one instance — and, if non-empty, opens
`ui/component_delete_dialog.gd` (`ComponentDeleteDialog`, code-built `PopupPanel`, same click-outside-
cancels convention as `RenderCategoryPopup`) instead of deleting immediately. The dialog offers:
- **Delete Instances Too** — cascades `TopologyOps.delete_layer` over every affected instance root
  first, then the original delete, as one undo step.
- **Detach Instances** — `ComponentOps.detach_instance` over every affected instance root first (each
  freezes its current synced shape/colors permanently, per Detach above), then the original delete, as
  one undo step.

Deleting an instance layer directly, or duplicating/copying a master or instance
(`TopologyOps.duplicate_layer`/`ClipboardOps.copy_layer`+`paste_layer`), needs **no special-casing** —
neither path touches the new `LayerData` fields, so a duplicate/paste naturally comes out plain and
unlinked (verified by test, not just assumed — see `tests/unit/topology_ops_test.gd`'s Component/
Instance section).

## Query predicates

- `ComponentOps.is_component(doc, layer_id) -> bool` — reads `component_master`.
- `ComponentOps.can_become_component(doc, layer_id) -> bool` — not already a master, not part of any
  instance tree, and doesn't overlap another component (parent not a master; no child already is one).
- `ComponentOps.find_instances(doc, master_root_id) -> Array[int]` / `is_instance(doc, layer_id) ->
  bool` (a layer's tree root is its own `LayerData.instance_root`, `-1` outside any instance tree).
- `ComponentOps.owning_instance_face`/`owning_instance_vertex` — linear scan resolving a doc-local
  face/vertex id back to `{"instance_root", "master_*_id"}`, or `{}`.

## Composes with Border — zero instance-specific Border code

`ToolContext.end_change()`/`emit_live_change()` call `TopologyOps.resync_borders(doc)` **then**
`ComponentOps.resync_instances(doc)`. Borders resync first, so by the time instance resync runs, the
master's own Border geometry is already fresh — instance resync then transform-copies those
already-correct vertices onto the instance's own cloned border, and the `border_of` remap pass (above)
repoints it at the instance's own cloned parent. No Border-aware code exists anywhere in
`component_ops.gd` beyond that ordinary `border_of` field copy — see
`tests/unit/component_ops_test.gd`'s border-integration test for the composition proven end-to-end.

## Moving an instance — ordinary canvas drag/nudge, not a popup

An instance's `instance_offset` moves the same way any other shape/layer does: drag it (Shape mode
for a shape instance's own face, Layer mode for a layer instance's own tree) or nudge it with
WASD/arrow keys — including as PART of a larger drag/nudge that also touches other, unrelated
geometry (e.g. Layer mode dragging a whole layer that holds a plain shape and a Shape Component
Instance side by side, or a parent layer whose sub-layers mix a Component master/instance with
plain sub-layers). There's no dedicated "move" UI — `EditTool`'s drag (`on_dragged`) and
`editor_shell.gd`'s `_nudge` each check, once per gesture,
`ShapeComponentOps.instances_intersecting_vertex_set`/`ComponentOps.instances_intersecting_vertex_set`:
every instance whose own vertex set (`instance_vertex_map.values()`) shares AT LEAST ONE member
with the vertex set about to move — a whole selection, a PARTIAL one (say, one face out of a
multi-face layer-instance's tree), or a MIXED one that also includes ordinary/master vertices —
gets its own share of the gesture's delta redirected into its `instance_offset` instead of relying
on the raw `VertexStore` write every touched vertex still gets; resync then recomputes the correct
final positions from the new offset the same frame/keypress, and simply overwrites whatever the raw
write left on the instance's own vertices in the process. (An earlier version of this matched only
an EXACT whole-instance selection via `instance_owning_exact_vertex_set` — a partial or mixed
selection fell through to the raw-write path alone, which the very next resync's self-healing
overwrite then reverted, so an instance dragged only as part of a bigger selection appeared to not
move at all. That predicate is gone now; every match runs through the same offset-redirect.)
`EditTool` snapshots each matched instance's offset at press time
(`_move_shape_instances`/`_move_layer_instances`, mirroring `_orig_pos`'s per-vertex role) so the
whole drag computes `orig_offset + delta` every frame for each one independently, exactly like an
ordinary vertex drag computes `orig_pos + delta` — no rounding: `instance_offset` is a `Vector2`
(not `Vector2i`) specifically so a fractional/decimal-grid drag (the Alt-held modifier, see
`EditTool._decimal_active`) lands precisely on the instance too, same precision an ordinary vertex
drag already gets.

**`instance_offset` is an ABSOLUTE anchor, not a delta from the master's live position** — this is
the one property that makes "move the master" and "move the instance" independent operations.
`ComponentOps._transform_point`/`ShapeComponentOps._transform_point` compute, every resync tick:

```
local = flip_h ? (bbox.min.x + bbox.max.x - p.x, p.y) : p        # p mirrored about the LIVE bbox, if flipped
resolved = instance_offset + (local - bbox.min)                  # anchor + a TRANSLATION-INVARIANT local coordinate
```

`local - bbox.min` doesn't change when the master translates as a rigid whole (bbox.min moves right
along with every vertex, so the difference cancels) — it only changes when the master's own SHAPE
changes (a vertex moves relative to the others, reshaping it) or when `flip_h` toggles. So:
- **Dragging/nudging the MASTER around the canvas does NOT drag its instances along** — only the
  master's own shape edits propagate, never its position. (An earlier version of this formula added
  `instance_offset` directly to the master's live position, which meant moving a component visibly
  dragged every instance of it along for the ride — a bug, not a feature; fixed by this local-
  coordinate step.)
- **Dragging/nudging an INSTANCE moves just that one anchor**, independent of every sibling instance
  and the master itself.
- **Reshaping the master** (not just translating it) still visibly reshapes every instance too,
  same as any other master-attribute sync in this file.

See `tests/unit/component_ops_test.gd`/`tests/unit/shape_component_ops_test.gd`'s
`test_resync_does_not_follow_pure_master_translation`/`test_resync_propagates_a_reshape` pairs for
the two properties proven side by side.

Flip is still a separate, explicit toggle (see `set_instance_flip` above) — a **"Swap
Horizontally"** context-menu item on the instance's own row, applied immediately
(`begin_change()`/mutate/`end_change()`, no popup, no live-preview state), same idiom as the
adjacent "Allow Color Overrides"/"Lock Colors" toggle.

## Layers panel — explicit context-menu actions + a row badge

`ui/layers_panel.gd`'s layer-row context menu (`_on_context`, shared by top-level and sub-layer rows):
- Eligible, unmarked row: **"Make Component"**.
- Component-master row: **"Add Instance"** (no per-master cap, unlike Border's one-per-shape limit) and
  **"Remove Component"** (disabled with a tooltip while any instance still exists).
- Instance-root row: **"Swap Horizontally"** (see "Moving an instance" above), **"Allow
  Color Overrides"/"Lock Colors"** (toggles `instance_unlocked`), and **"Detach from Component"** (a
  manual single-instance version of the delete dialog's Detach path).

`_Row` (`ui/layers_panel.gd`) gained a badge slot left of the color-tag dot (`_badge_cx`, reserved
unconditionally in `_right_reserved_w`, same "always reserved, only drawn when relevant" convention the
tint-target badge on `_ShapeRow` already uses): a filled diamond for a Component master, a hollow
diamond (filled center dot while locked) for an Instance root. Explanation lives in the row's own
`tooltip_text`, same idiom as the shape-row tint badge's tooltip.

## Rendering / export — no special-casing anywhere

Because resync writes ordinary, resolved `FaceData`/`EdgeData`/`VertexStore` entries every tick, every
renderer/exporter (`CanvasView`, `SvgExporter`, the atlas bakers) sees an instance's geometry as just
more ordinary faces/edges at their own layer/z-order slot — the same "a Border is just another face"
property Border rendering already has. No Component/Instance awareness exists in any of them.

## Shape Components — the same idea, one shape at a time

A second, narrower version of the same mechanism, one level down: any single shape (face) can be
marked a Shape Component (`FaceData.component_master`); "Add Instance" clones just that one face,
live-synced the same way. The one deliberate difference from the layer-level version above: a shape
instance **always lives on the master's own layer** — same direct-parent-shape siblings only, e.g.
two eye shapes inside one "Head" layer. There is no target to choose, and the layer-level system's
whole cross-layer story (any layer anywhere in the asset) simply doesn't apply here.

That restriction isn't just narrower UX — it's what makes this version so much smaller than the
layer-level one:
- **No layer-tree reconciliation.** A shape-component's master is exactly one face — no sub-layer
  tree to mint/prune (`ComponentOps._sync_layers` and its whole tier have no counterpart here).
- **No delete-cascade dialog.** Master and every instance always share one `LayerData`, so deleting
  that layer already takes all of them out together via the ordinary cascade — nothing can be
  orphaned by a *different* layer's deletion the way a layer-level instance elsewhere in the asset
  could be. Deleting just the master face directly (not the whole layer) while instances still exist
  is simply refused (same "detach/delete those first" idiom `ComponentOps.set_component_master`
  already uses for unmarking a master), no dialog needed.
- **No face/layer id map.** The instance IS the mapped target (there's only ever one target face),
  so only its own vertices/edges need remembering across ticks — two maps instead of `LayerData`'s
  four, and no override *dict* for fill either (one face, so two scalar fields do it).
- **One small piece of Border-specific code: presence.** `_sync_border` (called at the end of
  `_resync_one_shape_instance`) mirrors the master's Border onto the instance — mints the
  instance's own via `TopologyOps.add_border` when the master has one and the instance doesn't,
  deletes the instance's when the master's is gone, and copies the master border's tint
  (fill/gradient/`pattern_recipe`, gradient endpoints through the same master-shape-bbox transform
  the face's own gradient uses) every tick. It deliberately does NOT touch the instance border's
  geometry — ordering covers that: `ShapeComponentOps.resync_shape_instances` runs BEFORE
  `TopologyOps.resync_borders` (the opposite order from the layer-level composition below), so the
  just-minted border re-derives itself from the instance's already-fresh face the same tick.
  Presence is the master's call like every other synced attribute, so the Layers panel withholds
  both "Add Border" (on an instance's own row) and "Remove Border" (on an instance's Border row)
  entirely rather than let a click get silently undone a tick later, the same reasoning that keeps
  an instance's vertex handles unshown. (Earlier behavior: a shape instance inherited nothing, and a
  Border could be added independently on one. Both were bugs — the master's border simply never
  reached its instances.) `hidden` is set once at mint time from the instance's own current flag
  (matching what `TopologyOps.set_shape_hidden`'s cascade would leave) and never synced after, so
  the Border row's eye stays independently toggleable like any other shape row's.

  **An instance's Border is readonly geometry + an overridable color, exactly like the instance's
  own face.** Its vertices are minted fresh by `add_border` and never enter `instance_vertex_map`,
  so `owning_instance_vertex` doesn't catch them — `ShapeComponentOps.is_instance_border_vertex`
  (a `faces.using_vertex` scan for a Border face whose parent is a shape instance) is the extra
  predicate both `EditTool._vertex_is_instance_locked` and `CanvasView._vertex_is_instance_locked`
  OR in, so Vertex/Edge/Curve mode neither draws nor picks its handles. That readonly-ness holds
  even though a MASTER's Border is now hand-editable (`.claude/docs/BORDER_SHAPES.md`'s
  "Hand-editable geometry") — the master's edits ride along instead: `_sync_border_edits` copies its
  `border_offsets` and its `border_authored` edge curves onto the instance's Border every tick
  (index-mapped through the same loop reversal a flipped instance applies to its face, offsets
  X-negated), and clears the instance border's own `border_derived` so `resync_borders` can never
  mistake it for a hand edit of its own. Color is the one axis that
  may diverge: `record_fill_override` accepts an instance Border via `_instance_border_master`
  (which gates on the PARENT instance's `instance_unlocked`) and stores the override in the Border
  face's own `instance_fill_override`/`_color` pair — reused there even though a Border's own
  `instance_of` stays `-1`. `_sync_border` prefers that override over the master border's `fill`
  while unlocked; `set_shape_instance_unlocked(false)` and `detach_shape_instance` both clear it,
  same lifecycle the instance face's own override has. Note a *gradient*-filled master Border always
  wins outright — no override, mirroring the flat-fill-only eligibility everywhere else here.

## Data model — new fields on `FaceData` (`documents/face_data.gd`)

```gdscript
var component_master: bool = false   # explicit marker: this shape is a reusable component
var instance_of: int = -1            # the master face id this face is a live instance of, or -1
var instance_offset: Vector2 = Vector2.ZERO  # an ABSOLUTE anchor, same as LayerData's -- see "Moving an instance" above
var instance_flip_h: bool = false
var instance_unlocked: bool = false  # false = readonly (position/flip only), same as LayerData's
var instance_vertex_map: Dictionary[int, int] = {}  # master vertex id -> this face's vertex id
var instance_edge_map: Dictionary[int, int] = {}    # master edge id -> this face's edge id
var instance_fill_override: bool = false            # unlocked override, flat-fill masters only
var instance_fill_override_color: Color = Color.WHITE
var instance_vertex_color_overrides: Dictionary[int, Color] = {}  # master vertex id -> color
```

`name`/`side`/`side_v`/`side_r`/`hidden`/`use_parent_name`/`border_of`/`tint_target` are all
independent per shape, never forced by resync — same precedent as the layer version's instance ROOT
layer (only a cloned *child* face's name gets force-copied there; a shape-component's master/instance
*is* the identity-bearing row, exactly like an instance root layer is). First-instance naming reuses
the exact same "Directional duplicate naming" convention (opposite side tag, or a swapped
left/right word in the name) via `TopologyOps.opposite_side_h/_v/_r`/`opposite_directional_name`.

## Sync engine — `features/shape_component_ops.gd` (`class_name ShapeComponentOps`)

Structured directly on `ComponentOps`, dropping the whole layer-tree tier. `can_become_shape_component`
also refuses a face whose owning layer is part of a layer-level Component **instance** tree
(`ComponentOps.is_instance`) — that face's geometry is already fully derived by the layer-level
resync every tick, so a second independent derivation on top would fight it. Being inside a
layer-level Component **master**'s tree is fine.

`add_shape_instance(doc, master_fid)` always creates the new face on `master.layer`, with a default
anchor from `_default_instance_anchor` (master's own current bbox top-left + `(1,1)`, same as the
layer version's). `resync_shape_instances(doc)` mints/prunes the instance's own vertices (from
`master.loop`) and edges (from `TopologyOps.boundary_edge_ids(doc, master_fid)`), transforms them
through the same translation-invariant-local-coordinate-then-anchor rule as the layer version (see
"Moving an instance" above), and rebuilds the instance's own `loop` through the vertex map. Hooked
into `ToolContext.end_change()`/`emit_live_change()` as the FIRST resync call, ahead of
`TopologyOps.resync_borders` and `ComponentOps.resync_instances` (see "No Border-specific code"
above for why the order matters).

Override flow mirrors `ComponentOps`'s 3 one-line hooks in `features/paint_apply.gd`/
`features/recolor_session.gd`, but `record_fill_override` needs no `owning_instance_face`-style
indirection — the override always targets the face itself, since a shape instance IS the mapped
target rather than a root holding overrides for many faces.

## Layers panel — same actions, one shape row at a time

`ui/layers_panel.gd`'s shape-row context menu gets the same "Make Component" / "Add Instance" +
"Remove Component" / "Swap Horizontally" + "Allow Color Overrides"/"Lock Colors" +
"Detach from Component" set the layer-row menu has (see `_on_shape_context`'s SINGLE branch),
dispatched through new `shape_component_master_requested`/`add_shape_instance_requested`/
`shape_instance_swap_horizontal_requested`/`shape_instance_unlocked_requested`/
`detach_shape_instance_requested` signals. Position moves via the same ordinary canvas drag/nudge
redirect described in "Moving an instance" above —
`ShapeComponentOps.instances_intersecting_vertex_set` is the shape-scoped half of that same check.

`_ShapeRow` gained the same filled-diamond-master / hollow-diamond-instance badge `_Row` already
draws for layer rows (small duplicate into this sibling row class, same precedent `_draw_side_badge`/
`_draw_eye` already set), placed left of the existing tint-target badge slot.

Two existing shape actions gate on the same-layer invariant, checked in `main/editor_shell.gd`
before calling into `TopologyOps` (see `ShapeComponentOps.find_shape_instances`/
`is_shape_component`/`is_shape_instance`): deleting a master shape with live instances, and moving
a master or instance shape to a different layer, are both refused with a flash warning instead of
proceeding.
