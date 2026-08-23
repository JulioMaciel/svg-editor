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
var instance_offset: Vector2i = Vector2i.ZERO   # root-only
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
default offset `Vector2i(1, 1)` (visible by default, mirrors `ClipboardOps.PASTE_OFFSET`), then calls
`_resync_one_instance` once — creation and every later tick share one code path.

**Naming**: if this is the FIRST instance of this master and the master's name carries a lone
directional word (`left`/`right`/`l`/`r`/`up`/`down`/`top`/`bottom`, case-preserving), the instance is
named with the opposite term instead of `"<name> instance"` — e.g. `"eye L"` → `"eye R"` — via
`ComponentOps._opposite_directional_name`, a wider-word-set OWN COPY of `TopologyOps
.opposite_directional_name` (that one stays left/right/l/r-only, since it also drives
`duplicate_layer`'s automatic horizontal flip on a match — a vertical up/down/top/bottom pair would
need a different flip axis there, out of scope for that call site). `add_instance` never auto-flips —
unlike `duplicate_layer`'s pairing of name-swap + flip, an instance's flip stays a separate, manually-
set transform (`set_instance_flip`/"Instance Offset/Flip…"). A SECOND instance of the same master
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
     `instance_flip_h`, then translated by `instance_offset` — recomputed fresh every tick, so a flip
     stays anchored to the master's CURRENT shape, never a stale creation-time bbox.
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
  bool` / `instance_root_of(doc, layer_id) -> int` (`-1` if not part of any instance tree).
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

## Layers panel — explicit context-menu actions + a row badge

`ui/layers_panel.gd`'s layer-row context menu (`_on_context`, shared by top-level and sub-layer rows):
- Eligible, unmarked row: **"Make Component"**.
- Component-master row: **"Add Instance"** (no per-master cap, unlike Border's one-per-shape limit) and
  **"Remove Component"** (disabled with a tooltip while any instance still exists).
- Instance-root row: **"Instance Offset/Flip…"** (opens `ui/instance_transform_popup.gd`), **"Allow
  Color Overrides"/"Lock Colors"** (toggles `instance_unlocked`), and **"Detach from Component"** (a
  manual single-instance version of the delete dialog's Detach path).

`InstanceTransformPopup` (two integer `SpinBox`es for X/Y offset + a flip `CheckButton`) follows
`RecolorSession`'s live-preview/commit/cancel technique rather than `LayerOpacityPopup`'s no-undo one —
offset/flip is real document data, so committing rewinds to the pre-edit values, then reapplies inside
one `begin_change()`/`end_change()` bracket, collapsing the whole live-previewed drag into one undo
step.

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
