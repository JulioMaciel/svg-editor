# Canvas performance and draw-path rules

How `CanvasView` stays fast on large converted assets: visibility predicates, the linear draw path and
its store indexes, bulk selection, the face polygon cache / fill chain, and the retained draw layers.
Moved verbatim from CLAUDE.md's Standing decisions (2026-09-26); CLAUDE.md keeps short invariants
pointing here. Benches: `tools/bench_drag.gd`, `tools/bench_draw.gd`, `tools/bench_ui.ps1`.

## "Is it on screen?" — visibility predicates

**"Is it on screen?" is three shared predicates, and an edge answers with its faces.**
`ShapeVisibility.face_visible`/`edge_visible`/`vertex_visible` are the ONLY way any pick, hover or
selection path asks whether geometry is visible — `Picker` (which layers just its own LOCK checks on
top), `CanvasEditScope.vertex_on_visible_layer`, and EditTool's `_visible_only` + every `_box_*` all
delegate, so what a click can reach and what a box-select can reach cannot drift apart. The subtle
one is **`edge_visible`: an edge that bounds faces has no presence of its own** (an edge draws no
outline — Lines/Outlines were removed, see the entry below), so it is visible only while at least one
face it bounds is; an edge bounding no face answers from its own layer/`hidden` flag. Without that,
a shape whose FACE sat on a hidden layer while its boundary edges were left behind on a visible one
stayed fully hoverable, clickable and box-selectable while drawing nothing — and since
`LayersPanel._shape_selected` treats ONE selected loop vertex as "this shape is selected", its panel
row lit up too (the real bug, 2026-09-13, hit on a `SvgToGrid`-converted asset). That split state is
also now prevented at the source: `move_selection_to_layer` carries a selected face's own boundary
edges along even though Face mode never selects them, matching `move_shape_to_layer`. The two
supporting lookups: **`faces_along_edge` is the O(result) form of `face_owning_edge`** (which scans
the whole face store and re-derives every loop — never call it from a hover/draw path), and
`vertex_visible` checks owning FACES before owning edges, since that half is cheap and usually
decisive. `Picker.nearest_edge`/`nearest_vertex` run their visibility test only on a candidate that
already beat the current best distance, so the cost is a handful of calls per hover rather than one
per edge — measured flat on `bench_draw` (worst asset 5.48ms → 5.41ms, i.e. noise).

## The per-frame draw path must stay linear

