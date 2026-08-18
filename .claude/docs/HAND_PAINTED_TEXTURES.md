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

**2026-08-18 redesign: texture stopped being a third paint-kind alternative and became an
independent overlay, painted OVER by whichever tint (flat or gradient) the face already has — see
CLAUDE.md "Hand-painted texture fill" for the full architecture change.** Reverses this doc's
original "gradient always wins over both, pattern_recipe is mutually exclusive with gradient/flat"
framing below, which described the pre-2026-08-18 model. Current priority in
`CanvasView._draw_face_fill`: `pattern_recipe != -1` and the recipe resolves → the linked recipe's
pattern, tinted OVER by whichever tint the face has (gradient → a genuine per-pixel spatial
composite, `TexturedGradientBaker`; flat → the recipe's own shader-uniform bake, unchanged from
before); else `gradient != null` → plain gradient fill (unchanged); else the implicit
`TextureLibrary.recipe_for_color(fill)` marker-match (unchanged); else flat `fill`. Every pattern
branch falls back to the face's own tint alone while its bake is still in flight, or if a linked
recipe id no longer resolves. See "Gradient tint over a linked texture" below for the new composite.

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
to mean anything; nothing stops a recipe from being used both ways (the Draw-dock `TexturePanel`'s
marker-color-pick shortcut for Flat painting was dropped 2026-08-18 outright, though — see below).
A Draw-dock `TexturePanel` row click always arms the recipe as `ctx.pattern_recipe`
(`TextureWorkspace._on_recipe_selected`) now — the old "means different things depending on which
Paint-column accordion section is open" branching is gone along with the accordion itself. Deleting
a recipe (`TextureWorkspace.recipe_deleted`) unlinks it from the *currently open* document's faces
only (mirrors `OutlineStylesController`'s own edge-unlink-on-delete scope) — a document that isn't
open right now just degrades gracefully to its own tint alone next time it's opened/exported, same
as any other dangling/missing link.

**`FaceData.pattern_recipe`, independent of tint (2026-08-18)** — `FaceData.PaintKind` dropped its
`PATTERN` member; `paint_kind()` was renamed `tint_kind()` (`FLAT`/`GRADIENT` only) and a new
`has_texture() -> bool` reports the link separately. Applying "Paint as Texture" (`ui/
texture_apply_bar.gd`, top of the Textures column — moved out of the old Paint column accordion
entirely) is a one-shot action (`PaintApply.apply_texture`, `features/paint_apply.gd`) over the
current selection — `FaceStore.set_pattern(id, ctx.pattern_recipe)` per face (no more `tint` param:
linking a texture never touches `fill`/`gradient` anymore), one undo step covering the whole
selection, no-op if no recipe has been armed yet. `FaceStore.set_fill`/`set_gradient` no longer
clear `pattern_recipe`, and `set_pattern` no longer touches `fill`/`gradient` — texture and tint are
two fully independent axes now (tint itself stays exclusive: flat XOR gradient, unchanged). The old
Paint-column `Btn.PATTERN`/`Alt+G` "Set to Texture" trigger moved to `TextureApplyBar`'s own button
(same shortcut id, same keycap) — see CLAUDE.md's "Paint column" standing decision.

## Gradient tint over a linked texture (2026-08-18)

The one genuinely new rendering path this redesign needed: a gradient-tinted face with a linked
texture must show the gradient sweeping across the pattern (a true per-pixel spatial composite),
not a single flattened color — flat-tint-over-texture already worked before (a constant shader
uniform) and is untouched.

**Editor preview**: `features/textured_gradient_baker.gd` (`TexturedGradientBaker`, owned by
`CanvasView`) bakes the recipe NEUTRAL (white, via the shared `TextureBaker.bake_now`) once, then
rasterizes a 128×128 composite `Image` over the face's own world-space bounding box, multiplying
each texel's wrapped pattern sample by the gradient's color at that same world point (`fg.axis_t`
+ `fg.to_gradient().sample(t)`, the same idiom `StrokeBoundarySampler`'s atlas-export "paint"
callable already uses) — straight (non-premultiplied) alpha, since it feeds an ordinary
`draw_colored_polygon` call. Cached by content hash (recipe id + gradient JSON + bbox), same
lazily-queued polling-cache shape `TextureBaker`/`GradientBaker` use. `CanvasView._draw_face_fill`
draws the composite with plain bbox-relative 0..1 UVs (`_bbox_uvs`) instead of the tiled pattern UVs
`_face_uvs` uses, since tiling is already baked into the composite image.

**Atlas Export baking**: additive branch in `features/polygon_sdf.gd`'s `bake_color` — when a
pixel's face has BOTH a valid `paint[idx]` gradient sampler AND a `pattern_images[idx]` (now
possible: `StrokeBoundarySampler.build` reports `pattern_recipe_ids` unconditionally instead of
forcing `-1` whenever a gradient is set), the pattern is sampled (existing wrapped-UV math) then
multiplied component-wise by the gradient's color at that point. The three pre-existing branches
(pure gradient / pure flat+texture / pure flat) are untouched. `AtlasExportCoordinator
._build_pattern_arrays` bakes a gradient-tinted face's pattern image with `Color.WHITE` (neutral)
specifically so this multiply reproduces the tint exactly — a flat-tinted face keeps baking with its
own actual tint color via the shader uniform, unchanged.

