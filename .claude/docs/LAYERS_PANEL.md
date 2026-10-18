# Layers panel — naming, focus, layer moves, preview alpha, grid view

Layers-panel and Layer-mode behaviour with no feature doc of their own. Moved verbatim from CLAUDE.md's
Standing decisions (2026-09-26); CLAUDE.md keeps short invariants pointing here. Full-path name
uniqueness lives in `NAME_UNIQUENESS.md`. The grid (thumbnail) view and the resizable dock are at the
end ("Grid view"). The row classes live in `ui/layers/` (`LayerRow`, `LayerShapeRow`, `LayerLineRow`, `LayersBoxOverlay`) beside `LayersShapeMenu`, `LayersLayerMenu` and `LayersLineMenu` (the shape, layer and Line rows' context menus; it reads the panel's selection and emits the panel's signals).

## Directional duplicate naming

**Directional duplicate naming.** `LayerEditOps.duplicate_layer`/`ComponentOps.add_instance`
auto-derive the opposite side when copying a layer/making a component's first instance. Two
sources feed this, explicit tag first: 3 independent axis tags on `LayerData`/`FaceData` — `side`
(horizontal: `""`/`"left"`/`"center"`/`"right"`), `side_v` (vertical: `""`/`"top"`/`"center"`/
`"bottom"`), `side_r` (radial: `""`/`"inner"`/`"outer"`) — set via the Layers panel row context
menu's 3 separator-delimited radio-item groups (Left/Center/Right, Top/Center/Bottom,
Inner/Outer; "Center" appears in both the horizontal and vertical group since it's the neutral
midpoint of either axis, not paired against an opposite the way the other values are), shown as a
compact multi-letter badge next to the row (e.g. "TL" for top-left) instead of hand-typed name
text — any axis tag being set takes priority over the name-text fallback (copy gets each axis's
own opposite value via `ShapeNaming.opposite_side_h`/`_v`/`_r`, name unchanged); only when ALL 3
axes are untagged do both functions fall back to detecting a lone left/right word already in the
source name via regex (`ShapeNaming.opposite_directional_name`/
`ComponentOps._opposite_directional_name`, left/right/l/r only — NOT extended to top/bottom/
inner/outer, legacy behavior unchanged) and text-swapping it. `duplicate_layer` flips the
duplicated geometry on whichever axis actually swapped — horizontally when `side` was
left/right, independently vertically when `side_v` was top/bottom (both can fire at once for a
shape tagged on both axes, e.g. "top-left" duplicates into a diagonally-mirrored "bottom-right");
`side_r` (inner/outer) and "center" swap their tag but never flip, no mirror axis applies to them.
`add_instance` swaps all 3 axis tags the same way but, per its own doc comment, never flips
regardless of axis. Shapes (`FaceData.side`/`side_v`/`side_r`) have no auto-derivation of their
own — tag + badge only, plain carry-over on duplicate (e.g. `ScaleOps.commit_duplicate_scaled`,
`duplicate_layer`'s own per-shape loop), same as a shape's custom name.

## Parent-name pattern

**Parent-name pattern.** A shape's display name can be auto-composed as its owning layer's own
name verbatim (e.g. layer "Arm" → shape name "Arm"), prefix ONLY — never the side-tag suffix too,
since that's already shown as its own badge right next to the name (`_draw_side_badge`); folding
it into the text as well would just duplicate it — see `ShapeNaming.shape_uses_parent_name`. Only
takes effect while the shape actually carries at least one side tag (the badge is what the suffix
means; an untagged shape has nothing for the pattern to distinguish); turned on either per-shape
(`FaceData.use_parent_name`, the
shape row's "Use Parent Name" context-menu item) or forced for EVERY direct shape child of a
layer at once (`LayerData.force_children_names`, the layer row's "Auto-name Children" item —
overrides each child's own flag, shown disabled+checked on a child while active). Renaming the
owning layer live-updates every child using the pattern for free — `ui/layers_panel.gd`'s
`_make_shape_row` reads the layer's name fresh on every `refresh()`, and a layer rename already
triggers one. Two sibling shapes under the pattern can never end up with the identical tag combo
(same composed name): `ShapeNaming.parent_name_conflict`/`layer_force_children_names_conflicts`
gate every tag change, `use_parent_name` toggle, and `force_children_names` toggle in
`main/editor_shell.gd` — a rejected change is a no-op that flashes the row red
(`PanelRow.flash_warning`, the same inline-warning idiom as `color_bar.gd`/
`texture_graph_editor.gd`) rather than mutating anything. Renaming a shape that has
`use_parent_name` on clears the flag (a deliberate manual edit opts back out). Deliberately NOT
deduped: shape duplication (Layers-panel "Duplicate", `commit_duplicate_scaled`) already
plain-carries side tags onto the copy with no uniqueness pass — a duplicated shape using the
pattern collides with its own source immediately, same as duplicating any hand-typed name today;
the user retags one copy manually. Auto-named rows draw their name dimmed (`PanelRow._name_color`
hook, alpha ×0.6) to read as computed rather than hand-typed.

## Edit focus ≠ selection

**Edit focus ≠ selection.** `LayersPanel.panel_selection_changed` emits one entry per selected row
— `{"seed_id"}` for a shape, `{"line_id"}` for a Line, `{"layer_id"}` for a layer/sub-layer — and
`LayerRowsController.on_panel_selection_changed` runs them through `PanelSelection.resolve` (pure,
`features/panel_selection.gd`) into two things:

- **Edit focus** (`CanvasEditScope.set_edit_focus`), independent of the mode: a shape via
  `TopologyQueries.shape_component` (the shape itself -- primary + parts -- never its linked cluster), a Line via
  its chain, a layer via `TopologyQueries.layer_tree_component` (folds in that layer's own sub-layers). Focus is a
  *scope*, not a selection: it decides which vertex handles draw, which edges the Edge/Curve wireframe draws
  and what EditTool may touch, and an EMPTY focus means "no restriction at all" — which is exactly why a
  selected layer emitting nothing was a bug (Vertex mode kept showing every layer's handles).
- **The real selection**: the live Edit mode's own handles of the picked rows (user decision,
  2026-09-29). A row click keeps the live mode; only with no Edit mode live (another tool active, or
  editing toggled off) does it force Shape (shape/Line row) or Layer (layer row) mode
  (`LayersService.ensure_edit_mode`), and a pick then mirrors as Shape.

| Mode | shape row | Line row | layer row (+ sub-layers) |
|---|---|---|---|
| Vertex | own vertices | chain vertices | all vertices |
| Edge / Curve | own edges | line edges | all edges |
| Face | own faces | the Line | all faces + Lines |
| Shape | everything (today's whole-row pick) | everything | everything + Lines |
| Layer | `layer_component` of its layer | same | `layer_component` of it + each sub-layer |

"Own" is `TopologyQueries.shape_component`, never the flooded component (a flood through a shared vertex
dragged neighbours along). Vertex/Edge picks select ALL the row's handles, so a
drag or nudge moves them all — asked for; click one handle to single it out.

**Only the picked shape draws handles** (user rule, 2026-10-02). The FOCUS used to be the flooded
`connected_component` even though the selection was the shape's own, so picking Shape 1 left every shape sharing
a vertex id with it (Shapes 4 and 5 on maga5.5) drawing its Vertex-mode handles and answering hover and click.
`PanelSelection.resolve` now puts the same `shape_component` vertices in the focus. Edge and Curve mode draw
their edges as the wireframe (`CANVAS_PERFORMANCE.md` "Edge wireframe"), and the art pass skips a face's (or a
Line's) hairline unless every vertex of it is in the focus (`CanvasView._wire_in_focus`); a focus change
re-records the art only while the wireframe is on (`set_edit_focus`), and asserting the same focus again
re-records nothing. Consequences, all the same rule: a shape that only shares a corner is no longer pickable on the
canvas while another row is picked -- exactly like an unlinked shape already was, so adding it takes a Ctrl+click on
its row; a drag's smart-align candidates are the picked shape's own vertices; a layer row or a Line row scopes the
wireframe the same way. The toolbar's Shape → Vertex/Edge/Curve hand-off (`ShellToolRouter.single_selected_shape`)
names the selection's face anchor, the shape that was CLICKED, so a linked cluster a Shape-mode click flooded in
narrows to that shape rather than to the cluster's lowest id. Curve mode's bezier handles needed no change: the
hovered edge comes from the focus-scoped pick and the pinned ones are the row's own selected edges.

Dropping a shape from the toolbar goes through this same path rather than touching focus/selection
directly: `AddShapeTool.shape_added` carries the new face + its layer, `editor_shell
._on_shape_created` calls `LayersService.pick_row_whole` — `LayersSelection.select_shape`/`select_line` (the
programmatic twins of a plain row click, minus the click's active-layer/mode side effects; highlight
the row and set focus) followed by a WHOLE-row selection, whatever the mode (minus vertices for a
fresh shape) — so a fresh shape comes up selected, focused, and with its layer auto-expanded in the
panel, while `ToolController._on_shape_added`'s hand-off to Vertex mode is unchanged. Every other
programmatic pick uses the same helper: the toolbar's Shape → Vertex/Edge/Curve switch (Vertex never
starts with vertices selected), Close Path, Open Path, a single-piece Layer Outline.

## Row highlight

**A shape row lights from the canvas selection through `ShapeHighlight`** (`features/shape_highlight.gd`, pure;
`LayersPanel._shape_selected` is the panel's own multi-select OR it). A row is lit when one of its faces is
selected, or **held whole** (every vertex -- or every edge -- of one outline is selected: a Vertex/Edge-mode row
click, a box select around it), or when it owns a vertex/edge **picked on its own**. A vertex/edge that belongs to
a face held whole or to a selected Line is NOT a pick: a Shape/Layer-mode selection and every row click carry
each vertex and edge of what they select, so a neighbour that merely touches one (a shared corner, a flush side)
used to light for it. Clicking Shape 1 lit Shapes 4 and 5 (2026-10-02) while the selection -- the `[sel] f374`
trail -- held only Shape 1. A lone vertex or edge still lights every shape using it (Vertex/Edge-mode picks);
a Shape-mode CANVAS click still selects the whole linked cluster (`connected_component` floods through shared
vertices) and every row of it lights, because those faces really are selected.

**An outline is a badge on its shape's row, never a row of its own** (the per-shape Border was retired into the
Outline, 2026-10-06; before that it had its own folded entry and lit its shape's row). An outlined shape's row
(`ShapeItem.set_outline(width_cells)`, drawn by `ShapeItem._draw_outline_badge` in the slot the Border badge held) and
tile show a badge, its tooltip reading "Outline: N u" (`f.outline_width`, grid units). The shape menu's
**Add Outline** / **Remove Outline** (`OutlineTargets.outline_add_targets` / `outline_remove_targets`, the same predicates
as the Outline page's buttons; every compound member takes it, an instance is refused) act on the whole
multi-select where meaningful (`_MULTI_SHAPE_LABELS`), each one undo step (`[outline] add|remove shapes=N`).

The highlight is not cosmetic: `sel.highlighted_shapes` / `sel.adopt_highlighted` read it, so a wrongly lit
row joined the multi-select that a right-click, an eye toggle or a preview alpha acts on. The rule lives in the
one class so the panel never re-derives it: `refresh()` builds one `ShapeHighlight` per pass (`_highlight`, like
`_sel_lines`), which answers "held whole" once per face. The panel's own multi-select dicts stay the panel's: they
can outlive a later canvas selection, so they are never an input to the rule.

## Layer mode snaps by bounding box

**Layer mode snaps by bounding box, against every other layer.** Every other EditTool mode's
smart-align magnet (`MoveAlign.apply`) pairs each dragged vertex against candidates scoped by
`CanvasEditScope.is_in_edit_scope`. Layer mode can't use either half: the panel focus *is* the layer
being dragged (a Layers-panel row click sets focus AND selection, see "Edit focus ≠ selection"), so
scoping left zero candidates and a layer was the one thing that could never snap to anything; and a
whole-layer drag carries hundreds of vertices, so the pair loop would be millions of comparisons per
frame. So Layer mode has its own pair (`MoveAlign.gather_layer` / `MoveAlign.apply_layer`)
built on `features/bbox_align.gd`: the dragged side is the selection's bbox anchors
(left/center/right, top/middle/bottom — 3 x + 3 y values, flat cost regardless of layer size), and
the candidate side is flat coordinates gathered from every OTHER visible, unlocked layer — each
one's vertices *and* its own bbox anchors, so a layer can land edge-to-edge or center-to-center as
well as on a lone point. Ignoring the edit focus here is the second deliberate deviation from
`is_in_edit_scope`'s semantics (the first is the same function's active-layer fallback). Guides
always render in the "outside" color, since a Layer-mode match is by construction never the dragged
layer's own geometry. Two more Layer-mode gestures came with it: **Flip** H/V now applies to a layer
(`OpScope.face_shape_layer_mode` — `flip_shape` just reflects about the selection bbox; Mirror Shape shares
the gate since `ShapeMirror` pairs a layer's separate shapes across the axis, `.claude/docs/MIRROR.md`),
and **right-click** opens a layer z-order menu (`ZOrderOps.bring_layer_*`/
`send_layer_*` over the already-family-aware `LayerStore.reorder`) instead of the Face/Shape arrange
menu, whose within-layer face ordering does nothing when the whole layer is selected.

## Reassigning shapes to another layer

**Reassigning shapes to another layer: four entry points, two ops, one menu builder.**
`LayerEditOps.move_shape_to_layer` (one shape unit — its compound parts ride along) and
`move_selection_to_layer` (the raw canvas selection) are the only two mutations; everything else is
UI. The entry points are the Layers panel's drag-a-shape-row-onto-a-layer-row
(`shape_move_to_layer_requested`, single shape), a layer row's "Move Selection Here"
(`move_selection_requested`), the shape-row right-click's **"Move to Layer >"** submenu
(`shapes_move_to_layer_requested`, 1..N multi-selected rows, one undo step for the batch), and the
canvas right-click arrange menu's own copy of that submenu (Face/Shape/Layer mode,
`CanvasMenusController._on_canvas_move_menu_action`). Both submenus are built by **`ui/layer_menu.gd`**
(`LayerMenu.populate`) so the destination list is identical: top-first z-order, each layer followed
by its own indented sub-layers, **item id = layer id** (no parallel index table, unlike
`CanvasMenusController.ARRANGE_ACTIONS`). Three rules worth keeping: (1) a submenu's pick arrives on the SUBMENU's
`id_pressed`, never the parent popup's — both parent handlers explicitly ignore the submenu's own
parent-item id, since a layer id would otherwise be read as a menu action; (2) the *panel* drops
shapes already sitting on the target before emitting, so the shell's batch is never a no-op and
never pushes a dead undo step (see "Every persisted document mutation is an undo step"); (3) the
sole source layer is grayed out, but a selection already spread across two or more layers grays out
nothing — moving onto any one of them consolidates the rest there. A cross-layer multi-select gets
the menu WITHOUT "Group" (`LayerEditOps.create_group` needs one common parent), which is why
`LayersPanel._on_shape_context` no longer bails out on one. A Shape Component/Instance refuses to
move at all (its geometry is resynced from its master's layer every tick) and flashes the row red.

**"New Layer" leads every one of these lists** (user decision, 2026-10-01): `LayerMenu.populate` adds it
first, then a separator, so the shape rows, the Line rows and the canvas arrange menu all offer it. Its id
is `LayerTargets.NEW_LAYER` (`1 << 30`), deliberately NOT negative: `PopupMenu` reports an item whose id is
below 0 on `id_pressed` as its INDEX, which would read as a layer id. It is never grayed out, so the
parent "Move to Layer" item is never disabled either (a one-layer document used to gray it). A pick
rides the same signals as a real layer id (`shapes_move_to_layer_requested`, `line_move_to_layer_requested`,
`lines_move_to_layer_requested`); the panel's already-on-the-target filter drops nothing for it, since no
shape sits on a layer that does not exist yet. `LayersService.move_target` resolves it in ONE place,
which every move handler (shapes, Line, Lines, canvas menu) calls INSIDE its `begin_change`/`end_change`: it
mints a top-level layer named like the "+" button's (`layers.add()`, "Layer N"), makes it the active layer
(as Group and Duplicate do for theirs) and logs `[layers] new L<id>`. So the layer and the move are ONE undo
step, and every refusal (nothing movable, e.g. only Shape Instances; an empty canvas selection) happens
BEFORE it, so no empty layer is ever left behind. A new caller of `LayerMenu.populate` must resolve the
sentinel the same way -- left raw it would write layer `1 << 30` onto the shapes.

**A multi-select is what the dock HIGHLIGHTS, not just `sel.shape_keys`**: a canvas-made
selection only lights rows (`_shape_selected`), so `LayersSelection.adopt_highlighted` folds every
lit row into the dict before a right-click or a press acts on it — otherwise both collapsed to the one
clicked shape. A press on a row already in a 2+ multi-select does NOT collapse it at once (it may start
a drag of the whole selection); `_collapse_shape_select_on_release` defers that until the button is up
and skips it if the row's `drag_started` fired, and `_on_shape_dropped_on_layer` routes a drop of a
multi-selected row through the same batch path as the menu.

## Moving a layer: the "Move" cascade

**A layer row's "Move" is a cascading menu that mirrors the layer tree** (user decision, 2026-10-01; it
replaced the flat "Move Into Layer" list of top-level layers). `ui/layer_move_menu.gd` (`LayerMoveMenu`):
**"To Root"** leads (un-nests a sub-layer into a top-level layer), a separator, then every layer top-first.
A layer WITH sub-layers is a submenu listing them with **"Inside <layer>" as its LAST item** (the submenu
item only opens, so it cannot also be the pick); a layer without any is a plain item that expands nothing.
The moving layer(s) are never listed (nor anything inside them); a parent left with no other child is a
plain item. A right-click inside a 2+ layer multi-select builds the same cascade for the whole selection.

- **One legality rule.** `LayerStore.can_set_parent(id, new_parent_id)` is what `set_parent` refuses by AND
  what enables every entry (`plan` -- pure data -- is `enabled = any moving layer can go there`; a submenu
  entry is enabled while anything inside it is; the parent "Move" item while any entry is). So an entry is
  pickable exactly when the move works, and the pick handler (`LayersLayerMenu.on_move_action`)
  re-filters the movers by the same predicate: a stale pick, a submenu's own parent item, "To Root" on a
  top-level layer all emit nothing, so the shell never pushes a dead undo step.
- **The one-level nesting cap stays** (`LayerData.parent_id`). A sub-layer is listed under its parent so the
  hierarchy shows, but is grayed (tooltip says why): it cannot hold layers. A layer with sub-layers of its
  own has nowhere to go (already top level, cannot nest), so "Move" is grayed for it, as "Move Into Layer"
  was. Lifting the cap in `LayerStore` lights the sub-layer entries up with no menu change -- `plan`
  recurses over `children_of`, and only `can_set_parent` decides.
- **"To Root" is `set_parent(id, -1)`.** It lands the layer directly above the family it leaves -- the
  nearest spot that keeps every family contiguous, so no layer outside that family changes paint position
  (the former topmost child does not move at all). `LayerEditOps.move_layer_to_parent` re-dedupes its name
  against the top-level layers (`NAME_UNIQUENESS.md`).
- **Ids.** Item id = layer id; "To Root" is `LayerMoveMenu.ROOT` (`parent_for` maps it to -1 before it
  leaves the panel -- `layer_move_to_parent_requested` / `layers_move_to_parent_requested` carry the model's
  own -1), and a submenu's parent item carries `SUBMENU`. Neither can be negative: `PopupMenu` reports an
  item whose id is below 0 on `id_pressed` as its INDEX. Every nested submenu is a child of its parent
  menu, rebuilt on each open (`clear(true)` frees the old ones) and wired to the one pick callback by
  `LayerMoveMenu.populate`.
- **Controller.** `LayerRowsController.on_move_to_parent` takes the ids (a single row's signal is a one-id batch):
  movers are checked with `can_set_parent` BEFORE `begin_change`, one undo step for the whole batch,
  `end_change` (so component instances resync after a master's tree changed). Logs `[layers] moved N
  layer(s) into L<id>` / `to root`. Shape rows and the canvas arrange menu keep their flat "Move to Layer"
  list (`LayerMenu`, above) -- shapes live on layers, never at the root.

## Sub-layer Z-index

**A sub-layer's Z-index is its position in the WHOLE layer stack** (user request, 2026-10-05; first built as a
rank among siblings, which left an only child -- maga5.5's "borded" -- with nothing to set): 1 = bottom (painted
first) .. N = top, the sub-layer's index in `LayerStore`'s flat order +1, never a stored field -- so a drag-reorder,
"Move", an add or a delete renumbers the row for free and the number can never disagree with the paint order.
- **Menu.** A sub-layer row's right-click menu has a **"Z-index"** submenu (`_z_menu`, rebuilt each open by
  `LayersLayerMenu._add_z_submenu`): one radio item per position of the whole stack, top first (`4 (top)`, `3`, `2`, `1 (bottom)`),
  the current one checked, item id = the position, tooltip `Now: <layer that holds it>`. Always enabled for a
  sub-layer, absent on a top-level row and on a 2+ multi-select (no one position fits every layer). A pick arrives on
  `LayersLayerMenu.z_menu.id_pressed` (`on_z_action`), never the parent popup's; the parent item (`LayersLayerMenu.Id.Z_INDEX`) picks nothing.
- **One legality rule.** `LayerStore.can_set_stack_z(id, z)` (a sub-layer, `z` in 1..`count()`, not the one it has)
  gates the panel's emit AND `LayerStore.set_stack_z`. `LayerRowsController.on_stack_z` refuses BEFORE `begin_change`
  (no dead undo step), one undo step, logs `[layers] z L<id> -> <z>/<n>`.
- **It may leave its parent's region.** This relaxes the old "a family is contiguous" rule: a sub-layer can sit
  below its parent or between other layers, and still lists under its parent in the panel (the `z<N>` is what
  says where it paints). `LayerStore` therefore reasons in REGIONS (`_region_end`): a top-level layer plus every
  sub-layer entry directly above it up to the next top-level layer -- identical to the old family while none is
  displaced. A top-level drag carries only ITS OWN sub-layers found in its region (`_own_in_region`; a displaced one
  stays at its z), `add_sub_layer` / `set_parent` land at the top of the parent's region, a top-level layer never lands
  inside another's region (`_snap_to_family_boundary`). A drag-reorder / "Bring forward" on a displaced sub-layer
  (`reorder` is still region-bound) brings it back into its parent's region. `from_json` no longer repairs
  interleaving (that one-time pass is deleted -- a z-indexed order is stored data). Known gap: a Component
  instance's cloned sub-layers are placed by the clone, so a master's displaced sub-layer is not mirrored on them.
- **The row.** A sub-layer draws **`z<N>`** (accent colour) directly IN FRONT of its name (`LayerRow.set_stack_z`,
  `_draw_z_badge`); `_name_x()` moves the name right by `Z_LABEL_W` while it shows. It is deliberately not a
  right-hand slot: those reserve width through every slot to their right (`_right_reserved_w`), which would cost the
  name ~100 px. A top-level layer shows none; the tooltip says `Z-index 2 of 4 (1 = bottom)`.

## Name column

**A row's name clears only what the row draws** (user report, 2026-10-04: names cut to a few letters + "…").
Layer, shape and Line rows never show the trash glyph, so `_trash_reserved_w()` is 0 (`PanelRow` default
`TRASH_W`; the eye/lock sit at `TRASH_MARGIN`). The badge slots keep fixed X positions, but
`_right_reserved_w()` reserves only up to the leftmost DRAWN one (`PanelRow.reach_through_drawn`): a layer row's
colour dot / Component / Layer Outline / side tag, a shape row's tint / kind / Outline / side tag. A badge-less
row gets its whole width; never go back to reserving every slot.

## Per-row preview alpha

**Layers panel per-row preview alpha.** Right-click a layer or shape row's own eye icon (not the
row body — that still opens the normal context menu) to open `PreviewAlphaPopup`
(`ui/preview_alpha_popup.gd`): a floating slider, 20/40/60/80/100%, that dims that one element's
on-canvas render and fades its own eye icon to match. Purely an app-only viewing aid (e.g. to see a
reference image through a shape while painting) — never written to the document, excluded from
SVG/atlas export, not persisted across sessions; distinct from a layer row's separate "Opacity…"
context-menu item, which edits the real, persisted, exported `LayerData.opacity`. The sharpest
statement of that distinction is now the undo behavior: the real one lands as a single undo step per
popup session (rewind idiom, see Standing decisions "Every persisted document mutation is an undo
step"), while preview alpha touches no history at all — moving a field out of the document is exactly
what makes "not an undo step" possible. Lives as two
id-keyed dicts in `CanvasView` (`_layer_preview_alpha`/`_face_preview_alpha`, the source of truth,
read by `_draw_faces_and_edges`) mirrored into `LayersPanel`'s own dicts (write-only, just for
eye-icon redraw) — both cleared on every document switch since layer/face ids restart from 0/1 in
each new `AssetDocument`. Layer-level dimming folds into the same `layer_opacity` value already
shared by fill and edge draws, so it dims both; shape-level dimming is fill-only (boundary edges
can be shared between two adjacent faces, so "which shape's dim wins" is ambiguous — not worth
resolving for a viewing aid).
**Multi-select** (2026-09-29): the
left-click toggle and the right-click preview alpha (and the Ctrl+click solo, below) act on the clicked
row's whole multi-select when it sits in one of 2+ (`LayersPanel._vis.layer_batch` / `_shape_batch`, clicked
id first; the popup seeds from it). For shapes the multi-select is what the dock HIGHLIGHTS
(`sel.highlighted_shapes`), so a Vertex/Edge-mode canvas selection that only lights rows counts too.

## Multi-select context menus

**Right-clicking a row inside a 2+ multi-select** (user decision, 2026-09-29) opens a menu of ONLY the
actions that mean the same thing for every selected item; everything else is absent (the shape
menu's original MULTI precedent), never silently applied to all or to one. A right-click outside the
multi-select collapses it to that row (shapes, Lines) or leaves it alone (layers) and opens the full
single-row menu. Each batch is ONE undo step through a plural handler that the single-row
handler now delegates to (`LayerRowsController.connect_layers` wraps the singular signal in a lambda, `on_delete([id])`, ...), so single and
batch cannot drift. The panel pre-filters each id list by the single-row menu's own offer rules
(`LayersShapeMenu.multi_targets`, `LayersLayerMenu.multi_targets`); an item shows only while at least one selected item
qualifies, and touches only those.

| Row | Batched | Single-row only, and why |
|---|---|---|
| Shape | Group (same layer), Duplicate, Delete, Move to Layer, Select Vertices/Edges/Faces/Shape (union), Add Outline (those without one), Mark / Remove Tint Target (those eligible -- several targets are legal), Exclude / Include in Layer Outline (those it applies to), Paste Painting | Copy Painting (one source); Open Path (one selected edge); side tags and Use Parent Name (radio/toggle over mixed states is ambiguous, and each tag change can collide with a sibling's auto-name); component actions and Swap / Overrides / Detach (per master) (the per-shape Border and the Layer Outline shape's own menu are gone with their rows) |
| Layer | Select All on Layer (union), Duplicate Layer, Move (To Root, or into a top-level layer outside the selection -- each selected layer that can go there, `LayerStore.can_set_parent`), Add Layer Outline (only layers that have art and no border, planned per layer, refused ones named in the status line), Paste Border Style (the clipboard recipe generated per layer, ONE undo step; offered only with a clipboard), Opacity… and Color Tag… (popup seeds from the right-clicked row, commits the same value to all; per-layer rewind on cancel), Clear Tag, Delete Layer (a selected sub-layer rides its selected parent; disabled when nothing would remain; one ComponentDeleteDialog for every master removed) | Copy Layer (one clipboard); Layer Outline… (one layer's settings panel -- its Mode bar button, row badge and this item all open it); Merge Down (pairwise with the layer below); Move Selection Here and Add Sub-layer (one destination); side tags and Auto-name Children (mixed-state toggles + name conflicts); Z-index (a position in the whole layer stack); component actions |
| Line | Delete, Move to Layer | Close Path (one Line -> one face) |

The Line menu used to act on whichever Line the selection dict listed first,
even with the right-click on another one; it now always acts on the selection (`LayersLineMenu.ctx_line_ids`).
Batches log one `[layers]` line per item (the single handler's line) or one summary line (`opacity
x2`, `deleted 3 layers`, `moved 2 line(s) to L4`).

## The hole badge and Make / Release Hole on a shape row

A shape carrying hole rings (`FaceData.holes`) wears a hole badge — a solid square with an empty middle, accent colour
(`ShapeItem._draw_hole_badge`) — between the Outline badge and the side-tag letters on a list row (`LayerShapeRow._hole_badge_cx`)
and after the Outline badge in a tile's corner; its tooltip says "N holes". There are no hole sub-rows. The shape menu offers
**Make Hole** (greyed, the refusal as its tooltip, while `FaceHoles.plan_make` refuses) and, only on a holed shape, **Release
Holes**; the multi-select menu offers them while at least one selected shape qualifies. Both emit `shapes_make_hole_requested` /
`shapes_release_holes_requested` (seed ids) and `HolesController` acts, in any Edit mode. `HOLES.md`.

## The Layer Outline badge on a layer row

A layer that HAS a Layer Outline (`LayerOutline.has_outline`) says so on its own row, collapsed or not: a ring around
a core in the accent colour (`LayerRow._draw_layer_outline_badge`; the shape row's Outline badge is a square), in its own
always-reserved slot left of the Component/Instance badge -- `_layer_outline_badge_cx`, with `_side_label_right_x` and
`_right_reserved_w` shifted by it, like every other right-side slot. Its tooltip is the recipe in words
(`OutlineRecipe.summary`: "Layer Outline: 0.3 + 0.1 u, miter -- click to edit"). A left click on it is a button of
its own, handled before the eye, lock, chevron and row selection (it selects nothing and starts no drag) and
emits `layer_outline_settings_requested(layer_id)`: the shell makes that layer active and opens the Layer Outline
settings panel on it (`LAYER_OUTLINES.md` "UI"). The layer's right-click menu has the one "Layer Outline..." item
for the same panel.

## Canvas middle-click hides (the eye's pointer twin)

**Middle-click on the canvas** (user decision, 2026-10-01; a drag still pans) hides the shape or Line
under the cursor AND every other selected shape/Line, exactly as eye-toggling a multi-select row does:
`CanvasHide.targets` (pure) names the shape seeds (a face's compound primary) and Line ids not already
hidden, and `apply` runs the same `ShapeVisibility.set_shape_hidden` (parts cascade) /
`LineStore.set_hidden` the row handlers do. One undo step via `record_change` (nothing left to hide =
no step), then `LayersService.refresh` so every row's eye catches up. Only the selection's faces and Lines
count: selected vertices/edges name no whole shape (a Layer-mode selection holds every face of the layer,
so it hides every shape on it, never the layer itself). The hit is the face or Line under the cursor; a
vertex or plain edge within pick tolerance resolves to the face under the cursor instead of doing
nothing (a Line's chain edge IS the Line). Grid assets only -- the SVG kind has its node-panel eyes.
Curve mode keeps its plain middle-click on an edge (cycle curve kind, `CURVES.md`); off an edge it hides. **Outline mode**
replaces the hide with the layer climb (`OUTLINE.md` "Outline mode": it only selects, hiding is not outline work); Alt+middle-click
is the eyedrop there too.
**Alt+middle-click** is the old gesture: select + eyedrop the face (`GRADIENTS.md`). Logs `[hide]
middle-click shapes=N lines=M` (verbose `f= ln=`).

## Ctrl+click on an eye solos (the plain click's inverse)

**Ctrl+click on any Layers-panel eye** (user decision, 2026-10-01; layer, shape and Line rows, list or grid
tile) keeps the clicked row visible and hides everything else, as ONE undo step. While the row sits in a
2+ multi-select the whole selection stays: layers through `_layer_batch` (the panel's own multi-select); a
shape or Line through every highlighted shape AND Line (`_vis.on_leaf_solo`, so a canvas selection that
lights both kinds keeps both). A row outside the selection keeps only itself. The eye's hover tooltip says
so (`PanelRow.eye_hint`; a Line's has no preview-alpha line). Ctrl on the eye used to be a plain toggle;
Ctrl on a row's BODY is still the multi-select toggle.

`VisibilitySolo.plan` (pure, `features/visibility_solo.gd`; `apply` writes it) is the one rule, built from
the same flags the plain handlers set (`LayerStore.set_visible`, `ShapeVisibility.set_shape_hidden` with its
parts cascade, `LineStore.set_hidden`):
- the targets end visible -- a hidden one is SHOWN, and every layer above a target is forced visible or the
  target could not draw;
- everything else hides at the HIGHEST level that does it: a layer holding no target hides whole (its
  sub-layers and shapes keep their own flags, so one click on its eye restores it as it was); on a layer a
  target lives on, every other shape and Line hides one by one; a sub-layer target keeps its parent visible
  and hides the parent's other children;
- a layer named outright is left as a plain click leaves it: its eye is the layer's own flag, so what is
  inside it (shapes hidden individually, sub-layers) stays exactly as it was;
- a state already in
  place -- or a stale click naming nothing alive -- plans nothing, so it costs no undo step and can never
  hide the whole document.

There is no "un-solo": undo, or re-show with the eyes (a hidden layer comes back whole). Hidden layers and
shapes are missing from the baked atlas (`ATLAS_EXPORT.md`), so a solo bakes a stripped one until restored
-- exactly as hiding them by hand does. The row flips nothing locally (`LayersLeaf._eye_pressed` /
`LayerRow._pre_input` emit `solo_requested`); the panel's `visibility_solo_requested(layer_ids, seed_ids,
line_ids)` reaches `LayerRowsController.on_visibility_solo` (`record_change` + `emit_changed`, never
`begin/end_change` -- the row is mid-press), whose deferred refresh redraws every eye. Grid assets only --
the SVG kind has its node panel. Logs `[hide] solo keep=N hid layers=A shapes=B lines=C shown=D` (verbose
`keep= hid= shown=` ids). Measured on the library (2026-10-01): the 233-face asset plans in 0.6 ms and
applies in 39 ms (`set_shape_hidden`'s per-shape part scans); every other asset under 2 ms.

## Grid view

**Grid (thumbnail) view.** The panel's top bar (`ui/layers_view_bar.gd`, `LayersViewBar`) toggles
List / Grid. In Grid, only SHAPES change: layer and sub-layer rows stay rows (chevron, eye, lock,
rename, drag, every context menu), and an expanded layer's shapes become square tiles
(`ui/shape_tile.gd`, `ShapeTile`) in one `TileFlow` (`ui/tile_flow.gd`) under its row. Each tile
draws its shape unit (a compound's primary and parts; a generated
Layer Outline keeps the dashed frame) fitted to the square by its OWN bbox, aspect kept -- big shapes scale down,
small ones up, so every shape reads at one size. That erases relative scale, so the tooltip carries
the name plus the unit's size in cells; no name is drawn on the tile. A layer's Lines are tiles too
(`ui/line_tile.gd`, `LineTile` -- the outline band fitted the same way), in the same `TileFlow` after
the shape tiles, the list's own order; a Line tile has the Line row's gestures and menu and, like it,
no drag. The SVG kind is untouched (`SvgTreePanel`).

**Sizing: Size and Cols cannot both be fixed under a changing width**, so the bar offers Cols =
Auto | 1..8. Auto: Size (24..160 px) is the wanted side, `TileFlow.layout` fits as many columns as
the width allows and stretches every tile so the row has no ragged gap. N: side = width / N and the
Size slider greys out. A Size/Cols change only reflows the live `TileFlow`s (no row rebuilt, no
thumbnail re-read); a List <-> Grid switch rebuilds. **Relative** (grid only, off by default) makes a
layer's tiles share ONE scale -- every tile of a `TileFlow` spans the largest bbox side of any unit
in it (`_apply_extent`, `TileLook.extent`), so the biggest shape fills its tile and the rest keep
their true proportion; toggling reflows the live tiles, no rebuild. The settings are app-wide
(`UI_LAYERS_VIEW_MODE` / `_TILE_SIZE` / `_TILE_COLUMNS` / `_TILE_RELATIVE`), persisted by the bar
itself on COMMIT only (toggle, Cols pick, slider release) -- every Settings write is a disk save,
which is also why the slider ignores the mouse wheel (a notch would be a commit; the wheel scrolls the
dock instead) -- and logged then as `[layers] view=grid tile=56 cols=auto rel=off`.

**Bar and dock gestures.** The bar has two rows: the view controls (List/Grid, Relative, Size, Cols --
the text labels are tooltips, to fit 245 px), then a **name filter** and **Expand all / Collapse all**.
- **Filter** (both views, app-only, debounced 120 ms): a case-insensitive substring of a shape's,
  Line's display name (ElementPaths, the row's own text). A layer whose OWN name matches
  shows everything under it; any other layer shows only its matching descendants and is left out
  without one (`_layer_has_match`). Every shown layer is open while filtering, without touching the
  saved `_expanded`; clearing it restores the tree. "Line N" fallbacks count every Line, so a filter
  never renumbers. Logs `[layers] filter="…" shown=N` / `filter off`.
- **Expand / Collapse all**: sets or clears `_expanded` for every layer with anything under it
  (persisted); collapsing keeps `_auto_expanded_layers`, so a selection inside a layer doesn't reopen
  it. Logs `[layers] expand-all|collapse-all n=N`.
- **Ctrl+wheel** over the grid steps tile size (`LayersViewBar.step`: Size ± 4 on Auto, one column
  fewer / more when fixed), live, committed once per burst (0.4 s). Caught on `_scroll.gui_input`,
  which fires before the ScrollContainer scrolls; a plain wheel still scrolls.
- **Arrow keys** over the panel (editor_shell calls `nav.try_navigate` before its shortcut dispatch, like
  F2 -- elsewhere they stay the canvas nudge): Up / Down go to the nearest item above / below by
  global centres (a tile to the one in its column, the last grid row to the next layer row), Left /
  Right to the previous / next item in on-screen order (a grid row-major). A plain arrow selects like a
  click; Shift extends a range from the anchor (`nav.cursor` is where the next key starts).
- **Box select** (both views): a press on EMPTY space -- a flow's gaps and margin, below the last row;
  rows and tiles accept their own presses -- then a drag past 4 px draws a rubber band (top-level
  `LayersBoxOverlay`) that live-highlights the shape and Line items it touches, across layers, and
  auto-scrolls near the dock's edges (the band is kept in `_list` coordinates). The release selects
  them -- replacing the selection, or adding with Ctrl; leaves only (layers and leaves never mix). A
  plain click on empty space clears the selection. Logs `[layers] box n=N`.

**Resizable dock.** The width a grid reflows to comes from `DockResizeHandle`
(`ui/dock_resize_handle.gd`): a 5 px grip on the Layers column's LEFT edge, inside the column so the
ribbon toggle hides it too. Dragging sets the column's `custom_minimum_size.x` (the HBox docks fit
their content beyond that floor; the canvas, the one expand-fill child, gives up the room). Two
widths: the WANTED one the user dragged to (persisted per column slug, `UI_DOCK_WIDTH_PREFIX +
"layers"`, on release, logged `[dock] layers width=N`) and the APPLIED one -- wanted clamped to [250,
60 % of the window], re-fitted on entering the tree and on every window resize, so a width saved on a
big monitor never crushes the canvas on a small one and comes back when the window grows. A drag ends
(and saves) on its release, on the first motion without the button held (a release lost to Alt-Tab),
or when the column is hidden -- the grip can never keep resizing on plain hover.

**One class family, one wiring path.** `LayersLeaf` (`ui/layers_leaf.gd`) is every leaf row of the
dock -- shape rows, tiles, Line rows: press, eye toggle (`PanelRow.draw_eye_glyph`, the one eye glyph
layer rows use too), ctrl/shift/alt, context request. `ShapeItem` (`ui/shape_item.gd`) extends it with
everything a SHAPE shows and does whatever its layout: state (ids, badges, side tags, Layer Outline
recipe), glyphs, the drag payload (`{"shape_row", layer_id, seed_id}` -- so a tile dropped on a layer
row moves the shape exactly like a row), the reorder drop. The list's `LayerShapeRow` and
`ShapeTile` extend it and own only geometry (a tile drops before/after by its left/right half; its eye
is a top-right corner; badges show at 40 px and up). `LineItem` (`ui/line_item.gd`) is the Line twin
(`LayerLineRow`, `LineTile`) -- a separate family, since line and face ids are different id spaces. A
tile's thumbnail state and chrome (contrast well, art or placeholder, frames, corner eye) are
`TileLook` (`ui/tile_look.gd`, composition -- the two tile classes extend different bases), and every
piece of cached art is drawn by `ThumbnailPainter` (`ui/thumbnail_painter.gd`). `LayersPanel
._make_shape_item` / `_make_line_item` fill a row or a tile, `_wire_shape_item` / `_wire_line_item`
route its gestures once; `_items()` is the one on-screen walk (each `TileFlow` flattened row-major),
so selection, shift-range, `update_selection`'s in-place highlight, preview alpha,
`flash_shape_warning`, F2 rename and scroll-into-view serve both views unchanged.

**Rows are reused, not rebuilt.** `refresh()` keys every row, tile and `TileFlow` by what it shows
(`_pool.nodes`: "L:<layer>", "S:<seed>", "T:<seed>", "N:<line>", "M:<line>", "F:<layer>"), re-fills the
node already showing it, moves it into place (reparenting a tile whose shape changed layer) and frees
only what is no longer shown -- detached first, so `_list` never holds a stale row (a queued row used
to sit AHEAD of its replacement until the frame ended, and a same-frame lookup -- a menu action's
refresh, then the shell's rejection flash -- landed on it). Signals are wired ONCE, when a node is
created, and read the node's CURRENT ids when they fire, so a reused node that moved layers routes
right. A row's transient state -- hover, a warning flash, a rename in progress -- now survives a
refresh. `set_asset_key` drops every row (no state carries over to another asset). The press-time
rebuild deferral (`_deferred_refresh`) stays: a refresh can still detach or free a pressed row.

**Tile rename.** A tile edits its name in a strip over its bottom edge, at least 120 px wide -- wider
than a small tile -- so the field goes TOP-LEVEL (`PanelRow._rename_top_level`, on for tiles): a
top-level Control is a GUI root, drawn AND picked above every sibling tile (as a plain child it only
drew on top, and a click on its overhang went to the next tile, which selected it and blur-committed
the half-typed name), and it escapes the dock's scroll clip. It is kept inside the dock horizontally,
and a scroll commits it as a click elsewhere would -- a top-level field cannot follow its tile. A generated Layer Outline shape has
no tile (nor row) -- see LAYER_OUTLINES.md.

**Thumbnails.** The art is `FlatArt` (`features/flat_art.gd`) -- the fill/outline chain Fit Canvas's
ghost uses: the boundary the canvas draws (`face_ring`: curve-sampled only while `doc.curved_faces` is
on), `FillTriangulator.ring`, `FaceOutline.resolve`/`resolve_many`, gradient = mid-stop colour --
submitted pre-triangulated under one transform, never re-triangulated per draw. A thumbnail shows the
shape as it looks VISIBLE: `hidden` never changes the art (the tile draws a hidden shape at 30 %
alpha; preview alpha dims it too), and a compound's shared outline is grouped over every member,
hidden ones included (`CompoundOutline.group_members(..., include_hidden = true)`), so a hidden
compound never shows its cut line outlined.

**Pictures everywhere.** Every picture is the same cached art drawn by `ThumbnailPainter`:
- **Contrast well.** Art carries its coverage (`FlatArt.coverage`: area- and alpha-weighted mean
  luminance); below 0.35 it sits on a light well (`ThemeProvider.COLOR_THUMB_WELL_LIGHT`), else on
  the canvas colour -- house-style black outlines used to vanish on the dark well.
- **List icons.** A shape row and a Line row show an 18 px icon left of the name (`icon_rect`; the
  name moves right by the icon, `_name_x`); a layer row shows a COMPOSITE icon -- every unit and Line
  of the layer and of its sub-layers, in paint order (layers bottom-first,
  Lines above faces), drawn from the cache under one union bbox (`_fill_layer_icon`, `LayerRow
  .icon_parts`), even while collapsed. A unit is looked up ONCE per pass however many pictures show it
  (`_thumb.hits`); a landing redraws its row/tile at once and every composite holding it once per frame
  (`_thumb.icon_layers_of`, `_thumb.dirty_icons`).
- **Hover card** (`ui/shape_hover_card.gd`, `ShapeHoverCard`): after a 0.35 s dwell on a tile -- or on
  a list row's / layer row's ICON only, so scanning names never pops cards over the canvas -- a 160 px
  picture with the name, size in cells, layer path and badge notes, top-level and input-transparent,
  left of the dock at the item's height, clamped to the window. A press, a drag, a scroll or a refresh
  hides it. It replaces a tile's body tooltip (the eye hint and a warning flash stay tooltips).

**Thumbnail cache.** `refresh()` re-fills every row on each document change, so art comes from
`ShapeThumbnail.Cache` (`features/shape_thumbnail.gd`): shape units keyed by seed id, Lines by line
id (separate tables, separate id spaces), each with an exact signature of what the build reads -- the
curved-faces flag, then per member IN PAINT ORDER (a restack is a new picture) its id, the shared path
fingerprint (`FaceSignature`, the canvas's own key -- one definition, so no cache can go stale alone)
and its paint (a Line: its open-path fingerprint + outline). Two kinds of pass (`begin_pass`): the
shell's `refresh()` VALIDATES (fingerprints every unit it shows); a panel-local rebuild
(`_refresh_local`: a click, a chevron, a context-menu select, a view switch -- none can change the
document) TRUSTS whatever the last validating pass checked and skips the fingerprint, re-checking only
a unit whose member list moved. Safe because every document change reaches the panel through the
shell's synchronous refresh (`_after_model_change`). The cache forgets everything on `set_asset_key`
(another asset) or a different document instance (ids restart from 1) and prunes dead seeds.

**Thumbnails build progressively.** A refresh never builds art: `Cache.lookup` only says whether a
unit's entry is FRESH, handing back its stale art to keep drawing (`TileLook.pending`, a placeholder
dot when there is none yet), and the unit is queued on `ThumbnailScheduler` (`ui/
thumbnail_scheduler.gd`), which `Cache.build`s within 4 ms per frame -- at least one unit, so a huge
one still lands -- units whose item is on screen first. It reads the document when it builds (an edit
queued twice builds once), drops units that are gone, holds items by WeakRef, and reports each landing
(`built`) so every picture of that unit updates. `flush()` drains it synchronously (tests). Measured
on the library (2026-09-29, full refresh with every layer expanded; the first grid view of an asset):
241 faces -- list 18.1 ms, grid refresh 17.0 ms + ~5 ms of builds per frame until done (was one
227 ms block), grid validating 27.7, grid click 17.1; 139 faces -- 8.4 / 7.6 / 11.4 / 7.3 ms.

**Canvas hover -> item.** `CanvasView.hover_changed(kind, id)` fires from `set_hover` on a real change;
editor_shell maps a face to its unit (`CompoundOps.compound_primary`) or a Line to itself, anything
else to nothing, and calls `LayersPanel.set_canvas_hover`, which lights that one row or tile
(`PanelRow.set_external_hover` -- the hover look, draw-only, no hover signals) and unlights the
previous. No refresh and no scroll (it would jump the dock while the user mouses over the canvas); a
re-filled row takes its lit state from `_canvas_hover`. There is no loop with the row -> canvas hover,
which runs through `set_hover_preview`.

**Standing decision (2026-09-28, extended 2026-09-29).** The Layers panel has a Grid view in which only
shapes and Lines become tiles, each fitted to one uniform square by its own bbox (or, in Relative mode,
a layer's shared scale); layers stay rows. Sizing is Cols = Auto (Size is the target side, tiles
stretch to fill) or a fixed count (side follows width). The Layers dock is drag-resizable; its saved
width is always re-clamped to the window. Leaf rows share `LayersLeaf` (shapes: `ShapeItem` +
`_make_shape_item`; Lines: `LineItem` + `_make_line_item`); every panel walk goes through `_items()`,
which never returns a queued-for-deletion row. Rows are reused across refreshes (`_pool.nodes`), wired once,
reading their current ids. Every picture (tile, list icon, layer composite, hover card) is cached art
from `ShapeThumbnail.Cache` (keyed on `FaceSignature` + paint + paint order) drawn by
`ThumbnailPainter` on a contrast well -- never rebuilt for an unchanged shape, never re-fingerprinted
by a panel-local rebuild, and never built by a refresh (`ThumbnailScheduler` does, budgeted per frame,
on-screen first); a picture shows a shape as it looks visible. Arrow keys over the panel navigate it
(editor_shell asks `nav.try_navigate` first, like F2); box select, the name filter and canvas-hover
lighting are panel-local and never touch the document.


## Depth bands

A layer's block -- its row plus its own shapes, Lines and Grid tiles -- sits on a full-width background one
step lighter per nesting level, so the DIRECT parent layer of a shape reads at a glance. It matters most
in the Grid view, where a sub-layer's tiles come first and the parent's own tiles follow after the
sub-layer block (`_add_layer_row` recurses into sub-layers first): the two groups would otherwise be one
blob on the flat panel colour.

- **Colour.** `ThemeProvider.depth_band(depth)` = `COLOR_PANEL_BG` lerped toward white by `BAND_STEP` (0.05)
  per level, capped at `BAND_MAX_DEPTH`, opaque. Depth 0 IS the dock colour, so a root layer's block looks
  as it always did; a sub-layer's is the first visible step. It stays lighter than the dark tile well
  (`COLOR_CANVAS_BG`), so well contrast is kept. `BAND_STEP` is the one knob.
- **Depth is `parent_id`, never z** (a sub-layer can have a z below its parent and still list under it):
  `LayersPanel._layer_band(layer_id)` = `depth_band(1 if is_sub_layer else 0)`. It is a function of an integer
  depth, so lifting the one-level cap in `LayerStore` needs no change here.
- **Who paints.** `PanelRow.set_band` (layer rows, List-view shape rows, Line rows; transparent by default,
  so the FileSystem / SVG / recycle-bin lists are unchanged) and `TileFlow.set_band` (the per-layer grid:
  tiles, gaps and left margin). Tiles paint nothing of their own -- their state wash and well draw over it.
  Both fills run `PanelRow.BAND_BLEED` (1 px) past the bottom edge to cover `_list`'s 1 px separation, so
  rows of one band leave no stripe; the next sibling overpaints its own band at a change of depth.
- **Pushed every pass** (`_add_layer_row`, `_make_shape_row`, `_make_line_row`, `_add_tiles`), because nodes
  are reused through `_pool.nodes`: a layer moved under or out of a parent is re-banded by its next refresh.
  No wrapper node per layer (tests and `_items()` index `_list`'s children directly).
- The selection / hover look (accent wash + stripe, white wash) draws on top of the band. App-only: no
  undo, no export, no Settings key, no toggle.

**Standing decision (user request, 2026-10-07).** Each layer's block is shaded full-width, one `BAND_STEP`
lighter per nesting level (by `parent_id`), root = the panel colour, in both List and Grid views; the band is
drawn by the row / `TileFlow` itself and re-pushed on every refresh pass, never by a wrapper node.

## Parent chains are acyclic by construction (2026-10-18)

`LayerStore.can_set_parent` stops the app making a cycle; `LayerStore.from_json` calls `break_parent_cycles` (a self-parent or a loop becomes
a root, one `[io] layer parent cycle broken` line) so a damaged file cannot recurse a walk forever. The walk-up loops (`is_visible`,
`is_locked`, `SvgGridPaste._look`) also stop at `LayerStore.MAX_DEPTH` (64).