**The per-frame draw path must stay linear — no per-item linear scans.** `CanvasView._draw*` runs on
every mouse-motion event of every drag (`ToolContext.emit_live_change`), so a query that scans the
whole store, asked once per face or per vertex, silently makes a redraw quadratic. Two such queries
cost ~21.6ms/frame on a 251-vertex/251-edge asset — single-digit FPS while dragging a curve handle —
and are now fixed; the same trap is easy to re-introduce. (1) **`EdgeStore.find_between` is O(1)**,
backed by an endpoint-pair index (`_by_pair`, canonical `{min,max}` → ids in insertion order; a pair
maps to an ARRAY because coincident duplicate edges are an expected state, see `.claude/docs/CURVES
.md`'s Match Vertices). It used to scan every edge, and both `TopologyQueries.boundary_edge_ids` and
`ViewCurveSampler.ring_points` call it once per face loop side per frame. **Never write
`EdgeData.a`/`.b` directly — use `EdgeStore.set_endpoints`**, or the index is stranded (only
`VertexEdgeOps.merge_vertices` ever needed to). (2) **Whole-document sweeps get a batched form**:
`ShapeComponentOps.instance_locked_vertices` replaces asking the three per-vertex
`owning_instance_vertex`/`is_instance_border_vertex` predicates once per vertex in
`_draw_vertices` — `is_instance_border_vertex` alone walks `faces.using_vertex`, itself O(faces ×
loop). Per-vertex predicates stay for single-vertex callers (EditTool's click/hover rejection); only
sweeps use the batch. `tools/bench_drag.gd` measures the whole per-motion-event model cost against
the real store — run it before and after anything touching the draw or resync path. (3)
**`using_vertex` is O(result) in BOTH stores**, backed by a `_by_vertex` index (`EdgeStore`'s
rides the existing `_index_add`/`_index_remove` hooks, so `set_endpoints` already maintains it;
`FaceStore`'s is new and carries the matching rule — **never write `FaceData.loop` directly, use
`FaceStore.set_loop`**, the exact counterpart of `set_endpoints`). Both used to scan the whole store,
and `CanvasView._draw_vertices` asks them once PER VERTEX via `scope.vertex_on_visible_layer` — on the
1447-face/15.6k-vertex asset a converted SVG produces (see "An asset has a kind"), that ONE sweep
measured **~92 seconds per redraw**, now ~25ms. `touches_vertex` is the allocation-free
"is it used at all" form, for gates that only ever asked that. `TopologyOps.borders_by_parent` (since removed with the per-shape Border) was
the same treatment for the Layers panel: `find_border` is a full face scan and `_add_shape_rows`
called it once per shape row (~1.6 s per refresh at 1447 shapes, now ~1.9ms) — the per-face form
stays for single-face callers. (4) **The draw path culls
against the viewport** (`CanvasView._cull_rect`, `_loop_intersects`, `_edge_intersects`, plus the
plain visible-rect test opening `_draw_vertices`): a face is rejected on its loop's corner positions
alone, before `CanvasPolyCache.face_signature` walks its edges (~20x pricier) and before anything is tessellated or
submitted. The cull rect is the visible rect grown by a FULL viewport on every side, which is what
makes it safe on a curved face — a bow is anchored to its chord's endpoints, so only a control offset
wider than the whole screen could pull geometry in from outside it. (5) **Every grid overlay needs a
density floor**: `CanvasBackdropPainter.paint_decimal_grid` drew the 0.1-cell sub-grid at any zoom, ~18k full-height dashed
lines per redraw on a 1293×734-cell asset at fit zoom (~150ms of every Edit-mode frame, 2026-09-23);
it now draws only while its lines are `DECIMAL_GRID_MIN_PX` apart (`decimal_grid_drawn`).
 (6) **`connected_component` is O(component)**: it used to re-scan every edge and
face loop until a pass changed nothing (~3 ms on a 139-shape asset), and runs once per shape in
align-candidate gathering, `_box_shapes`, `selection_target` and the panel's edit focus, so a
Shift+click cost ~80 ms and a box select of everything 200-360 ms. It is now a BFS over
`using_vertex`; EditTool also defers `MoveAlign.gather` from the press to the first real
drag step (`MoveAlign.pending`) and walks only its scope (focus set or active layer), never every vertex.

## Bulk selection changes emit `changed` once

**Bulk selection changes emit `changed` ONCE; the Layers panel refresh is coalesced to frame end.**
Every `SelectionModel` mutation emits `changed`, and `editor_shell._on_selection_changed` answers
each one with a dozen enablement refreshes plus a Layers panel rebuild. So a per-id `add()` loop is
O(ids × cascade): selecting a whole 298-shape converted asset (~7k ids) took seconds, and a
125-shape Simplify Apply selecting its result that way queued enough deferred UI work to overflow
Godot's 32 MB message queue and CRASH the app (2026-09-22). Rules: **never loop `_selection.add()`
over a set** — use `select_sets`/`select_many` (replace) or `add_sets` (union), one emission each;
every bulk path (`ToolContext.select_result`, `_apply_ui_state`, `LayerRowsController.on_select_all`,
`ShapeRowsController.on_select_kind`, EditTool's `_select_target` and every `_box_*`) already does.
`_queue_layers_refresh` defers its flush with `call_deferred` — it used to call the flush INLINE,
which ran `LayersService.refresh()` synchronously whenever the mouse was up and coalesced nothing, despite
its doc saying otherwise. A caller that needs the panel in step the SAME tick (the grid Filter's
`update_selection()` fallback) refreshes it explicitly. Every selection change also pushes the new
selection into the panel (`LayersPanel.note_selection`, no rebuild) and records `refresh_gen()`: a
row click's own deferred refresh then draws the new state, and `_flush_layers_refresh` skips its
rebuild when the panel already refreshed since the latest change (a Ctrl+click rebuilt every row
twice). A refresh() pass memoizes `layer_shapes` per layer (`_refresh_layer_shapes`).

## Face polygon cache and the fill chain

**Face polygons are tessellated and triangulated once, then cached (`CanvasPolyCache.faces`).**
The model-side fixes above left the DRAW side as the real curve-handle-drag bottleneck: ~18ms/frame
on the same 251-vertex asset zoomed in, now ~0.9ms. Two independent causes, both fixed. (1)
**`draw_colored_polygon` re-triangulates on the CPU on EVERY call** — `RenderingServer
.canvas_item_add_polygon` runs `Geometry2D.triangulate_polygon` (ear clipping, quadratic in the point
count) internally, so a curve-sampled face paid for its own triangulation once per redraw, i.e. once
per motion event. Every face fill now goes through **`CanvasDraw.face_polygon`**, which submits
`canvas_item_add_triangle_array` with indices cached next to the face's own points (the same idiom
`CanvasFacePainter.linear_gradient_fill` already used) — **never call `draw_colored_polygon` on a face polygon
again**; it stays only for previews and tiling ghosts, which are small and rebuilt from scratch
anyway. (2) **Curve sample counts are flatness-driven, not chord-length-driven** (`ViewCurveSampler.steps`):
the error of an n-segment approximation of a bezier is bounded by `max|B''| / (8n²)` with `max|B''|`
constant per curve, so a barely-bowed edge needs a handful of segments however long or zoomed-in it
is — the old `screen_len / 6` rule spent the full 64 on it. The cache is keyed by `CanvasPolyCache.face_signature`,
an exact (unhashed) `PackedFloat32Array` of everything the tessellation reads (the quantized zoom +
`FaceSignature.write`, the one path fingerprint the Line cache (`write_line`) and the Layers grid's
thumbnail cache share -- a new path-sampling input goes there, once), so a curve-handle drag
rebuilds only the ONE face whose bow moved; pan never invalidates it, and zoom only when it crosses
a power-of-two (`_quantized_unit`, sticky on the way out -- see "The canvas draws in retained
layers"). `tools/bench_draw.gd` times the per-face cache (still / bend / zoom) against the real
store -- the draw-side companion to `bench_drag.gd`; `tools/bench_ui.ps1` times whole-app frames on
a mounted EditorShell (zoom, pan, hover, Shift+click, panel Ctrl+click, box select). Run them. **A dense curve sample that fails direct triangulation falls back to
`SvgFlatten.planarize`, never silently drawing nothing.** `Geometry2D.triangulate_polygon` (plain
ear clipping) can genuinely fail on a heavily-refit boundary that's self-intersecting at SAMPLE
resolution even though the authored curve isn't — Subtract Z's chained-boolean output
(`.claude/docs/SUBTRACT.md`) is exactly this shape, and real bug (2026-09-19): one region alone
(~60k cells², a hood's main body) came back with an EMPTY triangulation, and `CanvasDraw.indexed_polygon`'s
`idx.is_empty()` guard silently skipped the whole fill while the boundary/outline (a separate draw
call, no triangulation involved) kept tracing fine — a shape that looks like it "lost its color"
while its selection outline still shows exactly where it is. `SvgFlatten.planarize(ring)` —
`Geometry2D.merge_polygons(ring, ring)`, self-unioning a ring resolves a self-crossing contour into
1+ simple pieces under Clipper's EVEN-ODD rule (Godot's binding, measured 2026-09-26: a loop wound
twice comes back as a hole -- the parity the atlas bake's containment test applies too) — was already written, tested,
and wired into the SVG kind's OWN node rendering for this exact failure mode (`CanvasPolyCache._build_svg_entry`,
predating this fix), but the grid kind's `CanvasView._face_points` never got the same fallback until
now: on a direct-triangulation miss it re-triangulates each planarized piece and concatenates into
one flat point+index array (each piece's indices offset to match), so `world`/`screen` — and
therefore the fill, its UVs, and the hover/selection outline, everything downstream reads the SAME
return value — all move together automatically; no separate fill-only cache needed. A piece that
still can't triangulate is dropped rather than aborting the whole face. `planarize` itself also
had to change: Clipper's self-union is not STRICTLY simple (an overshoot loop comes back pinched at a
repeated vertex inside one ring, which ear clipping rejects just like the original), so its rings now
go through `RegionBool.classify` + `keyhole` and every piece is fillable on its own. **The fallback
is the defense, not the fix** — the tell for this bug class is a fill that comes and goes with ZOOM
(the curve sample count decides whether a crossing survives sampling), and the real fix is never to
mint a self-crossing loop: Subtract now guarantees that (`RingRefit.is_simple_ring`, finer snap grid,
`RingRefit.untangle`; `.claude/docs/SUBTRACT.md` "Every minted loop must be SIMPLE"). Pinned by
`canvas_view_test.gd`'s own self-crossing grid-face regression test, the direct sibling of the
pre-existing SVG-side one. **The fallback's `pts` is several pieces' points CONCATENATED — right
for the fill (indices are offset per piece), wrong for anything that traces it as a polyline**:
the selection/hover outline drew a long bogus line from each piece's end to the next piece's start
(real bug 2026-09-20, `hair/path_007`; it moved with zoom because sample counts reshuffle Clipper's
piece order). The cache entry therefore also carries `rings` — each region's outer and its holes,
UNbridged (`SvgFlatten.planarize_regions`) — and every outline goes through `_draw_face_outline`/
`_face_outline_rings`, never `draw_polyline(pts)`. A keyhole channel would be a seam too, which is
why the rings are not the keyholed pieces. **The whole fill chain is ONE pure class, `FillTriangulator`**
(`features/fill_triangulator.gd`): `ring` for `_face_points`, `carved_pieces` for the SVG kind -- and
Fit Canvas's ghost calls the same functions, so a preview can never fill less than the canvas will (its
old private chain dropped maga5.5_grid's whole 77-hole outline, 2026-09-24). (Its grid-hole half,
`with_holes` and its bridge/carve recoveries, went with grid Holes at FORMAT_VERSION 55; `cut_regions`
survives for the SVG kind's carve.) **Ear clipping is not a simplicity test**: it triangulates a
slightly self-crossing ring alone and only fails once that ring is bridged. Generation side: a refit
ring must be simple *as minted* at a fine sample (`LayerOutline._refit`).
**An SVG node's hole is bridged by CONSTRUCTION, not by searching for a channel that happens to be clear.**
`SvgFlatten.bridged_polygon` splices each hole in at a mutually visible vertex pair built by Eberly's
rule (`_bridge_ray_vertex`: a +x ray from the hole's own rightmost vertex, holes ordered
rightmost-first so one still to come cannot be crossed, then the reflex vertex blocking the triangle
it lands in). The old closest-clear-pair SEARCH broke down past ~19 holes — a later bridge ran
through the wrong copy of a vertex an earlier one had duplicated, so ear clipping returned empty and
the planarize fallback then resolved that tangle into whatever the sample count happened to make of
it: maga5's imported 78-hole black outline drew 231% of its own area at most zooms and 25%/66% at the
extremes, flickering between the three as `_quantized_unit` moved (2026-09-22). Now exact at every
zoom, and 12.0s → 0.39s; `_bridge_pair`'s search survives only for a ray with no edge to its right.
**`planarize` stays the first recovery even for a ring with holes** — a VALID bridge's two channel
edges cancel, so the holes come back the same size — with
`FillTriangulator.carved_pieces` (Clipper-subtract the holes) behind it for the case planarize
resolves nothing ear clipping will take. Never ahead
of it: carving is approximate (~9% of the holes' area on the 75-hole node it exists for) and seconds
slower.

## Retained canvas layers

**The canvas draws in retained layers; the art is recorded in WORLD space and moved on pan/zoom.**
`CanvasView` is five `_Layer` children in paint order: backdrop (grid, reference image), ART (every
fill -- faces, outlines, Lines, SVG nodes, tiling and in-place/whole-asset ghosts), outline
(hover/selection outlines, edge highlights), handles (vertex handles minus hover styling), overlay
(hovered handle, curve/gradient handles, previews, guides). Every drawing call goes through `_ci`,
the layer the current pass targets -- never a bare `draw_*` again. The art layer's node transform
IS the view (position = pan, scale = px/cell), so a wheel notch or a pan moves it and re-records
nothing (maga_cc 28 ms -> 0.06 ms per notch). Three redraw paths, keep them straight: `queue_redraw()`
on the canvas still means "anything may have changed" and re-records ALL layers (every existing
caller is safe by construction); `_queue_view_redraw` (pan/zoom) re-records the art only on a new
sample unit or when the view leaves `_art_cull` (recorded 2 viewports wide on every side);
`_queue_overlay_redraw` (selection, focus, view options) and `_queue_hover_redraw` (hover, cursor, tool
previews, guides -- the handles layer is skipped) never touch the art. A setter whose state the art
reads MUST use the full `queue_redraw()`. Consequences: (1) selection outlines and the hover tint now
draw over every shape, not at the face's own z-slot; (2) the art pass never reads hover or selection;
(3) everything the overlays reuse is cached against `_art_serial` (bumped by every full redraw and,
synchronously, by `doc.changed`): `CanvasPolyCache.face_entry_trusted`, the selection highlight paths
(`CanvasHighlights.ensure_selection`, edges chained along each face loop, keyed by serial + `_sel_rev`),
per-edge samples, and per-vertex handle gates (`scope.vertex_gate`, also keyed by `scope.rev`); (4) the
curve sample unit is sticky on the way out (`SAMPLE_UNIT_SLACK`) and the INNER_EDGE / textured
gradient bakes get a zoom-free polygon (`CanvasPolyCache.bake_polygon`, fixed `BAKE_SAMPLE_UNIT`) -- their cache
keys used to be round-tripped through screen space, so every notch re-baked them (human: 54 ms/notch).
UV helpers and `CanvasFacePainter.linear_gradient_fill` take WORLD points. The `view_*` test seams still return
screen space by projecting the world caches on demand.

**Edge wireframe** (Edge/Curve mode AND the View Options "Edges" pref, `edge_wire_visible`): an edge
has no outline of its own, so the art pass records every drawn face's outline rings (they trace its
edges' samples) and every visible Line's chain as hairlines (`draw_polyline` width `-1`: 1 px at any
layer scale) over all layers. It reuses the face cache and the art cull -- no per-edge walk,
no `faces_along_edge`. Both halves' setters use full `queue_redraw()`. `edges_visible` (the pref
alone) still gates the hover/selection edge highlights in every mode.

**The wireframe follows the Layers-panel edit focus** (user rule, 2026-10-02): with a focus it records only the
faces and Lines whose every vertex is in `scope.focus` (`_wire_in_focus` -- one lookup per loop vertex of
a face that already passed the cull, nothing at all without a focus), so the art READS the focus and its setters
follow the retained-layer rule: `set_edit_focus` / `clear_edit_focus` / `add_edit_focus_vertex` do a full
`queue_redraw()` while `edge_wire_visible()` and only repaint the overlay layers otherwise (Vertex mode pays no
re-record per row click); `set_edit_focus` with an unchanged id set does neither. The SELECTION is deliberately not
an input -- a selection change must never re-record the art -- so a face selected outside the focus (a Layers-panel
"Select ..." action elsewhere) is outlined by the overlay, just without its hairline.

## Pan, zoom and cursors (2026-10-18)

`CanvasInput`: Space + left drag pans like a middle drag (never reaches a tool or a pick; `space_down` is a Callable so tests inject it), `InputEventPanGesture` pans and `InputEventMagnifyGesture` zooms about the pointer. `CanvasView._refresh_cursor` picks the shape: pick mode crosshair, an active pan the drag hand, else the tool cursor (`set_tool_cursor`; the shell sets a crosshair for the Add shapes, Line and SVG Pen). The status line shows the pointer at the 0.1 snap (`cursor_point_moved`) and `SelectionReadout.text` ("3 shapes . 2 vtx . 4.2x3.0").
