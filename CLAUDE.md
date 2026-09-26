# This Godot Project — `svg-editor`

Standalone **vector SVG editor** for **game art assets**, *stronghold* game (`C:/Users/User/Documents/Godot/stronghold`) — rimworld-like, top-down 2D, grid/tile medieval-magic game. Sibling tool to IDE at `C:/Users/User/Documents/Godot/godot-ide`, same architecture + AI-driven workflow.

Phase-1 scope: **named layers, vector paint (fill/stroke colors), multi-selection**, **points → edges → faces** vector model. **Integer-grid vertices**; edges may be straight or **bowed (quadratic/cubic bezier)** via fractional control-point offsets — see `.claude/docs/CURVES.md`. Native, exclusively **dark mode**.

Every asset is an independent drawing (source of truth — exact topology), persisted together in one
single-file store (see Standing decisions "Single-file asset store") rather than one file each.
Export is autonomous: every edit auto-bakes a shared SDF/color atlas straight into stronghold's
assets folder (see Standing decisions "Atlas Export") — no manual export step, no flat `.svg` files.
Editor never builds the game — only produces assets.

---

# Knowledge base layout (read this first)

Project knowledge split across in-repo, version-controlled files:

- **`CLAUDE.md`** (this file) — always-loaded durable context: rules, architecture map, gotchas, standing decisions for **core** editing (topology, tools, mirror, curves) and generic architecture patterns. Keep lean.
- **`TODO.md`** — forward-looking candidate features (not started till explicitly discussed).
- **Per-feature deep-dive docs, in `.claude/docs/`** — for one big, fairly isolated feature whose
  full design/discussion/in-progress notes would otherwise bloat this always-loaded file. This file
  keeps only a one-line pointer into Architecture map + Standing decisions; **read on demand**, only
  when working on that feature. Current ones: `TEXTURES.md` (procedural node-graph marker-color
  shader), `BORDER_SHAPES.md` (Border — a live-linked, one-per-shape outward-offset face painted
  behind its parent, added via the Layers panel's "Add Border" — replaced the old Outline Styles
  system entirely, see `documents/asset_document.gd`'s `FORMAT_VERSION` 41 history comment for the
  full removal record),
  `GRADIENTS.md` (per-face fill gradients — the old per-edge stroke-gradient half was removed
  alongside Outline styles, see the same `FORMAT_VERSION` 41 history), `ATLAS_EXPORT.md` (batch atlas baking),
  `PREVIEW_CRISP_EDGES.md` (the analytic-SDF edge reconstruction technique backing Atlas Export's
  bake step),
  `FIT_CANVAS.md` (the toolbar's Fit button — replaced the wheel-driven Scale outright, 2026-09-20 —
  resizes the WHOLE asset onto a smaller power-of-two cell frame (8/16/32/64...), simplifying first at a
  tolerance derived from the target frame's baked texel size, previewed live as an exclusive whole-asset
  canvas ghost and committed as one undo step; planned on a scratch clone whose snapshot Apply restores,
  a frame search that MEASURES `ExportBounds` rather than predicting it, a complete whole-document scale
  (strokes, instance anchors, reference rect), Layer Borders stripped and rebuilt, the fifth top-left
  overlay — see Standing decisions "Fit Canvas resizes the whole asset..."),
  `SCALE.md` (the removed wheel-driven Scale's history and design discussion — still the reasoning
  behind `px_per_cell` compensation — plus the unrelated Reference-image scale/move/crop buttons),
  `INFINITE_CANVAS.md`
  (freeform grid + export-time auto-sizing), `HAND_PAINTED_TEXTURES.md` (per-face node-graph pattern
  id-link + tint, reusing `TEXTURES.md`'s authoring engine but baked into the atlas export instead of
  a runtime shader), `SESSION_LOG.md` (`DebugLog`'s per-launch `_logs/session_*.log`
  action trail for AI bug analysis — compact `[area] message` lines + coalesced `>> ctx` context
  lines, the workflow for adding/retiring temporary `[dbg:<tag>]` diagnostic lines, and the opt-in
  "Verbose log" StatusBar toggle for a recurring bug hunt — check whether the user has that on
  before reaching for a throwaway `[dbg:tag]` line),
  `VERTEX_COLORS.md` (explicit per-vertex color overrides that auto-interpolate across a face's own
  corners, mesh-vertex-color style — see Standing decisions "Vertex/edge color paint"),
  `GAME_ASSET_CLASSES.md` (Atlas Export's codegen of `StaticAssets`/`DynamicAssets` — ready-to-use
  GDScript render classes written into the export target dir alongside the atlas pages/manifest),
  `CREATURE_COLOR_VARIANTS.md` (`DynamicAssets` is MultiMesh-batched, not per-node — see its own
  Standing decision — enabling zero-runtime-cost baked skin-tone/color variants per creature family,
  plus per-instance shader uniforms documented there as a considered-not-implemented alternative),
  `COMPONENTS.md` (Components & Instances — reusable, live-synced layer/sub-layer trees, added via
  the Layers panel's "Make Component"/"Add Instance" — the Border precedent's live-resync idea
  extended from one derived face to a whole cloned tree with a persisted id map; an instance can be
  offset/flipped and, once unlocked, recolored independently, but never re-textured — also covers
  Shape Components, the same idea scoped to a single shape and restricted to same-layer instancing
  only),
  `TERRAINS.md` (the `terrain` render category — seamless square-tileable ground fills for a huge
  tile-grid map; reuses `tile_period` outright rather than a parallel field, adds seam-wrapped
  baking + a wrap-mode atlas gutter so a patch has no visible seam, and a game-side
  `TerrainAssets.Renderer.fill(region, cell_size)` that clips partial edge tiles by cropping both
  mesh and UV proportionally — terrain-to-terrain transitions/autotiling deliberately deferred),
  `CURVES.md` (curved edges end to end — the QUAD "one handle at the chord midpoint" vs CUBIC "one
  handle per endpoint" offset model, multi-handle "force" extras, the degree elevation/reduction
  behind `EdgeData.set_kind_converted`, every Curve-mode gesture, the bottom-left Curve panel that
  picks a kind for the selection *and* sets the sticky default a fresh bend becomes
  (`ctx.curve_default_kind`) — an icon-only, no-title panel whose rows also hold its CUBIC-only
  "Mirror Ends" symmetry action, its "Match Vertices" action (`CurveMatch` — copies a curve off
  another edge spanning the same two positions, the coincident-but-topologically-unlinked edges a
  border/mirror/instance/flush neighbour leaves stacked; runs over the WHOLE edge selection, since
  Shape mode selects every edge of a shape and Curve mode never re-selects an already-selected one —
  an "[N]" badge counts the busiest edge's candidates and each click rotates onto the next), a
  Copy/Paste curve pair (`CurveClipboard` — a session buffer
  storing a bow in its source edge's local frame, so a paste lands proportional on any other edge;
  it replaced the left toolbar's removed "Copy Curve" trigger, whose 4-direction mirror survives
  only as the unbound `MIRROR_CURVE_*` shortcuts), the opt-in
  "Snap Handle Angle" checkbox and the on-by-default "Snap Handle Grid" one
  (`ctx.curve_handle_decimal_grid` — the 0.1-cell handle rounding, unconditional until it got a
  toggle), the shared `HandleAlign.snap_angle` mechanism + adjustable increment also
  used by `GradientSnapPanel` (`.claude/docs/GRADIENTS.md`), and the distinct orange a selected
  CUBIC edge highlights in),
  `UNDO.md` (whole-document snapshot undo/redo end to end — why snapshots rather than command diffs,
  the `{"doc", "ui"}` entry shape and why restorable UI state rides in the history entry instead of
  `AssetDocument.to_json()`, the three push contracts
  (`begin_change`+`end_change` / `record_change` / neither) and the full list of what deliberately
  pushes nothing, the `_undo`/`_redo` invariants — cancel live sessions before capturing `current`,
  pin `_doc.name`, apply UI state before `end_change()`, filter dead ids — plus nudge coalescing and
  the known gaps; see Standing decisions "Every persisted document mutation is an undo step"),
  `SVG_ASSETS.md` (the **second asset kind** — an SVG-shaped model, `AssetDocument.kind == "svg"`,
  for artwork pasted in from Figma/Illustrator rather than authored on the grid: self-contained
  bezier subpaths with their own transform, fill AND stroke, nested groups. Covers the model
  (`SvgTree`/`SvgNode`/`SvgSubpath`), the `d`-grammar parser and XML importer, the `SvgFlatten`
  adapter that lets it through the UNCHANGED atlas pipeline, `PolygonSdf`'s per-shape hole
  subtraction, Clipper stroke-to-outline conversion and analytic clip paths, the canvas draw path and its cache, the node
  dock, the three tools, what Borders and an unfilled/open subpath become in SVG terms, the one-way `SvgToGrid`
  conversion behind the Assets column's "Copy as Grid Asset" (faithful — no refit, no Simplify, no
  speck drop; only the 0.1 snap moves anything, optimizing is the user's call afterwards with the grid
  asset's own Simplify/Filter/Fit — plus auto grid scale-up, two documented lossy spots (clip paths,
  `needs_raster` nodes) plus one narrow one (`paint_order = STROKE_FILL`) — a hole subpath (split
  into hole-free compound pieces, `COMPOUND_SHAPES.md`), an
  unfilled stroke, or a filled shape's own stroke (now a real `Stroke` property, not a fixed-1-cell
  Border) is no longer one of them, see `STROKES.md`), the SVG toolbar's Filter panel (a floating bottom-left overlay narrowing the SVG
  selection live by fill/stroke colour, area or anchor count, a pinned-scope snapshot rather than a
  live selection re-derive, `features/svg_filter.gd`), the sibling Similar Colors panel (suggests
  groups of near-identical-fill shapes — anchored on the dominant colour, never chained — for a
  bulk repaint to one member colour or their area-weighted average, one undo step per Repaint,
  `features/svg_color_suggest.gd`/`ui/svg_colors_panel.gd`), and the known gaps — see
  Standing decisions "An asset has a kind"),
  `ASSET_GENERATION.md` (turning a shared reference image into a game asset — the `/make-asset`
  skill, the `tools/asset_gen` CLI, `AssetPreviewRenderer`'s headless "what the game will show"
  render, and the draft→promote lifecycle; its companion `ASSET_STYLE_GUIDE.md` is the *taste* half
  — style contract, shape vocabulary, proportion targets and the `## Learned rules` section that
  grows from real critique — see Standing decisions "Generated assets land as uncategorized drafts"),
  `FILTER.md` (the grid toolbar's Filter panel — narrows the face selection live by fill colour,
  area, vertex count, layer, role, paint kind, stroke (presence + colour) or side tag, the grid twin
  of `SVG_ASSETS.md`'s own "Filter" section; `features/grid_filter.gd`/`ui/grid_filter_panel.gd`, a
  floating TOP-left overlay since the grid kind's bottom-left corner is already the tool-scoped Dup
  Scale/Curve Kind/Gradient Snap trio's),
  `STROKES.md` (a real painted Stroke along a face's OWN boundary — `FaceData.stroke_width`/
  `stroke_color`/`stroke_align`/`stroke_join`, arbitrary float width with INSIDE/CENTER/OUTSIDE
  alignment and miter/round/bevel joins, added from the grid toolbar's Stroke button and its
  top-left floating panel, mutually exclusive with the Filter panel above since both are
  user-held toggles sharing that corner. A property, not geometry: no face/vertex/edge is created,
  and both the canvas and the atlas bake resolve it at draw/bake time through ONE shared Clipper
  resolver (`features/face_stroke.gd`), the same `Geometry2D.offset_polyline`/`offset_polygon`
  machinery `SvgFlatten._append_stroke` already uses for the SVG kind. Coexists with, and changes
  nothing about, the derived-second-face Border (`BORDER_SHAPES.md`) — see Standing decisions "A
  Stroke is a face property, resolved by one shared function"),
  `LINES.md` (a Line — a first-class standalone open path, `doc.lines` (`LineData`/`LineStore`), a
  fifth topology store sibling to vertices/edges/faces/layers, NOT a flag on `FaceData` since a Line
  shares no fill/area/interior semantics with a face. Its own live-resolved stroke
  (`stroke_width`/`stroke_color`/`stroke_join`/`stroke_cap`, always CENTER-aligned — an open path
  has no interior) is `FaceStroke.resolve_open`, the exact open-chain sibling of Stroke's own
  `resolve` in the SAME file, so canvas/bake can never disagree about either shape. Replaces the old
  Add-Line tool's `2N`-vertex ribbon-shape face (`TopologyOps.add_line_shape`/`ribbon_loop_points`,
  removed outright — see the `FORMAT_VERSION` 41 history for the even-older system that predecessor
  itself replaced). Drawn ABOVE its layer's own faces (canvas draw order and
  `StrokeBoundarySampler`'s bake order both agree); the grid Filter panel above and the Stroke
  panel's own width/colour/join stay shared with a face's, gaining a CAP row and per-row
  ALIGN/CAP enable-disable since an open path has no alignment and a closed one has no caps. Close
  Path / Open Path (`TopologyOps.close_line`/`open_face`) convert between the two, Layers-panel-row-
  menu only in v1 — see Standing decisions "A Line is a first-class open path in its own store"),
  `SUBTRACT.md` (Subtract Shapes — the grid toolbar's third top-left persistent overlay: the
  FRONT-most selected shape's area is boolean-subtracted out of every other selected shape,
  previewed live on canvas before Apply, an Illustrator "Minus Front". `features/shape_subtract.gd`'s
  pure `plan()`/`apply()` split is `SvgMerge.plan` + `SvgWeld.apply`'s discipline ported to the grid
  model; a fully enclosed cutter splits the target into hole-free compound pieces
  (`COMPOUND_SHAPES.md`), every result region is rebuilt exactly or refit back to CURVED edges through the shared `features/ring_refit.gd`, and a log-mapped
  0.001..1000 cells² slider drops resulting regions too small to be worth a shape. Replaced the layer-vs-layer
  `LayerSubtract` outright — see Standing decisions "Subtract removes the front selected shape's
  area from the other selected shapes"),
  `NAME_UNIQUENESS.md` (full-path name uniqueness — no two shape elements on an asset may resolve
  to the same layer-chain-plus-own-name path; a collision auto-suffixes the later element `_2`,
  `_3`, ... via the shared `TopologyOps.unique_child_name` primitive, wired into layer/shape
  rename, `duplicate_layer`, every layer/shape MOVE, and a one-time
  `tools/dedupe_names.gd` migration over the existing store — see Standing decisions "Full-path
  name uniqueness"),
  `LAYER_BORDERS.md` (Layer Border — the layer row's "Add Layer Border": ONE generated shape per
  layer, the layer family's visible art silhouette grown by `width` px and sent behind it, one outline
  per separate piece joined as a compound shape; generated once, never live-linked — its row's
  "Update Border" menu item and the colour swatch / width number buttons drawn on the row
  itself regenerate/recolour from the layer's recipe (`LayerData.border_width_px`/`border_color`). Covers `RegionBool`, the keyhole-chained Clipper
  booleans behind it (and the self-touching-output split it needs), why its rings snap to 0.01, and
  why v1's band-per-piece was dropped — see Standing decisions "A Layer Border is ONE generated
  shape"),
  `COMPOUND_SHAPES.md` (one shape made of several closed outlines — a primary face plus
  `FaceData.part_of` parts, one Layers-panel row; `connected_component` jumping `part_of` links is
  what makes every Shape-mode path treat it as one shape; the cascade list, `reorder_shape`'s
  explicit unit splice, and "Holes become pieces" — the grid model has NO holes: a region with one
  is `RegionBool.split_holes` into hole-free pieces of one compound, `CompoundStroke` strokes those
  pieces as ONE shape (no cut line stroked), and `LegacyHolePort` ports an old file's removed
  `hole_of` faces on load — see Standing decisions "A compound shape is a primary plus `part_of`
  parts"),
  `SIMPLIFY.md` (Simplify Shapes — the grid toolbar's fourth top-left overlay: every selected shape
  loses the vertices whose detail a curved edge can carry instead, previewed live with a Strength
  slider. Structurally Subtract's twin, but the commit rewrites each face's loop IN PLACE, so a
  shape keeps its id/name/tags/paint. Covers `CurveReduce` — the grid kind's OWN priority-queue
  reducer (`features/curve_reduce.gd`, replaced the shared `AnchorReduce` for this kind
  2026-09-22): fixed per-anchor tangents so a smooth survivor is G1 by construction, a corner-guard
  cost term so a real corner is never rounded away, a binary min-heap so survivors land at genuine
  curvature extrema instead of in vertex-index order, and `forbidden` anchor-pairs so a welded
  neighbour's edge is protected by pinning ONE vertex rather than refusing the whole shape — plus
  its `build()`/`at()` prefix-replay split (`ShapeSimplify.Cache`, ~80x faster on a warm slider tick
  than a cold build for an isolated face — but why `claimed` must NEVER be folded into that cache
  key, and `editor_shell`'s own `LIVE_PREVIEW_ANCHOR_BUDGET` guard for a whole-selection plan the
  cache genuinely cannot make cheap) and why `BezierFit` is the wrong tool here. `AnchorReduce`
  itself is now SVG-kind only (`SvgSimplify`'s own Pass 3). Also covers the pinning rules that make
  vertex deletion safe with no orphan check, the in-place ghost (drawn at each replaced face's own
  paint-order slot, opaque, with a thin outline + a dot per survivor) and the selection-outline
  suppression that goes with it, and the Border freeze — see Standing decisions "Simplify rewrites a
  face's loop in place"),
  `MIRROR.md` (Mirror Shape — `features/shape_mirror.gd` (`ShapeMirror`), which replaced
  `TopologyOps.mirror_shape` 2026-09-26: the auto axis (CUT completes a half-drawn shape across its
  flat side, APEX runs through agreeing top/bottom apexes, BEST_FIT by a reflected-sample symmetry
  score), the per-part rules (splice one KEEP run; pair a whole part with the replace-side part its
  image overlaps, else copy it; delete an unpaired replace part; a part only touching the axis is
  paired if its counterpart exists, else extended), exact on-axis splits of a crossing side vs
  symmetrized BRIDGES, id-mapped images and on-axis twins, Lines, Border rebuild, blockers, and the
  hover preview run on a scratch clone — see Standing decisions "Mirror Shape picks its own axis").
  Spin a new one
  out when a Standing decisions entry
  for a single feature grows past a few paragraphs, or (per a 2026-07-17 pass) when several already
  -written entries turn out to be one isolated cluster that's easier to read pulled together.

**RULE: Never create external memory files** (e.g. `~/.claude/.../memory/`). All durable project knowledge stays in-repo — here, or a per-feature doc like the ones above (still in-repo, version-controlled, just not always-loaded). Decision made → changes standing rule → update this file (or the relevant per-feature doc) too.

---

# Git workflow

- **Never create branches.** Work directly on `main`.
- **Auto-commit to `main` once full pipeline green** (parse check → tests → build EXE). Never commit red/broken state — fix first, or tell user not committed.
- **Never push.** User always pushes manually.

---

# Project rules — read and apply before any GDScript / Godot work

## GDScript Typing
Every variable must end with concrete, non-`Variant` type. `:=` (inference) fine when RHS known type; never use `:=` on `Variant`-returning expr (e.g. `cfg.get_value(...)`) — use explicit `var x: T = expr`. Type Arrays/Dicts with concrete element types; prefer `Packed*` arrays for native types (`PackedVector2Array`, `PackedInt32Array`). Generic assertion helpers in `tests/framework/test_case.gd` = one deliberate exception.

## SRP decoupling rule
Single Responsibility everywhere — no monolith classes/files. One focused responsibility per class; prefer composition (small objects held by coordinator) over god-objects. Downward calls, upward signals; controllers/tools never call each other — `main/editor_shell.gd` only coordinator. Keep pure logic (model, ops, exporter) free of UI, stays unit-testable. Follow data-oriented patterns (arrays/dicts of plain data processed by free functions) where it fits.

## UI is code-built in `_ready()`, not `.tscn`-authored
Every dialog/panel/popup in this codebase (`SettingsDialog`, `ColorEditPopup`, `FileSystemPanel`, ...) builds its whole Control tree in `_ready()` — there are only two `.tscn` files in the whole project (`main/editor_shell.tscn`, `tests/test_main.tscn`). Reference nodes via a held `var`, not node-path strings/`%Name` (there is no authored scene tree to put a unique name in). Code-built child Controls need `set_anchors_and_offsets_preset(PRESET_FULL_RECT)`, not `set_anchors_preset(...)` — anchors-only leaves a 0x0 control, draws nothing.

---

# Validate after every change (headless parse check)

```powershell
C:\Users\User\Documents\Godot\exe\Godot_v4.7.1-stable_win64.exe --headless --editor --quit
```

**GOTCHA: `--editor --quit` can exit 0 _with_ script parse errors — check stderr, not just exit code.** After adding new `class_name`, run also refreshes `.godot/global_script_class_cache.cfg` (needed before any scene/test referencing that class loads). Parse check necessary, not sufficient — pair with test suite.

---

# Build the Windows EXE after changes — RULE: always, as the final step

Project is AI-driven; user revision-tests against built executable, rarely opens Godot. **Always rebuild EXE as last step** of any change touching app code/scenes/resources, so user just reopens `build\svg-editor.exe`.

```powershell
build_exe.ps1            # release -> build\svg-editor.exe (single file, PCK embedded)
build_exe.ps1 -Debug     # debug build (keeps console/stderr)
```

**Order of operations every change: parse check → tests → build EXE.** Build only once parse + tests green; either fails, fix first, say EXE not built. Skip build only for changes that can't affect app (edits to `*.md`, `tests/`, this file). Report build result (path + size). Config lives `export_presets.cfg` (committed); `build/` git-ignored. One-time prereq (satisfied): 4.7.1.stable export templates.

**RULE: never launch `build\svg-editor.exe` (or any visual smoke test) after building, unless the user explicitly asks.** Launching it steals focus and disrupts the user's other windows. Parse check + test suite are the default proof of correctness — report the build done and stop; offer to launch only if asked.

---

# Testing (in-repo runner) — RULE: run after every change

Framework mechanics (suite location, base classes, assertion methods, coroutine support) live in
`.claude/rules/testing.md` — auto-injected whenever an agent touches `tests/**/*.gd`, so not
duplicated here.

```powershell
tests\run_tests.ps1               # whole suite
tests\run_tests.ps1 topology      # only suites whose path contains "topology"
```

**THE RULE — after ANY change:** run suite. **Add tests with every change** — new feature → add/extend its `<source>_test.gd`; bug fix → add regression test first. Change not done till tests pass. Scene whose root script fails to parse **hangs** runner — keep parse-clean.

---

# Architecture map (current)

Standalone Godot app; **pure GDScript**; GL Compatibility renderer. SRP-decoupled: downward calls, upward signals; `main/editor_shell.gd` only coordinator.

- `core/` — `Settings` autoload (ConfigFile) + `SettingsKeys` constants; `DebugLog` (auto-logging — one fresh session file per launch under `_logs/`, compact
  `[area] message` lines + coalesced `>> ctx asset=.../tool=.../layer=...` context lines, see
  `.claude/docs/SESSION_LOG.md`); `Autosaver` (debounced dirty-flag writer — one instance per persisted thing: document in the shell, each game-wide library inside its coordinator; a flush action returning `false` keeps the dirty flag so the write is retried). Session = last `.svgart` path stored in Settings, reopened on launch.
- **Edit-mode buttons are a floating top-center canvas overlay, `ui/mode_bar.gd` (`ModeBar`)** — Vertex/
  Edge/Face/Shape/Curve/Layer left the docked `ToolBar` column. Same overlay idiom as `ViewOptionsPanel`
  (built in `_init()`, hand-computed `anchor_top_center()` called from `_schedule_startup_refit`), and it
  joins `ToolBar.button_group()` like `PaintPanel` does, so one tool stays active app-wide.
  `editor_shell._refresh_tool_ui` must call BOTH `_toolbar.set_active` and `_mode_bar.set_active`, and
  `_apply_document_kind` hides it for an SVG doc (no modes there). `ToolBar.Btn` still holds the mode ids.
- **SVG asset kind** (`documents/svg_{tree,node,subpath,import,path_parser}.gd`,
  `features/svg_{flatten,picker,selection,select_tool,node_tool,pen_tool,to_grid}.gd`,
  `ui/svg_tree_panel.gd`, `features/bezier.gd`, `features/bezier_fit.gd`) — the second model, selected by
  `AssetDocument.kind`. Read `.claude/docs/SVG_ASSETS.md` before touching any of it, and before
  changing `ExportBounds.compute`, `StrokeBoundarySampler.build`, `PolygonSdf`'s signatures or
  `editor_shell._apply_document_kind`, which are the four places the two kinds meet.
  Cleanup actions on that model — `features/svg_merge.gd` (same-or-similar-colour subpath combine,
  a slider-controlled colour tolerance; lossless only at its default), `features/svg_weld.gd` (the
  lossy boolean-union sibling of Merge — a real `Geometry2D.merge_polygons` union of the SAME
  `SvgMerge.plan` grouping, refit to the fewest cubic segments via `BezierFit`, so overlapping
  same-colour shapes actually collapse into one clean, deduplicated outline instead of a stack),
  and `features/svg_simplify.gd` (structure/degenerate/anchor-reduction/hidden-shape passes), the
  SVG toolbar's Merge/Weld/Simplify buttons, `ui/svg_merge_dialog.gd`/`ui/svg_weld_dialog.gd`/
  `ui/svg_simplify_dialog.gd` — see the same doc's "Cleanup actions — Merge, Weld and Simplify".
  All three arm a preview before committing anything (`features/svg_preview_session.gd`) — see that
  doc's "Preview state".
- **Headless render + asset generation** (`features/sdf_composite.gd`,
  `features/asset_preview_renderer.gd`, `tools/asset_gen.{gd,tscn,ps1}`) — `AssetPreviewRenderer`
  runs the export's own single-asset bake (`features/atlas_bake.gd` `AtlasBake`, the code Atlas Export
  calls — never a second copy of it) for ONE document and composites it through `SdfComposite` (the single
  CPU mirror of the shipped crisp-edge shader, shared with `tools/sim_game_shader.gd` — keep it to
  one copy). That is how any change can be *seen* without launching the EXE. See
  `.claude/docs/ASSET_GENERATION.md`. **RULE (user, 2026-09-25): whenever you test the baking, cap
  the output at 128x128** — pass `max_side = 128` to `AssetPreviewRenderer.render`/`bake`, which caps
  the SDF bake, the colour bake and the composite alike (`tools/bench_subtract_z.gd --audit` does).
  A full-size render of an unfitted converted asset is 10k px wide and its colour bake ran ~4 min.
- **Bake math** (`features/polygon_sdf.gd`, `features/polygon_index.gd`) — `PolygonSdf`'s per-point
  functions are the exact REFERENCE; `bake`/`bake_color` answer through a per-bake `PolygonIndex` (tiles,
  segment buckets, row crossings), tested byte-for-byte against it. Never go back to a per-texel walk of
  every polygon: one 77-hole outline made that ~8 min per Atlas Export bake (now 17.5s). The SDF is
  the min over shapes, which reads 0 along a SEAM where two shapes abut edge to edge (a flush Subtract,
  a Split's halves) and cracked a hairline there: `PolygonSdf.seam_masks` flags every segment two
  polygons share with their interiors on opposite sides, and each shape's INSIDE distance skips them
  (index and reference alike). Only an exactly shared segment is a seam. Not a geometric union of the
  silhouette: `RegionBool.union` over a whole 162-shape asset did not finish in 40 minutes.
  The colour page COMPOSITES a see-through fill over what lies beneath it (`color_stack`, front to
  back down to the first opaque shape) and applies layer opacity -- the canvas's own blending; a
  "topmost wins alone" colour baked a translucent blob as a hole. The SDF is single-channel (L8).
  See `.claude/docs/PREVIEW_CRISP_EDGES.md` (incl. "Whole-bake review", 2026-09-26).

# Standing decisions

**Stray geometry (orphan edges/vertices) is detected on open and on every model change, offered for
clean-up as an UNDOABLE step, and marked red in Vertex/Edge mode.** `OrphanScan.scan` (pure,
`features/orphan_scan.gd`, ~2ms on the biggest real asset) is the one definition: an edge is stray when
no face loop and no Line chain has its endpoint PAIR adjacent (by pair, never edge id — a same-pair
duplicate is kept), a vertex when no face/Line touches it and every edge on it is stray. Origin: the
pre-2026-09-20 `TopologyOps.delete_shape` deleted a Border's/(since-removed) Hole's FACES but not their fresh edges/
vertices (fixed — it now collects every cascaded face's boundary edges). `editor_shell._adopt_document`
defers `_prompt_orphan_cleanup` (advisory `OrphanCleanupDialog`: only "Clear Up" edits — Keep/Esc/
outside-click leave the doc alone); Clear Up is `begin_change`+`OrphanScan.clear`+`end_change`, ONE
undo step, precondition-checked first so a clean doc pushes none. `_refresh_orphans` re-scans in
`_after_model_change`, which undo/redo also reach — so undoing the Clear Up brings the stray geometry
AND its marks back for a manual cleanup, and marks are never tied to the prompt having been shown.
`CanvasView._draw_orphans` paints them (`COLOR_ORPHAN`) only while `set_orphan_highlight_capable`
(Edit tool in Vertex/Edge mode, pushed from `_refresh_tool_ui`), ignoring the vertex View Option, edit
scope and layer visibility on purpose. `tools/prune_orphan_edges.gd` is the same scan as a store-wide
CLI (dry run unless `-- --apply`).

**A Layer Border is ONE generated shape, never live-linked; Update rebuilds it from the layer's
recipe.** The layer row's "Add Layer Border" mints one shape: the layer family's visible art (faces,
their strokes, Lines) unioned and grown by `width` export px (÷ `px_per_cell`), sent to the BACK of the
layer so the art paints over it and only the rim shows. Separate pieces of art each get their own
outline, but all of them form ONE compound shape (primary `FaceData.layer_border` + `part_of` parts —
one row); a genuine enclosed gap at least as wide as the border itself splits its region into
hole-free parts of that same compound (`RegionBool.split_holes` — the grid model has no holes; a
narrower one is filled in, `LayerBorder._narrower_than`). v1 minted a band plus a Hole per piece (16
border rows + 16 hole rows on a belt) and was rejected — never go back to per-piece shapes. It is then
an ordinary, freely-editable shape: "Update Border" and the row's width-number button regenerate from
`LayerData.border_width_px`/`border_color` (discarding hand edits), the row's colour swatch only repaints.
Deliberately NOT `border_of` (resynced every tick). `LayerBorder.plan` is pure and runs BEFORE
`begin_change()` so a refusal pushes no undo step. **One of three vertex-placing features allowed below
`snap_decimal`'s 0.1 grid** (the others are Subtract's exact junctions and Mirror Shape's on-axis
splits, both curve crossings): its rings snap to 0.01, since 1px is 1/8–1/16 of a cell. Chained booleans
go through `RegionBool` (keyholes between steps, holes read off Clipper's WINDING -- never a
nesting-depth point probe, which filled a whole hole back in on real art -- a split of Clipper's
self-touching output), never `FaceStroke.difference`'s ring-by-ring loop. `RegionBool.grow` is one
`classify` over the offset rings, no boolean chain. Full detail in `.claude/docs/LAYER_BORDERS.md`.

**A compound shape is a primary plus `part_of` parts, and `connected_component` is what makes it one
shape.** A face is a single loop, so one shape with disjoint outlines is a primary face plus part faces
(`FaceData.part_of = primary`, never chained). Parts are ordinary drawn faces — no render/export code
knows about compounds — with no Layers-panel row of their own. `connected_component` jumps `part_of`
links (an index-driven BFS, O(component) -- `connected_component_using` takes a precomputed
`parts_by_primary` for a caller flooding many shapes), which is the ONE rule that makes every Shape-mode path
(click, hover, box select, align, Duplicate & Scale, Mirror, panel edit focus) treat the compound as
one shape; `shape_component(primary)` carries every part, so delete/move/hide/duplicate cascade
through it. Any new shape-unit cascade must handle `part_of` next to `border_of`. An op that REPLACES
individual outlines deletes them with `TopologyOps.delete_outlines`, never a bare `delete_shape` (which
on a primary takes every part): a doomed primary first hands the compound -- and its row name and
tags -- to its largest surviving member (`promote_compound_primary`). Subtract and Hull do. Row drag-reorder
(`TopologyOps.reorder_shape`) is now an explicit splice of the row's whole `shape_unit`. The canvas's
hover/selection outline skips the straight sides two hovered/selected pieces of one compound share by
position (`CanvasView._compound_seam_edges`) -- a whole compound outlines its silhouette, never its
cut lines; a lone piece still shows its own. Full detail in `.claude/docs/COMPOUND_SHAPES.md`.

**The grid model has NO holes: a region with a hole is always split into hole-free pieces of ONE
compound shape, and the pieces meet EXACTLY.** Grid Holes (`FaceData.hole_of`, a transparent face
cutting its parent) were removed at FORMAT_VERSION 55 — every cascade, "cutting" predicate, bridged
draw and panel row they needed made every shape path more complex. `RegionBool.split_holes(region)`
finds the cuts: straight lines, each through one hole, picked from 8 directions (`CUT_NORMALS`) to
open the most holes for the least seam (`_pick_cut`, seam ÷ holes^1.5 — one horizontal line through
both eyes, not a full-height line per eye), each side built WITHOUT a keyhole (`_cut_region`: its
half-plane minus the holes the line crosses, then ∩ the outer — a keyhole bridge a cut crossed left a
stub, which is why the old rule could only cut vertically through the LEFT-most hole; its seams were
30–47% longer, 2026-09-26), then neighbours whose union is still hole-free are merged back (a cut also
severs far strands: maga5 504 -> 239 faces). Pieces come back largest first (the
largest is the PRIMARY, so a speck check over a compound never drops it through a sliver). Those cuts
run on SAMPLED rings, so every producer then REBUILDS the pieces from the source curves with
`ExactSplit` (BoundaryStitch; each cut line a straight source both sides trace onto) — refitting each
piece alone bulged it across its cuts (6.7 cells² of sibling overlap on maga5, 29.5 on maga3_copy; now
0). `SvgToGrid` (source subpaths; every piece carries its exact Stroke, stroked as one shape by
`CompoundStroke`), `ShapeSubtract`, `LayerBorder` and the load-time `LegacyHolePort` (an old file's raw
`hole_of` keys, `AssetDocument._port_legacy_holes`) all go through it, keeping a per-piece refit only
as a reported fallback. Any feature that edits vertices must keep BOTH sides of such a seam — they share
the point by POSITION with different vertex ids: Simplify pins seam positions
(`ShapeSimplify.seam_positions`), Fit's `SnapRepair` moves twin vertices together, and EditTool's
vertex/edge drag, its Vertex-mode insert-on-edge and the shell's nudge carry each moved vertex's twins
(`features/seam_twins.gd` `SeamTwins.of`/`edge_twin` -- only within ONE compound, so a Split's halves
stay independent; a Face-mode move of one piece deliberately detaches it). The SVG kind keeps
its own subpath holes. Never add a face that cuts another face again. Full detail in
`.claude/docs/COMPOUND_SHAPES.md`.

**Split cuts one shape into two along a straight chord; a shared predicate is the only way in.**
The default toolbar's Split button (Vertex mode, exactly 2 selected vertices) calls
`TopologyOps.split_face(doc, face_id, a, b)` — the only op that divides a face. Legality (`a`/`b`
both on the face's loop, non-adjacent both ways so both halves keep 3+ vertices, not a Border face,
not a Shape Component master/instance) lives in ONE function, `TopologyOps.split_candidate_face(doc,
a, b) -> int`, used by BOTH the toolbar's enablement refresh (`editor_shell._refresh_split_enabled`)
and `split_face` itself — the button can never be enabled on a cut the op then refuses. The original
face id survives on the arc it already had (name, side tags, z-order all untouched, `a`/`b` stay
exactly the vertices selected); the new arc gets a fresh face directly behind it (`place_behind`)
inheriting fill/gradient/pattern/hidden/`part_of` but **not** name/side tags/`use_parent_name` —
copying those would immediately collide under the parent-name pattern (see below), so the new half
comes up plain and the user retags it. **The new half's own cut-line vertices are ALWAYS freshly
minted, never `a`/`b` reused** — same reasoning `add_border` always mints fresh vertices
rather than share a coincident one: the two halves must end up sharing NO vertex or edge, or
Shape-mode's click-select (`connected_component`, which floods through any shared vertex) would keep
treating them as one shape, and dragging one half's cut corner would drag the other's along with it.
The resulting two coincident-but-unlinked chord edges are an ordinary instance of the state
`CurveMatch` already exists to reconcile (`.claude/docs/CURVES.md`) — bending one half's cut line and
running Match Vertices copies it onto the other. `_on_split_requested` selects both resulting shapes
afterward (`_select_pasted` over each half's own `shape_component`), the same "select the result"
pattern `_on_make_shape_requested` uses. A Border on a split shape is NOT re-derived — `resync_borders` already skips a border
whose loop size no longer matches its parent's, so it freezes on whichever half kept the original id,
same as `insert_vertex_on_edge`/`dissolve_vertex` already leave a bordered shape (see
`.claude/docs/BORDER_SHAPES.md`).

**Hull wraps 2+ selected shapes in one convex boundary, filling the gaps between them; a shared
predicate is the only way in.** The default toolbar's Hull button (Face or Shape mode, 2+ selected
faces) calls `TopologyOps.hull_faces(doc, face_ids)`, which replaces every eligible face with ONE
new face whose loop is their convex hull (`Geometry2D.convex_hull`, normalized to this repo's CW
winding via `signed_area`). Same shared-predicate discipline as Split:
`TopologyOps.hull_candidate_faces` (real loop, not a Border/Shape-Component master-or-instance,
2+ survivors or the whole call is a no-op) is used by BOTH the toolbar's enablement refresh and
`hull_faces` itself, so the button can never be enabled on a set the op then refuses. Every hull
corner is a **freshly minted vertex** (never one of the doomed originals' ids) — the originals are
deleted outright via `TopologyOps.delete_outlines` once the new face and edges exist, so their own
Border rides along for free and a compound member takes only itself (its unselected siblings stay a
compound). The **frontmost** candidate (paint-order last in `doc.faces.ids()`,
the same "topmost wins" rule `split_candidate_face` uses for a stacked pick) donates fill/gradient
(cloned)/layer, and the new face is placed in its z-slot (`place_behind`); name/side tags are
deliberately NOT inherited from anyone — collapsing several shapes' tags has no single right answer,
and copying the frontmost's would collide under the parent-name pattern the moment a sibling shares
its layer. A hull side that exactly retraces one candidate's own boundary edge (both endpoints
survive as adjacent hull corners) copies that edge's curve across (`_copy_edge_curve`, the same
helper `split_face` uses) **only when it bows OUTWARD** of the straight hull (`_hull_edge_bows_outward`,
a one-point midpoint-vs-polygon probe) — so two circles hull into a true round-ended capsule (both
of a circle's near-swallowed-corner arcs survive since its OTHER two corners keep both their
adjacent boundary edges), while an inward bow between two surviving hull corners is deliberately
clipped to a straight chord rather than carving a bite out of what must stay convex. All-collinear
input (hull degenerates below 3 points) returns -1 and mutates nothing, checked before any vertex is
minted.

**Mirror Shape picks its own axis and mirrors whole parts; images are minted per vertex ID, never
looked up by position.** `ShapeMirror` (`features/shape_mirror.gd`, pure) replaced
`TopologyOps.mirror_shape`, which always used the bbox midline (a lopsided replace side dragged it
over, a half-drawn shape got garbled), looked images up with the document-wide `VertexStore.find_at`
(welding a mirrored corner onto whatever unrelated shape sat there), dropped CUBIC extras/slot
orientation, collapsed a face touching the axis to a 2-vertex loop, ignored parts wholly on one side,
and pruned Line chain vertices (`_prune_if_orphaned` now checks `doc.lines` too). The axis is CUT
(complete a half across its flat side, only when the shape is not already symmetric), else APEX
(agreeing top/bottom apexes), else BEST_FIT (reflected-sample symmetry). A face is SPLICED around one
KEEP run, a whole part PAIRED with the replace-side part its image overlaps (which keeps its id, name
and paint) or COPIED, an unpaired replace part deleted, a part only touching the axis paired if its
counterpart exists else extended. A crossing side is split EXACTLY on the axis (only for a face that is
actually spliced — a skipped face is left untouched), a side already ending at its own image is a
BRIDGE made symmetric instead (a rectangle keeps 4 vertices). Two parts meeting at the axis get twin
vertices, never a shared id. Shape, Face and Layer mode; refusal checked before `begin_change()`; the
hover preview is `mirror` run on a scratch clone (FitCanvas's idiom), so preview == commit. Full
detail in `.claude/docs/MIRROR.md`.

**A Stroke is a face PROPERTY, resolved at draw/bake time by ONE shared function.**
`FaceData.stroke_width` (0 = none), `stroke_color`, `stroke_align` (INSIDE/CENTER/OUTSIDE) and
`stroke_join` (MITER/ROUND/BEVEL) paint a real band along a face's own boundary — no second face, no
derived vertices, nothing for `resync_borders`/`delete_shape`/`connected_component` to know about.
That is exactly why it can coexist with the Border feature (a derived face offset 1 cell outward and
painted behind, `.claude/docs/BORDER_SHAPES.md`) at zero regression risk: one shape can carry both.
**`FaceStroke.resolve(ring, width, align, join)` is the only implementation** — `CanvasView
._draw_faces_and_edges` and `StrokeBoundarySampler.build` both call it on their own already-sampled
boundary ring, so a preview and its export can never disagree about a band, the same discipline
`SvgFlatten.node_geometry` already enforces for the SVG kind. CENTER is `Geometry2D.offset_polyline
(..., END_JOINED)`, `SvgFlatten._append_stroke`'s own call verbatim; INSIDE/OUTSIDE are a boolean
difference against the face's own polygon (`offset_polygon(±width)` then `clip_polygons`), **not**
`TopologyOps._inset_loop` — that naive miter offset self-intersects at a concave corner sharper than
the offset and has no bevel/round fallback, the precise weakness an arbitrary-width stroke would
expose. Rings come back classified by `SvgFlatten.split_outers_and_holes`, never a fourth copy of that
logic, and the resolver returns MANY bands (a pinched or self-crossing loop legitimately makes
several), each with its own holes. Three consequences that are easy to break: a band is an annulus,
so its inner ring MUST travel as `PolygonSdf`'s per-shape `holes` entry or the bake fills the shape
solid with stroke colour — and `StrokeBoundarySampler`'s `any_holes` flag must be set from a stroke
too, or the whole `holes` list is collapsed away at return; the canvas caches resolved bands in a
THIRD cache (`_stroke_poly_cache`, keyed by `_face_signature` plus width/align/join but deliberately
NOT colour, so a colour drag re-uses the geometry) rather than in `_face_poly_cache`, whose points the
selection outline and hover highlight still trace; and an OUTSIDE or CENTER stroke reaches past every
vertex, so `ExportBounds._padding_cells` now adds the document's widest outward reach on top of
`SLACK_CELLS` — the header comment claiming no padding was needed was rewritten. The toolbar button is
a persistent overlay toggle behind a shared predicate (`TopologyOps.stroke_candidate_faces` —
Face/Shape mode, 1+ eligible face, refusing a Shape Component instance whose paint is rewritten every
tick), and its panel anchors TOP-LEFT mutually exclusive with the grid Filter panel (the
`SvgFilterPanel`/`SvgColorsPanel` precedent), since the bottom-left trio is tool-gated and can be on
screen at the same time as a user-held toggle. **A compound's pieces sharing one identical stroke are
stroked as ONE shape** — a shape split around a hole would otherwise stroke its cut lines.
`CompoundStroke.plan(doc)` is the one grouping (one pass, only stroked visible parts, ~76µs on the
biggest real asset — it runs every redraw): each group's band is `FaceStroke.resolve_many` over every
member's ring (their union, fused by `FUSE_EPS` so a float-noise seam still closes, then Minkowski
INSIDE/CENTER/OUTSIDE per region), drawn/baked ONCE at the group's ANCHOR — its frontmost member, so
the band paints over every member's fill — and the other members draw no stroke. `CanvasView`
(cached in the anchor's `_stroke_poly_cache` slot, keyed by every member's signature; a culled anchor
still draws it), `StrokeBoundarySampler` and FitCanvas's ghost all read the same plan. A member with a
different stroke strokes itself. Full detail in `.claude/docs/STROKES.md`.

**A Line is a first-class open path in its own store, not a flag on `FaceData`.** `doc.lines`
(`LineStore`/`LineData`) is a FIFTH topology store, sibling to vertices/edges/faces/layers — a Line
shares no fill/area/interior/Border semantics with a face, so an `open` flag would have meant a
guard at every closed-loop assumption already in the codebase (`boundary_edge_ids`'s wrap pair, every
`*_candidate_faces` predicate, `Picker.topmost_face`, the export fill entry…) instead of purely
additive plumbing. `chain` is vertex ids exactly like `FaceData.loop`, riding on the SAME shared
vertex/edge stores, which is what buys most of the feature for free: Vertex mode drags its points,
Curve mode bends its chain edges with zero special-casing, and `ExportBounds`' grid branch (which
hulls vertices via edges, not faces) already counted it. Its own live-resolved stroke
(`stroke_width`/`stroke_color`/`stroke_join`/`stroke_cap`, always `CENTER` — an open path has no
interior, so INSIDE/OUTSIDE are undefined) is **`FaceStroke.resolve_open`**, the open-chain sibling
of Stroke's own `resolve` living in the SAME file — the identical "canvas and bake can never
disagree" guarantee extended to a second geometry shape rather than duplicated. `stroke_join` reuses
`FaceData.StrokeJoin` rather than a second enum — the exact hazard `SvgNode.geometry_join()`'s own
doc comment warns against. Replaces the old Add-Line tool's ribbon-shape face
(`TopologyOps.add_line_shape`/`ribbon_loop_points`, removed outright once the new tool shipped),
which baked its width into `2N` offset vertices at creation time — Border's exact pre-Stroke
weakness profile, one feature over. A Line draws (`CanvasView`) and bakes
(`StrokeBoundarySampler`) ABOVE every face of its own layer and BELOW every layer above it -- both walk
the layers once, each layer's Lines right after its faces (the bake appended every Line after every
layer until 2026-09-26, painting a bottom layer's Line over the top layer).
`TopologyOps.edge_visible` gained a Line case for the same reason the 2026-09-13 fix above exists: a
face-less edge's "answer from your own layer/hidden flag" fallback had nothing to defer to for a Line's own chain edges until `TopologyOps.line_owning_edge` gave it one. Full
detail, including the Stroke panel's shared CAP/ALIGN-disable wiring and Close Path/Open Path
conversion, in `.claude/docs/LINES.md`.

**Generated assets land as uncategorized SVG drafts; only promotion stamps game metadata.**
`/make-asset` composes an asset from a reference image (see `.claude/docs/ASSET_GENERATION.md`) and
writes every candidate into `library.svgartdb` under `drafts/<family>/` with `render_category = ""`
and no facing. The category/facing/variant fields are set only by `asset_gen promote`, once the user
has picked one. Not tidiness: `AssetClassNaming.creature_family_from_name` derives the codegen family
from the document NAME, so four categorized drafts named `viking_a…d` would emit four junk creature
families into the generated `DynamicAssets`; an uncategorized asset is silently skipped by codegen,
which makes a draft inert until chosen. Two more rules hold the loop together. (1) **Taste lives in
`ASSET_STYLE_GUIDE.md`, procedure in the skill** — user critique appends numbered, dated, *checkable*
rules to that doc's `## Learned rules`, and the skill file itself is never rewritten from feedback; a
self-editing procedure tangles the two and cannot be reverted cleanly. (2) **The agent looks at a
rendered PNG, never at the EXE** — `AssetPreviewRenderer` makes "readable at very small scale" an
actual check, which is what lets the no-launch rule above cost nothing.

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
converts as authored — no `BezierFit` refit, no `ShapeSimplify`, no speck or small-hole drop. Only
the 0.1 snap moves anything (max 0.07 cells), and only what the grid cannot hold at all (a subpath or
hole under 3 distinct snapped corners) is dropped, in one counted warning. Vertex reduction, speck
removal and a smaller frame are the grid asset's own previewed, undoable tools (Simplify, the Filter
panel's area range + Delete, Fit Canvas). Until 2026-09-26 the pipeline did all three silently at
BAKE-TEXEL thresholds (refit ½ texel, Simplify 0.35, specks 0.25 texel², holes 1 texel²): on
maga5.5 that moved every outline ~0.17 cells, changed 190 cells² of shape area and erased two holes —
the texel measures what the 256-texel SDF can show, not what the canvas or the user sees. Never put a
lossy step back into this pipeline. (A collapsed anchor run leaves along its LAST anchor's segment —
`SvgToGrid._snapped_corners`; keeping the first cracked compounds along their cut lines.) **One SVG
path converts to ONE shape**: all its outlines and hole pieces join one compound
(`SvgToGrid._join_node_shape`, largest = primary; stroke-only ribbons a second), its name made unique
in the layer (`dedupe_shape_sibling_name`) — every outline used to be its own shape, all under one name.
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

**"Is it on screen?" is three shared predicates, and an edge answers with its faces.**
`TopologyOps.face_visible`/`edge_visible`/`vertex_visible` are the ONLY way any pick, hover or
selection path asks whether geometry is visible — `Picker` (which layers just its own LOCK checks on
top), `CanvasView._vertex_on_visible_layer`, and EditTool's `_visible_only` + every `_box_*` all
delegate, so what a click can reach and what a box-select can reach cannot drift apart. The subtle
one is **`edge_visible`: an edge that bounds faces has no presence of its own** (an edge draws no
stroke — Lines/Outlines were removed, see the entry below), so it is visible only while at least one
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

**The per-frame draw path must stay linear — no per-item linear scans.** `CanvasView._draw*` runs on
every mouse-motion event of every drag (`ToolContext.emit_live_change`), so a query that scans the
whole store, asked once per face or per vertex, silently makes a redraw quadratic. Two such queries
cost ~21.6ms/frame on a 251-vertex/251-edge asset — single-digit FPS while dragging a curve handle —
and are now fixed; the same trap is easy to re-introduce. (1) **`EdgeStore.find_between` is O(1)**,
backed by an endpoint-pair index (`_by_pair`, canonical `{min,max}` → ids in insertion order; a pair
maps to an ARRAY because coincident duplicate edges are an expected state, see `.claude/docs/CURVES
.md`'s Match Vertices). It used to scan every edge, and both `TopologyOps.boundary_edge_ids` and
`CanvasView._curved_face_points` call it once per face loop side per frame. **Never write
`EdgeData.a`/`.b` directly — use `EdgeStore.set_endpoints`**, or the index is stranded (only
`TopologyOps.merge_vertices` ever needed to). (2) **Whole-document sweeps get a batched form**:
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
and `CanvasView._draw_vertices` asks them once PER VERTEX via `_vertex_on_visible_layer` — on the
1447-face/15.6k-vertex asset a converted SVG produces (see "An asset has a kind"), that ONE sweep
measured **~92 seconds per redraw**, now ~25ms. `touches_vertex` is the allocation-free
"is it used at all" form, for gates that only ever asked that. `TopologyOps.borders_by_parent` is
the same treatment for the Layers panel: `find_border` is a full face scan and `_add_shape_rows`
called it once per shape row (~1.6 s per refresh at 1447 shapes, now ~1.9ms) — the per-face form
stays for single-face callers. (4) **The draw path culls
against the viewport** (`CanvasView._cull_rect`, `_loop_intersects`, `_edge_intersects`, plus the
plain visible-rect test opening `_draw_vertices`): a face is rejected on its loop's corner positions
alone, before `_face_signature` walks its edges (~20x pricier) and before anything is tessellated or
submitted. The cull rect is the visible rect grown by a FULL viewport on every side, which is what
makes it safe on a curved face — a bow is anchored to its chord's endpoints, so only a control offset
wider than the whole screen could pull geometry in from outside it. (5) **Every grid overlay needs a
density floor**: `_draw_decimal_grid` drew the 0.1-cell sub-grid at any zoom, ~18k full-height dashed
lines per redraw on a 1293×734-cell asset at fit zoom (~150ms of every Edit-mode frame, 2026-09-23);
it now draws only while its lines are `DECIMAL_GRID_MIN_PX` apart (`decimal_grid_drawn`).
 (6) **`connected_component` is O(component)**: it used to re-scan every edge and
face loop until a pass changed nothing (~3 ms on a 139-shape asset), and runs once per shape in
align-candidate gathering, `_box_shapes`, `selection_target` and the panel's edit focus, so a
Shift+click cost ~80 ms and a box select of everything 200-360 ms. It is now a BFS over
`using_vertex`; EditTool also defers `_gather_align_candidates` from the press to the first real
drag step (`_align_pending`) and walks only its scope (focus set or active layer), never every vertex.

**Bulk selection changes emit `changed` ONCE; the Layers panel refresh is coalesced to frame end.**
Every `SelectionModel` mutation emits `changed`, and `editor_shell._on_selection_changed` answers
each one with a dozen enablement refreshes plus a Layers panel rebuild. So a per-id `add()` loop is
O(ids × cascade): selecting a whole 298-shape converted asset (~7k ids) took seconds, and a
125-shape Simplify Apply selecting its result that way queued enough deferred UI work to overflow
Godot's 32 MB message queue and CRASH the app (2026-09-22). Rules: **never loop `_selection.add()`
over a set** — use `select_sets`/`select_many` (replace) or `add_sets` (union), one emission each;
every bulk path (`_select_pasted`, `_apply_ui_state`, `_on_layer_select_all`,
`_on_layer_shape_select_kind`, EditTool's `_select_target` and every `_box_*`) already does.
`_queue_layers_refresh` defers its flush with `call_deferred` — it used to call the flush INLINE,
which ran `_refresh_layers()` synchronously whenever the mouse was up and coalesced nothing, despite
its doc saying otherwise. A caller that needs the panel in step the SAME tick (the grid Filter's
`update_selection()` fallback) refreshes it explicitly. Every selection change also pushes the new
selection into the panel (`LayersPanel.note_selection`, no rebuild) and records `refresh_gen()`: a
row click's own deferred refresh then draws the new state, and `_flush_layers_refresh` skips its
rebuild when the panel already refreshed since the latest change (a Ctrl+click rebuilt every row
twice). A refresh() pass memoizes `layer_shapes` per layer (`_refresh_layer_shapes`).

**Face polygons are tessellated and triangulated once, then cached (`CanvasView._face_poly_cache`).**
The model-side fixes above left the DRAW side as the real curve-handle-drag bottleneck: ~18ms/frame
on the same 251-vertex asset zoomed in, now ~0.9ms. Two independent causes, both fixed. (1)
**`draw_colored_polygon` re-triangulates on the CPU on EVERY call** — `RenderingServer
.canvas_item_add_polygon` runs `Geometry2D.triangulate_polygon` (ear clipping, quadratic in the point
count) internally, so a curve-sampled face paid for its own triangulation once per redraw, i.e. once
per motion event. Every face fill now goes through **`_draw_face_polygon`**, which submits
`canvas_item_add_triangle_array` with indices cached next to the face's own points (the same idiom
`_draw_linear_gradient_fill` already used) — **never call `draw_colored_polygon` on a face polygon
again**; it stays only for previews and tiling ghosts, which are small and rebuilt from scratch
anyway. (2) **Curve sample counts are flatness-driven, not chord-length-driven** (`_curve_steps`):
the error of an n-segment approximation of a bezier is bounded by `max|B''| / (8n²)` with `max|B''|`
constant per curve, so a barely-bowed edge needs a handful of segments however long or zoomed-in it
is — the old `screen_len / 6` rule spent the full 64 on it. The cache is keyed by `_face_signature`,
an exact (unhashed) `PackedFloat32Array` of everything the tessellation reads, so a curve-handle drag
rebuilds only the ONE face whose bow moved; pan never invalidates it, and zoom only when it crosses
a power-of-two (`_quantized_unit`, sticky on the way out -- see "The canvas draws in retained
layers"). `tools/bench_draw.gd` times the per-face cache (still / bend / zoom) against the real
store -- the draw-side companion to `bench_drag.gd`; `tools/bench_ui.ps1` times whole-app frames on
a mounted EditorShell (zoom, pan, hover, Shift+click, panel Ctrl+click, box select). Run them. **A dense curve sample that fails direct triangulation falls back to
`SvgFlatten.planarize`, never silently drawing nothing.** `Geometry2D.triangulate_polygon` (plain
ear clipping) can genuinely fail on a heavily-refit boundary that's self-intersecting at SAMPLE
resolution even though the authored curve isn't — Subtract Z's chained-boolean output
(`.claude/docs/SUBTRACT.md`) is exactly this shape, and real bug (2026-09-19): one region alone
(~60k cells², a hood's main body) came back with an EMPTY triangulation, and `_draw_indexed_polygon`'s
`idx.is_empty()` guard silently skipped the whole fill while the boundary/outline (a separate draw
call, no triangulation involved) kept tracing fine — a shape that looks like it "lost its color"
while its selection outline still shows exactly where it is. `SvgFlatten.planarize(ring)` —
`Geometry2D.merge_polygons(ring, ring)`, self-unioning a ring resolves a self-crossing contour into
1+ simple pieces under Clipper's EVEN-ODD rule (Godot's binding, measured 2026-09-26: a loop wound
twice comes back as a hole -- the parity the atlas bake's containment test applies too) — was already written, tested,
and wired into the SVG kind's OWN node rendering for this exact failure mode (`_build_svg_entry`,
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
ring must be simple *as minted* at a fine sample (`LayerBorder._refit`).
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

**The canvas draws in retained layers; the art is recorded in WORLD space and moved on pan/zoom.**
`CanvasView` is five `_Layer` children in paint order: backdrop (grid, reference image), ART (every
fill -- faces, strokes, Lines, SVG nodes, tiling and in-place/whole-asset ghosts), outline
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
synchronously, by `doc.changed`): `_face_entry_trusted`, the selection highlight paths
(`_ensure_selection_highlight`, edges chained along each face loop, keyed by serial + `_sel_rev`),
per-edge samples, and per-vertex handle gates (`_vertex_gate`, also keyed by `_focus_rev`); (4) the
curve sample unit is sticky on the way out (`SAMPLE_UNIT_SLACK`) and the INNER_BORDER / textured
gradient bakes get a zoom-free polygon (`_bake_polygon`, fixed `BAKE_SAMPLE_UNIT`) -- their cache
keys used to be round-tripped through screen space, so every notch re-baked them (human: 54 ms/notch).
UV helpers and `_draw_linear_gradient_fill` take WORLD points. The `view_*` test seams still return
screen space by projecting the world caches on demand.

**Every persisted document mutation is an undo step.** Undo is whole-document JSON snapshots
(`features/history.gd`, entries built by `ToolContext.make_entry`), so "this edit isn't its own undo
step" is not achievable: a handler that mutates a persisted field without pushing gets silently
reverted by the next Ctrl+Z (which restores a snapshot predating it) *and* by the next Ctrl+Y (only
`History.push` clears the redo stack). The field can't be excluded from the snapshot either — it's
the same `to_json()` used for file IO. So a persisted field either becomes an undo step or moves out
of the document into app-only state (what per-row preview alpha did). Three contracts:
`begin_change()`+`end_change()` for anything touching geometry/paint; **`record_change()`** for a
metadata-only edit the caller finalizes itself — the Layers panel's name/side-tag/color-tag/
visibility/lock/`tint_target`/`use_parent_name`/`component_master` handlers, which can't use the pair
because several fire mid-press on a row's eye icon where `end_change()`'s synchronous
`_refresh_layers()` frees the row (and the resync trio would be pure waste); and **neither** for
rejected edits (`parent_name_conflict` etc. — a refusal mutates nothing, so a push would leave a dead
step), no-op re-applies, `_apply_render_category`'s non-current-document branch, the asset-store
`_on_fs_*` ops, the `Settings` half of the px-per-cell/curved-faces handlers, and app-only view aids.
Live previews collapse into one step via the rewind idiom (`RecolorSession.commit` is the reference:
wind back, push, apply once) — used by the gradient session and both opacity popups; `ReferencePanel`
grew a `drag_started`/`drag_ended` pair for it, since a bare `HSlider` has no commit moment.
`_undo`/`_redo` cancel live sessions before capturing `current`, pin `_doc.name` across the restore,
restore selection/edit focus/active layer/panel highlight from the entry's `"ui"` half (filtering ids
the restored doc no longer has), and finish through `end_change()` so Borders/Instances re-derive.
Full detail, including nudge coalescing and known gaps, in `.claude/docs/UNDO.md`.

**Terrain category reuses `tile_period`, no parallel field.** The `terrain` render category (see
`.claude/docs/TERRAINS.md`) needs a fixed square export size, which `AssetDocument.tile_period`
already was for any doc — a terrain asset just requires `tile_period > 0` (enforced at export,
Atlas Export skips a terrain asset with none rather than baking garbage). Seam-wrapped baking
(`TerrainWrap`) + a wrap-mode atlas gutter (`AtlasWriter._wrap_extend`) make the exported patch
genuinely tile with no visible seam; the game-side `TerrainAssets.Renderer.fill(region, cell_size)`
clips partial edge tiles by proportionally cropping both mesh and atlas UV, never leaving overhang
for the GPU to clip. The generated demo scene (`assets_demo.gd`) fills one band per exported
terrain family, drawn backmost, before scattering static/dynamic assets on top;
`tools/seed_terrain_demo.gd` seeds real sample terrain content headlessly. Terrain-to-terrain
transitions/autotiling remain deliberately deferred — see TERRAINS.md's "Explicitly out of scope."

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

**Subtract removes the front selected shape's area from the other selected shapes -- flush and
exact: afterwards they share NO area and the art renders as before.** The grid toolbar's Subtract button/panel (a third top-left overlay, joining
Filter/Stroke as a mutually-exclusive trio) is scoped by the raw FACE selection — an Illustrator
"Minus Front", which replaced the original layer-vs-layer `LayerSubtract` outright (layer
granularity forced a throwaway layer just to hold one cutter, and could not cut one sibling out of a
layer full of them). `ShapeSubtract.plan(doc, face_ids, min_area)` — pure, mutates nothing, pushes no
history — drives BOTH the live canvas preview and `ShapeSubtract.apply`, so what the preview shows
and what Apply commits can never drift apart (`FaceStroke.resolve`'s canvas-vs-bake guarantee,
applied to a preview-vs-commit pair). **"Front-most" is TRUE paint order** —
`doc.layers.order()` then `doc.faces.ids_in_layer`, `CanvasView`'s own draw iteration —
deliberately NOT `FaceStore.ids()`, which is insertion order and ignores both layer order and
`place_behind` (the trap `hull_faces`' own frontmost-wins loop still sits in). Legality is ONE
function, `ShapeSubtract.refusal`, returning a reason STRING rather than a bool — called by `plan`,
re-checked by `apply`, shown verbatim in the panel, since a greyed-out button can't say that the
every other pick is locked (the deliberate deviation from
`split_candidate_face`/`hull_candidate_faces`). Enablement itself follows Hull (Face/Shape mode,
2+ selected faces) but through the CHEAP `ShapeSubtract.eligible_count`, never `candidates()`'s
paint-order scan: it runs on every `SelectionModel.changed`, and Shape-mode select emits once PER
id — the same reason `editor_shell._queue_subtract_replan` defers the re-plan through
`call_deferred` instead of running one Clipper plan per emission. Every result
region is a brand-new face with FRESHLY MINTED vertices (`hull_faces`'s own rule); the source donates
fill/gradient(cloned)/stroke/pattern/tint_target/hidden/layer/z-slot but NOT name/side tags/
`use_parent_name`, and the original is deleted via `delete_outlines` LAST so its own Border rides
along. **A compound takes part as ONE shape**: as the cutter, every selected outline of the front
face's compound cuts (`candidates`' `cutters`); as a target, each outline is cut alone and every
piece joins that compound. A seam two faces share by position (a compound's pieces, a Split's halves)
must split at the SAME junctions on both sides or the bake loses the shared segment: the Stitcher
registers every junction on TWIN sides too, and `_add_seam_twins` adds an unselected twin face as a
passive source (`.claude/docs/COMPOUND_SHAPES.md` "Subtract and Hull work per outline"). A result region with a hole (a cutter fully enclosed in a target) is split into hole-free
pieces minted as ONE compound (`plan` entries' `compound`, see "The grid model has NO holes"); each
cut line is a straight BoundaryStitch source of its own (`BoundaryStitch.straight_source` +
`Stitcher.add`), so both pieces trace onto one shared side and the rebuild stays exact; result
rings are classified by `RegionBool.classify` (orientation), every stored loop CW-positive. The
log-mapped 0.001..1000 cells² slider (`ShapeSubtractPanel._slider_to_area`, GridFilterPanel's own
area-slider idiom over a FIXED absolute domain -- a foreground-perforated backdrop can legitimately
fragment into disconnected slivers spanning orders of magnitude, real case 2026-09-19) is an absolute
cells² floor on each result piece's area;
when every region of a face falls under the floor the face is deleted outright, counted as
`vanished`. **The cut is exact (2026-09-25, `ShapeSubtract._plan_exact`, both modes)**: Clipper has no
bezier boolean, so the cut runs on sampled rings, but every result ring is rebuilt by
`BoundaryStitch.Stitcher` ONLY from the source shapes' own sides -- the target's untouched edges and,
along the cut, the cutter's own curve -- each segment of Clipper's ring placed on the source it
follows, and every hand-over solved once as the true crossing of the two source curves (a plan-wide
junction registry). Every side is split at EVERY junction registered on it, and the faces that
survive Apply (the cutter, a shape kept whole) are split at the same junctions first
(`TopologyOps.split_edge_exact`, `plan.splits`): both sides of a seam are then the SAME curve pieces,
which is the only way the canvas (flatness-driven sampling per edge) and the bake draw a flush seam
without dropping pixels. No vertex is snapped on this path. The cutter therefore gains vertices (on
its own curve -- its outline does not change); a Border face, a bordered shape, a Component and a
locked layer are never split (their seams match only to sampling precision). A plain-Subtract result
the exact rebuild cannot describe falls back to the old refit (`_finish_regions` → `RingRefit`,
counted in `flattened`); Z leaves that shape whole. The preview is an additive ghost (`CanvasView.set_shape_ghost`,
bridged rings drawn uncached like `_draw_dup_scale_preview`) plus an app-only per-face hard-SKIP
(`_ghost_hidden`, the `_face_filter_dim` precedent) — NOT a document clone: there is no grid twin
of `CanvasView._svg_art_tree()`, and building one would mean redirecting five stores plus `Picker`
and duplicating four content-keyed caches. Apply re-runs `plan()` itself (a slider can beat the
panel's debounce) and is exactly one undo step, precondition-checked BEFORE `begin_change()` so a
no-op Apply pushes no dead step (`_on_svg_weld_confirmed`'s discipline); the panel closes and the
preview disarms BEFORE the mutation, since `end_change()`'s synchronous `_after_model_change` would
otherwise re-plan a ghost over geometry that was just committed. ESC cancels as the FIRST arm of
`_on_escape`'s cascade (`_tools.cancel_active()` can't see it — Subtract is not a tool); no new
`ShortcutActions` id and no new `ToolBar.Btn` value exist for it. **A second button on the same row,
"Subtract Z", runs `ShapeSubtract.plan_z` instead**: every selected shape loses what the selected
shapes IN FRONT of it cover (Illustrator's Pathfinder "Trim"), so the art renders identically and
only the hidden overdraw underneath — the stacked, mostly-invisible paths an `SvgToGrid` conversion
leaves behind — is removed. It returns the SAME plan dictionary (`cutter = -1`), which is what lets
the panel, ghost, `apply()`, undo and result-selection stay shared rather than forked;
`editor_shell._subtract_z` is the whole of the mode state and `_subtract_plan_for()` the ONE place
the two planners are chosen between, so preview and Apply can never diverge. Its own rules:
only a shape that genuinely HIDES what is behind it may cut (`_z_cutter` — visible, opaque layer,
opaque fill or all-opaque gradient stops; the deliberate opposite of plain Subtract, where any shape
may cut, because trimming to a see-through shape would delete art the user can see), and the
accumulating cuts run through `RegionBool.difference`, never `FaceStroke.difference`'s ring-by-ring
loop (overlapping front cutters make a hole-bearing intermediate result routine — the same reason
`LayerBorder` needs `RegionBool`). **Never go back to an underlap**: 2026-09-24 cut with every front
shape shrunk by 2 texels so a trimmed shape kept a hidden band under it (a flush seam cracked the
bake) -- the shapes still shared area and a thin front cut nothing, which the user rejected; the
crack is now fixed in the bake itself (`PolygonSdf.seam_masks`, see "Bake math"). Nothing visible
is dropped (`Z_DEFAULT_AREA` is the slider floor), and a shape with a Border or Stroke, or one whose
result will not rebuild, is left whole (`kept_*`) -- replacing it would drop the Border or stroke the
new seam. Its preview is the in-place ghost (opaque, at each shape's own paint slot, meshed by
`FillTriangulator`). Each front region is keyholed once (`RegionBool.with_key`): 27s -> 0.75s on a
77-hole outline (~1.8s with the exact rebuild); that outline is compound pieces now, and a whole
converted asset (maga5 239 faces, maga3_copy 204) plans in 1.2-1.5s. `tools/bench_subtract_z.gd -- --audit <asset...>`
measures the contract on real art (shared area and changed pixels after Apply). Full detail,
including every known gap (the refit fallback is not the authored curve, plain Subtract drops a cut
target's Border, pattern UV reseating), in `.claude/docs/SUBTRACT.md`.

**Simplify rewrites a face's loop IN PLACE; a survivor keeps its vertex id.** The grid toolbar's
Simplify button (the FOURTH top-left overlay, see below) reduces every selected shape's vertex count,
moving the detail the deleted vertices carried into curved edges, previewed live with a Strength
slider before Apply. Unlike `hull_faces`/`split_face`/`ShapeSubtract.apply`, it **mints nothing and
deletes no face**: `CurveReduce` (the grid kind's own reducer, `features/curve_reduce.gd`) keeps
every surviving anchor's position byte-exact, so a survivor maps back to the vertex id it came from
and `apply()` just calls `doc.faces.set_loop(fid, survivors)`. That preserves for free everything a
mint-and-delete has to hand-donate or drop — face id, `name`, side tags, `use_parent_name`, z-slot,
layer, fill/gradient/stroke/pattern/`tint_target`, `part_of`, and the live selection — and
means **no vertex ever moves**, so `snap_decimal`'s 0.1 grid is not involved at all. Eligibility is
correspondingly LOOSER than `hull_candidate_faces` (a compound part is fair game); only a
Border, a Shape Component master/instance, a locked layer and an already-minimal loop are refused.
Four rules are easy to break. (1) **`CurveReduce` is a PRIORITY-QUEUE reducer, own copy, not shared
with the SVG kind's `AnchorReduce`** (2026-09-22, replacing an earlier shared/`seed_tangents` design
that kinked survivors' handles, rounded real corners away, and placed survivors in vertex-index order
rather than by curvature) — fixed per-anchor tangents computed ONCE from the original geometry (a
smooth anchor shares one tangent both sides, G1 by construction; a corner keeps two, never blended),
a corner-guard cost term (a corner between legs longer than tolerance can never be removed), and a
binary min-heap that always removes the globally cheapest candidate first. **`BezierFit`/
`RingRefit.fit_ring` still cannot do this job**: its all-corner fast path returns a hand-authored
polygon byte-identical, and `_effective_tolerance` silently caps tolerance at 10% of the bbox
diagonal. (2) **A welded neighbour's edge is protected by `forbidden` anchor-pairs, not a whole-shape
refusal** — `ShapeSimplify._foreign_edge_pairs` marks the loop-index pairs an OTHER edge already
connects; a candidate whose current neighbours exactly match one costs `INF` in `CurveReduce
._recost`, so only that ONE vertex stays pinned while the rest of the shape reduces normally —
replacing the old design's all-or-nothing `RETRY_FRACTIONS`-driven `blocked` skip. **Cross-plan
`claimed` sides (a sibling face's own new side, reserved this same `plan()` call) are deliberately
checked SEPARATELY, by `_hijacks_claimed` on the replayed result, never folded into the cacheable
`forbidden` set** — `claimed` changes on every strength tick (it depends on which faces THIS
tolerance accepts), and folding it into the `ShapeSimplify.Cache` key busted the cache on every
single tick, measured at 32 SECONDS for a 10-tick slider drag over a real 298-face asset
(2026-09-22, reported as the editor hanging after Apply) — `forbidden` itself stays purely STATIC
(only real, already-existing foreign edges) so it is safe to cache. (3) **Pinning is what makes
deletion safe** — a vertex shared with another face (by id, or by POSITION: a seam twin), used by a Line, carrying a third edge, or
holding an explicit vertex colour never drops, which by construction leaves a droppable vertex owned
by this face alone with exactly its own two edges, so `apply()` needs no orphan check. (4) **The
result must pass `RingRefit.is_simple_ring`** (ear clipping itself, never a separate test) or the
face loses its fill on canvas — `_plan_face` walks `RETRY_FRACTIONS` (kept at the OLD system's
3-rung granularity, not a finer ladder an earlier draft shipped with — ear clipping is real work
that runs once per rung ATTEMPTED, and that cost multiplies by the whole selection's size regardless
of how cheap each rung's own `CurveReduce.at()` REPLAY is) and leaves a face untouched rather than
mint a self-crossing loop. `ShapeSimplify.Cache`, owned per panel session by `editor_shell`,
memoizes each face's `CurveReduce.build()` across a slider's debounced ticks (~80× faster warm than
cold for an isolated face; a whole 298-face converted asset previews in ~2.4s first tick, ~0.25s
after). **A strength is a drift in EXPORT PIXELS**: `tolerance_for(strength, px_per_cell)` scales the
cell span by 16 / px_per_cell, the `scale_grid_up`/`SvgToGrid` invariant, so a ×16 converted asset
simplifies like its unscaled original (in plain cells it got 1/16 of the effect); the cache cap and
the ring sampling density (`sample_unit_for`) follow the same ratio. `editor_shell._refresh_simplify_preview` skips calling `plan()` at all above
`ShapeSimplify.LIVE_PREVIEW_ANCHOR_BUDGET` (8000 total anchors); Apply always runs the real thing
regardless of that skip, and passes `with_ghost = false` (so does FitCanvas) since it never draws
it. The canvas ghost draws IN PLACE (`CanvasView.set_shape_ghost_in_place` — each replaced face's
ring at that face's own paint-order slot, opaque, true z-order, reusing the triangle list the
simple-ring check already computed, plus a thin outline and a dot per survivor). The panel hides the
amber selection outline AND the selected edges' pinned curve handles while open
(`CanvasView.set_selection_outline_hidden`) so the ghost's own preview reads clearly — both undone by
every close path (`editor_shell._close_simplify`). The top-left overlay trio became a QUARTET (a
QUINTET once Fit Canvas joined) routed through `editor_shell._close_top_left_overlays` — which is why
`_close_subtract`/`_close_simplify` must disarm the ghost (and, for Simplify, the outline hide) ONLY
while their own panel is visible, or the closer wipes state its sibling just armed. A Border on a
simplified shape freezes (`resync_borders` skips a loop-size mismatch), the same documented outcome
`insert_vertex_on_edge`/`dissolve_vertex` already have; the panel warns. Full detail in
`.claude/docs/SIMPLIFY.md`.

**Fit Canvas resizes the whole asset onto a smaller power-of-two cell frame; the plan runs on a clone
and Apply restores its snapshot.** The grid toolbar's Fit button (the old Scale's slot — the
wheel-driven Scale, its popup, F1/F2, Ctrl+Wheel and per-selection scaling were REMOVED outright) opens
the fifth top-left overlay: a target slider over `FitCanvas.ladder` (powers of two from 8 up to, but
excluding, the asset's longest side), a Detail slider, a Whole cells checkbox. The unit is the export
frame in cells because `sdf_bake_dims` (`longest*8`, capped at 256 texels) makes it decide both the
texture size and the texels per cell — an asset over 32 cells pays for detail the bake cannot
reconstruct, and fitting it down loses no baked resolution. Five rules are easy to break. (1)
**`FitCanvas.plan` is pure and runs on a scratch `AssetDocument`** (snapshot round trip, reference PNG
stripped), so the frame, vertex counts and ghost are MEASURED — `ExportBounds` rounds outward and adds
slack + stroke reach, which no formula predicts — and **`apply` restores that very snapshot** (name
pinned, live `ReferenceImage` re-attached, a fingerprint `stamp` refuses a stale plan), so preview ==
commit by construction; the shell filters selection through `_apply_ui_state` before `end_change`. Not
the document-clone RENDERING rejected for Subtract — the canvas only ever receives flat rings. (2)
**Pipeline order: strip Layer Borders -> `ShapeSimplify.plan_tol` at `tolerance_for(target)` (target-frame
texels, so Detail means "texels of the finished sprite") -> bisect the largest factor whose MEASURED frame
fits -> `scale_whole_document` -> optional whole-cell snap -> resync -> snap repair (collapsing slivers)
-> stacked-corner merge -> snap repair (self-crossings) -> audit -> rebuild Layer Borders.** A Layer Border
is a 0.01-precision rim that cannot survive the 0.1 snap, so it is rebuilt from the layer recipe, never
scaled. (3) **`scale_whole_document` is now complete**: a `pivot`
(the origin for a `tile_period` doc), face/Line stroke widths, Component `instance_offset` anchors,
a per-shape Border's `border_width` (its outward offset, `FaceData.border_width`, 1 cell until a scale) and
`border_offsets`, and the reference rect all scale — the old Scale left every one behind; an unscaled Border
rim made the frame search crush maga_cc 86x chasing miter spikes that never shrank. (4) **A 0.1-grid
weld is never a reason to refuse**: a global weld test refused a real 340-vertex creature at a 4.5%
shrink. What the snap breaks is first REPAIRED ON the 0.1 grid (`SnapRepair`, `features/snap_repair.gd`: a
vertex moved to another corner of its own exact position's 0.1 cell, else a crossing bow shrunk toward
straight, a seam twin (same position, other id) always moved with it, never a move that stops a protected neighbour drawing, undone whole when it fails; a Component
MASTER's vertices may move -- ids survive and the resync carries the fix into its instances) -- the same
factor unsnapped broke 0 of maga5.5_grid's 294 faces, snapped it broke 20, the repair keeps all 16 that are
over a target texel (2026-09-24). Only faces at least one target texel big are repaired: a sub-texel speck
is dropped, never inflated to the grid. What is left is dropped -- consecutive stacked corners of one face
merged (only when that face alone owns both), a shape under 3 distinct corners removed and COUNTED, a
self-crossing one counted -- and `can_scale_target` is keyed by source position with a 0.005
coincidence epsilon, so a Split's twin vertices and float noise are no weld. (5) **The ghost is exclusive**,
and fills through the canvas's own `FillTriangulator`: `CanvasView.set_asset_ghost` makes
`_draw()` stop after the grid so nothing draws under or over it, with triangle lists computed once by the
planner. Simplify skips faces in a Component tree (their vertices are addressed by id from the instances'
maps). Full detail, real-asset numbers and known gaps in `.claude/docs/FIT_CANVAS.md`.

**Full-path name uniqueness.** No two shape elements on an asset may resolve to the same full path
— its layer chain (max one level of nesting) down to its own name, e.g. `Body/Arm/Left`. A
collision auto-suffixes the LATER element with `_2`, `_3`, ... via the one shared primitive,
`TopologyOps.unique_child_name` (no zero-padding — a plain `_2` beats a wider `_002` for what's
almost always a single digit); the bare name always wins first, and a gap in the
existing suffixes is filled before a new one is appended past the highest. An unnamed layer/shape's
own fallback text ("Layer N" by global id, "Shape N" by per-layer position) is already unique by
construction, so only an EXPLICIT, non-empty name ever collides (compound parts have no row and
are excluded). Two existing patterns are deliberately
NOT touched by this, because both already show identical text between siblings ON PURPOSE,
distinguished by a badge rather than the text itself: a shape using the "Parent-name pattern" (its
own `parent_name_conflict` tag-tuple check already governs it) is excluded from
`TopologyOps.dedupe_shape_sibling_name`'s comparison entirely, and a "Directional duplicate naming"
tagged layer pair (e.g. `"eye"`(left) / `"eye"`(right)) only collides against a sibling sharing its
exact `(side, side_v, side_r)` tuple too — only untagged siblings sharing a name (or two siblings
tagged identically) are a genuine collision; running the one-time migration below against the
shipped `human` asset confirmed its two `"ear"`/two `"eye"`/two `"eyebrown"` sub-layer pairs are
each correctly left/right-tagged already, so it fixed nothing there — a real bug would look exactly
like that pair but untagged. Wired into `editor_shell._on_layer_rename`/`_on_shape_rename_requested`,
and `TopologyOps.duplicate_layer`'s `"<name> copy"` fallback;
`TopologyOps.commit_duplicate_scaled`'s own pre-existing whole-document shape-name dedupe
(`_incremented_shape_name`) got its suffix separator unified to `_N` too (was `" N"`, a bare
space) without changing its broader scope. A MOVE is the other way a full path changes:
`TopologyOps._dedupe_shape_name_after_layer_change` re-checks a shape after `move_shape_to_layer`/
`move_selection_to_layer`/`merge_layer_down`/`ungroup` reassign its `.layer` field, and
`move_layer_to_parent` re-checks a reparented layer's name against its new sibling set the same way
`duplicate_layer` does. Component instances (live-mirrored, always carrying their master's name
every tick, see COMPONENTS.md) and copy/paste (never copies `.name` onto the pasted face at all)
are deliberately left out — neither can produce a real collision. `tools/dedupe_names.gd` is the
one-time migration that applied this retroactively to every asset already in `library.svgartdb`.
Full detail in `.claude/docs/NAME_UNIQUENESS.md`.

# Response Rules
- Be terse. No filler.
- One-sentence answers when possible.
- No trailing summaries of what you just did.
- Skip "Here's what I did..." preambles.
- Code changes: show only diff, not whole file.
- Don't repeat question before answering.
