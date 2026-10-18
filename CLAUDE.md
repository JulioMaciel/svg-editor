# svg-editor

Standalone vector editor for the game art of *stronghold* (`C:/Users/User/Documents/Godot/stronghold` —
RimWorld-like, top-down 2D, grid/tile medieval-magic). Sibling of `C:/Users/User/Documents/Godot/godot-ide`
(same architecture, AI-driven workflow). Pure GDScript, Godot 4.7.1, GL Compatibility, dark mode only.

- Grid model: named layers → points → edges → faces. Vertices snap to the 0.1 grid (`snap_decimal`);
  edges straight or QUAD/CUBIC bezier (`CURVES.md`). Fill/outline paint, multi-selection.
- Every asset is an independent drawing (exact topology = source of truth), all stored in one file,
  `projects/library.svgartdb`.
- A shared SDF/colour atlas is baked into stronghold's assets folder on a MANUAL export only (status pill / Ctrl+E,
  `ATLAS_EXPORT.md`) -- no background bake, no `.svg` output. The editor never builds the game.

# Knowledge base

- `CLAUDE.md` — always loaded: rules, map, core invariants. **Keep lean**: an invariant is 1–3 lines plus
  a doc pointer; detail goes in a feature doc (spin a new one off when an entry grows).
- `TODO.md` — candidate features; not started until discussed.
- `.claude/docs/*.md` — per-feature deep dives. **Read the relevant one before touching that feature** — but
  never whole (several are 30–90 KB): `grep -n "^#"` it, read `## Standing decision` (the contract, always at
  the end or near the top), then only the section you need (offset/limit).
- `.claude/rules/testing.md` — test framework; auto-injected when editing `tests/**/*.gd`.

**RULE: never create external memory files** (`~/.claude/.../memory/`). All knowledge stays in-repo. A
decision that changes a standing rule → update CLAUDE.md or the feature doc in the same change.

