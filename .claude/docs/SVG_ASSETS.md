# SVG assets — a second asset kind, SVG-shaped end to end

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture
map and Standing decisions sections).

## What it is

Every asset used to be one model: integer-grid `points → edges → faces`. That is excellent for
hand-authoring game art on a grid, and it cannot hold artwork that comes from outside — pasted from
Figma, Illustrator, Inkscape or a browser — because SVG has strokes, per-element transforms, nested
groups, holes and arbitrary float coordinates that the topology model has no representation for.

So an asset now has a **kind**. `""` (the default, and every pre-existing asset) is the grid model.
`"svg"` is a model that is SVG-shaped while editing: self-contained bezier subpaths, each node
carrying its own transform, fill **and** stroke, nested arbitrarily deep.

**Export is the same pipeline.** An SVG asset bakes into the same SDF/colour atlas, lands in the
same manifest, and generates the same `StaticAssets`/`DynamicAssets`/`TerrainAssets` rows, sitting
next to grid assets on the same atlas pages. Nothing downstream knows a second kind exists.

## The two seams

This is the load-bearing fact of the whole feature. `AtlasExportCoordinator.run_export` asks the
model for geometry in exactly **two** places:

```
main/atlas_export_coordinator.gd:179   doc := store.materialize(key)
                                :198   bounds := ExportBounds.compute(doc)          ← branch #1
                                :208   built  := StrokeBoundarySampler.build(...)   ← branch #2
                                :214+  model-agnostic from here down
```

`StrokeBoundarySampler.build` delegates to `SvgFlatten.build` for an SVG document and returns the
identical index-parallel dictionary; `ExportBounds.compute` takes its region from the same flattened
geometry. `PolygonSdf`, `TerrainWrap`, `AtlasPacker`, `AtlasWriter`, `AtlasManifest` and
`AssetClassWriter` are untouched.

Metadata that is about the ASSET rather than the model — `name`, `render_category`, `tile_period`,
`creature_facing`, `terrain_family`, `color_variant_count`, `px_per_cell`, `reference` — stays on
`AssetDocument` and applies to both kinds. That is why terrain, creature colour variants and codegen
all work on an SVG asset for free.

The second seam is input: **`CanvasView.cursor_world()` already existed**. Every float-space tool in
this codebase (EditTool's curve handles, LineTool, GradientHandleTool, ReferenceTool) ignores the
`cell: Vector2i` the canvas hands it and reads that instead. The SVG tools do the same, so no new
canvas signal was needed — only the marquee grew a float variant (`set_select_box_world`).

## Why a field on AssetDocument, not a second document class

`AssetDocument` appears as an explicit type annotation in **155 places across 30 production files**.
A separate `SvgDocument` would mean widening every one of them to a shared base — a large mechanical
refactor touching the whole codebase, for no gain.

Instead `AssetDocument` gained `kind: String` and `svg: SvgTree` (null unless `kind == "svg"`), plus
`is_svg()`/`make_svg()`. An SVG document leaves the four topology stores **empty**, so every
existing consumer that walks `doc.faces` iterates zero times and degrades to "draws nothing" rather
than breaking. `AssetStore`, `materialize`, `serialize`, `content_hash`, `Autosaver`, `History` and
`snapshot()`/`restore()` all work untouched.

`is_svg()` is guarded on `svg != null` as well as the tag, so a malformed entry degrades to a
harmless empty grid doc instead of null-dereferencing everywhere downstream.

## Persistence — FORMAT_VERSION 52

The stored form is **JSON, not literal SVG text**. That was a deliberate trade: `AssetDocument
.snapshot()` IS `to_json()`, so "stored as SVG" would have put a full SVG parse *in the undo path*,
where any lossiness compounds silently across a session. The model is SVG (paths, subpaths, fill,
stroke, transforms, groups, gradients) and SVG text is one keystroke away in either direction.

`kind`/`svg` are written **only for an SVG document**, so a grid asset's stored dict — and therefore
its `AssetStore.content_hash` and its Atlas Export cache entry — stays byte-identical to before the
bump. Old files have neither key and read back as grid docs.

## Model

| Class | File | What it is |
|---|---|---|
| `SvgSubpath` | `documents/svg_subpath.gd` | N anchors, each with an incoming and outgoing handle, plus `closed`. |
| `SvgNode` | `documents/svg_node.gd` | One element: a `GROUP` or a `PATH`. Transform, paint, subpaths, children. |
| `SvgTree` | `documents/svg_tree.gd` | The node store. Ordering IS paint order. |

**One curve kind.** Everything reduces to cubic on import — Q/T are degree-elevated, A is split into
≤90° cubic arcs — so the editor has one handle model to drag, unlike a grid edge which keeps QUAD
and CUBIC distinct (there, the handle count is user-facing because an edge is shared between two
faces).

**Handles are stored relative to their own anchor**, the same convention `EdgeData.cp1`/`cp2` uses:
a translate costs nothing, and a straight segment serializes as the *absence* of the handle keys.

**Ordering is a single rule**: depth-first over roots, then each node's children, later = on top —
exactly SVG document order. That replaces the grid model's `LayerStore.order()` + `FaceStore`
z-order pair. `SvgTree.draw_list()` emits it, and *both* the canvas and the bake consume it, so
"what is on top" has one answer.

**Nesting is unlimited**, unlike `LayerStore`'s one level of sub-layers: SVG groups nest arbitrarily
and refusing that would mean restructuring imported artwork just to store it.

**`FaceGradient` is reused verbatim** rather than defining a parallel gradient type. It already has
LINEAR/RADIAL, stops, `p0`/`p1`, `to_gradient()` and `axis_t()`, so import, export, canvas draw and
the bake's per-pixel `paint` closure all come free. `INNER_BORDER` has no SVG counterpart and is
never produced by import.

### `from_json` repairs the child graph

`SvgTree._rebuild_links` re-derives every `parent_id` by walking **down from the roots** with a
visited set, then re-roots whatever the walk never reached. Deliberately a traversal rather than one
pass over `_nodes`: that makes the result acyclic *by construction*, and `world_transform` walks
parent links upward with no depth guard — a cycle surviving a corrupt or hand-edited file would hang
the app rather than draw something wrong.

## Import

`documents/svg_path_parser.gd` — the full `d` grammar: `M/L/H/V/C/S/Q/T/A/Z` in both cases, implicit
command repetition, the implicit-lineto rule after `M`, `S`/`T` reflection, endpoint→centre arc
conversion. Number scanning follows the SVG grammar rather than `to_float`, so the packed forms real
exporters emit parse correctly (`M0 0L1-2.5.5.5`, `1e-3`, arc flags packed against the next number
as in `a1 1 0 011 1`). Deliberately tolerant: a malformed or truncated `d` returns everything parsed
up to the bad token.

The scanners write into `_num`/`_pt` and return a bool rather than returning a nullable, so no local
has to be typed `Variant` (see CLAUDE.md "GDScript Typing").

`documents/svg_import.gd` — an `XMLParser` walk producing an `SvgTree`. Two passes: gradients are
collected first, because a `defs` block at the bottom of the file is common and must still resolve.
Covers all six basic shapes plus `path`, `transform` composed down the tree, presentation attributes
**and** `style=""` with correct inheritance (`opacity` deliberately excluded — per SVG it applies to
the element it is written on, and `draw_list` composes it down instead), every colour form
including `currentColor` and `rgb()`, and linear/radial gradients with `objectBoundingBox` units,
`gradientTransform` and `href` stop inheritance.

The root `<svg>` becomes a group whose transform carries the whole viewport mapping — viewBox offset
and scale, then user-units-to-cells via `px_per_cell` — so everything below it is plain SVG user
space and nothing downstream needs to know an import happened.

**Nothing is silently dropped.** Unknown attributes go to `raw_attrs` verbatim and are re-emitted;
content the analytic flattener cannot express (`text`, `image`, `use`, `mask`, `filter`, `pattern`
fills) is flagged `needs_raster`, and every degrade is reported in the returned `warnings`.

### Clip paths are resolved analytically, not rasterized

This is worth more than it sounds. **Figma wraps every export in a root `<g clip-path="…">`** clipped
to the artboard rect. Treating a clip as "needs raster" would therefore flag the *whole document* on
the single most common input and throw away the crisp SDF for all of it.

So `<clipPath>` defs are collected in the same pre-pass as gradients (a `defs` block after the
content that references it is normal) and resolved into `SvgNode.clip_subpaths` — real geometry in
the node's own space, which is where SVG resolves a clip: the user space of the element referencing
it, which that element's own transform establishes. `SvgTree.draw_list` intersects clips down the
tree and hands each entry a world-space `clip` plus a `clipped` flag — an empty list means
"unbounded" before any clip and "nothing survives" after one. `SvgFlatten._apply_clip` then
intersects each emitted polygon with it via Clipper.

**A clip that contains the art is a no-op**, so the Figma case costs nothing: `intersect_polygons`
hands back the original polygon unchanged.

The shape's own holes ride along unchanged, which is exact rather than approximate: `(A ∩ C) \ H` is
the same set as `(A \ H) ∩ C`, so a hole outside the surviving region simply never gets consulted.

**The clip region itself is classified the same way a fill is** (`classify_rings`, nonzero). Several
sibling shapes in one `<clipPath>` union, which is what SVG says; but a single path with
opposite-wound subpaths is a genuine annulus under the default clip-rule, and unioning those would
fill the ring's middle instead of clipping it away. `_clip_one` therefore intersects with each clip
outer and then subtracts that outer's own holes, routing the result through
`split_outers_and_holes` — Clipper marks a cut hole by winding it clockwise, and discarding
clockwise pieces would silently bake the ring solid.

The **canvas and the picker apply the same clips as the bake**. They have to: `_draw_svg_tree`'s
whole claim is that preview and export cannot disagree, and a clipped node that drew in full while
baking cut (or drew at all while baking to nothing) breaks exactly that. The accumulated clip is
part of `_svg_poly_cache`'s signature, so moving an *ancestor's* clip invalidates its descendants.

`clip_polygons` runs per node per frame through `draw_list`, so it has a straight-subpath fast path
that skips allocating an intermediate `SvgSubpath` — a clip is almost always a rectangle. Measured
at 200 clipped nodes: 1.34 → 0.75 ms/frame, against 0.41 for the same tree with no clips. Watch this
if clip handling grows: it is per-frame work sitting *outside* the polygon cache.

`clipPathUnits="objectBoundingBox"` is skipped with a warning — its units are fractions of the
referencing element's bbox, which the pre-pass does not know, and applying it in the wrong space
would silently mangle the art.

## Export — `features/svg_flatten.gd`

Produces the seam dictionary: `polygons`, `holes`, `colors`, `paint`, `pattern_recipe_ids`,
`tint_target`, plus `raster_ids`. `node_geometry` is the per-node entry point, and the canvas calls
that same function — which is what stops the preview and the exported asset ever disagreeing about a
curve, a stroke outline or a hole.

### Strokes become geometry

`Geometry2D.offset_polyline` (Godot ships Clipper) turns a stroke into real outline polygons, so
miter/round/bevel joins, caps and self-intersection are all handled properly at any float width. A
closed subpath uses `END_JOINED`, which returns the outer ring plus the inner one — a hole in the
resulting band. Stroke width scales by the average of the transform's two axis scales; a non-uniform
or skewed transform makes an SVG stroke a genuinely elliptical pen, which Clipper cannot reproduce,
and this is the standard approximation.

### Holes

`classify_rings` decides which subpaths are holes by nesting depth: under `evenodd`, an odd depth is
a hole; under `nonzero` it is a hole only when it *also* winds against its container, which is how
every authoring tool marks one. Containment is decided by testing a ring's first point against the
candidate — exact for the nested, non-crossing rings a fill is made of.

`PolygonSdf` gained an optional `holes` argument (`union_signed_distance`, `bake`, `bake_color`,
`nearest_polygon_index`). Subtraction is **per shape**, `max(d_outer, -d_hole)` — a hole belongs to
the shape that owns it, and punching it through every other shape that happens to pass underneath
would be wrong. `nearest_polygon_index` honours it too, or the colour pass and the distance pass
would disagree and fringe the hole rim. **Omitting the argument reproduces every prior caller
exactly**, so grid assets bake byte-identically.

A keyhole/bridge cut was considered instead (no SDF change needed) and rejected for the bake: the
zero-width slit reads as a real boundary in a distance field and shows as a seam. It IS used for
*drawing* (`SvgFlatten.bridged_polygon`), where the same slit is invisible and `Geometry2D` has no
holes API.

`TerrainWrap` carries and offsets holes onto its wrapped duplicates — a duplicate that lost its
holes would tile as a solid blob against a holed original.

## Canvas — `_draw_svg_tree`

The counterpart of `_draw_faces_and_edges`, branched in `_draw()`. `_svg_poly_cache` mirrors
`_face_poly_cache` exactly, including its two-level invalidation: an exact (unhashed) signature over
everything the tessellation reads — composed transform, every anchor and handle, the paint that gets
resolved into the cache, the quantized zoom — then a separate view key. Editing one node rebuilds
one entry; a wheel notch re-projects and rebuilds nothing. **Both standing decisions about the draw
path apply here unchanged**, including never routing a fill through `draw_colored_polygon`
(`_draw_face_polygon` and the SVG path share `_draw_indexed_polygon`).

**A self-crossing ring gets one self-union pass before `_draw_indexed_polygon` gives up on it.** A
hand-authored nonzero-fill subpath can legitimately cross itself (a figure-eight, a looped flourish),
and `Geometry2D.triangulate_polygon` (ear-clipping) requires a simple polygon — it silently returns an
empty index array on a self-intersecting one, which used to mean `_build_svg_entry` just drew nothing
for that ring. Worse, because the sampled crossing point's exact position tracks the curve sample
count (`_quantized_unit()`), whether triangulation happened to fail flipped with zoom — the "last
selected element goes transparent while zooming" bug. `SvgFlatten.planarize` (canvas-only, next to
`bridged_polygon`) self-unions the ring (`Geometry2D.merge_polygons(ring, ring)`) into 1+ simple
pieces under the same nonzero winding SVG's own fill rule already implies for a self-crossing contour
— deterministic regardless of sample count. `_build_svg_entry` calls it ONLY once the direct
triangulation has already failed, so an already-simple ring (the overwhelming majority) pays nothing
and stays byte-identical; the bake (`PolygonSdf`) never triangulates at all, so it was never affected.