**Accepted tradeoff**: the composite always externally multiplies, regardless of whether the
recipe's own graph actually wires a `Paint Color` node — a recipe that ignores tint under flat
painting would still get gradient-multiplied here. Confirmed acceptable by the user when this was
designed (the alternative — per-pixel varying shader uniforms — isn't supported by the bake
pipeline).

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
A gradient-tinted face with a linked texture composites for real (see "Gradient tint over a linked
texture" above, 2026-08-18) — *marker-matched* texture-recipe fills (the implicit, unlinked path)
still degrade to a flat swatch under this pipeline, an unrelated pre-existing gap.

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
three entry points), `FaceData` (+`pattern_recipe: int = -1`; `PaintKind` dropped `PATTERN`,
`paint_kind()`→`tint_kind()`, +`has_texture()`), `FaceStore` (+`set_pattern`/`clear_pattern`/
`has_pattern` — no longer mutual-exclusion lines, texture independent of tint since 2026-08-18),
`PolygonSdf` (`bake_color` +`pattern_images`/`pattern_uv_scale`/`paint`, +the gradient×pattern
composite branch), `AssetDocument` (FORMAT_VERSION 42).

Feature (`features/`): `TextureBaker` (+tint param, widened cache key, `bake_now`),
`TexturedGradientBaker` (new, 2026-08-18 — the gradient-over-texture editor-preview composite baker),
`FaceBoundarySampler` (+`pattern_recipe_ids`), `StrokeBoundarySampler` (`pattern_recipe_ids` now
independent of `paint`/gradient), `ToolContext` (+`pattern_recipe`; `active_paint_kind` removed
2026-08-18 — nothing consumes it anymore), `PaintApply` (`apply_texture` no longer takes/sets a tint).

Coordinator (`main/`): `TextureWorkspace` (`_on_recipe_selected` simplified 2026-08-18 to always arm
`ctx.pattern_recipe`, no more accordion-section branch; `paint_color_selected` signal removed),
`AtlasExportCoordinator` (own `_pattern_baker`, `_build_pattern_arrays` — now bakes a gradient-tinted
face's pattern neutral), `editor_shell.gd` (Textures-column `TextureApplyBar` wiring,
`_on_pattern_recipe_deleted`, awaited close-flush).

Core (`core/`): `Autosaver.flush()` awaits its flush action.

UI (`ui/`): `CanvasView._draw_face_fill` (pattern-first branching, gradient×texture composite path),
`ui/paint_panel.gd` (Flat/Gradient only, Texture moved out), `ui/texture_apply_bar.gd` (new,
2026-08-18 — "Paint as Texture" trigger + armed/linked recipe read-outs, top of the Textures column).
