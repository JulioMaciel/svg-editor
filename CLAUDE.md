# svg-editor

Standalone vector editor for the game art of *stronghold* (`C:/Users/User/Documents/Godot/stronghold` —
RimWorld-like, top-down 2D, grid/tile medieval-magic). Sibling of `C:/Users/User/Documents/Godot/godot-ide`
(same architecture, AI-driven workflow). Pure GDScript, Godot 4.7.1, GL Compatibility, dark mode only.

- Grid model: named layers → points → edges → faces. Vertices snap to the 0.1 grid (`snap_decimal`);
  edges straight or QUAD/CUBIC bezier (`CURVES.md`). Fill/outline paint, multi-selection.
- Every asset is an independent drawing (exact topology = source of truth), all stored in one file,
  `projects/library.svgartdb`.
- Every edit auto-bakes a shared SDF/colour atlas into stronghold's assets folder (`ATLAS_EXPORT.md`).
  No manual export, no `.svg` output. The editor never builds the game.

# Knowledge base

- `CLAUDE.md` — always loaded: rules, map, core invariants. **Keep lean**: an invariant is 1–3 lines plus
  a doc pointer; detail goes in a feature doc (spin a new one off when an entry grows).
- `TODO.md` — candidate features; not started until discussed.
- `.claude/docs/*.md` — per-feature deep dives. **Read the relevant one before touching that feature.**
  Each ends with the full "Standing decision" text CLAUDE.md used to carry.
- `.claude/rules/testing.md` — test framework; auto-injected when editing `tests/**/*.gd`.

**RULE: never create external memory files** (`~/.claude/.../memory/`). All knowledge stays in-repo. A
decision that changes a standing rule → update CLAUDE.md or the feature doc in the same change.

| Doc | Covers |
|---|---|
| `ASSET_GENERATION` | `/make-asset`, `tools/asset_gen` CLI, headless preview render, draft→promote. Taste lives in `ASSET_STYLE_GUIDE` (`## Learned rules`) |
| `ATLAS_EXPORT` | Batch atlas bake / pack / manifest |