**A bridged ring takes that same pass, and a VALID bridge survives it exactly**: the channel's two
edges run in opposite directions over identical points, so they cancel under the nonzero rule Clipper
applies and the holes come back the same size (`maga3_copy`'s 75-hole node: 1129.3 out of 1129.3
cells²). What does not survive it is a bridge that was never valid in the first place, which is the
real half of the 2026-09-22 `maga5` bug — see below. Behind planarize sits one last resort,
**`FillTriangulator.carved_pieces`** (`cut_regions` + `RegionBool.difference`, each surviving
region keyholed and kept only if it triangulates), for the case planarize resolves nothing ear
clipping will take — the same 75-hole node at the two denser sample counts, where the fill would
otherwise vanish with zoom. It is deliberately LAST: it loses ~9% of that node's hole area (1229 where
1130 is right) and takes seconds. It returns PIECES rather than `FillTriangulator.regions`' one
concatenated array, because an SVG entry's `screen[i]` is also what the hover/selection outline traces
— concatenating regions there would draw the same bogus piece-to-piece line `_face_outline_rings`
exists for on the grid side.

**The bug itself was in `SvgFlatten.bridged_polygon`, and its fix serves both kinds**: each hole is
now spliced in at a **mutually visible** vertex pair *constructed* by Eberly's rule
(`_bridge_ray_vertex` — a +x ray from the hole's own rightmost vertex, holes ordered rightmost-first
so a hole still to come lies entirely left of the channel and cannot be crossed; then the reflex
vertex blocking triangle (`m`, `hit`, `p`), if any). The old rule *searched* for the closest vertex
pair that passed a clearance test, which failed outright past ~19 holes — a later bridge ran through
the wrong copy of a vertex an earlier one had duplicated, leaving a tangle that ear clipping refused
and that planarize then resolved into whatever the sample count made of it. `maga5`'s node 47
(`#020201`, the black outline — one outer ring plus **78** holes, a true fill of 581.4 cells²) drew
1345 (231%) at units 32–256, 147.9 (25%) at unit 16 and 381.8 (66%) at unit 512, flipping between the
three as `_quantized_unit()` crossed a power of two. The flatten side was never wrong: `node_geometry`
classified 1 outer + 78 holes with the same areas at every unit. It now triangulates DIRECTLY at every
unit, exactly, and the search — which also re-ranked every candidate against a ring that grows with
each splice — went from **12.0s to 0.39s** at unit 256. `_bridge_pair` survives only as the fallback
for a ray with no edge to its right (a "hole" not actually inside the outer, which Clipper output can
hand us) or a channel `_bridge_clear` still rejects. Godot's own `Geometry2D.triangulate_polygon` is
then the remaining cost on a node that size — 2.4s at unit 256, 4.6s at unit 512, ear clipping being
O(n²) on 25k–35k points. Not addressed; it is paid once per node per zoom quantum, not per frame.

Gradients reuse the exact two paths a grid face uses, so they look identical across both kinds.

`_draw_svg_anchors` is the anchor/handle overlay, drawn only while the node or pen tool is active.

## UI

- **`ui/svg_tree_panel.gd`** — the node dock, a sibling of `LayersPanel` sharing the right column
  (`_apply_document_kind` swaps the two `DockSection`s). Not a mode inside it: `LayersPanel` is
  ~1900 lines and 51 signals of topology semantics — shapes, borders, components and instances,
  three side-tag axes, the parent-name pattern — none of which means anything against a node tree.
  What the two genuinely share is row drawing, hover, the trash glyph and inline rename, and both
  get that from `PanelRow`. Rows read top-of-picture first.
  A group row's context menu carries **two** dissolve actions, and they are opposites rather than
  degrees of each other: **Ungroup** (`_on_svg_ungroup_requested`) removes the CLICKED group and
  leaves any group nested inside it untouched, while **Ungroup All**
  (`_on_svg_ungroup_all_requested`) KEEPS the clicked group and flattens everything below it —
  every descendant path becomes a direct child of it in paint order and every group inside is
  removed. Both compose a dissolved group's transform *and* opacity into what moves up (see the
  Simplify structure pass below for why that is exact, not an approximation); Ungroup All
  additionally refuses to dissolve an inner group that is clipped, `needs_raster`, or hidden —
  `SvgSimplify._can_collapse`'s three refusals — and moves such a group up whole instead, since
  dissolving one would visibly change the picture. A group with nothing nested inside it is a
  no-op that pushes no undo step.
- **`features/svg_selection.gd`** — a sibling of `SelectionModel`, not a fourth `Kind` inside it:
  that is read as "vertices / edges / faces" in hundreds of places, and a node is a different axis.
  Also carries the anchor selection, scoped to ONE node — two paths' anchors have no shared geometry
  that could move them together, which is precisely the difference between the two models.
- **Toolbar** — two sibling tool columns, exactly one shown (`ToolBar.set_kind`). Grouped rather
  than toggled per button so the hand-placed `HSeparator`s are never orphaned.
- **`ui/svg_actions_panel.gd`** — `Paste SVG` / `Copy SVG`, a `DockSection("SVG", ...)` pinned under
  the Assets column's own `+ New` footer, shown only on an SVG document (`_apply_document_kind`,
  same one-of-two-per-kind idiom as the Layers/SVG-Nodes DockSection pair). `expand_when_open` is
  `false` so it stays shrink-to-content while `FileSystemPanel` above it holds the expand-fill —
  opening the section grows the column upward from the bottom rather than eating a fixed slice of
  the asset list, which is the literal mechanism behind "bottom-to-top." Both buttons stay
  unconditionally enabled (no "wrong state" here, unlike `ReferencePanel`'s greyed-until-loaded
  ones) — moved off the ribbon 2026-09 because the ribbon is global chrome and `Copy SVG` on a grid
  document used to just log `"not the SVG kind"`. Deliberate consequence: on a grid document the
  only route to a clipboard paste is Ctrl+Shift+V — the button path is *New → SVG asset → Paste
  SVG*, grafting into the fresh empty tree (`_paste_svg`'s existing two-branch body needs no change
  for this).
