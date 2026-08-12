# Hand-painted texture fill — explicit id-link, baked into export

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just a short pointer). Sibling feature
to `TEXTURES.md`'s "Texturized colors" — reuses that feature's whole node-graph authoring engine,
but resolves and ships completely differently. Read `TEXTURES.md` first; this doc only covers what's
different.

## What it is

A per-face fill option: link a face to a `TextureRecipe`'s node-graph pattern (the same
`TextureGraph`/`TextureNodeTypes`/`ShaderCodegen` engine Texturized colors uses to author patterns),
then paint it with any tint color — the pattern renders multiplied/mixed by that color wherever the
recipe's graph references the new `paint_color` node. Two resolution mechanisms now share the one
`TextureRecipe`/`TextureLibrary`, and a single recipe can be used either way:

- **Texturized colors (existing)**: implicit, by matching a face's flat `fill` against a recipe's
  `marker_color`; resolved by a shared runtime game shader (`ShaderCodegen.library_shader`); never
  baked into the exported SVG or atlas — the game recognizes the pattern from bare rasterized pixels.
- **Hand-painted texture (this feature)**: explicit, via `FaceData.pattern_recipe: int` (an id-link,
  mirrors `EdgeData.style`'s shape) + `FaceData.fill` as the literal chosen tint. Baked into real
  pixels at both editor-draw time and export time — no runtime game shader involved, no marker-color
  matching, no collision risk with existing marker colors.

## Standing decision

**An explicit `pattern_recipe` link always wins over the implicit marker-color match, and gradient
always wins over both.** `CanvasView._draw_face_fill`'s priority: `gradient != null` → gradient;
else `pattern_recipe != -1` → the linked recipe's pattern tinted by `fill` (falls back to flat `fill`
if the recipe is missing or its bake isn't ready yet, same "flat while baking" convention the
marker-match branch already had); else `TextureLibrary.recipe_for_color(fill)` marker-match
(unchanged); else flat `fill`. An explicit user choice must never be silently reinterpreted through
an unrelated color coincidence — this is why the id-link is checked *before* the marker-color lookup,
not folded into it.

**New `paint_color` node type** (`TextureNodeTypes.TYPE_PAINT_COLOR`) — zero inputs, VEC4 output,
GLSL `vec4 %s = paint_color;`. `ShaderCodegen` declares `uniform vec4 paint_color = vec4(1.0);`
unconditionally in all three shader entry points (`preview_shader`/`library_shader`/
`node_preview_shader`) rather than adding a second codegen path — one line, always safe (defaults to
white/no-op), and a recipe using this node still "works" (harmlessly, as white) if it's ever painted
through the old marker-match path instead. `TextureBaker.get_texture(recipe, tint)` sets this uniform
per bake; its cache/pending keys are `"<recipe id>:<tint hex>"` (not bare recipe id) since the whole
point is one recipe reused with many different tints across faces — a bare-id key would make
differently-tinted faces sharing a recipe thrash each other's one cache entry every fetch. Callers
that never pass a tint (the existing marker-match draw path, panel thumbnails) get the stable
default-white key, byte-identical behavior to before this field existed.

**No resolved-cache fields on `FaceData` beyond `pattern_recipe` + reusing `fill` as the tint** —
unlike `EdgeData`'s scalar outline-style caches, what a pattern "resolves to" is a whole rendered
`Image`, not sane to store in the project JSON. Both `CanvasView` and the export baker look the
library up live at draw/export time (`TextureLibrary.get_recipe(pattern_recipe)`), mirroring the
existing marker-match branch's own live lookup one branch below it.