| `CANVAS_PERFORMANCE` | Visibility predicates, linear draw path + store indexes, bulk selection, face poly cache / fill chain, retained canvas layers |
| `COMPONENTS` | Components & Instances, Shape Components |
| `COMPOUND_SHAPES` | Primary + `part_of` parts; no holes (`split_holes`, `ExactSplit`, seam twins); post-cut `CompoundMerge`; seams skipped by outlines, dimmed in the wireframe (View Options "Seams"); `CompoundOutline` |
| `CONTEXT_DOCK` | The bottom dock under the canvas: `ContextDock` (operation page over options strips), `ContextPage` grammar + fixed-height rule, `ContextStrip`, which panel is which, canvas-resize policy, the docked Mode bar |
| `CREATURE_COLOR_VARIANTS` | MultiMesh `DynamicAssets`, baked colour variants |
| `CURVES` | QUAD/CUBIC offset model, Curve-mode gestures, Curve panel (Match Vertices, curve clipboard, handle snaps) |
| `FILTER` | Grid Filter panel |
| `FIT_CANVAS` | Fit button: whole-asset resize to a power-of-two frame |
| `GAME_ASSET_CLASSES` | Codegen of `StaticAssets` / `DynamicAssets` |
| `GRADIENTS` | Per-face fill gradients, `GradientSnapPanel` |
| `HAND_PAINTED_TEXTURES` | Per-face node-graph pattern baked into the atlas |
| `INFINITE_CANVAS` | Freeform grid, export-time auto-sizing |
| `LAYER_OUTLINES` | Layer Outline generated shape from an `OutlineRecipe` (stacked rings, corners, gap rule, merge, min piece, smoothness, sources, per-shape exclusion), the Outline page's Layer face = the settings page of the bottom dock (follows the active layer, explains an empty one, Wrap = Layer | Selection) + ghost preview (`OutlineSession`), row badge, style clipboard, status-line feedback, `RegionBool` |
| `LAYERS_PANEL` | Directional duplicate naming, parent-name pattern, edit focus vs selection, row highlight (`ShapeHighlight`), Layer-mode snap, move-to-layer, the layer "Move" cascade, sub-layer Z-index (`z<N>` on the row), preview alpha, canvas middle-click hide (`CanvasHide`), eye Ctrl+click solo (`VisibilitySolo`), Grid (thumbnail) view + resizable dock |
| `LINES` | `doc.lines` open paths, `FaceOutline.resolve_open`, Close/Open Path |
| `MIRROR` | Mirror Shape (auto axis, whole parts) |
| `MOVE_LANDING` | Hand moves land on the 0.1 grid: a lone vertex's drag/nudge snaps its landing (`MoveLanding`), multi-vertex moves stay rigid, smart-align matches only on-grid coordinates |
| `NAME_UNIQUENESS` | Full-path unique names (`_2`, `_3` suffixes) |
| `OUTLINE` | The umbrella of the shape outline + Layer Outline (the per-shape Border is retired into it): the one-term GLOSSARY (outline / layer outline / piece / inner edge; the SVG kind keeps "stroke"), the Outline dock page, its Shape | Layer faces and the scope rule, `OutlineSource` / `OutlineMint` generator pipeline, width in px, true round corners, Expand to Shapes, Wrap = Selection (the selection as one silhouette) |
| `PREVIEW_CRISP_EDGES` | Analytic-SDF edges; bake math (`PolygonSdf`, `PolygonIndex`, `seam_masks`, colour compositing) |
| `RECYCLE_BIN` | Deleted assets kept in `library.svgartdb`'s `recycle_bin` (`AssetStore.trash`/`restore`, folder batches), bin popup (day groups, two-click purge/Empty Bin), async hover preview |
| `SCALE` | Removed wheel Scale history (`px_per_cell` reasoning); Reference-image buttons |
| `SESSION_LOG` | `DebugLog` `_logs/session_*.log`, `[dbg:<tag>]` workflow, "Verbose log" toggle (check it before adding throwaway lines), "Log to Clipboard" selection report (`SelectionReport`, `ElementPaths`) |
| `SHAPE_OUTLINES` | Face Outline property, `FaceOutline.resolve`, the Outline page's Shape face (Add/Remove Outline, width, align, join, colour); the retired per-shape Border |
| `SIMPLIFY` | Simplify Shapes (the one optimizer), `CurveReduce`, `ShapeSimplify.Cache`, sticky strength |
| `SUBTRACT` | Subtract / Subtract Z, exact `BoundaryStitch` rebuild, the picked cutter |
| `SVG_ASSETS` | Second asset kind (`kind == "svg"`): model, parser, flatten, tools, filter/colour panels, `SvgToGrid` + `SvgPrepass`, hidden `_svg` key suffix + grid twin (`SvgAssetKey`) |
| `TARGET_PICK` | The main shape of an op picked on the canvas: `TargetPick`, `TargetOps`, `TargetPickRow`/`TargetPickPanel`, `CanvasView` face pick mode + green target highlight, Esc/disarm rules, how another op adopts it (Grow, Hull, Bridge, Subtract) |
| `TERRAINS` | `terrain` category, seam-wrapped tiles |
| `TEXTURES` | Procedural node-graph marker-colour shader |
| `TOPOLOGY_OPS` | Orphan scan/cleanup, Split, Hull, Bridge (Vertex-mode gap join, not a Hull option; the picked target keeps), Grow (Face/Shape-mode: the PICKED target covers the selected shapes linked to it by shared vertex or by position, so a flush Subtract neighbour joins back), Hull (the picked target donates the paint). Hull and Grow share a sticky right-click "also delete" mode |
| `UNDO` | Snapshot undo/redo, push contracts, known gaps |
| `VERTEX_COLORS` | Per-vertex colour overrides |

# Git workflow

- **Never create branches.** Work on `main`.
- **Auto-commit to `main` once the pipeline is green** (parse → tests → build). Never commit a red state —
  fix it, or tell the user it was not committed.