| Doc | Covers |
|---|---|
| `ASSET_GENERATION` | `/make-asset`, `tools/asset_gen` CLI, headless render, draft→promote (taste: `ASSET_STYLE_GUIDE`) |
| `ASSET_STYLE_GUIDE` | Numbered taste rules for generated assets (`/make-asset`) |
| `ATLAS_EXPORT` | Batch atlas bake / pack / manifest |
| `CANVAS_PERFORMANCE` | Visibility predicates, linear draw path + indexes, bulk selection, face poly cache, retained layers |
| `COMPONENTS` | Components & Instances, Shape Components |
| `COMPOUND_SHAPES` | Primary + `part_of` parts (old files, Split; holes are rings now), seam twins, `CompoundMerge`, `CompoundOutline` |
| `CONTEXT_DOCK` | The bottom dock: `ContextDock`/`ContextPage`/`ContextStrip`, fixed-height rule, canvas-resize policy, docked Mode bar |
| `CREATURE_COLOR_VARIANTS` | MultiMesh `DynamicAssets`, baked colour variants |
| `CURVES` | QUAD/CUBIC offset model, Curve-mode gestures, Curve panel |
| `FILTER` | Grid Filter panel |
| `FIT_CANVAS` | Fit button: whole-asset resize to a power-of-two frame |
| `FOCUS_BENCH` | Focus Bench: Before/After workspace stepping through similarity clusters, tabs for Select / Simplify / Hull / Grow / Bridge / Subtract / Outline, `FocusOrder` / `FocusOps` / `FocusSession` |
| `GAME_ASSET_CLASSES` | Codegen of `StaticAssets` / `DynamicAssets` |
| `GRADIENTS` | Per-face fill gradients, `GradientSnapPanel` |
| `HAND_PAINTED_TEXTURES` | Per-face node-graph pattern baked into the atlas |
| `HOLES` | Holes as rings on a face (`FaceData.holes`, `rings()`), the ring cascades, `holed_refusal`; Make / Release Hole (grid + SVG, toolbar / menus / badge), the producers (SvgToGrid, Subtract, Layer Outline) |
| `INFINITE_CANVAS` | Freeform grid, export-time auto-sizing |
| `LAYERS_PANEL` | Naming, edit focus vs selection, row highlight, Layer-mode snap, move-to-layer / "Move" cascade, sub-layer Z, preview alpha, `CanvasHide`, `VisibilitySolo`, Grid view, depth bands |
| `LAYER_OUTLINES` | Layer Outline from an `OutlineRecipe`, the Outline page's Layer face, ghost preview (`OutlineSession`), `RegionBool`, `CrackSeal` (Cracks rule) |
| `LINES` | `doc.lines` open paths, `FaceOutline.resolve_open`, Close/Open Path |
| `MIRROR` | Mirror Shape (auto axis, whole parts) |
| `MOVE_LANDING` | Hand moves land on the 0.1 grid (`MoveLanding`) |
| `NAME_UNIQUENESS` | Full-path unique names (`_2`, `_3` suffixes) |
| `OUTLINE` | Umbrella of shape outline + Layer Outline: glossary, Outline page (Shape \| Layer faces), `OutlineSource`/`OutlineMint`, Expand to Shapes, Wrap = Selection |
| `PREVIEW_CRISP_EDGES` | Analytic-SDF edges; bake math (`PolygonSdf`, `PolygonIndex`, `seam_masks`, colour compositing) |
| `RASTER_TRACE` | Trace Image: a picture traced in-app (quantize, stacked contours, ring fit) into a `traced_svg` + `traced` pair; the full-canvas-panel Trace workspace (New → Trace Image…), worker job, knobs |
| `RECYCLE_BIN` | Deleted assets kept in `library.svgartdb`'s `recycle_bin` (`AssetStore.trash`/`restore`), bin popup |
| `REFERENCE_IMAGE` | Reference image: scale row, Move, Crop, Origin |
| `SESSION_LOG` | `DebugLog` `_logs/session_*.log`, `[dbg:<tag>]`, "Verbose log", "Toolbar coverage", `SelectionReport`, `[err]` engine errors, the `tools/log.ps1` reader (read a log with it, never whole) |
| `SHAPE_OUTLINES` | Face Outline property, `FaceOutline.resolve`, Outline page's Shape face |
| `SHELL_CONTROLLERS` | The controllers split out of `editor_shell` (`main/controllers/`): the contract, hook order, where each feature lives |
| `SIMPLIFY` | Simplify Shapes (the one optimizer), `CurveReduce`, `ShapeSimplify.Cache`, sticky strength |
| `SUBTRACT` | Subtract / Subtract Z, exact `BoundaryStitch`, the picked cutter |
| `SVG_ASSETS` | Second asset kind (`kind == "svg"`): model, parser, flatten, tools, `SvgToGrid`, `SvgAssetKey` |
| `TARGET_PICK` | Main shape of an op picked on the canvas: `TargetPick`, `TargetOps`, pick mode, Esc rules, adoption by Grow/Hull/Bridge/Subtract |
| `TERRAINS` | `terrain` category, seam-wrapped tiles |
| `TEXTURES` | Procedural node-graph marker-colour shader |
| `TOPOLOGY_OPS` | Orphan scan, Split, Hull, Bridge, Grow (shared sticky "also delete") |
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

# Pipeline — once per FINISHED change (a batch of related edits, not each micro-edit): parse check → tests → build EXE

**`tools\ship.ps1` (skill `/ship`) runs the whole pipeline in ONE call** (`-Filter x` iterate; default = parse + whole suite + build; `-SkipBuild`;
`-Message ... -Add <paths>` commits exactly those paths on green). The raw commands:

```powershell
C:\Users\User\Documents\Godot\exe\Godot_v4.7.1-stable_win64.exe --headless --editor --quit   # parse check
tests\run_tests.ps1               # whole suite (terse: failures + summary; -Full prints every PASS + stderr)
tests\run_tests.ps1 topology      # suites whose path contains "topology" — use while iterating
build_exe.ps1                     # release -> build\svg-editor.exe (PCK embedded); -Debug keeps console
```