**Reuses `TextureLibrary`/`TexturePanel`/`TextureGraphEditor`/`TextureWorkspace` wholesale — no
second library.** A recipe intended for hand-painted use just doesn't need its `marker_color` field
to mean anything; nothing stops a recipe from being used both ways. A `TexturePanel` row click means
different things depending on which Paint-column accordion section is open
(`ctx.active_paint_kind`, `FaceData.PaintKind` — renamed from `PaintTool.PaintMode`/`ctx.paint_mode`
2026-08-12): Flat picks the recipe's `marker_color` to paint with (unchanged); Texture links the
recipe as `ctx.pattern_recipe`, leaving the separately-chosen tint (the Paint column's color picker,
`ctx.color`) untouched (`TextureWorkspace._on_recipe_selected`, gated by a `set_context(ctx)` wiring
call from `editor_shell.gd`). Deleting a recipe (`TextureWorkspace.recipe_deleted`) unlinks it from
the *currently open* document's faces only (mirrors `OutlineStylesController`'s own edge-unlink-
on-delete scope) — a document that isn't open right now just degrades gracefully to flat fill next
time it's opened/exported, same as any other dangling/missing link.

**`FaceData.PaintKind.PATTERN`** (`documents/face_data.gd`) — third paint kind alongside
FLAT/GRADIENT (`paint_kind()`, resolved from `gradient`/`pattern_recipe`). Applying it is a one-shot
"Set to Texture" action (`PaintApply.apply_texture`, `features/paint_apply.gd`) over the current
selection — `FaceStore.set_pattern(id, ctx.pattern_recipe, ctx.color)` per face, one undo step
covering the whole selection, no-op if no recipe has been picked yet. No more click-to-paint tool
(`PaintTool.PaintMode.PATTERN`/`Id.PATTERN` are gone — see CLAUDE.md's "Paint column" standing
decision). `FaceStore.set_fill`/`set_gradient` each clear `pattern_recipe`; `set_pattern` clears
`gradient` — three-way mutual exclusion, `fill` always populated. Paint column button `Btn.PATTERN`
(default key `Alt+G`, glyph: an outlined swatch scattered with speckles) is now a momentary "Set to
Texture" trigger, not a tool-switch button.

## Export baking — the part that doesn't reuse anything

Texturized colors deliberately ships as a runtime shader, *not* baked pixels, because the exported
`.svg` is rasterized by Godot's thorvg importer before the game ever sees it — nothing but pixels
survive that step (see `TEXTURES.md`). Hand-painted texture fill takes the opposite path: it must
show up as real pixels in the shipped **Atlas Export** output (`.claude/docs/ATLAS_EXPORT.md`,
`.claude/docs/PREVIEW_CRISP_EDGES.md`), which is the one game asset export path now — flat `.svg`
export was retired.

`PolygonSdf.bake_color`'s known, previously-accepted gap ("stores one flat swatch per face... a
gradient or texture-recipe fill degrades to one representative color", `PREVIEW_CRISP_EDGES.md`) is
closed **specifically for hand-painted-texture faces** by two new optional trailing params:
`pattern_images: Array[Image]`/`pattern_uv_scale: Array[float]`, same order/index as `colors`. After
the existing `nearest_polygon_index` picks the winning face, a non-null `pattern_images[idx]` gets
nearest-sampled at `p / pattern_uv_scale[idx]` (wrapped into 0..1) instead of using the flat color —
the same kind of hard, unblended per-texel pick `bake_color` already does for *which face* wins, one
layer deeper. `pattern_uv_scale = recipe.tiling / doc.px_per_cell`, matching `CanvasView._face_uvs`'s
own UV formula exactly, so the shipped atlas tiles at the same density the editor preview shows.
Gradients and *marker-matched* texture-recipe fills still degrade to a flat swatch under this
pipeline — that pre-existing, separate gap is untouched by this feature.

`FaceBoundarySampler.pattern_recipe_ids(doc)` — new, same order/index as `polygons()`/
`fill_colors()`, feeds `AtlasExportCoordinator` which face needs a real bake.