- **Never push.** The user pushes.

# GDScript / Godot rules

- **Typing**: every variable ends with a concrete, non-`Variant` type. `:=` only when the RHS type is known —
  never on a `Variant`-returning expr (`cfg.get_value(...)`); use `var x: T = expr`. Typed Arrays/Dicts;
  `Packed*` for native types. Exception: generic assertion helpers in `tests/framework/test_case.gd`.
- **SRP**: one responsibility per class, composition over god-objects, no monolith files. Downward calls,
  upward signals; controllers/tools never call each other — `main/editor_shell.gd` is the only
  coordinator. Pure logic (model, ops, exporter) stays UI-free and unit-testable; data-oriented where it fits.
- **UI is code-built in `_ready()`**, never `.tscn`-authored (only `main/editor_shell.tscn` and
  `tests/test_main.tscn` exist). Hold nodes in `var`s, no node paths / `%Name`. Code-built children need
  `set_anchors_and_offsets_preset(PRESET_FULL_RECT)` — `set_anchors_preset` alone leaves a 0x0 control.

# Pipeline — after EVERY change: parse check → tests → build EXE

```powershell
C:\Users\User\Documents\Godot\exe\Godot_v4.7.1-stable_win64.exe --headless --editor --quit   # parse check
tests\run_tests.ps1               # whole suite
tests\run_tests.ps1 topology      # suites whose path contains "topology"
build_exe.ps1                     # release -> build\svg-editor.exe (PCK embedded); -Debug keeps console
```

- **Parse check can exit 0 WITH errors — read stderr.** It also refreshes
  `.godot/global_script_class_cache.cfg` after a new `class_name` (needed before tests load it).
- **Tests**: add tests with every change (feature → extend its `<source>_test.gd`; bug → regression test
  first). Not done until green. A scene whose root script fails to parse **hangs** the runner.
- **Build** only when parse + tests are green (else say the EXE was not built); report path + size. Skip only
  for changes that cannot affect the app (`*.md`, `tests/`). The user tests the EXE, rarely opens Godot.
- **Never launch `build\svg-editor.exe`** or any visual smoke test unless asked — it steals focus.
- **Baking tests cap output at 128x128** (user rule): pass `max_side = 128` to
  `AssetPreviewRenderer.render`/`bake`. A full-size unfitted render is ~10k px and takes minutes.

# Architecture map

- `main/editor_shell.gd` — sole coordinator. `core/` — `Settings` autoload + `SettingsKeys`; `DebugLog`
  (`SESSION_LOG.md`); `Autosaver` (debounced dirty flag, one per persisted thing; a flush returning `false`
  retries). Session = last `.svgart` path in Settings. `documents/` model, `features/` pure ops + tools,
  `ui/` panels, `tools/` CLIs and benches, `tests/`.