- **Parse check can exit 0 WITH errors — read stderr.** It also refreshes
  `.godot/global_script_class_cache.cfg` after a new `class_name` (needed before tests load it).
- **Tests**: add tests with every change (feature → extend its `<source>_test.gd`; bug → regression test
  first). Not done until green; iterate with a filtered suite, run the whole suite once before the build.
  A scene whose root script fails to parse **hangs** the runner.
- **Build** only when parse + tests are green (else say the EXE was not built); report path + size. Skip only
  for changes that cannot affect the app (`*.md`, `tests/`). The user tests the EXE, rarely opens Godot.
- **Never launch `build\svg-editor.exe`** or any visual smoke test unless asked — it steals focus.
- **Baking tests cap output at 128x128** (user rule): pass `max_side = 128` to
  `AssetPreviewRenderer.render`/`bake`. A full-size unfitted render is ~10k px and takes minutes.

# Token cost (user request, 2026-10-07; every tool result is re-read on every later turn)

- Batch independent reads/greps/edits into ONE message; never re-Read a file after editing it.
- **Locating code costs the most** (exploration runs were ~40% of cache reads): if answering needs more than ~3 greps/reads,
  delegate to the `locate` agent (`.claude/agents/locate.md`, Sonnet, returns `path:line` ranges only), then Read just those ranges.
- **Symbol lookups** (definition / references / symbols in `.gd`): use the `LSP` tool before grepping. It is the project plugin
  `.claude/skills/godot-lsp` (`bridge.js` = stdio bridge to a headless Godot editor's LSP, started on the first `.gd` access, killed with
  the session, log `build/lsp_bridge.log`; `node .claude/skills/godot-lsp/smoke.js` to check). Diagnostics are off. Grep if it is unavailable.
- Big files (`ui/canvas_view.gd`, `ui/layers_panel.gd`, `main/editor_shell.gd`, `ui/canvas/canvas_poly_cache.gd`, the big
  `tests/unit/*_test.gd`, `.claude/docs/*.md`): `grep -n "func name"` then read a range. A `PreToolUse` hook
  (`.claude/hooks/read_guard.js`) denies a whole-file Read of a .gd/.md over 40 KB.
- Keep outputs small (`head`, filtered test suites). Suggest `/clear` between features: all knowledge is in-repo.

# Architecture map

- `main/editor_shell.gd` — sole coordinator. Feature logic lives in `main/controllers/*_controller.gd` Nodes (`SHELL_CONTROLLERS.md`); the shell builds, wires and fans out. `core/` — `Settings` autoload + `SettingsKeys`; `DebugLog`
  (`SESSION_LOG.md`); `Autosaver` (debounced dirty flag, one per persisted thing; a flush returning `false`
  retries). Session = last `.svgart` path in Settings. `documents/` model, `features/` pure ops + tools,
  `ui/` panels, `tools/` CLIs and benches, `tests/`.
