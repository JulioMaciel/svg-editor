# Line — a first-class standalone open path in its own store

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture
map and Standing decisions sections).

## What it is

The grid kind's Figma/Illustrator-shaped open path — the direct sibling of Outline
(`.claude/docs/SHAPE_OUTLINES.md`), one feature over: Outline gave a *face* a real painted band along its own
closed boundary; a Line is the SAME resolver applied to an *open* chain that has no face at all. A
Line has no fill, no area, no interior — it is exactly the visible band a real outline width resolves
to, nothing more.

It replaces the old "Add-Line" tool's ribbon-shape face (`TopologyOps.add_line_shape`/
`ribbon_loop_points`, removed outright once the new tool shipped — see the `FORMAT_VERSION` 41
history in `documents/asset_document.gd` for the even-older Lines/Outlines system this one-feature-
back predecessor itself replaced). That ribbon baked the width into `2N` offset vertices at creation
time — the exact weakness profile the retired Border had before Outline: no live width edit, `2N` handles for an
`N`-point path, a hand-rolled miter with no round/bevel/miter-limit, and no caps at all. A Line fixes
every one of those the same way Outline fixed them for a face.

## Data model — a fifth topology store

`LineData` (`documents/line_data.gd`) + `LineStore` (`documents/line_store.gd`), siblings to
vertices/edges/faces/layers on `AssetDocument` (`doc.lines`), not a flag on `FaceData`:

```gdscript
var chain: PackedInt32Array   # vertex ids in order, >= 2, never closed
var layer: int
var hidden: bool = false
var name: String = ""
var outline_width: float = 1.0   # a Line's outline IS its whole reason to exist -- starts nonzero
var outline_color: Color = Color.BLACK
var outline_join: int = FaceData.OutlineJoin.MITER   # reused, not a second enum -- see below
var outline_cap: int = LineCap.BUTT                 # enum LineCap { BUTT, ROUND, SQUARE }
```

**Why a separate store beat an `open` flag on `FaceData`.** A Line shares no semantics with a face —
no fill, no gradient, no pattern, no hole, no area. An `open` flag would have meant a guard
at every closed-loop assumption already in the codebase: `boundary_edge_ids`' wrap pair, area/vertex-
count stats, every `*_candidate_faces` predicate, the export fill entry, `Picker.topmost_face`, and
more. A separate store pays instead in ADDITIVE plumbing (a fifth set of rows, a fourth selection
kind, a second bake pass) — nothing existing had to grow a branch. This mirrors `part_of` riding as a field
on `FaceData` only because a part genuinely IS an ordinary face; a Line isn't.

**No `outline_align`.** An open path has no interior, so INSIDE/OUTSIDE are undefined — a Line's
outline is always centred, exactly like every SVG outline is (see `SvgFlatten._append_stroke`).

**`outline_join` reuses `FaceData.OutlineJoin`**, not a second enum — the exact hazard
`SvgNode.geometry_join()`'s own doc comment warns against (two independently-defined enums silently
disagreeing). `LineCap`'s own value order matches `SvgNode.LineCap`'s SVG keyword order (BUTT, ROUND,
SQUARE) for the same reason.

**Serialization is NOT sparse the way a face's outline is.** `FaceData.to_json` nests `outline_*` inside
an `if outline_width > 0.0` guard because an unoutlined face is the overwhelmingly common case.
`LineData.to_json` writes width/colour unconditionally — an unoutlined Line is invisible everywhere
(see "A unoutlined Line" below), so there is no meaningful "just-created, not yet styled" state to
optimize for. `AssetDocument` itself IS sparse about the whole store: `lines` is written to the
top-level JSON only when `doc.lines.count() > 0` (`FORMAT_VERSION` 54), so a line-less document —
every asset predating this feature — serializes byte-identically, and no `AssetStore.content_hash` /
Atlas Export cache entry shifts for existing assets.

**Geometry rides on the shared vertex/edge stores.** `chain` is vertex ids exactly like `FaceData
.loop` is, and the segments between them are ordinary `EdgeData`. This is what buys most of the
feature for free: Vertex mode drags a Line's points, Curve mode bends its chain edges (no special
case needed anywhere in `EdgeData`/curve math), smart-align snaps to them, and `ExportBounds`' grid
branch — which hulls vertices via edges, not faces — already counted them with no change (see
"Export" below for the one real gap this exposed).