- **`Open SVG` (file bar, next to `Import`)** — `EditorShell._open_svg`/`_on_open_svg_path`, a real
  `.svg`-file counterpart to `Paste SVG` that reads straight off disk (`FileAccess`, not the OS
  clipboard) through the same `SvgImport.parse` entry point. Lives on the ribbon rather than in
  `SvgActionsPanel` on purpose — it has to be reachable from a grid document too — and deliberately
  does NOT share `_paste_svg`'s graft-into-the-open-doc branch: opening a file always mints a
  brand-new asset (`_on_open_path`'s mint-key/serialize/adopt sequence), keyed off the filename
  (`_svg_key_base`, sanitized, `_unique_key` disambiguates a repeat open), so the document already
  open is never mutated and the action never needs an undo step. Remembers the last picked
  directory (`SettingsKeys.EDITOR_LAST_SVG_DIR`) separately from the `.svgart` dialogs' `_projects_dir()`.
- **New-kind chooser** — `New` (ribbon), the Assets column's `+ New` footer, and Ctrl+N
  (`ShortcutActions.FILE_NEW`) all route through `EditorShell._new()`, which now opens a 2-item
  `PopupMenu` (`_new_kind_menu`, `EditorShell.NewKind`) at the cursor instead of creating a document
  directly — `New Grid Asset` / `New SVG Asset`. `New SVG` retired as its own ribbon button once the
  chooser existed; `_new_svg_document()` itself is unchanged and still reachable (the chooser's SVG
  branch, and anything else that used to call it directly).

`DisplayServer.clipboard_get`/`clipboard_set` had no other caller in the repo, so nothing competes
for them. `SVG_PASTE` is its own shortcut action rather than a branch inside `REF_PASTE`, which
already arbitrates three in-process clipboards before it ever reaches the OS one.

## Tools

All three ignore the `cell: Vector2i` and read `cursor_world()`.

- **`SvgSelectTool`** — pick, marquee, move. A move writes into each node's own `transform`, not its
  anchors: it leaves the geometry (and the cached tessellation) untouched, and moving a group moves
  everything under it for free. The delta is converted into each node's PARENT space first, so a
  node inside a scaled or rotated group tracks the cursor; a node whose ancestor is also selected is
  skipped so it cannot move twice.
- **`SvgNodeTool`** — anchors and handles. Handles are drawn and picked for SELECTED anchors only,
  the way Inkscape and Figma do it: every handle at once is unreadable on a real path, and it makes
  "the visible handle wins over the anchor beneath it" an honest rule. A zero-length handle is not
  grabbable — it sits exactly on its anchor and would make the anchor unreachable.
- **`SvgPenTool`** — click for a corner, drag for a smooth anchor, click the first anchor to close.
  The whole chain is one undo step; the node is real and in the tree throughout, which is what makes
  it draw as you go with no separate preview path.

`ToolContext.end_change()`/`emit_live_change()` skip the resync trio entirely for an SVG document —
Shape Instances, Borders and Component Instances are all grid concepts with no counterpart here.

## What Borders and Lines become

The semantic change the whole exercise turns on:

| | Grid asset | SVG asset |
|---|---|---|
| **Border** | A derived second *face*, offset outward by `TopologyOps._inset_loop(pts, -border_width)`, re-derived every tool tick, one per shape, a 1-cell width only a whole-document scale changes, self-intersects on a concave corner sharper than the offset | Not what a filled+stroked node converts to any more — see "Curves survive" below. Still available for hand-authoring a grid asset directly |
| **Stroke** | `FaceData.stroke_width`/`_color`/`_align`/`_join`, a property resolved at draw/bake time by `FaceStroke.resolve` (`.claude/docs/STROKES.md`) — what `SvgToGrid` now converts a filled+stroked node's own stroke TO | `stroke` + `stroke_width` + `stroke_linejoin` with `paint_order` deciding fill/stroke paint order. No derived geometry, no resync pass, arbitrary float width, correct joins, no self-intersection failure mode — Clipper resolves it at bake, the identical `Geometry2D.offset_polyline`/`offset_polygon` machinery both models' stroke now shares |
| **unfilled/open subpath** | A closed ribbon *face*, baked-width geometry from `SvgToGrid._emit_ribbon` (its own bespoke curve-preserving construction, NOT `TopologyOps.add_line_shape`/`ribbon_loop_points` — those were the OLD Add-Line tool's own commit path and no longer exist; see below) | An open subpath with `fill_none` and a stroke |
| **At bake** | Already a face; bakes as a plain polygon (plus, when stroked, a second `FaceStroke.resolve`d entry) | `offset_polyline` converts the stroke to outline polygons |

Both reconverge at `StrokeBoundarySampler.build`'s output. The difference is entirely in authoring
and persistence.

## Converting an SVG asset to the grid model — `features/svg_to_grid.gd`

The Assets column's row context menu offers **Copy as Grid Asset** on an SVG row only
(`FileSystemPanel._MenuId.COPY_AS_GRID` → `copy_as_grid_requested` →
`EditorShell._on_fs_copy_as_grid`). It writes a grid-kind conversion to a NEW `"<key>_grid"` store
entry and leaves the SVG asset alone; the active document is not switched, matching
`_on_fs_duplicate`, and **no undo entry is pushed** — this edits a different `AssetDocument` than
the open one, so a snapshot on the open document's stack would make the next Ctrl+Z stamp a foreign
asset over what is on screen (the same rule `_apply_render_category`'s non-current branch states).

**Paste as Grid** (file bar button, Ctrl+Alt+V, `EditorShell._paste_svg_as_grid`) is the one-step
form: the clipboard SVG is stored as its own asset (the lossless source, for a later re-conversion)
but **never adopted**, and its conversion, written beside it as `"<key>_grid"`, is what opens. The
SVG canvas never has to draw a big import — on `maga5`'s 78-hole outline node that was 2.4–4.6 s of
bridging per zoom step. It always mints new assets, never grafts into an open SVG document.

**Update Grid Asset** (same SVG-row menu, 2026-09-26, `EditorShell._on_fs_update_grid`) re-converts
the SVG into its EXISTING `"<key>_grid"` copy (`AssetStore.first_sibling_key`,
`SvgGridPipeline.GRID_SUFFIX`) instead of piling up `_grid2`, `_grid3`... — enabled only once that
copy exists (`FileSystemPanel.has_grid_copy`). It REPLACES the copy, so every edit made to it is lost
and the write sits outside any undo history: `ReplaceGridDialog` asks first, and only its explicit
Replace acts (`_replace_grid_asset`). The copy's own game metadata — render category, facing, colour
variant count, terrain family — survives (`SvgGridPipeline.keep_game_metadata`); geometry-bound
metadata follows the new conversion. When the copy is the open document it is re-adopted, starting a
fresh history (the old one describes geometry that no longer exists).

### The pipeline — `features/svg_grid_pipeline.gd`

Both actions (and `tools/asset_gen.gd to-grid`) call **`SvgGridPipeline.run(src)`**, never
`SvgToGrid.convert` directly. It runs at fixed defaults, no dialog, and reports every count in the
`[svg2grid]` session-log line:

1. **SVG pre-pass**, on a clone: `SvgSimplify` with only the passes that cannot change the look —
   degenerate geometry (within one export pixel) and fully hidden shapes. Anchor reduction is off
   (see below). Structure is off too, because collapsing a single-child group throws away the name of
   the layer that group would become.
2. **`SvgToGrid.convert`**, described below.
3. **`OrphanScan.clear`**, as a safety net.

**The pipeline never changes what the art looks like — optimizing is the user's call, afterwards.**
The one exception is a hole of which nothing shows but sub-texel specks, which is filled (see
"Hidden and sub-texel holes are filled" below). A hole that shows a single opaque shape below is
filled too, and repainted in that shape's colour as its own shape: the same picture ("Holes over one
colour are repainted").
Until 2026-09-26 it also refit every subpath to the fewest cubics within half a bake texel
(`BezierFit`), dropped holes under 1 texel², dropped shapes under 0.25 texel² and ran
`ShapeSimplify` over every face at 0.35 texel. On `maga5.5` (49×86 cells, 16 px/cell, a texel ≈ 0.34
cells ≈ 5.4 export px) that moved every outline ~0.17 cells (up to 0.31), changed 190 cells² of
shape area summed over its 33 filled nodes and erased two small holes — visibly unlike the source,
with nothing the user could see, tune or undo. The texel yardstick was the flaw: it measures what the
256-texel SDF bake can show, not what the canvas, the export-resolution sprite or the user's eye does.
Now every anchor converts as authored; the only drift is the 0.1-grid snap (max 0.07 cells, 57 cells²
on the same asset, most of it along the 79-subpath line-art outline). Reducing is done on the grid
asset with its own previewed, undoable tools:

- **Simplify** (grid toolbar) — the vertex reduction, with a Strength slider in export pixels;
- the **Filter** panel's area range, then Delete — the speck drop;
- **Fit Canvas** — a smaller frame, simplifying at the target frame's texel as it goes.

(An over-anchored import is best reduced BEFORE converting, with the SVG kind's own Simplify dialog:
`ShapeSimplify` skips a face over `MAX_ANCHORS` = 20000.)

**Holes are split into hole-free pieces** (since FORMAT_VERSION 55 — the grid model has no holes at
all; see `COMPOUND_SHAPES.md` "Holes become pieces"). Keeping them (the pre-55 rule) was defended on
four grounds, and none survived:

- Abutting pieces' union SDF reads 0 along the cut and cracked a hairline — fixed in the bake itself:
  `PolygonSdf.seam_masks` skips every segment two shapes share, and `RegionBool.split_holes` makes
  both sides of each cut the SAME segment.
- A stroked piece would stroke its cut edges — the pieces of one compound sharing a stroke are now
  stroked as ONE shape (`CompoundStroke` + `FaceStroke.resolve_many`, `COMPOUND_SHAPES.md`).
- It needs a lossy Clipper operation plus a refit — the pieces are cut out of the source subpaths
  exactly (`ExactSplit`, rebuilt from the curves, no refit), so they meet along each cut with no gap
  or overlap.
- Other features still created holes — they no longer do (Subtract and Layer Border split too), and
  the whole grid hole feature (its cascades, cutting predicates, bridged canvas fill, bake pull-out,
  picker and panel rows) was removed.

`SvgToGrid` is the *authoring* sibling of `SvgFlatten`'s *bake* adapter: pure logic, an
`AssetDocument` in and a brand-new one out, no UI/Settings/store. It exists so imported artwork can
reach the grid-only features — Components/Instances, node-graph textures, per-vertex colours,
Borders, side tags, mirror — none of which have an SVG counterpart.

### A filled node's subpaths are closed first — `_close_filled_subpaths`

**SVG fills an open subpath by implicitly closing it**, and `SvgFlatten._append_fill` is built on
that rule: it takes `closed_flags` only for the *stroke* pass and ignores it entirely for the fill,
so the SVG kind renders such a shape correctly. `SvgToGrid` keyed its whole face pass off
`SvgSubpath.closed` instead, and that was the one place the two adapters disagreed about the same
model. Fixed by normalizing once, on the clone, before anything reads the flag — rather than at
each use site, so `_emit_path` and
`_hole_parents` read one already-consistent flag.

The bug it fixes was total, not cosmetic (2026-09-22, the imported `maga5`). `SvgPathParser` sets
`closed` from **`Z` alone**, and plenty of exporters close a path by repeating its start coordinate
instead. Such a subpath matched neither `_emit_path`'s face pass (gated on `closed`) nor
`_emit_ribbon` (which returns on its first line without a stroke) — so it converted to *nothing*: no
vertex, no edge, no face, **and no warning**. 286 of that asset's 300 subpaths vanished. It also
took the 14 survivors' nesting with it: `_hole_parents` classifies from *sampled* rings, so a closed
subpath nested inside an open outer was still tagged a hole, and with that outer never emitted
`fid_of_ring` had no entry for it — 8 of the 14 came out as unparented alpha-0 hole faces,
invisible and parented to nothing. Six visible shapes out of three hundred.

Two details the normalization has to get right. A subpath that repeats its start point gets that
duplicate anchor **collapsed**, carrying its arriving handle onto the anchor it duplicates — exactly
what `SvgPathParser._close_subpath` does for a real `Z`, and without it the closing curve's own bow
is lost and the shape flattens along that one side. And an **unfilled** node is deliberately left
alone: its open subpath is a centerline whose grid counterpart is a capped ribbon, and closing it
would join the two caps into a loop.

### Anchors convert as authored — no refit

`convert()` does NOT reduce anything: every anchor becomes a vertex, every handle a CUBIC bow. It used
to run every subpath through `BezierFit.fit_subpath` first (`_fit_tree`, half a bake texel), which is
what kept an over-anchored import from becoming a big mesh — and moved every outline of `maga5.5`
~0.17 cells, silently (see "The pipeline" above). Vertex count is now the user's call: the grid
Simplify panel (`CurveReduce`) does the same job with a live preview and undo, or the SVG kind's own
Simplify dialog before converting. The 0.1 snap still bounds the count — consecutive anchors closer
than a snap step collapse — and the 128-cell frame bounds the snap step's size relative to the art.

Two structural steps survive, both exact:

- A closed **two-anchor** subpath is a lens or crescent drawn as two bowed segments, a common way to
  draw a mouth or an eyelid. `_pad_lenses` pads it to 3 anchors with `BezierFit.pad_lens`' exact
  midpoint split, because every grid face needs 3 corners. It used to come back untouched and was
  skipped as "collapsed", which is how the viking draft lost its mouth and lower lip (2026-09-23).
- **A run of anchors snapping onto one 0.1-grid corner collapses into it** (`_snapped_corners`),
  leaving along the run's LAST anchor's segment and arriving along its FIRST's — the real sides either
  side of the dropped sub-grid ones, `RingRefit.snap_anchors`' own rule. Keeping only the first anchor
  bent a straight side with a sub-grid neighbour's handle, which cracked compounds along their cut
  lines (see `COMPOUND_SHAPES.md`).

`convert()`'s result dict carries `anchors` (source anchors converted), `collapsed` (subpaths and
holes skipped as too small for the grid), `holes_filled` (sub-texel specks filled) and
`holes_patched` (holes over one colour repainted); the pipeline's `[svg2grid]` session-log line
reports them all.

`tools/asset_gen.gd`'s `to-grid <svg-key> <out-dir>` command (see `.claude/docs/ASSET_GENERATION.md`
for the tool itself) runs a real library asset through `SvgGridPipeline.run` in memory, never
touching the store. It writes side-by-side `AssetPreviewRenderer` PNGs and prints a console report:

- the pipeline summary and per-stage times;
- the warnings;
- a rough pixel-level silhouette mismatch between the two renders;
- downstream-cost proxies: the frame, compound part counts, and one cold whole-document Simplify
  plan.

It is the acceptance harness for any change to this pipeline.

### The art is scaled onto a frame — `frame_scale`

Vertices land on `TopologyOps.snap_decimal`'s 0.1-cell grid, the resolution every editing tool
works in, so the art's size in cells decides both its editing granularity and every cell-measured
tolerance downstream. `SvgToGrid.frame_scale` picks a **power of two** (so `px_per_cell / scale`
stays exact) in two steps:

1. **Down** by halves until the art's extent fits `TARGET_FRAME_CELLS` (128) minus
   `FRAME_MARGIN_CELLS` of export slack. The extent comes from `world_bounds`: every drawable
   node's control polygon, grown by its stroke half-width. It deliberately does not use
   `SvgFlatten.bounds`, which applies clips that this conversion does not.
2. **Up** by doubles, while the art still fits the frame and the scale stays at or below
   `px_per_cell`, so `px_per_cell` never drops under 1.
   - **Small art IS scaled up, deliberately.** An earlier cut of this rule refused to, so that a
     small asset's bake (the texel rect is the in-game sprite size, `AssetClassWriter`) would stay
     unchanged. On a 15-cell sprite the 0.1 snap was then about 0.8 texel, and the viking draft
     lost its mouth and nostrils (2026-09-23).
   - The converted frame therefore bakes bigger than the SVG's own, exactly as the old ×8/×16 did.
     Choosing the final sprite size is Fit Canvas's job on the grid asset.

`px_per_cell` divides by the scale, and a `tile_period` multiplies by it (only halving while it
stays an integer). The reference rect scales with the art. The exported pixel size is unchanged
either way.

**What this replaced.** The old `pick_scale` scaled **up** until every pair of consecutive anchors
was a whole cell apart, because grid vertices were integers "by convention" and
`TopologyOps.is_off_grid` locked any other vertex against EditTool gestures. That lock was lifted
long before this change, and the predicates are now deleted. The rule it left behind turned
`maga5` (734×1293 px) into a **1293-cell grid at `px_per_cell` 1**. That is about 40× past what its
256-texel bake can show, and every later Simplify, Fit and redraw paid for it. A 0.1 snap at 64–128
cells is 0.2–0.4 texel, about the same precision as ×16 integers, on coordinates 16× smaller.

A subpath that snaps to fewer than 3 distinct corners is skipped. All such subpaths are reported in
ONE counted warning, never one line each.

**Opacity.** `_visit` carries the opacity it still has to apply itself:

- a PATH's own `opacity`;
- the opacity of a group flattened past the one sub-layer level, together with that group's
  visibility.

That carried opacity is multiplied into the fill, stroke and gradient-stop alphas, which is
`SvgFlatten`'s own per-shape multiply. A group that becomes a layer still hands its opacity to
`LayerData.opacity`. Both of the other opacities used to be dropped silently.

### Curves survive; three other things do not

Curve carry-over is near-mechanical and the reason the conversion is worth doing at all:
`SvgSubpath`'s handles are offsets from their own anchor, which is *literally* `EdgeData`'s CUBIC
convention (`cp1` from endpoint `a`, `cp2` from endpoint `b`). Segment `i → (i+1)` becomes one edge
with `cp1 = (anchor[i] + out_handles[i]) - rounded[i]`, and symmetrically for `cp2`. Subtracting the
**rounded** vertex position rather than reusing the handle offset as-is is what absorbs the
rounding: the absolute control points survive exactly and only the endpoints move, by at most 0.05
cells. A direct field write (`_emit_loop`, shared by `_emit_face` and `_emit_ribbon`), the same route
`TopologyOps.add_polygon_shape` takes — never `set_kind_converted`, which re-derives handles from a
chord we would only be throwing away.

**Except where the snap would TURN a handle** (`_snapped_handle`, 2026-09-27). Keeping the control
point absolute is right for a long handle, which the snap barely turns. It is wrong for:

- **A corner.** When a zero handle sits beside a curved one, the absolute rule gave the zero handle
  a stray offset pointing at where its anchor USED to be.
- **A short handle.** One no longer than the snap move swings round.

Both make a hairpin or a hook across the next side: a self-crossing face (10 of maga56's 219, from a
source with none). Subtract Z can only keep such a face whole. A handle the snap would turn by more
than 10° (`HANDLE_MIN_COS`) now keeps its authored offset and moves with its anchor; a corner stays a
corner. Two faces still self-cross on maga56. Their anchors sit ~0.13 cells apart with 0.1–0.2
handles, finer than the 0.1 grid can hold. Grid assets converted before this keep their hooks until
re-converted (Update Grid Asset). "Exactly" means the source SVG's own absolute control points —
there is no refit in between (see above).

Everything else that has no grid counterpart reports a **warning** (into the session log, one line
each) rather than degrading silently:

| SVG | Becomes | Why lossy |
|---|---|---|
| `clip-path` | Nothing; geometry converts uncut | Applying a clip needs Clipper, which would flatten away the very curves this exists to preserve |
| `needs_raster` node | Nothing | It carries no geometry in the first place |
| `paint_order = STROKE_FILL` on a filled+stroked node | A grid Stroke, which always paints OVER its face's own fill | A grid Stroke has no paint-order concept of its own (`CanvasView`/`StrokeBoundarySampler` both always draw it after the fill) — SVG's rarer "stroke behind fill" order is the one thing about a stroke this conversion still cannot represent |

A stroke on a filled shape is NOT in this table any more: `_emit_stroke` (`features/svg_to_grid.gd`)
sets `FaceData.stroke_width`/`_color`/`_align = CENTER`/`_join` directly on the ring's own face —
exact width (scaled by the same frame scale everything else is), exact colour, correct
join, no derived geometry, no warning -- on every piece of a holed subpath too: the pieces are
stroked together as one shape (`CompoundStroke`), so the band runs round the outer and hole rims
(an SVG stroke paints every subpath of a node) and never along the cut lines.

### Strokes with no fill — Lines and see-through rings (2026-09-26)

A stroke with no fill is NOT in this table any more either, and no longer becomes a baked-width
ribbon face by default:

- **A closed subpath** (an outline ring) becomes a **see-through face** — a fully transparent fill —
  carrying the node's exact Stroke (`_emit_stroke_ring`): the same face Close Path makes out of a Line
  (`LINES.md`). Live width, join and colour. `StrokeBoundarySampler._see_through` bakes only its band:
  a transparent fill used to put its whole disc into the SDF's union silhouette, so the ring's inner
  edge and anything inside it lost their crisp edge. Its own shape, never joined into the node's
  compound — `CompoundStroke` strokes a compound's UNION, which would swallow a ring nested in another.
- **An open subpath** becomes a real **Line** (`_emit_line`, `doc.lines`): its chain on the 0.1 grid,
  each segment its exact curve (`_add_side`, shared with `_emit_loop`), the exact width, colour, join
  and cap (`_line_cap`), the node's name unique among its layer's Lines. It is minted first as the
  old ribbon face, in paint order, and `_upgrade_open_strokes` swaps it once the tree is walked —
  UNLESS a later face of its layer overlaps it (bounding boxes; its own node's fill excepted), since a
  Line draws above every face of its layer and would then paint over that face, or its node is hidden
  (a hidden Line still exports, `LineData.hidden`). Decided back to front, so a later stroke that
  becomes a Line never blocks an earlier one; minted front to back, so Lines stack as the ribbons did.
  What stays a ribbon is its own shape, like every outline. `convert` reports the count as `lines`.

The ribbon itself (`_emit_ribbon`) is unchanged for what is left: it offsets a closed outline
(`_ribbon_outline`) from the curved centerline tangent-wise on both sides — the same cheap "reuse the
relative handle offsets verbatim, no real Minkowski sum" bargain `TopologyOps._copy_border_edge_curve`
makes for Borders — with its two width-wise cap edges forced straight.

A hole subpath is deliberately NOT in this table — it reports no warning at all, because it isn't a
degradation. `_hole_parents` groups each outer with its holes (reusing `SvgFlatten.classify_rings`
verbatim, so the split agrees with what the bake would have drawn); an outer with holes is split into
hole-free pieces (`RegionBool.split_holes` finds the cuts on the sampled rings, `_emit_pieces`
rebuilds each piece exactly from the source curves with `ExactSplit`) joined as ONE compound shape —
the largest piece is the primary and keeps the node's name. The pieces share their cut lines exactly,
so the bake draws them seamlessly (`PolygonSdf.seam_masks`). Every hole is kept except one the 0.1
grid cannot hold and, on an unstroked node, a sub-texel speck (below). See `COMPOUND_SHAPES.md`
"Holes become pieces".

### Hidden and sub-texel holes are filled — `_kept_holes` (2026-09-27, user decision)

Every kept hole costs a straight seam across its shape (`RegionBool.split_holes`), and once split
no grid tool can fill it again. On the imported maga face (`untitled_svg`, 49×86 cells, a texel
≈ 0.336 cells), the conversion ran a 13-cell vertical seam down the chin. It served only a
0.75×0.03-cell sliver and a 0.27-cell² nostril speck, both painted over by later shapes. A second
seam ran across the forehead for the brow holes, which sit exactly under the brows. The dark
line-art outline got four more seams, most for specks or for holes other shapes cover. So
`_kept_holes` drops three kinds before splitting (the third is the next section):

- **What the grid cannot hold** (`_hole_collapses`, counted as `collapsed`). This is a hole under 3
  distinct snapped corners, or one whose snapped ring — the corners plus the handles `_add_side`
  would give them (`_snapped_subpath`) — is nowhere `GRID_MIN_HOLE_WIDTH` (0.05 cells) wide. The
  sliver snapped to 3 corners in a row. It passed the old corner count and cut its outer into
  pieces that met in a zero-area spike on each side of the seam. It had also slipped through the
  pre-pass: its area was 6 px², over the 1 px² floor, even though it is only ~0.5 px thick.
- **On an unstroked node, a hole of which nothing shows but specks** (counted as `holes_filled`,
  one counted warning). What shows is the hole less every opaque fill painted above its node:
  `SvgHoleCover.visible_parts`, or the whole hole when nothing covers it. Each remaining part
  must be a speck (`SvgHoleCover.is_speck`): narrower than one bake texel everywhere AND under
  `SvgHoleCover.SPECK_MAX_TEXELS2` (4) texels² in area.
  - **Hidden holes.** Traced art cuts a hole under most features it paints on top. Filling a hole
    that nothing shows through changes nothing on screen, however big the hole is. Only a
    certain cover counts: a visible filled PATH with a flat opaque fill (no gradient), full
    composed opacity, no clip above it and no raster fallback. Strokes never count.
    - The eye holes are 84% covered; the lighter skin painted below shows through the rest. They
      are repainted instead (next section).
    - A rim left showing round a cover a hair smaller than its hole is judged like any other
      part. That is why the width test is `RegionBool.region_narrower_than`: a thin annulus is
      narrow even though its outer alone is not.
  - **Both tests, never either.** A hole a texel wide still bakes; that is why the old texel-AREA
    floor was wrong, since it erased maga5.5's visible holes. A long sub-texel slit still reads as
    a line (the line art's 1.7-cell², 0.7-texel gaps between strands stay open).
  - **Width** is a half-width erosion that empties (`RegionBool.narrower_than`, shared with
    LayerBorder's gap fill).
  - **The texel** is the converted frame's (`_bake_texel`: `world_bounds` at the scale plus
    ExportBounds' slack, through `GamePreviewRenderer.sdf_bake_dims`), so the floor scales with the
    art.
  - **A stroked node keeps every hole**, because its stroke paints a ring round each rim.

On `untitled_svg`, the 96 holes became 77 split, 18 filled (12 specks and 6 hidden) and 1
collapsed, and the conversion took ~0.1 s longer.
- The face compound went from 4 pieces to 2. Only the eye seam is left.
- The line-art compound went from 7 pieces to 2. Only one seam is left, for a big hole that is only
  81.5% covered.

A grid asset converted before this keeps its seams until it is re-converted (Update Grid Asset).

### Holes over one colour are repainted — `_emit_patch` (2026-09-28, user request)

After the fill above, the face still had one seam straight across both eyes (y=24.9). The eye holes
really show: 16% of each shows the lighter skin painted under the face. But what shows is ONE flat
colour, so the same picture needs no hole: fill the hole, then paint the hole's own outline in that
colour right above the face. `_kept_holes` does exactly that when `SvgHoleCover.backdrop` finds one
(counted as `holes_patched`, one counted warning). The patch is minted through `_emit_face` from the
hole's own subpath, so its outline is the source curve, named after the shape below.

- **`backdrop`** walks DOWN the paint order from the holed node. Shapes whose paint box (control box
  grown by half the stroke; unbounded for a raster fallback) misses what shows are passed over. The
  first one that reaches it must be a cover (the same test as above) under ALL of what shows, or
  there is no backdrop: a non-cover, two shapes side by side, or the empty canvas all keep the hole
  cut. Only what shows must lie on it; the rest of the hole is hidden above anyway. Specks count as
  nothing, as above.
- **Not on a stroked node** (its stroke rings the rim), and **not when another outline of the same
  node may reach into the hole** (box test): the patch paints over the whole node and would hide it.
- **The picture is the same.** On `untitled_svg` at 6 px/cell, the new render differs from the
  previous conversion by more than 0.2 in only 15 of 152k pixels, all single anti-aliasing pixels.
- **On `untitled_svg`**: 46 holes repainted, 31 still split (was 77), 243 faces (was 211); compounds
  went from 24 parts in 4 shapes to 10 in 2. The face is one piece. What stays split: the dark
  outline's big hole (it shows several shapes) and the line art's holes over mixed colours.

Every remaining seam serves a hole through which several colours, a non-cover or the empty canvas
really show. That is the floor for a model with no holes.

**Each separate outline is its own grid shape** (`_name_shape`): a grid shape is one connected piece, so
an SVG path's separate outlines (maga5.5's face and neck) become separate shapes, and only an outline
split around its holes is a compound — of pieces that touch along their cut lines. Every shape carries
the node's name made unique among its layer's shapes (`TopologyOps.dedupe_shape_sibling_name`, `_2`,
`_3`, ... — `NAME_UNIQUENESS.md`); a compound's parts are unnamed. Two earlier states were both wrong:
every outline under the SAME name (duplicate full paths), and — for one day, 2026-09-26 — every outline
of a path joined into ONE compound of disjoint parts.

Groups become layers, in `draw_list` paint order, reusing the layer `AssetDocument._init` always
creates so no stray empty "Layer 1" sits underneath. `LayerData.parent_id` allows exactly one level
of sub-layer while SVG nests arbitrarily, so a third-level group folds into its nearest sub-layer
with a warning. `FaceGradient` is the same type on both models, so a gradient is a `clone()` plus
the same `p0`/`p1` mapping `SvgFlatten._gradient_sampler` applies.

**Every loose top-level PATH (not wrapped in any group) shares ONE layer** (`SvgToGrid._loose_layer`,
cached in the walk's own state dict), not one each — a real icon export routinely scatters several of
these at the tree root (leftover single-color accent paths a tool didn't bother wrapping), and giving
each its own fresh layer would leave a converted asset with a pile of near-empty layers next to its
one real content layer. **`SvgToGrid._prune_empty_layers` runs once the whole tree has been walked**,
bottom-up (sub-layers before their parents), removing any layer — the shared loose-path one included
— that ended up with zero faces and zero edges of its own: svgrepo.com in particular routinely wraps
an export in empty `bgCarrier`/`tracerCarrier` placeholder groups that would otherwise sit in the
Layers panel forever with nothing in them. Never prunes the very last remaining layer, respecting
`AssetDocument`'s own "always at least one layer" invariant even when the whole source converts to no
geometry at all.

### The SVG chip

SVG rows are marked in the Assets column with a small accent `SVG` label left of the render-category
badge — drawn **outside** the badge branch, since a freshly pasted SVG asset is uncategorized and
must still show it. `AssetStore._walk` peeks `kind` off the raw stored dict (the same
no-materialize idiom `render_category` already uses; `to_json` is sparse and omits the key entirely
for a grid doc, so `""` is what identifies one). `_Row._right_reserved_w()` counts the chip's width
— `PanelRow` budgets both the name text and the inline-rename `LineEdit` off that hook, so an
uncounted chip would draw straight over the name.

## Cleanup actions — Merge, Weld and Simplify

Three momentary action buttons in the SVG tool column's own cleanup rows (`ToolBar._build_svg_group`,
reusing the `MERGE_VERTICES`/`MAKE_SHAPE`/`DECIMAL_GRID` glyphs — no new ones), acting on the current
SVG selection if non-empty, else the whole document. All three are pure static logic in their own
`features/` file (`SvgMerge`, `SvgWeld`, `SvgSimplify`), siblings of `SvgFlatten`/`SvgToGrid`:
`SvgTree` in, a report `Dictionary` out, no UI/Settings/store dependency, so the whole feature is
unit-testable without a shell.

### Merge — `features/svg_merge.gd`

Collapses PATH nodes of the same OR SIMILAR colour that overlap or touch into ONE node — a subpath
combine, never a `Geometry2D.merge_polygons` boolean union. `SvgFlatten` never rasterizes a nonzero
fill: `node_geometry` samples every subpath into a ring and emits one polygon entry per OUTER ring,
so two overlapping outer rings inside a single node are simply two polygon entries the bake unions
and the canvas draws one after another — identical to what two separate same-coloured nodes already
produced. Merging is therefore: move every subpath into one node, with each source's transform baked
into the anchors (`SvgSubpath.transformed` already applies the full transform to anchors and only
`basis_xform` to the relative handles) — no sampling, no Clipper, no flattening.

**Pixel-lossless only at `color_tolerance == DEFAULT_COLOR_TOLERANCE`** (0.02, the original
exact-colour-only behaviour, chosen only to absorb SVG import colour drift). The dialog's slider can
raise `color_tolerance` up to `MAX_COLOR_TOLERANCE` (0.35), and above the default the operation is
deliberately lossy: `apply()` always keeps the group's TOPMOST member's own fill (never blends), so
the maximum on-screen colour shift for any OTHER member is bounded by exactly `color_tolerance` — see
"Colour tolerance and the chaining hazard" below for how that bound is kept honest despite
union-find's transitivity.

`plan(tree, scope, color_tolerance)` groups eligible nodes (never mutates); `apply(tree, groups)`
performs the combine. A node is eligible only when `kind == PATH`, visible, unlocked, `has_fill()`
with `gradient == null`, `fill_rule == NONZERO` (two overlapping EVENODD rings would make the overlap
a hole), no stroke (a node paints all its fills then all its strokes, so merging two overlapping
stroked shapes would change which strokes stay covered), no OWN clip (an ancestor's accumulated clip
is fine — see below), and effective alpha ≈ 1.0 (`fill.a * accumulated_opacity`; see "Hole parity"
below for why this is the real gate, not compositing — this one stays pinned to the tight
`COLOR_EPSILON`, never the slider). Two candidates pair only on colour within `color_tolerance` (4-D
RGBA distance), `tint_target`, and **identical accumulated clip** — a grouping KEY, not a
disqualifier: Figma wraps its whole export in one root `<g clip-path>`, so disqualifying on
`clipped == true` would make Merge a permanent no-op on the single most common input. Grouping itself
is transitive union-find over a hole-subtracted overlap-or-touch test (`Geometry2D.offset_polygon` by
a small cell tolerance, then `intersect_polygons`).

**Colour tolerance and the chaining hazard.** Union-find groups by chaining — A within tolerance of
B, B within tolerance of C — which can put A and C in one group even when they are far apart from
each other. Harmless at the tight default, wrong once the slider is opened up: the group's eventual
target (its topmost member) could end up further than `color_tolerance` from some other member.
`_split_by_color_anchor` re-anchors each chained union-find group on its own topmost member BEFORE
the z-order pass runs: every earlier member within tolerance of THAT anchor's fill joins it, the rest
repeats over what's left. Run before `_zsafe_runs` (not after) because z-safety's own interloper test
depends on knowing exactly which nodes are "fellow members" — splitting afterwards would leave a
dropped member misclassified as an interloper. `plan()`'s `max_shift` return value is measured
against each emitted RUN's own top (not the pre-split anchor), since a z-order split can still carve
a run whose top differs from the colour anchor — the dialog's "max colour shift" readout is this
value, always an honest bound on what Apply will actually do.

**Harmless-interloper colour check stays tight, deliberately.** The z-order guard below asks whether
lifting a merging member past some third shape is safe; that question is answered by
`_harmless_interloper` against the fixed `COLOR_EPSILON`, never the caller's `color_tolerance` — a
wide merge tolerance says "these two candidates may fuse," not "any two similarly-tinted shapes
anywhere in the document are visually interchangeable." Reusing the slider there would risk a visible
seam at shapes the user never selected for merging.

**Z-order safety.** Merging a low node into a high one lifts it above everything painted between
them. `plan()` processes each colour-matched group top-down into maximal runs: a run extends
downward past a candidate member only while every non-member node strictly between it and the run's
top is either non-overlapping or a **harmless interloper** — itself opaque, flat-filled and the SAME
colour, since lifting a same-colour opaque shape past another cannot change a single painted pixel.
Without that exemption the guard is nearly useless on real input (any document mixing same-colour
shapes with one differently-coloured one anywhere nearby would shred into single-node runs). Only
runs of size ≥ 2 survive into `groups`; a split reports why in `skipped`.

**Winding.** `classify_rings` marks a ring a hole under NONZERO only when its containment depth is
odd AND it winds against its container (see `ring_hole_flags`, pulled out of `classify_rings` for
exactly this reuse). Merging changes every ring's depth, so `apply()` first learns each SOURCE
node's own outer/hole INTENT (classifying that node's own rings alone, in its own local space,
before anything moves — winding-direction-invariant since a reflection later applied by a transform
flips every ring's absolute clockwise-ness together, leaving "same winding as container" unchanged)
and then forces every merged ring to one absolute convention — outer → counter-clockwise, hole →
clockwise (Clipper's own hole-winding convention) — via a new `SvgSubpath.reversed()` (anchors
reversed, in/out handles swapped per anchor — draws the identical curve backwards, only the winding
sense flips). This is done for the TARGET's own pre-existing subpaths too, not just the incoming
members: importing a node never guaranteed this particular absolute convention, only that it was
self-consistent on its own. **Verify, don't assume**: after normalizing, `apply()` re-runs
`ring_hole_flags` over the merged ring set and rejects the whole group (no mutation) if any ring's
classification doesn't match its source's intent — cross-member nesting can occasionally reassign a
ring's true container in a way the per-source intent can't foresee.

**Hole parity, not compositing.** The eligibility gate's effective-alpha requirement is not about
translucent shapes compositing differently — a lossless combine never unions rings, so two
overlapping translucent same-coloured shapes still draw as two separate polygons, identically before
and after. It is about hole parity: when one merged ring nests inside another, its depth changes,
and that is invisible only because the same colour is opaque underneath. Equal-but-translucent
accumulated alpha is exactly the case that would break, hence gating on "opaque enough to matter"
rather than equality between candidates.

**Apply order.** Within one node, subpath array order IS ring paint order (`classify_rings` emits
outers in ring order, and the canvas/bake draw a node's rings in that order). The merge target is
the group's TOPMOST member (keeps its id/name/parent/sibling index, so the SVG Nodes dock and paint
order stay stable), and its own subpaths must end up LAST in the merged array — lower members are
transformed into the target's local frame and appended first. A collapsed target-world-transform
(`determinant` near zero) bails the whole group rather than producing garbage anchors from
`affine_inverse()`. Any GROUP left empty by the merge is pruned bottom-up — deliberately with no
"never prune the last root" guard, unlike the grid model's layer invariant: an empty `SvgTree` is
valid and already supported by `SvgTreePanel`'s own "Nothing here yet" state.

### Weld — `features/svg_weld.gd`

The lossy, optimizing sibling of Merge: a REAL boolean union (`Geometry2D.merge_polygons`) that
dissolves the shared boundary between overlapping/touching same-colour members, then refits the
result to the fewest cubic-bezier segments via `BezierFit` (the same fitter `SvgToGrid` uses to keep
a converted asset small — see "Converting an SVG asset to the grid model" above). Where Merge keeps
every source anchor stacked (pixel-lossless at its default, but the anchor count never drops), Weld
is unconditionally lossy and exists specifically to collapse anchor count.

**Grouping is not reimplemented.** `SvgWeld.apply(tree, groups, px_per_cell, anchor_tolerance_texels)`
takes `groups` straight from `SvgMerge.plan(tree, scope, color_tolerance)` — the identical
eligibility gates, colour+`tint_target`+clip pairing, hole-subtracted overlap-or-touch test, colour-
anchor split and z-order-safety run split all apply unchanged. This matters MORE for a union than for
a stack: every one of those gates is what makes erasing the shared boundary safe rather than merely
harmless-looking. Given them, a real union is strictly SAFER than the stack it replaces — it draws
the identical picture (same eligibility: same-or-similar colour, opaque, no stroke, no gradient) while
removing an internal seam that stacking leaves sitting there as dead geometry.

**The union is ring-by-ring, not node-by-node**, because Godot's `Geometry2D` wrapper (Clipper
underneath) takes exactly ONE simple ring per operand — there is no list-vs-list n-ary union in the
API. Per member, `SvgFlatten.classify_rings` on its own raw local rings gives outer/hole roles
directly (no round trip through hole-subtraction first). Every outer ring across the whole group is
unioned pairwise to a fixpoint (`_union_fixpoint`): when two overlapping outers combine into ONE
simple ring — the overwhelming common case for solid game-asset shapes — that IS the anchor-count
win; when they don't (an exotic concave union that would legitimately enclose a new gap), they are
simply left as two separate overlapping outer rings. This degrades gracefully rather than corrupting
anything: two overlapping same-winding outer rings already render identically to their true union
under this codebase's own NONZERO classification (the exact fact that makes Merge's stack
pixel-lossless to begin with), so leaving a pair unmerged only forgoes that pair's own compression,
never the picture.

**Holes survive only where nothing else covers them.** For each member's own hole ring, every OTHER
member's outer ring (never its own — the hole sits inside its own parent by construction, so
subtracting that one would always empty it) is subtracted via `Geometry2D.clip_polygons`; whatever
remains is unioned into the final hole set and subtracted from the outer union. A hole fully painted
over by a same-colour sibling correctly disappears; a hole nothing else reaches survives unchanged.

**Anchor cleanup + refit, per resulting ring**: Clipper's exact-duplicate/zero-length points are
dropped first, at a fraction of the tolerance (`tol * 0.05`) deliberately far tighter than the refit
tolerance itself — stripping real curvature samples here would starve `BezierFit` of the evidence it
needs to recover a curve. `BezierFit.fit_subpath` then does the actual collapse: a welded circle-pair
comes back as a handful of cubic segments instead of the flattened union's hundreds of straight
points. `anchor_tolerance_texels` (its own slider, independent of Merge's colour slider, default
`SvgWeld.DEFAULT_ANCHOR_TOLERANCE_TEXELS` matching `SvgSimplify.DEFAULT_TOLERANCE_TEXELS`) converts to
a per-node LOCAL tolerance via `SvgSimplify.local_tolerance` (promoted to public for exactly this
reuse) the same way Simplify's own anchor-reduction slider does.

**Verify, don't assume** — the same idiom `SvgMerge.apply`'s winding check uses. Two independent
gates, both `continue` (no mutation, the group counted in `rejected`) rather than approximate on
failure:
- **Area drift**: each fitted ring's sampled area may differ from its pre-fit union ring's area by at
  most `perimeter * anchor_tolerance_texels_local * AREA_DRIFT_SLACK` — dimensionally "the whole
  boundary moved by at most the tolerance along its length," loose enough that `BezierFit`'s own
  normal, correct deviation never trips it, tight enough to catch a fitter blowup or a Clipper
  degeneracy.
- **Role consistency**: `SvgFlatten.ring_hole_flags` re-run over the FITTED ring set must reproduce
  every ring's outer/hole role exactly as the union assigned it — catches a fit that reshuffled
  containment.

Winding is forced to the same absolute convention Merge establishes (outer → CCW, hole → CW) for the
same reason: the stored subpaths get RE-classified by this exact rule on every future draw
(`node_geometry` → `classify_rings`), so an inconsistent stored winding would misclassify itself
later even though nothing else changed.

`ui/svg_weld_dialog.gd` mirrors `ui/svg_merge_dialog.gd` exactly (same `PopupPanel` shape, debounced
preview, "Hold to see original," Esc-cancels) with a second slider for anchor tolerance; both slider
values round-trip through Settings (`UI_SVG_WELD_COLOR_TOLERANCE_MILLI`/
`UI_SVG_WELD_ANCHOR_TOLERANCE_MILLI`). `SvgPreviewSession.arm_weld` is the direct counterpart of
`arm_merge` — same "plan against the real tree, apply against a throwaway clone" shape, reusing the
same `groups`/`skipped`/`max_shift` fields so the canvas's existing group-outline highlight
(`CanvasView.set_svg_merge_preview`) works unmodified for Weld too.

### Simplify — `features/svg_simplify.gd`

A tolerance-driven cleanup, opened via `ui/svg_simplify_dialog.gd` (a code-built `PopupPanel`, per
the project's UI rule, modelled on `ComponentDeleteDialog`'s shape) with four checkboxes and a
tolerance slider. `preview()` is literally `run()` against a round-tripped clone
(`SvgTree.from_json(tree.to_json())`) — one implementation, so the dialog's live readout and what
the button actually does can never drift apart; the dialog debounces its own re-preview with a
`SceneTreeTimer` so dragging the slider doesn't re-run all four passes per pixel.

Pass order is **structure → degenerate → anchor reduction → hidden shapes → structure again** (the
repeat is deliberately just a re-run — idempotent on an already-clean tree — since degenerate
geometry can empty a PATH entirely and the hidden pass removes nodes outright, either of which can
leave an empty or now-single-child GROUP only a structure pass catches). Every pass skips `locked`
nodes as mutation targets, and tolerance is converted from exported texels to a per-node LOCAL value
by dividing by that node's own world transform scale — a node inside a 100×-scaled group needs a
100× smaller local tolerance to move the same amount on screen.

- **Structure**: removes an empty PATH/GROUP bottom-up, and collapses a single-child GROUP into its
  child (`child.transform = group.transform * child.transform`, **and** `child.opacity =
  group.opacity * child.opacity` — `draw_list` multiplies opacity down the tree, so this is exactly
  equivalent, not an approximation, and is NOT a refusal condition). Refused only when the group has
  its own clip (nowhere to put it on the child), is `needs_raster`, or is HIDDEN — collapsing a
  hidden group would make its child appear, the refusal that actually changes the picture and the
  easiest of the three to miss. This is also the fix pattern for a real bug this change fixed in
  `EditorShell._on_svg_ungroup_requested`, which used to reparent a group's children out without
  composing its transform OR opacity, silently losing both.
- **Degenerate geometry**: collapses anchors within the local tolerance whose surrounding segment is
  itself degenerate (both handles short — a real cusp/loop survives even if its anchors happen to be
  close), drops a subpath too small to matter (a sub-area closed fill, skipped for a STROKED node
  since it still paints a visible dot there), and clears the subpaths of a `fill_none`+strokeless
  PATH outright (node-level, regardless of subpath size — such a node can never paint anything) so
  the follow-up structure pass removes it.
- **Anchor reduction (lossy)** — `SvgPathReduce`-style logic inline as `_reduce_subpath`: greedily
  removes an anchor when the two segments either side of it can be refit as one cubic within
  tolerance, using a small ladder of handle-length multipliers scaled by how much longer the merged
  chord is than the sub-segment it replaces. **Deviation is measured against the ORIGINAL artwork,
  never against the already-reduced curve** — this is what stops error from accumulating across
  repeated removals. Each surviving anchor carries "evidence" (dense original samples of the span it
  now stands in for) that grows by concatenation as neighbours fold into it, so a later removal is
  always measured against the full original span it would replace, however many anchors that span
  has already absorbed. Collinear-run collapse and curve-merging are the SAME mechanism, not two —
  removing an anchor between two straight segments is just the case where the fitted cubic happens
  to be a straight chord.
- **Drop fully-hidden shapes**: removes a PATH whose whole occupied region (already hole-subtracted)
  is clipped away entirely by opaque, flat-filled geometry painted above it in paint order. Skipped
  entirely, with a warning, when the tree contains any `needs_raster` node (no geometry, so it can
  be proven neither a safe coverer nor a hidden coveree) or when the drawn-node count exceeds
  `HIDDEN_PASS_NODE_LIMIT` (this is the one O(n²)-shaped pass here). Never removes `locked` or
  `tint_target` (a hidden colour-variant node is a likely authoring mistake worth surfacing, not
  silently deleting).
  - **Holes.** Every region keeps its holes as `RegionBool` regions (never split into solid
    rings).
    - The old loop called `Geometry2D.clip_polygons` ring by ring. Clipper hands a hole back as a
      separate ring, so a holed coverer counted as its bare, solid silhouette.
    - On a traced illustration (one black line-art node with a hole per colour region, and every fill
      underneath) that deleted 31 of 36 nodes, which was **every colour fill** (2026-09-23; found
      through `SvgGridPipeline`, whose pre-pass runs this).
  - **The coverer is never keyholed.**
    - The coverage test first checks interior witness points: one point outside every coverer
      proves the shape visible.
    - Otherwise it subtracts each coverer region as (piece − its outer) + (piece ∩ each of its
      holes), using native single-ring ops (`_minus_region`). Only the small remaining pieces are
      ever bridged.
    - Keyholing a 78-hole line-art ring cost 0.4 s per shape underneath (56 s for the pass).
    - Every chained cut against a ring that big was also one more chance to misread Clipper's
      output. `RegionBool`'s old depth classification filled one of `maga3`'s 55-cell² holes back in,
      and a coverer filled in that way deletes a visible shape. `RegionBool.classify` reads winding
      now (`LAYER_BORDERS.md`), but this destructive pass stays off that path anyway.

**Merge's touch/overlap tests had the same hole bug** (fixed 2026-09-23). `SvgMerge.occupied_pieces`
subtracted holes ring by ring, so a holed shape tested as its silhouette. That made two kinds of
false positive:

- a shape sitting in a same-colour shape's window was grouped with it;
- a different-colour holed interloper blocked a merge that it could not actually affect.

It is now `occupied_regions` + `_regions_touch`, built the same keyhole-free way:

- A region grown by the touch tolerance is kept implicit: the outer offset out and each hole inset
  in, with every offset result run through `RegionBool.classify`. Growing a C-shaped outer can
  enclose a new hole, and insetting a C-shaped hole can leave an island inside it.
- The two outers are intersected natively. Only holes whose bbox reaches the intersection are then
  subtracted, after a witness check.
- Grown regions are cached per snapshot entry.

Validated on every candidate pair of the real imports against a brute-force truth (triangulated
rings, jittered sampling, exact distance). It agreed on every disputed pair. The keyhole reference
was wrong in both directions, because it ran through `RegionBool`'s old depth classification, since
fixed. It is also faster than the buggy version: a `maga5` plan at the widest tolerance takes
~0.27 s, against 0.33 s before and 8.5 s for a keyhole version.

### Result surfacing

All three actions report through `StatusBar.set_action_result` (a small transient-message API —
the first of its kind in this app; token-guarded so a stale auto-clear timer can never wipe a newer
message) and a `DebugLog.line("[svg] …")` line for the session log. A run that changes nothing
(`SvgMerge.plan()` finds no group, `SvgWeld.apply()` welds nothing, or `SvgSimplify.preview()`
reports `changed == false`) pushes NO undo entry — the precondition check runs entirely before
`ToolContext.begin_change()`, which snapshots unconditionally (see CLAUDE.md "Every persisted
document mutation is an undo step").

### Preview state

All three buttons ARM a preview before anything is committed, so the user can see the effect and
back out — `features/svg_preview_session.gd` (`SvgPreviewSession`), a sibling of `RecolorSession`'s
rewind idiom for "an edit you can see before deciding." Two invariants hold the whole thing
together:

1. **Arming never mutates the document and never touches history.** `SvgPreviewSession.arm_merge`/
   `arm_weld` run `SvgMerge.plan()` (never mutates) and then, when anything would merge/weld,
   `SvgMerge.apply()`/`SvgWeld.apply()` against a throwaway `SvgTree.from_json(tree.to_json())`
   clone — the identical round-trip idiom `SvgSimplify.preview_tree` uses. Only the CONFIRM handlers
   (`_on_svg_merge_confirmed` / `_on_svg_weld_confirmed` / `_on_svg_simplify_confirmed`) call
   `SvgMerge.apply`/`SvgWeld.apply`/`SvgSimplify.run` against the REAL tree, each still wrapped in
   its own `begin_change()`/`end_change()` pair exactly as before this existed — both Merge's and
   Weld's confirm handlers re-run `plan()` itself rather than trusting the armed preview's `groups`,
   since confirming can happen at a tolerance the preview wasn't armed with (e.g. the user drags a
   slider up and hits Apply before the debounced preview tick catches up).
2. **Any real SVG model change disarms whatever is armed.** `EditorShell._disarm_svg_preview`
   (clears the session, the canvas's preview state, and hides all three dialogs — re-entry-guarded,
   since hiding any dialog fires its own `cancelled` signal straight back into this same function)
   is called from `_after_svg_change` (every real mutation), `_cancel_live_sessions` (undo/redo),
   and `_apply_document_kind` (a document switch). A stored plan or clone can never be applied
   against a tree it no longer describes.

All three buttons drive a LIVE canvas preview the same way, since Merge's/Weld's colour slider makes
either genuinely lossy above the default: every debounced control change re-runs the operation once
against a throwaway clone and hands the result to BOTH `CanvasView.set_svg_preview_tree` (redirects
the art pass to that clone) and the dialog's own `set_report()` — one run backs both, rather than
doing the work twice per slider tick. No dialog holds a tree or runs anything itself; each only
emits `preview_requested(...)` (on load and on every debounced change) and `compare_held(on)` (from
a "Hold to see original" button), letting the shell own the session. A "Hold to see original" held
button flips `CanvasView.set_svg_preview_bypass(true)`, which shows the real document without
clearing the armed preview.

`SvgMergeDialog` and `SvgWeldDialog` additionally show the pending groups via the SAME, kind-agnostic
`CanvasView.set_svg_merge_preview(groups)`, which outlines each group directly over whichever tree
is currently on screen (`CanvasView._svg_art_cache()` — the merged/welded clone's cache while the
preview is up, so a fused group draws ONE outline at its surviving member; the real tree's cache once
hold-to-compare flips it back, where every original member outlines individually), cycling
`ThemeProvider.COLOR_MERGE_GROUP` by group index. This reuses whichever cache backs that frame's own
art pass (already populated by `_draw_svg_tree` earlier in the same `_draw()` call) rather than
re-tessellating — the same discipline `_draw_svg_polygon` itself follows. Simplify has no equivalent
group outline; its dialog's readout is the only "what changed" surface.

Two things about the SVG anchor/handle overlay and the cache are easy to get backwards:

- **`_draw_svg_anchors` stays bound to the real `_doc.svg`, deliberately**, even while a Simplify
  preview is showing the clone underneath it. Anchors are an editing surface tied to real node ids;
  drawing a throwaway clone's anchors would let `SvgNodeTool` pick against geometry it cannot
  actually edit.
- **The preview clone gets its OWN poly cache** (`CanvasView._svg_preview_poly_cache`), not a shared
  one. `_svg_signature` is exact and content-derived but carries nothing identifying which TREE a
  node came from, and `SvgTree.from_json(to_json())` is id-stable — so without a separate cache, the
  clone's nodes would collide with the real tree's cache entries by id, and every hold-to-compare
  flip would re-tessellate every changed node instead of being free.

## Filter

A persistent overlay toggle in the SVG tool column (`_svg_filter_btn`, built in
`ToolBar._build_svg_group` alongside the Merge/Simplify cleanup row — outside the exclusive tool
group like those two, but `toggle_mode = true` since it's a persistent overlay rather than a
momentary action; `Glyph.FILTER`) opens `ui/svg_filter_panel.gd` (`SvgFilterPanel`, a floating bottom-left overlay,
same corner and `_init()`-build idiom as `CurveKindPanel`/`GradientSnapPanel` — the two never
collide since the SVG kind's toolbar never shows the grid-only trio those gate on). It narrows the
live SVG selection by fill/stroke colour, area (fill minus its own holes, cells²) and anchor count.
Pure logic lives in `features/svg_filter.gd` (`SvgFilter`), a static, `SvgTree`-in/report-out sibling
of `SvgMerge`/`SvgSimplify` — no UI, no Settings, no document mutation, unit-testable alone.

**Scope is captured once, then pinned.** Opening the panel calls `EditorShell._open_svg_filter`,
which reads `_svg_scope()` (the SAME "selection if any, else everything" convention `_svg_scope()`
already gives Merge/Simplify) and snapshots it via `SvgFilter.stats()` into `_svg_filter_rows`. Every
criteria change from then on re-runs `SvgFilter.match_ids` against that SAME snapshot and calls
`_svg_selection.select_many(matched)` — it is NOT re-derived from the live selection on every tick,
because the filter's own `select_many` would otherwise collapse its own scope on the very first
control change. A manual row/canvas click while the panel is open is simply overwritten by the next
criteria change; **Re-scope** (`_on_svg_filter_rescope_requested`) is the deliberate way to adopt a
narrower scope — it pins to the CURRENT match set (`_svg_selection.ids()` right after a criteria
apply IS that set) and re-stats, enabling progressive drill-down (colour first, then area within just
that colour). **Reset** restores the scope captured at OPEN time specifically (`_svg_filter_open_scope_ids`,
untouched by any Re-scope since), not the live selection at the moment Reset is pressed.

`SvgFilterPanel.set_scope()` is the shell's seam for handing over a fresh snapshot — called on open,
Re-scope and Reset, and it resets every control back to "no constraint" (an all-default
`SvgFilter.Criteria` matches every row in scope), which is what makes opening the panel with nothing
selected select the WHOLE document immediately: the user's own spec for this feature was "the
initial elements should be all… or the elements selected", and a no-constraint filter over an
unfiltered scope IS exactly that. `_refresh_svg_filter_stats` (hooked into `_after_model_change`,
guarded on the panel being visible) instead re-stats the SAME pinned scope WITHOUT touching the
panel's own controls, so a tool edit or an undo/redo while the panel is open updates the underlying
colour/area/anchor data without wiping the user's already-picked criteria.
`_after_model_change` is the correct hook (not `_after_svg_change`) because it is the one place BOTH
a tool-driven edit (via `ctx.model_changed`) AND undo/redo land — the `record_change()`-only dock
toggles (visibility/lock/rename) that reach `_after_svg_change` instead never touch fill/stroke/
geometry, so they need no re-stat.

**A GROUP in scope expands to its PATH descendants** (`SvgFilter._collect_scope_ids`, a plain
recursive walk over `SvgTree.children_of`) — a group has no colour/area/anchor count of its own, and
`SvgTree.draw_list` never emits one anyway (a `needs_raster` group is the one exception, and it is
excluded too: it has no fill/stroke/subpaths for the filter to key on either). `stats()` calls
`draw_list(true, unit)` — `include_hidden = true` — so a hidden node stays filterable.

**Area is fill-only, and a stroked node's area is clip-unaware** (`SvgFilter._node_area`). A
stroke-less node reuses `SvgFlatten.node_geometry` directly (its clip is already applied there); a
node with BOTH fill and stroke re-derives just the fill rings via the same `SvgFlatten.classify_rings`
call `_append_fill` itself makes, skipping clip — `node_geometry`'s own output mixes fill and stroke
polygons into one flat array with nothing marking which entry is which, and re-deriving is simpler
than duplicating `_apply_clip`'s (private) logic for a UI filter's "roughly how big is this" reading.
Not the export bake's own math — an accepted approximation, documented on `_node_area` itself.
`SvgFlatten.signed_area`/`SvgMerge.color_distance` were promoted from private to public for this (see
their own doc comments) rather than adding a third copy of either.

**Two panel-layout rules are load-bearing**, both learned from the first version shipping visibly
broken (chips stacked one per row; the panel stretched over the entire canvas with its bottom half
empty). (1) **Colour chips live in a `GridContainer` with a fixed `columns`, never an
`HFlowContainer`** — a `ScrollContainer` sizes its child to that child's own MINIMUM width along the
axis it does not scroll, and an `HFlowContainer`'s minimum width is a single chip, so it wrapped to
one chip per row *and* reported a minimum height tall enough to inflate the whole panel. A grid's
fixed column count makes both dimensions deterministic. (2) **The scrolling body's height is set
explicitly** (`SvgFilterPanel._apply_body_height`: natural content height, capped to
`parent.size.y - 2*margin - CHROME_H`), because a vertically-scrolling `ScrollContainer` reports a
zero minimum height — inherit it and the panel collapses to header+footer instead. A fixed header
(title + live match count + close) and footer (Isolate) sit OUTSIDE that scroll, so a Figma import
with a hundred distinct fills scrolls its chips rather than growing the panel. A third, smaller
trap: `_rebuild_chips` must `remove_child` before `queue_free` — `queue_free` is deferred, so the
old chips otherwise linger for the rest of the frame and a tolerance change draws the grid doubled.

**Isolate is app-only view state, not a document field** — `CanvasView._svg_filter_dim` /
`SVG_FILTER_DIM`, the exact `_face_preview_alpha` precedent (CLAUDE.md "Layers panel per-row preview
alpha"): dims every non-match to 15% opacity, never written to the document, excluded from export,
takes no undo entry, cleared on every document switch. The whole feature pushes no history at all —
narrowing a selection never has, and Isolate is the only other thing it touches.

## Similar Colors

A persistent overlay toggle in the SVG tool column (`_svg_colors_btn`, built in `ToolBar
._build_svg_group` sharing Filter's own half-width `overlay_row` — the two are both persistent
toggles, unlike the momentary Merge/Simplify pair above them; `Glyph.PALETTE`) opens `ui
/svg_colors_panel.gd` (`SvgColorsPanel`, a floating bottom-left overlay, same corner/`_init()`-build
idiom as `SvgFilterPanel`). It suggests groups of SVG PATH nodes with near-identical FILL colours,
lets the user check some groups and pick a target colour per group (a member colour — shown with its
share of the group's area — or the area-weighted average), and repaints every checked group at once.
Pure logic lives in `features/svg_color_suggest.gd` (`SvgColorSuggest`), a static, rows-in/groups-out
sibling of `SvgFilter`/`SvgMerge` — no UI, no Settings, no document mutation except `repaint` itself.

**Scope is captured once, then pinned** — the exact same convention Filter's own "Scope is captured
once, then pinned" section above describes, reused verbatim: `EditorShell._open_svg_colors` reads
`_svg_selection.ids()` (selection if any, else everything), snapshots it via `SvgFilter.stats()` into
`_svg_colors_rows`, and hands it to `SvgColorsPanel.set_scope()`. Unlike Filter, there is no
Re-scope/Reset pair — a colour-repaint session is short (open, check a few groups, Repaint, close),
so the extra drill-down machinery wasn't worth carrying over. **Filter and Colors share one floating
corner and are never open together** — `_open_svg_colors` calls `_close_svg_filter()` first and
`_open_svg_filter` calls `_close_svg_colors()` first, and `_apply_document_kind` closes both.

**Fill-only clustering, anchored on the dominant colour, never chained.** `SvgColorSuggest.suggest`
consumes `SvgFilter.stats()` rows directly (no second tree walk) and buckets them by exact fill
colour (`Color.to_rgba32()`, 8 bits/channel — the precision a colour actually displays at, so
Figma-export float jitter on an otherwise-identical fill still lands in one bucket). Buckets are
sorted by total area descending, then clustered greedily: the largest-area remaining bucket becomes
an anchor, every remaining bucket within `tolerance` of THAT anchor (not of each other) joins it, and
the rest repeats over what's left — the identical "anchor on the dominant, don't chain" shape
`SvgMerge._split_by_color_anchor` documents and for the same reason: plain transitive chaining could
put two colours further apart than `tolerance` from EACH OTHER in one group merely because each
individually paired with something in between. A bucket that ends up alone (nothing else within
tolerance of it once earlier anchors have claimed their own members) is simply dropped, not spun into
a size-1 group. Only fills are considered — gradient-filled and stroke-only rows are never eligible
(`_eligible`), the same as a locked or hidden (`not n.visible`) node; SvgFilter.stats() itself
includes hidden rows (see Filter's own doc comment above), so a hidden node still shows up in the
panel's own scope count but never joins a suggestion.

**The average is the plain share-weighted mean in sRGB, and is provably within tolerance of the
group's dominant colour.** `color_distance` (reused from `SvgMerge`) is Euclidean, and a Euclidean
ball is convex — every member of a cluster is by construction within `tolerance` of the anchor, so
ANY convex combination of members (the weighted average included) is too. `share` is each distinct
colour's own area over the group's total area (falls back to a count-based share when the group's
total area is ~0, e.g. every member is a degenerate/zero-size path) — the same number the panel shows
on each chip as a percentage.

**One line per suggestion, unchecked by default.** `SvgColorsPanel` mirrors `SvgFilterPanel`'s
skeleton (fixed header/footer around a scrolling body; the same two load-bearing layout rules — an
explicit body-height cap, and `remove_child` before `queue_free` on a chip/row rebuild) but its body
is rows, not global chips: one HBoxContainer per suggested group, holding a CheckBox (opt-in,
default UNCHECKED — the user picks which suggestions to act on), up to `COLOR_CHIPS_SHOWN` colour
chips (largest share first, each labelled with its own percentage) plus an "Avg" chip for the
area-weighted average, a target swatch, and the group's shape count. **Clicking any chip in a row
selects it as that row's target AND checks the row** — picking a target IS opting in, so there is no
separate "pick a target" step before a row can be repainted. The default target is the dominant
(first) chip. A group with more than `COLOR_CHIPS_SHOWN` distinct colours shows a "+k" label instead
of overflowing the row, tooltip-listing the hidden ones.

**Hover highlights on canvas; Isolate dims everything not suggested.** Hovering a row emits
`highlight_requested` with that row's own ids; leaving it falls back to the union of every currently
CHECKED row's ids (re-sent on every checkbox toggle too, via `_emit_highlight_for_checked`) rather
than clearing outright, so checked groups stay visibly outlined between hovers. `EditorShell
._on_svg_colors_highlight_requested` forwards this straight to `CanvasView.set_svg_color_highlight` /
`clear_svg_color_highlight` — app-only view state, no document field, no undo entry, cleared on every
document switch, the exact `_svg_merge_groups` precedent. The outline itself reuses Merge-preview's
own drawing: `CanvasView._draw_svg_merge_preview` and the new `_draw_svg_color_highlight` both call a
shared `_draw_svg_outlined_ids(ids, col)` helper (extracted from what used to be Merge-preview's own
per-id loop) against this frame's already-tessellated `_svg_art_cache()`, so a highlight costs no
re-tessellation. Colors' own Isolate toggle reuses `set_svg_filter_dim`/`clear_svg_filter_dim`
outright rather than adding a parallel dim channel — Filter and Colors are never open at the same
time (see above), so there is exactly one owner of that dim state — and dims every row of the pinned
scope that isn't part of ANY suggested group (checked or not), the declutter reading of "isolate"
that fits a panel with no single always-current match set the way Filter's criteria produces one.

**Repaint is exactly one undo step, or none at all.** `EditorShell._on_svg_colors_repaint_requested`
runs `SvgColorSuggest.count_changes` BEFORE `ToolContext.begin_change()` — a no-op run (every member
already at its target colour) reports "nothing to change" and pushes no dead undo step, the same
precondition-before-`begin_change` guard `_on_svg_merge_confirmed` uses (see CLAUDE.md "Every
persisted document mutation is an undo step"). Otherwise one `begin_change()`/`SvgColorSuggest
.repaint()`/`end_change()` triplet repaints every checked group's members in one step regardless of
how many groups were checked — a "Repaint 5 groups" press is one Ctrl+Z, not five. `repaint` (and its
`count_changes` twin, which must count exactly what `repaint` would actually change) skip a missing,
locked, gradient-filled or already-on-target id — the same eligibility `SvgMerge.apply` observes for
its own candidates, so a group built from `suggest()`'s already-filtered rows can still safely be
handed a stale id list (e.g. from a test) without special-casing it. `end_change()`'s `model_changed`
signal (connected to `_after_model_change`) re-stats the pinned scope while the panel is still open —
`_refresh_svg_colors_stats` calls `SvgColorsPanel.set_rows`, which re-clusters and rebuilds every row
from scratch — so a repainted group's members, now uniform, simply stop producing a suggestion and
the row disappears; checked/selected state is NOT preserved across that rebuild, since a reshuffle
this thorough (or a tolerance change) may not even have the same groups any more.

## Explicitly out of scope / known gaps

- **The raster fallback is not built.** Import flags `needs_raster` on `text`, `image`, `use`,
  `mask`, `filter` and `pattern`-filled nodes and warns; `SvgFlatten` lists them in `raster_ids`,
  and nothing consumes that — such a node contributes no geometry and does not reach the export.

  Three measured findings shape what building it would be worth, all from probing Godot 4.7.1
  directly (`tools/` probes, since deleted):
  1. **Godot's bundled SVG rasterizer (ThorVG) draws `<text>` and `<pattern>` as nothing at all** —
     0 pixels. A raster fallback therefore could never rescue either of them, which is most of the
     motivation gone. Outline text before copying it.
  2. `clip-path`, `mask`, `filter` and `use` *do* rasterize correctly. `clip-path` was the common
     one and is now handled analytically instead (above), which leaves only `mask`/`filter`/`use`.
  3. `BitMap.create_from_image_alpha` + `BitMap.opaque_to_polygons` traces an exact contour (a
     circle came back with its precise bounding box), so the silhouette half is a solved problem if
     it is ever wanted: rasterize the subtree over the export region, trace its alpha, feed the
     image through the `pattern_images` channel `PolygonSdf.bake_color` already has.

  Emitting a bounding-box silhouette instead of tracing was rejected outright: the SDF drives
  coverage, so it would export a coloured rectangle.

  A further wrinkle if it is built: the referenced `<mask>`/`<filter>` lives in `<defs>`, so
  rasterizing one node in isolation needs the original document source, which is not currently
  retained anywhere.
- Masks, clip paths as authoring primitives, `<text>`, `<use>`/`<symbol>` instancing as first-class
  features. A **lossless same-colour merge** (`SvgMerge`, subpath combine, never a Clipper union) and
  a **lossy same-colour weld** (`SvgWeld`, a real `Geometry2D.merge_polygons` boolean union, refit via
  `BezierFit`) both exist — see "Cleanup actions — Merge, Weld and Simplify" below — but neither
  reaches across DIFFERENT colours, nor across stroked/translucent/gradient-filled shapes; a true
  general-purpose boolean union (any two shapes, any paint) remains out of scope.
- Components/Instances, node-graph textures, per-vertex colours: topology features with no SVG
  counterpart, unavailable on SVG assets.
- Converting a **grid** asset to SVG. The other direction exists — see "Converting an SVG asset to
  the grid model" above.
- Rotate/scale gizmos — the select tool moves only.
- Inserting an anchor on a segment makes a corner rather than splitting the curve in place; keeping
  the exact shape needs de Casteljau on both halves.
- A gradient-painted *stroke* flattens to the gradient's last stop (a stroke bakes to one polygon
  with one colour).

## Known inefficiencies (measured, deliberately not yet addressed)

- **`SvgPicker` has no cache.** `node_at`/`nodes_in_rect` re-run the full `node_geometry` pipeline —
  bezier flatten, Clipper stroke offsetting, gradient closures — for every node on every hit test.
  `CanvasView._svg_poly_cache` already holds exactly that geometry keyed by an exact signature, but
  the picker cannot reach it. Per click rather than per frame, so it is not in the standing
  decision's firing line, but a several-hundred-node document will feel it on a marquee.
- **`ExportBounds.compute` flattens twice.** Its SVG branch calls `SvgFlatten.bounds`, which runs a
  complete `build()`, and `AtlasExportCoordinator` then calls `build()` again for the geometry — 2N
  flattens for N assets, each dominated by `offset_polyline`. A bbox needs only the transformed
  control hull plus half the stroke width, but that is *conservative* (a bezier lies inside its
  control hull), which would enlarge exported regions and waste atlas space. Sharing one flatten
  between the two calls is the real fix.

## Tests

`svg_subpath_test` · `svg_node_test` · `svg_tree_test` · `svg_path_parser_test` · `svg_import_test` ·
`svg_flatten_test` · `svg_picker_test` · `svg_select_tool_test` · `svg_node_tool_test` ·
`svg_pen_tool_test` · `svg_tree_panel_test` · `svg_to_grid_test` · `bezier_test` · `bezier_fit_test` ·
`svg_merge_test` · `svg_simplify_test` · `svg_simplify_dialog_test` · `svg_merge_dialog_test` ·
`svg_preview_session_test` · `svg_color_suggest_test` · `svg_colors_panel_test`, plus SVG sections
appended to `asset_document_test`,
`export_bounds_test`, `polygon_sdf_test`, `stroke_boundary_sampler_test`, `canvas_view_test`
(the preview-tree/bypass/merge-highlight cases, and the color-highlight cases alongside them),
`toolbar_test`, `editor_shell_test` (the
arm/confirm/cancel/disarm cases, and the SVG Colors open/scope/mutual-exclusion/repaint-undo cases),
`asset_store_test`, `filesystem_panel_test`, `face_data_test`,
`topology_ops_test` (`document_counts`), `svg_exporter_test` and `status_bar_test`
(`set_action_result`, `set_model_counts`) — `SvgSubpath.reversed()`'s own cases live in
`svg_subpath_test` above.

**`svg_export_pipeline_test` is deliberately an integration suite** rather than the usual
one-per-source unit suite: it walks pasted SVG text → `SvgImport` → `AssetDocument` → the two seam
calls → real `PolygonSdf` SDF and colour bakes, and asserts on donut holes, stroke geometry, paint
order, gradients and save/reload determinism. The unit suites cover each stage; that one covers the
joins between them, which is where a shape mismatch would hide.

## Standing decision (moved from CLAUDE.md, 2026-09-26)

The full text CLAUDE.md carried before it was condensed; CLAUDE.md now keeps a one-to-three-line
invariant pointing here.

**An asset has a kind, and the export pipeline reads geometry in exactly two places.**
`AssetDocument.kind` is `""` (the grid model — points/edges/faces, every pre-52 asset) or `"svg"`
(an SVG-shaped node tree in `AssetDocument.svg`, for artwork imported rather than authored on the
grid). See `.claude/docs/SVG_ASSETS.md`. Three rules hold this together and are easy to break:
(1) **The seam is `ExportBounds.compute` and `StrokeBoundarySampler.build`, nothing else.** Those two
delegate to `SvgFlatten` for an SVG doc and return the identical index-parallel dictionary;
everything past `atlas_export_coordinator.gd:208` — PolygonSdf, TerrainWrap, AtlasPacker,
AtlasWriter, AtlasManifest, AssetClassWriter — is model-agnostic and must stay that way. Asset-level
metadata (`render_category`, `tile_period`, `creature_facing`, `terrain_family`,
`color_variant_count`, `px_per_cell`, `reference`) lives on `AssetDocument`, not on either geometry
model, which is why terrain, creature variants and codegen work on an SVG asset for free.
(2) **A kind is a FIELD on `AssetDocument`, never a second document class** — `AssetDocument` is an
explicit type annotation in 155 places across 30 files, and an SVG doc simply leaves the four
topology stores empty, so every existing `doc.faces` walk iterates zero times instead of breaking.
(3) **UI adapts in ONE place**, `editor_shell._apply_document_kind`, reached through
`_refresh_for_document` because `_adopt_document` funnels every new/open/import/switch through it;
it swaps the two Layers/SVG-Nodes DockSections, the toolbar's two tool columns, and the Assets
column's SVG-only actions section (`Paste SVG`/`Copy SVG`, `ui/svg_actions_panel.gd`). The SVG halves
are deliberate SIBLINGS of the grid ones, not modes inside them (`SvgTreePanel` vs the 1900-line
`LayersPanel`, `SvgSelection` vs `SelectionModel`) — the two models share no semantics, only
`PanelRow`'s row drawing. Two additions to shared code are additive by construction and must stay
so: `PolygonSdf`'s optional per-shape `holes` argument (omit it and every prior caller is
byte-identical) and `AssetDocument.to_json` writing `kind`/`svg` ONLY for an SVG doc, so a grid
asset's content hash and export cache entry never shifted.
(4) **Conversion runs one way only, into a COPY** — the Assets column marks an SVG row with an `SVG`
chip (`AssetStore._walk` peeks `kind` off the raw stored dict, the same no-materialize idiom
`render_category` uses) and offers those rows "Copy as Grid Asset", which writes the conversion
to a NEW `"<key>_grid"` entry and never touches the source — nor the open document, so it
takes no undo entry. The file bar's "Paste as Grid" (Ctrl+Alt+V) is the one-step form: the pasted SVG
is stored but never opened, and its `_grid` conversion is what lands on the canvas. **Both go through
`SvgGridPipeline.run`** (`features/svg_grid_pipeline.gd`), never `SvgToGrid.convert` directly. The pipeline has
three stages, all at fixed defaults with no dialog: a lossless `SvgSimplify` pre-pass (degenerate +
hidden shapes only), the conversion, and an orphan sweep.

**The conversion is FAITHFUL; optimizing is the user's call, afterwards.** Every anchor and handle
converts as authored — no `BezierFit` refit, no `ShapeSimplify`, no speck drop. Only
the 0.1 snap moves anything (max 0.07 cells), and only what the grid cannot hold at all (a subpath or
hole under 3 distinct snapped corners, or a hole snapped flat) is dropped, in one counted warning.
**The one exception (user decision, 2026-09-27):** an unstroked hole of which nothing shows but
sub-texel specks is filled, in its own counted warning. "Shows" means the hole less the opaque
shapes painted above it (`SvgHoleCover`). A speck is narrower than a bake texel AND under 4 texels².
Since 2026-09-28 (user request), an unstroked hole that shows a single opaque shape below is filled
and its outline repainted in that colour above it, which looks the same ("Holes over one colour are
repainted").
Every hole costs a straight seam across its shape that no grid tool can remove later ("Hidden and
sub-texel holes are filled"). Vertex reduction, speck removal and a smaller frame are the grid asset's own previewed, undoable tools (Simplify, the Filter
panel's area range + Delete, Fit Canvas). Until 2026-09-26 the pipeline did all three silently at
BAKE-TEXEL thresholds (refit ½ texel, Simplify 0.35, specks 0.25 texel², holes 1 texel²): on
maga5.5 that moved every outline ~0.17 cells, changed 190 cells² of shape area and erased two holes —
the texel measures what the 256-texel SDF can show, not what the canvas or the user sees. Never put a
lossy step back into this pipeline. (A collapsed anchor run leaves along its LAST anchor's segment —
`SvgToGrid._snapped_corners`; keeping the first cracked compounds along their cut lines.) **Each
separate outline converts to its own shape** — a grid shape is one connected piece; only a holed
outline's touching pieces form a compound (`SvgToGrid._name_shape`) — named after its path, made unique
in the layer (`dedupe_shape_sibling_name`).
**A stroke with no fill converts live, not baked**: a closed one to a see-through face with the exact
Stroke (Close Path's result; `StrokeBoundarySampler._see_through` bakes only its band), an open one
to a real Line unless a later face of its layer overlaps it or its node is hidden
(`SvgToGrid._upgrade_open_strokes` — a Line draws above its whole layer). **"Update Grid Asset"**
re-converts an SVG into its existing `<key>_grid` copy, replacing it after `ReplaceGridDialog`
confirms (no undo), keeping the copy's game metadata (`SvgGridPipeline.keep_game_metadata`).

**The art is scaled by a power of two to fit a 128-cell frame** (`SvgToGrid.frame_scale`), and
anchors snap to the 0.1 grid (`snap_decimal`). `px_per_cell` divides by the scale to compensate,
exactly `scale_grid_up`'s bargain. Small art IS scaled up (capped at `px_per_cell`): at 1x a small
sprite's 0.1 snap is most of a texel and thin strokes collapse.

This replaced an integer-rounding scale-up whose premise, that off-grid vertices are locked
(`TopologyOps.is_off_grid`, now deleted), had long been lifted. That scale-up turned a 1300 px
illustration into a 1300-cell grid at `px_per_cell` 1 (2026-09-23). **Holes are split into hole-free pieces of one compound
shape** (see "The grid model has NO holes" above) — the two objections that once kept holes whole
are gone: `PolygonSdf.seam_masks` bakes an exactly shared cut seam with no crack, and the pieces of
one compound sharing a stroke are stroked as ONE shape (`CompoundStroke`), so no cut line is
stroked. **A filled node's open subpath is implicitly CLOSED first**
(`_close_filled_subpaths`, on the clone) — `SvgFlatten
._append_fill` ignores `closed` entirely because SVG fills an open subpath by closing it, and this
converter keying its face pass off the flag was the ONE place the two adapters disagreed about the
same model: a subpath from an exporter that closes by repeating its start coordinate rather than with
`Z` (the only thing `SvgPathParser` sets the flag from) matched neither the face pass nor
`_emit_ribbon`, so it converted to nothing at all, silently — 286 of `maga5`'s 300 subpaths, plus 8
of the 14 survivors left as unparented alpha-0 hole faces because `_hole_parents` classifies
from sampled rings and their outer was never emitted (2026-09-22). `SvgSubpath`'s anchor-relative
handle frame IS `EdgeData.cp1`/`cp2`'s, so every edge carries its source handles' absolute control
points exactly. Clip paths, `needs_raster` nodes, and a node whose
`paint_order` paints its stroke behind its own fill each degrade in a documented way and each report
a warning rather than doing it silently; holes, unfilled strokes, and a filled shape's own stroke do
not — a filled+stroked node converts to a real `Stroke` property (`.claude/docs/STROKES.md`) at its
exact width and colour rather than a fixed-1-cell Border, and a stroke's ribbon outline is offset
from the curved centerline, not flattened to straight edges. Full detail in
`.claude/docs/SVG_ASSETS.md`.