- **Split-out helpers** (each a file of its own; `grep -n "^func "` the file, not the old monolith):
  `TopologyOps` keeps the core (snap, vertex create/connect, add/close shape, Line↔face conversion); its other families are
  `features/{z_order_ops,curve_edge_ops,outline_targets,hull_ops,vertex_edge_ops,shape_naming,layer_edit_ops,scale_ops,shape_visibility,topology_delete,compound_ops,topology_queries,transform_ops,fill_loop}.gd`
  (`ZOrderOps`, `CurveEdgeOps`, `OutlineTargets`, `HullOps`, `VertexEdgeOps`, `ShapeNaming`, `LayerEditOps`, `ScaleOps`, `ShapeVisibility`, `TopologyDelete`, `CompoundOps`, `TopologyQueries`, `TransformOps`, `FillLoop`).
  `EditTool` keeps lifecycle, hover, dispatch, the move gesture and pick; the rest is `EdgeChainSelect`, `EditMarquee` (statics), `MoveAlign` (`_align`) and
  `CurveHandleGesture` (`edit.curve`), friends built `new(tool)`. `SvgSource` reads SVG markup off the clipboard / a file.
  `CanvasView` delegates to `ui/canvas/`, each helper a var on the view: `CanvasCamera` `_cam`, `CanvasPreviews` `previews`, `CanvasGhosts` `ghosts`,
  `CanvasPolyCache` `_polys`, `CanvasGuides` `guides`, `CanvasEditScope` `scope`, `CanvasHighlights` `highlights`, `CanvasInput` `input` (`_gui_input` forwards), `CanvasSvgPainter`
  `svg_paint`, `CanvasBackdropPainter` / `CanvasFacePainter` (painters drawing through the view's `_ci`) and the `CanvasDraw` statics. `LayersPanel` delegates to `ui/layers/`
  (`LayerRow`/`LayerShapeRow`/`LayerLineRow`/`LayersBoxOverlay`; friends built `new(panel)` that emit the panel's signals: the menus `LayersShapeMenu`/`LayersLayerMenu`/`LayersLineMenu`,
  `LayersSelection` `sel`, `LayersKeyNav` `nav`, `LayersBoxSelect`, `LayersVisibility`, `LayersThumbs`, `LayersHoverCard`, `LayersFilter`, `LayerRowPool`; statics `LayersIdentity`).
  The shell keeps hubs + wiring; its friends (`main/shell_*.gd`, built `new(shell)`): `ShellLayout` (widget tree), `ShellViewPrefs`, `ShellSvgImport`, `ShellDispatch`,
  `ShellToolRouter`; plus `SettingsController` + the pure `UiStateFilter`.
- **Edit-mode buttons** (Vertex/Edge/Face/Shape/Curve/Layer/**Outline**, key 0) are `ui/mode_bar.gd` (`ModeBar`), a flat strip docked
  on top of the canvas host, in `ToolBar.button_group()`, built in `_init()`. `editor_shell._refresh_tool_ui` must call BOTH
  `_toolbar.set_active` and `_mode_bar.set_active`; hidden for SVG docs (`_apply_document_kind` re-frames the canvas).
  `ToolBar.Btn` still holds mode ids. `CONTEXT_DOCK.md`, `OUTLINE.md`
- **View toggles** (grid/edges/seams/vertices/curve handles/tile/decimal grid) are `ui/view_options_panel.gd`
  (`ViewOptionsPanel`), a 4-column grid at the bottom of the left `ToolBar` (built in `_init()`; the shell reaches it via `view_options()`).
- **Outline mode** is a SELECT-ONLY Edit mode (a press picks, a marquee boxes, nothing moves); the **Outline page** (Shape | Layer faces
  sharing one switch = the mode's pick unit, `EditTool.unit()`) is open exactly while the mode is active (`OutlineController.sync_mode`,
  `OutlineController.scope`); a normal exclusive page (`_close_op_pages`). `OUTLINE.md`, `SHAPE_OUTLINES.md`
- **SVG kind** — `documents/svg_*.gd`, `features/svg_*.gd`, `ui/svg_tree_panel.gd`, `features/bezier*.gd`.
  Read `SVG_ASSETS.md` first, and before changing `ExportBounds.compute`, `AtlasBoundarySampler.build`,
  `PolygonSdf`'s signatures or `editor_shell._apply_document_kind` (where the two kinds meet).
- **Headless render** — `AssetPreviewRenderer` runs Atlas Export's own bake (`features/atlas_bake.gd`
  `AtlasBake`, never a copy) and composites via `SdfComposite`, the ONE CPU mirror of the game shader
  (shared with `tools/sim_game_shader.gd`). This is how a change is *seen* without the EXE.
- **Bake math** — `PolygonSdf` per-point functions are the reference; `bake`/`bake_color` go through a
  per-bake `PolygonIndex` (never a per-texel walk of every polygon). `seam_masks` stops abutting shapes
  cracking at a shared seam; the colour page composites see-through fills. `PREVIEW_CRISP_EDGES.md`

# Standing invariants (short form; the full reasoning is in the doc named at the end)

**Cross-cutting patterns**
- **Every persisted document mutation is an undo step** (whole-doc snapshots, `features/history.gd`).
  `begin_change`+`end_change` for geometry/paint; `record_change` for caller-finalized metadata; neither
  for refusals, no-ops and app-only state. Live previews collapse via the rewind idiom
  (`RecolorSession.commit`). `UNDO.md`
- **Check refusal BEFORE `begin_change()`** so a no-op never pushes a dead undo step.
- **The status line is the one outcome channel** (user request, 2026-10-18): every command reports what it did through
  `StatusBar.set_action_result`; a refusal or failure goes through `set_action_error` (a controller's `status_refusal`
  signal -- warning colour, held longer) so a no-op never looks like a success. Undo / Redo name their step. A save
  that fails says so there and retries on its own (`Autosaver.retry_failed`).
- **Dock fields give the keyboard back** (2026-10-18): `FocusHandback` (Enter / Esc / slider release; a canvas press
  too) so mode digits, WASD and Del work right after editing a field. New fields are covered automatically.
- **Per-asset session memory + busy feedback** (2026-10-18): switching assets keeps the outgoing one's undo / selection / mode / camera for the
  session (`AssetSessions`, content-checked; `UNDO.md`). A synchronous op that can freeze the UI wraps its `apply` in `ShellBusy.run`.
  New destructive/slow ops pass a label to `begin_change(label)`. `CONTEXT_DOCK.md`
- **Defensive floor** (2026-10-18): every persisted write goes through `AtomicFile.write_text` (tmp + swap, library keeps `.bak`); a boot that
  cannot read the library quarantines it (`AssetStoreIO.open_recovering`) and never overwrites it; loaded scalars are clamped
  (`AssetDocument.from_json`); per-frame grid/guide drawing is bounded by `CanvasGridSpan`; any new walk over user links (parent ids,
  containers) carries a step cap or visited set; a long synchronous op is announced by `ShellBusy.run`/`run_sized` ("Processing" pill). `CONTEXT_DOCK.md`, `SESSION_LOG.md`
- **Every toolbar action logs** (user rule, 2026-09-27): one compact `[tag]` line per action at baseline, id
  lists via `verbose_line`, `DebugLog` notation, agent-facing, no prose. A new toolbar feature adds its lines
  and its row in `SESSION_LOG.md` "Toolbar coverage".
- **No legacy code** (user rule, 2026-09-27): when a format or rule changes, migrate the stored data
  (`library.svgartdb`, `projects/*.svgart`) once — close the editor first, back the store up — then delete
  the migration. Never convert on load, never fix old data lazily, never keep a one-time tool after it ran
  (history of the Outline rename: `OUTLINE.md`).
- **One pure `plan()` drives preview AND commit** (Subtract, Simplify, Fit, Mirror, Weld…) so they cannot
  drift. Whole-document previews run on a scratch clone; Subtract/Simplify use canvas ghosts.
- **One shared legality predicate per action**, used by both toolbar enablement and the op
  (`VertexEdgeOps.split_candidate_face`, `ShapeSubtract.refusal`, `LayerStore.can_set_parent`, `LayerOutline.refusal`,
  `OutlineTargets.outline_add_targets`, `OutlineExpand.targets`…). Target ops (Grow/Hull/Bridge) plan through
  `TargetOps.plan`; their toolbar gate is coarse, the reason is in the panel. Outline mode has no gate.
- **The Context dock** (user request, 2026-10-04): every contextual panel lives in ONE docked panel under the
  canvas (`ui/context_dock.gd`) — never floating over the art, never hand-anchored. An operation PAGE
  (`ContextPage`, one at a time, FIXED height) over OPTIONS STRIPS (`ContextStrip`, several at once). Ops are
  mutually exclusive via `editor_shell._close_op_pages`; a new panel extends `ContextPage`/`ContextStrip`
  and is adopted with `add_page`/`add_strip`. `CONTEXT_DOCK.md`
- **The main shape of an op is picked, never implied** (user rule, 2026-10-03): Grow, Hull, Bridge and Subtract each
  have a Pick button; one canvas click (`CanvasView` face pick mode, never a Tool) sets the green target, the
  selection is the other shapes, Esc disarms the pick then closes the panel. `TARGET_PICK.md`

**Topology**
- **Stray geometry**: `OrphanScan.scan` is the one definition (by endpoint PAIR, not edge id). Scanned on
  open + every model change, red in Vertex/Edge mode (no prompt; `clear` is the SvgToGrid safety net). `TOPOLOGY_OPS.md`
- **Compound shape** = primary + `FaceData.part_of` parts (never chained). `connected_component` jumps
  `part_of`. A new shape-unit cascade must handle `part_of`. Replacing parts → `CompoundOps.delete_parts`,
  never bare `TopologyDelete.delete_shape`. `COMPOUND_SHAPES.md`
- **Holes are rings on the face** (user decision, 2026-10-10): `FaceData.holes` beside `loop`, written only via
  `set_loop`/`set_holes`/`set_ring`; walk `rings()` when an answer depends on every boundary; ops that cannot keep
  holes refuse via `holed_refusal`; role from slot, never winding; never add a face that cuts another. Compounds stay
  for Split / old files (seam twins move together, `SeamTwins`; `CompoundMerge`). `HOLES.md`, `COMPOUND_SHAPES.md`
- **Split / Hull** mint fresh vertices and never inherit name / side tags. `TOPOLOGY_OPS.md`
- **Mirror Shape** (`ShapeMirror`) picks its own axis, mirrors whole parts, mints images per vertex id. `MIRROR.md`
- **Only three features place vertices below the 0.1 grid**: the outline generator (0.01), Subtract's exact
  junctions, Mirror's on-axis splits. A hand move never keeps one there: a lone vertex lands on the grid, a
  multi-vertex move stays rigid, smart-align matches only on-grid coordinates (2026-10-03). `MOVE_LANDING.md`
- **Never write `EdgeData.a`/`.b` or `FaceData.loop`/`.holes` directly** — use `EdgeStore.set_endpoints` /
  `FaceStore.set_loop`/`set_holes`/`set_ring`, or the pair/vertex indexes go stale. A face's boundary is `rings()`
  (outer + holes); walk it whenever an answer depends on every boundary. `CANVAS_PERFORMANCE.md`, `HOLES.md`

**Paint and derived shapes**
- **Outline is a face property**, not geometry. `FaceOutline.resolve` (`resolve_open` for Lines, `resolve_many`
  for a compound via `CompoundOutline.plan`) is the only implementation — canvas and bake both call it. A
  band's inner ring travels as `PolygonSdf`'s per-shape `holes`. Width is stored, shown and defaulted in grid cells ("units", never export px: an asset rescale carries it);
  ROUND-join arcs are refined (`FaceOutline._detail`). `SHAPE_OUTLINES.md`, `OUTLINE.md`
- **A Line is a first-class open path** in `doc.lines` (5th store), never an `open` flag on `FaceData`.
  Always CENTER-outlined; draws/bakes above its own layer's faces. `LINES.md`
- **Layer Outline** is generated, never live-linked: one shape per separate piece of the layer's silhouette
  (a kept gap = a hole ring of that shape; the recipe's Band option mints each ring as a face whose holes are the art
  it wraps); "Update Outline" regenerates from the `LayerData.outline`
  recipe (`OutlineRecipe`). Home: the Outline page's Layer face (follows the active layer; a draft previewed as a
  canvas ghost — one pure `LayerOutline.plan` drives ghost AND Apply). The same generator outlines a SELECTION
  (`OutlineSource`/`OutlineSilhouette`, Wrap = Selection) and backs Expand to Shapes (`OutlineExpand`). Every
  outcome or refusal reaches the status line (`set_action_result`). Chained booleans go through `RegionBool`,
  never `FaceOutline.difference`. `LAYER_OUTLINES.md`, `OUTLINE.md`
- **A shape is ONE connected piece** (user rule, 2026-09-26): a compound's parts touch — never a compound of
  disjoint outlines. `COMPOUND_SHAPES.md`

**Asset kinds and conversion**
- **Kind is a FIELD** (`AssetDocument.kind`: `""` grid, `"svg"`), never a second document class. Export
  reads geometry in exactly two places (`ExportBounds.compute`, `AtlasBoundarySampler.build`); UI adapts
  only in `editor_shell._apply_document_kind`; `to_json` writes `kind`/`svg` only for SVG docs. `SVG_ASSETS.md`
- **An SVG asset's key ends with a hidden `_svg`** (user request, 2026-10-01): `AssetDocument.name` is the clean
  shown name. Mint, rename, duplicate, restore only through `AssetStore` + `SvgAssetKey`; numbers go BEFORE
  the suffix (`vic-2_svg`). `SVG_ASSETS.md`
- **SVG → grid runs one way, into a COPY** (`x_svg` → `x`), always via `SvgGridPipeline.run`. FAITHFUL — only the
  0.1 snap moves anything, and a hole the 0.1 grid cannot hold is dropped; every other hole is kept as a ring of its
  face (`HOLES.md`). Never put a lossy step back. Each separate piece of art → its own shape. Art scaled by a power of
  two to a 128-cell frame (Paste SVG into an OPEN grid asset converts the same way at that asset's own scale, onto
  its active layer). `SVG_ASSETS.md`
- **Raster trace is lossy and runs BEFORE `SvgGridPipeline`** (user request, 2026-10-11): "+ New" → Trace Image… (or Ctrl+Alt+V with
  an image and no SVG text) opens the Trace workspace — a child of `_canvas_panel` that COVERS the whole canvas panel until Accept /
  Cancel (never a dock page; `_close_op_pages` never closes it; it owns the keyboard). Accept stores the traced tree as `traced_svg`
  beside its grid twin `traced`. Stacked pixel-exact layers (no Cutouts); one pure `TraceImageController.run_job` drives preview AND
  asset. Never trace inside the pipeline or in `/make-asset`. `RASTER_TRACE.md`
- **Optimizing happens only on the grid copy** (user rule, 2026-09-28): the SVG kind has no Merge/Weld/Simplify;
  grid Simplify / Filter / Fit are the one place. Nothing runs before `SvgToGrid` (no pre-pass since 2026-10-11). `SIMPLIFY.md`
- **Deleting an asset moves it to the Recycle Bin** (user rule, 2026-09-28): only through `AssetStore.trash`
  (a blank is dropped). Nothing in the bin is purged by time — every permanent delete takes two deliberate
  clicks. `asset_gen delete` stays permanent. `RECYCLE_BIN.md`
- **Generated assets land as uncategorized drafts** (`drafts/<family>/`); only `asset_gen promote` stamps game
  metadata. Critique → numbered rules in `ASSET_STYLE_GUIDE.md`; the skill file is never rewritten from
  feedback. The agent checks a rendered PNG, never the EXE. `ASSET_GENERATION.md`
- **Terrain reuses `tile_period`** (must be > 0; export skips a terrain asset without one). `TERRAINS.md`

**Canvas and performance** (`CANVAS_PERFORMANCE.md`; run the benches before/after)
- **Visibility is three predicates** — `ShapeVisibility.face_visible`/`edge_visible`/`vertex_visible` — for every
  pick, hover and box select. An edge bounding faces is visible only while one of its faces is.
- **The per-frame draw path stays linear**: no per-item store scans (`find_between`, `using_vertex` are
  indexed), viewport culling, a density floor on every grid overlay.
- **Face fills go through `CanvasDraw.face_polygon`** (cached triangles) — never `draw_colored_polygon` on a face.
  Fill chain = `FillTriangulator`; a failed triangulation falls back to `SvgFlatten.planarize`; outlines trace `rings`.
- **Retained layers**: five `_Layer` children; draw through `_ci`, never a bare `draw_*`. Art is recorded in
  world space and moved on pan/zoom. A setter whose state the art reads must call full `queue_redraw()`.
- **Bulk selection emits `changed` once**: never loop `_selection.add()` — use `select_sets` / `select_many` /
  `add_sets`. The Layers panel refresh is deferred (`_queue_layers_refresh`).

**Editing features**
- **Focus Bench** (user request, 2026-10-13): a workspace over the canvas panel (like Trace) that walks similarity clusters; the After pane previews on a scratch clone, Accept runs the SAME `FocusOps.plan` + `apply` on the live doc as ONE undo step (refusal = none); closed by every document switch. `FOCUS_BENCH.md`
- **Subtract**: the PICKED cutter (a whole shape; need not be selected or in front — 2026-10-03) is cut from
  the selected shapes, flush and exact (`BoundaryStitch`). Subtract Z trims hidden overdraw with opaque
  cutters only. Never go back to an underlap. `SUBTRACT.md`
- **Simplify rewrites rings in place** (`set_loop`/`set_ring`, a holed face ring by ring): survivors keep their vertex ids,
  nothing is minted. `CurveReduce` is grid-only; strength = drift in export px. `SIMPLIFY.md`
- **Fit Canvas** plans on a scratch clone and Apply restores that snapshot; Layer Outlines are stripped and
  rebuilt; snap breakage is repaired on the 0.1 grid (`SnapRepair`). `FIT_CANVAS.md`
- **Layers panel** (`LAYERS_PANEL.md`): edit focus ≠ selection; a row click keeps the live Edit mode and selects that
  mode's handles (`PanelSelection.resolve`), forcing Shape/Layer only with no Edit mode (2026-09-29); a row lights
  only for a face selected whole or a vertex/edge picked on its own (`ShapeHighlight`); the focus is the row's OWN
  shape and scopes the Edge/Curve wireframe (2026-10-02); Layer mode snaps by bbox; moving shapes = two ops +
  `LayerMenu.populate`; moving a LAYER = the cascading "Move" menu (`LayerMoveMenu`); a right-click in a 2+
  multi-select offers only actions that mean the same for every item; depth bands (`ThemeProvider.depth_band`).
- **An outline is a badge, not a row**: an outlined shape's row/tile shows a badge with its width in units; Add /
  Remove Outline live on the shape's menu and the Outline page. `SHAPE_OUTLINES.md`
- **A generated Layer Outline shape has no Layers-panel row or tile** (user rule, 2026-10-07):
  `LayersPanel._refresh_layer_shapes` filters `layer_outline` primaries out; the layer row's badge opens the
  Outline page's Layer face. The shapes stay ordinary and canvas-pickable. `LAYER_OUTLINES.md`
- **Alt+left press is always a marquee** (user rule, 2026-10-03): never a pick, move, handle grab or Face-mode
  fill — `EditTool._press` / `SvgSelectTool._press` check it first. `CURVES.md`
- **Canvas middle-click hides** (user rule, 2026-10-01): the shape/Line under the cursor + the selection
  (`CanvasHide`, one undo step); Alt+middle-click = select + eyedrop; Curve mode's edge click cycles the curve
  kind; Outline mode's plain middle-click climbs to the layer / its parent (2026-10-07). `LAYERS_PANEL.md`
- **Ctrl+click on a Layers eye solos** (user rule, 2026-10-01): `VisibilitySolo.plan` is the one rule, one undo step. `LAYERS_PANEL.md`
- **Names**: full-path uniqueness via `ShapeNaming.unique_child_name` (`NAME_UNIQUENESS.md`); directional
  duplicate naming and the parent-name pattern (`LAYERS_PANEL.md`).
- **Layers Grid view**: only shapes and Lines become tiles; rows are reused across refreshes; every panel walk
  goes through `LayersPanel._items()`; every picture is `ShapeThumbnail.Cache` art built by
  `ThumbnailScheduler`, never by a refresh. A new path-sampling input goes in `FaceSignature`. `LAYERS_PANEL.md`

# Response rules

- Terse, no filler. One sentence when possible. No trailing summaries, no "Here's what I did" preambles.
- Code changes: show only the diff. Don't repeat the question.