- **Edit-mode buttons** (Vertex/Edge/Face/Shape/Curve/Layer) are `ui/mode_bar.gd` (`ModeBar`), a flat strip docked
  on top of the canvas host (the canvas column's first child, `editor_shell._build_draw_view`; user request,
  2026-10-04; it floated over the canvas before), in `ToolBar.button_group()`, built in `_init()`.
  `editor_shell._refresh_tool_ui` must call BOTH `_toolbar.set_active` and `_mode_bar.set_active`; hidden for
  SVG docs (`_apply_document_kind` then re-frames the canvas, the host height changed). `ToolBar.Btn` still
  holds mode ids. The strip holds seven modes: the six classic ones plus **Outline** (key 0, `EditTool.Mode.OUTLINE`,
  user request 2026-10-07; Curve's "cycle kind" is Shift+0). `OUTLINE.md`
- **View toggles** (grid/edges/seams/vertices/curve handles/tile/decimal grid) are `ui/view_options_panel.gd`
  (`ViewOptionsPanel`), a 4-column grid at the bottom of the left `ToolBar` (user request, 2026-10-03; it
  floated top-right before). `ToolBar` owns it (built in `_init()`), the shell reaches it via `view_options()`.
- **Outline mode** (user request, 2026-10-07; the toolbar toggle became a Mode-bar mode, key 0) is a SELECT-ONLY Edit mode: a
  press picks, a marquee boxes, nothing moves (`_nudge` and the arrange menu are inert); the **Outline page** edits what is
  selected and is open exactly while the mode is active (`editor_shell._sync_outline_mode`). The page is ONE page of the
  bottom `ContextDock` with two FACES titled "Outline" sharing a Shape | Layer switch in the title bar (`OutlineScopeSwitch`):
  the Shape face `ui/shape_outline_panel.gd` (`ShapeOutlinePanel`, a shape's live outline = a face outline; READ-ONLY until
  the selection has an outline, Add Outline starts one) and the Layer face `LayerOutlinePanel` (the active layer's Layer
  Outline, or with its Wrap switch the selection as one silhouette). Same fixed height, one visible at a time. **The switch
  is the mode's pick unit** (shapes | layers, `EditTool.unit()`; `ToolController.edit_mode()` answers the unit, `ui_edit_mode()`
  the mode); `editor_shell._outline_scope`. A normal exclusive page (`_close_op_pages`): another op page, the page's X or another
  Edit mode ends the mode. The Layer face keeps open after Apply / Cancel / Remove. `OUTLINE.md`, `SHAPE_OUTLINES.md`
- **SVG kind** — `documents/svg_*.gd`, `features/svg_*.gd`, `ui/svg_tree_panel.gd`, `features/bezier*.gd`.
  Read `SVG_ASSETS.md` first, and before changing `ExportBounds.compute`, `AtlasBoundarySampler.build`,
  `PolygonSdf`'s signatures or `editor_shell._apply_document_kind` (where the two kinds meet).
- **Headless render** — `AssetPreviewRenderer` runs Atlas Export's own bake (`features/atlas_bake.gd`
  `AtlasBake`, never a copy) and composites via `SdfComposite`, the ONE CPU mirror of the game shader
  (shared with `tools/sim_game_shader.gd`). This is how a change is *seen* without the EXE.
- **Bake math** — `PolygonSdf` per-point functions are the reference; `bake`/`bake_color` go through a
  per-bake `PolygonIndex` (never a per-texel walk of every polygon). `seam_masks` stops abutting shapes
  cracking at a shared seam; the colour page composites see-through fills. See `PREVIEW_CRISP_EDGES.md`.

# Standing invariants

Each is the short form; the full reasoning is in the doc named at the end.

**Cross-cutting patterns**
- **Every persisted document mutation is an undo step** (whole-doc snapshots, `features/history.gd`).
  `begin_change`+`end_change` for geometry/paint; `record_change` for caller-finalized metadata; neither
  for refusals, no-ops and app-only state. Live previews collapse via the rewind idiom
  (`RecolorSession.commit`). Anything that must not be undoable moves out of the document. `UNDO.md`
- **Check refusal BEFORE `begin_change()`** so a no-op never pushes a dead undo step.
- **Every toolbar action logs** (user rule, 2026-09-27): one compact `[tag]` line per action at
  baseline, id lists via `verbose_line`, in `DebugLog`'s notation — agent-facing, no prose. A new
  toolbar feature adds its lines and its row in `SESSION_LOG.md` "Toolbar coverage".
- **No legacy code** (user rule, 2026-09-27): when a format or rule changes, migrate the stored data
  (`library.svgartdb`, `projects/*.svgart`) once — close the editor first, back the store up — then
  delete the migration. Never convert on load, never fix old data lazily when an edit touches it, never
  keep a one-time tool after it has run. (The Outline merge and its one-term rename, 2026-10-06/07: the shortcut ids `layer_border`/`sel_stroke` became
  `layer_outline`/`sel_outline` and the sticky settings keys `stroke_default_*` became `outline_default_*` -- the user's own
  `settings.cfg` was renamed once by hand, no conversion in code; the old cell-valued `stroke_default_width_milli` /
  `line_default_width_milli` keys were dropped. FORMAT 57 renamed the Layer Border keys, 58 the face/Line `stroke_*` keys: the library
  was migrated once, no stored data used the latter.)
