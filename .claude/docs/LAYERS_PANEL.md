# Layers panel — naming, focus, layer moves, preview alpha, grid view

Layers-panel and Layer-mode behaviour with no feature doc of their own. Moved verbatim from CLAUDE.md's
Standing decisions (2026-09-26); CLAUDE.md keeps short invariants pointing here. Full-path name
uniqueness lives in `NAME_UNIQUENESS.md`. The grid (thumbnail) view and the resizable dock are at the
end ("Grid view").

## Directional duplicate naming

**Directional duplicate naming.** `TopologyOps.duplicate_layer`/`ComponentOps.add_instance`
auto-derive the opposite side when copying a layer/making a component's first instance. Two
sources feed this, explicit tag first: 3 independent axis tags on `LayerData`/`FaceData` — `side`
(horizontal: `""`/`"left"`/`"center"`/`"right"`), `side_v` (vertical: `""`/`"top"`/`"center"`/
`"bottom"`), `side_r` (radial: `""`/`"inner"`/`"outer"`) — set via the Layers panel row context
menu's 3 separator-delimited radio-item groups (Left/Center/Right, Top/Center/Bottom,
Inner/Outer; "Center" appears in both the horizontal and vertical group since it's the neutral
midpoint of either axis, not paired against an opposite the way the other values are), shown as a
compact multi-letter badge next to the row (e.g. "TL" for top-left) instead of hand-typed name
text — any axis tag being set takes priority over the name-text fallback (copy gets each axis's
own opposite value via `TopologyOps.opposite_side_h`/`_v`/`_r`, name unchanged); only when ALL 3
axes are untagged do both functions fall back to detecting a lone left/right word already in the
source name via regex (`TopologyOps.opposite_directional_name`/
`ComponentOps._opposite_directional_name`, left/right/l/r only — NOT extended to top/bottom/
inner/outer, legacy behavior unchanged) and text-swapping it. `duplicate_layer` flips the
duplicated geometry on whichever axis actually swapped — horizontally when `side` was
left/right, independently vertically when `side_v` was top/bottom (both can fire at once for a
shape tagged on both axes, e.g. "top-left" duplicates into a diagonally-mirrored "bottom-right");
`side_r` (inner/outer) and "center" swap their tag but never flip, no mirror axis applies to them.
`add_instance` swaps all 3 axis tags the same way but, per its own doc comment, never flips
regardless of axis. Shapes (`FaceData.side`/`side_v`/`side_r`) have no auto-derivation of their
own — tag + badge only, plain carry-over on duplicate (e.g. `TopologyOps.commit_duplicate_scaled`,
`duplicate_layer`'s own per-shape loop), same as a shape's custom name.

## Parent-name pattern

**Parent-name pattern.** A shape's display name can be auto-composed as its owning layer's own
name verbatim (e.g. layer "Arm" → shape name "Arm"), prefix ONLY — never the side-tag suffix too,
since that's already shown as its own badge right next to the name (`_draw_side_badge`); folding
it into the text as well would just duplicate it — see `TopologyOps.shape_uses_parent_name`. Only
takes effect while the shape actually carries at least one side tag (the badge is what the suffix
means; an untagged shape has nothing for the pattern to distinguish); turned on either per-shape
(`FaceData.use_parent_name`, the
shape row's "Use Parent Name" context-menu item) or forced for EVERY direct shape child of a
layer at once (`LayerData.force_children_names`, the layer row's "Auto-name Children" item —
overrides each child's own flag, shown disabled+checked on a child while active). Renaming the
owning layer live-updates every child using the pattern for free — `ui/layers_panel.gd`'s
`_make_shape_row` reads the layer's name fresh on every `refresh()`, and a layer rename already
triggers one. Two sibling shapes under the pattern can never end up with the identical tag combo
(same composed name): `TopologyOps.parent_name_conflict`/`layer_force_children_names_conflicts`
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
— `{"seed_id"}` for a shape, `{"layer_id"}` for a layer/sub-layer — and
`editor_shell._on_panel_selection_changed` resolves both into `CanvasView.set_edit_focus` (a shape
via `TopologyOps.connected_component`, a layer via `TopologyOps.layer_vertices`, which folds in that
layer's own sub-layers). Focus is a *scope*, not a selection: it decides which vertex handles draw
and what EditTool may touch, and an EMPTY focus means "no restriction at all" — which is exactly why
a selected layer emitting nothing was a bug (Vertex mode kept showing every layer's handles). Only a
shape row additionally mirrors into the real `SelectionModel`; a layer row deliberately does not,
since selecting every face in a layer would arm the next paint/nudge over the whole thing.
Dropping a shape from the toolbar goes through this same path rather than touching focus/selection
directly: `AddShapeTool.shape_added` carries the new face + its layer, `editor_shell
._on_shape_created` calls `LayersPanel.select_shape` (the programmatic twin of a plain row click,
minus the click's active-layer/Shape-mode side effects), and the panel's own
`panel_selection_changed` resolves both the canvas edit focus and the real selection — so a fresh
shape comes up selected, focused, and with its layer auto-expanded in the panel, while
`ToolController._on_shape_added`'s hand-off to Vertex mode is unchanged.

## Layer mode snaps by bounding box

**Layer mode snaps by bounding box, against every other layer.** Every other EditTool mode's
smart-align magnet (`_apply_alignment`) pairs each dragged vertex against candidates scoped by
`CanvasView.is_in_edit_scope`. Layer mode can't use either half: the panel focus *is* the layer
being dragged (a Layers-panel row click sets focus AND selection, see "Edit focus ≠ selection"), so
scoping left zero candidates and a layer was the one thing that could never snap to anything; and a
whole-layer drag carries hundreds of vertices, so the pair loop would be millions of comparisons per
frame. So Layer mode has its own pair (`_gather_align_candidates_layer` / `_apply_alignment_layer`)
built on `features/bbox_align.gd`: the dragged side is the selection's bbox anchors
(left/center/right, top/middle/bottom — 3 x + 3 y values, flat cost regardless of layer size), and
the candidate side is flat coordinates gathered from every OTHER visible, unlocked layer — each
one's vertices *and* its own bbox anchors, so a layer can land edge-to-edge or center-to-center as
well as on a lone point. Ignoring the edit focus here is the second deliberate deviation from
`is_in_edit_scope`'s semantics (the first is the same function's active-layer fallback). Guides
always render in the "outside" color, since a Layer-mode match is by construction never the dragged
layer's own geometry. Two more Layer-mode gestures came with it: **Flip** H/V now applies to a layer
(`_flip_shape_mode_active` — `flip_shape` just reflects about the selection bbox; Mirror Shape shares
the gate since `ShapeMirror` pairs a layer's separate shapes across the axis, `.claude/docs/MIRROR.md`),
and **right-click** opens a layer z-order menu (`TopologyOps.bring_layer_*`/
`send_layer_*` over the already-family-aware `LayerStore.reorder`) instead of the Face/Shape arrange
menu, whose within-layer face ordering does nothing when the whole layer is selected.

## Reassigning shapes to another layer

**Reassigning shapes to another layer: four entry points, two ops, one menu builder.**
`TopologyOps.move_shape_to_layer` (one shape unit — its Border and compound parts ride along) and
`move_selection_to_layer` (the raw canvas selection) are the only two mutations; everything else is
UI. The entry points are the Layers panel's drag-a-shape-row-onto-a-layer-row
(`shape_move_to_layer_requested`, single shape), a layer row's "Move Selection Here"
(`move_selection_requested`), the shape-row right-click's **"Move to Layer >"** submenu
(`shapes_move_to_layer_requested`, 1..N multi-selected rows, one undo step for the batch), and the
canvas right-click arrange menu's own copy of that submenu (Face/Shape/Layer mode,
`_on_canvas_move_menu_action`). Both submenus are built by **`ui/layer_menu.gd`**
(`LayerMenu.populate`) so the destination list is identical: top-first z-order, each layer followed
by its own indented sub-layers, **item id = layer id** (no parallel index table, unlike
`_ARRANGE_MENU_ACTIONS`). Three rules worth keeping: (1) a submenu's pick arrives on the SUBMENU's
`id_pressed`, never the parent popup's — both parent handlers explicitly ignore the submenu's own
parent-item id, since a layer id would otherwise be read as a menu action; (2) the *panel* drops
shapes already sitting on the target before emitting, so the shell's batch is never a no-op and
never pushes a dead undo step (see "Every persisted document mutation is an undo step"); (3) the
sole source layer is grayed out, but a selection already spread across two or more layers grays out
nothing — moving onto any one of them consolidates the rest there. A cross-layer multi-select gets
the menu WITHOUT "Group" (`TopologyOps.create_group` needs one common parent), which is why
`LayersPanel._on_shape_context` no longer bails out on one. A Shape Component/Instance refuses to
move at all (its geometry is resynced from its master's layer every tick) and flashes the row red.
**A multi-select is what the dock HIGHLIGHTS, not just `_selected_shape_keys`**: a canvas-made
selection only lights rows (`_shape_selected`), so `LayersPanel._adopt_highlighted_shapes` folds every
lit row into the dict before a right-click or a press acts on it — otherwise both collapsed to the one
clicked shape. A press on a row already in a 2+ multi-select does NOT collapse it at once (it may start
a drag of the whole selection); `_collapse_shape_select_on_release` defers that until the button is up
and skips it if the row's `drag_started` fired, and `_on_shape_dropped_on_layer` routes a drop of a
multi-selected row through the same batch path as the menu.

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
resolving for a viewing aid). A shape's own Border (`TopologyOps.find_border`) cascades to the same
alpha automatically (`editor_shell._on_preview_alpha_changed`) — a Border sits fully opaque directly
behind its parent, so dimming only the parent just revealed the Border's own flat fill instead of
true transparency; the Border's Layers-panel row (an indented child right under its parent, see
`LayersPanel._add_shape_rows`) updates its eye icon to match too.

## Grid view

**Grid (thumbnail) view.** The panel's top bar (`ui/layers_view_bar.gd`, `LayersViewBar`) toggles
List / Grid. In Grid, only SHAPES change: layer and sub-layer rows stay rows (chevron, eye, lock,
rename, drag, every context menu), and an expanded layer's shapes become square tiles
(`ui/shape_tile.gd`, `ShapeTile`) in one `TileFlow` (`ui/tile_flow.gd`) under its row. Each tile
draws its shape unit (a compound's primary and parts; a Border gets its own tile right after its
parent, dashed frame) fitted to the square by its OWN bbox, aspect kept -- big shapes scale down,
small ones up, so every shape reads at one size. That erases relative scale, so the tooltip carries
the name plus the unit's size in cells; no name is drawn on the tile. Lines keep their list rows under
the grid (different id space and menu; v1). The SVG kind is untouched (`SvgTreePanel`).

**Sizing: Size and Cols cannot both be fixed under a changing width**, so the bar offers Cols =
Auto | 1..8. Auto: Size (24..160 px) is the wanted side, `TileFlow.layout` fits as many columns as
the width allows and stretches every tile so the row has no ragged gap. N: side = width / N and the
Size slider greys out. A Size/Cols change only reflows the live `TileFlow`s (no row rebuilt, no
thumbnail re-read); a List <-> Grid switch rebuilds. The three settings are app-wide
(`UI_LAYERS_VIEW_MODE` / `_TILE_SIZE` / `_TILE_COLUMNS`), persisted by the bar itself on COMMIT only
(toggle, Cols pick, slider release) -- every Settings write is a disk save -- and logged then as
`[layers] view=grid tile=56 cols=auto`.

**Resizable dock.** The width a grid reflows to comes from `DockResizeHandle`
(`ui/dock_resize_handle.gd`): a 5 px grip on the Layers column's LEFT edge, inside the column so the
ribbon toggle hides it too. Dragging sets the column's `custom_minimum_size.x` (the HBox docks fit
their content beyond that floor; the canvas, the one expand-fill child, gives up the room), clamped to
[250, 60 % of the window], persisted per column slug (`UI_DOCK_WIDTH_PREFIX + "layers"`) on release,
logged `[dock] layers width=N`.

**One class family, one wiring path.** `ShapeItem` (`ui/shape_item.gd`) holds everything a shape
shows and does whatever its layout: signals, state (ids, visibility, preview alpha, badges, side
tags), glyphs, modifier clicks, the drag payload (`{"shape_row", layer_id, seed_id}` -- so a tile
dropped on a layer row moves the shape exactly like a row), the reorder drop. The list's
`LayersPanel._ShapeRow` and `ShapeTile` extend it and own only geometry (a tile drops before/after by
its left/right half; its eye is a top-right corner; badges show at 40 px and up). `LayersPanel
._make_shape_item` fills and wires either one; `_items()` flattens each `TileFlow` into the on-screen
walk (row-major), so selection, shift-range, `update_selection`'s in-place highlight, preview alpha,
`flash_shape_warning`, F2 rename and scroll-into-view all serve both views unchanged. Rename on a tile
edits in a strip over its bottom edge (`PanelRow._rename_rect`). A Layer Border tile has no
swatch/number, so in Grid only its menu adds "Border Color…" / "Border Width…" (the list keeps them
on the row, see LAYER_BORDERS.md).

**Thumbnails are cached by signature.** `refresh()` rebuilds every row on each document change, so a
tile's art never re-samples on its own: `ShapeThumbnail.Cache` (`features/shape_thumbnail.gd`) keys
each unit by seed id with an exact signature of what the build reads (member ids, loop positions,
edge curves, fill/gradient stops, stroke) and rebuilds only a changed unit; the pass computes
`CompoundStroke.plan` once, on its first miss. The cache forgets everything on a different document
instance (ids restart from 1) and prunes dead seeds. The art itself is `FlatArt`
(`features/flat_art.gd`) -- the fill/stroke chain Fit Canvas's ghost uses (`FillTriangulator.ring`,
`FaceStroke.resolve`/`resolve_many`, gradient = mid-stop colour) -- submitted pre-triangulated under
one transform, never re-triangulated per draw. A hidden shape draws at 30 % alpha; preview alpha dims
the art too. Measured on the library (2026-09-28, full refresh with every layer expanded): 241 faces
list 21.7 ms / grid warm 32.6 ms / grid cold 245 ms (first view of the asset); 139 faces 11.9 / 17.6
/ 50.0 ms.

**Standing decision (2026-09-28).** The Layers panel has a Grid view in which only shapes become
tiles, each fitted to one uniform square by its own bbox; layers stay rows. Sizing is Cols = Auto
(Size is the target side, tiles stretch to fill) or a fixed count (side follows width). The Layers
dock is drag-resizable. Tiles and rows share `ShapeItem` and `_make_shape_item`; every panel walk goes
through `_items()`. Thumbnails come from `ShapeThumbnail.Cache`, never rebuilt for an unchanged shape.