## The shared resolver — `features/face_outline.gd`

`FaceOutline.resolve` (closed ring) gained a sibling, `resolve_open` (open chain) — same file, not a
second one, so the class's own "the ONLY implementation" guarantee (`CanvasView` and
`AtlasBoundarySampler` can never disagree about a band) covers both shapes:

```gdscript
static func resolve_open(pts: PackedVector2Array, width: float, join: int, cap: int) -> Dictionary
    # -> {"outers": Array[PackedVector2Array], "holes": Array} -- resolve's own contract
```

It is `SvgFlatten._append_stroke`'s open-subpath call verbatim: one `Geometry2D.offset_polyline`
call, half-width delta, the chain's own join and cap (`geometry_end(cap)`, the `LineCap` twin of
`geometry_join`). Three deliberate differences from `resolve`:

- **No winding normalization.** A polyline's band is direction-independent — `signed_area` on an
  open chain is meaningless.
- **`pts.size() >= 2`, not `>= 3`.** A two-point line is the common case — the same guard
  `SvgFlatten.node_geometry` uses for an open subpath (`>= 2`, not `>= 3`).
- **No `align` parameter at all** — see "No `outline_align`" above.

`outward_reach_open(width) -> float` is `width * 0.5`: a ROUND cap is a half-disc of that radius.
A SQUARE cap's corners (half a width along the tangent AND the normal) and a MITER join's spikes
reach further; `FaceOutline.corner_tips` gives those points exactly and `ExportBounds._outline_tips`
merges them into the frame (2026-09-26). Drives `ExportBounds`' own line-reach pass (below).

## Canvas draw — `ui/canvas_view.gd`

**A fourth cache, `CanvasPolyCache.lines`**, `CanvasPolyCache.outlines`'s shape verbatim (keyed by LINE id, a
separate id space from face id, so it cannot share that cache): `{sig, world, idx, screen, view}`
with `world`/`idx`/`screen` arrays of bands. `_line_signature(l)` gathers chain vertex positions plus
each chain edge's curve data (`FaceSignature.write_line` -- the one path fingerprint `CanvasPolyCache.face_signature`
also uses, walked without wraparound)
plus `outline_width`/`join`/`cap` — **`outline_color` deliberately excluded**, applied at submit time,
so a colour-only drag re-uses cached bands at zero Clipper cost, `CanvasPolyCache.outline_signature`'s own rule.