- **One pure `plan()` drives preview AND commit** (Subtract, Simplify, Fit, Mirror, Weld…) so they cannot
  drift. Whole-document previews run on a scratch clone; Subtract/Simplify use canvas ghosts.
- **One shared legality predicate per action**, used by both toolbar enablement and the op
  (`split_candidate_face`, `outline_candidate_faces`, `ShapeSubtract.refusal`,
  `LayerStore.can_set_parent` for the layer Move cascade, `TopologyOps.outline_add_targets`/`outline_remove_targets`,
  `OutlineExpand.targets`, `LayerOutline.refusal`). Outline mode itself has no gate: its per-action buttons carry
  the predicates. A target op's (`ShapeGrow.plan` / `hull_refusal` /
  `ShapeBridge.plan` via `TargetOps.plan`) drives the panel's report and Apply; its toolbar gate is coarse
  (mode + a selected shape, Bridge: `ShapeBridge.pair`), the reason is in the panel.
- **The Context dock** (user request, 2026-10-04): every contextual panel lives in ONE docked panel under the
  canvas (`ui/context_dock.gd`, `ContextDock`) -- never floating over the art, never hand-anchored. Two lanes:
  an operation PAGE (`ContextPage`: Filter, Subtract/Z, Simplify, Fit, the shared target-op `TargetPickPanel`,
  the Outline (Shape | Layer faces, one page), SVG Filter/Colors -- user-held, one at a time) over OPTIONS STRIPS (`ContextStrip`: Curve Kind, Dup
  Scale, Gradient Snap, the angle pickers -- tool-scoped, several at once). A page has a FIXED height (overflow
  scrolls inside its zone), so a report never resizes the canvas. The dock is pure layout and follows each
  panel's own `visible`; the shell stays the only coordinator: ops are mutually exclusive via
  `editor_shell._close_op_pages`, and each closer disarms its state only while its own page is visible. A new
  contextual panel extends `ContextPage`/`ContextStrip` and is adopted with `add_page`/`add_strip`. `CONTEXT_DOCK.md`
- **The main shape of an op is picked, never implied** (user rule, 2026-10-03): the Grow, Hull, Bridge and
  Subtract panels each have a Pick button; one canvas click (`CanvasView` face pick mode, never a Tool:
  `ToolController` would deselect on a miss) sets the green target, the selection is the other shapes, Esc
  disarms the pick then closes the panel. `TARGET_PICK.md`

**Topology**
- **Stray geometry**: `OrphanScan.scan` is the one definition (by endpoint PAIR, not edge id). Scanned on
  open + every model change, offered via an advisory dialog (Clear Up = one undo step), marked red in
  Vertex/Edge mode. `TOPOLOGY_OPS.md`
- **Compound shape** = primary + `FaceData.part_of` parts (never chained). `connected_component` jumps
  `part_of` — that alone makes it one shape everywhere. A new shape-unit cascade must handle `part_of`.
  Replacing parts → `TopologyOps.delete_parts`, never bare `delete_shape`.
  `COMPOUND_SHAPES.md`
- **The grid model has NO holes.** A holed region → `RegionBool.split_holes` into hole-free pieces of one
  compound, rebuilt exactly with `ExactSplit`. Pieces share seam points by POSITION (different ids): any
  vertex-editing feature moves twins together (`SeamTwins`). Never add a face that cuts another face.
  Subtract merges back pieces its cut left hole-free together (`CompoundMerge`). (The SVG kind keeps
  its own holes.) `COMPOUND_SHAPES.md`
- **Split / Hull** mint fresh vertices (results share no vertex/edge with anything) and never inherit
  name / side tags. `TOPOLOGY_OPS.md`