`AtlasExportCoordinator` owns its **own** `TextureBaker` instance (`_pattern_baker`) — deliberately
*not* the shell's live-editing `TextureWorkspace.baker`. Export runs off its own independent
debounce and can fire mid-edit; sharing one single-SubViewport/one-bake-at-a-time queue would make
live-preview and export bakes stutter/starve each other. Per `run_export` call, a `pattern_cache`
dict (keyed `"<recipe id>:<tint hex>"`) memoizes one bake per (recipe, tint) pair across the *whole*
batch — the same recipe+tint combo reused across many faces/files only ever renders once.
`TextureBaker.bake_now(recipe, tint) -> Image` is the new uncached, unqueued, one-shot render path
this needs (vs. `get_texture`'s polling-cache shape, built for a redraw loop).

**The one structural blocker this required**: baking real pixels needs `await`ing GPU frames, but
`Autosaver.flush()` used to call its flush action fully synchronously. Fixed by widening one line —
`var ok: bool = await _flush_action.call()` — safe for the two other `Autosaver` consumers (document
save, texture/outline library save) since `await` on an already-resolved value returns immediately,
no behavior change. `AtlasExportCoordinator.run_export` and `editor_shell._run_export` are both
coroutines now, but neither actually suspends for a project with zero hand-painted-texture faces —
export timing is unaffected until the feature is actually used. (`_run_export` was `_run_auto_export`
until 2026-08-04, when export stopped auto-firing on a debounce and became manual-only — see
`ATLAS_EXPORT.md`; `_export_saver` itself, including this coroutine plumbing, is unaffected by that
change. `editor_shell._notification(NOTIFICATION_WM_CLOSE_REQUEST)` no longer flushes `_export_saver`
at all as of the same change — a pending export just waits for the next explicit export instead of
blocking quit.)

## Known, accepted v1 gaps

- **`tools/export_game_assets.gd`** (the standalone `--headless --script` dev tool) cannot support
  this — Godot headless mode has no working GPU/`RenderingServer` context, a platform constraint, not
  a design gap. A linked face there just degrades to its flat `fill`.
- **The Preview dock's own Crisp toggle** (`GamePreviewRenderer`) still shows hand-painted-texture
  faces as a flat swatch — it calls the same `PolygonSdf.bake_color` but isn't wired to the new
  params yet. Small, mechanical follow-up (same `pattern_recipe_ids`/`bake_now` pieces) — the Preview
  dock will not WYSIWYG-match the shipped atlas for these faces until it lands.
- **A minor phase-shift** is possible between the editor canvas preview and the shipped atlas for a
  position-sensitive pattern (checker/stripes): `AtlasExportCoordinator` translates polygons by
  `-bounds.position` before baking, `CanvasView` doesn't. Tiling *density* matches exactly; only the
  repeat-boundary phase could differ slightly. No in-app side-by-side comparison UI exists where this
  would ever be visible.
- **Per-layer default was explicitly out of scope** for v1 — this is per-shape (face) only, same as
  every other fill feature in this codebase. `LayerData` gained no new fields.

## File map

Data (`documents/`): `TextureNodeTypes` (+`TYPE_PAINT_COLOR`), `ShaderCodegen` (+uniform decl in all
three entry points), `FaceData` (+`pattern_recipe: int = -1`), `FaceStore` (+`set_pattern`/
`clear_pattern`/`has_pattern`, mutual-exclusion lines in `set_fill`/`set_gradient`), `PolygonSdf`
(`bake_color` +`pattern_images`/`pattern_uv_scale`), `AssetDocument` (FORMAT_VERSION 24).

Feature (`features/`): `TextureBaker` (+tint param, widened cache key, `bake_now`),
`FaceBoundarySampler` (+`pattern_recipe_ids`), `ToolContext` (+`pattern_recipe`), `PaintTool`
(+`PaintMode.PATTERN`, `_paint_pattern`), `ToolController` (+`Id.PATTERN`), `ShortcutActions`
(+`TOOL_PATTERN`).

Coordinator (`main/`): `TextureWorkspace` (+`set_context`, +`recipe_deleted` signal, mode-aware
`_on_recipe_selected`), `AtlasExportCoordinator` (own `_pattern_baker`, `_build_pattern_arrays`),
`editor_shell.gd` (Btn/Id wiring, `_on_pattern_recipe_deleted`, awaited close-flush).

Core (`core/`): `Autosaver.flush()` awaits its flush action.

UI (`ui/`): `CanvasView._draw_face_fill` (new branch), `ToolBar`/`ToolButton` (`Btn.PATTERN` /
`Glyph.PATTERN`).