**No separate "plain points" cache** the way a face's fill has (`CanvasPolyCache.faces`). A face's plain
loop is traced by hover/selection/boundary-edge drawing for EVERY visible face every frame regardless
of selection state, which is why it's cached. A Line's hover/selection outline traces its CHAIN
skeleton (not its band — the same "loop, not outline" rule a face's own outline follows), but only
for the currently hovered/selected line(s) — a small, bounded set, not every visible line every
frame — so `CanvasPolyCache.line_world_points(l)`/`ViewCurveSampler.line_points` (the `CanvasPolyCache.face_world_points`/
`ViewCurveSampler.ring_points` open-chain twins) are computed fresh each time with no measurable cost.

**Draw order: every Line of a layer draws ABOVE every face of that layer.** `FaceStore._order` and
`LineStore._order` are independent flat lists with no defined interleaving between the two kinds —
building one would touch every z-order op in the codebase for a feature that doesn't need it. The
per-layer face loop in `_draw_faces_and_edges` runs to completion, THEN every Line of that layer
draws. This must (and does) agree with the bake's own order — see "Export" below.

`Picker.nearest_line` is the pick-time counterpart: a hit is the cursor's distance to the OUTLINE
BAND (`outline_width * 0.5`, converted to screen px), not the bare skeleton — a wide Line is easier to
click than its thin chain. Priority in `Picker.pick` is vertex > edge > **line** > face, one tier
below the shared vertex/edge geometry (so Vertex/Edge-mode clicks on a Line's own chain still win)
and above a plain face fill, matching the "what's actually on top wins" draw-order rule.

## `ShapeVisibility.edge_visible` gained a Line case

The standing decision "an edge that bounds no face has no presence of its own" used to have exactly
one fallback for that case: answer from the edge's own layer/`hidden` flag, because a face-less edge
otherwise had nothing else to defer to. A Line's chain edges bound no face either — without an
explicit case, a HIDDEN Line's chain edges would answer from the fallback (`e.hidden` is never set by
a Line, so they'd read as always-visible) regardless of the Line's own `hidden` flag: fully
hoverable/clickable/box-selectable while drawing nothing. The exact 2026-09-13 bug this standing
decision already records, one store over. `ShapeVisibility.line_owning_edge(doc, eid)` (O(result) via
`LineStore.using_vertex`) resolves which Line, if any, owns a face-less edge; `edge_visible` answers
from THAT Line's own `hidden`/`layer` when one is found, and only falls through to "always visible"
for a genuinely ownerless/orphan edge.

## Export — `features/atlas_boundary_sampler.gd`, `features/export_bounds.gd`

A Line has no fill entry at all — `AtlasBoundarySampler.build`'s grid branch walks `doc.lines.ids()`
in a pass of its own, AFTER every face's own entries, appending each visible/unhidden/outlined Line's
band via `_append_line` (`_append_outline`'s open-chain twin: `FaceBoundarySampler.line_polyline` ->
`FaceOutline.resolve_open`). Appending last is what makes a Line paint over its layer's faces in the
bake too — `PolygonSdf.nearest_polygon_index` resolves topmost-containing-wins by higher index, the
same rule the canvas draw order already follows. **The `any_holes` trap applies identically to a
Line's own bands**: `build`'s return line collapses the whole document's `holes` array to `[]` unless
its `any_holes` flag is set, so a hole-bearing Line band (a self-crossing chain can legitimately
produce one) must set that flag too, or an unrelated outline band's own entry gets silently discarded
alongside it.

`ExportBounds`' grid branch hulls a Line for free through the SAME vertex/edge walk a face's boundary
already uses — but needed two real fixes: (1) `_max_outline_reach` gained a line pass
(`FaceOutline.outward_reach_open`), and (2) `_visible_edge_ids` had to start walking `doc.lines` too —
without it, a Line's own chain edges would never enter the visible-edge set AT ALL regardless of the
Line's visibility (they bound no face, so the face-only walk never reaches them), which would have
excluded even a fully VISIBLE Line's own vertices from the export region entirely. Both directions of
this mistake are covered: a hidden Line no longer grows the region, and a visible one is no longer
dropped from it.

## The tool — `features/line_tool.gd`

Same `class_name LineTool`/`ToolController.Id.LINE`/`ToolBar.Btn.LINE`/`L` key as the old ribbon tool
it replaced — no shell/toolbar registration changes needed.

**Drag-vs-chain is decided only on the very first point.** `on_pressed` always just records the press
point without appending it; `on_dragged` watches the live point (world-space, not cell/pixel, so it
works correctly under the decimal-grid toggle too) for moving more than a small epsilon away from the
press point and switches into drag mode the first time that happens, previewing a straight 2-point
line from press to cursor; `on_released` either commits that 2-point line (drag mode triggered) or,
for a plain click, appends the press point as the chain's first anchor and falls into the click-chain
behaviour every subsequent press already had. Once the chain holds 1+ points, every further press is
an unconditional "append a point" click on `on_pressed` alone — Figma's own pen tool never lets you
drag-extend an already-started chain either.

**Sticky defaults** — `ctx.line_default_width/_join/_cap/_color` (the width in grid cells, like
`ctx.outline_default_width`), `ctx.outline_default_*`'s own
3-touch-point pattern (field on `ToolContext` + `SettingsKeys.UI_LINE_DEFAULT_*` + loaded at boot).
**Unlike ShapeOutlinePanel's controls, this tool's own scroll-resize gesture does NOT write the sticky
default back** — it mirrors `AddShapeTool`'s own `_half`/`DEFAULT_HALF` precedent instead: a
transient per-session adjustment (`_width` in cells, seeded from `ctx.line_default_width` on activate, reset
on deactivate), never persisted by the tool itself. Only the Outline panel's own width/colour/join/cap
controls, once armed on a selected Line (see below), actually change the sticky default — the same
division of labour the old ribbon tool never had a panel to share with.

The live ghost repurposes `CanvasPreviews.set_line`/`_draw_line_preview` (the old tool's own
ribbon-polygon ghost) to resolve through `FaceOutline.resolve_open` instead, preserving the file's
existing "preview == what commit would produce" discipline; `TopologyOps.add_line(doc, cells, layer,
width, color, join, cap)` is the commit op, `vertex_at_or_create`/`connect_vertices` reused verbatim
from every other creation tool.

## UI — the Outline page's Shape face gains a Line half

Rather than a second panel, **`ui/shape_outline_panel.gd`** (`.claude/docs/SHAPE_OUTLINES.md`) grew one more row:

- **CAP** (Butt/Round/Square, icon-only radio row, `LineCap`) — a Line's own half of the panel, the
  same template ALIGN/JOIN already established. `_Icon.Kind` gained `CAP_BUTT/CAP_ROUND/CAP_SQUARE`
  **appended**, never inserted (the `ToolButton.Glyph` rule applied to this panel's own icon enum
  too).
- **ALIGN disables while the current targets are lines; CAP disables while they're faces.** A mixed
  face+line selection disables both, still applying width/colour/join to everything — the closest
  thing to `common_outline_align`'s own "nothing definite to show" contract, extended across kinds.
  `set_align_enabled`/`set_cap_enabled` grey out a whole row independently.
- **Width/Colour/Join are shared.** JOIN in particular needed a combining function
  (`ShapeOutlineFace._common_join_across`) since `OutlineTargets.common_outline_join`/
  `common_line_outline_join` each only answer within their own kind — a face/line DISAGREEMENT on
  join must ALSO read as "mixed" (-1), not silently prefer one kind.
- **Remove Outline stays face-only.** A unoutlined Line is invisible everywhere (canvas, bake,
  picking — see `LineData`'s own class doc), so `ShapeOutlineFace.sync_panel` keeps the button disabled
  outright whenever any Line is among the current targets; deleting the Line (Layers panel row) is
  the actual "remove" action for one.

`features/outline_edit_session.gd` gained a **separate** `_lines` snapshot dict beside `_faces` — not
a kind-tagged key in one shared dict, since face ids and line ids are different id spaces (both
stores start at 1) and merging them risks a same-numbered face and line reading as the same entry.
`preview_width`/`preview_color`/`commit_width`/`commit_color`/`_restore` all touch both dicts at
once, so a mixed drag (a face and a Line dragged together) still collapses into exactly ONE undo
step — the two independent dirty flags (`_dirty_width`/`_dirty_color`) stay untouched, since only
width/colour are ever DRAGGED through this session; align/join/cap are one-click-and-done, handled
directly by `editor_shell`'s own `_on_outline_*_picked` handlers.

`editor_shell._outline_mode_active()` widened: true for Face/Shape mode (unchanged, a face target),
OR **any mode at all** with 1+ Line actually selected — a Line's own `SelectionModel.Kind.LINE` entry
can arrive from a Layers-panel row click regardless of which edit mode was active before it.

## Layers panel rows — `ui/layers_panel.gd`

**A new, deliberately LEAN `LayerLineRow` class** — name, eye toggle, right-click context menu — NOT a
reuse of `LayerShapeRow`. Line ids and face ids are different id spaces (both stores start at 1), so a
shared row class risks its context menu reading a Line's own id as a face id (Add Outline
makes no sense on a Line at all). `LayerLineRow` skips `LayerShapeRow`'s entire outline/tint/component/
side-tag/drag-reorder machinery — deliberately out of v1 scope (see "Known gaps" below) — and
**overrides `_show_trash() -> false`**, `LayerShapeRow`'s own convention: the eye icon and a hover-trash
icon would occupy the same rightmost slot and collide, so Delete lives only in the context menu.

**A separate `_selected_line_keys` multi-select dict**, not folded into `_selected_shape_keys`, for
the same id-space reason. Every existing mutual-exclusivity site (`_on_shape_row_selected`,
`_on_layer_row_selected`, `clear_selection`, `select_shape`, etc.) was widened to clear this dict too
— Lines, shapes and layers are all mutually exclusive in this multi-select, the existing shape/layer
rule extended one kind further.

**A layer holding ONLY Lines (no faces, no sub-layers) needed its own small fix**: `_add_layer_row`'s
`has_shapes` computation (which gates whether the row's chevron even responds to a click) only ever
counted `shapes`/`sub_layers` — without adding `lines` to it, such a layer's chevron would never
toggle, permanently stranding its Line rows uncollapsible AND unexpandable in the UI, since
`expanded` starts false with nothing able to set it true.

**`panel_selection_changed`'s new `{"line_id"}` entry mirrors into the real `SelectionModel`**
(`Kind.LINE`), unlike a `{"layer_id"}` entry (edit-focus scope only) — the same distinction a
`{"seed_id"}` shape entry already makes. `refresh()` gained a 6th `selected_lines` param (threaded
through every internal re-refresh call site) so a Line selected on the CANVAS (not through its own
row) still shows its row highlighted — `_make_line_row`'s `selected` check reads BOTH this panel's
own multi-select AND the passed-in real selection, `_shape_selected`'s own two-source check extended
one kind further; `_add_layer_row`'s auto-expand-on-selection logic got the matching Line-aware
branch too.

## Close Path / Open Path — `TopologyOps.close_line`/`open_face`

Figma's own toggle between an open Line and a closed face, both directions through a shared candidate
predicate used by BOTH the menu's own enablement check and the op itself — the Split/Hull discipline
(`CLAUDE.md`'s own "a shared predicate is the only way in" pattern) applied here too.

- **`close_line_candidate`**: chain has `>= 3` points (a 2-point Line has no interior to enclose) and
  no wrap edge already connects its last point back to its first.
- **`close_line`** mints that wrap edge (a plain straight segment), creates a face whose loop is the
  chain as-is, carries layer/hidden/name across, maps the Line's own outline onto the face's own
  `outline_*` (always `CENTER` — cap is dropped, a closed ring has none), and removes the `LineData`.
  **The new face's fill is fully transparent**, not some arbitrary opaque colour — closing a path
  should look like what it was a moment ago (an open outline, now closed), not suddenly become a
  solid block of colour; the user repaints it explicitly once they want a real fill. Such a
  see-through face bakes ONLY its outline band (`AtlasBoundarySampler._see_through`, 2026-09-26):
  its transparent disc used to join the SDF's union silhouette, blurring the ring's inner edge and
  anything drawn inside it. SvgToGrid mints the same face for an outline-only closed SVG subpath, and a
  real Line for an open one (`SVG_ASSETS.md` "Outlines with no fill").
- **`open_face_candidate`**: refuses a Component-master-or-instance (opening one would desync a
  resynced-every-tick instance), and refuses
  an edge shared by two faces (opening it would leave the OTHER face with a hole in its own
  boundary).
- **`open_face`** rotates the loop so the dropped edge's own two endpoints become the chain's last
  and first vertex (every OTHER boundary edge — and any curve it carries — rides along untouched,
  since only the cut edge itself is ever removed), creates a Line from it (align dropped, cap
  defaults `BUTT`), then removes the face and the cut edge. **`edge_id` is always the user's own
  Edge-mode selection — which edge gets dropped is never guessed.**

**Reached from the Layers panel only, not the canvas right-click arrange menu.** The plan's original
intent was both, but the existing arrange menu is hard-gated to Face/Shape/Layer mode
(`CanvasMenusController.on_secondary` returns early for any other mode), while Open Path fundamentally needs an
Edge-mode selection (exactly one edge) to know which edge to drop — retrofitting Edge-mode support
into that menu's own item-id/dispatch-table machinery was judged a larger, riskier undertaking than
this polish feature (conversion between a Line and a closed shape, not core to the Line feature being
usable at all) warranted in one pass. Close Path lives on the Line row's own context menu (grayed out
when `close_line_candidate` refuses); Open Path lives on the shape row's context menu, grayed out
unless `_last_sel_edges` (the panel's own last-known real Edge-mode selection, already threaded
through `refresh()`) holds exactly one edge that's a legal candidate for THIS shape. A canvas-menu
path remains a natural follow-up — see `TODO.md`.

## Known gaps

- No dash pattern — no `Geometry2D` call dashes a polyline; a real chopping pass before the offset
  call on both draw and bake paths, not attempted here.
- `SvgToGrid._emit_ribbon` still produces the OLD ribbon-shape face for an unfilled/open SVG
  subpath — converting it to a real Line instead (rather than a baked-width ribbon) is a natural
  follow-up now that a real Line exists, not done in this pass.
- No side tags/badges, no `use_parent_name`, no child rows, no Shape
  Component/Instance concept, no drag-to-reorder in the Layers panel — all deliberately out of v1
  scope (see this doc's "Layers panel rows" section); each is additive later, following whichever
  existing face-side precedent fits.
- `LayerEditOps.duplicate_layer` and `ClipboardOps.copy_layer`/`paste_layer` don't carry a layer's own
  Lines along yet — only `ClipboardOps.copy_selection`/`paste_selection` (a direct Ctrl+C/Ctrl+V on
  a selected Line) does. Duplicating a whole layer containing Lines currently drops them.
- No canvas right-click arrange-menu entry for Open Path (see "Close Path / Open Path" above) — the
  Layers panel's own context menus are the only entry point today.
- No gradient or textured outline paint on a Line (flat colour only), matching Outline's own identical
  gap for a face.

## Standing decision (moved from CLAUDE.md, 2026-09-26)

The full text CLAUDE.md carried before it was condensed; CLAUDE.md now keeps a one-to-three-line
invariant pointing here.

**A Line is a first-class open path in its own store, not a flag on `FaceData`.** `doc.lines`
(`LineStore`/`LineData`) is a FIFTH topology store, sibling to vertices/edges/faces/layers — a Line
shares no fill/area/interior semantics with a face, so an `open` flag would have meant a
guard at every closed-loop assumption already in the codebase (`boundary_edge_ids`'s wrap pair, every
`*_candidate_faces` predicate, `Picker.topmost_face`, the export fill entry…) instead of purely
additive plumbing. `chain` is vertex ids exactly like `FaceData.loop`, riding on the SAME shared
vertex/edge stores, which is what buys most of the feature for free: Vertex mode drags its points,
Curve mode bends its chain edges with zero special-casing, and `ExportBounds`' grid branch (which
hulls vertices via edges, not faces) already counted it. Its own live-resolved outline
(`outline_width`/`outline_color`/`outline_join`/`outline_cap`, always `CENTER` — an open path has no
interior, so INSIDE/OUTSIDE are undefined) is **`FaceOutline.resolve_open`**, the open-chain sibling
of Outline's own `resolve` living in the SAME file — the identical "canvas and bake can never
disagree" guarantee extended to a second geometry shape rather than duplicated. `outline_join` reuses
`FaceData.OutlineJoin` rather than a second enum — the exact hazard `SvgNode.geometry_join()`'s own
doc comment warns against. Replaces the old Add-Line tool's ribbon-shape face
(`TopologyOps.add_line_shape`/`ribbon_loop_points`, removed outright once the new tool shipped),
which baked its width into `2N` offset vertices at creation time — the retired Border's exact pre-Outline
weakness profile, one feature over. A Line draws (`CanvasView`) and bakes
(`AtlasBoundarySampler`) ABOVE every face of its own layer and BELOW every layer above it -- both walk
the layers once, each layer's Lines right after its faces (the bake appended every Line after every
layer until 2026-09-26, painting a bottom layer's Line over the top layer).
`ShapeVisibility.edge_visible` gained a Line case for the same reason the 2026-09-13 fix above exists: a
face-less edge's "answer from your own layer/hidden flag" fallback had nothing to defer to for a Line's own chain edges until `ShapeVisibility.line_owning_edge` gave it one. Full
detail, including the Outline panel's shared CAP/ALIGN-disable wiring and Close Path/Open Path
conversion, in `.claude/docs/LINES.md`.