- **Mirror Shape** (`ShapeMirror`) picks its own axis (CUT / APEX / BEST_FIT), mirrors whole parts, mints
  images per vertex id (never `VertexStore.find_at`). `MIRROR.md`
- **Only three features place vertices below the 0.1 grid**: the outline generator (Layer Outline rings, selection
  silhouette and Expand to Shapes: 0.01), Subtract's exact junctions, Mirror's on-axis splits. A hand move never keeps one there: dragging/nudging a lone vertex lands
  it on the grid, a multi-vertex move stays rigid, smart-align matches only on-grid coordinates
  (user request, 2026-10-03). `MOVE_LANDING.md`
- **Never write `EdgeData.a`/`.b` or `FaceData.loop` directly** — use `EdgeStore.set_endpoints` /
  `FaceStore.set_loop`, or the pair/vertex indexes go stale. `CANVAS_PERFORMANCE.md`

**Paint and derived shapes**
- **Outline is a face property**, not geometry. `FaceOutline.resolve` (`resolve_open` for Lines,
  `resolve_many` for a compound's shared outline via `CompoundOutline.plan`) is the only implementation —
  canvas and bake both call it. A band's inner ring must travel as `PolygonSdf`'s per-shape `holes`. Its width is
  stored in grid cells but shown and defaulted in export px (`ToolContext.px_to_cells`), and a ROUND join's arcs are
  refined (`FaceOutline._detail`, the Layer Outline's own rule). `SHAPE_OUTLINES.md`, `OUTLINE.md`
- **A Line is a first-class open path** in `doc.lines` (5th store), never an `open` flag on `FaceData`.
  Always CENTER-outlined; draws/bakes above its own layer's faces, below higher layers. `LINES.md`
- **Layer Outline** is generated, never live-linked: one shape per separate piece of the
  layer's silhouette (a gap-split piece is one compound of touching parts); "Update Outline" regenerates
  them all from the `LayerData.outline` recipe (`OutlineRecipe`: rings, corners, gaps, …). ONE home: the
  Outline page's Layer face is the settings page of the dock on the ACTIVE layer (it follows the active layer; a row
  badge and the layer menu's one item enter Outline mode on that face, so does the mode's Layer switch),
  which edits a DRAFT and previews it as a canvas ghost — one pure
  `LayerOutline.plan` drives ghost AND Apply, a preview never touches the document. The same generator outlines a
  SELECTION as one silhouette (`OutlineSource` / `OutlineSilhouette`, Wrap = Selection) and backs Expand to Shapes
  (`OutlineExpand`): ordinary shapes, nothing remembered. `OUTLINE.md`. An empty layer is explained in
  the panel, and every outcome or refusal reaches the status line (`set_action_result`), never only a row flash.
  Chained booleans go through `RegionBool`, never `FaceOutline.difference`. `LAYER_OUTLINES.md`
- **A shape is ONE connected piece** (user rule, 2026-09-26): a compound's parts touch (the hole-free
  pieces of one split region) — never a compound of disjoint outlines. `COMPOUND_SHAPES.md`

**Asset kinds and conversion**
- **Kind is a FIELD** (`AssetDocument.kind`: `""` grid, `"svg"`), never a second document class. Export
  reads geometry in exactly two places (`ExportBounds.compute`, `AtlasBoundarySampler.build`); UI adapts
  only in `editor_shell._apply_document_kind`; `to_json` writes `kind`/`svg` only for SVG docs.
  `SVG_ASSETS.md`
- **An SVG asset's key ends with a hidden `_svg`** (user request, 2026-10-01): `AssetDocument.name` is the
  clean shown name (what the panel, Atlas Export and the game see), so it shares a name with its Copy-as-Grid
  twin. Mint, rename, duplicate and restore only through `AssetStore` + `SvgAssetKey`, never by gluing
  strings; numbers go BEFORE the suffix (`vic-2_svg`). `SVG_ASSETS.md`
- **SVG → grid runs one way, into a COPY** (its grid twin: `x_svg` → `x`), always via `SvgGridPipeline.run`. The
  conversion is FAITHFUL — only the 0.1 snap moves anything; never put a lossy step back (optimizing is
  the user's Simplify/Filter/Fit). One exception (user decision, 2026-09-27): a hole with no stroke of which
  nothing shows but sub-texel specks is filled. "Shows" means the hole less the opaque shapes painted
  above it (`SvgHoleCover`); no grid tool can fill a split hole later. One that shows a single opaque
  shape below is filled and its rim repainted in that colour above it (2026-09-28).
  Each separate piece of art → its own shape (a grid shape is one connected
  piece; only a holed piece's touching parts form a compound). Art scaled by a power of two to a 128-cell
  frame, `px_per_cell` compensates. `SVG_ASSETS.md`
- **Optimizing happens only on the grid copy** (user rule, 2026-09-28): the SVG kind has no
  Merge/Weld/Simplify — grid Simplify (sticky strength), Filter and Fit are the one place. The
  conversion's lossless pre-pass (`SvgPrepass`: degenerate + hidden shapes) is never an optimizer.
  `SIMPLIFY.md`
- **Deleting an asset moves it to the Recycle Bin** (user rule, 2026-09-28): the editor deletes only
  through `AssetStore.trash` (a blank, `AssetDocument.is_blank`, is dropped instead). Nothing in the bin
  is ever purged by time — every permanent delete takes two deliberate clicks. `asset_gen delete` stays
  permanent.
  `RECYCLE_BIN.md`
- **Generated assets land as uncategorized drafts** (`drafts/<family>/`); only `asset_gen promote` stamps
  game metadata. Critique → numbered rules in `ASSET_STYLE_GUIDE.md`; the skill file is never rewritten
  from feedback. The agent checks a rendered PNG, never the EXE. `ASSET_GENERATION.md`
- **Terrain reuses `tile_period`** (must be > 0; export skips a terrain asset without one). `TERRAINS.md`

**Canvas and performance** (`CANVAS_PERFORMANCE.md`; run the benches before/after)
- **Visibility is three predicates** — `TopologyOps.face_visible`/`edge_visible`/`vertex_visible` — for
  every pick, hover and box select. An edge bounding faces is visible only while one of its faces is.
- **The per-frame draw path stays linear**: no per-item store scans (`find_between`, `using_vertex` are
  indexed; sweeps use batched forms), viewport culling, a density floor on every grid overlay.
- **Face fills go through `_draw_face_polygon`** (cached triangles) — never `draw_colored_polygon` on a face.
  The fill chain is `FillTriangulator`, shared with Fit's ghost; a failed triangulation falls back to
  `SvgFlatten.planarize`; outlines trace `rings`, never the concatenated `pts`.
- **Retained layers**: five `_Layer` children; draw through `_ci`, never a bare `draw_*`. Art is recorded
  in world space and moved on pan/zoom. A setter whose state the art reads must call full `queue_redraw()`.
- **Bulk selection emits `changed` once**: never loop `_selection.add()` — use `select_sets` /
  `select_many` / `add_sets`. The Layers panel refresh is deferred (`_queue_layers_refresh`).

**Editing features**
- **Subtract**: the PICKED cutter (a whole shape, every part of a compound; need not be selected or in
  front, so the result is no longer render-invariant: user decision, 2026-10-03, reversing "front-most cuts")
  is cut from the selected shapes, flush and exact (`BoundaryStitch`). Subtract Z trims hidden overdraw using
  only opaque cutters and has no cutter. Never go back to an underlap. `SUBTRACT.md`
- **Simplify rewrites loops in place** (`set_loop`): survivors keep their vertex ids, nothing is minted.
  `CurveReduce` is grid-only; `claimed` never joins the cache key; strength = drift in export px. Seam
  pins count only faces drawn alike — a hidden face never pins a visible one. `SIMPLIFY.md`
- **Fit Canvas** plans on a scratch clone and Apply restores that snapshot; Layer Outlines are stripped and
  rebuilt; snap breakage is repaired on the 0.1 grid (`SnapRepair`), never a reason to refuse.
  `FIT_CANVAS.md`
- **Layers panel**: edit focus ≠ selection; a row click keeps the live Edit mode and selects that mode's
  handles of the picked rows (`PanelSelection.resolve`), forcing Shape/Layer only with no Edit mode live
  (user rule, 2026-09-29); a row lights for a face selected whole or a vertex/edge picked on its own, never
  for a neighbour that only shares a corner or side with a selected shape (`ShapeHighlight`, "Row highlight");
  the focus is the row's OWN shape (never its linked cluster) and also scopes the Edge/Curve wireframe, so
  only the picked shape draws handles (user rule, 2026-10-02, "Only the picked shape draws handles");
  Layer mode snaps by bbox against
  other layers; moving shapes = two ops (`move_shape_to_layer`, `move_selection_to_layer`) + one menu
  builder (`LayerMenu.populate`); moving a LAYER is its own cascading "Move" menu (To Root / Inside,
  `LayerMoveMenu`, one-level nesting cap kept); preview alpha is app-only. A right-click inside a 2+ multi-select
  offers only the actions that mean the same for every item, each one undo step; the rest stay
  single-row (evaluated table in `LAYERS_PANEL.md` "Multi-select context menus"). Each layer's block (row + its own
  shapes/tiles) sits on a full-width band one step lighter per nesting level (user request, 2026-10-07,
  `ThemeProvider.depth_band`, `LAYERS_PANEL.md` "Depth bands").
- **An outline is a badge, not a row** (the per-shape Border was retired into the Outline, 2026-10-06): an outlined
  shape's row/tile shows a badge with its width in px; Add / Remove Outline live on the shape's menu and the
  Outline page. `SHAPE_OUTLINES.md`
- **A generated Layer Outline shape has no Layers-panel row or tile** (user rule, 2026-10-07): `LayersPanel._refresh_layer_shapes`
  filters `layer_outline` primaries out of every list (rows, Grid tiles, numbering); the layer row's badge opens the Outline
  page's Layer face, which owns add / update / recolor / remove. The shapes stay ordinary and canvas-pickable. `LAYER_OUTLINES.md`
- **Alt+left press is always a marquee** (user rule, 2026-10-03): never a pick, move, handle grab or Face-mode
  fill, even over a shape — `EditTool._press` / `SvgSelectTool._press` check it first. `CURVES.md`
- **Canvas middle-click hides** (user rule, 2026-10-01): the shape/Line under the cursor + the selection,
  the eye's pointer twin (`CanvasHide`, one undo step); Alt+middle-click is the select + eyedrop (the old
  plain click); Curve mode's edge click still cycles the curve kind; **Outline mode's** plain middle-click is the layer climb
  instead (selects the shape's layer, again its parent -- user request 2026-10-07, `OUTLINE.md`). `LAYERS_PANEL.md`
- **Ctrl+click on a Layers eye solos** (user rule, 2026-10-01): keeps the clicked row + the multi-select it
  sits in (layers; shapes and Lines together) visible, hides everything else as one undo step, at the
  highest level that does it — `VisibilitySolo.plan` is the one rule; the eye tooltip says so. `LAYERS_PANEL.md`
- **Names**: full-path uniqueness via `TopologyOps.unique_child_name` (`NAME_UNIQUENESS.md`); directional
  duplicate naming and the parent-name pattern (`LAYERS_PANEL.md`).
- **Layers Grid view**: only shapes and Lines become tiles; rows are reused across refreshes (`_nodes`,
  wired once, reading current ids); every panel walk goes through `LayersPanel._items()`. Every picture
  is `ShapeThumbnail.Cache` art built by `ThumbnailScheduler`, never by a refresh. A new path-sampling
  input goes in `FaceSignature` (canvas + thumbnail key). `LAYERS_PANEL.md`

# Response rules

- Terse, no filler. One sentence when possible. No trailing summaries, no "Here's what I did" preambles.
- Code changes: show only the diff. Don't repeat the question.
