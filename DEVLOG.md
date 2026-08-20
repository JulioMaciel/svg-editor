# DEVLOG

Dated, append-only implementation history. Newest entries at the top. See `CLAUDE.md` for the
durable rules/architecture and `TODO.md` for forward-looking candidates.

---

## 2026-08-20 (11) — Fix (10)'s scale was right, resolution wasn't: fixed 128² bake vs. Godot's live per-pixel shader

Next comparison screenshot, after (10)'s scale fix landed: much closer, but Godot's render still
showed visibly more/smaller/crisper dots than the editor's — "probably just need a bit more of UV
refinement" was the report, but the actual cause was resolution, not UV math. Worked out the real
numbers from the reported face (`projects/library.svgartdb` face 76: recipe 5 "Speckled Stone",
tiling 18px; doc `px_per_cell` 16; loop bbox ~19×18 grid cells ⇒ ~304×288 real pixels ⇒ ~17 tile
periods across the shape's width) — `TexturedVertexColorBaker`/`TexturedGradientBaker` both
pre-rasterize their composite into a fixed 128×128 `Image` regardless of how big the shape actually
is on screen, then stretch that over the polygon via UVs. Godot's own `library_shader` instead
evaluates the recipe function fresh per SCREEN pixel every frame, so it's always at full display
resolution regardless of zoom — the editor's fixed-128 bake was a real downsampling relative to
that, worse the more the user zoomed in (screen size grows, bake stays fixed).

Fixed by deriving each composite's bake resolution from the shape's own real-pixel extent
(`bbox.size * px_per_cell`, clamped `[64, 512]` to bound memory/CPU cost) instead of a hardcoded
128 — still an approximation (fixed at bake time, not re-derived per zoom level the way the live
shader is), but now tracks actual content size. No cache-key change needed, since the derived size
is purely a function of data the key already covers. See `.claude/docs/VERTEX_COLORS.md` "Fix (11)"
for the full writeup; existing regression tests from (10) already exercise this code path and still
pass unchanged (resolution doesn't change what the tests assert, just how many texels back it).

---

## 2026-08-20 (10) — Fix (9)'s composite appeared but wrong scale: missing `* px_per_cell`

Once (9) made the vertex-color/gradient + linked-texture composite actually render, the next report
was scale, not visibility: "on the app the texture looks largely expanded and smooth, while on
Godot, the texture looks hard and compacted." Diagnosed via a temporary `[dbg:vctex]` DebugLog line
at the `CanvasView._draw_face_fill` decision point (per `.claude/docs/SESSION_LOG.md`'s workflow) —
confirmed the composite branch WAS executing and returning a real texture every frame
(`pattern_ready=true composite=true`, steady state), which narrowed the bug from "never composites"
to "composites wrong," and a fresh screenshot request got the actual visual comparison needed to
pin it down.

Root cause: `TexturedVertexColorBaker`/`TexturedGradientBaker` both computed `pat_uv := world /
tiling` with `world` in grid-cell units, but `recipe.tiling` is defined in real pixels
(`ShaderCodegen`'s `pixel_uv / tiling` convention) — missing the `* px_per_cell` conversion
`CanvasView._face_uvs` already does for the plain (non-composited) pattern path. Stretched the
pattern `px_per_cell`x too large. `PolygonSdf.bake_color` (export) never had this bug — its sample
point is already real pixel coordinates by construction, so no separate conversion was ever needed.

Fixed by threading `px_per_cell` into both classes' UV math (`TexturedVertexColorBaker` reads
`doc.px_per_cell` directly, already had `doc`; `TexturedGradientBaker.get_texture`/`_key` gained an
explicit `px_per_cell: float` param). Added a frequency-based regression test to both
`*_baker_test.gd` files: bake a synthetic checkerboard pattern with every tint pinned flat, assert
the composite shows far more scanline transitions than the pre-fix math could produce. Also fixed an
unrelated latent test-hygiene bug found while rerunning the suite:
`textured_gradient_baker_test.gd`'s pattern-not-yet-baked test used an unmounted `TextureBaker`,
crashing on `create_from_image(null)` when its queued bake coroutine resumed during teardown — same
class of bug `textured_vertex_color_baker_test.gd` already had fixed via `_mount(tb)`, applied here
too. See `.claude/docs/VERTEX_COLORS.md` "Fix (10)" for the full writeup.

---

## 2026-08-19 (9) — Fix (8)'s real bug: wrong TextureBaker entry point, texture never appeared

Follow-up report: "texture still not visible on app canvas" — (8) shipped a compositor but nothing
ever showed up. Root cause: `TexturedVertexColorBaker._bake()` called `TextureBaker.bake_now(recipe,
Color.WHITE)`, a low-level primitive `TextureBaker`'s own doc comment explicitly scopes to "a
direct one-shot `await`... not the polling-cache shape `get_texture` is built for a redraw loop."
Calling it from an async method that's itself re-invoked on every canvas redraw bypasses
`TextureBaker`'s own queue/`_baking` serialization entirely, directly mutating the one shared
`_rect.material`/`_viewport` that `TextureBaker`'s real queued bakes (every OTHER textured face on
the canvas) are also actively touching — racing against them instead of sharing one orderly queue.

`TexturedGradientBaker` had the identical defect — its own doc comment even claimed the neutral
pattern bake was "via the shared TextureBaker so the two share one cache/queue," but the code also
called `bake_now`, not `get_texture`. Found while root-causing this report, fixed alongside rather
than left as a second copy of the same mistake, per the standing "check whether the sibling feature
has the same bug" habit this whole vertex-color chain of fixes has been building.

Fixed both by switching to `TextureBaker.get_texture(recipe, Color.WHITE)` — the real queued/
cached, redraw-loop-safe entry point. This made both classes synchronous: no bake of their own to
`await`, so no more `_pending` dict or `baked` signal — `get_texture` just returns null immediately
if the underlying pattern isn't ready, and `CanvasView` already redraws off `TextureBaker.baked`
(`_on_texture_baked`), so the next redraw after the pattern lands naturally re-polls and composites,
same frame. `CanvasView._ready()` dropped the now-pointless `_textured_gradient_baker.baked`/
`_textured_vertex_color_baker.baked` connections. Both `_key` functions gained a `pattern_tex:
ImageTexture` param — its own identity (a fresh object only when `TextureBaker`'s own cache entry
changed) stands in for "recipe + tint + current graph content," so a recipe graph edit is picked up
correctly without either class needing to separately hash it. Both test files rewritten for the new
signatures — genuinely testable now only up to "does the key/cache bookkeeping behave correctly";
the actual pixel output still needs a real GPU render, verified by running the EXE, same carve-out
`texture_baker_test.gd` already had. See `.claude/docs/VERTEX_COLORS.md` (new "Fix (9)" section).

## 2026-08-19 (8) — Vertex color + linked texture now composites in the editor too, not just export

Reported gap, closed: a face with both a linked hand-painted texture AND painted vertices rendered
correctly in the Godot game runtime (texture visible under the vertex-color blend) but showed the
vertex-color fill alone in the editor canvas — a real, visible discrepancy between the shipped
asset and its own editor preview. Original shipping note called this an accepted gap ("no
pixel-space compositor exists for this combination... revisit only if this turns out to be a real,
common use case") — it did, so it's fixed now.

New `features/textured_vertex_color_baker.gd` (`TexturedVertexColorBaker`) mirrors
`TexturedGradientBaker` exactly: bakes the recipe's pattern NEUTRAL/white once via the shared
`TextureBaker`, multiplies it component-wise by `VertexColorField`'s own per-pixel tint, same
async/lazy-queued shape (`baked(face_id)` signal, `_pending` dict, null while a fresh bake's in
flight — unavoidable since the underlying pattern bake awaits a SubViewport render). Learned from
the (7) fix immediately above: the tint half is baked/keyed in the same translation-invariant LOCAL
frame `VertexColorBaker` now uses, so moving this combo's shape doesn't force a rebake either. The
pattern half deliberately keeps its WORLD-anchored tiling phase (linked-texture tiling is meant to
stay fixed to the world grid, same convention the plain flat-tint case already uses) — accepted
tradeoff: this composite's pattern phase is frozen to wherever the shape was at its last actual
bake (a real reshape/recolor, not a plain move), a minor editor-preview-only cosmetic gap. The
exported atlas is unaffected either way — its own composite path was never broken.

`VertexColorField` gained a small shared `bbox_of(pts)` utility (moved out of `VertexColorBaker`'s
own private copy) so both bakers use the one implementation. `ui/canvas_view.gd` wired the new
baker identically to `_textured_gradient_baker` (same `set_texture_resolver`/`_ready`/`baked`→
`queue_redraw()` shape) and added a third case to `_draw_face_fill`'s pattern branch. New
`tests/unit/textured_vertex_color_baker_test.gd`, same "pure parts only" scoping as
`textured_gradient_baker_test.gd` (the actual `bake_now` SubViewport render isn't exercised
headless) — its `test_key_is_unchanged_by_translating_the_whole_face` is the direct regression
test for the translation-invariance property. See `.claude/docs/VERTEX_COLORS.md` (updated, new
"Fix (8)" section) for the full writeup.

## 2026-08-19 (7) — Vertex color fill: baked in a translation-invariant frame, fixing move (and the pattern behind 5/6)

Follow-up report: "still quite broken" on moving a shape, plus a fair challenge — why does every
report keep surfacing a NEW trigger for what's presumably the same underlying issue, and did this
actually follow the pattern established siblings (`GradientBaker`) already use? Re-evaluated
honestly: no, it hadn't. (5) and (6) each patched one reported symptom (idle-redraw frequency,
zoom-tick bbox drift) without addressing the actual design flaw underneath: `VertexColorBaker`
keyed AND rasterized its bake against every vertex's ABSOLUTE world position. Moving a shape —
Shape/Face-mode drag, translating every vertex by the same delta, the single most common gesture on
any shape — looked exactly like "the content changed" and forced the full expensive rebake on every
drag frame, same as a genuine reshape would.

The tell was sitting in the codebase already: `GradientBaker` never rebakes when a gradient-filled
shape moves, because it doesn't bake position into its texture at all — it bakes a position-
INDEPENDENT pattern (a plain 0..1 `GradientTexture2D` ramp) once, then positions it via cheap
per-vertex UV math at draw time (`CanvasView._gradient_uvs`/`FaceGradient.uv_for`).
`VertexColorBaker` baked literal world coordinates straight into its pixels, so the bake and the
shape's absolute position were never actually decoupled — every fix so far had been patching a
symptom of that coupling rather than removing it.

Fixed by rewriting the bake/key to work in a translation-invariant LOCAL frame, relative to
`f.loop[0]`'s own current position (the "origin"): a rigid translation shifts every vertex,
including the origin, by the identical delta, so every RELATIVE position stays unchanged, the
cache key stays unchanged, and moving a shape is now a pure cache hit — zero rebake. A new
`get_bbox(face_id, doc, f)` cheaply reconstructs the CURRENT world-space rect (one vertex read + an
add) from the cached local bbox and the current origin on every call, so placement stays correct
even on cache-hit frames. Only a genuine reshape (one vertex moving relative to the others) or a
recolor still triggers a real rebake, which is correct — the field actually changed then.
`tests/unit/vertex_color_baker_test.gd` gained the definitive regression test,
`test_translating_the_whole_face_is_a_cache_hit`, plus a sibling confirming a real reshape still
rebuilds (`test_get_texture_rebuilds_on_a_genuine_reshape`). See `.claude/docs/VERTEX_COLORS.md`
(updated, new "Fix (7)" section) for the full writeup, including why `EdgeData.cp1`/`cp2` needed no
extra handling (already fractional offsets, not absolute positions, by the domain model itself).

## 2026-08-19 (6) — Vertex color fill: fixed continuous rebake while zooming, (5) missed this half

Follow-up report on (5): "still quite broken on zooming." (5) fixed redraw-frequency (idle
hover/pan/unrelated edits no longer forced a rebake), but its cheap cache key still had one
view-dependent ingredient — `world_bbox`, computed by `CanvasView._draw_vertex_color_fill` via
`_world_bbox(pts)` from the currently on-screen `pts`. A curved face's screen-space boundary
(`_curve_screen_points`) is sampled at a density that adapts to the current zoom ("finely enough…
to look smooth at any zoom without over-sampling tiny edges," per its own doc comment) — so
`world_bbox`'s exact floating-point extent shifted slightly on every zoom tick, `str(world_bbox)`
being part of the key meant that alone forced a full expensive rebake, and it happened on every
single frame of a smooth scroll-wheel zoom gesture, not once per discrete zoom level.

Fixed by removing `world_bbox` as a `VertexColorBaker.get_texture` parameter entirely — it now
computes its own bbox internally, from the same dense world-space boundary corners
(`VertexColorField.boundary_corners_and_colors`) the bake already needs to build on a cache miss,
via a new `_bbox_of(corners)` helper. Cached alongside the texture; a new `get_bbox(face_id)`
reads it back for the caller's UV-mapping math. Since the signature no longer accepts an external
bbox at all, this class of bug is now structurally impossible rather than merely fixed by
convention — nothing about the current camera pan/zoom can reach into the cache key anymore.
`tests/unit/vertex_color_baker_test.gd` updated for the new signature, with 2 new tests:
`test_repeated_calls_report_the_same_bbox` and `test_bbox_contains_the_faces_own_corners`. See
`.claude/docs/VERTEX_COLORS.md` (updated) for the full writeup.

## 2026-08-19 (5) — Vertex color fill: fixed the perf regression (4) introduced

Follow-up bug report: "worked, but also made the app absurdly heavy and slow." Root cause was in
(4) below, not the mean-value-coordinate math itself. `CanvasView._draw_vertex_color_fill` runs on
EVERY canvas redraw — any hover, pan, or unrelated edit repaints the whole canvas, not just what
actually changed — and (4) had it call `VertexColorField.boundary_corners_and_colors(_doc, f)`
(the expensive dense curve-sampling walk: `EdgeData.sample()` across every boundary edge)
*unconditionally*, every single time, just to hand `VertexColorBaker.get_texture` a fresh `(corners,
colors)` pair — which the baker would then usually throw away on a cache hit anyway, only AFTER
also stringifying both of those same dense (~150+ point) arrays to build its comparison key. So
every vertex-color face in a document paid full boundary-resampling cost on every idle redraw,
whether or not anything about it had changed — not a "bakes too often" problem, a "does the
expensive prep work before even checking whether it needs to" problem.

Fixed by moving the cache-key computation inside `VertexColorBaker` itself and making it CHEAP:
`_key(doc, f, world_bbox)` reads only `f.loop`'s own vertex positions/colors (a handful) plus each
boundary edge's raw curve fields via `EdgeData.to_json()` (same idiom `GradientBaker` already
hashes a `FaceGradient` by) — no bezier sampling, no dense array, no large string build. The
expensive `boundary_corners_and_colors` call now only happens on an actual cache MISS.
`get_texture`'s signature changed from `(face_id, corners, colors, world_bbox)` to `(face_id, doc,
f, world_bbox)` so it can compute both the cheap key AND (on miss) the dense rebuild itself;
`CanvasView._draw_vertex_color_fill` simplified to just pass `_doc`/`f` straight through.
`tests/unit/vertex_color_baker_test.gd` rewritten around a real `AssetDocument` fixture (was raw
corners/colors arrays) with a new explicit regression test,
`test_cache_hit_ignores_unrelated_doc_state_changes` — a doc mutation that doesn't touch this
face's own loop/edges at all must still be a cache hit. The atlas-export path
(`StrokeBoundarySampler`) was never affected — it only runs once per manual export trigger, so its
own always-rebuild call was never the actual problem. See `.claude/docs/VERTEX_COLORS.md` (updated)
for the full writeup.

## 2026-08-19 (4) — Vertex color fill: whole painted edges now glow, not just their 2 endpoints

Follow-up on (3): the crescent shape now blended smoothly with no seams, but still didn't match
what was actually expected — painting the whole inner curve's vertices red should make that WHOLE
curved edge read as a red rim fading to pink outward, not just its handful of vertex points with
the bowed curve between them left to whatever the interior mean-value blend produced from every
OTHER corner too. Root cause: colors were only ever known at the face's few raw `f.loop` corner
positions — a curved edge between two same-colored vertices had no way to make the CURVE ITSELF
read as that color, since `VertexColorField.build_sampler` only ever saw the 2 endpoint colors, not
anything in between.

Fixed with a new `VertexColorField.build_boundary_sampler(doc, f)` /
`boundary_corners_and_colors(doc, f)`: walks the face's loop the same way
`FaceBoundarySampler.face_polygon` does for rendering, but samples each edge densely via
`EdgeData.sample()` (`BOUNDARY_STEPS = 12`, matching `FaceBoundarySampler.CURVE_STEPS`'s own
boundary-render density) instead of just its 2 endpoints, giving each sample a color linearly
interpolated along that edge's own curve parameter from its loop-walk start vertex to its end
vertex. Two adjacent same-colored vertices now produce a long, dense run of that color along their
whole shared curve, which dominates the mean-value blend for nearby interior points (many nearby
same-colored samples outweigh a few far ones) — giving the actual expected "whole curve glows,
fades toward the opposite side" result. `build_sampler` itself (the pure MVC primitive) is
unchanged; both real consumers (`StrokeBoundarySampler._append_face` for the atlas bake,
`ui/canvas_view.gd`'s `_draw_vertex_color_fill` for the editor's `VertexColorBaker` raster) switched
from manually building sparse loop-corner arrays to calling `boundary_corners_and_colors` directly.
A straight-edged shape is unaffected — a straight edge's `sample()` call degrades to exactly its 2
endpoints either way. `tests/unit/vertex_color_field_test.gd` gained 2 tests against a real curved
(QUAD) edge: one confirming a same-colored pair produces many identically-colored samples along the
curve (not just 2), one confirming a differently-colored pair blends exactly 50/50 at the curve's
own midpoint sample. See `.claude/docs/VERTEX_COLORS.md` (updated) for the full writeup.

## 2026-08-19 (3) — Vertex color fill: switched to mean value coordinates, fixing seams (2) missed

Follow-up bug report on (2) below, with a clearer repro: painting a crescent-moon shape's inner
curve red, fading to pink outward, still showed hard triangular wedge seams even after (2)'s fix
(baking to a stable `Image` instead of a zoom-unstable GPU triangle draw). The seams were stable
now, but still there — because (2) only fixed the DRAW method; `VertexColorField`'s own field math
was still `Geometry2D.triangulate_polygon(corners)` + per-triangle barycentric blending, and that's
wrong on a concave polygon regardless of how it's drawn: ear-clipping a concave shape necessarily
invents internal diagonals bridging across it (a crescent's inner-arm corners get bridged straight
to its outer-arm corners), and linearly blending very different colors along one of those arbitrary
diagonals is a hard, visible seam — not a rendering-technique problem, a genuine defect in the color
FIELD itself. This affected the exported atlas too, not just the editor preview, since
`PolygonSdf.bake_color` evaluates that exact same sampler per pixel.

Fixed by rewriting `features/vertex_color_field.gd`'s `_sample` to use mean value coordinates
(Hormann & Floater) instead of triangulate+barycentric — no triangulation, no diagonals, so nothing
left to seam on a concave shape. Exact-corner and exact-boundary-edge-linear-blend properties are
both preserved (both are provable properties of mean value coordinates, not special-cased). The
"cheaper, no per-pixel trig" reasoning that picked triangulation originally was a bad tradeoff: the
sampler is only ever evaluated while baking a small offline `Image` (`VertexColorBaker`,
`PolygonSdf.bake_color`), never per live frame, so the extra trig cost is irrelevant. Both
consumers needed zero changes beyond this one file, since both already called
`VertexColorField.build_sampler` as their sole entry point. `tests/unit/vertex_color_field_test.gd`
gained a concave-polygon regression test (two adjacent points straddling where a triangulation
diagonal used to fall must get near-identical colors) and its centroid test switched to an
equilateral triangle ("centroid = equal thirds" is a barycentric-coordinate property, not a general
mean-value-coordinate one). See `.claude/docs/VERTEX_COLORS.md` (updated) for the full writeup.

## 2026-08-19 (2) — Vertex color fill: fixed streaking on curved/concave shapes, editor-preview only

Bug report: painting vertex colors on a concave, curved-boundary face (`human_s/test/Shape 2`, a
crescent-moon shape) showed ugly red streaks fanning across the fill, and the streak pattern
changed with camera zoom. Root cause: the first implementation (below) triangulated the dense,
curve-sampled boundary polygon directly and fed per-vertex colors into a GPU triangle-array draw
call — the same technique `_append_gradient_triangles` uses for LINEAR gradient. That only works
when the color function is affine/linear everywhere (so any triangulation samples it correctly);
`VertexColorField`'s field is piecewise (one affine ramp per corner-triangle, real slope breaks at
the seams), so on a shape with many near-collinear boundary samples and few real corners,
`Geometry2D.triangulate_polygon` picked long, unstable diagonals, and interpolating the non-linear
field across one visibly streaked — worse, the boundary sampling density (and hence which
diagonals got picked) isn't stable across zoom, explaining why the artifact looked different at
different zoom levels.

This is the exact same "non-linear color function breaks GPU triangle interpolation" problem
RADIAL gradient and `TexturedGradientBaker` already solved by baking to an `Image` instead of
trusting triangle interpolation — so the fix follows that precedent: new
`features/vertex_color_baker.gd` (`VertexColorBaker`), a small raster bake over the face's
world-space bbox, cached by content hash (mirrors `GradientBaker`'s cache-by-hash shape).
`ui/canvas_view.gd`'s `_draw_vertex_color_fill` now draws that baked texture via
`draw_colored_polygon` + `_bbox_uvs`, same call shape the RADIAL-gradient and linked-texture-
composite branches already use, instead of building its own triangle array.

**The exported atlas never had this bug** — `PolygonSdf.bake_color` already evaluates
`VertexColorField`'s sampler once per output pixel directly (no triangulation of any kind on that
path), so only the live editor canvas needed fixing. See `.claude/docs/VERTEX_COLORS.md`
(updated) for the full before/after writeup.

## 2026-08-19 — Vertex/edge color paint (mesh-vertex-color style), additive/isolated

New feature: explicit per-vertex color overrides that auto-interpolate across a face's own
corners, like standard 3D mesh vertex-color painting. Reverses the "borrow interaction, not
[polygon_2d_plus's] triangulation/per-vertex-color" carve-out from this project's original tool
design (see CLAUDE.md's Domain model). Requested after evaluating whether it's safe/cheap for the
atlas export + Godot runtime shader — it is, because it rides an extension point
(`StrokeBoundarySampler`'s `paint: Array[Callable]`, and `PolygonSdf.bake_color`'s consumption of
it) the codebase had already generalized for exactly this shape of addition. See
`.claude/docs/VERTEX_COLORS.md` for the full design.

`VertexStore` (`documents/vertex_store.gd`) gained a sparse `_color: Dictionary[int, Color]`
alongside its existing `_pos` map — `set_color`/`get_color`/`has_color`/`clear_color`, JSON round-
tripped via an optional `"colors"` key that's simply omitted when empty (`AssetDocument
.FORMAT_VERSION` 42 → 43, additive-only, no migration). A face renders/bakes exactly as before
unless at least one of its own loop vertices has an override — no new `FaceData.PaintKind`, no
per-face mode toggle.

`features/vertex_color_field.gd` (new, pure): `VertexColorField.build_sampler(corners, colors) ->
Callable` triangulates the face's corner polygon once (`Geometry2D.triangulate_polygon`, the same
call `ui/canvas_view.gd`'s own gradient-triangle rendering already used) and blends the containing
triangle's 3 corner colors via plain barycentric weights — deliberately not full mean-value/
generalized-barycentric coordinates (cheaper, no per-pixel trig, and already exactly continuous at
every internal seam, which is what gives "auto-gradient between connected vertices" along every
boundary edge for free).

Bake side: `StrokeBoundarySampler._append_face` (`features/stroke_boundary_sampler.gd`) gained one
new branch — any painted corner on a face builds a `VertexColorField` sampler and appends it as
that face's `paint[i]` Callable (falling back to the face's own flat `fill` for any unpainted
corner). Everything downstream — `PolygonSdf.bake_color`'s per-pixel evaluation,
`AtlasExportCoordinator._build_pattern_arrays`' texture-composite detection, and its
`needs_hi_res_color` check — already keyed off "is `paint[i]` a valid Callable" generically, so a
vertex-color face gets correct texture-overlay compositing and hi-res-bake selection for free, zero
changes to any of those three. The runtime shader (`CRISP_EDGE_ATLAS_SHADER_SRC`) needed no changes
either — it only ever samples a flat pre-baked color texture, and all the new color math happens at
bake time.

Editor preview: `ui/canvas_view.gd` gained `_face_vertex_colors`/`_draw_vertex_color_fill`, wired as
a third branch parallel to the existing `f.gradient != null` checks in `_draw_face_fill`/
`_draw_face_tint_fallback` (3 touch points) — triangulates the already-boundary-sampled `pts` and
submits one `canvas_item_add_triangle_array` call with each point's color evaluated from the same
`VertexColorField` sampler, so the GPU's own per-pixel interpolation does the rest (same technique
`_append_gradient_triangles` already relies on). One accepted, documented gap: a face with BOTH a
linked hand-painted texture AND vertex colors shows the vertex-color fill alone in the *live editor
canvas* (no pixel-space compositor equivalent to `TexturedGradientBaker` exists for this
combination) — the *exported* atlas still composites both correctly, since that part rides the
already-generic bake path above. Priority (both bake and editor): gradient wins outright if a face
somehow has both gradient and painted vertices, same "wins outright" precedent gradient already has
over pattern.

UI: Paint column's existing buttons renamed for shape-scope clarity ("Paint as Flat" → "Fill Shape
(Flat)", "Paint as Gradient" → "Fill Shape (Gradient)"); new "Vertex Color" section below them with
"Paint Selected Vertices"/"Clear Vertex Color" — one-shot ops (`PaintApply.apply_vertex_color`/
`clear_vertex_color`, mirroring `apply_flat`'s shape), accepting a VERTEX and/or EDGE selection (an
edge expands to its 2 endpoint vertex ids at `editor_shell._vertex_color_target_ids`). No live-drag
preview session for v1 (explicit click-to-apply only, matching what was asked for).

## 2026-08-19 (3) — Fixed: ChainSelectAnglePanel got stuck expanded on collapse; toggle shows text

Two follow-ups from user feedback on the gauge below.

**Bug: collapsing the panel back down didn't shrink it — it stayed stuck at the expanded size.**
Root cause: `_reanchor()` used to assign `self.size = target` directly. `Control.size`'s setter
clamps UP to `get_combined_minimum_size()` on `self` (the PanelContainer) — and that value is
cached in a way that lags a step behind a child's own visibility flip, so right after collapsing
(`_gauge_row.visible = false`), the freshly-computed SMALLER target size kept getting clamped back
up to the stale, still-expanded cached minimum. `ViewOptionsPanel.anchor_top_right()` uses the same
"assign `self.size` directly" pattern and never hit this, because its content never changes after
boot — it only ever computes once, so there's no shrink transition to expose the staleness. Fixed
by never assigning `self.size` at all: `_reanchor()` now only sets `offset_*`/`anchor_*` directly
(computed from `_hb.get_combined_minimum_size()`, which is NOT the stale value — only `self`'s own
PanelContainer-rolled-up minimum size was), letting Control derive `size` from those instead of
going through the clamped setter. Regression test extended to also assert the collapse-back-down
shrinks to the exact original collapsed size (it previously only checked the expand direction).

**Feature: the collapsed toggle button now shows the current angle as text (e.g. "45°") instead of
a protractor icon** — readable without expanding. `ChainSelectAnglePanel._toggle_btn` dropped its
custom `_Glyph` draw-only child entirely in favor of plain `Button.text`, kept in sync in both
places the value can change: `_on_gauge_changed` (a drag) and `set_angle` (external/Settings seed).
`_BTN_SIZE` widened from `(32, 28)` to `(44, 28)` to comfortably fit "360°"; Button's own natural
minimum size would have grown to fit the text regardless even without that, since
`custom_minimum_size` is only ever a floor.

**Unrelated hardening found while chasing the above, same session**: `AngleGauge`'s draw/hit-test
math read the live `size` property, which — for the exact same "Container top-down resize is
deferred a frame behind whatever triggered it" reason as the bug above — risked one real frame of
drawing (or hit-testing) against a stale, often-zero size right after `ChainSelectAnglePanel`
expands (this is the most likely explanation for the "big blank panel" screenshot in the bug
report, alongside the stuck-expanded sizing bug). Since `AngleGauge` is a deliberately fixed-size
widget, `_gauge_size()` (a new choke point `_center`/`_radius`/`_draw`'s text-width param all read
through) now sources dimensions from `custom_minimum_size` instead — set once in `_init()`, always
correct immediately, no dependency on container layout timing at all. Test helpers updated to
compute their expected center from `custom_minimum_size` too, instead of manually forcing a `.size`
to bypass the same timing hazard.

---

## 2026-08-19 (2) — Chain-select angle control became a real speedometer-style dial, range 0..360

Follow-up to the floating gauge below: swapped the plain `HSlider` (15..90) for a self-contained
click/drag semicircular dial, and widened the range to the full 0..360 the corner-turn math can
meaningfully use.

`AngleGauge` (`ui/angle_gauge.gd`, new) is a standalone `Control` — colored red→orange→yellow→
yellow-green→green band (6 solid-color `draw_arc` wedges, reference-image style), tick marks every
90 value-degrees, a needle, and a digital "N°" read-out drawn at the pivot — with its own click/drag
hit-testing (`_gui_input` → `_set_from_mouse`) rather than delegating to any native Range control.
`_raw_theta(t)` is the one place the sweep-fraction↔on-screen-angle mapping lives, in Godot's native
`draw_arc`/`Vector2(cos,sin)` convention (0 = right, increasing = clockwise since +Y is down): the
dial sweeps left (t=0, raw -PI) through the top (t=0.5, raw -PI/2) to right (t=1, raw 0) — chosen so
the drawing formula and the hit-test's inverse (`atan2(dy, dx)` against the same center) share the
same convention by construction, rather than two independently-derived formulas that could disagree
on a sign. A drag below center (outside the valid upper semicircle) clamps to whichever end (0/360)
is nearer, split at the straight-down point (raw theta PI/2). `set_from_local_point(pos)` is a public
test seam mirroring exactly what a real click/drag computes, since manually constructing
`InputEventMouseButton`/`Motion` and driving them through `_gui_input` would just be re-testing
Godot's own input plumbing, not this class's conversion logic — same "explicit param instead of
faking global/engine state" idiom `EditTool.set_modifier_override_for_test` already uses.

Range widened from 15..90 to `AngleGauge`'s new default 0..360 (`ChainSelectAnglePanel.MIN_DEG`/
`MAX_DEG` follow suit) — meaningful at both new extremes since `EditTool._corner_angle_deg` can
never exceed 180° in practice: 0 makes every double-click select just the clicked edge (chain never
propagates), 360 makes the chain never stop on angle alone (only a branch or wrapping back to the
start ends it) — "select the whole smooth run no matter how sharp its corners are."

`ChainSelectAnglePanel` swapped its `_slider`/`_value_label` pair for one embedded `AngleGauge`
(`gauge()` replaces the old `slider()` test seam) — the gauge draws its own value read-out now, so
there's no separate label control left to keep in sync. Everything else (collapsed icon-only toggle,
expand-leftward `anchor_bottom_right`, Settings persistence via `UI_CHAIN_SELECT_ANGLE_DEG`, only
visible in Edge/Curve mode) is unchanged from the entry below.

Tests: `angle_gauge_test.gd` (new) covers defaults, `set_value`'s silent seed + step-snap + clamp,
and `set_from_local_point` at each cardinal direction (left/right/top exact values, both sides of
the below-center clamp split, and a same-value click re-firing nothing). `chain_select_angle_panel_test.gd` updated to drive the embedded gauge instead of a slider.

---

## 2026-08-19 — Edge/Curve mode: a floating gauge to adjust the chain-select angle limit

The double-click chain-select threshold (2026-08-18 (5) below) was a fixed 45°. It's now
user-adjustable, in 15° steps, via a new small floating panel docked in the canvas's bottom-right
corner — visible only while Edit tool is in Edge or Curve mode (same `_mirror_curve_mode_active()`
predicate the Copy Curve trigger button already uses).

`ChainSelectAnglePanel` (`ui/chain_select_angle_panel.gd`) is a `PanelContainer` built entirely in
`_init()` (no `.tscn`), same idiom as `ViewOptionsPanel`. Collapsed, it's a single icon-only toggle
button (a protractor glyph); clicking it expands the panel LEFTWARD — the value label + a 15°-
stepped `HSlider` (`min=15, max=90`) appear to the toggle's left inside the same `HBoxContainer`,
and since the panel is anchored to the canvas host's bottom-right corner, growing that row's width
only moves the LEFT edge outward, leaving the toggle pinned in place. `anchor_bottom_right(margin)`
mirrors `ViewOptionsPanel.anchor_top_right`'s own math (mirrored to the opposite corner) — computed
from `_hb`'s own combined minimum size plus the panel stylebox's content margins, not
`get_combined_minimum_size()` on `self` (see that method's doc comment for the caching-lag bug that
avoids). Unlike `anchor_top_right` (a one-time call from `editor_shell._schedule_startup_refit`,
after layout settles post-boot), this panel also re-runs its own re-anchor internally on every
expand/collapse toggle, since nothing external knows its size just changed.

The threshold itself moved off `EditTool`'s old hardcoded constant onto `ToolContext
.chain_select_angle_deg` (default 45.0, read directly by `EditTool._walk_chain`'s corner-angle
compare) — session-wide tool state, same idiom as `ctx.gradient_angle_snap`. Persisted via
`Settings` (`SettingsKeys.UI_CHAIN_SELECT_ANGLE_DEG`, default 45) and seeded into both `_ctx` and
the panel at boot in `editor_shell._build_draw_view`; `_on_chain_select_angle_changed` writes both
back on every slider drag, so a lower/higher threshold applies to the very next double-click with no
extra step.

Tests: `chain_select_angle_panel_test.gd` covers collapse/expand toggling the gauge row's
visibility, `angle_changed` relay on drag, `set_angle`'s silent-seed + clamp, and — the real
regression risk here — that `anchor_bottom_right` keeps the right/bottom edges pinned in place while
expanding (grows only leftward), verified synchronously (no frame wait) since `_on_toggle_toggled`
re-anchors synchronously and a bare `HBoxContainer`'s minimum size isn't subject to the stylebox-
override caching lag `ViewOptionsPanel`'s own doc comment warns about.

---

## 2026-08-18 (5) — Edge/Curve mode: double-click an edge to chain-select smooth neighbors

New gesture: double-clicking an edge in Edge or Curve mode selects it plus every edge reachable by
walking its shape's boundary loop outward in both directions through "smooth" corners only — a
shared vertex where the two edges' tangents turn less than 45° stays in the chain, a vertex turning
45° or more (an actual corner/point of the shape) stops it. So double-clicking one segment of a
rounded boundary (several short edges/arcs approximating a curve) selects the whole rounded run in
one click, without spilling onto the shape's real corners.

`CanvasView.pointer_double_clicked(cell)` (`ui/canvas_view.gd`) is a new signal, emitted from
`_handle_button` in place of `pointer_pressed` when Godot's own `mb.double_click` flag is set on a
left-button press — so the normal single-click select/drag path never fires for that press.
`Tool.on_double_pressed(cell)` (`features/tool.gd`) is a new no-op base hook; `ToolController`
(`features/tool_controller.gd`) connects and forwards it to the active tool, same shape as every
other pointer signal.

`EditTool.on_double_pressed` (`features/edit_tool.gd`) is the only override, scoped to Edge/Curve
mode. `_select_edge_chain(start_id)` scopes the walk to the clicked edge's own shape (`_shape_edges_for`,
the same `face_owning_edge` + `boundary_edge_ids` helper Curve mode's handle-alignment already
uses) and walks outward from each of the start edge's two endpoints (`_walk_chain`) — at each
vertex, continuing only if there's exactly one other in-scope edge there (no branch) and its corner
turn is under `CHAIN_ANGLE_THRESHOLD_DEG` (45°); stops on a sharp corner, a branch, or wrapping back
onto an already-selected edge (so a fully-smooth closed loop selects everything without hanging).
`_corner_angle_deg`/`_edge_tangent_away` compute the turn from each edge's true tangent at the
shared vertex — read via `EdgeData.sample()`'s first/last two points (the one place curve math
lives), not the straight chord, so a bowed edge's real curvature decides the angle, not its
endpoints' raw positions.

Tests: `edit_tool_test.gd` — a plain square's 90° corners stop immediately; a rectangle with an
extra collinear midpoint on two sides crosses the 0° split but stops at the real 90° corners; a
12-gon (30° corners) wraps the whole closed loop; a Circle shape's 4 tangent-continuous CUBIC arcs
chain around the whole circle; no-op outside Edge/Curve mode.

---

## 2026-08-18 (4) — Curve mode: Alt+click a neighbor edge to continue the selected curve's angle

New Curve-mode gesture: with exactly one curved edge selected, Alt+clicking a neighbor edge (one
sharing a vertex with it) bends that neighbor instead of just selecting it — its tangent at the
shared vertex is set to continue the selected edge's own tangent there, so the bow carries on
smoothly across the joint instead of kinking into a straight (or independently-curved) segment.

`TopologyOps.continue_curve_to_neighbor(doc, source_eid, target_eid)` (`features/topology_ops.gd`)
is the pure op: finds the shared vertex, reads the source's control point nearest it (QUAD's lone
control, or CUBIC's `cp1`/`cp2` depending which endpoint the vertex is), and places the target's own
near control on the straight-line continuation of that direction past the vertex — scaled by the
target's chord length relative to the source's, so the bow stays proportioned instead of blowing up
on a much longer/shorter neighbor. A STRAIGHT or QUAD target is (re)set as QUAD outright (its one
control point IS the tangent at both ends); a CUBIC target only has its near slot overwritten, the
far one left alone — either way the touched slot's extra "force" handles (CLAUDE.md "Multi-handle
curved edges") are cleared so the primary offset alone satisfies the tangent exactly, not a blend.

`EditTool._try_continue_curve_to_neighbor(alt_held)` (`features/edit_tool.gd`) is the gesture:
checked first in `on_pressed`, ahead of `_try_grab_handle`, since a straight neighbor's own "handle"
sits right at its chord midpoint — the same spot a click there would land. `alt_held` is threaded in
as an explicit param (from the live `Input` state at the real call site) rather than polled inside,
same test seam idiom `_try_add_extra_handle`'s `ctrl_held` already used. On success the target is
selected (replacing the old selection), one undo step. Mentioned in the Curve toolbar button's own
hover tooltip now, alongside a stale `(C)` cycle-kind key it was still advertising (the actual
default moved to `0` back on 2026-08-03 — fixed as part of this same edit).

Tests: `topology_ops_test.gd` covers the pure op (STRAIGHT→QUAD promotion, CUBIC near-slot-only,
no-op on a straight source, no-op when the edges don't share a vertex); `edit_tool_test.gd` covers
the gesture end-to-end (Alt+click bends + reselects + one undo; no Alt = no-op, falls through).

---

## 2026-08-18 (3) — Paint column redesign; hand-painted texture became an independent overlay

Two related changes, requested together: a Paint-column UI simplification, and a real architecture
change making texture stop being a third alternative to Flat/Gradient painting.

**UI**: `ui/paint_panel.gd`'s 3-way Flat/Gradient/Texture accordion is gone. Flat is now one plain
"Paint as Flat" button (no content of its own). Gradient is the column's one permanently-expanded
section (plain `VBoxContainer`, `SIZE_EXPAND_FILL`, no `DockSection`/collapse left) — its own
"Paint as Gradient" button is pinned to the bottom via a trailing expand-fill spacer. Both buttons
show a `"(N)"` suffix once more than one face is selected (`set_selection_count`, replacing
`set_selection_active`/`expand_section`/`_enforce_single_open`/the `section_changed` signal
outright). Texture moved out entirely, to a new `TextureApplyBar` (`ui/texture_apply_bar.gd`) at
the top of the Textures column, above the recipe list — same count-suffix rule, plus "Using:
<recipe>" (armed) and "Linked: <recipe>" (current selection) read-outs. A Draw-dock `TexturePanel`
row click now always arms `ctx.pattern_recipe` (`TextureWorkspace._on_recipe_selected` dropped its
old "which Paint-column section is open" branch and the `paint_color_selected`/marker-color-pick
meaning a click used to have alongside it — deliberately: that dual-meaning was exactly the
coupling this redesign removes).

**Architecture**: texture became a fully independent overlay, painted OVER by whichever tint (flat
or gradient) the face already has, instead of a third paint-kind mutually exclusive with them.
`FaceStore.set_fill`/`set_gradient` stopped clearing `pattern_recipe`; `set_pattern` dropped its
`tint` param and stopped touching `fill`/`gradient` (tint itself stays exclusive, flat XOR
gradient, unchanged). `FaceData.PaintKind` dropped `PATTERN`; `paint_kind()` → `tint_kind()`; new
`has_texture()`. `ctx.active_paint_kind` and `SettingsKeys.UI_PAINT_PANEL_SECTION` are both gone —
nothing consumes them once the accordion doesn't exist.

Flat-tint-over-texture needed zero rendering changes (already worked — a real `ShaderMaterial` bake
respecting the recipe's own `Paint Color` node wiring). Gradient-tint-over-texture is new — user
confirmed it should be a true per-pixel spatial composite, not a flattened single color, so it's
needed in two places: **editor preview** via a new `features/textured_gradient_baker.gd`
(`TexturedGradientBaker`) that bakes the recipe neutral/white once (reusing `TextureBaker.bake_now`)
then rasterizes a composite `Image` over the face's world-space bbox, multiplying each texel's
wrapped pattern sample by the gradient's color at that same world point — `CanvasView
._draw_face_fill` now checks `pattern_recipe` first, branching on `gradient` presence, and draws the
composite with plain bbox-relative UVs (`_bbox_uvs`) instead of the tiled `_face_uvs`; and **Atlas
Export baking** via one additive branch in `PolygonSdf.bake_color` (when a pixel's face has both a
valid gradient `paint[idx]` sampler AND a `pattern_images[idx]`, they multiply instead of the old
either/or), fed by `StrokeBoundarySampler.build` reporting `pattern_recipe_ids` unconditionally now
(no longer forced to `-1` whenever a gradient is set) and `AtlasExportCoordinator
._build_pattern_arrays` baking a gradient-tinted face's pattern with `Color.WHITE` specifically so
the multiply reproduces the tint exactly — a flat-tinted face's pattern still bakes with its own
real tint color via the shader uniform, unchanged. Accepted tradeoff (confirmed with the user): the
composite always externally multiplies regardless of whether the recipe's own graph wires a `Paint
Color` node at all.

`AssetDocument.FORMAT_VERSION` bumped 41→42 — pure semantic change (an old file can never have both
`gradient` and `pattern_recipe` set, so it loads identically under the relaxed model), no migration
code needed. Full design writeup: `.claude/docs/HAND_PAINTED_TEXTURES.md`.

---

## 2026-08-18 (2) — Add-Line: idle hover preview, scroll-adjustable width, Shift decimal grid

`LineTool` gained three additions, all reusing existing machinery rather than new mechanisms:

- **Idle hover preview before the first point**: `_refresh_preview()`'s cells-empty case now feeds
  `ribbon_loop_points` the cursor point doubled (a degenerate 2-point ribbon) instead of clearing
  the preview outright — renders as a short highlighted stub straddling the cursor, via the same
  `CanvasView._draw_line_preview` draw path (its `size < 4` guard still holds, size is exactly 4).
  Same idiom `AddShapeTool`'s ghost already gives from `activate()` onward. `_finish()`/`cancel()`
  still explicitly `clear_line_preview()` rather than falling through to this branch, so the
  existing "no preview right after commit/abandon" tests hold — the idle stub only reappears once a
  real `on_hover` fires again.
- **Wheel-adjustable width**: `TopologyOps.add_line_shape`/`ribbon_loop_points` gained a trailing
  `half_width: float = 1.0` param (the old fixed offset, now just the default) scaling
  `_line_point_normal`'s unit vector. `LineTool._half_width` (scroll-adjusted via `on_scroll`,
  clamped `[1, MAX_HALF_WIDTH=32]`, reset on `deactivate()`) mirrors `AddShapeTool._half` exactly.
  `CanvasView._handle_button`'s wheel-vs-zoom gate grew a third `has_line_preview()` disjunct
  alongside `has_shape_preview()`/`has_dup_scale_preview()` so scrolling while Add-Line is active
  resizes instead of zooming.
- **Shift places on the 0.1 decimal grid**: `LineTool._point_for(cell)` reads
  `ctx.canvas.cursor_world()` (live fractional position) and rounds to 0.1 instead of using the
  pre-snapped whole `cell` param, whenever `_decimal_active()` (own small helper + test seam,
  `set_modifier_override_for_test` — same shape as `EditTool`'s, but polling only `KEY_SHIFT`, not
  the Alt/Ctrl/Shift triad, since Add-Line has nothing else contesting those two keys). Both
  `on_pressed` and `on_hover` (and so the live preview) go through it, so the ghost always matches
  what a click would actually place.

No `AssetDocument.FORMAT_VERSION` bump — `half_width` is a call-time param, nothing new persisted
(a committed line's vertices already store whatever fractional offset they land on).

---

## 2026-08-18 — Lines and Outlines fully removed; replaced by Add-Line ribbon shapes + Border shapes

By explicit user request: the whole edge-stroke-rendering subsystem is gone, not just the Outline
Styles template library. Removed outright: the old pen-tool standalone open-polyline edges,
`RawStrokeEditSession`/`LineToolController`'s middle-click/shift-click raw-stroke popup, the named
`OutlineStyle`/`OutlineStyleLibrary`/`OutlineStyleLibraryIO` template library + `OutlineStylesController`/
`OutlinePanel`/`SetOutlinePopup` UI, `SketchStroke`/`DashSplitter`/`StrokeRibbon`/`EdgeJointGeometry`/
`EdgeGradientMath`/`EdgeGradient`, and every `EdgeData` stroke-styling field (`stroke`, `width`,
`roughness`, `bowing`, `sketch_passes`, `dash_length`, `dash_gap`, `cap`, `join`, `line_count`,
`line_gap`, `outline_hidden`, `gradient`). An edge is pure topology now (`a`, `b`, `layer`, curve
fields, `hidden`, `name`) — every visible border going forward is a face's fill, an Add-Line
ribbon-shape face, or a Border face.

**Add-Line** (`LineTool`, unchanged toolbar slot/key) now commits a closed **ribbon-shaped FACE**
instead of a stroked polyline: `TopologyOps.add_line_shape`/`ribbon_loop_points` offset each clicked
point ±1 grid unit perpendicular to the local path direction (miter-averaged at interior points),
rounded to the nearest 0.1 grid cell, stitched into one `2N`-vertex polygon. Fixed black fill, no
curves, no extension past the clicked points.

**Border shapes** (new — `.claude/docs/BORDER_SHAPES.md`) replace Outline styles: a second face
offset 1 grid unit outward from a shape's own boundary (`TopologyOps.add_border`, reusing
`_inset_loop` with a negative distance), painted immediately behind its parent
(`FaceStore.send_backward`), live-linked so a parent vertex move re-derives the border's own
positions on every live-change tick (`TopologyOps.resync_borders`, hooked into
`ToolContext.end_change()`/`emit_live_change()` — no single vertex-mutation choke point exists in
this codebase, so this is a full re-derive pass, not an incremental hook). One border per shape max;
added/removed via the Layers panel's per-shape "Add Border"/"Remove Border", rendered as an
always-visible, further-indented, non-draggable child row directly under its parent's own row.
Cascades: deleting/moving/duplicating a shape carries its Border along (`delete_shape`,
`move_shape_to_layer`, `duplicate_layer` — the last also repoints the copy's `border_of` at the new
parent, not the original).

Every Layers-panel shape row is a face now — `shape_component`/`delete_shape`/`set_shape_hidden`/
`set_shape_name`/`move_shape_to_layer`/`reorder_shape`/`mapped_new_seed` all dropped their `kind`
param; `layer_shapes` entries are `{"seed_id", "edge_ids"}`. `create_group`/`ungroup` (Groups are
sub-layers, unchanged) dropped their EDGE-kind-member validation branch — `member_ids` is a flat
`Array[int]` of face ids. `ColorEditPopup` lost `edit_outline`/`edit_segment` entirely, now handling
only the layer color-tag editor. Deleted `.claude/docs/LINE_GROUPS.md` and
`.claude/docs/OUTLINE_STYLES.md`; `GRADIENTS.md` lost its `EdgeGradient` section (`FaceGradient` fill
gradients untouched). `AssetDocument.FORMAT_VERSION` bumped to 41 — old files' now-dead stroke keys
are simply never read again, per this project's standing "test assets only, no migration needed"
convention.

Rewrote every affected test file (`edge_data_test.gd`, `edge_store_test.gd`, `line_tool_test.gd`,
`topology_ops_test.gd`, `layers_panel_test.gd`, `canvas_view_test.gd`, `edit_tool_test.gd`,
`svg_exporter_test.gd`, `stroke_boundary_sampler_test.gd`, `export_bounds_test.gd`,
`recolor_session_test.gd`, `paint_apply_test.gd`, `color_edit_popup_test.gd`, and others) plus added
fresh coverage for `add_line_shape`/`ribbon_loop_points`/`add_border`/`resync_borders`/
`is_border_face`. Full suite green (1167 tests), headless parse clean, EXE rebuilt.

---

## 2026-08-17 (2) — Per-shape hidden faces/edges now excluded from export/atlas bake (real bug fix)

Bug report: a shape hidden via the Layers panel's per-shape eye toggle, inside an otherwise-visible
layer/sub-layer, still rendered visible in the game (SVG export + atlas bake both still baked it).
Traced to a deliberate standing decision from the original 2026-08-01 "Per-shape hide" feature
(`CLAUDE.md`): the toggle was scoped editor-only on purpose — `CanvasView`/`Picker` skip a hidden
face/edge, but `SvgExporter`/`StrokeBoundarySampler` never checked `FaceData.hidden`/`EdgeData
.hidden` at all, only hidden LAYERS. Confirmed with the user this was the actual complaint (not a
different regression) before touching anything — the old scoping was intentional, tested
(`export_bounds_test.gd`'s own regression guard asserted the OLD behavior), and documented in three
places, so reversing it needed to update all three, not just the code.

**Fix**: four call sites gained a `.hidden` skip, mirroring their existing hidden-LAYER check:
- `SvgExporter.to_svg` — skips a hidden face/edge in the main per-layer draw loop, and in
  `_gradient_defs`/`_edge_gradient_defs` (so a hidden gradient face/edge doesn't even emit an unused
  `<def>`).
- `FaceBoundarySampler._visible_faces` — skips `f.hidden`.
- `StrokeBoundarySampler.build` — skips a FACE-kind shape whose `f.hidden`, or an EDGE-kind
  standalone chain whose seed edge's `.hidden` (the whole chain shares one hidden state, set
  together by `TopologyOps.set_shape_hidden`'s cascade — checking the seed is representative, same
  convention `shape_outline_info` already uses).
- `ExportBounds._visible_edge_ids` — now also excludes a per-shape-hidden shape's edges from the
  export-region bbox/padding scan, so a hidden shape's geometry no longer inflates the canvas size
  either (previously it did, even though — before this fix — it was also the only thing that DID
  get baked into that inflated canvas).

`EdgeData.outline_hidden` (the separate, narrower "keep fill, hide just the stroke" toggle) is
UNCHANGED — still draw-only/editor-only, a shape with `outline_hidden` set still bakes its stroke.
Only the whole-shape `hidden` eye toggle changed scope.

Updated to match: `CLAUDE.md`'s "Per-shape hide, rename, reorder" bullet, `ATLAS_EXPORT.md`'s
`ExportBounds` visibility-awareness paragraph, and three tests that had asserted the old behavior as
a deliberate regression guard (`export_bounds_test.gd
test_per_shape_hidden_face_still_included_in_bounds`, `stroke_boundary_sampler_test.gd
test_hidden_and_outline_hidden_edges_still_bake`) — flipped to assert exclusion instead, plus two
new `svg_exporter_test.gd` cases for the SVG path directly.

---

## 2026-08-17 (1) — Decimal sub-grid: persistent toggle replaced with a live modifier-hold gesture

Reworked the decimal sub-grid feature from a sticky ToolBar/Alt+Wheel toggle into a live Alt/Ctrl/
Shift-hold gesture, by explicit user request: hold any of the three while Edit tool is in Vertex/
Edge/Face/Shape mode (Curve excluded — its handles are a separate, already-unconditional 0.1-snap
feature from 2026-08-16 (7), untouched here) to see the dotted sub-grid and get 0.1-resolution
drag/insert; release it and resolution reverts to whole-cell immediately. `EditTool._decimal_active()`
(a plain `Input.is_key_pressed` OR across the three keys, with a `set_modifier_override_for_test`
seam) replaced the old stored `ToolContext.decimal_grid: bool` field entirely — there is no
session-sticky state left, the flag is computed fresh on every call, mirroring the existing
Shift-cardinal-lock idiom already in `_drag_delta`. `CanvasView.decimal_grid_visible()` drives the
overlay the same way, gated by a `_decimal_grid_capable` flag `editor_shell._refresh_tool_ui()`
pushes on every tool/mode switch. Since the overlay is meant to show on hover (before any drag
starts, per explicit request), `CanvasView` gained an `_input(event)` override that force-redraws on
a bare modifier press/release even with the mouse motionless — `_gui_input`'s mouse-motion-driven
redraw can't detect that on its own.

The bigger change is generalizing "off-grid drag lock removed" to *every* off-grid refusal in
`EditTool`, not just drag: Vertex-mode dissolve, Edge-mode insert, and Curve mode's
handle-grab/add-extra-handle/cycle-kind/straighten all dropped their `TopologyOps.*_is_off_grid`
guards too. This goes beyond the letter of what was asked (which only named drag), but was necessary
— leaving those gates keyed to the now-deleted toggle would have made them **permanently locked**
with no way to ever unlock them again, since there's no persistent "decimal grid on" state left to
satisfy the old `ctx.decimal_grid or not is_off_grid(...)` condition. `_can_insert_on` was deleted
outright rather than kept conditional, specifically to avoid reopening the 2026-08-04 (7) regression
where a refused insert on an off-grid edge fell through to a plain select+drag of the whole edge body
instead (Vertex mode silently behaving like Edge mode). The muted "read-only" tint
(`ThemeProvider.COLOR_VERTEX_READONLY`/`COLOR_EDGE_READONLY`, `CanvasView._show_edge_readonly_tint`)
is gone too, per explicit request — nothing is "locked" anymore, so the visual had no remaining
purpose.

Arrow-key nudge (`editor_shell._nudge`) can't reuse the same 3-key OR — `Ctrl+D`/`Ctrl+S` already
mean Duplicate/Save — so Shift alone now does double duty there: 8x fast-nudge AND 0.1 decimal
precision together (0.8 cells/press), matching what the function's own doc comment already
anticipated. The entire old persistent-toggle UI is gone: ToolBar's "Decimal" button, the Alt+Wheel
gesture (Alt+Wheel now just zooms, same as plain Wheel, when nothing else claims it), the
`VIEW_TOGGLE_DECIMAL_GRID` shortcut action, and the Layers-panel selection auto-sync that used to
flip the toggle based on the selection's own off-grid vertices — none of these have anything left to
control. `TopologyOps.is_off_grid`/`vertex_is_off_grid`/`edge_is_off_grid` are kept as pure
predicates (still unit-tested directly) even though they now have zero remaining production call
sites, per explicit instruction not to touch them. No `AssetDocument.FORMAT_VERSION` bump — this was
pure runtime/UI/session behavior; the old toggle was already session-only and never serialized.

---

## 2026-08-16 (7) — Curve/gradient handle drags always snap to the decimal grid, plus a
## handle-to-handle smart-align magnet (removes the old "Snap curve handles to grid" toggle)

Curve mode's bend-handle drag (`EditTool._drag_handle`) and both gradient axis handles
(`GradientHandleTool._drag_handle`) now always round the dragged position to the nearest 0.1 grid
cell — the same resolution `ctx.decimal_grid` gives an ordinary vertex drag, but unconditional here,
since a curve/gradient handle's exact alignment matters far less than a vertex's and there's no
reason to make the user opt in per-drag. This retires the old `ToolContext.curve_snap` /
`SettingsKeys.EDITOR_CURVE_SNAP` toggle (`SettingsDialog`'s "Snap curve handles to grid" checkbox,
Display section) outright — it only ever rounded to the *whole* grid and defaulted off, so a curve
handle used to drag completely unsnapped by default; now every drag is always at least 0.1-snapped,
making that toggle meaningless. Gradient's p1 handle keeps its separate `gradient_angle_snap` 15°
angle-around-p0 behavior untouched when that toggle is on (its own precise trig position deliberately
skips the 0.1 rounding, so locking to an exact 15° ray isn't fought back onto the grid) — the decimal
rounding + magnet only apply to p0 always, and to p1 when angle-snap is off.

Also added, mirroring the existing Figma-style vertex smart-align guide (`EditTool._apply_alignment`):
a dragged curve/gradient handle now magnet-snaps its x/y onto another handle *of the same kind, in
the same shape* — a curve handle matches other curve handle points on the same face's boundary edges
or the same standalone line's chain (`EditTool._shape_edges_for`, reusing
`TopologyOps.boundary_edge_ids`/`standalone_chain_containing`); a gradient handle matches the *other*
axis point of the same face's own gradient (a face only ever has one gradient/two handles, so "same
shape" collapses to just p0↔p1). New `HandleAlign.snap(raw, candidates, tol)`
(`features/handle_align.gd`) is a simpler single-point sibling of `EditTool._apply_alignment`'s
richer multi-vertex version — no own-shape/outside color split needed, since candidates are already
pre-scoped to "same kind, same shape." `CanvasView` grew a parallel, separate overlay
(`set_handle_alignment_guides`/`clear_handle_alignment_guides`/`_draw_handle_alignment_guides`) taking
raw `Vector2` candidates instead of vertex ids, since a handle position isn't a `VertexStore` entry —
kept apart from the existing vertex-id-based `_align_*` state rather than generalizing it, to avoid
churning every `_apply_alignment` call site for a different candidate shape.

Removed `tool_context.gd`'s `curve_snap` field, the Settings key/default, `SettingsDialog`'s checkbox
+ signal + `open()` param, and `editor_shell.gd`'s wiring — updated the two settings-dialog tests
that seeded/asserted it, and rewrote `gradient_handle_tool_test.gd`'s
`test_p1_handle_drag_unsnapped_when_disabled` (renamed
`test_p1_handle_drag_rounds_to_decimal_grid_when_angle_snap_disabled`) since "drag lands exactly
where dragged, no snapping at all" was the specific behavior this change removes.

Verification: parse clean, full suite green. EXE rebuilt.

---

## 2026-08-16 (6) — Joint bridge fill extended to the concave side, closing baked-atlas silhouette
## gaps at standalone-chain bends

Follow-up to (5) below, same day: after the SDF-resolution fix, the user pointed to a still-visible
defect — zoomed crops of the real exported atlas (matched pixel-for-pixel against the app canvas via
colored circles marking the differing spots) showed a small dark notch cut into `human_s`'s
white/yellow mouth curves at every joint between their outer arc and inner dip, and a fully visible
BREAK in a sharp diagonal test line at its own bend.

Root cause: `EdgeJointGeometry.join_bridge_polygon` only ever fills the CONVEX side of a joint
between two independent standalone edges (each forced to a flat BUTT cap exactly at their shared
vertex, `StrokeBoundarySampler`'s `flush_start`/`flush_end`) — deliberate, matching the currently-
shipped canvas behavior (`CanvasView._build_joint_bridge_batch` has the identical one-side-only
`if turn > 0.0 ... else ...` structure). For a gentle/obtuse bend the two edges' own rectangles
naturally self-overlap on the concave side (no bridge needed there) — but for a sharp/acute one (a
tight zigzag corner, or apparently some curved-edge joints too) that natural overlap doesn't reach,
leaving a real, visible gap on the concave side as well, invisible on the live canvas at normal
zoom/GPU-AA but clearly visible in the baked SDF once zoomed in.

**Explicitly checked with the user before touching this** given the area's history (four reverted
attempts at a DIFFERENT, harder problem — a live GRADIENT blend across a concave overlap on the
canvas mesh, 2026-08-15). This fix is deliberately NOT that: `EdgeJointGeometry.concave_join_bridge_
polygon` reuses the exact same flat-blended-color patch technique the convex side already used
(`_joint_side_polygon`, a shared helper — `join_bridge_polygon`/`concave_join_bridge_polygon` now
just flip which side's sign they pass), built from `StrokeRibbon.join_bridge`'s already-general
bend-fan math (the same function every ordinary curve's own interior bend already calls for BOTH its
rails, proven correct for either side already). No gradient math anywhere near it.
`StrokeBoundarySampler._append_bridge` now emits both polygons per joint. Canvas (`ui/canvas_view
.gd`) was deliberately left untouched — the user's own canvas reference didn't show this gap, and
this session has no reason to go anywhere near that file again.

**Verification**: parse clean, full suite green (1451 tests — 4 new in `edge_joint_geometry_test.gd`
covering the concave function's eligibility gating, mirror-of-convex geometry, and scaling; the
existing convex gap-regression test's polygon count updated 3→4). Real bake: re-baked `human_s`
fresh and re-cropped the exact same mouth-cluster region as the bug report — the diagonal test
line's visible break is now fully closed; the curve-to-curve joints show a real, measurable
improvement (visibly thinner) but a faint residual notch remains on those specifically, likely
curve-tangent-sampling precision at a bezier endpoint (or simply the same sub-texel resolution
margin already flagged for this asset's thinnest features) rather than a missing-polygon issue —
not chased further this pass. EXE rebuilt.

---

## 2026-08-16 (5) — SDF (silhouette) render resolution decoupled from the packing/manifest
## resolution, fixing under-resolved thin strokes

Follow-up to (4) below, same day: after the alpha/premultiply fixes, the user reported the game
render of `human_s/head/nose` still looked wrong — soft/blurry, and the hand-drawn `SketchStroke`
hachure ticks visible on the app canvas didn't show at all in the exported atlas.

Root cause: unlike color, the SDF (silhouette) texture never had its own resolution decoupled from
`SDF_BAKE_MAX_CELLS`'s 256-cell cap. `human_s` is a full ~100-cell-tall character sheet; at that
cap's effective density (~2.56 texels/cell) a 0.5-0.6-cell-wide face-line stroke is only ~1.3-1.5
SDF texels wide — not just jagged, genuinely UNRESOLVED: no texel center lands confidently "inside"
it, so the baked field never encodes a real inside/outside transition there at all. No amount of the
shader's own `fwidth`-based reconstruction can recover detail the bake never captured — that step
only sharpens an already-correct transition, it can't invent one.

Asked the user how to proceed (real bake-time cost either way, since raising SDF resolution to match
color would ~16x its already-dominant per-pixel cost) — chose the full fix over a smaller cap bump or
leaving it as a known gap.

Fix: `GamePreviewRenderer.hi_res_sdf_dims` — sibling to `color_bake_dims`, same exact-integer-
multiple-of-the-shared-base trick (`SDF_RENDER_MULTIPLIER = 4`), reusing `AtlasPacker
.scale_placements` to derive its own placement layout from the ONE `AtlasPacker.pack()` call rather
than packing twice. Kept `AtlasManifest`'s recorded `rect`/`page_dims` in the UNSCALED (packing)
space throughout — `page_dims` divides the SDF page's own real (scaled) size back down by the same
multiplier before recording (an exact recovery: every input was scaled by the same integer, so
`Rect2i`'s integer math is exactly scale-equivariant) — so the manifest format, the runtime shader,
and the whole-asset export cache's `old_entry.rect`-as-packing-footprint assumption are all
completely unaffected; only the shipped `atlas_sdf_*.png`'s own real pixel size grows.
`_load_cached_images`'s SDF region load needed the same `rect * multiplier` treatment color's cache
path already had. Unlike color, no flat-fill fast path — silhouette shape isn't "reproduces
identically at any resolution" the way a flat color swatch is, so every asset always bakes SDF at
the full render resolution regardless of fill kind.

**Verification**: parse clean, full suite green (1447 tests — 3 new in `atlas_export_coordinator_
test.gd`, including one proving `_bake_job` genuinely reads `sdf_render_w/h/cell_size` and not
`bake_w/h`, and one proving the SDF page's real size is exactly `SDF_RENDER_MULTIPLIER` times the
manifest's recorded numbers). Real bake: a throwaway probe (`tools/_bake_probe6.gd`, deleted after
use) baked `human_s`'s real stroke geometry at both the old and new SDF resolution and measured
cross-section "solidly opaque" coverage on actual thin strokes — the 0.53-cell nose/mouth strokes
went from 19-38% solid to 62% solid at every sample; the finest ~0.09-cell hachure-scale detail went
from 0% (literally unresolved) to 14-24% (partially resolved, still marginal even at 4x, as flagged
when this option was chosen). First verification attempt wasted ~15 minutes calling
`AtlasExportCoordinator._bake_job` directly from a bare `--script` context — that class references
the `Settings` autoload at class-compile time (even though `_bake_job` itself doesn't touch it),
poisoning the whole script's compilation; `tools/export_game_assets.gd`'s own header comment already
documents exactly this trap, re-learned the hard way. EXE rebuilt.

---

## 2026-08-16 (4) — Baked color texture reintroduced the old dark-fringe bug (DEVLOG (10)) now that
## gradient alpha is real; fixed with premultiplied storage

Follow-up to (3) below, same day: the `face_coverage * fill.a` fix restored the tip-fade taper, but
the user reported the fix was still wrong — `human_s/head/nose`'s mouth/whisker curve (a ~9-segment
standalone chain, some segments flat opaque white, others a cross-track gradient with alpha-0 stops
at the width edges) baked mostly dim/gray instead of crisp bright white, and looked visibly
disconnected at the segment joints ("no linking corners").

Root cause: `PolygonSdf.bake_color` stores each texel's color STRAIGHT (non-premultiplied). A
gradient's `paint` callable is evaluated even for points OUTSIDE its own polygon (the "nearest
polygon" halo/fallback every texel gets, same as the flat-color path always used) — and for a point
well outside this asset's gradient stroke, `cross_track_t` clamps to exactly 0 or 1, returning that
gradient's OWN boundary stop color, which here is `Color("00000000")` — transparent BLACK. So the
region around/between this gradient segment and its FLAT-OPAQUE-WHITE neighbor segments (packed only
a texel or two apart, all part of the same tight multi-segment chain) bakes as opaque-white right
next to transparent-black. `color_atlas` samples `filter_linear` (bilinear) at runtime — blending an
opaque-white texel with a transparent-BLACK one drags the RGB toward black too, not just the alpha,
producing a dark/gray fringe exactly at each joint. This is the EXACT bug class DEVLOG (10) fixed
years ago for flat fills ("any real asset is opaque everywhere in this texture, so linear sampling
only ever blends between two real face colors, never toward transparency") — reintroduced because
that invariant assumed every fallback color was opaque, which stopped being true the moment a real
gradient could have a legitimately transparent stop.

Fix: `bake_color` now stores PREMULTIPLIED alpha (`rgb * a, a`) — a no-op for any opaque texel
(`rgb*1 == rgb`), but a transparent texel's stored RGB is now always `(0,0,0)` regardless of its
nominal color, so bilinear blending toward it can only ever pull the neighbor toward transparent, not
toward an arbitrary dark color. `GamePreviewRenderer`'s shader un-premultiplies right after its own
texture sample (`fill.rgb / max(fill.a, EPS)`) so Godot's own (straight-alpha) canvas_item blend still
gets the correct final RGB — premultiplication only matters at the `filter_linear` sample itself.

**Verification**: parse clean, full suite green (1445 tests — 2 new in `polygon_sdf_test.gd`
locking in premultiplied storage, including a fully-transparent-with-arbitrary-RGB case). Real bake:
re-baked `human_s` through the fixed pipeline (composited via the corrected shader formula) — the
mouth/whisker curve is now crisp, uniformly bright, and fully connected at every joint, matching the
app canvas exactly; no new probe script kept (deleted after use, same as prior entries). EXE rebuilt.

---

## 2026-08-16 (3) — Runtime shader was discarding the baked color texture's own alpha, flattening
## tip-faded stroke gradients to a full-opacity blob

Real bug report on `human_s`: `head/nose`'s two comma-shaped marks and mouth/whisker curve — both
standalone-line `EdgeGradient`s with `tip_fade` (fades each end toward the gradient's own first
stop, which these particular assets set to alpha 0 — see `.claude/docs/GRADIENTS.md`) — rendered
correctly on the app canvas (a crisp line, bright/opaque in the middle, fading to transparent at the
tips) but as a uniform, blobby full-opacity shape in the Godot-exported atlas, losing the fade
entirely.

Root cause: `GamePreviewRenderer.CRISP_EDGE_ATLAS_SHADER_SRC`'s fragment shader —
`COLOR = vec4(fill.rgb, face_coverage)` — used `fill.rgb` (the baked color texture) for color but
threw away `fill.a` (that same texture's own alpha channel) entirely, replacing it with
`face_coverage` (pure SDF-silhouette coverage: 1.0 anywhere geometrically inside the stroke's ribbon
polygon, antialiased only at the polygon's own boundary). That was invisible/harmless as long as
every baked fill was opaque everywhere (true before this week's gradient-baking work — see 2026-08-16
(1)/(2) above), but a `tip_fade` gradient bakes REAL alpha variation into `color_atlas` along a
stroke's length (`EdgeGradientMath.sample_ribbon_point`/`StrokeBoundarySampler`), and the shader
never looked at it — so the whole ribbon rendered at full opacity end to end, exactly as if the
gradient weren't there at all.

Fix: one multiply — `COLOR = vec4(fill.rgb, face_coverage * fill.a)`. A no-op for any asset whose
fill is opaque everywhere (the overwhelming common case, unaffected), same 2-texture-fetch cost.
Real bake verification: baked `human_s` twice (old formula vs. the fix) via a throwaway probe
(`tools/_bake_probe3.gd`, deleted after use) that composited the actual baked SDF+color pair through
each formula directly — the two composites visibly differ exactly where a `tip_fade` edge exists
(the fixed one shows real fade toward each tip; the old one is flat-opaque throughout), confirming
`fill.a` is genuinely non-1 in the baked data and the shader now uses it.

Landed on top of the same-day parallel-bake/caching work below (unrelated, no conflict — this only
touches the shared shader string, which every bake path already writes verbatim regardless of which
pipeline produced the pixels).

**Verification**: parse clean, full suite green (1443 tests, no new suite — no test asserts against
the literal shader source string). EXE rebuilt.

---

## 2026-08-16 — Atlas Export: whole-asset caching (skip re-baking unchanged assets)

Follow-up to the same day's earlier perf work below — even at ~90s for 12 assets, a re-export right
after editing just ONE asset still re-baked all 12 every time. User asked for four things: skip
hidden layers/shapes (already done — see below), a real change-detection cache, the fastest bake path
per asset's actual needs (already partly done via the flat/gradient split), and some persisted
"last export" record both this app and the consuming stronghold project could reference. Investigated
first (3 parallel Explore agents) rather than guessing:

- **Layers/sub-layers already correctly excluded from the bake** — `StrokeBoundarySampler.build` uses
  the cascading `LayerStore.is_visible` (handles sub-layers via `parent_id`) already. No work needed.
- **Per-shape `FaceData.hidden`/`EdgeData.hidden` are baked on purpose** — a deliberate, documented
  standing decision (`CLAUDE.md` "Per-shape hide") matching `SvgExporter`'s own behavior. Left
  untouched.
- **`ExportBounds.compute` ignored visibility entirely** — a hidden layer's geometry still inflated
  the bake canvas bbox/padding even though it never actually got drawn. Real bug, fixed (below).
- **No caching existed anywhere** — confirmed greenfield. The reusable idiom (`hash(JSON.stringify(
  x.to_json()))`, exactly what `TextureBaker`/`GradientBaker` already use for their own bake caches)
  applies directly.

**The caching mechanism**: `AssetStore.content_hash(key) -> int` fingerprints a stored asset's raw
JSON entry directly (`_entries[key]` IS already the `AssetDocument.to_json()` dict — no
`materialize()`/`AssetDocument` construction needed just to check "did this change"). `AtlasManifest`
bumped to v5: each asset entry gains `content_hash`, the manifest gains a top-level `exported_at`
(`Time.get_datetime_string_from_system()`) — new `AtlasManifest.parse`/`read` are the reverse
direction (pure JSON-dict → typed shape, and a disk-IO wrapper), used by `AtlasExportCoordinator
.run_export` to read back the PREVIOUS export's manifest at the very start of every run. Deliberately
**no separate cache file** — the manifest already ships into the stronghold assets folder, so it's the
one shared "last export" record both projects can already see, instead of two copies that could drift.

For each asset, `run_export`'s prep loop now checks `store.content_hash(key)` against the old
manifest's recorded hash (matched by `source_path` — the stable `AssetStore` key, never the possibly
collision-suffixed `asset_name`, which isn't stable run-to-run). A match attempts real pixel recovery
via new `AtlasWriter.load_cached_region(page_path, rect, page_cache)` — `Image.load` + `Image
.get_region`, cropping the asset's own region straight out of the PREVIOUSLY WRITTEN atlas page PNGs
(color region derived as `sdf_rect * COLOR_BAKE_MULTIPLIER`, no geometry recomputation needed at all).
On success, that asset skips `materialize`/`StrokeBoundarySampler.build`/`PolygonSdf.bake`/
`bake_color` entirely — `done_steps += 2` claims its prep+bake progress credit up front, logged as
`"cached <name> ... -- unchanged since last export"`. Any failure at any step (no prior manifest, hash
changed, or the old page file missing/corrupt/rect-stale) gracefully falls back to a full fresh bake
for just that one asset, tagged in the log (`[cache: new]`/`[cache: changed]`/`[cache: stale]`) —
`load_cached_region` never throws, so one bad cached page can't break the whole export.

**Real structural change this forced**: `items`/`jobs` used to be 1:1 index-aligned (every asset both
packed AND freshly baked). Decoupled — `items`/`entries`/`sdf_images`/`color_images` now cover every
asset (cache hit or fresh, `sdf_images`/`color_images` populated immediately for a cache hit, since
`AtlasWriter.compose_pages` silently skips any placement whose key is missing from `images` — no
error surfaced, so getting that immediate population right was a correctness requirement); `jobs`
holds only fresh-bake assets, with a new parallel `job_asset_names` array replacing every `items[i]
.key` read in the `WorkerThreadPool` dispatch/completion code (two sites) since `items` is no longer
guaranteed aligned with the bake arrays. Also fixed a real bug this surfaced: the early return was
`if jobs.is_empty(): return true` — with caching, `jobs` (fresh-only) can legitimately be empty on a
FULLY cached re-export (arguably the most common case this feature exists for), and the old guard
would have wrongly skipped packing/writing/manifest entirely in exactly that case. Now correctly
`if items.is_empty(): ...` (nothing survived prep at all — the real original intent).

**`ExportBounds` visibility fix** (the other real bug found): new `_visible_edge_ids(doc)` mirrors
`StrokeBoundarySampler.build`'s own walk (via `TopologyOps.layer_shapes`, not a raw per-edge `.layer`
read, since a face's boundary edges are reached that way regardless of their own stored `.layer`) —
`compute()`'s bbox and `_padding_cells`'s stroke-width scan both now only consider edges reachable
from an effectively-visible layer. Per-shape `hidden` deliberately untouched (still contributes, same
as it still bakes); locked layers also deliberately NOT excluded (the ask was about visibility, not
lock state). One existing test constructed two edge-less vertices to test the "no edges" case — under
the corrected edge-driven walk that's no longer reachable at all (matches `VertexStore`'s own doc
comment: a real document never has an orphan vertex, delete-cascade prunes them), so the fixture was
updated to connect them with a real zero-width edge, preserving the test's own numeric intent.

**Explicit non-goals**: whole-ASSET-level caching only, not sub-asset/region delta baking (a changed
asset still fully rebakes itself — tracking which face/edge changed and only re-rendering that region
would need geometry diffing, region-limited compositing, and still forces a full repack whenever the
asset's own bbox changes; real correctness surface for a much smaller win in the common case of
"one whole asset changed at a time"). `tools/export_game_assets.gd` (a rarely-run one-shot dev script)
only got its now-broken call sites fixed for the new required params, not the caching logic itself.

`AssetStore.content_hash`, `AtlasManifest.parse`/`read`, `AtlasWriter.load_cached_region`,
`AtlasExportCoordinator._load_cached_images` are all new, unit-tested (`asset_store_test.gd`,
`atlas_manifest_test.gd`, `atlas_writer_test.gd`, `atlas_export_coordinator_test.gd`'s new "Whole-asset
export cache" section — including a direct pixel-byte-equality check across two runs of an unchanged
store, and regression tests for both structural bugs above). `export_bounds_test.gd` gained hidden-
layer/hidden-sub-layer/hidden-layer-padding tests plus an explicit regression guard that a per-shape-
hidden face on a VISIBLE layer still contributes to bounds (so a future pass can't accidentally
conflate the two, deliberately-different standing decisions).

Incidental: `AtlasExportCoordinator`'s own class/`run_export` doc comments (and a matching stale
paragraph in `.claude/docs/PREVIEW_CRISP_EDGES.md`'s "Exporting to the game" section) still described
the autonomous/debounced-auto-export design reverted 2026-08-04 — fixed both while already touching
this exact code/topic, to describe the real manual-only trigger (status bar pill / Ctrl+E).

---

## 2026-08-16 — Tessellation point-count scoping investigation (not fixed, mapped)

Follow-up to the caching work above and the same day's earlier per-item bake-timing log — a real
export's log showed several assets (human_s, untitled_2, rock_large) costing 40-80x more than others
with similar or even smaller polygon COUNTS and similar pixel counts. Investigated (not fixed, per
explicit scope): the real driver is polygon POINT count, not polygon count or pixel count, and it
compounds across three independent multipliers, all upstream of `PolygonSdf`'s own (already
bbox-pruned) per-pixel cost:

- **`StrokeRibbon._ROUND_STEPS := 8`** (`features/stroke_ribbon.gd`) — `_bend_points`'s ROUND join
  branch (`_rail`'s per-interior-point call) unconditionally inserts `_ROUND_STEPS - 1 = 7` points at
  **every** bend, regardless of how sharp or shallow the turn angle actually is. No early-out for a
  near-collinear point. Contrast: the SAME file's `_cap_steps(half)` (a round CAP's own arc, not a
  join) already scales its step count with stroke half-width — an existing in-file precedent for what
  an adaptive fix could look like, just never applied to the join case.
- **`FaceBoundarySampler.CURVE_STEPS := 12`** (`features/face_boundary_sampler.gd`) — every curved
  face-boundary side samples into a flat 12 segments regardless of chord length or actual curvature.
  Also reused by `EdgeJointGeometry.standalone_tangent_away_from_vertex` (its own doc comment already
  explains why: "instead of the live canvas's screen-adaptive one, since there's no 'screen' for a
  bake to adapt to" — confirming `CanvasView` maintains a SEPARATE, already-adaptive step count for
  its own live face-fill rendering, a second in-repo precedent for what "done right" looks like here).
- **`SketchStroke._MAX_SEGMENT_LEN := 0.5` / `_MAX_STEPS := 16`** (`features/sketch_stroke.gd`) —
  `_densify` subdivides every base segment into up to 16 sub-steps: for a hand-drawn/sketchy edge,
  this compounds directly with the ROUND-join multiplier above (each of the up-to-16 densified points
  can itself trigger a 7-point join insertion) and is built fresh per `sketch_passes` (no sharing
  between passes).

Concrete confirmation from the real `library.svgartdb`: "untitled_2" (the `"64x64 draft"` asset, 27
polygons) has 10 of 14 edges carrying `roughness/bowing/sketch_passes:2` with default (unset =
`ROUND`) cap/join — several of its curved, sketchy edges' polygons land in the 800-1000+ POINT range
each, versus terrain's ~5-8 points per polygon (32 straight, non-curved, non-sketchy edges) — this
tracks its real cost far better than its "27 polygons" count does. "rock_large" (60 polygons, 0
curved/sketchy edges — every stroke is a plain 2-point base) has small, cheap polygons despite the
higher polygon count; its own real cost (17.6s color bake) comes from being pixel-count-bound instead
(2 real gradients + 2 pattern links forcing the full-resolution color pass, not point-count-bound).

**Call-site map (bake-only vs. also-live-reachable)** — `StrokeRibbon`/`SketchStroke` (via
`build_strip`/`offset`/`passes`) are reachable from ALL of: `features/stroke_boundary_sampler.gd`
(bake — the actual motivating cost site), `ui/canvas_view.gd` (live on-canvas rendering),
`ui/color_edit_popup.gd` / `ui/outline_panel.gd` (live UI preview swatches), `documents
/svg_exporter.gd` (SVG export) — so any density change here is NOT bake-only, it changes on-screen
rendering and SVG output quality too. `FaceBoundarySampler.face_polygon`/`CURVE_STEPS` is reached by
`features/stroke_boundary_sampler.gd` (bake) and `features/edge_joint_geometry.gd` (both bake, via
`StrokeBoundarySampler`, AND live, via `CanvasView`'s own joint-bridging logic) and `features
/paint_apply.gd` (a live but infrequent per-click bbox lookup, not per-frame) — notably NOT from
`CanvasView`'s own direct face-fill *rendering*, which keeps its own separate adaptive step count
(confirmed via `EdgeJointGeometry`'s own doc comment, above) — so `CURVE_STEPS` itself has a narrower
live footprint than `StrokeRibbon`/`SketchStroke` do, but isn't bake-exclusive either.

**What an adaptive fix would need to touch, at a high level (no code written)**: join/cap facet counts
keyed off the actual turn angle instead of a flat constant, with `_cap_steps` as a working in-file
precedent for the shape of that change; `CURVE_STEPS` keyed off curve chord length/on-screen size
instead of a flat 12, the way `CanvasView`'s own live face-fill rendering already does for itself
(second, independent precedent); `_densify`'s segment-length threshold would need to interact
correctly with whatever bake-vs-live density split (if any) gets chosen for the two constants above,
since it's the most universally-shared of the three (reachable from every site listed above). Not
attempted here — deliberately scoped to investigation + write-up only, so a real design pass (touching
shared rendering-quality-sensitive code, not bake-only) can happen deliberately, once caching's actual
real-world impact is confirmed in practice.

---

## 2026-08-16 — Flat-only assets skip the 4x color supersample entirely (90s → real cut)

Follow-up to bbox pruning below — still ~90s across 12 assets. The color bake pass is
`COLOR_BAKE_MULTIPLIER^2` = 16x more texels than the SDF pass at the same per-pixel polygon-test
cost (see `GamePreviewRenderer.color_bake_dims`), so it dominates however fast the per-pixel test
itself gets. Its own doc comment already states the reason for existing: gradient/pattern banding on
tall assets — and, in the same breath, "Flat (non-gradient) fills are unaffected either way — zero
spatial frequency, any resolution reproduces them exactly." Most of a real asset library (per the
user's own pasted log: rocks, terrain, trees, props) has zero gradients or hand-painted-texture
faces — paying the 16x cost for them was pure waste the multiplier's own rationale never asked for.

`AtlasExportCoordinator.run_export`'s prep phase now scans each asset's `paint`/`pattern_recipe_ids`
(already computed there) for any real gradient/pattern; a flat-only asset's job carries
`needs_hi_res_color: false`. `_bake_job` branches on it: true bakes the color pass exactly as before
(full `color_bake_w`/`h`); false bakes it at the SDF's own coarser `bake_w`/`h` (16x fewer texels
tested against every polygon) then `Image.resize(..., Image.INTERPOLATE_NEAREST)`s up to the dims
the shared atlas packing still expects — NEAREST specifically so this never introduces a blend the
hard-per-texel bake design doesn't otherwise have (see `PolygonSdf.bake_color`'s own "never
blended/averaged at bake time" doc comment). This is, precisely, restoring the same-day-earlier
pre-`COLOR_BAKE_MULTIPLIER` resolution for exactly the assets that multiplier was never about. The
prep log line now tags a fast-path asset (`"[fast: flat, baked at sdf res]"`) so it's visible per-run
which assets are/aren't getting the speedup — a real gradient asset (human_s in the pasted log) is
unaffected, still bakes at full resolution.

`AtlasPacker`/`AtlasManifest`/page composition are all untouched — every color image is still exactly
`color_bake_w`×`color_bake_h` by the time it reaches them, regardless of which path baked it.

---

## 2026-08-16 — PolygonSdf bbox-pruned to cut Atlas Export's real bottleneck

A real export against `library.svgartdb` (12 assets) pasted back by the user showed 384s total bake
time, dominated by a handful of assets (human_s, rock_large, tree, untitled/untitled_2) taking
20-100s+ EACH despite the parallel dispatch from the same day's earlier entry. `PolygonSdf.bake`/
`bake_color`'s inner loop (`union_signed_distance`/`nearest_polygon_index`) was brute-force: every
baked texel tested every polygon's every edge, no spatial acceleration — O(pixels × total edges)
with a real per-call cost (`Geometry2D.get_closest_point_to_segment`/`is_point_in_polygon` are native
calls, not free), independent of how many worker threads the batch dispatch uses. For an asset with
many faces/parts (rock_large: 60 polygons) or a color bake up to 1024×1024
(`COLOR_BAKE_MULTIPLIER`), this is the actual cost floor no amount of threading alone fixes.

**Fix: axis-aligned bounding-box pruning, proven exact, not an approximation.** `PolygonSdf` gained
`_bbox(poly)`/`_bboxes_of(polygons)`/`_bbox_distance_lower_bound(p, bbox)` — a polygon's boundary
always lies within its own bbox, so the distance from `p` to that bbox is a valid LOWER BOUND on the
polygon's true distance whenever `p` sits outside the bbox (if `p` is inside/on the bbox the bound is
0 and useless, so those polygons are always still fully evaluated — this is what keeps deeply-
overlapping/nested polygons correct, see the new `test_union_signed_distance_with_bboxes_still_
evaluates_both_when_p_inside_both_bboxes` test). `union_signed_distance`/`nearest_polygon_index` both
gained an optional trailing `bboxes: Array[Rect2] = []` param — a short/omitted array reproduces
every existing caller's exact behavior unchanged (every pre-existing `polygon_sdf_test.gd` test still
passes verbatim, since they don't pass bboxes). `bake()`/`bake_color()` now precompute `_bboxes_of`
ONCE per call (not per pixel) and pass it straight through, so a pixel far from a given polygon skips
that polygon's whole edge loop entirely — a large, provably-lossless win specifically for assets with
many spatially-separated parts (scattered rocks, a character's many small features), exactly the
profile of the slowest assets in the pasted log.

**Also added: per-job self-timing in the export log**, since threading alone couldn't be ruled out as
a contributing factor from the pasted log alone (completion-timestamp deltas always sum to the total
by construction — that's not evidence of serialization one way or the other). `AtlasExportCoordinator
._bake_job` now measures its own `sdf`/`color` bake duration with thread-local `Time.get_ticks_msec()`
calls (no shared state, safe from a worker thread) and returns them alongside the images; the "baked
X" log line now reads `own: sdf Nms + color Nms = Nms`, directly comparable against the log's own
batch-elapsed timestamp — a big gap between the two would mean a task sat queued (a real scheduling
problem to chase next), a matching gap confirms the cost is genuinely the bake compute itself (what
this entry's fix targets).

---

## 2026-08-16 — Atlas Export progress dialog: two bars + timestamped per-item log

Follow-up to the same day's "non-blocking + parallel bake" entry below — a real run against the
project's own `library.svgartdb` was still taking ~10 minutes even parallelized, and the status bar's
thin inline bar gave no way to see WHERE the time was going. Two changes:

- **`AtlasExportProgressDialog`** (`ui/`, new, `PopupPanel`, code-built in `_ready()` per this repo's
  UI convention) — opened by `editor_shell._run_export()` right before the `run_export` await
  (`_export_progress_dialog.open()`), closed only by the user's own Close button (unlocked via
  `finish()` once the await resolves — deliberately doesn't auto-hide, so a failure's log stays
  readable). Two `ProgressBar`s: "Overall" (whole-batch %, mirrors `StatusBar`'s existing bar just
  bigger/labelled) and a second phase bar showing just the CURRENT phase's own % ("Preparing" /
  "Baking" / "Writing"). A 400×300 `TextEdit` log accumulates one line per notable event, each
  stamped `[  12.3s]` — elapsed since `open()`, i.e. since the export actually started — via
  `log_line()`.
- **`AtlasExportCoordinator`** gained two more signals to feed it: `export_phase_progress(phase,
  done, total)` (resets per phase, unlike the existing whole-batch `export_progress`) and
  `export_item_logged(message)`. The bake phase's dispatch changed from one `WorkerThreadPool
  .add_group_task` call back to individual `add_task` calls (one per asset, `task_ids` polled
  per-index each frame) specifically so each asset's own completion can be detected and logged by
  name — a single aggregate processed-count (what `add_group_task` exposes) can't answer "which
  asset is slow," only "how many are done so far." Every prep step and every bake completion gets
  its own log line (`"prepped <name>  (sdf WxH, color WxH, N polygon(s))"` / `"baked <name>
  (i/N)"`), so a slow run's log now directly shows which specific asset(s) dominate the time and
  how large their bake dimensions are — the actual diagnostic the flat 10-minute number couldn't
  give. `StatusBar`'s existing inline bar is untouched (still wired to `export_progress` alongside
  the dialog) — ambient feedback stays available even with the dialog closed.

**Not yet fixed, flagged instead**: `PolygonSdf.bake`/`bake_color`'s core loop
(`nearest_polygon_index`/`union_signed_distance`) is brute-force — every baked texel tests every
polygon's every edge, no spatial acceleration (grid/BVH). For an asset with many faces/edges at
`COLOR_BAKE_MULTIPLIER`'s up-to-1024×1024 color resolution, that's O(pixels × total edges) with a
real constant-factor cost, independent of how many CPU cores the new parallel dispatch throws at it
— likely the actual reason a real-world library still takes minutes. The new per-item log is what
would confirm this (large-bake-dimension assets should dominate the log's timing) — a spatial-index
fix is a separate, bigger change, not attempted here.

---

## 2026-08-16 — Atlas Export runs non-blocking with a progress bar, parallel bake

`AtlasExportCoordinator.run_export` used to run as one uninterrupted synchronous call (an `await`
only ever suspended for a hand-painted-texture face's GPU bake, per its own old doc comment) — a
library with many assets froze the whole app for the batch's duration, with the status bar's
"changes not exported yet" pill just gone and nothing to show it was working, not stuck. Two
changes, both scoped to `run_export` itself:

- **Non-blocking**: split into a sequential prep phase (materialize + `StrokeBoundarySampler.build`
  + any GPU pattern bake) that now `await get_tree().process_frame`s once per asset regardless of
  whether anything GPU-bound is in flight, and a separate bake phase (below). A new
  `export_progress(done: int, total: int)` signal fires throughout both — `editor_shell` wires it to
  `StatusBar.set_export_progress` once, right after `_status`/`_atlas_export` both exist (`_build_ui`,
  after `export_requested.connect`).
- **Parallel bake**: `PolygonSdf.bake`/`bake_color` (the actual per-asset pixel cost — up to
  256×256 SDF + 1024×1024 color per asset, see `GamePreviewRenderer.SDF_BAKE_MAX_CELLS`/
  `COLOR_BAKE_MULTIPLIER`) are pure CPU math over already-prepped data (no Node/Viewport/autoload
  access) once the prep phase has resolved them, safe to run off the main thread. Dispatched via
  `WorkerThreadPool.add_group_task` (one call, `jobs.size()` elements) instead of one asset at a
  time on the main thread — `WorkerThreadPool.get_group_processed_element_count` doubles as the live
  progress source while polling `await get_tree().process_frame` for completion. Each worker only
  ever writes its own index into a pre-`resize()`d `bake_results` Array (never appended/resized
  concurrently) — safe without a Mutex, the standard WorkerThreadPool parallel-for idiom.

`StatusBar` gained `_export_progress` (a `ProgressBar`, `ThemeProvider.COLOR_ACCENT` fill) shown via
`set_export_running(true)` in place of both the pill and the passive "export ✓ <time>" label —
`set_export_status` (already called at the end of `_run_export`) now also calls
`set_export_running(false)`, so `editor_shell` only ever needs the one `true` call before the
`await`. No `AssetDocument.FORMAT_VERSION` bump — UI/execution-shape only, nothing persisted changed.

---

## 2026-08-16 — Real gradients + stroke/line geometry in the game-exported atlas

The game-exported atlas (`AtlasExportCoordinator`/`PolygonSdf`, see `.claude/docs/PREVIEW_CRISP_
EDGES.md`) had two long-standing, documented gaps: a face's gradient fill baked to one flat swatch
color (the gradient's first stop), and stroke/line geometry wasn't baked at all — a standalone line
or a shape's own outline was simply invisible in the shipped atlas, gradient or not. Both fixed at
once, planned end-to-end (research → design → review → plan) before any code was touched, since the
bake pipeline, gradient math, and stroke topology all needed to be understood together first.

**Both fixes are zero runtime/shader cost, verified structurally, not just claimed**: the whole bake
is an offline, one-time step (`run_export()`, only ever invoked from the editor/`tools/`, never
reachable from the shipped game binary) feeding a runtime shader
(`GamePreviewRenderer.CRISP_EDGE_ATLAS_SHADER_SRC`) that just samples two pre-baked textures — left
byte-identical, no new texture, no new draw call. Every new cost is inside that one offline loop.

- **`PolygonSdf.bake_color`** gained an additive, optional `paint: Array[Callable] = []` param
  (nullable per-index via `.is_valid()`, checked before the existing `pattern_images` then flat
  `colors[idx]` — all 22 pre-existing tests unaffected, default `[]`). A `Callable(Vector2) -> Color`
  lets each polygon's own builder close over whichever analytic gradient formula actually applies
  (`FaceGradient`'s `axis_t`-based one, or a stroke's cross-track one) — kept entirely out of
  `PolygonSdf` itself, which stays domain-agnostic per its own class doc ("pure analytic, no
  domain-class access"). Evaluated directly per bake texel, no rasterization/GPU-triangle-
  interpolation step at all, so none of the "generic triangulator bridges distant vertices" seam
  classes `.claude/docs/GRADIENTS.md` documents at length for the live canvas's own mesh-based
  rendering can occur in a bake.
- **`EdgeGradientMath`** (`features/`, new) and **`EdgeJointGeometry`** (`features/`, new): the
  per-point stroke-gradient color math (`_cross_track_t`/`_cap_gradient_colors`/
  `_edge_gradient_colors`/`_dist_to_nearest_corner`) and per-document joint math
  (`_joint_turn_sign`/`_joint_bridge_eligible`/`_standalone_edges_at`/`_joint_partner`/
  `_standalone_tangent_away_from_vertex`) were lifted VERBATIM out of `CanvasView` (already pure —
  no `self._doc`/`_zoom`/`_world_screen` reads once `doc` is threaded explicitly) so both the live
  canvas and the new bake share one implementation instead of two copies drifting apart. `CanvasView`
  now just delegates; every `view_*` test seam stayed a passthrough, so no canvas-side test needed
  updating beyond relocating the pure-math ones into the new files' own suites. `EdgeGradientMath`
  gained one genuinely new function, `sample_ribbon_point` (no canvas equivalent — canvas only ever
  colors pre-built mesh vertices, never queries an arbitrary point): classifies a point as body vs.
  start/end-cap region and dispatches to the right formula, the fix that keeps the bake from
  reproducing the exact "whole-centerline search flips near a round cap" wedge bug already fixed once
  for the canvas path (2026-08-15). `EdgeJointGeometry` gained `chain_joints`/`join_bridge_polygon`
  (adapted, not lifted — CanvasView's own joint-fill code builds a GPU triangle batch; the bake needs
  a plain fillable polygon) — deliberately reuses only the still-working CONVEX-side gap fill
  (`StrokeRibbon.join_bridge`), NOT the abandoned concave-side smooth-blend feature reverted 4 times
  this same week (2026-08-15 (8)-(19)) — a bent BUTT-capped standalone chain gets its silhouette gap
  closed with a single flat blended color, not a full gradient across that small patch.
- **`StrokeBoundarySampler`** (`features/`, new) — the actual combined sampler, `FaceBoundarySampler`'s
  new sibling. Walks `TopologyOps.layer_shapes` per visible layer (the same non-quadratic "face + its
  boundary, or one standalone chain" enumeration the Layers panel already uses — avoids the O(n²)
  trap of re-deriving standalone-ness per edge across a whole document) and turns every stroke into
  real ribbon polygon(s) via the same `StrokeRibbon`/`DashSplitter`/`SketchStroke` primitives
  `CanvasView._draw_ribbon_edge` already renders on-screen with — one polygon per sketch-pass x
  parallel-line x dash-"on"-run. Built in a `texels_per_cell`-scaled magnitude before calling
  `StrokeRibbon` (so its own cap-facet-count clamp reacts to the bake's real resolution instead of a
  raw grid-cell width that would otherwise always clamp to the minimum), then scaled back down — every
  returned point is plain, scale-independent grid-cell space. `hidden`/`outline_hidden` deliberately do
  NOT gate baking (matches the existing, already-shipped convention for hidden FACES — editor-only,
  per `CLAUDE.md`'s "Per-shape hide" standing decision — and `SvgExporter`'s own existing behavior).
- **`FaceBoundarySampler._visible_faces`** switched from checking `layer.visible` directly to the
  cascading `doc.layers.is_visible(layer_id)` every other reader (`CanvasView`/`SvgExporter`/`Picker`)
  already uses — a real, if minor, pre-existing bug: a face on a visible sub-layer whose PARENT was
  hidden still baked. Fixed while this file was already being touched, so the new stroke sampler and
  the existing face sampler obey the same rule instead of two different ones.
- **`AtlasExportCoordinator`/`tools/export_game_assets.gd`** both now build `polygons`/`colors`/
  `paint` via one `StrokeBoundarySampler.build(doc, -Vector2(bounds.position), texels_per_cell)` call
  instead of `FaceBoundarySampler.polygons()/fill_colors()` directly (`FaceBoundarySampler`'s own
  public API is untouched, still used elsewhere) — both call sites updated together so they can't
  silently drift out of sync, matching the second file's own header comment ("mirrors the
  coordinator's own bake steps directly").

**Verification**: parse clean, full suite green throughout (1387 tests — new suites
`edge_gradient_math_test.gd`, `edge_joint_geometry_test.gd`, `stroke_boundary_sampler_test.gd` plus
extensions to `polygon_sdf_test.gd`/`face_boundary_sampler_test.gd`; several go all the way to real
baked-pixel assertions via `PolygonSdf.bake_color(...).get_pixel()`/`union_signed_distance`, not just
polygon counts — this codebase has a hard-won lesson that rendering/geometry code here has repeatedly
passed structural tests while still being visibly wrong when actually rendered). Beyond unit tests: a
throwaway probe script (`tools/_bake_probe.gd`, deleted after use, same technique as the 2026-08-15
concave-overlap investigation) built a small doc with a gradient face, a round-cap gradient
standalone line, and a bent gradient standalone chain, ran it through the exact `PolygonSdf.bake`/
`bake_color` calls `AtlasExportCoordinator` uses, and saved the actual baked color+SDF composite as a
PNG — confirmed by eye: smooth face gradient, smooth round-cap line gradient, and no gap at the bent
chain's joint. None of the real shipped `stronghold` assets have a gradient yet, so this probe was
necessary to actually exercise the new paths rather than just re-running the existing exporter on
unrelated flat-color assets.

EXE rebuilt.

---

## 2026-08-16 (2) — Color bake resolution decoupled from the SDF's, fixing blocky gradients on
## real assets

Same-day follow-up to the entry above. Real bug report on `human_s` (a full character sheet,
~100 cells tall): the eyeball ("ball", a tight LINEAR gradient) baked visibly blocky in the game
atlas, while the eyelashes ("cilios", flat fill) on the exact same document baked perfectly clean.
Traced to `GamePreviewRenderer.SDF_BAKE_MAX_CELLS = 256` — a cap on the WHOLE asset's texel budget,
fine for the SDF texture (edge crispness is reconstructed analytically at runtime, resolution-
independent) but never previously exposed for color, since a gradient used to bake to one flat
swatch (zero spatial frequency, immune to any resolution). Now that gradients bake for real (above),
a tall asset with a small tight gradient — `human_s`'s eye highlight spans ~2.4 grid cells, and at
this asset's own ~2.84 texels/cell that's under 10 texels across the whole gradient — visibly bands.

Fix: `GamePreviewRenderer.color_bake_dims(sdf_dims)` bakes the color texture at an exact integer
`COLOR_BAKE_MULTIPLIER = 4` finer than the SDF's own dims (same world extent, `cell_size / 4`).
Packing stays ONE `AtlasPacker.pack()` call (unchanged, at SDF resolution) — the new
`AtlasPacker.scale_placements(placements, factor)` derives the color layout by scaling every
placement's position+size by the same exact integer instead of re-packing color items
independently (which could reshelve differently on rounding and desync the two texture sets' shared
rect). Because the scale is an exact integer, `UV = rect / page_dims` is the identical fraction
whether measured in SDF-page or color-page pixels — **`AtlasManifest`, the runtime shader, and every
consumer are completely unchanged**, only the color PNGs ship finer. `AtlasPacker.placements_extent`
sizes the color pass's page canvas to the actual scaled content rather than `page_size * factor`
(which would've naively allocated a ~1GB canvas per page at the default 4096 page size, regardless
of how sparse it actually is) — bake cost stays proportional to real content.

All offline export-time cost — same zero-runtime-cost guarantee as the rest of this feature (spot-
checked: shader source untouched, manifest schema untouched).

**Verification**: parse clean, full suite green (1394 tests — new `atlas_packer_test.gd`
`scale_placements`/`placements_extent` cases, new `game_preview_renderer_test.gd` `color_bake_dims`
cases). Real bake: a throwaway probe (`tools/_bake_probe2.gd`, deleted after use) loaded `human_s`
straight from `projects/library.svgartdb`, ran the real `AtlasExportCoordinator.run_export()` bake
steps (now at 780x1024 color / 195x256 SDF, vs. 195x256/195x256 before), composited via the same
shader formula, and saved a PNG — the eye region now matches the clean app-canvas render exactly, no
banding. EXE rebuilt (code was already correct going in; the probe only reads/verifies).

---

## 2026-08-15 (18) — Tried and reverted (a fourth time): concave-overlap patch, real polygon clipping
## instead of a closed-form corner, still wrong on a real multi-segment line

Follow-up to (17) below, same day — the fourth real attempt at this bug. The three prior attempts
((14) parallelogram, (16) bisector, (17)'s revert back to (13)'s "leave the concave side alone") all
shared one assumption: the concave overlap is a small, single-sided wedge whose exact trim corner can
be derived in closed form. A first re-attempt this session reused that same "concave-side half-quad"
framing (just swapping the corner formula for `Geometry2D.intersect_polygons`) and, checked against a
throwaway rendered probe (`get_viewport().get_texture().get_image().save_png()`, same technique as
(2) above), rendered a spurious solid-black triangle displaced well down the strip's own body while
leaving the true near-vertex overlap unpatched — proof the assumption itself was wrong at a shallow
angle, not just the formula.

Rewrote around that: `CanvasView._append_joint_concave_blend` built each edge's own FULL-width local
ribbon rectangle near the joint (`_full_ribbon_quad`, both rails, not one side), found the true
overlap via `Geometry2D.intersect_polygons`, and colored every point as a blend of both edges' own
local colors (`_edge_local_point_color`) weighted by a "how deep inside each edge's own body"
containment (1.0 at that edge's own centerline, fading to 0.0 at EITHER of its own two rails) rather
than distance to one fixed rail line. Verified against the rendered probe at both a shallow (~19°)
and a right-angle bend, with both a plain 2-stop and a symmetric 3-stop "glow" gradient — all four
looked genuinely smooth, no wedge, no seam.

**Reported with a screenshot on the user's own real multi-segment glow-gradient line: both interior
joints still show a flat gray wedge notch cutting into the bright band** — the exact same class of
artifact as every prior attempt. The two-edge, single-joint probe apparently isn't representative of
whatever the real failure needs (a 3+-segment chain with two nearby joints, or some other property
the isolated probe doesn't capture).

Reverted outright (`git revert`, both the fix and its own DEVLOG entry) rather than a fifth attempt —
**at the user's explicit request to stop trying.** Back to (13)/(17)'s state: only the convex/gap
side is filled; the concave side keeps its original, narrower problem (a straight-cut seam where one
edge's gradient wins over the other, invisible for flat color). Five real attempts across this
feature's lifetime (three closed-form corner formulas, one polygon-clipping blend that checked out
against an actual rendered probe) have each looked correct against *some* verification method and
failed on the user's own real asset — this is now a known, accepted, NOT-being-actively-worked
limitation, not a to-do. Any future attempt needs to reproduce and verify against the user's own
actual multi-segment asset directly, not an isolated single-joint probe.

Parse clean · 1360/1360 tests pass · EXE rebuilt.

---

## 2026-08-15 (17) — Reverted (again): concave-overlap patch, still wrong on a real asset

Follow-up to (16) below, same day. (16)'s bisector-line fix was verified correct on every hand-built
test case (including a dedicated shallow-bend regression test), but on the user's actual asset it
made things worse in a NEW way: reported with a screenshot showing a stray flat gray wedge sitting
inside the stroke's own bright body, plus the original mismatched-overlap seam STILL present next to
it -- i.e. an extra wrong-place artifact layered on top of the original problem, not a fix for it.
Whatever's misidentifying "concave" vs. the patch's own placement for this specific geometry, three
independent attempts at this ((14) parallelogram, (16) bisector, now this) have each shipped looking
correct against hand-derived test cases yet failed differently on the first real asset tried.

Reverted outright (`git revert a4ee07c`) rather than attempting a fourth blind fix -- back to (13)'s
state: only the convex/gap side is filled; the concave side keeps its original, narrower problem (a
straight-cut seam where one edge's gradient wins over the other, invisible for flat color) rather
than any of the three worse artifacts these attempts introduced. A correct fix needs either an actual
rendered screenshot loop to verify against (not just hand-derived coordinate math) or real polygon
clipping (`Geometry2D.intersect_polygons`) instead of a closed-form corner formula -- not attempted
again this session.

`projects/library.svgartdb` had unrelated in-progress user edits (asset authoring in the running app)
at revert time -- stashed before `git revert`, popped back after, so nothing there was lost.

Parse clean · 1360/1360 tests pass · EXE rebuilt.

---

## 2026-08-15 (14) — Tried and reverted: concave-overlap patch, bad math on shallow bends

Follow-up to (13) below, same day. The convex/gap side renders correctly, but on the concave side a
gradient standalone line still shows a stray seam where its two edges' BUTT-cut ribbons genuinely
overlap (each colors that shared area from its own unrelated cross-track frame; whichever draws last
wins with a straight cut through what should read as one smooth gradient -- invisible for flat color,
which is why (13) left it alone). Attempted fix: repaint that overlap with one edge's own pattern
(lower id wins), using `corner4 = r_winner + r_loser - vid` ("parallelogram completion" from each
edge's own concave-side rail corner) to define the patch shape.

Reported with a screenshot on the user's actual (shallow-angle) asset: this made things visibly
WORSE -- a bright spike shooting outward past the stroke at each bend, not a subtle seam. Root cause:
that parallelogram shortcut only happens to be correct near a 90-degree bend. As the bend angle
shrinks toward straight, `normal_prev`/`normal_next` converge toward the SAME direction, so
`r_winner`/`r_loser` converge toward the SAME point -- and completing a parallelogram from two
nearly-parallel "edge vectors" is numerically degenerate: `corner4` shoots off to roughly `vid +
2*half` in that shared direction, twice the stroke's own half-width past the joint, instead of the
vanishingly thin sliver the true overlap actually is at a shallow angle. The true overlap of two
half-infinite strips at an angle is a general convex region bounded by up to 4 half-planes (each
edge's own two width bounds + its own cut-line side) -- a simple 2-vector parallelogram shortcut
can't capture that correctly at every angle; real half-plane clipping (e.g.
`Geometry2D.intersect_polygons`) would be needed.

Reverted outright (`git revert 217d610`) rather than patched forward -- back to (13)'s state: only
the convex/gap side is filled; the concave side's seam is still real and still open. A correct fix
needs actual polygon clipping, not the vector shortcut this attempt used.

Parse clean · 1360/1360 tests pass · EXE rebuilt.

---

## 2026-08-15 (13) — Fixed: join-bridge filled both sides of a bend, not just the convex one

Follow-up to (11)/(12) below, same day. Reported with two screenshots: the convex (outer) side of a
bend now filled correctly, but the concave (inner) side also got a fan, drawing a spurious hard-
edged triangle right on top of the two edges' own already-correct overlap there — messier than doing
nothing, not just redundant.

Root cause: `_build_joint_bridge_batch` filled BOTH the "right" (-offset) and "left" (+offset) side
unconditionally. Only one side is ever real geometry that needs a fill — at any bend, the two edges'
rails pull apart on exactly one side (convex, a genuine gap) and cross into each other on the other
(concave, already covered by each edge's own body). Which side is which flips with the turn
direction, so it has to be decided per joint, not fixed.

Fix: `_joint_turn_sign(dir1, dir2)` (new) returns the sign of the turn from edge1 into edge2 —
positive means the right (-offset) side is convex, negative means left (+offset) is (derived
algebraically from this file's own `perp()`/`Vector2.cross()` conventions, see the function's own
doc comment for the full derivation and why it holds regardless of the app's Y-up/down convention).
`_build_joint_bridge_batch` now builds only the winning side's fan; an exact-zero turn (straight-
through, or a full reversal) skips both — nothing to fill either way.
`test_joint_bridge_batch_fills_only_the_convex_side_for_either_turn_direction` (new) verifies both
turn directions pick the geometrically correct side, using an asymmetric two-color gradient so the
chosen side's own color proves which one was actually filled, not just its point count. The two
`indices.size() >= 3` tests from (11)/(12) still pass unchanged (halving to one fan per joint is
still >= 3).

Parse clean · 1360/1360 tests pass · EXE rebuilt.

---

## 2026-08-15 (12) — Fixed: (11)'s join-bridge fan painted a dark wedge over its own brightest point

Follow-up to (11) below, same day. Reported with a screenshot: the joint's geometric gap was closed
(no more background showing through), but a dark wedge notch still sat right on the bend, on an
asset whose gradient is dark-at-both-rims/bright-in-the-middle (a "glow" stroke). Root cause: each
fan's own apex vertex IS the shared vertex `vid` -- i.e. it sits exactly ON the centerline (cross-
track offset 0), not at either rail's extreme -- but `_build_joint_bridge_batch` colored it with the
same rail-extreme color (`t=0` or `t=1`) as the fan's boundary. On a symmetric glow gradient both
extremes are dark and the CENTER (t=0.5) is the bright stop, so the one point that should have been
the fan's brightest (its apex, sitting right where the two edges' own bright centerlines meet) came
out dark instead -- reads as a dark wedge sitting on the joint, distinct from (11)'s gap bug but
easy to mistake for a leftover instance of it.

Fix: the apex now samples each edge's gradient at its true centerline offset (`t=0.5`, via the same
`_edge_extreme_color` helper, just no longer restricted to the boundary's `0.0`/`1.0`), lerped
between `e1`/`e2` same as the boundary already was. `_append_joint_side_fan` takes the apex's color
as an explicit separate param instead of deriving it from `color_a`/`color_b`.
`test_joint_bridge_batch_gradient_uses_rail_extreme_colors` (2026-08-15 (11)) renamed to
`..._apex_uses_centerline_not_rail_extreme` and rebuilt around a 3-stop dark/bright/dark gradient
(the real reported shape) with explicit BEVEL joins for a deterministic vertex count, asserting the
apex is the bright stop while every boundary point stays the dark one.

Parse clean · 1359/1359 tests pass · EXE rebuilt.

---

## 2026-08-15 (11) — Add: real join geometry for standalone-line chain joints

Follow-up to (10) below, same day. Reported with a screenshot: a GRADIENT multi-segment line still
showed a visible defect at its bend joints — this time a black wedge-shaped gap, not the earlier
"ball". Root cause: (10)'s fix scoped the BUTT cap-flush to only edges that need it, but left BUTT
itself as the joint's whole answer — and BUTT alone just leaves a flat cut with nothing filling the
gap between two edges meeting at an angle (the exact pre-2026-08-09 wedge-gap bug, reintroduced
narrowly for gradient joints). Neither a cap fan (round-cap overlap fakes a flat-color corner but
"balls" a gradient one) nor a bare BUTT flush (fills nothing) can actually do a join's job — so this
adds one: `StrokeRibbon.join_bridge()` (new public wrapper around the same `_bend_points` bend math
`_rail` already uses for an interior bend within ONE edge's own polyline), called from a new
`CanvasView._draw_joint_bridge` for every genuine mid-chain joint between two INDEPENDENT standalone
edges. This is architecturally new, not a tweak: `StrokeRibbon`'s own header comment used to state
join geometry is only ever meaningful within one edge's own base array, since two separate EdgeData
records meeting at a shared vertex are never fused into one ribbon — still true for the ribbon body
itself, but the joint gap between them is now bridged separately.

`_joint_cap_overrides` now decides the BUTT flush per-end via a new `_joint_bridge_eligible(e1, e2)`
predicate (hidden/outline-hidden/dashed/multi-line/no-real-outline excluded — nothing will bridge a
gap for those, so their own cap stays authored instead of flushing to a gap), shared with the actual
draw path so eligibility can never drift out of sync with what's drawn. `_draw_standalone_line_joints`
(called once per layer, right after that layer's standalone lines) finds every degree-2 joint and
calls `_draw_joint_bridge`, which builds two independent vertex-anchored fan polygons (right side,
left side — mirroring `_append_gradient_cap`'s existing fan shape) instead of one connected loop: an
earlier attempt tried to close right-rail-to-left-rail directly into one polygon, which produced a
self-intersecting bowtie through the shared vertex and made `Geometry2D.triangulate_polygon` silently
return empty (caught by every join-style variant of the new geometry test failing). Each side is a
genuine circular sector centered on the joint (`join_bridge`'s points are always equidistant from it,
same as any `_bend_points` output), so it never needs the generic triangulator. Colored per side from
each edge's own resolved color at that exact rail extreme (`_edge_extreme_color`, sampling a gradient
at its own t=0/t=1 — exactly what its own body rail already renders there, no new "ball"-causing
interior sample), lerped across if the two welded edges' colors/gradients differ.

This finally makes the Join dropdown (Miter/Round/Bevel) mean something for standalone lines, not
just face boundaries — previously it only ever had an interior bend to act on within a single curved/
sketchy edge, never at a chain joint between two edges.

Parse clean · 1359/1359 tests pass · EXE rebuilt.

---

## 2026-08-15 (10) — Fixed: (9)'s joint-cap flush broke round corners on plain (non-gradient) lines

Reported with a screenshot: a multi-segment line's Cap/Join setting had no visible effect on its
corners, while a shape's boundary corners still respected it fine. Root cause was (9) below, from
earlier the same day: `_joint_cap_overrides` downgraded BOTH ends of every standalone-edge interior
joint to `Cap.BUTT` unconditionally. That fixed the gradient "ball" bug, but a flat-color line's
corner was never broken to begin with — two independently-drawn round-cap fans overlapping at a
joint is an invisible no-op for flat color, which is exactly what made a line's corner read as round
in the first place (the same mechanism a face boundary's corners still rely on, since face edges
were never touched by this override). Forcing BUTT there regardless of color killed that overlap,
flattening every line corner and ignoring its Cap/Join setting outright.

Fix: `_joint_cap_overrides` (`ui/canvas_view.gd`) now only flushes to BUTT when the edge itself is
gradient-colored (`e.gradient != null`) — the one case that actually needs it. Plain lines keep their
own authored cap at every joint again. `tests/unit/canvas_view_test.gd`'s
`test_joint_cap_overrides_flushes_shared_end_of_two_standalone_edges` split into
`..._flat_edges_keep_their_own_cap_at_joint` (new expectation: ROUND survives) and
`..._flushes_shared_end_of_two_gradient_standalone_edges` (old BUTT-flush expectation, now scoped to
edges with a real `EdgeGradient` set).

Parse clean · tests pass · EXE rebuilt.

---

## 2026-08-15 (9) — Fixed: gradient stroke shows a hard "ball" bump at a merged/interior line joint

Follow-up to "Merge Lines" below, same day. Reported with a screenshot: welding two lines at a
shared vertex left a bright, hard-edged hemisphere sitting right on the new joint instead of the
gradient reading as one continuous band. Root cause: `StrokeRibbon`'s own header comment already
documents that two separate `EdgeData` records meeting at a shared vertex are never fused into one
ribbon — each edge independently draws its OWN cap fan at ITS end, including at a shared vertex.
`EdgeData` defaults to `cap = ROUND`, so two edges meeting at any interior chain joint (not just a
freshly-merged one — any ordinary multi-segment line already had this) each draw a round cap fan
there. For a flat color this is an invisible no-op (two overlapping same-color semicircles). For a
gradient it isn't: `_append_gradient_cap`'s fan is colored in its own LOCAL radial frame, so two
independently-shaded fans overlapping at the joint produce a distinct radial highlight — reads
exactly as a shaded ball.

Fix: `StrokeRibbon.build_strip`/`build_polygon` gained optional `start_cap_override`/
`end_cap_override` params (default -1 = "use `cap`", so every existing call site is unaffected).
`CanvasView._joint_cap_overrides(e, eid)` (new) downgrades whichever end of a STANDALONE edge sits
on a vertex touched by exactly one OTHER standalone edge on the same layer — a genuine mid-chain
joint, unambiguous continuation direction — to `Cap.BUTT`, leaving a true free end (degree 1) or a
branch point (3+, ambiguous which direction to flush against) untouched. `_draw_ribbon_edge` applies
these only to the true first/last dash sub-segment — an interior dash gap's own ends stay `e.cap`
regardless, they're real free ends. Face boundary edges are untouched (`is_standalone_edge` false) —
a shape's corner is a deliberate join via its own `join` field, not a chain joint to flush away.

Parse clean · 1351/1351 tests pass · EXE rebuilt.

---

## 2026-08-15 (8) — Add: Layers panel "Merge Lines" (weld ≥2 selected lines into one)

Multi-selecting ≥2 same-layer EDGE-kind (standalone line) rows and right-clicking now offers "Merge
Lines" next to the existing "Group" — welds the selected lines into a single connected line instead
of nesting them into a sub-layer. `TopologyOps.merge_lines(doc, seed_edge_ids: Array[int]) -> int`
(`features/topology_ops.gd`, next to `merge_vertices`): finds each seed's own chain
(`standalone_chain_containing`), keeping only simple open polylines (exactly two chain-local
degree-1 vertices — a closed loop or branching chain has zero/more and is skipped, nothing
unambiguous to weld), then repeatedly welds the globally-closest pair of free endpoints belonging to
two still-separate chains via the existing `merge_vertices` (averages position, same "Figma-style"
merge the Vertex-mode Merge Vertices toolbar button already does) until one chain remains —
nearest-neighbor stitching, so 3+ lines chain together by proximity rather than only ever joining
the first two selected. `LayersPanel.merge_lines_requested(layer_id, member_seeds)` fires alongside
the pre-existing `group_requested` from the same multi-select popup, offered only when every
selected row is a line (`_on_shape_context`'s `all_lines` check); `editor_shell
._on_merge_lines_requested` resolves seeds to edge ids and calls `TopologyOps.merge_lines` inside one
undo step.

Real bug hit while writing this: the loop's freshly-stitched chain stored its two remaining free
ends as a plain `[a, b]` array literal (untyped `Array`), not `Array[int]` — reading it back on the
next iteration and assigning to a typed `Array[int]` local threw `SCRIPT ERROR: Trying to assign an
array of type "Array" to a variable of type "Array[int]"`, silently corrupting the merge for any
3rd+ line (only surfaced with 3 lines selected, since 2 lines never re-reads a freshly-built chain).
Fixed by building that array through an explicitly `Array[int]`-typed local before storing it.

Parse clean · 1344/1344 tests pass · EXE rebuilt.

---

## 2026-08-15 (7) — Fixed: "Fade corners" read as a sharp-cornered "witch hat" (flat horizontal
## bands + a vertical ridge), not a round glow

Follow-up to the entry below, same day, fourth round. Screenshots: a corner with a pointed vertical
peak and two flat horizontal "shoulders" leveling off on either side, not a soft dome. Root cause:
the blend factor was driven by `_dist_to_nearest_end`, an arc-length-along-the-centerline metric —
every point at a given length position (regardless of its cross-track/width offset) got the exact
same blend amount, so the fade's iso-color contours were flat horizontal bands, meeting the
centerline's own (independently-changing) blend at a sharp vertical ridge where the two met. Fixed by
switching to straight-line (Euclidean) distance to the actual corner VERTEX
(`_dist_to_nearest_corner`, `minf(p.distance_to(centerline[0]), p.distance_to(centerline[-1]))` — no
segment search needed at all, simpler than what it replaced) — this varies smoothly in every
direction from the vertex at once, producing genuinely circular iso-contours, i.e. a real radial glow
centered on the corner instead of a rectangular band. Concrete effect: a rail point at the SAME
arc-length as the corner is no longer automatically fully faded (unlike before) — since
`TIP_FADE_WIDTH_RATIO` is exactly half the stroke's width, that rail point now sits precisely on the
glow's own edge, unfaded, so the fade reads as a dome bulging from the centerline outward rather than
a flat-topped wedge spanning the whole width at the tip.

Parse clean · 1339/1339 tests pass · EXE rebuilt.

---

## 2026-08-15 (6) — Fixed: "Fade corners" read as a sharp diagonal facet, not a smooth blend

Follow-up to the entry below, same day, third round on this feature. The single-boundary-vertex fix
stopped the whole stroke turning solid white, but a straight edge's fade region still only got ONE
quad (2 rows: the corner, all faded, and the fade boundary, all normal) — the GPU's linear
interpolation across that one quad reads as a flat-shaded diagonal cut, not a soft fade (screenshots:
a white wedge cutting a hard-edged V into the stroke's black center band). Exact same class of bug
already fixed for round caps via `_cap_steps` — too few geometry steps where the color changes fastest
shows up as facets. Fixed by `CanvasView._tip_fade_steps(d)`, scaling the subdivision count with the
fade region's own on-screen length (same "~3px per step" density, clamped `[2, 24]`) —
`_subdivide_for_tip_fade` now inserts that many intermediate points per end instead of just one, so
several small quads approximate the ramp instead of one big one.

Separately along the way: also chased down why "Bevel" seemed to change a straight edge's look —
turned out to be a mislabel for the Cap dropdown ("Square", not the Join dropdown's "Bevel"). Confirmed
via `StrokeRibbon`'s own doc comment that Join genuinely cannot affect a plain 2-point straight edge at
all (no interior bend to join) — Square cap's dark blob/facet look is a separate, pre-existing, correct
consequence of `_cap_gradient_colors`' fan-with-black-center coloring for this gradient's black
plateau, same root cause as the earlier round-cap wedge investigation, not something this feature
touches.

Parse clean · 1337/1337 tests pass · EXE rebuilt.

---

## 2026-08-15 (5) — Fixed: "Fade corners" turned the whole stroke solid white instead of just
## fading its ends

Follow-up to the entry below, same day. User tried the new toggle on a short, wide "sample line"
test shape (length only ~4x its own width) and the whole thing turned flat white instead of showing
a normal band with faded tips. Root cause: `_edge_gradient_colors` per-point math was correct in
isolation, but a straight (or otherwise coarsely-sampled) edge's ribbon only has geometry ROWS at its
actual polyline vertices — a plain 2-point line has exactly two rows, its two endpoints, both of
which really do sit at arc-length 0 from an end, so both got colored fully toward the tip color. The
GPU then linearly interpolates vertex color across the ENTIRE quad between those two rows, not just
near them, painting the whole stroke the tip color. Fixed by inserting a genuine intermediate vertex
at the fade boundary before building the ribbon (`CanvasView._subdivide_for_tip_fade`/
`_insert_at_arc_length`, called from `_draw_ribbon_edge` only when `gradient.tip_fade`), confining
the GPU's interpolation to just the fade region and leaving the rest of the ribbon's rows — and the
normal cross-track band between them — untouched. Handles a short edge where the two fade regions
overlap correctly too (both inserts land in the right sorted order regardless of which was computed
first).

Parse clean · 1336/1336 tests pass · EXE rebuilt.

---

## 2026-08-15 (4) — Added: "Fade corners", an optional Butt-cap-only extra length-wise gradient
## fade at an edge's sharp corners

Requested feature: a Butt-capped edge's two flat corners show no variation along the stroke's
length at all (ROUND/SQUARE caps already get their own end treatment via the cap fan) — wanted an
opt-in extra gradient reusing the same stops there. Landed as `EdgeGradient.tip_fade: bool`: blends
the normal cross-track color toward the gradient's own first stop as a point nears whichever end of
the centerline is closer, fading in over the last half-stroke-width of length (no new authored
distance field, matches the SQUARE cap's own extension distance). Pure per-point color math inside
`CanvasView._edge_gradient_colors` (new `_dist_to_nearest_end` helper) — no new geometry or draw
call, since a Butt cap's corners are already just the ribbon rails' own first/last points, covered
by the same per-point pass the body runs through.

Gated to Butt-cap-only at the one authoring choke point (`RawStrokeEditSession._apply` /
`TopologyOps.apply_outline_style`), not re-checked at render time — a stale checked box surviving a
cap change can never reach the document. UI: a "Fade corners" checkbox inside the popup's Gradient
section, visible only while the section is open and Cap is Butt. `OutlineStyle` templates carry the
matching field too (Set/Copy Outline Style round-trip it). Known, accepted gap: SVG export doesn't
represent this at all — a native `<linearGradient>` has no length-wise dimension to fade across, and
approximating it was out of scope; canvas-only, same category as Atlas Export's own pre-existing
edge-stroke gap. `AssetDocument.FORMAT_VERSION` bumped to 40. Full design: `.claude/docs/GRADIENTS.md`
"Fade corners".

Parse clean · 1332/1332 tests pass · EXE rebuilt.

---

## 2026-08-15 (3) — Fixed: a gradient stroke rendered as one flat fill on a plain (default Butt/
## Miter, no dash, single line) edge

Bug report + screenshot: a gradient-enabled outline (stops correctly visible in the popup's own
gradient bar) painted as one solid color on the canvas instead of banding. Root cause was
`CanvasView._edge_needs_ribbon` not considering `e.gradient` at all — a plain Butt-cap/Miter-join,
non-dashed, single-line edge (the one combo that's allowed to skip the ribbon-polygon draw path,
see that function's own doc comment) fell through to `draw_line`/`draw_polyline_colors`. But
`EdgeGradient`'s axis is perpendicular to the stroke (bands ACROSS its width, see
`documents/edge_gradient.gd`), and `draw_polyline_colors` only ever varies color along a polyline's
LENGTH, never across its width. The fast-path call site (`_edge_gradient_colors(pts, gradient, pts,
width)`) passes the same points as both the sample points and the centerline, so every point's
cross-track offset was always exactly 0 — every point sampled the identical t=0.5 color, i.e. one
flat fill (whichever stop sits at the gradient's midpoint; the reported shape's stops put a black
plateau there, hence solid black). Only ribbon geometry has actual width to band a color across, so
fixed by making `_edge_needs_ribbon` return true whenever `e.gradient != null`, forcing every
gradient edge through the ribbon path regardless of its cap/join/dash/line-count. Added
`test_edge_needs_ribbon_true_when_gradient_even_with_default_flat_style`.

Parse clean · 1314/1314 tests pass · EXE rebuilt.

---

## 2026-08-15 (2) — Gradient stroke round-cap bug: one more real fix, then verified against the
## real renderer that the remaining "hard wedge" look is correct, not a defect

Follow-up to the entry below. User kept reporting the same hard-edged wedge after the local-frame
fix. Found one more genuine bug while re-deriving the math by hand: `_draw_gradient_ribbon` passed
`strip["start_tangent"]` straight into `_cap_gradient_colors` — but `start_tangent` is
`StrokeRibbon`'s own "away from the line" cap-EXTENSION convention (`base[0]-base[1]`, pointing
backward), while `_cap_gradient_colors`/`_cross_track_t` both need the FORWARD travel direction to
agree on which side of the normal is which. The START cap's fan came out left-right mirrored
relative to the body at that end — real, but visually near-invisible on this particular gradient
since its stops happen to be roughly symmetric. Fixed by negating it (`-strip["start_tangent"]`).
Added `test_gradient_ribbon_start_cap_matches_body_at_rail_junction` (a genuinely bent base, so a
reintroduced sign flip would show as a real color mismatch, unlike the near-symmetric real data).

**Then verified directly against the real renderer, since three rounds of pure reasoning had each
produced a plausible-sounding "fix" that didn't resolve the report.** Extracted the actual "nose"
edge (id 537, layer "nose" under `human_s`) straight out of `projects/library.svgartdb` — real
vertices, real QUAD curve offset, real 4-stop gradient (white → black plateau covering **57% of the
stroke's width** → white) — and rendered it two ways: (1) a from-scratch JS port of the exact same
math (no Godot involved, to check the math in isolation), and (2) a throwaway non-headless probe
scene (`debug_probe.gd`/`.tscn`, deleted after use, window positioned off-screen — same technique as
the CLAUDE.md gotchas' "verify via real launch" precedent) that builds this exact edge in a real
`AssetDocument`/`CanvasView` and saves an actual GPU-rendered screenshot. Both matched each other,
and both matched the user's screenshots almost exactly, confirming the current code is genuinely
correct: continuous at every rail junction, no search-flip, no sign mirroring, no draw-call seams.

**The "hard wedge" is not a rendering bug — it's the mathematically correct result of this specific
gradient's stop data.** A round cap is colored by perpendicular offset from the local tangent line
(same convention the straight body uses, so the two are seamless); at the cap's own tip, that offset
is forced to exactly the gradient's MIDDLE value by construction, and the half-disk's area is
geometrically concentrated near the tip (a circle's chord length is widest at its own center, narrows
to a point at each rail) — so whichever color sits at t≈0.5 necessarily dominates the cap's visible
area. This edge's stops put a **solid black plateau across the middle 57% of the gradient range**
(only 2 short ramps near the very rails), so the cap legitimately renders as mostly-black with a
fairly defined boundary. Tried an alternative "linear-in-angle" (instead of linear-in-y) coloring
model in the JS harness too, on the theory that it might look smoother — visually indistinguishable
from the current one for this data; a straight-line-in-any-single-parameter model fundamentally can't
avoid a fairly defined boundary once the gradient itself has a sharp plateau. Left the standing model
as-is (see `.claude/docs/GRADIENTS.md`'s "Edge stroke gradients" section) rather than switching to a
speculative alternative with no clear evidence it'd look better.

Parse clean · 1313/1313 tests pass · EXE rebuilt.

---

## 2026-08-15 — Fixed: gradient stroke round caps showed a hard-edged wedge, not a smooth curve

Bug report + screenshot: a thick edge/outline with a stroke gradient rendered its round caps with a
sharp, flat-shaded dark triangular notch instead of a smoothly curved continuation of the body's
banding. Three passes at this, the first two real-but-insufficient, the third the actual root cause:

1. **Seams between separately-drawn primitives.** `_draw_gradient_ribbon`/`_draw_gradient_cap`
   (`ui/canvas_view.gd`) issued one `draw_polygon()` per local quad/fan-triangle — each primitive's
   edge antialiasing resolves independently, so a shared edge between two draw calls isn't the same
   as a shared edge *within* one primitive (same class of bug already fixed for FACE gradients' clip
   regions). Fixed by batching both into one `RenderingServer.canvas_item_add_triangle_array` call
   per ribbon segment. Real fix, but didn't remove the wedge — only hairline seams.
2. **Coarse fixed-step tessellation.** `StrokeRibbon._cap_extra`'s round-cap fan used a flat
   `_ROUND_STEPS = 8` regardless of radius; added `_cap_steps(half)` scaling 1:1 with the cap's own
   radius (clamped `[8, 64]`). Also real, also didn't remove the wedge — proof the wedge wasn't a
   sampling-density artifact at all.
3. **The actual bug**: `_edge_gradient_colors`/`_cross_track_t` color a point by searching the
   *whole* centerline for its nearest point, then taking the perpendicular offset there — correct
   for a BODY point (which really does sit over one specific length-wise cross-section), but a CAP
   point sits entirely *outside* the centerline's own span (always exactly `width_px/2` from the
   endpoint). On a curved edge whose bend radius is comparable to the cap's own radius, an EARLIER
   segment further back along the same edge's own bend can end up geometrically closer to a cap
   point than the endpoint itself — the search silently flips which segment "wins" partway across
   the fan, and since that earlier segment's local frame points a different direction, the flip
   shows up as a sharp Voronoi-boundary seam: two flat-ish regions meeting at a hard straight edge,
   exactly the reported screenshot. Fixed by never searching for cap points at all — new
   `CanvasView._cap_gradient_colors(points, eg, anchor, tangent, width_px)` colors every cap point
   directly against its own fan's fixed local frame (`anchor` = the centerline's own endpoint,
   `tangent` = that endpoint's travel direction, exposed by `StrokeRibbon.build_strip`'s new
   `"end_tangent"`/`"start_tangent"` keys). Provably continuous with the body's own coloring at the
   two rail-junction points (both formulas clamp to the exact same segment there), and — by
   construction, no search — can never flip mid-fan again.

Parse clean · 1308/1308 tests pass · EXE rebuilt.

---

## 2026-08-14 (4) — Copy/Paste Outline Style on Layers-panel shape rows

Added a format-painter shortcut next to "Set/Remove/Edit Outline" — "Copy Outline Style" (shown
only when the shape has one) snapshots its resolved outline fields into
`editor_shell._outline_clipboard` via a new `TopologyOps.outline_style_from_edges` (mirrors
`shape_outline_info`'s first-edge-representative read, also clones the edge's `EdgeGradient` stops
if any); "Paste Outline Style" (always shown, disabled while the clipboard is empty —
`LayersPanel.set_outline_clipboard_available`) applies it with the same `TopologyOps
.apply_outline_style` call "Set Outline" already uses. Plain `OutlineStyle` value, not a library
entry — no id-link, no persistence, no `FORMAT_VERSION` bump. See `.claude/docs/OUTLINE_STYLES.md`.

---

## 2026-08-14 (3) — One shared ColorPicker config + Alpha slider + Recent Colors button, everywhere

User supplied a Godot inspector screenshot of a `ColorPicker` node with a specific flag set (minimal
VHS-circle wheel + sampler, alpha/intensity editable, everything else — mode dropdown, raw sliders,
hex, presets, swatch tray — off) and asked for it applied to every `ColorPicker` in the app, plus a
separate 10%-stepped Alpha slider (the native alpha strip has no step control) and a small "add to
recent colors" button at each one.

New `ColorPickerExtras` (`ui/color_picker_extras.gd`, static helper, no instance) —
`configure(p)` applies the flag set; `setup(p)` (what every real site calls) also appends a small
row as the picker's own last child (`ColorPicker extends VBoxContainer`, so it lines up like a
native row) with the Alpha `HSlider` + "+" button. Applied at all 5 real usage sites: `ColorBar
._picker`, `ColorEditPopup._picker`, `GradientPanel`'s per-stop swatch, `TextureGraphEditor`'s
marker swatch, `TextureNodeUI`'s per-param VEC4 swatch — the latter 3 are `ColorPickerButton`s, so
`setup(btn.get_picker())`.

Doing this needed the recent-colors history to be reachable from all 5 places, not just `ColorBar`
(which used to own it outright, `push_history`/`history`/`set_history`, persisted by `editor_shell`
reading/writing `Settings` around it). New `RecentColors` autoload (`core/recent_colors.gd`) is now
the sole owner — no in-memory cache, `push()`/`history()` read/write straight through `Settings`
every call, so `settings_test_case`'s per-test config isolation covers it automatically, and it's
callable from anywhere with zero relay plumbing through the coordinator layer. `ColorBar`'s strip is
now just a mirror (`RecentColors.changed` → `_rebuild_history_row`); `editor_shell._push_color_history`
now just calls `RecentColors.push(c)`.

**Real gotcha found while wiring the Alpha slider**: `ColorPicker.color`'s setter does NOT emit
`color_changed` on a plain assignment — only genuine interaction with the picker's own widgets does
(confirmed by an existing test, `color_bar_test.gd`'s `test_paint_color_round_trips_and_emits`, which
re-emits by hand after assigning — evidence this was already known, just not written down). So the
Alpha row's own drag handler manually emits `color_changed` after writing the new alpha back (so it
reads everywhere else — live preview, gradient stop preview — like a real edit), and every place that
reseeds a picker's color directly after `setup()` (`ColorBar.set_paint_color`, `ColorEditPopup.edit`/
`_seed_style_controls`, `TextureGraphEditor`'s two marker reseeds) needed a new
`ColorPickerExtras.resync(picker)` call right after, or the Alpha slider silently goes stale.

Also caught a GDScript closure gotcha writing the new autoload's own test: a captured `bool` local in
a lambda is a by-value snapshot, not a reference — `recent_colors_test.gd`'s `test_push_emits_changed`
had to swap `var emitted := false` for `var emitted := [false]` (an Array, a reference type) before
the assertion actually saw the mutation.

`color_bar_test.gd`'s push/dedupe/cap tests moved to new `recent_colors_test.gd`; new
`color_picker_extras_test.gd` covers the flag config, the Alpha slider both directions, `resync()`,
and the recent-colors button. `ColorPicker.color_mode`'s RGB enum constant is `MODE_RGB`, not
`COLOR_MODE_RGB` (confirmed via `ClassDB.class_get_integer_constant_list`, after a first guess failed
parse). Full suite green (1295 passed), parse check clean, EXE rebuilt.

---

## 2026-08-14 (2) — Fix halo margin too thin at high zoom, and gradient flattening on hover/select

Two follow-up bugs in (1)'s halo rework, both from a screenshot of a thick gradient-stroked line:

- **Halo ring razor-thin when zoomed in close.** The margin was a flat `+1.0` screen px on top of
  the real (already zoom-scaled) stroke width — invisible next to a 20-30px-wide stroke at high
  zoom. New `HALO_MARGIN_RATIO := 0.4` makes the margin scale with the real stroke's own on-screen
  width (`maxf(floor, width * 0.4)`), so the ring stays proportionally visible at any zoom; the old
  flat floors (3.0 selected / `HOVER_EDGE_WIDTH` 6.0 hovered) are kept as-is for thin edges.
- **Gradient stroke flattened to solid color the instant it was selected/hovered.** The halo
  rework's inner "real color" pass reused the SAME `gradient` local that had already been nulled
  out for the (still-relevant) no-outline flat-recolor path — so a gradient edge's real pass drew
  flat `e.stroke` instead of its actual gradient, even though the whole point of that pass was to
  keep showing the real look underneath the highlight. Fixed by reading `e.gradient` directly for
  the halo branch's inner pass instead of the pre-nulled variable.

New test seams `view_edge_real_width`/`view_edge_effective_gradient`; `canvas_view_test.gd` gained
`test_hover_halo_margin_scales_with_stroke_width_not_fixed` and
`test_hovering_gradient_edge_keeps_gradient_not_flat_color`. Full suite green (1288 passed), parse
check clean, EXE rebuilt.

---

## 2026-08-14 — Selected/hovered edge with a real stroke color draws as a halo, not a flat recolor

Bug: selecting/hovering a standalone line (or any edge with a real stroke color) fully recolored
its whole body to the highlight color (orange), hiding what color it actually was underneath —
e.g. a nose's 5 black lines all turned solid orange on select, indistinguishable from each other.

`_resolve_edge_draw_style` was designed for the opposite case (a no-outline edge — transparent/
zero-width stroke — needs SOME visible color when selected, since it has nothing of its own to
show) and got applied uniformly to every edge, including ones with a perfectly real color to
preserve.

Fix: `CanvasView._draw_one_edge` now checks `has_real_outline` (`stroke.a > 0 and width > 0`) —
when true and the edge is selected/hovered (and not read-only-tinted), it draws the highlight-color
pass first (wider, via the existing `_resolve_edge_draw_style` sizing) then redraws the edge's own
real color/width on top, so the highlight reads as a halo/outline around the real stroke instead of
replacing it. A no-outline edge keeps the old single flat-recolor behavior unchanged (it's the only
indicator that case has). Draw dispatch (ribbon/sketchy/curved/straight) extracted into
`_draw_edge_stroke` so both passes share it.

New test seam `view_edge_uses_halo(eid, selected, hovered)`; `canvas_view_test.gd` gained
`test_selecting_real_stroke_edge_draws_halo_not_flat_recolor` plus an assertion on the existing
no-outline test confirming it still stays a flat recolor. Full suite green (1285→1287 passed),
parse check clean, EXE rebuilt.

---

## 2026-08-12 (4) — Rework Paint column: Flat/Gradient/Texture into selection-driven actions + accordion

Follow-ups to (2)'s Paint column redesign, all from direct feedback:

- **"Simple left click in Shape mode is now painting the shape."** Root cause:
  `RecolorSession.commit()` unconditionally applied the color-bar's current color, even when
  `preview()` had never run. Since Flat is the accordion's default-open section,
  `_resync_flat_recolor()` (fired on every selection change) called `commit()` on every plain click
  — repainting whatever was selected to whatever color happened to be sitting in the picker, no drag
  involved. Fix: added a `_dirty` flag, set only by `preview()`; `commit()` now no-ops unless a real
  preview happened since the last `begin()`.
- **"Selecting/converting a shape to gradient never shows the gradient controls."** Root cause:
  `GradientPanel._init()` still had a leftover `visible = false` from the old design, where
  `editor_shell._on_gradient_target_changed` used to `.show()`/`.hide()` it directly. That call was
  dropped when (2) moved visibility ownership to the wrapping Gradient `DockSection`'s own
  expand/collapse — but nothing ever flipped the panel's own `visible` back to `true`, so it stayed
  permanently hidden inside an otherwise-expanded section. Fix: dropped the leftover default.
- **UI polish**: the 3 "Set to X" buttons moved from a standalone row above the accordion into each
  section's own header row (via `DockSection.add_header_control`, right-aligned since the header
  title expand-fills the row), relabeled bare `"Set"` (the header title already says which kind),
  and became real toggle buttons again sharing one `ButtonGroup` — kept in lockstep with the
  accordion via `expand_section` (presses the matching button + collapses the others, using a plain
  property assignment so it can never loop back into re-triggering an apply). Each section's inner
  descriptive hint text was removed — Flat's content is now empty, Texture's is just the linked-
  recipe read-out.

Tests: `recolor_session_test.gd` gained `test_commit_without_preview_is_a_noop`;
`paint_panel_test.gd` gained toggle/group/lockstep coverage, dropped the now-inverted "momentary, not
grouped" test. Full suite green, parse check clean, EXE rebuilt after each step.

See CLAUDE.md's "Paint column" standing decision addenda for the full mechanism.

---

## 2026-08-12 (3) — Add gradient handle 15° angle-snap toggle to the View Options panel

Requested: a toggle in the top-right canvas overlay that, while on, snaps gradient axis-handle
dragging to 15° increments — for lining a gradient's direction up cardinally/diagonally without
pixel-hunting. Default ON.

- `ViewOptionsPanel` gained a 6th toggle button, `Option.GRADIENT_ANGLE_SNAP` (new protractor/tick
  glyph), following the existing 5 buttons' pattern exactly (`_ORDER`/`_TOOLTIP`/`set_state`'s new
  6th param).
- `ToolContext.gradient_angle_snap: bool = true` — persisted via new
  `SettingsKeys.UI_VIEW_GRADIENT_ANGLE_SNAP`/`DEFAULT_VIEW_GRADIENT_ANGLE_SNAP` (default `true`,
  unlike its closest precedent `curve_snap` which defaults off), seeded at boot in
  `editor_shell._build_draw_view` and applied live from `_on_view_option_toggled`.
  `ShortcutActions.VIEW_GRADIENT_ANGLE_SNAP` has no default key (mouse-only, same convention several
  recent View Options/toolbar additions already use).
- `GradientHandleTool._drag_handle()`: while the flag is on and the dragged handle is `p1`
  (direction/radius — `p0`/idx 0 is a pivot with no angle, never snapped), rounds `p1`'s angle around
  `p0` to the nearest 15° via a new `_snap_to_angle` helper, preserving the exact radius.
- Deliberately lives in `ViewOptionsPanel` rather than `SettingsDialog` (where `curve_snap` lives) —
  the user explicitly asked for a canvas-panel button, not a settings checkbox. See
  `.claude/docs/GRADIENTS.md`'s File map for the full writeup.

## 2026-08-12 (2) — Paint column reworked: Flat/Gradient/Texture became selection-driven "Set to X" actions + a 3-way accordion, replacing click-to-paint

Requested: the Gradient/Texture buttons read as "click to paint the next thing you click," but the
user wanted them to mean "set the currently selected shape(s) to this paint kind" instead, plus
auto-expanding the matching properties panel when selecting an already-gradient/textured shape, plus
a proper Flat/Gradient/Texture visual split in the column.

Replaced the old click-to-paint tool family outright (confirmed via 3 clarifying questions: full
replacement, not dual-purpose; selecting/setting a gradient shape also auto-switches the active tool
so on-canvas axis handles appear; the 3 sections behave as an accordion, exactly one open at a time).

- **`PaintTool` renamed `GradientHandleTool`** (`features/paint_tool.gd` → `features/
  gradient_handle_tool.gd`), stripped to just on-canvas gradient axis-handle dragging + target-
  locking — no more click-to-paint fallback, `PaintMode` enum/`painted` signal/`_update_paint_cursor`
  all deleted. `ToolController.Id.PAINT`/`Id.PATTERN` removed entirely; `Id.GRADIENT` narrowed to
  just this.
- **New `features/paint_apply.gd`** (`PaintApply`, static functions mirroring `TopologyOps`'s idiom):
  `apply_flat`/`apply_gradient`/`apply_texture`, each a one-shot conversion of the current
  `SelectionModel` selection into that paint kind, one undo step. `apply_gradient` moved
  `PaintTool._paint_gradient`'s logic verbatim (current-color→black, bbox-fit default, same-kind
  restyle keeps axis geometry).
- **`FaceData` gained `PaintKind` enum + `paint_kind()`** (moved from `PaintTool._face_paint_kind`) —
  the shared "what kind of paint does this face have" query.
- **`ctx.paint_mode` renamed `ctx.active_paint_kind`**, repurposed from "which click-to-paint tool is
  active" to "which `PaintPanel` accordion section is open."
- **`ui/paint_panel.gd` restructured**: Flat/Gradient/Texture are now momentary "Set to X" buttons
  (no `ButtonGroup`), each with its own `DockSection` below (Flat: hint; Gradient: `GradientPanel`,
  same `gradient_slot()` contract; Texture: linked-recipe read-out) coordinated into a 3-way
  accordion (`expand_section`/`_on_section_toggled`/`_enforce_single_open`). The old "Paint
  Selection" toggle is gone — its live-recolor-while-dragging behavior folded into "the Flat section
  is the open one."
- **`main/editor_shell.gd`**: `_on_selection_changed` now calls `_sync_paint_target_from_selection`
  (expands the matching section + auto-activates `Id.GRADIENT` when the sole selected face is a
  gradient) and `_resync_flat_recolor` (generalizes the old Paint-Selection resync, gated on
  `active_paint_kind == FLAT`). `_on_toolbar` dispatches the 3 Paint-column buttons straight to
  `_apply_flat_to_selection`/`_apply_gradient_to_selection`/`_apply_texture_to_selection` instead of
  `ToolController.set_active`.
- `ShortcutActions` labels: "Paint"/"Gradient"/"Hand-painted texture tool" → "Set to Flat"/"Set to
  Gradient"/"Set to Texture" (ids/bindings unchanged, existing rebinds unaffected).

No `AssetDocument.FORMAT_VERSION` bump — UI/session-state only. New `Settings` key
`UI_PAINT_PANEL_SECTION` seeds `ctx.active_paint_kind` at boot.

Tests: `paint_tool_test.gd` → `gradient_handle_tool_test.gd` (flat/gradient/pattern-paint and cursor
tests removed — that coverage moved into new `paint_apply_test.gd`, testing `PaintApply` directly
instead of simulated clicks); `paint_panel_test.gd` gained accordion coverage, dropped
set_active/set_button_group/Paint-Selection tests; `tool_controller_test.gd`'s `Id.PAINT` test
switched to `Id.GRADIENT`; `face_data_test.gd` gained `paint_kind()` coverage. Full suite (1187)
green, parse check clean, EXE rebuilt.

CLAUDE.md's "Paint column" standing decision, the `features/`/`ui/` architecture-map bullets, and
`.claude/docs/GRADIENTS.md`/`HAND_PAINTED_TEXTURES.md` updated to match.

---

## 2026-08-12 — Fix: Layers panel drag-to-move-shape-to-another-layer stopped working — reintroduced the freed-row-mid-press bug via a second call path

Reported: "cannot drag and drop shapes to move to other layers as i used to." Session log showed
repeated `[layers] shape row pressed ...` lines but never the `_get_drag_data`
"started"/"refused" debug lines added for this exact prior bug — drag never even attempted.

Root cause: `dd1b62b` (yesterday's "restore Layers panel -> canvas selection" fix) added a
synchronous `_refresh_layers()` call at the end of `_on_panel_selection_changed`
(`main/editor_shell.gd`), which fires on every shape-row press via `panel_selection_changed`.
`_refresh_layers()` frees and recreates every `LayersPanel` row — exactly the hazard
`_refresh_layers()`'s own doc comment (and the near-identical one on `LayersPanel._deferred_refresh`)
warns about: freeing the just-pressed row before the engine's drag-threshold check ever fires kills
`Viewport.gui.mouse_focus`, so `_get_drag_data` is silently never called. The existing deferred-safe
wrapper (`_deferred_refresh_layers`, which polls `Input.is_mouse_button_pressed` before refreshing)
already existed and is used by the sibling handler `_on_layer_shape_select` — `_on_panel_selection_changed`
just called the sync version directly instead.

Fix: swapped the trailing `_refresh_layers()` for `_deferred_refresh_layers()` in
`_on_panel_selection_changed`. Parse check clean, full suite (1192) green, EXE rebuilt.

---

## 2026-08-11 (9) — Fix: Shift+WASD fast-nudge never fired at all — nudge defaults never registered the Shift-modified combo

Reported: "shift nudge to move shapes 8 times isn't working, doesn't move anything." Session log
showed no `[nudge]`/change activity at all on Shift+key presses — not even the (8) star-shape
corruption, just silence.

Root cause, one layer under (8): `ShortcutMap.resolve(combo)` is an exact-match lookup on the full
`keycode_with_modifiers` int (`features/shortcut_map.gd`) — it does not strip modifier bits and
fall back to a plain-key binding. `NUDGE_LEFT/RIGHT/UP/DOWN`'s defaults were only ever
`[KEY_A]`/`[KEY_D]`/`[KEY_W]`/`[KEY_S]` — no Shift-masked combo registered at all. So `Shift+D` was
never "dispatched to `_nudge`, which then reads a stale Shift state" (what (8) assumed) — the
`Shift+key` combo simply isn't in `_reverse` under ANY action, `resolve()` returns `&""`, and
`_unhandled_key_input` no-ops before `_nudge` is ever called. `_nudge`'s own
`Input.is_key_pressed(KEY_SHIFT)` 8x-multiplier check was dead code from the day fast-nudge shipped
(`d978781`), for all four directions, not just the Shift+D case (8) fixed — (8)'s fix only freed the
combo, it didn't register it anywhere.

Fix: `features/shortcut_actions.gd` — each nudge action's default now lists both combos, e.g.
`d[NUDGE_RIGHT] = PackedInt32Array([KEY_D, KEY_D | KEY_MASK_SHIFT])`. Confirmed no collisions
against every other action's default (`test_defaults_have_no_cross_action_combo_collisions` from
(8) covers the new combos too, still green). Full suite (1191) green, parse check clean, EXE
rebuilt.

---

## 2026-08-11 (8) — Fix: the REAL moving-shapes-breaks-curves bug — Shift+D collided between fast-nudge and Make Shape from Selection

(7) was a real fix but not the one the user hit — confirmed by checking the session log this time
(should have been step one; see CLAUDE.md's own "read the log first" rule). The log showed no drag
at all: `[layers] shape row pressed kind=2 seed=14` immediately followed by `[make-shape] f48 from 27
vertices` — "Make Shape from Selection" firing on a 27-vertex selection, not a drag/nudge.

Root cause: `d978781` ("Add fast-nudge: Shift+WASD moves 8x") added `Input.is_key_pressed(KEY_SHIFT)`
inside `editor_shell._nudge`, assuming Shift+D would still dispatch to `NUDGE_RIGHT` (bound to plain
`KEY_D`) with Shift read as a runtime modifier. But `SEL_MAKE_SHAPE`'s own default, set earlier the
same day, is the EXACT combo `KEY_D | KEY_MASK_SHIFT` — and `_unhandled_key_input`/`ShortcutMap
.resolve` dispatch on the full modified keycode with an exact match, so Shift+D always resolved to
`SEL_MAKE_SHAPE` and could never reach `_nudge` at all — the fast-nudge Shift-check for the D key was
dead code from the moment it was written. `TopologyOps.make_shape_from_vertices` angle-sorts the
selected vertices around their centroid into a new face/loop — always a *simple* (non-self
-intersecting) polygon by construction, but visually a spiky star when the vertices come from
scattered/unrelated shapes (any selection spanning a whole layer or multiple rows, e.g. via (6)'s
panel-selection mirroring) rather than one coherent boundary — exactly the screenshots.

Fix: moved `SEL_MAKE_SHAPE`'s default back to `Ctrl+Shift+F` (confirmed unclaimed — it's what the
binding was before that same-day move to Shift+D), freeing Shift+D for the fast-nudge path it was
always meant to reach. Also added `test_defaults_have_no_cross_action_combo_collisions`
(`shortcut_map_test.gd`) — iterates every action's compiled-in default combo and asserts no two
actions share one; the existing `conflict()` check only guards an interactive REBIND, never the
shipped defaults, which is exactly how this slipped in unnoticed. Full suite (1191) green, parse
check clean. (7)'s fix stays — a real, independent bug, just not this one.

---

## 2026-08-11 (7) — Fix: Shape mode's "keep selection intact" shortcut checked only the picked primitive, not the whole shape

(5)/(6) fixed a real bug in the Layers-panel selection path, but the user retested on a freshly
relaunched build and the star-shaped curve corruption still happened — proving the panel path wasn't
the (only) cause. Actual root cause was in `EditTool._select_target`'s SHAPE-mode shortcut from
earlier today's `2a2dff7` ("Shape mode drag on a multi-selected shape dropped the rest of the
selection"): `if not additive and ctx.selection.has(kind, id): return` checked only the ONE raw
picked primitive (often a single shared vertex, since Picker's SHAPE-mode "any" pick prioritizes
vertices) against the current selection — not whether the whole shape actually under the cursor was
already selected.

Two shapes sharing a vertex (very common in this hand-drawn icon style — an outline touching a
highlight touching a pupil) trip it directly: shape A is selected (narrowly, e.g. via (6)'s panel
mirroring, or from any earlier click), then the user Shape-mode-drags shape B, which happens to share
exactly that one vertex with A. Picker returns the shared vertex; `ctx.selection.has(VERTEX,
shared)` is true (it's part of A); the shortcut fires and keeps the STALE A-only selection instead of
reflooding to B. Dragging then moves the shared vertex (+ the rest of A) while B's other vertices
stay put — stretching B into the reported spike/star.

Fix: replaced the primitive-only check with `_component_fully_selected(comp)` — floods
`connected_component` from the picked target first (as before), then only skips the
reflood/re-clear when EVERY vertex/edge/face in that flood is already selected. A genuine
"re-click the same already-selected (possibly multi-shape) selection" still short-circuits
correctly (2a2dff7's original intent, preserved); a click that merely happens to land on shared
geometry between the old selection and a different shape now correctly reselects the full touching
network, matching what Shape mode's flood was always supposed to select. Regression test:
`test_shape_mode_click_on_shared_vertex_reselects_whole_touching_shape` (two faces sharing one
vertex, narrow selection on the first, drag on the shared vertex, assert the second face's own
vertices moved as one rigid unit with it). Full suite (1190) green, parse check clean.

---

## 2026-08-11 (6) — Fix: (5)'s revert dropped Layers panel → canvas selection entirely

Retest of (5) surfaced a second real requirement the revert lost: selecting a layer/shape row (or a
whole layer, which expands to its children) is supposed to highlight those shapes as a real selection
on the canvas grid — not just set edit-focus. (5) reverted `_on_panel_selection_changed` all the way
back to edit-focus-only, throwing that out along with the flooding bug.

Fix: reinstated real-`SelectionModel` population, but built from each shape's own
`TopologyOps.shape_component` (narrow — the same non-flooding call already used for the decimal-grid
sync), not the flooded `connected_component` that caused (5)'s curve-stretching bug — so a panel
selection now highlights/selects exactly the clicked rows' own geometry, no more, no less. Left out
the forced Edit-tool-mode switch to Shape mode entirely — selection highlighting is mode-independent,
so it wasn't needed for this to work, and dropping it removes the other half of what made (5)'s bug
possible (a forced Shape-mode drag moving a panel-driven selection the user didn't expect). Full
suite (1189) green, parse check clean.

---

## 2026-08-11 (5) — Fix: Layers panel selection was silently flood-selecting + force-dragging whole shapes, breaking curves

Bug report: "trying to move shapes will break them ... it is their curves that break". Session log
had nothing (`DebugLog` doesn't trace drag/select), so root-caused from the diff instead — the (3)
gradient-axis fix below had smuggled in an undocumented, unrelated change: `_on_panel_selection_changed`
started also clearing and repopulating the REAL `SelectionModel` (via the flooding
`TopologyOps.connected_component`, not the narrow `shape_component`) and force-switching Edit tool to
Shape mode, every time the Layers panel's own selection changed — outside Vertex/Edge/Face/Curve
mode. No DEVLOG entry ever documented it, and it directly contradicts this file's own standing
decision ("`_on_panel_selection_changed` ... deliberately separate from the real `SelectionModel`").

Effect: clicking one shape row in the panel silently multi-selected everything transitively touching
it (every shape sharing so much as one vertex, chained arbitrarily far) into the real selection. A
following Shape-mode drag/nudge then rigidly translated that whole flooded set — mathematically fine
in isolation, but combined with the same day's `_select_target` "already-selected, keep it intact"
fix, a plain click+drag on canvas would just as often land on an already-flood-selected vertex/edge
and move the entire stale flood instead of the one shape actually clicked, dragging distant vertices
across the canvas while their curved edges' cp1/cp2 (small chord-relative offsets) stayed put on a
now-enormous chord — rendering as the reported spiky/star distortion.

Fix: reverted `_on_panel_selection_changed` to its pre-(3) shape — `CanvasView.set_edit_focus` +
`_sync_decimal_grid_to_selection` only, real selection/tool-mode untouched. Removed the now-unused
`_edit_mode_blocks_panel_shape_select` helper. `editor_shell.gd` has no direct unit test suite (noted
in (3) too); full suite (1189) still green, headless parse check clean.

---

## 2026-08-11 (4) — Fast-nudge: Shift+WASD moves 8 cells at a time

`editor_shell._nudge` (WASD move) gained a Shift modifier — 8x the normal step (8 cells, or 0.8 cell
under the decimal sub-grid). `Input.is_key_pressed(KEY_SHIFT)` checked directly in `_nudge`, same
idiom `EditTool._drag_delta`'s own Shift cardinal/45°-lock already uses. No new `ShortcutActions`
entry — reuses the existing NUDGE_LEFT/RIGHT/UP/DOWN bindings, Shift is a plain runtime modifier on
top, not a separate rebindable action.

---

## 2026-08-11 (3) — Fix: whole-shape drag left a gradient face's axis behind

Bug report: moving a gradient-filled shape didn't move its gradient axis handles with it —
`FaceGradient.p0`/`p1` are absolute grid-space points (see `.claude/docs/GRADIENTS.md`), and
`EditTool.on_dragged` only ever translated `_move_vertices`, never a face's gradient. Every OTHER
whole-shape op (`mirror_shape`, `flip_shape`, `duplicate_layer`, `ClipboardOps.paste_selection`)
already transformed `gradient.p0`/`p1` in lockstep — only a plain drag was missing it.

Fix: `EditTool._begin_move_from_selection` now also snapshots `p0`/`p1` (into `_orig_gradient`) for
any face whose ENTIRE loop is inside the vertex set being dragged — i.e. only a true whole-shape
translation, never a partial reshape (dragging just one corner still leaves the axis alone,
Illustrator-like, unchanged). `on_dragged` re-applies the same delta to the snapshot every frame,
same idiom `_orig_pos` already used. Updated `FaceGradient`'s and `GRADIENTS.md`'s header comments,
which had explicitly documented the old "axis handle drag is the only thing that moves p0/p1" as
deliberate — narrowed to reshaping only, now that whole-shape translation is a documented exception.

**Second gap found retesting the same report**: `editor_shell._nudge` (WASD, the default keyboard
move) is an entirely separate move path from `EditTool`'s mouse drag — it never got this fix either,
so the user's retest (WASD-nudging a gradient shape) still showed the axis left behind. Pulled the
"which faces are fully-contained in this vertex set and have a gradient" check out into a shared
`TopologyOps.gradient_faces_fully_in(doc, vset) -> Array[int]`, used by both `EditTool
._begin_move_from_selection` (replacing its inline loop) and the new call in `_nudge` (which just
adds the nudge delta directly to `p0`/`p1`, no snapshot needed since each nudge is already an
incremental step, not an absolute-from-press delta like a drag). Regression test on the shared pure
helper (`topology_ops_test.gd`), since `editor_shell.gd` itself has no direct unit test suite.

---

## 2026-08-11 (2) — Directional duplicate naming (Left/Right/L/R-aware Duplicate) + two real duplicate bugs found chasing it

Started from a user bug report: "duplicating layers are not duplicating the shapes curves." Session
log (`_logs/session_20260811_141942.log`) showed the actual action was duplicating a **Group**
("eye L" → "eye L copy"), not a layer. Two real bugs found in `TopologyOps`, both fixed with
regression tests:

1. `duplicate_layer`/`duplicate_group`/`ClipboardOps.paste_selection` copied an edge's primary
   `curve`/`cp1`/`cp2` but never its optional `extra_cp1`/`extra_cp2` (multi-handle "force" handles,
   see CLAUDE.md "Multi-handle curved edges") — silently dropped on any duplicate/paste.
2. Much bigger: `duplicate_group` cloned a FACE member's fill polygon but never its **boundary
   edges** — a shape's stroke/curve lives on separate edge entities, found dynamically by walking
   consecutive loop vertices (`boundary_edge_ids`), not on the face itself. Only standalone-line
   edges (tagged with their own `group_id`) were being duplicated; a duplicated face-based Group
   member came out with literally no outline at all. Confirmed against
   `projects/library.svgartdb`'s actual broken "eye L copy" group (5 faces, 0 edges) and repaired it
   in place via a throwaway `tools/` script (deleted after use, not committed as permanent tooling).

While fixing #2, the user asked for a feature on top: **Directional duplicate naming**. If the
source's name carries a lone directional cue — the word "left"/"right", or an isolated letter
"L"/"R" (case-insensitive, set off from surrounding letters by anything else — space, underscore,
digit, hyphen, or string start/end; "leftover" and "Real" don't match) — a Duplicate no longer
appends " copy". Instead: the copy is named with the opposite term (case style preserved: ALL CAPS /
Capitalized / lowercase), and its whole duplicated geometry is flipped horizontally in place (reused
`TopologyOps.flip_shape`'s exact math, about the copy's own bounding-box center — not repositioned to
the character's actual other side, since the doc tracks no symmetry-axis reference to do that
correctly). So "eye L" → duplicate is a correctly mirrored "eye R", not a second left eye.

`TopologyOps.opposite_directional_name(name) -> String` is the pure detector (empty string = no
match = old "<name> copy" behavior). Wired into all three duplicate paths: `duplicate_layer`,
`duplicate_group` (both collect their newly-created vertex/edge/face ids and call `flip_shape` when a
swap applies), and the Layers panel's per-row "Duplicate" (`editor_shell._on_layer_shape_duplicate`,
which only had `ClipboardOps.paste_selection`'s raw id lists to work with already — a perfect match
for `flip_shape`'s own input shape — plus a new `TopologyOps.mapped_new_seed(kind, seed_id, comp,
new_ids)` helper to find which new face/edge corresponds to the original named seed, since
`comp`/`new_ids` share index order by construction). The per-row path only fires when the shape/line
already has an explicit custom name (`FaceData.name`/`EdgeData.name`) — the auto "Shape N"/"Line N"
label was never a real name to swap.

Bonus fix while in `flip_shape`: it mirrored `cp1`/`cp2` but not `extra_cp1`/`extra_cp2` either (same
class of gap as bug #1 above) — fixed, since the new feature reuses this function directly and any
multi-handle edge caught in a directional flip would otherwise silently un-mirror its extra handles.

**Same-day follow-up**: user reported gradient axis handles weren't swapping either. Real bug --
`flip_shape` reversed a face's loop and mirrored a curved boundary edge's `cp1`/`cp2`, but never
touched `FaceData.gradient.p0`/`p1` at all. Unlike `cp1`/`cp2` (vertex-relative offsets), a
gradient's `p0`/`p1` are ABSOLUTE world positions (see `FaceGradient`'s own header comment) — so
after a directional duplicate flipped a gradient face's geometry, the gradient axis stayed pointing
at wherever the ORIGINAL's axis was, completely detached from the now-mirrored shape. Added
`TopologyOps._mirror_point(p, axis2, axis_vertical)` (the `axis2 - p.<axis>` reflection formula the
vertex loop already used, factored out — distinct from `_mirror_offset`'s negate-about-zero, which
only makes sense for a relative offset) and applied it to `f.gradient.p0`/`p1` inside `flip_shape`'s
existing per-face loop. Fixes all three directional-duplicate paths at once, since they all route
through this one function.

## 2026-08-11 — Shape mode hover, stale Curve handles, and off-grid edges' read-only tint scoped to Edge/Curve mode

Three related canvas-overlay bugs, found via the same "circle traced over a face" screenshot bug
report, fixed one at a time as each fix exposed the next:

1. **Shape mode hover previewed only the picker's single vertex>edge>face-priority pick, not the
   whole shape.** `EditTool._select_target` already expands a Shape-mode click to the whole
   `TopologyOps.connected_component`, but `on_hover` just called `CanvasView.set_hover(kind, id)` —
   so hovering a shape's edge/curve highlighted just that one edge instead of the shape it belongs
   to. Fixed by routing Shape-mode hover through `set_hover_preview(connected_component(...))`
   instead, mirroring what click/drag already did. `tests/unit/edit_tool_test.gd
   test_shape_mode_hover_previews_whole_component_not_just_picked_edge`.
2. **A Curve-mode bend handle could survive a full tool deactivate.** `EditTool.set_mode`/
   `deactivate()` already clear `CanvasView`'s curve-handle state on every mode switch, but as a
   belt-and-suspenders measure `editor_shell._refresh_tool_ui()` (the one place already resetting
   `show_vertices`/hover on every tool/mode change) now also explicitly clears curve handles
   whenever the active tool+mode isn't `EDIT`+`CURVE`.
3. **The real bug**, found by tracing the still-visible grey ring back to actual document data
   (`projects/library.svgartdb`'s `human_s` asset): a "head" face's boundary has two vertices
   deliberately placed at a half-cell x (40.5, for symmetry) — genuinely off-grid by the Decimal
   sub-grid's own definition (see CLAUDE.md "Decimal (0.1) sub-grid"). Their 4 touching boundary
   edges have a real opaque black stroke, but `_resolve_edge_draw_style`'s `read_only` branch
   unconditionally swapped it for `COLOR_EDGE_READONLY` (muted slate) regardless of the active
   tool — correct by design for vertices (already gated to Vertex-mode-only via
   `vertices_visible()`), but edges have no such gate: `edges_visible()` is deliberately
   NOT tool-scoped (an edge's stroke is the asset's real outline, always rendered). Per explicit
   user request, the read-only tint itself is now scoped to the two modes where the drag-lock is
   actually actionable: `CanvasView.set_show_edge_readonly_tint(bool)` (new, mirrors
   `set_show_vertices`'s AND-gate idiom) is driven by `editor_shell._refresh_tool_ui()` — on only
   in Edit tool's Edge or Curve mode, off everywhere else (including no tool active at all) — so an
   off-grid edge renders its real stroke like any other edge outside those two modes, and only
   shows the "you can't drag me" indicator where that's relevant. `view_resolved_edge_style`
   (the test seam mirroring `_draw_one_edge`) respects the same flag.
   `tests/unit/canvas_view_test.gd test_off_grid_edge_readonly_tint_only_shows_in_edge_or_curve_mode`.

---

## 2026-08-11 — `DebugLog` became a session-scoped action log for AI bug analysis

User wanted a compact per-session trail of what they did (tool, asset, layer, shape/edge/texture/
outline touched) purpose-built for Claude to read during bug analysis, with a documented workflow
for adding/retiring temporary diagnostic lines. `core/debug_log.gd` already had ~70 call sites
across the codebase logging almost exactly the right content tagged `[area] message` — extended it
in place rather than building a parallel system (user's explicit choice over a separate log).

`DebugLog` now opens one fresh `_logs/session_YYYYMMDD_HHMMSS.log` per app launch (was: one
hardcoded file, truncated every time logging was toggled on) — retention caps at
`MAX_SESSIONS = 20`, oldest pruned on each new launch; "latest" is just the lexicographically-last
filename, no pointer file. New `DebugLog.set_context(asset, tool, layer)` writes a coalesced
`>> ctx asset=... tool=... layer=...` line only when that tuple actually changes, called from
`editor_shell.gd`'s `_refresh_tool_ui()` (tool/mode switch), `_set_active_layer()` (also covers
asset switch, since `_adopt_document()` always routes through it), and `_on_fs_rename()` (renaming
the active asset). `line(text: String)` itself is unchanged, so none of the ~70 existing call sites
needed touching. New `use_log_dir_for_test(dir)` test seam mirrors `Settings.use_config_for_test`.

Real pre-existing gotcha found and fixed alongside this: `tests/framework/test_runner.gd` never
called `DebugLog.set_enabled()`, so every test run already silently wrote into the live debug log
the first time any tool test exercised `DebugLog.line()` — harmless before (one file, truncated
each dev session anyway), but would have let a test run evict a real session from the new
retention cap. Fixed by disabling `DebugLog` by default in the runner; `tests/unit/debug_log_test.gd`
opts back in explicitly against a throwaway dir.

`.gitignore`/`export_presets.cfg` updated so `_logs/` never lands in git or a built EXE — session
logs contain real asset/file paths. New `.claude/docs/SESSION_LOG.md` documents the format and,
critically, the operational workflow: read the latest session log first when investigating a bug,
before speculative code reading; add temporary `[dbg:<tag>]` lines at suspect call sites during
analysis; once resolved, either remove them or comment them out in place with a greppable
`# DIAG(<date>): ...` marker so they're easy to re-enable if the bug recurs. Selection-change
clicks were deliberately left out of the permanent baseline (too high-frequency for a compact log,
usually implied by the action line that follows) — written into the doc as the workflow's own
worked example instead.

---

## 2026-08-10 (2) — ColorBar's picker is now a plain always-visible embedded `ColorPicker`, not a `ColorPickerButton`

Follow-up to the Paint column reorg below, same day: the user asked for the color panel itself
(screenshotted: the full RGB/HSV/Linear `ColorPicker` a `ColorPickerButton`'s popup shows) to stay
"always visible and fixed" in the column instead of opening on demand from a small swatch button.

`ColorBar` swapped its `_swatch: ColorPickerButton` for `_picker: ColorPicker` wrapped in a
`PanelContainer` (`_picker_wrap`, needed since `ColorPicker` — a `VBoxContainer` — has no `panel`
stylebox slot of its own for `set_color_warning`'s outline). `open_color_picker()` is gone outright —
there's nothing left to "open." Every other public method kept its exact signature
(`set_paint_color`/`get_paint_color`/`color_changed`/`push_history`/`history`/`set_history`/
`set_color_warning`), so `PaintPanel` and the rest of `editor_shell`'s wiring needed zero changes
beyond deleting the two now-pointless `open_color_picker()` call sites:
`ShortcutActions.TOOL_CHANGE_COLOR`'s dispatch entry (still real/rebindable, just an inert no-op now)
and `_on_canvas_middle_clicked`'s empty-space fallback (now a no-op too).

`color_committed`'s trigger had to change since a plain `ColorPicker` has no native "popup closed"
moment: a new one-shot `Timer` (`COMMIT_DEBOUNCE_SEC = 0.35`) restarts on every `color_changed` tick
and fires `color_committed` once it actually elapses — i.e. once the user stops dragging for 350ms.
A history-swatch pick still emits both signals atomically (no drag to debounce) and explicitly stops
the timer first, so a stale in-flight debounce from a preceding drag can't fire a second, redundant
commit right after. The bespoke recent-colors history strip (`push_history`, tied to actual
`PaintTool.painted` commits) is unrelated to and was left alongside `ColorPicker`'s own native
Swatches/Recent Colors sections (left at their engine defaults, not hidden) — two different features
that happen to share a name; `_history_row` switched from `HBoxContainer` to `HFlowContainer` so it
wraps across rows in the column's narrower width instead of overflowing horizontally.

`tests/unit/color_bar_test.gd` updated to poke `_picker`/`_picker_wrap` instead of `_swatch`; the old
popup-closed-based commit test now fires `_commit_timer.timeout` directly instead of
`_swatch.popup_closed`, rather than actually waiting out the real 0.35s debounce.

---

## 2026-08-10 — Paint column: every painting tool grouped into one column, Paint Selection live-sync

Consolidated every painting-related control into a single new dock column, `PaintPanel`
(`ui/paint_panel.gd`), inserted right after the canvas, before Layers. Before: Paint/Gradient/
Pattern buttons lived in `ToolBar`, the current-color swatch + recent-colors history floated as
`ColorBar` over the canvas's bottom-center, and the gradient stop/kind editor floated as
`GradientPanel` over the canvas's top-left. `PaintPanel` is plain and always-visible (like `ToolBar`
itself), not a collapsible `DockSection`.

`PaintPanel` doesn't own `ColorBar`/`GradientPanel` internals — `editor_shell` still constructs both
exactly as before and just parents them into `color_slot()`/`gradient_slot()` instead of
`_canvas_host`, so their public APIs and every existing `_on_gradient_panel_*` handler needed zero
changes. Both classes only lost their "floating overlay" framing: `ColorBar` dropped
`anchor_bottom_center()` + its floating stylebox override; `GradientPanel` dropped `anchor_top_left`/
`_apply_anchor`/`_anchor_margin` + its own floating stylebox override. `GradientPanel.set_gradient`'s
`if is_inside_tree(): _apply_anchor()` call went with it.

`ToolBar` lost its Paint/Gradient/Pattern buttons outright (the 3 `_add()` calls + preceding
separator), but `Btn.PAINT`/`GRADIENT`/`PATTERN` stay real enum values, still real
`ShortcutActions`-backed dispatch ids (G/GG, Ctrl+G, P keep working) — `editor_shell._on_toolbar`'s
existing `_BTN_TO_TOOL` dispatch needed no changes, same "logical id, no button slot" idiom
`Btn.REFERENCE`/`ADD_DIAMOND` already used. New `ToolBar.button_group()` getter exposes `_group` so
`PaintPanel`'s own Gradient/Pattern/Paint `ToolButton`s can join the SAME `ButtonGroup` resource
(shareable across Controls in different parents) — the whole app keeps exactly one active tool with
zero cross-panel bookkeeping; `ToolBar.clear_active()` (reads `_group.get_pressed_button()`) already
worked unmodified regardless of which panel holds the pressed button. `editor_shell._refresh_tool_ui`
now calls both `_toolbar.set_active(btn)` and `_paint_panel.set_active(btn)` unconditionally — each
is a cheap `has()`-guarded no-op for ids it doesn't own. Same dual-dispatch pattern for
`refresh_keycaps` after a rebind.

**New: Paint Selection**, a live-sync toggle (`Glyph.PAINT_SELECTION` — a dashed marquee with a
filled center dot, distinct from `Glyph.PAINT`'s flat rect+drip) sitting at the bottom of the column
next to the relocated Paint button. Deliberately NOT in the shared `ButtonGroup` — it's an
independent state, not a mutually-exclusive tool (Vertex mode can stay active while armed). While
armed (`editor_shell._paint_selection_armed`), every subsequent color change live-recolors every
currently selected face (fill)/edge (stroke) via a second `RecolorSession` instance
(`_paint_selection_session`) — orchestrated directly in `editor_shell`, the same idiom the existing
popup-driven `_recolor` session used (no new coordinator class): `ColorBar.color_changed` (fires on
every live drag tick) drives `.preview()`; a new `ColorBar.color_committed` signal — fires on the
picker popup closing, or atomically alongside a history-swatch pick, since a history click has no
separate "drag ended" moment — drives `.commit()` (one undo step) and immediately re-`begin()`s so
the next drag can preview again (`RecolorSession.commit()` always ends its own session).
`SelectionModel.changed` while armed commits whatever was previewed on the OLD selection first, then
re-`begin()`s over the NEW one (`_resync_paint_selection`), so switching the selection mid-arm never
silently drops an in-flight preview. Disarming (toggle clicked off) commits any pending preview too
(`RecolorSession.commit` is a safe no-op if nothing's active/changed).

**Middle-click on a plain face changed from a `RecolorSession` popup to an eyedropper + arm**
(reversing that one branch of the 2026-07-02 "Color popup = middle-click" design): selects the face,
seeds the swatch from its resolved fill (`ColorBar.set_paint_color`, no signal), and calls the new
`_arm_paint_selection()` — so the very next color pick live-recolors it (and anything else selected)
in place, rather than opening a popup scoped to just that one face. The gradient-face no-op branch
and both EDGE branches (whole-shape outline editor / standalone segment editor) are unchanged. As a
consequence, `_color_popup` (`ColorEditPopup`)'s shared shell instance lost its only other caller —
it now handles just the layer color-tag editor (`_on_layer_color_tag_requested`), so
`_on_popup_color_preview`/`_on_recolor_commit`/`_on_recolor_cancel` were simplified to drop their now
always-false `_editing_layer_tag_id == -1` branch, and the now-fully-dead `_recolor: RecolorSession`
field/construction was removed.

No `AssetDocument.FORMAT_VERSION` bump — this whole change is UI/session-state only, nothing about
the persisted document shape changed.

---

## 2026-08-09 — Merge Vertices toolbar button (Figma-style average merge)

New `TopologyOps.merge_vertices(doc, ids: Array[int]) -> int` collapses 2+ vertices into one at
their averaged position without breaking the shape: every edge referencing a doomed vertex
repoints to the survivor (`ids[0]` after de-duplicating), a self-loop the merge creates (both
endpoints landing on the survivor) is dropped, and a parallel duplicate edge the merge creates
(two vertices sharing a neighbor) is deduped down to one, same "avoid duplicate edges" idea
`find_between` already enforces elsewhere. Face loops are rewritten in place: the doomed id is
swapped for the survivor, a resulting consecutive duplicate (two merged corners that were
adjacent in the loop) collapses to one entry, and a face that falls below 3 distinct vertices is
removed — same shape-preserving rules `dissolve_vertex` already established. Curve offsets
(`cp1`/`cp2`/extras) need no adjustment since they're relative to their own edge's endpoints, so a
bowed edge stays visually consistent across the survivor's moved position exactly like an
ordinary vertex drag. 5 new tests in `topology_ops_test.gd` cover: averaged position, the <2-ids
no-op, an adjacent-corners square collapsing to a triangle (edge dedup + loop collapse together),
a shared-neighbor duplicate-edge dedup in isolation, and a triangle degenerating to a single
segment (face removed) when two of its corners merge.

Toolbar: a new momentary "Merge" button (`ToolButton.Glyph.MERGE_VERTICES` — two hollow dots
pulled inward by short arrows into one filled dot) sits right after Make Shape in `ToolBar`,
disabled until 2+ vertices are selected (`set_merge_vertices_enabled`, same "shell greys it out on
every selection change" pattern `set_make_shape_enabled` uses — wired into all 4 of that method's
call sites: `_refresh_for_document`, `_refresh_tool_ui`, `_on_selection_changed`,
`_after_model_change`). `ShortcutActions.SEL_MERGE_VERTICES` ships with no default key (mouse-only,
added to `shortcut_map_test.gd`'s `_MOUSE_ONLY` allow-list) under the "Edit" category next to
`SEL_MAKE_SHAPE`. `editor_shell._on_merge_vertices_requested` reads the selected vertex ids,
applies the op in one undo step (`_ctx.begin_change()/end_change()`), then clears the selection and
selects just the survivor — same "select the result" pattern `_on_make_shape_requested` uses.

---

## 2026-08-09 — Flip Shape: reverted the H/V button split back to a single trigger+popup, generalized the trigger badge to 2-way families

Reversed the entry directly below (same day) — the 2-button split turned out to be the wrong
simplification; putting Flip Shape back in line with Mirror Shape/Copy Curve's single
trigger+`DirectionPickerPopup` shape, then closing the one real gap that motivated the split in the
first place (Flip's 2 buttons had per-button keycap badges Mirror Shape/Copy Curve's shared trigger
never got), was simpler than maintaining 3 buttons across 2 different toolbar idioms.
`ToolBar._dir_family_modifier` (badge logic: "do all N directional actions in a family share one
modifier on their expected arrow key(s)?") was generalized into `_shared_family_modifier(shortcuts,
expected: Dictionary[StringName, PackedInt32Array])`, keyed by action → the allowed arrow
keycode(s) for that action specifically — Mirror Shape/Copy Curve pass one specific arrow per
direction (`left_to_right → [KEY_RIGHT]`, unchanged behavior), Flip Shape passes 2 entries each
allowing EITHER arrow of its own axis (`FLIP_SHAPE_HORIZONTAL → [KEY_LEFT, KEY_RIGHT]`,
`FLIP_SHAPE_VERTICAL → [KEY_UP, KEY_DOWN]`) since a flip is symmetric — which side triggered it
doesn't matter, only the axis does. `_flip_shape_trigger_btn`/`Glyph.FLIP_MENU`/
`flip_shape_menu_requested`/`_flip_shape_popup`/`_open_flip_shape_popup` all restored verbatim to
their pre-split shape. Added 3 tests to `toolbar_test.gd` covering the generalized badge logic
(empty by default since no family ships a binding, a mixed-arrow-same-modifier Flip Shape case, and
a mismatched-modifier rejection) — the previous entry's 2 button-press tests reverted back to
testing the single trigger + popup-open signal instead.

---

## 2026-08-09 — Flip Shape: split single trigger+popup button into 2 plain Flip H/Flip V buttons

Reversed Flip Shape's original 2026-08-07 trigger+`DirectionPickerPopup` design (shared with Mirror
Shape/Copy Curve) in favor of 2 plain always-visible half-width `ToolButton`s on one row —
`Glyph.FLIP` for both, distinguished only by `set_mirror_dir(TopologyOps.FlipDir.HORIZONTAL/
VERTICAL)`, same half-width-row idiom `ToolBar` already uses for Grid Scale Up/Down. With only 2
directions (vs. Mirror Shape/Copy Curve's 4), a popup was unnecessary indirection — pressing either
button now emits `ToolBar.flip_shape_requested(axis: int)` straight to `editor_shell
._on_flip_shape_requested`, no `global_rect`/popup involved (that handler and its gating,
`_mirror_shape_mode_active` + non-empty selection, needed zero changes). `set_flip_shape_enabled`
now greys out both buttons together; `refresh_keycaps()` gives each its own real keycap badge from
`ShortcutActions.FLIP_SHAPE_HORIZONTAL`/`_VERTICAL` directly (unlike Mirror Shape/Copy Curve's
combined `dir_mod` badge, which only makes sense for a 4-way family sharing one modifier).
`_flip_shape_popup`/`_open_flip_shape_popup` removed from `editor_shell.gd`; `Glyph.FLIP_MENU`
(the crossed-double-arrow trigger icon, now unused) removed from `tool_button.gd`.
`DirectionPickerPopup.setup()`'s optional `dirs` param (added for Flip Shape's old 2-entry set) is
harmless generic infra, no longer exercised outside `direction_picker_popup_test.gd`. See
Standing decisions "Add tool's shapes" bullet in `CLAUDE.md` for the toolbar-layout doc update.

---

## 2026-08-09 — Fix: default-styled edges rendered butt-capped on canvas, leaving gaps at shape joints

Bug report (user, inspecting the "tree" asset): outline gaps between adjacent boundary edges —
visible V-shaped notches cutting into the stroke wherever two edges meet at a sharp/reflex angle
(e.g. where the canopy's curved boundary meets the trunk box).

Root cause: `CanvasView._edge_needs_ribbon` (the gate deciding whether an edge draws via the cheap
`draw_line`/`draw_polyline` fast path or the cap/join-aware `StrokeRibbon.build_polygon` ribbon
path) treated `Cap.ROUND`/`Join.ROUND` as "the engine default, no extra draw needed" — but that was
backwards. Godot's `draw_line`/`draw_polyline` have no cap/join control at all; their native
rendering is abutting flat-ended quads, which matches `Cap.BUTT` + `Join.MITER`, not `ROUND`.
Meanwhile `EdgeData`'s own default cap/join genuinely IS `ROUND`/`ROUND` (`documents/edge_data.gd`)
— so essentially every edge in every asset that never touched cap/join (i.e. almost all existing
art) was silently downgraded to butt caps on canvas: no cap disc ever drawn at either endpoint, so
two edges sharing a vertex at a sharp/reflex angle left a visible wedge of whatever's underneath
(the face's own fill, or background) showing through. The 2026-08-01 (2) entry below fixed the
*non-default* case (cap/join explicitly changed away from ROUND/ROUND) but explicitly kept
ROUND/ROUND on the fast path "for zero visual regression risk" — that assumption is exactly what
was wrong.

Fix: flipped the condition — `_edge_needs_ribbon` now returns true whenever `cap != Cap.BUTT or
join != Join.MITER` (plus the existing dashed/multi-line checks), so the ribbon path (which
actually calls `StrokeRibbon._cap_extra` to draw a real cap disc at each edge's own endpoint) runs
for the common ROUND-cap case. A `ROUND` cap disc at each edge's own vertex is omnidirectional, so
it fills the joint regardless of the angle between the two edges — cross-edge corner joins are
still never fused into one ribbon (unchanged limitation, see `stroke_ribbon.gd`), but the round cap
disc now covers that gap in practice for the default/common case. `BUTT`/`SQUARE` caps can still
show a gap at a sharp/reflex shared vertex — matching what the exported SVG's own per-edge
`<line>`/`<path>` elements already rendered (export was never affected by this bug; `SvgExporter`
always emitted `stroke-linecap` explicitly per edge, independent of this canvas-only fast-path
gate).
`tests/unit/canvas_view_test.gd`: `test_edge_needs_ribbon_false_for_plain_edge` (asserted false for
a default ROUND/ROUND edge — the exact wrong assumption) replaced by
`test_edge_needs_ribbon_true_for_default_round_cap_edge` (asserts true) and
`test_edge_needs_ribbon_false_for_butt_cap_miter_join_edge` (asserts false, the one case that
genuinely matches Godot's native rendering); `test_edge_needs_ribbon_true_when_join_non_default`
now pins cap to `BUTT` so it actually isolates join (a non-BUTT cap alone already forces the ribbon
path). See also `.claude/docs/OUTLINE_STYLES.md`.

---

## 2026-08-07 (5) — Narrow the Esc fix, close the Layers panel's trash-glyph gap, drop the redundant row tooltip

Follow-up correcting/extending entry (4) below, per user feedback after it shipped.

**Esc fix was too broad.** Entry (4) made Esc stop deactivating EVERY toolbar tool. User: only the
Edit tool's mode buttons (Vertex/Edge/Face/Shape/Curve — a "selection mode" group) should lose that
behavior; directly mouse-click-dependent tools (Add, Line, Paint, Gradient, Reference, Texture, Dup
Scale) should keep backing out on Esc, same as always. `editor_shell._on_escape`'s third step is now
`if _tools.active_id() != -1 and _tools.active_id() != ToolController.Id.EDIT: _tools.deactivate_all()`
— one added exclusion, not a removal.

**Layers panel: closed the dead gap the removed trash glyph left behind.** `_Row._eye_x()`/`_lock_x()`
used to reserve `TRASH_W` to their left for the hover-only trash glyph that entry (4) already removed
— that reservation just became empty dead space. Both now sit flush against the row's right edge
(`TRASH_MARGIN` only). The color-tag dot, which used to share that same spot (hidden while hovered so
trash could take over), got its own slot left of the eye icon and is no longer hover-gated.

**Layers panel: dropped the per-row hover tooltip.** `PanelRow._draw()` sets `tooltip_text = _name`
unconditionally — on a layer/shape/Group row this just repeated the name already drawn on the row
itself, pure noise. Each Layers-panel row class's `_draw_content()` (which runs right after that
assignment, same override hook already used for everything else row-specific) now resets it to `""`.
Scoped to the Layers panel only, via the override hook — `FileSystemPanel`'s own `PanelRow` rows keep
their tooltip untouched, since the base class itself wasn't touched.

---

## 2026-08-07 (4) — Reference button relocation, Esc no longer detoggles tools, Layers panel cleanup + sub-layers, Add-shape right-click narrowing

Five separate, user-requested changes landed in one pass.

**Reference button moved into `ReferencePanel`, fused with clear.** The main toolbar's standalone
`Btn.REFERENCE` button is gone (enum member/shortcut/`_BTN_TO_TOOL` entry stay real, just no grid
slot). `ReferencePanel._ref_btn` replaces the old always-red `_clear` icon button on the opacity
row: empty reference → click activates the Reference tool; a reference is loaded → click clears it,
and hovering swaps the glyph to a red ✕ only while hovered. New `activate_requested` signal, wired
in `editor_shell` to the same `_on_toolbar(ToolBar.Btn.REFERENCE)` path the old button used.

**Esc no longer deactivates the active tool/mode.** Reversed the third step of `_on_escape`'s
cascade — a toggle-style toolbar button now only turns off via re-click, its own shortcut, or
switching to another button in its group. Esc still cancels an in-progress gesture and clears
selection, unchanged.

**Layers panel: three related fixes/additions.**
1. A layer row's highlight is no longer inferred from "are all its children currently selected"
   (`_all_children_selected_from` deleted outright) — it's a direct fact (`_selected_layer_ids`) set
   only by clicking/ctrl-clicking the row itself. Selecting every child one at a time no longer
   silently lights up the parent.
2. The hover-only trash glyph is gone from layer rows (`_Row._show_trash() → false`) — "Delete
   Layer" is a new right-click context-menu item instead, disabled when it would empty the document.
3. Sub-layers: `LayerData.parent_id` (one level of nesting only) + `LayerStore.add_sub_layer`/
   `is_sub_layer`/`children_of`. A sub-layer is still just an ordinary flat-`_order` entry — purely
   grouped by `parent_id` for the panel's tree DISPLAY, so z-order/export/paint needed zero changes.
   "Add Sub-layer" (top-level rows only) in the same context menu. `TopologyOps.delete_layer`
   cascades into sub-layers; `duplicate_layer` keeps a sub-layer's copy under the same parent.
   `AssetDocument.FORMAT_VERSION` bumped to 36 for the new field.

**Add-shape grid: right-click narrowed to Square only; Capsule gets a vertical alternate instead.**
Triangle/Circle's right-click now does nothing (previously all 4 opened `ShapePickerPopup`). Add
Capsule's right-click instead places a 90-degree-rotated (vertical) capsule —
`AddShapeTool.capsule_vertical`, threaded through `ShapeTypes.grid_corners`/`capsule_edge_curves`/
`capsule_preview_points`'s new `vertical` param (`ShapeTypes._rotate90_vec` rotates both the unit
corners and each curved edge's `cp1`/`cp2` by the same 90 degrees, a rigid transform that keeps
winding and the kappa-arc math correct for free). Resets to horizontal on every plain left click.

Full design rationale for each: `CLAUDE.md` Standing decisions.

---

## 2026-08-07 (3) — Remove the Mirror Region tool and the Preview dock

User asked to fully remove two unrelated features in one pass, no retrocompatibility concerns.
Clarified scope first: "Mirror" is three separate features sharing only a name — the live-symmetry
Mirror Region tool ("Mirror mode", `Btn.MIRROR_REGION`/key `M`), and the one-shot Mirror Shape/Copy
Curve/Flip Shape family (`DirectionPickerPopup`-backed toolbar triggers). User confirmed only the
Mirror Region tool should go; Mirror Shape/Copy Curve/Flip Shape were kept untouched.

**Mirror Region tool removed outright**: `features/mirror_region_tool.gd` (+ its test) and
`.claude/docs/MIRROR_MODE.md` deleted. Stripped from every consumer: `ToolContext.mirror_region`/
`mirror_active()` (and the mirror branch of `emit_live_change()`), `ToolController.Id.MIRROR_REGION`,
`ToolBar.Btn.MIRROR_REGION`/`Glyph.MIRROR`, `ShortcutActions.TOOL_MIRROR_REGION`,
`EdgeData.mirror_of`, and every `TopologyOps` region primitive (`mirror_across_axis`,
`is_region_valid`, `_axis2`, `_mirror_cell`, `_in_region`, `_is_slave`, `is_slave_cell`/`_vertex`/
`_edge`/`_face`, `clamp_delta_to_master`) — kept only `_mirror_offset`, the curve-offset-reflection
helper Mirror Shape/Copy Curve/Flip Shape also use. `Picker.pick`/`pick_for_mode`/`nearest_vertex`/
`nearest_edge`/`topmost_face` lost their `mirror_region` param entirely (was optional/trailing, so
every call site just dropped the argument). `CanvasView` lost the region-guide/handle drawing, the
slave-side dim/skip logic in `_draw_faces_and_edges`/`_draw_vertices`, and the sketchy/ribbon edge
mirror-reflect branches; `StatusBar` lost its "mirror ⇋" indicator. `editor_shell.gd`'s
`_after_model_change` dropped its now-pointless `reapply_mirror` bool param, `_on_escape` dropped
its Mirror-Region carve-out, and `_nudge`'s mirror-clamp branch came out. `EdgeData.mirror_of` was a
persisted field, so `AssetDocument.FORMAT_VERSION` bumped (see below).

**Preview dock removed outright**: `ui/preview_dock.gd`/`preview_panel.gd`,
`features/preview_defaults.gd` (+ their tests), and the whole ribbon "Preview" column/toggle/
Settings keys (`UI_PREVIEW_NEAREST_FILTER`/`UI_PREVIEW_CRISP_EDGES`/`DEFAULT_PREVIEW_*`) are gone.
`AssetDocument.preview_states` dropped too (same FORMAT_VERSION bump). `GamePreviewRenderer` was
dual-purpose — its instance-based live-render pipeline (`request()`/`_render()`/the `rendered`
signal/the debounce `Timer`/`CRISP_EDGE_SHADER_SRC`) only ever existed to feed this dock, but its
static SDF-bake math (`sdf_bake_dims()`, `SDF_SPREAD_CELLS`/`SDF_BAKE_SUPERSAMPLE`/
`SDF_BAKE_MAX_CELLS`, `CRISP_EDGE_ATLAS_SHADER_SRC`) is what Atlas Export's own bake step calls
directly — kept that half, changed the class from `extends Node` to `extends RefCounted` since no
instance state survives. `.claude/docs/PREVIEW_CRISP_EDGES.md` was trimmed to describe the
surviving Atlas Export technique rather than the removed dock, not deleted (Atlas Export's own
standing decision still points to it for the SDF bake history).

`AssetDocument.FORMAT_VERSION` bumped 34→35 for the two dropped persisted fields
(`EdgeData.mirror_of`, `preview_states`) — an old file's now-dead keys are simply never read again,
no migration needed. Full parse check + test suite green (1114 passed, 0 failed) before the EXE
rebuild.

## 2026-08-07 (2) — Add Capsule shape; restructure Add-shape toolbar into a 2x2 grid

Follow-up to the same-day Circle work below. User pushed back on Circle being a 4-vertex polygon
approximation rather than a literal single-vertex primitive — explained the real cost of a true
single-vertex circle (a brand-new topology primitive: `CircleStore`, its own SVG `<circle>` export,
its own picker/mirror/z-order/atlas code, breaking the "everything is shared-vertex points→edges→
faces" invariant) versus the shipped approach's free ride on every existing system, and confirmed
runtime performance is identical either way — both bake to the same SDF/color atlas texture pair,
so the distinction only matters at one-time editor bake time, not per-frame game cost. User accepted
keeping the current approach and asked for two more things: a Capsule (pill/stadium) shape, and
replacing the toolbar's single Add-Square button with a 2x2 grid of Square/Triangle/Circle/Capsule.

**Capsule geometry**: 2 straight sides + 2 semicircular caps, 6 vertices/6 edges (cap radius =
straight-length = `half`, fixed 2:1 aspect — kept it a single-scalar shape like every other Add-tool
shape, no second "length" control). The 4 curved edges (2 quarter-arcs per cap) turned out to need
*exactly* the same 4 `(θ, θ+π/2)` angle pairs `ShapeTypes.circle_edge_curves` already computes, in
the same order — a cap's quarter-arc tangent offset only depends on angle and radius, not the cap's
center position (`cp1`/`cp2` are translation-invariant offset vectors) — confirmed by direct
derivation before coding, not assumed. So `ShapeTypes.capsule_edge_curves(half)` is just `[STRAIGHT,
circle_edge_curves(half)[0], [1], STRAIGHT, [2], [3]]`, no new kappa math needed at all. Refactored
`circle_preview_points`/the new `capsule_preview_points` onto one shared `_sample_closed_shape`
helper rather than duplicating the sampling loop twice.

**Toolbar**: `ToolBar._ready()`'s single full-size `Btn.ADD_SQUARE` button became a 2x2 grid of 4
half-width buttons (Square/Triangle/Circle/Capsule) in two `HBoxContainer` rows — same half-width
sizing idiom the Grid Scale/Duplicate-&-Scale button pairs already used. The right-click-opens-
`ShapePickerPopup` wiring moved from being bolted onto Square specifically into `_add_shape_btn`
itself, so all 4 grid buttons get it automatically; `ShapePickerPopup.SHAPES` shrank to just the 3
shapes without a grid slot (Diamond/Hexagon/Octagon — Triangle and Circle moved out of the popup and
into the grid). `ToolBar.set_active`'s remap-to-Square fallback now only applies to those 3 popup-
only shapes; Triangle/Circle/Capsule each light their own real button.

Neither shape needed a `FORMAT_VERSION` bump or new export/picker/mirror code — same free ride
Circle already established. Full pipeline (parse check, 1240 tests, EXE build) green.

---

## 2026-08-07 — Add Circle to the Add tool, reusing curved-edge machinery for a round shape

User asked whether a vertex could "expand" into a circle with a custom size, similar to how curved
edges work. Scoped down via discussion into: Circle becomes a 6th shape type in the Add tool
(joins Square/Triangle/Diamond/Hexagon/Octagon in `ShapePickerPopup`), same click-to-place,
scroll-to-resize-before-commit flow the other 5 already use — no new interaction pattern, no new
persisted per-vertex/per-face "this is a circle" concept.

Geometrically Circle shares Diamond's 4 cardinal unit corners (`ShapeTypes.unit_corners(CIRCLE)`
now literally returns `unit_corners(DIAMOND)` — see below for why not `_regular_ngon(4)`), but its
4 boundary edges are real `EdgeData.CurveKind.CUBIC` arcs instead of straight, via the standard
4-point "magic kappa" bezier circle approximation (`ShapeTypes.circle_edge_curves`, kappa =
`4.0/3.0 * tan(PI/8)` ≈ `0.5522847498`). Because this reuses the exact same curve machinery Curve
mode's bend handle already manipulates, export (`SvgExporter._curved_face_svg`), picking, and atlas
baking all handle a placed Circle with zero new code — confirmed by reading those call sites before
writing anything. No `AssetDocument.FORMAT_VERSION` bump — `EdgeData.curve`/`cp1`/`cp2` were already
serialized fields, Circle is just a new producer of them.

`TopologyOps.add_polygon_shape` gained one new optional trailing param, `edge_curves: Array[Dictionary]
= []`, applied per-edge right after creation inside the existing corner loop — empty (every other
caller) keeps edges STRAIGHT exactly as before. `CanvasView.set_shape_preview` similarly gained an
optional `sampled_pts` param so the ghost preview traces the true sampled arcs
(`ShapeTypes.circle_preview_points`, built via throwaway `EdgeData` + `.sample()`) instead of a
straight (and, since Circle/Diamond share corners, visually indistinguishable-from-Diamond) polygon
outline. `ToolButton`'s `Glyph.ADD` glyph needed a Circle special case (`draw_arc`) for the same
reason — the generic unit-corners polyline branch would've drawn a diamond.

**Bug caught by the test suite, not by reasoning**: the first cut had `unit_corners(CIRCLE)` call
`_regular_ngon(4)` (deriving corners via `cos`/`sin` of computed angles) rather than reusing
Diamond's literal array. `cos(PI/2)` etc. aren't exactly zero in floating point (~1e-16 noise), so
`test_unit_corners_circle_matches_diamond`'s exact `PackedVector2Array` equality failed even though
the two shapes are geometrically identical. Fixed by having `unit_corners(CIRCLE)` literally return
`unit_corners(DIAMOND)`.

`TOOL_ADD_CIRCLE` ships with no default keybinding, matching the existing "Shortcuts can be fully
removed, mouse-only" convention every other popup-only Add shape already follows.

---

## 2026-08-06 (12) — Fix Stops list order silently desyncing from the gradient bar's marker order

User screenshot: the gradient bar's highlighted marker sits roughly in the middle of the strip, but
the highlighted row in the "Stops" list below is the LAST row, not the middle one — asked for the
list's row order to always match the bar's marker order, in both directions.

**Root cause**: `GradientEditSession._apply()` writes whatever `stops` array a handler hands it
straight onto `f.gradient.stops`, with no sort of its own — unlike `FaceGradient.add_stop`/
`set_stop`, which always re-sort by `offset` as their own class invariant. Three
`editor_shell.gd` handlers can change stops' relative offset order without re-sorting first:
dragging a marker past a neighbor's on the bar (`_on_gradient_panel_offset_committed`), clicking
the bar mid-strip to add a stop whose offset lands before an existing later stop
(`_on_gradient_panel_stop_add_requested`), and reversing (`_on_gradient_panel_reverse_requested` —
flipping every offset also flips the array's ascending order to descending). The Stops list's row
order is just array order, so any of these left it stuck at the pre-edit order while the bar (which
draws each marker at `offset * width`, independent of array order) moved on.

**Fix**: new shared `editor_shell._sort_gradient_stops(stops)` (a plain `sort_custom` by `offset`),
called right before `commit()` in all three handlers. Deliberately NOT called from the `..._previewed`
handlers (mid-drag) or from the up/down move buttons' handler — the move buttons swap `color` only,
never `offset`, so they can't desync order to begin with, and resorting live on every drag tick
would've broken `_GradientBar._dragging_idx`'s validity (it stays correct for a whole gesture only
because every preview tick re-derives `stops` from the same frozen begin()-time order).

The offset-drag commit handler needed one more piece: after a resort, the OLD numeric index passed
around no longer necessarily points at the stop that was actually dragged, but `set_gradient()`'s
selected-index clamping doesn't relocate it, only clamps it against the new size — a completely
unrelated row could end up highlighted. Tracked the dragged `Stop` object through the sort
(`stops.find(dragged)`) and added `GradientPanel.select_stop(idx)` so the handler can preset the
correct post-sort index before calling `commit()` — has to happen before, since `commit()`
synchronously runs the whole reseed chain (`_after_model_change → _refresh_gradient_panel →
set_gradient → _rebuild_stops_list`) that reads `_bar.selected_idx()` to decide the highlighted row.

Added `test_select_stop_sets_bar_selected_index` to `gradient_panel_test.gd` (the new public API);
the sort/reselect logic itself lives in `editor_shell.gd`, which this codebase doesn't unit-test
directly (no `editor_shell_test.gd` exists — same as every other gradient-panel handler). Full
suite: 1224 passed, 0 failed. See `.claude/docs/GRADIENTS.md`.

---

## 2026-08-06 (11) — Fix gradient bar's stop marker freezing mid-drag; enlarge the marker

User reported dragging a stop marker on the `GradientPanel`'s gradient bar: the underlying color
does change live, but the little square marker itself stays frozen in place until the mouse button
is released. Also asked for the marker to be made 2x wider and 3x taller.

**Root cause**: `GradientEditSession._apply` (unchanged, existing behavior) replaces
`f.gradient.stops` with a brand-new array of freshly-cloned `Stop` objects on every single
`preview()` call, mid-drag included. `GradientPanel`'s `_bar._stops` was only ever assigned by
reference, once, at target-lock/commit time (`set_gradient`/`set_stops`) — so the very first
`preview()` tick of a drag orphaned it: the bar kept drawing from the stale pre-drag array for the
rest of the gesture. The on-canvas shape rendering has no equivalent bug (`CanvasView` reads
`f.gradient` fresh on every redraw, never caching a `stops` reference), which is exactly why the
user saw the color update live but the panel's own marker lag behind.

**Fix**: new `GradientPanel.refresh_bar(stops: Array[FaceGradient.Stop])`, calling straight through
to `_bar.set_stops(stops)`. `editor_shell._on_gradient_panel_offset_previewed`/
`_on_gradient_panel_color_previewed` now call it right after `_gradient_edit.preview(...)`, handing
the bar the exact same `stops` array that was just applied to the model. Deliberately not a full
`set_gradient()` — that rebuilds every stop row's Controls from scratch, wasteful (and pointless) on
every mouse-motion event, so `refresh_bar` only touches the bar widget.

**Marker resize**: `_GradientBar`'s single `MARKER` constant (which did triple duty as width,
height, and the reserved space above the strip) split into `MARKER_W := 16.0` (2x the old 8.0) and
`MARKER_H := 24.0` (3x). `MARKER_TOL` (the point-distance hit-test radius) grew 10 → 16px to match —
without it, a click near the now-bigger marker's corner (half-diagonal ≈14.4px away from center)
would've missed, since the hit-test never grew when the visible marker did.

Updated `gradient_panel_test.gd`'s drag test to press at the marker's new precise center (y=16, was
8, hand-derived from the new constants) instead of relying on tolerance margin alone, and added
`test_refresh_bar_updates_bar_stops_without_rebuilding_rows`. Full suite: 1223 passed, 0 failed. See
`.claude/docs/GRADIENTS.md`.

---

## 2026-08-06 (10) — Gradient panel: drop the opacity field, add up/down stop reorder buttons

User feedback on the just-shipped `GradientPanel`'s stop rows (screenshot showing 3 rows, each with
swatch/hex/"100 %"/remove): remove the "100%" opacity field, and add buttons to swap a stop's place
with a neighboring one.

**Removed the per-row opacity `SpinBox`** — redundant with the swatch's own `ColorPickerButton`
popup, which already has `edit_alpha = true` and its own alpha slider; the standalone field was
just a second, more cluttered way to edit the exact same value. Deleted `tests/unit
/gradient_panel_test.gd`'s `test_opacity_spinbox_change_emits_color_committed` outright (no
replacement — coverage of alpha-via-swatch already exists in
`test_swatch_preview_then_popup_closed_commits`).

**Added up (`↑`)/down (`↓`) buttons per row**, new `GradientPanel.stop_move_requested(idx, delta)`
signal (`delta` ±1), disabled at whichever end of the list has no such neighbor. Since
`FaceGradient.stops` is always kept sorted by `offset` (`_sort_stops()`, called after any
`add_stop`/`set_stop`), a naive array-index swap would just get silently undone the next time
anything re-sorts — so the shell's new `editor_shell._on_gradient_panel_stop_move_requested` swaps
the two stops' `color` fields instead, leaving `offset` untouched. That's not a workaround; it's
provably the *same* final (offset, color) pairing an offset-swap-and-resort would produce (either
operation exchanges which color sits at which of the two fixed offset slots), and it needs no
resorting at all, so it composes trivially with `GradientEditSession`'s existing atomic
begin+mutate+commit shape (mirrors `_on_gradient_panel_stop_remove_requested`'s guard-and-cancel
pattern for an out-of-range index).

Stop row's child layout shifted: swatch(0), hex(1), up(2), down(3), remove(4) — was swatch/hex/
opacity/remove. Updated every hardcoded child-index lookup in `gradient_panel_test.gd` accordingly,
plus 3 new tests (buttons disabled at both list ends, each button's emitted `(idx, delta)`). Full
suite: 1222 passed, 0 failed. See `.claude/docs/GRADIENTS.md`'s updated control-tree writeup.

---

## 2026-08-06 (9) — Gradient panel/handles lock in place once shown; style-change hover cursor for every paint-family mode

Follow-up to (8), same day. User wanted the just-shipped `GradientPanel`/axis-handle overlay to stop
flickering closed the moment the mouse left the target face or its selection: once shown, it should
stay up for as long as the Gradient tool is active, only actually disappearing when the tool is
toggled off. And a new ask: when hovering a face whose current fill style differs from the active
paint-family mode (flat/gradient/pattern), the cursor should visibly signal that a click there would
change its style, not just re-edit it — symmetric in both directions (Gradient brush over a flat
face, and flat/pattern brush over a gradient face).

**`PaintTool.on_hover`** no longer re-resolves (or clears) the gradient target on every hover tick.
It now only computes a fresh target via the existing `_gradient_handle_target` (selected face wins,
else the directly-hovered face's own gradient) when nothing is locked yet
(`ctx.canvas.gradient_handle_face_id() == -1`); once a target is showing, hovering elsewhere is a
no-op for it. `activate()` and a paint click (`_paint_gradient`) are unchanged as the only two things
that ever set/replace the target — `deactivate()` is the only thing that clears it. This directly
implements the requested behavior: toggling the Gradient tool on with an already-gradient-painted
shape selected shows the panel/handles immediately and keeps them there; toggling on with a
non-gradient (or no) selection shows nothing until an actual left-click paints one.

**New `PaintTool._update_paint_cursor(hit)`**, called from both `on_hover` and `activate()`: compares
the hovered face's real kind (`gradient != null` → GRADIENT, `pattern_recipe != -1` → PATTERN, else
FLAT, via a new static `_face_paint_kind`) against `ctx.paint_mode`. A mismatch sets
`ctx.canvas.mouse_default_cursor_shape = Control.CURSOR_CAN_DROP`; a match (or hovering an edge/empty
space) resets to `CURSOR_ARROW`. Runs for all three paint-family modes uniformly, not just Gradient —
`MirrorRegionTool` already established the "tool sets `mouse_default_cursor_shape` directly from
`on_hover`" convention this reuses. `deactivate()` resets the cursor to `CURSOR_ARROW` too, same as
it already clears the gradient handles.

Added 7 tests to `paint_tool_test.gd`: hovering away after a lock doesn't hide handles, deactivate
still clears both the lock and the cursor, and one cursor test per mismatch/match direction
(gradient-over-flat, gradient-over-gradient, flat-over-gradient, pattern-over-gradient). Full suite:
1220 passed, 0 failed. See `.claude/docs/GRADIENTS.md` for the updated standing-decision writeup.

---

## 2026-08-06 (8) — Gradient editing redesign: axis stays on-canvas, everything else moves into a floating Figma-style panel

User asked for the gradient tool's UX to match Figma more closely, citing reference screenshots:
on-canvas interaction narrowed to just dragging the start/end axis handles, with type/stops/colors
all controlled from a panel while the Gradient tool is active — and the two Linear/Radial toolbar
buttons merged into one, type chosen inside the panel. Also fixed a latent bug: clicking an edge
while the Gradient brush was active silently flat-recolored it (gradients are faces-only, so that
click should be a no-op).

This is the third iteration of this feature's interaction model — see `.claude/docs/GRADIENTS.md`'s
new "History" section for the full account of the two prior ones (an original popup-based stop-list
editor reverted the same day for being clunky, then a fully-on-canvas Figma-style design that
explicitly deferred a docked panel idea very similar to this one). The key difference from the
first, reverted popup: this one has a real draggable gradient bar with square stop markers, not
slider-only rows — likely what made the first attempt feel clunky in the first place.

**`PaintTool`** shed its `STOP` gesture state entirely (`_try_grab_stop`/`_try_add_stop_on_line`/
`_drag_stop`/`on_secondary`'s right-click-remove/the click-no-drag-opens-a-popup branch — all
deleted) — it now owns only the `HANDLE` state (p0/p1 axis drag), unchanged from before. New
`gradient_target_changed(face_id)` signal, emitted everywhere `set_gradient_handles`/
`clear_gradient_handles` already were (`activate`/`on_hover`/`deactivate`) plus a new call site at
the end of `_paint_gradient` (so the panel appears right on the paint click, not the next stray
hover) — this is the one signal driving the new panel's visibility/content. The "only shapes" fix:
`on_pressed`'s edge branch is now gated `and ctx.paint_mode != PaintMode.GRADIENT`.

**`Picker`**/**`CanvasView`** lost every stop-marker/axis-line hit-test and draw path
(`nearest_gradient_stop`, `gradient_axis_hit`, `gradient_stop_screen_points`,
`GRADIENT_STOP_OFFSET_PX`, `pick_gradient_stop_at_cursor`, `pick_gradient_axis_at_cursor`,
`_draw_gradient_stop_marker`) — nothing on the shape itself needs to be hit-tested anymore.
`_draw_gradient_handles` now draws only the axis line, RADIAL guide arc, and the two handle shapes.

**New `ui/gradient_panel.gd`** (`GradientPanel extends PanelContainer`) — a floating overlay docked
in `_canvas_host`, like `ColorBar`/`ViewOptionsPanel`, **not** a `PopupPanel`: every `PopupPanel` in
this codebase auto-dismisses on the first click outside it, which would close the panel the instant
the user tries to grab an axis handle on canvas. Built in `_init()` per this codebase's boot-timing
rule. Control tree: a header (`OptionButton` Linear/Radial + a "⇄" reverse button), an inner
`_GradientBar` class (custom-drawn horizontal preview strip — checkerboard + a `GradientBaker
.get_preview_texture` render, reviving that previously-dead-in-production API — with draggable
square stop markers, clicking the background adds a stop there), a "Stops" row with a "+" button,
and a rebuilt-per-`set_gradient()` stop list (`ColorPickerButton` swatch, hex `LineEdit` validated
before parsing, opacity `SpinBox`, remove button disabled at the 2-stop floor). Pure view + intent
emitter (8 signals up, `set_gradient(kind, stops)` seeds it back down) — `editor_shell` drives the
existing `GradientEditSession` unchanged (atomic actions `begin()`+`commit()` in one handler,
live-drag actions lazily `begin()` on the first preview signal via a new `_gradient_panel_change_open`
flag) and centralizes the post-commit reseed in `_after_model_change()` rather than per-handler —
which also means Undo/Redo now correctly refreshes the open panel for free.

**`ToolBar`**/`ToolButton`/`ShortcutActions` merged `GRADIENT_LINEAR`/`GRADIENT_RADIAL` into one
`Btn.GRADIENT`/`Glyph.GRADIENT`/`ShortcutActions.TOOL_GRADIENT` (default `Ctrl+G`, was already the
live Linear default despite the toolbar's stale "U" tooltip text). `ctx.gradient_kind` (the "next
brand-new gradient paint" default, persisted via `UI_GRADIENT_KIND`) is now set by the panel's
dropdown instead of by which of two buttons was pressed — same persistence, different trigger.

New `documents/face_gradient.gd:next_stop_offset()` — largest-gap midpoint, used by the panel's "+"
button when there's no click position to seed a new stop from.

Test surgery: deleted every STOP-state test from `paint_tool_test.gd` and the gradient-stop/axis
block from `picker_test.gd`/`canvas_view_test.gd`; fixed (not just supplemented)
`test_edge_paint_stays_flat_regardless_of_paint_mode`, which previously *asserted the bug* (an edge
did flat-recolor under Gradient mode) — inverted to prove the no-op instead. New
`tests/unit/gradient_panel_test.gd` covers the panel end to end. Two real bugs caught by the new
tests, both fixed in the tests themselves rather than the production code: a GDScript closure
captures a local `int`/primitive by value, not reference, so `var count := 0; connect(func(): count
+= 1)` silently never updates the outer `count` — switched to an `Array` (reference type) like
every other signal-capture test in this codebase already does; and `_rebuild_stops_list()`'s old
rows are only `queue_free()`'d (not synchronously removed), so re-seeding the same panel instance
twice in one test and immediately reading `get_child(0)` saw a stale about-to-be-freed row — split
into two separate panel instances instead of reseeding one twice mid-test.

**Verified:** parse clean · full suite green (1213 tests) · EXE rebuilt.

---

## 2026-08-06 (7) — Layers panel expand/select state persists across sessions, per asset

User wanted the Layers panel's chevron expand state and row selection to survive an app restart,
instead of always reopening fully collapsed with nothing selected.

`_expanded`/`_group_expanded`/`_selected_shape_keys`/`_selected_group_ids`/`_selected_layer_ids`
were all in-memory-only fields on `LayersPanel`. Since their keys (layer/shape/group ids) are only
meaningful within one document, persistence had to be keyed per asset store key, not a single
global blob -- added `SettingsKeys.UI_LAYERS_PANEL_STATE` (one `Dictionary`: asset key -> `
{expanded, group_expanded, selected_shape_keys, selected_group_ids, selected_layer_ids}`, using the
existing `Settings.get_dictionary`/`set_dictionary` pair).

`LayersPanel.set_asset_key(key)` loads that bucket (empty/defaults if never saved) and re-emits
`panel_selection_changed` so `CanvasView.set_edit_focus` restores immediately too, not just the
row highlight -- `editor_shell._adopt_document` calls it right after `_current_key = key`, before
`_refresh_for_document()` builds the rows, so `refresh()` already sees the restored state on its
very first call for the newly-adopted document. Every mutating handler (both chevron toggles,
every layer/shape/Group select-and-multi-toggle path, and the reselect-on-right-click branch in
`_on_shape_context`) now also calls a new `_persist_state()` right after mutating, writing straight
through to `Settings` immediately -- no debounce, same as `ColorBar`'s recent-colors history.

Renaming/moving the *currently open* asset (`editor_shell._on_fs_rename`) needed a separate path:
the in-memory state is still correct for the same document, only its store key changed, so calling
`set_asset_key(new_key)` there would've wrongly reloaded an empty bucket. Added
`LayersPanel.rekey_asset(new_key)` instead -- just repoints `_asset_key` and persists the
already-correct live state under the new key.

Known accepted gap: renaming/deleting a *different*, not-currently-open asset doesn't remap or
prune its `UI_LAYERS_PANEL_STATE` entry -- it just becomes an orphaned, harmless bucket under the
old key (never matched again). Not worth extra plumbing to prevent a purely cosmetic settings-file
growth concern.

New tests in `tests/unit/layers_panel_test.gd`: `test_set_asset_key_defaults_to_empty_state_for_
unknown_key`, `test_chevron_expand_persists_across_panel_instances`,
`test_shape_selection_persists_and_reemits_on_load`, `test_rekey_asset_moves_state_without_
reloading` -- each builds one `LayersPanel` instance, mutates + persists, then builds a *second*
fresh instance pointed at the same asset key to prove the state survived independently of the
first instance's own fields. See CLAUDE.md Standing decisions "Layers panel UI state persists per
asset".

---

## 2026-08-06 (6) — Narrow Roughness slider range to 0-0.5, finer step

`_roughness`'s range was 0.0-2.0 step 0.05 (40 steps) -- most of that range produced unusably
extreme jitter in practice. Narrowed to 0.0-0.5 step 0.01 (50 steps), so the same slider length
now covers only the useful range at finer resolution. `Bowing` (still 0.0-2.0 step 0.05) and the
data model's own `roughness` field (`EdgeData`/`OutlineStyle`, unbounded float, default 0.0) are
unaffected -- this is a UI-range-only change, no `FORMAT_VERSION` implication.

---

## 2026-08-06 (5) — ColorEditPopup sliders show their live numeric value

Width/Roughness/Bowing/Line gap (the HSlider rows in the outline/segment editor) had no visible
readout of the current value -- only the SpinBox rows (Passes, dash Length/Gap, Lines) show one,
since a SpinBox's number field is inherently visible/editable. Added `_slider_row` (wraps the
existing `_labeled_row` with a right-aligned value `Label`, live-updated via `value_changed`) and
`_seed_slider` (mirrors `set_value_no_signal` but also refreshes the label, since seeding a slider
never fires `value_changed`). Decimal places follow the slider's own `step` (0.05 -> 2, 0.1/0.5 ->
1, 1.0 -> 0) via `_slider_value_text`, formatted with `"%.*f"` rather than `String.num()` -- the
latter strips trailing zeros even with an explicit decimals count (e.g. `String.num(0.3, 2)` comes
back `"0.3"`, not `"0.30"`), caught by a test expecting the padded form.

---

## 2026-08-06 (4) — Fix: selecting a no-outline shape fabricated a huge opaque stroke

Bug report (with a repro asset, `pawn_flat`'s "Shape 2", boundary edges stored as `stroke:
ffffff00` -- alpha 0, i.e. deliberately no visible outline, `width: 1.0` -- one full grid cell,
a leftover value from before the outline redesign's pixel->grid-cell reinterpretation): selecting
the shape painted its boundary as a solid opaque orange band roughly a cell thick, while hovering
the same shape correctly stayed outline-less.

Root cause: `_draw_one_edge`'s `hovered` branch already guarded against this exact case
(`e.stroke.a > 0.0 and e.width > 0.0` -- "a shape with no real outline must stay looking
outline-less on hover too"), added when hover was fixed for the same reason, but the `selected`
branch never got the matching guard -- it unconditionally recolored+widened the edge using its
raw `width` field regardless of whether that stroke was ever meant to be visible. Added the same
`has_real_outline` guard to `selected`. A selected no-outline shape still shows *something* --
the face's own fixed-width (2px) selection-outline overlay, drawn regardless of the boundary
edges' own stroke, same as it always was.

---

## 2026-08-06 (3) — Fix: 2026-08-06 (2)'s z-order fix double-drew shared boundary edges

Regression from the same-day z-order fix below: its face loop iterated `TopologyOps
.boundary_edge_ids(_doc, fid)` and set `covered[eid] = true`, but never checked `covered` first.
Two adjacent faces sharing a boundary edge id (`find_between`'s dedup, see CLAUDE.md "Universal
copy & paste") drew that shared edge once per owning face — double alpha-blended, reading as an
exaggerated/darkened outline, worst at a corner where several shared edges meet (a multi-face
frame/border shape's corners looked like solid dark blobs instead of a normal stroke). One-line
fix: `if covered.has(eid): continue` before drawing. See `ui/canvas_view.gd`'s `_draw_faces_and_edges` doc comment.

---

## 2026-08-06 (2) — Fix: outline strokes ignored layer/shape z-order, drew over everything

Bug report: outlines painted over shapes/layers that should have been in front of them.
Root cause: `CanvasView._draw()` called `_draw_faces()` (every face, every layer) then
`_draw_edges()` (every edge, every layer) as two fully separate passes — z-order was only honored
*within* whichever pass was currently running, never *between* them, so literally any edge in the
document, however far back, painted over literally any face, however far front.

Merged both into one `_draw_faces_and_edges()`, looping layers once: per layer, walk faces in
z-order, drawing each one's fill then immediately its own boundary edges before moving to the next
face (so front faces correctly cover back shapes' outlines, cross-shape); standalone lines in that
layer draw last (same relative spot the old flat pass gave every edge, just now scoped to the
layer instead of the whole document, so a line at least stays behind the *next* layer, cross-layer).
Extracted the actual per-edge draw (ribbon/sketchy/curved/straight, hover/selection/off-grid tint)
into `_draw_one_edge(e, eid, layer_opacity)`, called from both the boundary-edge and standalone-line
sites instead of duplicating it. Standalone-line-vs-same-layer-face ordering is still unfixed
(FaceStore/EdgeStore z-order arrays aren't cross-kind comparable — see CLAUDE.md "Cross-kind drag is
rejected outright"); everything else (layer vs. layer, shape vs. shape within a layer) now paints in
the order the Layers panel implies. See CLAUDE.md "Outline/face paint order follows z-order".

---

## 2026-08-06 — Outline swatch now opens the editor; visibility gets its own angular-eye button

Split the shape row's outline swatch (added 2026-08-05 (6)) into two controls. The swatch alone
was doing double duty — click toggled visibility, hover swapped it to an eye glyph as a cue — which
left no way to actually open the outline editor from the row itself. Left-clicking the swatch now
emits `_ShapeRow.outline_edit_requested` → `LayersPanel.shape_whole_edit_requested` (reusing the
exact signal middle-click-on-a-line and the "Edit Outline" context-menu item already fire;
`editor_shell._on_shape_whole_edit_requested` needed no changes). Visibility moved to a new
dedicated button, `_outline_eye_x()` (`EYE_W` wide, sits between the swatch and the shape-
visibility eye), drawn via a new `_draw_eye_angular` — a straight-edged eye glyph, deliberately
distinct from `_draw_eye`'s rounded one so the two read as different actions. The swatch's old
hover-to-eye-swap (`_outline_hovered`, the "widened to 3x EYE_W" state) is gone — the swatch just
shows the color/width sample, dimmed when hidden. `_right_reserved_w()` grew to reserve both
controls. No `FORMAT_VERSION` bump, pure UI reshuffle. See CLAUDE.md "Per-shape outline toggle".

Also widened `ColorEditPopup` (the outline/segment editor) to fit its content without a
scrollbar: `_popup_sized` now reads `_box.get_combined_minimum_size().y` (the content root, now a
held field) instead of a flat `Vector2i(320, 720)` — comes out different per mode since Godot
containers skip hidden children for minimum-size purposes, still clamped to screen height as a
fallback. Gave the popup a simple 1px border (`ThemeProvider.COLOR_ISLAND_BORDER` — the same
border color `make_floating_panel_style()` uses for the floating tool islands, picked after
`COLOR_PANEL_TOP_HIGHLIGHT`'s 8% white proved too subtle to read as a border at 1px) via a
per-instance `add_theme_stylebox_override` — the shared `PopupPanel` theme stylebox stays borderless for every
other popup.

---

## 2026-08-05 (6) — Per-shape outline toggle in the Layers panel

New button on each shape row, between the name and the eye: a small swatch at the shape's own
resolved outline color/width, click to hide just the outline (stroke) while the fill/shape stays
visible — click again to unhide. Blank/inert if the shape has no real outline to begin with.

`EdgeData.outline_hidden` (new, EDGE-only field — `FaceData`/`EdgeData.hidden` untouched, so fill
and outline visibility are now independent), `EdgeStore.set_outline_hidden`,
`TopologyOps.set_shape_outline_hidden`/`shape_outline_info` (cascade + row-info resolve, mirroring
`set_shape_hidden`'s existing shape-unit cascade), `CanvasView._draw_edges` skips a stroke when
`outline_hidden` (Picker untouched — stays fully grabbable, unlike the whole-shape hide). Button
lives in `_ShapeRow`'s existing dead space via `_right_reserved_w()` (same reservation idiom
`_Row`'s eye+lock pair already uses). `AssetDocument.FORMAT_VERSION` bumped to 33. See CLAUDE.md
"Per-shape outline toggle".

---

## 2026-08-05 (5) — Edge strokes always visible: fixes "applying an outline style looks like a no-op"

Bug report: clicking an outline style with a face/shape selected didn't seem to apply, and
selecting a no-outline shape didn't highlight "None" in the dock either. Root cause wasn't the
apply/sync logic (both traced and unit-tested correct) — `CanvasView._draw_edges()` only rendered
at all in Edge or Curve mode (`_show_edges`, added 2026-08-04 (8)), so a style landing on a face's
boundary edges from Face/Shape mode — exactly where the Outline dock's "click to apply to
selection" flow is normally driven from — was invisible on canvas even though `DebugLog` confirmed
it applied (`[outline] applied style #1 to selection (1 faces, 18 edges)`).

Conceptual fix, not a tweak: an edge's stroke/width/dash/curve fields ARE the asset's outline —
what `SvgExporter` actually writes — not a pure editing affordance like a vertex handle (which has
no exported analog). `_show_edges`/`set_show_edges()` removed outright; `edges_visible()` now
just returns `_pref_edges` (the manual View Options toggle) — edges/outlines render in every tool
mode unconditionally. `vertices_visible()`'s tool-driven gate (Vertex mode only) is untouched —
vertex handles have no rendered counterpart in the exported art, so hiding them elsewhere is still
correct. See CLAUDE.md's `CanvasView` bullet.

---

## 2026-08-05 (4) — Border styles renamed to Outline styles, code-wide

Follow-up to the Outline dock rename above: the whole feature (not just the dock title) is now
named "Outline" consistently, code and data alike. `BorderStyle`/`BorderStyleLibrary`/
`BorderStyleLibraryIO` → `OutlineStyle`/`OutlineStyleLibrary`/`OutlineStyleLibraryIO`
(`documents/`); `BorderApplySession` → `OutlineApplySession` (`features/`); `BordersPanel` →
`OutlinePanel` (`ui/`, file `ui/outline_panel.gd`); `BorderStylesController` →
`OutlineStylesController` (`main/`). `ColorEditPopup.edit_border()` → `edit_outline()`, its
`border_committed`/`border_cancelled`/`border_delete_requested` signals → `outline_*`.
`ToolContext.border_style` → `outline_style`. `SettingsKeys.SECTION_BORDER`/`EDITOR_BORDER_STYLE`/
`BORDER_LIBRARY_PATH`/`DEFAULT_BORDER_LIBRARY_PATH` → `SECTION_OUTLINE`/`EDITOR_OUTLINE_STYLE`/
`OUTLINE_LIBRARY_PATH`/`DEFAULT_OUTLINE_LIBRARY_PATH` (section value `"border"` → `"outline"`,
default filename `border_styles.json` → `outline_styles.json` — the real file at
`stronghold/assets/textures/` was renamed to match, content untouched). Debug-log tag `[border]` →
`[outline]`. All matching test files renamed (`border_*_test.gd` → `outline_*_test.gd`) and their
bodies/test-names updated to match (`test_*_border_extras` → `test_*_outline_extras`, etc). The
per-feature doc moved from `.claude/docs/BORDER_STYLES.md` to `.claude/docs/OUTLINE_STYLES.md`
with its own prose updated ("Textured Borders" sub-feature → "Textured Outlines"); cross-references
in `CLAUDE.md`, `TEXTURES.md`, `ATLAS_EXPORT.md`, `MIRROR_MODE.md`, `HAND_PAINTED_TEXTURES.md`
updated to match.

Deliberately left alone: genuinely unrelated uses of the English word "border" elsewhere in the
codebase — Godot `StyleBoxFlat.border_color`/`border_width` panel-outline styling
(`theme_provider.gd`, `color_bar.gd`), the canvas selection-box outline color
(`COLOR_SELECT_BOX_BORDER`), atlas edge-extend padding (`atlas_writer.gd`), the OS "borderless
window" mode (`settings_dialog.gd`), and a couple of generic "two faces share a border edge"
geometry comments (`topology_ops.gd`, `CLAUDE.md`) where "border" just means "boundary," not this
feature. `DEVLOG.md`'s own older entries were left untouched (historical record, not live code).

---

## 2026-08-05 (3) — Outline dock: renamed from "Borders", swapped column with Reference image, selection sync

Three small UX fixes to the Borders dock (`BordersPanel`, code identifiers unchanged): its
`DockSection` title is now "Outline" instead of "Borders" (`main/editor_shell.gd` — kept an
explicit `settings_slug := "borders"` so the persisted expand/collapse state doesn't reset on the
title rename); it swapped physical column with Reference image — Outline now lives at the bottom
of the Layers column (`right_vb`), Reference image moved to the bottom of the Textures column
(`textures_vb`), reversing their prior positions.

Also: the dock now tracks the canvas selection instead of only reflecting whichever style was last
clicked/applied. `BorderStylesController.sync_active_from_selection(face_ids, edge_ids)` (new) —
called from `editor_shell._on_selection_changed` — resolves each selected edge's own `style` and
each selected face's boundary style (first boundary edge's `style`, via
`TopologyOps.boundary_edge_ids`), and highlights that row via `BordersPanel.set_active` if every
selected member agrees; mixed styles or an unlinked member falls back to the "None" row, and an
empty selection falls back to the real active-for-new-shapes style again. Deliberately just a dock
highlight sync — unlike a row click (`_on_style_selected`), it never touches `ToolContext
.border_style`/Settings/the document, so merely selecting existing geometry can't reassign what
new shapes get stamped with. New tests in `border_styles_controller_test.gd`.

---

## 2026-08-05 (2) — Alignment guides: per-axis color split, same-shape vs. a different shape

Follow-up to the smart alignment guides below: the vertical (x-match) and horizontal (y-match)
guide lines now render independently — each in `ThemeProvider.COLOR_ALIGN_GUIDE` when its match
came from the dragged shape's own other vertices (e.g. a rectangle's opposite corner), or the
darker `COLOR_ALIGN_GUIDE_OUTSIDE` when it came from a different shape entirely. Since x and y are
already matched against independent best candidates, the two lines can land on genuinely different
"kinds" of match on the same drag (one self, one other) and now look it.

`EditTool._gather_align_candidates` snapshots a new `_align_own_shape: Dictionary[int, bool]`
alongside `_align_candidates` — every vertex `TopologyOps.connected_component` floods to from any
vertex in `_move_vertices` (the same flood Shape mode's own selection uses), i.e. "shares an
edge/face chain with what's being dragged." `_apply_alignment` now also tracks which candidate id
won each axis's best-match and tags it `outside := not _align_own_shape.has(cid)`, then splits the
highlight set the same way (`highlighted`/`highlighted_outside`). `CanvasView.set_alignment_guides`
grew two bool params (`x_outside`, `y_outside`) and a second highlight array; `_draw_alignment_guides`
picks the color per axis/highlight independently. New test seams:
`alignment_guide_x_outside()`/`_y_outside()`, `alignment_highlight_outside_vertices()`.

One existing test from the same day (`test_align_highlights_every_candidate_on_matched_line`) had
its candidates disconnected from the dragged vertex, so its assertion moved from
`alignment_highlight_vertices()` to the outside variant — not a behavior change, just a test that
predated the same-shape/outside split existing at all. New
`test_align_axis_colors_differ_by_match_shape` covers the split directly (one axis same-shape, the
other outside, on the same drag).

---

## 2026-08-05 — Figma-style smart alignment guides while dragging (Vertex/Edge/Face/Shape modes)

`EditTool`'s single shared drag path (`_begin_move_from_selection`/`_drag_delta`/`MOVE` state —
Vertex, Edge, Face, and Shape modes all go through it) now magnet-snaps onto existing geometry:
while dragging, if the moved vertex set's live x or y comes within `CanvasView.ALIGN_TOL` (8px,
`world_align_tol()`) of some other vertex's x/y, the drag snaps exactly onto it, a dashed guide
line is drawn through the matched coordinate (`CanvasView._draw_alignment_guides`,
`ThemeProvider.COLOR_ALIGN_GUIDE`), and every candidate vertex lying on that line is highlighted —
not just the nearest one. A multi-vertex drag (an edge's two endpoints, a face/shape's whole loop)
snaps as one rigid translation: `EditTool._apply_alignment` finds the single best x-match and
single best y-match across every (dragged vertex × candidate) pair, not per-vertex independently.

**Candidate scope reuses the Layers-panel edit-focus concept** (`CanvasView.is_in_edit_scope`) with
one deliberate carve-out: `is_in_edit_scope`'s normal "empty focus = everywhere in scope" would
make alignment snap against the whole document with nothing selected in the Layers panel, so a new
`CanvasView.has_edit_focus()` lets `EditTool._gather_align_candidates` fall back to just
`ctx.active_layer` instead (`_vertex_on_layer`, inferred transitively via any owning edge/face,
since `VertexStore` itself carries no layer field) — narrower than every other `is_in_edit_scope`
caller, scoped only to this feature.

**Mirror mode wins outright**: `_apply_alignment` is skipped entirely whenever `ctx.mirror_region`
is valid — `_drag_delta` already clamps the delta to `TopologyOps.clamp_delta_to_master`
(integer-only), and an independent fractional magnet on top would fight or silently violate that
clamp every frame. Curve mode's bend-handle drag (`HANDLE` state) was never touched — it moves a
curve offset, not a vertex, and `_apply_alignment` is only called from the `MOVE` branch.

Off-grid/fractional snap targets are allowed even with the decimal grid off (a deliberate, visible,
user-directed magnet action, unlike incidental off-grid drift) — this is exactly where the feature
is most useful. No new View Options toggle — always-on while dragging, matching Figma's own lack of
one.

One pre-existing test (`test_decimal_grid_drag_snaps_to_tenth`) had to move off a shape corner onto
a standalone vertex: a rectangle's own untouched side always shares a column/row with the dragged
side's unchanged axis, which is now a legitimate (and exact, diff-zero) alignment candidate that
silently absorbed the test's small deliberate drag — not a bug, just the new feature doing exactly
what it's supposed to once there's any other geometry around to align against.

---

## 2026-08-04 (9) — Fix Face-mode bucket-fill scanning every edge in the document, unscoped

**Bug**: in Face mode, clicking a spot that looked empty (e.g. background around a nested
unfilled outline like a nostril inside a nose outline) could silently bucket-fill a completely
different loop and add it as a new face — landing on `ctx.active_layer` regardless of which
layer actually owned the enclosing edges. Root cause: `TopologyOps.enclosing_loop` (the geometric
core of `EditTool._try_fill`) built its planar half-edge graph from `doc.edges.ids()` — *every*
edge in the whole document, with no layer-visibility/lock, per-shape-hidden, or Group-lock
filtering at all. Every other hit-test (`Picker.nearest_edge`/`topmost_face`) already skips
hidden/locked layers, per-shape `hidden`, and locked-Group members; `enclosing_loop` was the one
geometry query that didn't, so a click could find a loop belonging to a hidden/locked layer or an
unrelated shape elsewhere on the infinite canvas whose bbox happened to contain that point.

**Fix**: `enclosing_loop` now applies the exact same three candidate filters as
`Picker.nearest_edge` per edge before adding its darts — `doc.layers.is_visible`/`is_locked`,
`edge.hidden`, and `edge.group_id != -1 and doc.groups.is_locked(...)`. `fill_enclosed_loop`/
`_try_fill`'s fill-preview ghost (`CanvasView.set_fill_preview`) inherits the same scoping for
free since they all route through `enclosing_loop`. Two new regression tests
(`test_enclosing_loop_ignores_hidden_layer`/`_locked_layer`) in `topology_ops_test.gd`.

Note: a click landing between two *same-layer, both-visible* nested outlines (e.g. an unfilled
outline "inside" another unfilled outline on the same layer, like the nose/nostril case above if
both are on the same visible layer) still bucket-fills the outer loop whole — the face model has
no hole support (see CLAUDE.md Domain model), so this part is a known, accepted limitation, not
covered by this fix.

---

## 2026-08-04 (8) — Edges only render in Edge/Curve mode now; decimal grid no longer persists across restarts

**Edge visibility is now tool-mode-gated, mirroring how vertex handles already worked.** Edges used
to be gated purely by the View Options "Edges" pref (`_pref_edges`, independent of the active tool) —
so a shared project opened in, say, Vertex mode still showed every edge stroke, cluttering the view.
New `CanvasView._show_edges`/`set_show_edges`/`edges_visible()` (`_show_edges AND _pref_edges`) is the
exact same AND-gate idiom `_show_vertices`/`vertices_visible()` already used for vertex handles —
`_pref_edges` still defaults true (unchanged), so the net effect is edges now show only while Edge or
Curve mode is active (`editor_shell._refresh_tool_ui`'s new `show_edges` line, right next to its
existing `show_vertices` one), same as vertex handles only show in Vertex mode. Face/Shape/Add/Paint/
Reference/etc. all hide edges now. Picking itself (`Picker`) is unaffected — it reads document
geometry, not drawn pixels, so an edge stays fully interactive while invisible in a mode that needs to
click it (e.g. Vertex mode's press-on-edge insert).

**Decimal grid is now deliberately session-only, never persisted — always boots off.** Root cause of
the reported "canvas shows the dotted grid, but the ToolBar button looks unpressed" boot bug:
`ToolBar`'s Decimal button is built in `_ready()`, not `_init()` (like every other toolbar button —
see the CLAUDE.md gotcha), so `editor_shell._build_ui()`'s old boot-sync call
(`_toolbar.set_decimal_grid_state(...)`) always ran before that `_ready()` had fired and silently
no-op'd (correctly null-guarded, so no crash — just a permanently missed sync). Rather than patch the
timing, the simpler fix removed the whole persistence path: `SettingsKeys.UI_VIEW_SHOW_DECIMAL_GRID`/
`DEFAULT_VIEW_SHOW_DECIMAL_GRID` are gone, `_on_decimal_grid_toggled` no longer writes to `Settings`,
and boot no longer reads/applies a saved value at all — `CanvasView._pref_decimal_grid` and
`ToolContext.decimal_grid` already default `false`, and a freshly-constructed `ToolBar` button already
starts unpressed, so there's nothing left to desync. Same "transient session-only state, never saved"
idiom `ToolContext.mirror_region` already uses. Toggling still works exactly the same within a running
session (button / Alt+Wheel / the `VIEW_TOGGLE_DECIMAL_GRID` shortcut) — it just no longer survives a
restart, by design.

---

## 2026-08-04 (7) — Vertex mode on an off-grid edge silently acted like Edge mode when the decimal grid was on

Third bug from the same testing pass as (6) below. Repro: with the decimal grid ON, pressing near an
edge in Vertex mode (to insert a new vertex) instead selected and dragged the WHOLE edge body — the
exact behavior Edge mode has, not Vertex mode's insert-on-press. Root cause: entry (5)'s drag unlock
(`_begin_move_from_selection`, gated on `ctx.decimal_grid`) and the *insert*-on-edge check
(`on_pressed`'s Vertex-mode branch, `on_secondary`'s Edge-mode branch) were never brought in sync —
insert stayed unconditionally refused for an off-grid edge regardless of the decimal grid, per (5)'s
own "deliberately narrow" scoping note. So a press on an off-grid edge in Vertex mode always failed
the insert check and fell through to the shared `_select_target` + `_begin_move_from_selection` path
— which decimal mode HAD already unlocked, so the fallback (select + drag the whole edge) actually
succeeded, masquerading as Edge mode. New `EditTool._can_insert_on(id)` (`not
TopologyOps.edge_is_off_grid(...) or ctx.decimal_grid`) replaces the old inline checks in both
`on_pressed` and `on_secondary`'s Edge-mode branch, and also gates `on_hover`'s insert-preview ghost
(previously shown unconditionally for any edge hit in Vertex mode) — so the ghost never promises an
insert that would actually be refused, which is what made the original bug so confusing (hover showed
the "+" ghost right before the press did something else entirely). Dissolve and curve-bend/
straighten/cycle-kind on off-grid geometry are untouched, still refused regardless of the toggle —
only insert-on-edge was out of sync with the drag unlock.

Found by inspecting the live `library.svgartdb`: `pawn_south_decimal` and `rock_large` both carry
real off-grid vertices from earlier decimal-drag/Free-mode-duplicate testing, confirming the
mechanism before writing the fix.

---

## 2026-08-04 (6) — Two bugs found testing the decimal-grid drag feature: picking priority, decimal insert preview

**Bug A: dragging a focused shape's vertex silently failed (fell to box-select) whenever it sat
near/inside another shape's geometry.** Root cause: `Picker.nearest_vertex`/`nearest_edge`/
`topmost_face` have no concept of Layers-panel edit-focus — they just return whichever candidate is
geometrically closest/topmost, full stop. `EditTool._pick()` only ever REJECTED an out-of-scope
result after the fact (`is_in_edit_scope` check) — it never preferred an in-scope one that was
merely a little farther away. So whenever an unfocused shape's vertex/edge happened to be closer to
the click than the focused shape's own vertex, the pick came back out-of-scope, got rejected outright
to `Picker.NONE`, and the press fell through to box-select — even though the intended, focused
vertex was right there, just not literally the closest thing on the whole canvas. Reversed by giving
edit-focus real *priority*, not just a filter: `Picker.nearest_vertex`/`nearest_edge`/`topmost_face`/
`pick`/`pick_for_mode` all gained an optional `allow: Callable(kind, id) -> bool` candidate filter
(unbound = old unfiltered behavior, zero change for every existing caller). `CanvasView
.pick_at_cursor_mode_scoped(mode)` is the new entry point — short-circuits to `NONE` when there's no
active focus/selection at all (nothing to prioritize), otherwise runs a picker pass restricted to
`is_in_edit_scope` candidates only. `EditTool._pick()` now tries this scoped pass FIRST and only
falls back to the old unrestricted-pick-then-reject path if nothing in-scope was within tolerance —
so a focused shape's own geometry now always wins ties/near-ties against anything outside the focus,
while behavior is byte-for-byte unchanged when nothing is focused.

**Bug B: decimal-grid mode's Vertex-mode insert-on-edge (hover ghost + the actual press) still only
ever placed the new vertex on a whole integer cell**, even with the sub-grid on — inconsistent with
the drag unlock from entry (5) below. `TopologyOps.insert_vertex_on_edge`'s `cell: Vector2i` param
widened to `pos: Vector2` (every existing integer caller still compiles fine — GDScript converts
`Vector2i` args to a `Vector2`-typed param automatically). New `EditTool._insert_point(cell)` mirrors
`_drag_delta`'s "read `cursor_world()` instead of the pre-rounded cell, snap to nearest 0.1" idiom
when `ctx.decimal_grid` is on; both the Vertex-mode hover ghost (`on_hover` → `CanvasView
.set_insert_preview`) and the actual insert (`on_pressed`'s press-on-edge branch, and Edge-mode's
right-click insert in `on_secondary`, for consistency with the same toggle) now route through it, so
the ghost and the real insert always agree. `CanvasView._insert_cell: Vector2i` →
`_insert_pos: Vector2` (`set_insert_preview`/`insert_preview_pos` follow); `_draw_insert_preview` now
positions via `_world_screen` instead of `_cell_screen`.

Both found by the user testing the entry (5) feature below on a real Group-layer asset; a temporary
`DebugLog` trace in `EditTool.on_pressed`/`on_dragged`/`_begin_move_from_selection` (removed once the
repro was isolated) confirmed Bug A's exact mechanism before the fix.

---

## 2026-08-04 (5) — Decimal (0.1) sub-grid toggle + off-grid read-only coloring

New ToolBar "Decimal" button (`ToolButton.Glyph.DECIMAL_GRID`, next to the Grid Scale Up/Down row)
toggles a 0.1-cell dotted sub-grid overlay (`CanvasView._draw_decimal_grid`, drawn via
`draw_dashed_line`, mirroring `_draw_grid`'s bounded-`tile_period`/freeform-`_visible_world_rect`
branches). Alt+MouseWheel Up/Down over the canvas does the same thing directionally (up = show, down
= hide) — a new `CanvasView.decimal_grid_requested(show)` signal, added to the existing wheel
handler's plain-wheel branch (only when no shape/dup-scale preview is active, so it doesn't shadow
Duplicate & Scale's own Alt+scroll fine-step reading `Input.is_key_pressed(KEY_ALT)`). Pure global UI
pref (`SettingsKeys.UI_VIEW_SHOW_DECIMAL_GRID`), same `_pref_*`-on-`CanvasView` idiom as
grid/edges/vertices/curve-handles, persisted/wired in `editor_shell` exactly like those.

Separately: any vertex/edge that's off the integer grid (today only Duplicate & Scale's Free mode
via `TopologyOps.is_off_grid`) now renders in a new muted `COLOR_VERTEX_READONLY`/`COLOR_EDGE_READONLY`
color whenever the decimal grid is OFF — previously such geometry looked identical to normal
in-grid geometry despite already being fully locked against drag/insert/dissolve/curve-bend
(`EditTool`'s existing off-grid lock, untouched by this change — this is coloring only). Turning the
decimal grid on shows off-grid geometry in its normal color again, since the sub-cell grid it sits on
is now visible.

`ShortcutActions.VIEW_TOGGLE_DECIMAL_GRID` added with no default key (Alt+Wheel is the real gesture),
following the "mouse-only" convention several other toolbar buttons already use.

**Follow-up same day**: the first cut was view-only — off-grid vertices still couldn't actually be
dragged even with the toggle on, which defeated the point (a decimal grid you can look at but not
place anything on). Added `ToolContext.decimal_grid` (mirrored from the pref by
`editor_shell._on_decimal_grid_toggled`) and taught `EditTool` to read it: `_begin_move_from_selection`
no longer refuses a drag touching an off-grid vertex while it's on, and a new `_drag_delta` reads the
live fractional cursor (`CanvasView.cursor_world()`, captured at press as `_press_world`) and snaps
to the nearest 0.1 instead of the nearest whole cell, with a fractional `_constrain_fractional` for
Shift's cardinal/45° lock. Mirror-region clamping is skipped outright in this mode (Mirror's axis
math is integer-only). Deliberately narrow: insert/dissolve/curve-bend on off-grid geometry are still
refused regardless of the toggle — only plain dragging unlocks.

---

## 2026-08-04 (4) — Atlas Export is manual-only now (removed the autonomous debounced auto-export)

Reversed the "runs autonomously, no manual dialog" design from 2026-07-18: an edit no longer
schedules its own atlas re-bake. `_mark_dirty()` (`main/editor_shell.gd`) used to call
`_export_saver.mark_dirty()`, (re)starting that `Autosaver`'s internal debounce timer so the export
fired on its own ~30s after the last edit. It now sets `_export_saver.dirty = true` directly instead
— the timer never starts, so `_run_export()` (renamed from `_run_auto_export`) only ever runs when
something explicitly calls `_export_saver.flush()`: the status bar's "changes not exported yet" pill
click (`_on_export_requested`) or Ctrl+E (`_export_now`, `FILE_EXPORT`) — both pre-existing forced-
flush paths, unchanged. `NOTIFICATION_WM_CLOSE_REQUEST` also used to `await _export_saver.flush()`
before quitting (so a queued export write wasn't lost on close) — removed too, since that was itself
an automatic trigger; quitting with a pending export now just leaves the atlas stale until the next
explicit export. The document/texture/border `Autosaver`s are untouched — only the game-facing atlas
export stopped being automatic.

Updated `.claude/docs/ATLAS_EXPORT.md` and `CLAUDE.md`'s "Atlas Export" standing decision to match.

---

## 2026-08-04 (3) — Dropping onto a Group's own member rows (not just its header) now joins the Group too

Follow-up to (2) below: once the drag itself actually worked, dropping a shape directly onto a
`_GroupRow` header joined the Group fine, but dropping "inside" it — onto or between its already-
expanded member rows — silently did nothing, since `_ShapeRow._can_drop_data`/`_drop_data` only ever
implemented sibling reorder (same layer AND same kind).

Gave `_ShapeRow` an optional `_member_group_id` (set via `set_member_of_group`, only on member rows,
by `_make_shape_row`'s new trailing param at the member-row construction site) and a
`group_member_drop_requested(kind, seed_id)` signal; when set, `_can_drop_data`/`_drop_data` switch
from reorder semantics to the same group-join semantics `_GroupRow` already has (same layer, ANY
kind — a Group mixes FACE/EDGE freely — no before/after marker, `add_to_group` has no position
concept). Wired the same way `_GroupRow.member_drop_requested` already was, straight to
`shape_group_join_requested.emit(kind, seed_id, member_of_group_id)`.

The regression test caught a real bug in this on the first run: the self-drop guard compared raw
`seed_id` only, but FACE ids and EDGE ids are independent counters — a dragged FACE could
numerically collide with an unrelated member EDGE's id and get wrongly rejected as "dropped onto
itself." Fixed by requiring `kind` to match too before treating it as a self-drop, but only in the
group-join branch (the reorder branch already requires matching kind for an unrelated reason, so it
was never affected).

See `.claude/docs/LINE_GROUPS.md` for the full write-up, including the three-round saga in (2) below
that had to be fixed first before this was even reachable.

---

## 2026-08-04 (2) — Layers panel drag-and-drop still not starting on a real hold-then-drag (one-frame defer wasn't enough) — and the first attempted fix hung/crashed the app

Follow-up to the same day's earlier fix (17be059): deferring the row-list rebuild by one idle-frame
tick stopped a *fast* press-then-drag (same input batch) from freeing the just-pressed row, but a
real human gesture holds the mouse button down for many frames before crossing the drag threshold —
long enough for that one deferred tick to still fire mid-hold, rebuild every row, and free the one
`Viewport.gui.mouse_focus` is tracking. Symptom: pressing and holding a Layers panel row (e.g. to
drag a shape into a Group) did nothing at all on subsequent motion.

**First attempt (reverted — hung/crashed the built EXE on any real hold):** re-defer via a
self-requeuing `call_deferred` every "idle frame" while
`Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)` stayed true. Looked plausible, parse-clean, full
test suite green — but Godot's `MessageQueue.flush()` drains messages a deferred call itself
enqueues *within that same flush pass*, not the next real process frame. So while the button stayed
down, the requeue span synchronously as fast as the CPU could go instead of waiting a frame — hanging
then crashing the app on any real hold, immediately. Headless tests never caught this: they never
actually hold a mouse button down across frames, so the requeue loop always terminated in ~0
iterations there.

**Second attempt**: `_refresh_once_mouse_released`/`_refresh_layers_once_mouse_released` are now
coroutines that `await get_tree().process_frame` in a loop while the button is down — a real
frame-boundary yield, immune to the same-flush requeue trap — then do exactly one rebuild once
released. Called without `await` (GDScript runs an un-awaited coroutine call in the background), so
every existing call site (`LayersPanel._deferred_refresh`/`editor_shell._deferred_refresh_layers`)
stayed unchanged. Parse-clean, full suite green, no more crash — but the drag *still* never started:
temporary `DebugLog` tracing (a row's own press/release/first-motion, plus `_get_drag_data`/
`_can_drop_data`/`_drop_data`) showed a press logged and then total silence — no release, no motion,
no drag attempt ever reaching the row again. The row was dying before any of that could happen.

**Actual root cause, found via that trace**: a *second, independent* refresh path nobody had
touched. `editor_shell._on_layer_shape_select`/`_on_group_select_requested`/`_on_layer_select` (the
three Layers-panel row "select" handlers, all reached synchronously mid-press) call
`_selection.clear()` on the canvas `SelectionModel`, which emits `changed` synchronously, which
`_on_selection_changed` routes to `_queue_layers_refresh()` — a *plain one-shot `call_deferred`*
wired up long before either fix above, that never checked mouse-button state at all. It rebuilt the
whole row list on the very next real frame regardless of whether the button was still held, freeing
the just-pressed row mid-hold — the exact same "row freed mid-gesture" bug, through a door neither
`LayersPanel._deferred_refresh` nor `editor_shell._deferred_refresh_layers` guards.

Fixed by giving `_queue_layers_refresh`'s flush (`_flush_layers_refresh`) the same
`await get_tree().process_frame` wait as the other two paths, so all three converge on one
mouse-safe rebuild rule.
is unchanged.

---

## 2026-08-03 — Flip Shape: new toolbar button, in-place H/V flip of a Shape/Face-mode selection

New third member of the Mirror Shape/Copy Curve trigger+popup family: `Btn`-less momentary
`ToolButton` (`_flip_shape_trigger_btn`, `ToolBar`) opening a `DirectionPickerPopup` — but unlike
those two, Flip Shape never creates or destroys an id. `TopologyOps.flip_shape(doc, target, axis)`
(`FlipDir { HORIZONTAL, VERTICAL }`, only 2 values — a flip has no "which side wins", every vertex
moves) reflects every vertex in `target` in place about the selection's own bbox center (same
exact-integer-safe `axis2 = min+max` doubling trick `mirror_shape` uses, no `/2`), mirrors each
curved edge's `cp1`/`cp2` via the existing `_mirror_offset` helper, and reverses each affected
face's `loop` (a reflection inverts winding — nothing currently reads winding directly, but every
other whole-shape reflection in this codebase treats "stays canonically wound" as an invariant, so
this stays consistent rather than being the one silent exception). `FaceGradient` axes are
deliberately left untouched, same as plain vertex-dragging already leaves them.

Reuses `editor_shell._mirror_shape_mode_active()` verbatim for gating (Shape/Face mode +
non-empty selection — confirmed identical to Mirror Shape's own predicate, unlike Copy Curve's
genuinely-different Edge/Curve-mode one, so no duplicate predicate was added).
`DirectionPickerPopup.setup()` gained an optional `dirs: Array[int] = DIRS` param so its 4-button
default (Mirror Shape/Copy Curve) and Flip Shape's own 2-button set share the same class with zero
changes to the existing callers. Two new glyphs (`Glyph.FLIP`/`FLIP_MENU`) draw double-headed
arrows (both ends arrowed) instead of Mirror Shape's single-headed "which side wins" arrow, to read
as symmetric. New `ShortcutActions.FLIP_SHAPE_HORIZONTAL`/`FLIP_SHAPE_VERTICAL`, category "Tools",
empty defaults (mouse-only, matching Mirror Shape's own 4 directional actions). No
`AssetDocument.FORMAT_VERSION` bump — no new persisted fields.

---

## 2026-08-03 — Add tool: Triangle/Diamond/Hexagon/Octagon move from toolbar buttons to a right-click popup off Add Square

Partial reversal of the 2026-07-26 "5 dedicated Add-shape buttons" redesign, same crowding
rationale that already motivated the same-day Mirror Shape/Copy Curve trigger+popup rework above:
the 3+2 grid of small Add-shape buttons is gone from `ToolBar`, replaced with a single full-size
`Btn.ADD_SQUARE` button (same look/size as every other tool button now, not a cramped 1/3-width
one). Left-click behaves exactly as before (drops a Square, same `ShortcutActions.TOOL_ADD_SQUARE`
default key `Q`). Right-click emits a new `add_shape_menu_requested(global_rect)` signal (same
`gui_input`-intercept idiom `ViewOptionsPanel`'s Tile Grid button already uses for its own
right-click popup), which `editor_shell` wires to a new `ShapePickerPopup`
(`ui/shape_picker_popup.gd`, `PopupPanel`) listing Triangle/Diamond/Hexagon/Octagon as icon
buttons — same "fixed option list built once, single-click, close on outside-click" shape
`DirectionPickerPopup`/`TileGridScalePopup` already established, just built directly in `_ready()`
since (unlike `DirectionPickerPopup`) there's only ever one fixed set of options, no per-instance
`setup(glyph, tooltips)` needed.

Picking a shape there (`shape_chosen(shape_type)`) is wired to a one-line `_on_shape_picked` that
just calls `_on_toolbar(_BTN_TO_SHAPE.find_key(shape_type))` — reusing the exact same
set-shape-then-activate-Id.ADD path a direct button press always went through, zero duplicated
logic. `ToolBar.Btn.ADD_TRIANGLE/ADD_DIAMOND/ADD_HEXAGON/ADD_OCTAGON` stay real enum values (still
keys in `_BTN_TO_SHAPE`/`_BTN_TO_TOOL`, still real `ShortcutActions` ids editor_shell's keyboard
dispatch table resolves directly, still listed/rebindable in Settings' Keyboard Shortcuts section)
— only the dedicated **toolbar buttons** for them are gone, same "logical id outlives its button"
idiom `Btn.ADD_TRIANGLE` etc. never actually needed a default key anyway (see 2026-08-03's earlier
shortcut-defaults pass).

One real gap this surfaced and fixed: with only Square left as a real button, `ToolBar.set_active`
was handed `Btn.ADD_TRIANGLE` (etc.) by `_refresh_tool_ui`'s `_current_btn -> _add_btn_for_shape`
disambiguation whenever a popup-picked shape was active, and silently no-opped (button no longer in
`_buttons`) — Square would show unpressed even though the Add tool was genuinely active. Fixed
inside `ToolBar.set_active` itself: the 4 popup-only ids remap to `Btn.ADD_SQUARE` before the
`_buttons.has()` lookup, so Square now lights up for any active Add shape, not just Square itself
(Square's own glyph does not morph to show which shape is armed — deliberately out of scope, the
on-canvas add-shape ghost preview already shows that live while hovering).

---

## 2026-08-03 — Rework: Mirror Shape/Copy Curve from 4 inline buttons each to 1 trigger + popup

Same-day follow-up to the entry directly below. The two 1-row-of-4 button families (Mirror Shape,
Copy Curve) were replaced with **one trigger button each**, opening a floating
`DirectionPickerPopup` (new file, `ui/direction_picker_popup.gd`, `PopupPanel` — same
"fixed option list built once, single-click, close on outside-click" idiom as
`TileGridScalePopup`) that shows the 4 directions as icon buttons. Reduces the toolbar column's
permanent footprint from 8 always-visible directional buttons to 2.

`ToolBar` no longer builds any per-direction button — `_add_mirror_shape_btn`/`_add_mirror_curve_btn`
and the `MIRROR_SHAPE_ACTION`/`MIRROR_CURVE_ACTION` keycap-lookup consts are gone outright. In their
place: `_mirror_shape_trigger_btn`/`_mirror_curve_trigger_btn`, each labeled ("Mirror Shape"/"Copy
Curve", same tall-button idiom `Make Shape` already uses for a two-word label) and drawing a new
4-way compass-of-arrows icon (`Glyph.MIRROR_SHAPE_MENU`: straight arrows; `Glyph.MIRROR_CURVE_MENU`:
the same 4 arrows bowed into a pinwheel — the same straight-vs-bowed distinction the per-direction
`MIRROR_SHAPE`/`MIRROR_CURVE` glyphs already use, so the two read as clearly different at a glance
rather than a subtle length tweak, fixed same-day after the first cut's two icons looked too close),
emitting `mirror_shape_menu_requested`/
`mirror_curve_menu_requested(global_rect: Rect2)` on press (replacing the old direct
`mirror_shape_requested`/`mirror_edge_curves_requested(dir)` signals `ToolBar` used to emit itself).
`set_mirror_shape_enabled`/`set_mirror_curve_enabled` now grey out just the one trigger button
instead of iterating a 4-entry dict.

`editor_shell` owns the two `DirectionPickerPopup` instances (`_mirror_shape_popup`/
`_mirror_curve_popup`, built once in `_ready()` via `.setup(glyph, tooltips)` — the per-direction
tooltip strings moved from `ToolBar` to here, since `ToolBar` no longer builds the buttons that
needed them), same "shell owns the popup, the emitting Control only hands over a global_rect"
idiom `TileGridScalePopup`/`ViewOptionsPanel.tile_grid_scale_requested`/`_open_tile_grid_popup`
already established — `_open_mirror_shape_popup`/`_open_mirror_curve_popup(global_rect)` just call
`.open_near(global_rect)`. The popup's `dir_chosen(dir)` signal is wired straight to the
**pre-existing, unchanged** `_on_mirror_shape_requested`/`_on_mirror_edge_curves_requested`
handlers — the same ones the 4 individual `ShortcutActions.MIRROR_SHAPE_*`/`MIRROR_CURVE_*`
keyboard shortcuts already called directly, so keyboard-driven use (and the mode/selection gating
logic) is completely untouched by this pass.

## 2026-08-03 — Add: Copy Curve toolbar buttons (mirror an edge's bend onto its already-mirrored twin)

New 4-button family next to the existing Mirror Shape buttons: `ToolBar._add_mirror_curve_btn` /
`Glyph.MIRROR_CURVE` (dashed axis + a bowed arrow, distinct from Mirror Shape's straight one),
`mirror_edge_curves_requested(dir)`, `ShortcutActions.MIRROR_CURVE_*` (mouse-only defaults, same as
Mirror Shape). Unlike Mirror Shape, this never creates/moves/deletes a vertex or edge — it only
copies curve shape (kind + mirrored `cp1`/`cp2`) from a selected keep-side edge onto its
already-existing mirror-image edge on the other side of the selection's own bbox axis
(`TopologyOps.mirror_edge_curves`, doc.vertices.find_at + doc.edges.find_between, no vertex
creation). An edge with no existing mirrored counterpart is silently skipped. Gated in
`editor_shell` on Edge or Curve mode + 2+ edges selected (`_refresh_mirror_curve_enabled`,
`_mirror_curve_mode_active`) — same "greyed out otherwise, re-check on click" idiom as
`_on_mirror_shape_requested`. A mirrored counterpart doesn't need to be selected itself, only the
source (keep-side) edge does — so 2 selected edges is enough (originally shipped requiring 4 —
"2+ pairs" — which was a bug fixed same-day after selecting 2 curved edges didn't enable the
buttons). Curve mode included alongside Edge (2026-08-03, same-day follow-up) since it already
populates the same `SelectionModel.Kind.EDGE` selection on click/box-select
(`EditTool._select_target`/`_box_edges`), just with bend-handle interaction layered on top.

Also flattened both the Mirror Shape and Copy Curve button rows from 2 rows of 2 down to 1 row of 4
each (quarter-width buttons, `ToolButton.BTN_SIZE.x / 4.0 - 3.0`) — was 2 rows before this pass for
no reason other than the pair growing one button at a time originally.

See CLAUDE.md's `features/`/`ui/` architecture bullets and `topology_ops.gd`'s `mirror_edge_curves`
docstring for the cp1/cp2 endpoint-swap rule when the matched edge's own a/b runs opposite to the
source's mirrored a/b.

## 2026-08-03 — Fix: Layers-panel row Delete/Duplicate could sweep in an unrelated touching shape

Bug report: deleting one shape row in the Layers panel (a layer child, e.g. a line named "in" sitting
next to a "Shape 2" face) also deleted the *other* shape, even though only one row was clicked.

Root cause: `editor_shell._on_layer_shape_delete`/`_on_layer_shape_duplicate` built their target via
`TopologyOps.connected_component`, which does a full flood-fill across shared vertices — the correct
unit for Shape-mode click/drag, Mirror Shape, Duplicate & Scale, and canvas Ctrl+D, but NOT for a
Layers-panel row, which `layer_shapes()` already defines narrower (a face + its own
`boundary_edge_ids`, or one `standalone_chain_containing` — the same unit `set_shape_hidden`/
`reorder_shape` use). A line drawn with the Line tool touching an existing shape's corner genuinely
shares that vertex id (`add_open_polyline` → `vertex_at_or_create` reuses whatever vertex is already
there) — so `connected_component` on either row's seed pulled in both.

Fix: new pure `TopologyOps.shape_component(doc, seed_kind, seed_id)` — same `{"vertices","edges",
"faces"}` shape as `connected_component` but built from `boundary_edge_ids`/
`standalone_chain_containing` only, no flooding. `_on_layer_shape_delete`/`_on_layer_shape_duplicate`
now call it instead. `connected_component` itself is untouched — every other caller still wants the
flood. Regression test: `topology_ops_test.gd`
`test_shape_component_does_not_flood_into_touching_face` (asserts `connected_component` *does* flood
across the shared vertex as a baseline, then `shape_component` doesn't, in both the EDGE-seed and
FACE-seed direction). See CLAUDE.md "Universal copy & paste" (Single-shape duplicate bullet).

---

## 2026-08-03 — Fix (follow-up): deleting a face row could still corrupt a neighboring face's shared edge

Same-day follow-up to the `shape_component` fix above. After that fix, deleting "Shape 2" no longer
swept the touching "in" face's whole geometry in — but "in" still lost its curved boundary segment
where the two faces shared a border edge, even though the "in" row itself survived.

Cause: `boundary_edge_ids` looks edges up via `find_between`, which dedups — two adjacent faces
sharing a border edge (not just a corner vertex) reference the exact same edge id in both their
loops. `shape_component(doc, FACE, seed_id)` correctly reports that shared edge as part of the seed
face's own set (it legitimately is), but the old delete loop then deleted it unconditionally —
wrecking the other face's boundary, which had no idea its edge just vanished.

Fix: moved the actual deletion out of `editor_shell` into a new pure `TopologyOps.delete_shape(doc,
seed_kind, seed_id)` — deletes the face(s) first, then for each candidate boundary edge only deletes
it if `is_standalone_edge` says nothing else still claims it (checked *after* the seed face is
already gone, so it only sees genuinely-still-existing neighbors). Returns the ids actually removed
so `_on_layer_shape_delete` can reconcile `SelectionModel` the same way it always did. Regression
test: `topology_ops_test.gd` `test_delete_shape_keeps_edge_still_used_by_neighboring_face` (two
manually-built faces sharing one real boundary edge; deleting one must leave the edge, the vertex,
and the other face intact). See CLAUDE.md "Universal copy & paste" (Single-shape duplicate bullet).

---

## 2026-08-03 — Shortcuts can be fully removed (mouse-only), and defaults now match the user's own remap

Two changes, one prompted by the other.

**Feature**: `ShortcutsSection`'s per-combo ✕ remove button used to hide itself once an action was
down to its last combo (`if combos.size() > 1`) — you could never unbind an action entirely,
however many rebinds you did. Removed that guard: ✕ now always shows, an action can drop to zero
keys, and an empty row shows a dim "Unbound — mouse only" label instead of chips.

That surfaced a real persistence bug: `ShortcutMap.load()` treated a loaded-but-empty
`PackedStringArray` identically to "no override was ever saved" (`if stored.is_empty(): continue`)
and silently re-applied the compiled-in default — so fully unbinding an action LOOKED like it
worked in the running app, but reverted itself on the next launch. Fixed with a new
`Settings.has_key(section, key)` wrapper around `ConfigFile.has_section_key`, which `load()` now
branches on instead of emptiness. Regression test:
`shortcut_map_test.test_persistence_round_trip_full_unbind`.

**Then**: the user asked to read their own live `settings.cfg` `[input]` overrides and bake them in
as the new compiled-in defaults. Diffed every override against the old `ShortcutActions.defaults()`
and folded them in — see CLAUDE.md "Shortcuts can be fully removed, mouse-only" for the full
before/after table. Net effect: several tools that are click-only in practice by habit (Add
Triangle/Diamond/Hexagon/Octagon, Reference, Mirror Region, all 4 Mirror Shape directions,
Duplicate & Scale both variants, the tile-grid-guide toggle) now ship with no default key at all;
nudge moved from arrow keys to WASD; Paint/Gradient-Linear/Gradient-Radial/Pattern/Change-Color
consolidated onto a `G`-family with modifiers; a handful of other single-key moves (View Center
`H`→`C`, Curve-cycle `C`→`0`, Line `L`→`E`, Make-shape `Ctrl+Shift+F`→`Shift+D`, Grid Scale
`[`/`]`→`F2`/`F1`) chain through freed keys with zero collisions in the final table.

`shortcut_map_test.test_defaults_present_for_every_action` used to assert every action has a
non-empty default; that invariant is gone by design now, replaced with an explicit allow-list of
actions expected to be empty. Every other test referencing an old default combo value (Add Square's
key, Paint's `B` alias, etc.) was updated to match.

**Verified**: parse clean; full suite 1099/1099 green; EXE rebuilt.

---

## 2026-08-02 (7) — Fix: layer row stayed highlighted despite a partial child deselect

Bug in (6): the layer row's highlight formula was `layer_id == active_id or layer_selected` — kept
around from before this feature existed, when `active_id` (editor_shell's unrelated "new shapes go
here" target layer) was the ONLY thing a layer row's highlight ever meant. In practice `active_id`
gets set as a side effect of nearly every click (selecting any shape on a layer, or the layer row
itself, marks that layer active), so the `or` clause made the highlight stick almost permanently —
selecting a layer's children and then deselecting one back out never actually cleared the
highlight, since `layer_id == active_id` alone kept satisfying it. Removed that clause outright:
`refresh()` now passes `_make_row` bare `layer_selected` (`_all_children_selected_from`/
`_selected_layer_ids` only) — a layer row's highlight is now driven exclusively by whether every one
of its current children is selected, matching (6)'s original intent. `editor_shell`'s active-layer
concept is untouched otherwise (still governs where new shapes get created), it just no longer has
any visual representation in this panel. New regression test at the `EditTool`-adjacent level:
`test_deselecting_one_child_unhighlights_layer_even_though_still_active` (layers_panel_test.gd) —
selects a layer's two children (also making it the active layer, same as a real click would), then
ctrl-deselects one and asserts the row goes unhighlighted while still being the active layer.

---

## 2026-08-02 (6) — Layers panel gets its own real multi-select (layers, shapes, and Groups)

Follow-up to (2)-(5): a plain shape-row click focused canvas handle visibility but gave zero visual
feedback in the panel itself (no highlight), reading as "nothing happens." Fixed by giving
`LayersPanel` a genuine, persistent multi-select of its own — separate from both the canvas
`SelectionModel` and the CanvasView edit-focus scope, though it's the thing that now DRIVES that
scope. Plain click on a layer row, shape row, or Group row replaces the whole panel selection with
just that row (highlighted via the existing `_is_active` solid bg, same visual as the old canvas-
selection mirror); ctrl/shift-click toggles it in/out, so any combination of layers and/or shapes
can be selected together. Selecting a layer row is shorthand for selecting every one of its current
children — `LayersPanel._select_layer_children`/`_deselect_layer_children` expand/collapse into
`_selected_shape_keys`/`_selected_group_ids` — so the layer row itself only highlights when ALL its
children are selected (`_all_children_selected_from`), a partial selection leaving it unhighlighted
(tri-state-checkbox-tree semantics); a childless layer has nothing to expand into, so it tracks a
direct flag instead (`_selected_layer_ids`). The old ctrl/shift-only `_group_multi_selected` outline
(previously just a transient aid for the "Group" context-menu action) is gone outright, folded into
this same persistent selection and its highlight.

New `LayersPanel.panel_selection_changed(shapes)` fires on every change, carrying every selected
shape/Group-member as `{"kind", "seed_id"}`; `editor_shell._on_panel_selection_changed` resolves each
through `TopologyOps.connected_component`, unions the vertices, and is now the ONE place that calls
`CanvasView.set_edit_focus` — replacing the narrower single-active-shape mechanism from (2)/(3)
outright. `CanvasView` itself simplified alongside this: the old two-tier `_active_layer`/
`_active_shape_vertices` split collapses into one `_edit_focus_vertices` set (`set_edit_focus`/
`clear_edit_focus`) — empty means nothing is selected in the panel, so there's no restriction at
all (the "single active layer" concept was only ever a fallback for this exact case, and is gone
too — `editor_shell._set_active_layer`'s pre-existing, unrelated "where do new shapes go" role is
untouched, it just no longer also forwards into CanvasView). `_vertex_in_edit_scope`/
`is_in_edit_scope` keep the union-not-priority fix from (5), now against this single set.

Known accepted gap: selecting an empty layer (no shapes to expand into) contributes zero vertices
to the resolved focus set, which reads as "unrestricted" the same as nothing selected at all — so
it doesn't actually hide other layers' geometry the way selecting a non-empty layer does. Harmless
in practice (an empty layer has nothing of its own to show or hide either way), not fixed here.

---

## 2026-08-02 (5) — Edit scope is a union, not a priority chain — fixes disappearing sibling handles

Bug from (4): focusing a shape via the Layers panel, then clicking one of ITS OWN vertices to drag
it (normal Vertex-mode workflow), made every other handle on that same shape vanish. Cause: (2)'s
`_vertex_in_edit_scope`/(4)'s `is_in_edit_scope` treated `_selection`/focused-shape/active-layer as
a strict priority chain — a non-empty `_selection` (even a single just-pressed vertex) fully
overrode the focused-shape tier for every OTHER vertex on the same shape, since those siblings
weren't yet part of the (tiny, growing) selection.

Fixed by making all three tiers a union instead: a vertex/edge/face is in scope if `_selection`
touches it **or** it's in the focused shape **or** it's on the active layer, checked in that order
but never short-circuiting the later ones away. Both `_vertex_in_edit_scope` and `is_in_edit_scope`
restructured from if/elif exclusive branches to "return true early on a hit, otherwise keep
checking" — selecting part of a focused shape now only ever *adds* to what's shown, never hides the
rest of it. `test_edit_scope_non_empty_selection_overrides_focused_shape_and_layer` (canvas_view_test
.gd, encoded the old broken behavior) replaced with `..._selection_adds_to_focused_shape_without
_hiding_it` and `..._selection_outside_focused_shape_also_shows`; new regression coverage added at
the `EditTool` level too (`test_dragging_one_vertex_of_focused_shape_keeps_siblings_in_scope`) since
that's the actual workflow that surfaced the bug, not just the pure CanvasView unit.

---

## 2026-08-02 (4) — Edit scope also gates interaction, not just handle visibility

Follow-up to (2)/(3): the Layers panel's focused layer/shape only hid OTHER geometry's vertex
handles — the geometry itself stayed fully pickable, so Vertex mode would still preview (and let
you commit) an insert on an edge belonging to a layer/shape that wasn't focused, just without a
visible ghost vertex owner. New `CanvasView.is_in_edit_scope(kind, id)` extends the same 3-tier
priority (`_selection` > focused shape > active layer) to edges/faces: an edge/face counts as in
the focused-shape tier only if every vertex it touches is in `_active_shape_vertices`, and in the
active-layer tier only if its own `layer` field matches -- `_active_layer == -1` (never set, e.g. a
bare CanvasView in a test) bypasses the restriction entirely, so test harnesses that never wire up
`set_active_layer` are unaffected.

`EditTool._pick()` (the single choke point every mode already routes hover/press/right-click
through) now discards a hit outside this scope as if nothing were under the cursor — covers
Vertex mode's insert-preview-on-hover, Edge/Face/Curve mode's select-and-drag, and right-click
dissolve/insert/straighten, all for free from one change. Box-select (`_box_vertices`/`_box_edges`/
`_box_faces`/`_box_shapes`) got the same scope check added per-candidate, but had to switch from
adding to `ctx.selection` as it iterates to collecting hits into a local list and adding them all
after the scan: adding a sibling mid-loop made it start satisfying the *selection* scope tier for
the rest of the loop, since that tier reads whatever `_vertex_in_selection` sees as of each check —
a box that should've kept 4 edges was shrinking to 1 before this fix. Switching a layer/shape focus
(`set_active_layer`/`set_active_shape`) mid-session doesn't touch `EditTool.mode` at all, so
switching between Vertex/Edge/Face/Curve keeps showing and editing the same focused shape/layer —
nothing needed changing there, it fell out of (2)'s design for free.

Deliberately unchanged: Face mode's empty-space bucket-fill preview (`on_hover`'s `TopologyOps
.enclosing_loop` branch) still isn't scope-aware — an enclosed loop made entirely of another
layer's edges can still preview/commit a fill (onto `ctx.active_layer`, mismatched from the loop's
own edges). Pre-existing behavior, not introduced by this pass; not fixed here since nobody hit it
in practice yet.

---

## 2026-08-02 (3) — Layers panel click focuses handles, right-click "Select ..." actually selects

Follow-up to (2) below: a plain shape/group row click in the Layers panel used to populate the
real `SelectionModel` with the whole connected component (vertices+edges+faces) — conflating
"navigate to this shape" with "select this shape for editing". Split the two: `_on_layer_shape_select`/
`_on_group_select_requested` (main/editor_shell.gd) now clear `_selection` and call the new
`CanvasView.set_active_shape(vertex_ids)` instead of populating it — narrows shown vertex handles
to just that shape/group (via `_vertex_in_edit_scope`'s new middle priority tier, between
`_selection` and `_active_layer`) without an actual selection existing. `_on_layer_select` (a plain
layer row click) also now clears `_selection` first, so a stale prior selection can't keep
dominating the handle-visibility priority chain over the newly clicked layer/shape.
`CanvasView.set_active_layer` clears any focused shape unconditionally (even when the layer id is
unchanged — re-clicking the same active layer row is how you drop back out of a focused shape to
the whole layer).

Actually selecting from the panel is now opt-in, via a right-click menu on a single shape row —
same menu "Duplicate" already lived on. New `LayersPanel.shape_select_kind_requested(kind, seed_id,
select_kind)` signal ("Select Vertices"/"Select Edges"/"Select Faces"/"Select Shape", the last
reading "Select Line" for an EDGE-kind row since standalone lines have no faces — "Select Faces"
itself is omitted for EDGE-kind rows entirely); `select_kind` is a `SelectionModel.Kind` or the new
`LayersPanel.SELECT_ALL` sentinel (-1) for the whole-component action. `editor_shell
._on_layer_shape_select_kind` populates `_selection` accordingly and switches the toolbar's Edit
mode to match (`_tools.set_edit_mode(EditTool.Mode.VERTEX/EDGE/FACE/SHAPE)`) — same as clicking the
mode button directly.

---

## 2026-08-02 (2) — Vertex handles scoped to active layer / selection

Canvas used to draw every visible/unhidden vertex handle at once regardless of what's selected —
noisy on a multi-layer asset. `CanvasView._draw_vertices` now also gates on a new
`_vertex_in_edit_scope(vid)`: a non-empty `SelectionModel` (however it was populated — on-canvas
click or a Layers panel shape row, which already seeds the whole connected component into
selection) scopes shown handles to just the selected vertices/edges/faces' own vertices;
multi-select unions for free, since it's all one `SelectionModel`. An empty selection falls back to
`_active_layer` (new field, pushed from `editor_shell._set_active_layer` via
`CanvasView.set_active_layer`) — a single-layer doc shows every vertex (that layer IS the whole
doc), a multi-layer doc with no shape selected shows only the active layer's own vertices. Orphan
vertices (no edge/face owner) always show, same carve-out `_vertex_on_visible_layer` already had.
Curve handles untouched — `_draw_curve_handles` was already scoped to one edge (`_handle_edge_id`).
Edges/faces themselves are unaffected — only the grabbable vertex dots hide, so the artwork itself
never disappears.

---

## 2026-08-02 — FileSystem dock: Duplicate asset

Right-click context menu on a file row (Assets dock) gained "Duplicate" between Rename and Delete
(file rows only — folders aren't duplicable this way, same restriction as "Open"). `AssetStore
.duplicate(key)` clones the entry's raw JSON dict under a new sibling key ("name_copy", then
"name_copy2", ... on further collision, checked against both `has`/`has_folder`), returns "" for an
unknown key or a folder prefix. `FileSystemPanel.duplicate_requested(path)` →
`editor_shell._on_fs_duplicate` (flushes the live doc first if duplicating the currently-open
asset, so the copy isn't stale) → `_mark_dirty()` + `_refresh_filesystem()`. New entry sits inert in
the store (not opened) until clicked, same as any other row.

---

## 2026-08-01 (6) — Layers panel mirrors canvas selection

Canvas selection (Vertex/Edge/Face/Shape mode, box-select, etc.) previously had no effect on the
Layers panel — the only sync ran the other way (clicking a shape row selects it on canvas). Now
`LayersPanel.refresh(doc, active_id, selected_faces, selected_edges, selected_vertices)` takes the
canvas `SelectionModel`'s current contents (three new `Array[int]` params, defaulted to `[]` so
every pre-existing 2-arg call site — mostly tests — keeps working unchanged) and:
- Marks a shape row's base `PanelRow` "active" bg highlight (`_is_active`) when that shape owns a
  selected face/edge directly, or any vertex on its own edges/loop (`LayersPanel._shape_selected`/
  `_group_shape_selected`, checked against a Group's member chains too).
- Auto-expands the owning layer (and Group, if any) so the highlighted row is actually visible even
  though layers/groups start collapsed by default.

`main/editor_shell.gd._refresh_layers()` now passes `_selection.of_kind(...)` for all three kinds.
`_on_selection_changed()` (fires on every `_selection.changed`, including once per id during a
box-select) now calls a new `_queue_layers_refresh()`/`_flush_layers_refresh()` pair that coalesces
same-frame bursts into one `_refresh_layers()` via `call_deferred`, instead of rebuilding the whole
row list once per added id.

Reused `_ShapeRow`'s `_is_active` for this (matching how a layer row's own "active" state already
works) meant the existing Group multi-select highlight — which had repurposed the same flag — needed
its own visual: `_ShapeRow.set_multi_selected` now sets a separate `_group_multi_selected` bool,
drawn as an accent-colored outline in `_draw_content` instead of the bg wash, so canvas-selected and
group-multi-selected can both show on one row without colliding. `_GroupRow.setup` gained the same
trailing `canvas_selected` param.

## 2026-08-01 (5) — Per-shape hide now also hides shared vertex handles

Hiding a shape/line row's eye toggle already hid its face/edges on canvas but left shared vertex
handles showing whenever the vertex had ANY owner, even a hidden one — the original per-shape-hide
design's own documented tradeoff ("no per-shape vertex hiding"). `CanvasView
._vertex_on_visible_layer` now also requires an owning edge/face be unhidden, not just its layer
visible, so a shared vertex only keeps showing if some OTHER visible+unhidden owner remains.
`Picker` vertex pickability is untouched (vertices stay pickable regardless — a separate, deliberate
rule). See CLAUDE.md "Per-shape hide, rename, reorder".

## 2026-08-01 (4) — Unified Settings panel: ribbon button, expandable sections, Keyboard Shortcuts merged in

Reverses the old two-hop path to rebinding a key: toolbar's gear "More" button → `PopupMenu` with
one item ("Keyboard shortcuts…", oddly opening `SettingsDialog` not shortcuts) → that dialog's own
bottom button → finally the separate `ShortcutsDialog` popup.

`ui/toolbar.gd`'s gear button/`_more_menu`/`MoreMenu` enum are gone outright. `main/editor_shell.gd`
`_build_file_bar()` gained a "Settings" button (`_file_button`, reusing the existing `_open_settings`
handler unchanged) right after "Save Copy"'s trailing splitter.

`ui/settings_dialog.gd` is now organized into four `DockSection`s (same collapsible idiom as Layers/
Borders/Textures/Preview) instead of one flat list: General / Atlas Export / Display / Keyboard
Shortcuts. The last embeds a new `ui/shortcuts_section.gd` (`ShortcutsSection extends VBoxContainer`)
— everything `ShortcutsDialog` used to do (chip rows, capture-next-key, conflict-reject, reset;
`refresh()`/`setup()`) minus the popup shell itself. `SettingsDialog.setup_shortcuts()`/
`refresh_shortcuts()` forward to it; its `handle_key_input(event) -> bool` is driven by
`SettingsDialog`'s own `window_input` (only marks the event handled when it returns true, so Esc
during a capture doesn't also close the whole popup), and `cancel_capture()` by `popup_hide`. The 3
signals are re-emitted as `shortcut_rebind_requested`/`_reset_requested`/`_reset_all_requested` to
keep `SettingsDialog`'s "pure view + intent emitter" contract. `ui/shortcuts_dialog.gd` is deleted;
first real test coverage for this logic lands in `tests/unit/shortcuts_section_test.gd` (none existed
for the old dialog).

Also closed a gap this surfaced: Grid Scale Up/Down and the 4 Mirror Shape buttons were the only
toolbar buttons with no `ShortcutActions` entry at all — no keyboard shortcut, no keycap badge, and
(now relevant) no row in the shortcuts editor. Added `GRID_SCALE_UP`/`GRID_SCALE_DOWN` (`]`/`[`,
View category) and `MIRROR_SHAPE_LEFT_TO_RIGHT`/`_RIGHT_TO_LEFT`/`_TOP_TO_BOTTOM`/`_BOTTOM_TO_TOP`
(`Alt+Right/Left/Down/Up`, Tools category), wired into `_build_dispatch()` (both existing handlers
already guard invalid state, so a keyboard call is safe as-is) and into `ToolBar.refresh_keycaps()`
(new `MIRROR_SHAPE_ACTION` const dict, `_mirror_shape_btns` changed from `Array[ToolButton]` to
`Dictionary[int, ToolButton]` keyed by `TopologyOps.MirrorShapeDir` so each button's own action can
be looked up). See CLAUDE.md Standing decisions "Unified Settings panel".

---

## 2026-08-01 (5) — Fix: clicking a shortcut chip/+ in the new Settings panel looked dead

Bug report right after (4) landed: clicking a chip or "+" in the Keyboard Shortcuts section did
nothing — no error, no visible change. The ✕ (remove) button worked fine, which was the key clue.

Root cause: `ShortcutsSection`'s status Label ("Press a key for…") used to sit right below its row
list, in the OLD standalone `ShortcutsDialog`, OUTSIDE that dialog's own internal `ScrollContainer`
— always visible. Folding it into `SettingsDialog` put it INSIDE the section's own content, which
now lives inside `SettingsDialog`'s single shared `ScrollContainer` alongside ~60 shortcut rows plus
3 other sections. Click a chip near the top (e.g. "Add Square") and the only feedback — that status
line — ends up scrolled out of view below the whole list. The click genuinely worked (armed capture
mode fine); nothing was visibly wrong to confirm it. ✕ looked fine because its effect (the row
rebuilding) is immediately visible regardless of scroll position — it never needed the status line.

Fix: `ShortcutsSection` no longer owns a Label at all — `_set_status()` now just emits
`status_changed(text)`. `SettingsDialog` owns a `_shortcuts_status` Label of its own, planted
between the title and the `ScrollContainer` (i.e. outside it, pinned, always on-screen regardless
of scroll position), wired to that signal. `refresh()` also now (re)seeds the hint text
(`ShortcutsSection.HINT`) itself, matching what `ShortcutsDialog.open()` used to do.

Diagnosis took a few rounds since this is exactly the class of bug the CLAUDE.md gotcha about
runtime-only layout/rendering issues warns headless tests can't catch — confirmed via a live debug
build (`build_exe.ps1 -Debug` → `svg-editor.console.exe`, no script error) and elimination (tooltip
on hover confirmed the button was correctly hit-tested; ✕ working on the same `_btn()`/`.connect()`
pattern ruled out any click-routing/layout problem) before landing on the scrolled-out-of-view
status line as the actual cause.

---

## 2026-08-01 (3) — Duplicate a single shape/line, from the Layers panel or Ctrl+D on canvas

Extends "Universal copy & paste" down to single-shape granularity — previously the only per-shape
duplication path was Duplicate & Scale (`D`/`Shift+D`, always resizes) or copying the *whole* layer.

`ClipboardOps.copy_selection`/`copy_layer` shared near-identical blob-building code inline; pulled
the common part into `ClipboardOps._build_blob(doc, vertex_ids, edge_ids, face_ids)` and added
`ClipboardOps.copy_component(doc, component)`, which takes a `TopologyOps.connected_component`-
shaped Dictionary directly (the whole-shape unit, not just what's directly `SelectionModel`-selected)
— this is what lets a Layers-panel row duplicate correctly even when it isn't the current canvas
selection. `copy_selection` itself now just resolves its vertex closure + directly-selected edge/face
ids and calls the same helper — no behavior change, same tests pass unmodified.

New `ShortcutActions.SEL_DUPLICATE` (Ctrl+D, "Edit" category — `D`/`Shift+D` stay Duplicate & Scale's,
unaffected) → `editor_shell._duplicate_selection()`: copy + paste the current selection in one undo
step, onto the active layer, offset by `ClipboardOps.PASTE_OFFSET` — same mechanics as
`_copy_selection` + `_paste`'s "selection" branch fused together, but never touches `_clipboard` (a
duplicate isn't an explicit copy the user asked to keep for a later paste).

`LayersPanel`'s shape-row right-click menu gained "Duplicate" for a lone selected row (previously
right-clicking a single row showed nothing at all — "Group" only ever appeared once ≥2 same-layer
EDGE-kind rows were multi-selected, unchanged) — new `shape_duplicate_requested(kind, seed_id)`
signal → `editor_shell._on_layer_shape_duplicate`: resolves the shape's own layer (not necessarily
the active layer) straight off the seed face's/edge's `layer` field, builds its
`connected_component`, and pastes the duplicate back onto that same layer. `layers_panel_test.gd`'s
`test_shape_row_right_click_single_selection_shows_no_group_menu` was repurposed into
`..._shows_duplicate_menu` to match; new `clipboard_ops_test.gd` cases cover `copy_component`.

---

## 2026-08-01 (2) — Fix: cap/join edits on a plain line had no visible effect on canvas

Bug report: changing Cap/Join in the new segment/whole-line editor updated the popup's own style
preview swatch but not the actual line on canvas. Root cause was `CanvasView._edge_needs_ribbon`
(`ui/canvas_view.gd`) — it only routed an edge through the cap/join-aware `StrokeRibbon` polygon
draw path when dashed or multi-line; a plain solid edge (the common case for a fresh Line-tool line,
or any line/border style without dash/multi) fell through to Godot's `draw_line`/`draw_polyline`,
which have no cap/join parameter at all, so the field was silently ignored on screen — while
`SvgExporter` already always emits `stroke-linecap`/`stroke-linejoin` regardless of dash/multi (a
pre-existing canvas/export mismatch that just never got noticed until cap/join became editable on a
plain line). Fix: `_edge_needs_ribbon` now also returns true whenever `cap`/`join` differ from the
engine default (`StrokeRibbon.Cap.ROUND`/`Join.ROUND`) — scoped to non-default values specifically,
so every untouched-default edge (the overwhelming majority of existing art) keeps its exact current
`draw_line` look, zero visual regression risk. New `canvas_view_test.gd` cases:
`test_edge_needs_ribbon_true_when_cap_non_default`/`_join_non_default`.

---

## 2026-08-01 — Line groups follow-up: "Line N" naming, Layers-panel middle-click whole-line edit

Two fixes on top of yesterday's Line tool redesign. `LayersPanel._make_shape_row` used one shared
`"Shape %d"` fallback name for both FACE-kind and EDGE-kind rows — a standalone line isn't a
"shape" in the everyday sense, so an EDGE-kind row without a custom name now falls back to
`"Line %d"` instead (FACE-kind unaffected, a custom rename still always wins either way).
Middle-click on a line's row in the Layers panel now opens the whole-line raw-stroke editor (every
segment at once) — the dock-side counterpart to shift+click on canvas, in contrast to middle-
clicking one segment which edits just that segment. `_ShapeRow` gained a `whole_line_edit_requested`
signal (emitted only for `kind == EDGE`, gated right in `_pre_input`) → `LayersPanel
.shape_whole_edit_requested(kind, seed_id, at)` → `editor_shell._on_shape_whole_edit_requested`
resolves the chain via `TopologyOps.standalone_chain_containing` and reuses the same
`LineToolController.open_whole_line_editor` shift+click already drives. See
`.claude/docs/LINE_GROUPS.md`.

---

## 2026-07-31 (5) — Line tool: fixed default style, per-segment/whole-line editing, Groups

Three additions on top of the pre-existing click-chain open-polyline Line tool (drawing without
closing into a shape already worked, unchanged). `LineTool._finish()` now always passes
`Color.BLACK`/width `1` into `add_open_polyline` instead of the shared `ctx.stroke_color`/`width`/
`border_style` — every new line starts solid black/1px/unlinked regardless of whatever color/style
is active elsewhere; `test_finish_links_active_border_style_to_edges` was replaced with
`test_finish_uses_fixed_black_1px_default_regardless_of_ctx`.

New `TopologyOps.is_standalone_edge`/`standalone_chain_containing` generalize the private
`_standalone_chain`/`layer_shapes` machinery so an edge/its whole chain can be identified from
outside the Layers panel. Middle-click on a standalone (unlinked) line edge now opens a full
width/cap/join/dash/color editor scoped to just that edge (new `RawStrokeEditSession` — mirrors
`RecolorSession`/`BorderApplySession`'s snapshot/preview/commit/cancel shape but writes literal
`EdgeData` fields directly, never linking a `BorderStyle`; new `ColorEditPopup.edit_segment` mode —
same controls as `edit_border` minus name/Delete, resolving to `segment_committed`/
`segment_cancelled`; new `LineToolController` coordinator owning its own popup+session instance,
mirroring `BorderStylesController`'s "own popup" pattern) — a shape's own unlinked boundary edge
keeps the older color-only popup, and a `style`-linked edge still opens the shared `BorderStyle`
editor as before. Shift+left-click a standalone edge instead edits every segment in its whole
connected chain at once: `ToolController._on_pressed` gained a check ahead of its existing empty-
space-deselect logic — an additive (shift) click hitting a standalone edge never reaches the active
tool, emitting a new `line_whole_edit_requested(edge_ids)` signal instead (tool/mode-independent,
same as middle-click already is); shift+click on a face's boundary edge is unaffected.

Multiple standalone lines can now be grouped into a **Group** — a Layers-panel layer child sibling
to a plain shape row. `EdgeData` gained `group_id: int = -1`; new `GroupData`/`GroupStore` (mirrors
`LayerData`/`LayerStore`'s minimal CRUD shape, minus a `visible`/`order` field — a Group's
visibility/position are both derived, not stored); `AssetDocument.groups: GroupStore`,
`FORMAT_VERSION` → 30. `TopologyOps.create_group`/`ungroup`/`set_group_name`/`set_group_hidden`/
`is_group_hidden` do the cascading; `layer_shapes` nests a grouped chain under one new
`SHAPE_KIND_GROUP` entry instead of emitting it standalone. `LayersPanel` gained a local (UI-only)
multi-select set on `_ShapeRow` (ctrl/shift-click, reusing `PanelRow`'s base `_is_active` field as
the highlight), a right-click "Group" menu once ≥2 same-layer EDGE-kind rows are selected, and a new
`_GroupRow` (chevron/eye/rename/"Ungroup", member rows indented one level deeper via `_ShapeRow
.set_indent`). See `.claude/docs/LINE_GROUPS.md` for the full design and CLAUDE.md's "Line groups"
standing decision.

---

## 2026-07-31 (4) — Layers panel: shape rows gain eye toggle, rename, drag-reorder

Shape rows (the "Shape 1"/"Shape 2" children under an expanded layer) were display + select/hover
-preview only until now — this brings them to parity with layer rows. `FaceData`/`EdgeData` gained
`hidden: bool` + `name: String` fields (`FaceStore`/`EdgeStore.set_hidden`/`set_name` setters,
mirroring `set_layer`); `AssetDocument.FORMAT_VERSION` → 29. Hide is editor-only (canvas draw +
picking skip it; export/atlas bake don't — narrower than hidden layers on purpose, see the user
call in this session) — `CanvasView._draw_faces`/`_draw_edges` and `Picker.topmost_face`/
`nearest_edge` gained a `.hidden` skip. New `TopologyOps.set_shape_hidden`/`set_shape_name`/
`reorder_shape`: hide cascades the whole shape unit (face + boundary edges, or every edge in a
standalone chain); reorder reuses the existing per-shape z-order cascade
(`bring_selection_forward`/`send_selection_backward`) stepped to the drop target rather than a new
splice op, and rejects cross-kind drops outright (FACE/EDGE shapes render in separate CanvasView
passes, so a cross-kind position has no visual effect to represent). `LayersPanel._ShapeRow` grew
an eye glyph, inline rename (now `_rename_enabled() -> true`), and the same drag-and-drop machinery
`_Row` already had, scoped to same layer + kind via `_can_drop_data`. See CLAUDE.md "Per-shape
hide, rename, reorder".

---

## 2026-07-31 (3) — Layers panel: larger row text

`PanelRow` gained an overridable `_font_size()` hook (default 13, the previous hardcoded literal in
`_draw()`'s `draw_string`/`_ellipsized` calls). `LayersPanel._Row` and `_ShapeRow` override it to 15
for readability; `FileSystemPanel`/`TexturePanel` rows are untouched, still on the base default.

---

## 2026-07-31 (2) — Layers panel shape rows: shallower indent, hover previews on canvas

Two follow-ups to the same-day expandable-shape-rows feature. `_ShapeRow._name_x()` dropped the
`_Row.NAME_X + INDENT` (76px) offset for a flat `NAME_X := 20.0` — reads as "nested under this
layer" without wandering far right past the layer row's own name column.

Hovering a shape row now previews that shape on canvas instead of doing nothing extra: new
`CanvasView.set_hover_preview(comp)`/`clear_hover_preview()` hold a `{"vertices","edges","faces"}`
id-set overlay (shaped like `TopologyOps.connected_component`'s return value) that
`_draw_faces`/`_draw_edges`/`_draw_vertices` now OR into their existing single-element
`_hover_kind == kind and _hover_id == id` checks — so the exact same per-element hover styling
(face tint+outline, thick vivid edge, vertex glow ring) already used for whatever's directly under
the cursor now also applies to every element of a whole shape at once, without touching
`_selection`. `LayersPanel._ShapeRow` gained `hover_entered`/`hover_exited` signals (override
`_on_mouse_entered`/`_on_mouse_exited`, call `super()` then emit) which the panel relays as
`shape_hover_requested(kind, seed_id)`/`shape_hover_cleared`; `editor_shell
._on_layer_shape_hover`/`_on_layer_shape_hover_cleared` resolve the seed via the same
`TopologyOps.connected_component` call `_on_layer_shape_select` already uses, and forward straight
to the canvas.

---

## 2026-07-31 — Layers panel: expandable shape rows, click-to-select

Each layer row now shows a chevron when it has shapes on it (same expand idiom as
`FileSystemPanel`'s folder tree, collapse state in-memory only via `LayersPanel._expanded`).
Expanding lists one child row per shape: `TopologyOps.layer_shapes(doc, layer_id)` — new pure
query — walks the layer's faces (paint order, each with its own `boundary_edge_ids`) then groups
any standalone edges not covered by a face boundary into connected chains by shared vertex (so a
multi-segment Line-tool polyline is one row, not one per segment). Rows are labeled plainly
("Shape 1", "Shape 2", ...) — no type name or id, per explicit scope decision; no naming
convention existed for faces/edges to draw on.

New `LayersPanel._ShapeRow` (extends `PanelRow` directly, not `_Row`, so it inherits no
drag-and-drop for free) is display + click-to-select only this pass — not renameable, not
trash-deletable. Clicking emits `shape_select_requested(layer_id, kind, seed_id)`; the seed feeds
straight into `TopologyOps.connected_component` in `editor_shell._on_layer_shape_select`, matching
`EditTool._select_target`'s Shape-mode click exactly — including pulling in more than that one
row's own geometry if it shares a vertex with a neighboring shape (deliberate, not a bug).

Layer row's `NAME_X` moved from 48 to 62 to make room for the new chevron column
(`CHEVRON_X`/`CHEVRON_W`) between the lock glyph and the name.

---

## 2026-07-30 — Mirror Shape buttons: drop labels, work in Face mode too

Two follow-ups to the same-day Mirror Shape feature. Labels ("L→R" etc.) dropped from the 4
buttons — the arrow glyph alone reads fine at that size, `_add_mirror_shape_btn` now passes `""`.

Face mode enabled alongside Shape mode: `editor_shell._mirror_shape_mode_active()` now accepts
either `EditTool.Mode.SHAPE` or `.FACE`. Face mode's click-select is just the bare face id (no
boundary vertices/edges auto-added, unlike Shape mode's `connected_component` expansion — see
`EditTool._select_target`), so `_on_mirror_shape_requested` no longer reads
`_selection.of_kind(...)` directly; it resolves the target via new
`TopologyOps.selection_target(doc, selection)`, which unions `connected_component` over every
selected vertex/edge/face into one combined shape. This is the exact same logic
`DuplicateScaleTool._resolve_target` already had (duplicated, not reused) — pulled up into
`TopologyOps` as a static function and `_resolve_target` reduced to a one-line call to it, so both
call sites share one implementation.

---

## 2026-07-30 — Shape mode: 4 Mirror Shape buttons (L→R/R→L/T→B/B→T)

New one-shot command, deliberately distinct from the existing region-based Mirror mode
(`MirrorRegionTool`/`TopologyOps.mirror_across_axis`, which regenerates a slave half as a wholly
separate face): `TopologyOps.mirror_shape(doc, target, dir)` mirrors one half of the *current
Shape-mode selection* onto the other, deleting the target side's vertices/edges and splicing
mirrored copies of the kept side back into the *same* face loop — never splitting a shape into
two faces. Axis is the selection's own bounding-box midline (new `_bbox` helper), doubled per
`_axis2`'s existing trick so reflection stays exact integer math.

The interesting part is `_mirror_face_loop`: walks a face's loop counting keep/replace class
transitions, requires exactly 2 (one contiguous run each) or leaves that face completely
untouched (a non-star-shaped loop relative to the axis — same accepted-tradeoff spirit as
`mirror_across_axis`'s own "straddling geometry is left untouched"). When the kept arc's own
boundary vertices sit exactly on-axis, mirroring the kept arc's edges closes the seam for free;
when they don't, an explicit seam-replacement edge (cloning the deleted seam edge's style) is
added, growing vertex count as needed (verified by hand: a hexagon with off-axis top/bottom
becomes an octagon). Standalone (non-face) edges caught in the same selection go through the same
keep/replace/seam rule without a loop to splice.

4 new momentary toolbar buttons (`toolbar.gd`, same idiom as Grid Scale Up/Down/Center View — not
in the tool `ButtonGroup`, no shortcut), one shared `ToolButton.Glyph.MIRROR_SHAPE` parameterized
by direction (`set_mirror_dir`, same pattern as Add row's `set_shape_glyph`). Greyed out
(`set_mirror_shape_enabled`) unless Shape mode is active with a non-empty selection — refreshed
from `_refresh_tool_ui`, `_on_selection_changed`, `_refresh_for_document`, and
`_after_model_change` so the state never goes stale. Shell builds `target` straight from the
current selection (`_on_mirror_shape_requested`) rather than re-deriving `connected_component`,
trusting Shape mode's click-select to already be the whole shape — same trust `_apply_order_op`
places in it.

New tests: `topology_ops_test.gd`'s `test_mirror_shape_left_to_right_exact_axis_is_idempotent`,
`test_mirror_shape_left_to_right_off_axis_boundary_adds_seam_edges`,
`test_mirror_shape_skips_degenerate_multi_crossing_loop`,
`test_mirror_shape_top_to_bottom_replaces_bottom_and_reflects_curve`,
`test_mirror_shape_standalone_edges_seam_and_drop`.

---

## 2026-07-30 — Reference panel: icon-only scale row, x10 grow/shrink, link-drawing-to-canvas toggle

Reworked `ui/reference_panel.gd`'s scale controls in a few rounds: `Grow`/`Shrink` renamed to plain
`+`/`-`, with `++`/`--` buttons added on either side for a x10 jump (`editor_shell._on_ref_scale`
raises `REFERENCE_SCALE_STEP` to the 10th power, ≈×2.59, instead of a second hardcoded constant);
`Clear` moved off its own row onto the opacity row as a small icon button, tinted danger-red
(`Color("e57373")`, same idiom as `color_edit_popup.gd`'s delete button); `Move`/`Crop` moved onto
`Origin`'s row. Final pass dropped the row's "Scale" text label and converted all five buttons
(`++`/`+`/`-`/`--` plus a new trailing toggle) to icon-only, via a small inner `_Icon` draw-only
`Control` class (same "draw glyph in a mouse-ignoring child" idiom as `ToolButton._Glyph`, trimmed
down — no label/keycaps needed here).

The new trailing button, `_link_drawing`, is a toggle with **no handler of its own** — the four
scale buttons read its `button_pressed` at click time and pass it through as `scale_requested`'s
third argument (`scale_requested(up, big, scale_drawing)`). When true, `editor_shell._on_ref_scale`
also calls new `TopologyOps.scale_document_around(doc, center, factor)` — same `center`/`factor` the
reference rect itself scales by, so the drawing stays aligned under the tracing guide — as part of
the same undo step. Since document vertices stay integer-grid by convention (see CLAUDE.md
"Vertices stay integer grid coords, by convention"), `scale_document_around` always rounds each
scaled vertex to the nearest whole cell (`(center + (p - center) * factor).round()`); curve control
offsets (`cp1`/`cp2`) scale too but stay fractional, same as `scale_grid_up`/`_down` already do. A
1.1×/2.59× factor essentially never divides evenly, so this is deliberately lossy — unlike the
reference image's own free float resize, and unlike `scale_grid_up`/`_down`'s exact doubling/halving
(a different, unrelated mechanism — see `.claude/docs/GRID_SCALE.md`'s "Related but separate"
section, updated to match).

New tests: `topology_ops_test.gd`'s `test_scale_document_around_scales_vertices_and_curve_offsets`/
`test_scale_document_around_rounds_vertices_to_nearest_whole_cell`; `reference_panel_test.gd`'s
`test_scale_requested_carries_link_drawing_toggle_state`/
`test_link_drawing_toggle_emits_no_signal_of_its_own`.

---

## 2026-07-30 — Delete now auto-cleans orphaned vertices and reconnects neighbours (Figma-style)

User reported deleting vertices/edges "broke" shapes — leftover disconnected vertices, no
reconnection. Two gaps in `TopologyOps`/`editor_shell._delete_selected`:

- `TopologyOps.delete_edge` only removed the edge, leaving both endpoints in place even if now
  unused by anything else. Now prunes each endpoint via new `_prune_if_orphaned` — removed only if
  neither `EdgeStore.using_vertex` nor `FaceStore.using_vertex` still reference it (so an endpoint
  still anchoring a face loop, e.g. a face's boundary stroke deleted but its fill kept, correctly
  survives).
- `editor_shell._delete_selected` only reconnected neighbours (`TopologyOps.dissolve_vertex`) for
  vertices deleted while the Edit tool was in Vertex mode; any other mode (vertices stay pickable/
  selectable in every mode — see Picker in CLAUDE.md) fell through to the raw cascading
  `delete_vertex`, which nukes every edge/face touching the vertex instead of bridging its two
  neighbours. Now always routes selected vertices through `dissolve_vertex` regardless of active
  tool mode — safe unconditionally, since `dissolve_vertex` itself falls back to the old cascade
  when the vertex isn't degree-2 (dead end/junction/already-stripped-bare by a face/edge delete in
  the same batch).

New tests: `test_delete_edge_prunes_orphaned_endpoints`, `test_delete_edge_keeps_endpoint_still_in_use`,
`test_delete_edge_keeps_endpoint_still_in_face` in `topology_ops_test.gd`.

---

## 2026-07-30 — ½ Snap button replaced by Grid+/Grid- pair; Reference panel gained matching Grow/Shrink

User asked to remove the toolbar's "½ Snap" button and replace it with two buttons sharing its slot:
scale the canvas grid up and down. Also asked for a matching pair on the Reference image panel.

The old half-cell-snap design was one-way: `TopologyOps.elevate_half_cell` doubled a document's
coordinate space at most once (guarded by a sticky `AssetDocument.vertex_elevated` flag), and a
separate `ToolContext.vertex_half_snap` toggle controlled whether *future* drags were allowed to
land on the finer positions or got coarsened back (`EditTool._snap_cell`/`_round_even`). Since the
new buttons are a genuine, always-available up/down pair, that whole one-way-flag/coarsening
apparatus became dead weight and was deleted outright rather than kept alongside the new feature:

- `TopologyOps.elevate_half_cell` → renamed `scale_grid_up` (same body, minus setting the now-gone
  flag); new `scale_grid_down` (the exact inverse) and `can_scale_grid_down` (true only if every
  vertex position and `tile_period` are evenly halvable — curve control offsets are always
  fractional already, so they never gate this).
- `AssetDocument.vertex_elevated`, `ToolContext.vertex_half_snap`, `SettingsKeys
  .EDITOR_VERTEX_HALF_SNAP`/`DEFAULT_VERTEX_HALF_SNAP`, and `EditTool._snap_cell`/`_round_even` — all
  removed. `FORMAT_VERSION` bumped to 28 (an old file's `"vertex_elevated"` key is simply never read
  again, same treatment as v20/v22's removals).
- `ToolBar`'s `Grid+`/`Grid-` buttons reuse the Duplicate & Scale Snap/Free pair's half-width-row
  idiom; `ToolBar.set_grid_scale_down_enabled` greys out `Grid-` whenever
  `TopologyOps.can_scale_grid_down` is false, refreshed after every model change and on doc load/
  switch. Ctrl+Wheel Up/Down (`CanvasView.grid_scale_requested`, was `vertex_half_snap_requested`)
  drives the same op. `editor_shell._on_grid_scale_requested` wraps each click in one normal
  undoable step, no-op on a disallowed scale-down.
- `ui/tool_button.gd`: `Glyph.HALF_SNAP` → `GRID_SCALE_UP`/`GRID_SCALE_DOWN` — reused the old glyph's
  "2×2 dim dots + bright center dot" motif for UP, added a crossed-out center dot for DOWN (the
  inverse read).
- `ReferencePanel` gained `Grow`/`Shrink` buttons (`scale_requested(up: bool)`) — unrelated math, no
  document grid coordinates touched: `editor_shell._on_ref_scale` grows/shrinks
  `ReferenceImage.rect` by `REFERENCE_SCALE_STEP` (×1.1/÷1.1) around its own center, floored at
  `ReferenceTool.MIN_SIZE`, undo-tracked like the panel's existing `Clear` button (unlike its
  untracked visibility/opacity live-tweak handlers). Also gained a 4-button arrow nudge pad
  (`move_requested(dx: int, dy: int)`, `GridContainer` cross layout) — a mouse-drag-free alternative
  to `ReferenceTool`'s existing press-and-drag-the-body move; `editor_shell._on_ref_move` translates
  the rect by `REFERENCE_MOVE_STEP` (1 cell) per click, same undo treatment as the scale buttons.

Full design + discussion history carried over into `.claude/docs/GRID_SCALE.md` (renamed from
`HALF_CELL_VERTICES.md`, updated for the bidirectional mechanism and the new "what changed" section).

Gate: parse check clean · full suite green · EXE rebuilt.

---

## 2026-07-30 (5) — Reference panel gained an Origin button

User asked for a button, left of Clear, that snaps the reference image back to grid position
(0, 0) — noted it's especially useful right after cropping, since Crop's confirm() moves `rect` to
wherever the dragged selection ended up rather than re-centering it.

`ReferencePanel._to_origin` (plain momentary button, `move_to_origin_requested` signal) sits with
`Clear` in its own evenly-split row, same `SIZE_EXPAND_FILL` idiom as the Grow/Shrink/Move/Crop row
above it. `editor_shell._on_ref_move_to_origin` sets `rect.position = Vector2.ZERO` (keeping
`rect.size` untouched), undo-tracked, no-op when already at the origin or when there's no image.

Gate: parse check clean · full suite green · EXE rebuilt.

---

## 2026-07-30 (4) — Reference panel: Grow/Shrink/Move/Crop grouped into one row, Show reference dropped

Two small layout/redundancy fixes requested after the Move-toggle change above landed:

- `Grow`/`Shrink`/`Move`/`Crop` were three separate rows (a 2-button row plus two full-width
  buttons) — now one `actions_row` `HBoxContainer` with `size_flags_horizontal = SIZE_EXPAND_FILL`
  on all four, splitting the row evenly.
- The separate "Show reference" `CheckButton` is gone — dragging opacity to 0 already hides the
  image, so it was a second control for the same effect. `ReferenceImage.visible` and
  `CanvasView._draw_reference_image()`'s `not ref.visible` check are untouched (an old file that
  saved `visible: false` still loads hidden); only the UI path that could set it false is gone.
  `ReferencePanel.set_state` dropped its now-unused `visible_on` parameter (`opacity, enabled` only).

Gate: parse check clean · full suite green · EXE rebuilt.

---

## 2026-07-30 (3) — Reference panel's 4-button nudge pad replaced by a single Move toggle

User asked to merge the Up/Down/Left/Right nudge buttons into one toggle, so moving the reference
image happens by dragging it with the mouse instead of clicking arrows.

`ReferenceTool` already supported press-and-drag-the-body-to-move / drag-a-corner-to-rescale the
moment it was the active tool — the nudge pad was really just a keyboard-adjacent way to reach a
capability that already existed. So `Move` (new toggle, replacing all four nudge buttons) does
nothing itself beyond switching to the Reference tool: pressed on, `editor_shell
._on_ref_move_toggled(true)` activates it (same `_on_toolbar(ToolBar.Btn.REFERENCE)` call Crop
already used); pressed off, `_tools.deactivate_all()` — there's no pending state to apply since a
drag already commits live, unlike Crop's selection.

Keeping Move and Crop's pressed states both correct (each can be affected by the other, plus Enter/
Esc/any tool switch) outgrew per-caller one-off sync calls, so those were replaced by one shared
`editor_shell._sync_reference_toggles()` that recomputes both from `ToolController` ground truth
every time, called from the same three existing sync points (`_refresh_tool_ui`, `GESTURE_CONFIRM`,
`_on_escape`) plus the tail of both toggle handlers now.

Gate: parse check clean · full suite green · EXE rebuilt.

---

## 2026-07-30 (2) — Reference panel gained a Crop control

User asked for a way to crop the reference image from the panel, after the Grow/Shrink/nudge
buttons landed earlier the same day.

Unlike those, cropping needs to select an arbitrary sub-region interactively — not something a
single momentary button can express — so this reuses the codebase's existing "panel button starts a
gesture, Enter/Esc finish it" idiom (`LineTool`'s chain-commit, `MirrorRegionTool`'s region drag)
rather than inventing a new one:

- `ReferencePanel`'s new `Crop` button is a toggle (`crop_toggled(on: bool)`) — pressing it on
  activates the Reference tool (switching to it if some other tool/mode was active) and calls the
  new `ReferenceTool.start_crop()`; pressing it off again applies whatever's selected, same as
  Enter. `editor_shell._on_ref_crop_toggled` handles both directions; three sync points
  (`_refresh_tool_ui`, `GESTURE_CONFIRM`, `_on_escape`) call the new `ReferencePanel
  .set_crop_active()` so the button un-presses itself on Enter/Esc/tool-switch too, none of which
  the button itself initiates.
- `ReferenceTool` gained a crop sub-state (`_crop_mode`/`_crop_rect`): while active, `on_pressed`/
  `on_dragged`/`on_released` drag a selection rect instead of the live placement, reusing the exact
  same static corner/body-grab helpers (`_pick_grab`/`_resized_rect`) the normal move/resize path
  already had — clamped to the current placement (`_clamp_crop_rect`, new) since a crop can't extend
  past what's already shown. `confirm()` (Enter) maps the selection to pixel space and applies it as
  one undo step; `cancel()` (Esc) just discards it, no image data touched.
- `ReferenceImage` gained the actual pixel-trim logic: `crop_px_rect(cell_rect)` maps a cell-space
  selection to image-pixel space (clamped, floored at 1×1), `crop_to(px_rect)` rebuilds `png_b64`/
  `texture` from `Image.get_region`.
- `CanvasView` gained a crop-selection overlay (`set_crop_preview`/`clear_crop_preview`): dims the
  whole placement, then redraws just the selected sub-region of the texture at full opacity via
  `draw_texture_rect_region` so it reads as a live "here's what would remain" preview.
- `ToolController.reference_tool()` (new getter, mirrors `mirror_region_tool()`) lets the shell reach
  the live `ReferenceTool` instance to call `start_crop()`.

Full design folded into `.claude/docs/GRID_SCALE.md`'s existing "Related but separate: Reference
image" section (renamed to cover scale/move/crop together).

Gate: parse check clean · full suite green · EXE rebuilt.

---

## 2026-07-26 (2) — Add tool's single button + right-click picker split into 5 dedicated shape buttons

User asked to split the Add button (single `Btn.ADD`, glyph morphed to the active `ShapeTypes`
shape, right-click opened `ShapePickerPopup` to pick another) into one small button per shape, each
independently rebindable.

Followed the Gradient Linear/Radial pair's existing precedent for "N toolbar buttons, one
`ToolController.Id`": `ToolBar.Btn.ADD_SQUARE/ADD_TRIANGLE/ADD_DIAMOND/ADD_HEXAGON/ADD_OCTAGON`, all
mapped to `ToolController.Id.ADD` in `editor_shell._BTN_TO_TOOL`, disambiguated via a new
`_BTN_TO_SHAPE` table + `_add_btn_for_shape()` (mirrors `_gradient_btn_for_kind()`) for
`_current_btn()`. `_on_toolbar` calls `AddShapeTool.set_shape_type` before activating, same spot the
Gradient branch sets `_ctx.gradient_kind`. `ShortcutActions.TOOL_ADD` (single id, default `A`) became
5 ids — `TOOL_ADD_SQUARE` (kept default `A`) plus `TOOL_ADD_TRIANGLE/DIAMOND/HEXAGON/OCTAGON`
(default `W`/`Q`/`J`/`O` — otherwise-unused bare keys, picked only to satisfy
`shortcut_map_test.test_defaults_present_for_every_action`'s "every action has a non-empty default"
invariant; all freely rebindable via `ShortcutsDialog` like any other action).

`ToolBar._add_shape_btn()` (new) is `_add()`'s shape-button sibling: same `ToolButton`, but no fixed
`Glyph` icon or label text — the glyph is the `ShapeTypes` polygon itself (reusing
`ToolButton.set_shape_glyph`, previously only used for the old morphing-glyph trick), sized down and
laid out as two compact rows (3 + 2) so 5 fit where 1 used to. `ToolButton.custom_minimum_size`
override per row follows the existing Duplicate & Scale Snap/Free half-width row idiom exactly.

Removed outright, all now fully superseded: `ShapePickerPopup` (the file); `ToolBar
.add_options_requested` + `set_add_shape_glyph`; `ToolButton.secondary_pressed` (right-click
detection plumbing — had exactly one caller, the old Add button); `editor_shell._add_key`/
`_last_a_ms`/`_open_shape_picker`/`_on_shape_chosen`; `AddShapeTool.cycle_shape_type()`;
`ShapeTypes.ORDER`/`next()`. `AddShapeTool.set_shape_type` and the `shape_type_changed` →
`Settings.set_int(EDITOR_ADD_SHAPE, t)` persistence path are unchanged, just no longer also asked to
morph a single button's glyph.

Gate: parse check clean · full suite green · EXE rebuilt.

---

## 2026-07-26 — Two View-area buttons were missing rebindable shortcuts: Tile Grid toggle, Center View

Audit: every `ToolBar`/`ViewOptionsPanel` button should have a `ShortcutActions` entry (the
established pattern since 2026-07-18 (24)'s ALT+1/2/5 View Options shortcuts). Found two gaps, both
buttons added *after* that pass landed, on the same day (2026-07-19 (33)): `ViewOptionsPanel
.Option.TILE_GRID` and `ToolBar`'s "Center View" button — neither ever got a `ShortcutActions` id.
(`Option.GRID` staying mouse-only is a separate, already-deliberate exception from 2026-07-18 (24) —
left untouched.)

Asked the user: Tile Grid got `VIEW_SHOW_TILE_GRID` (default Alt+T, following the existing
Alt+<related-key> pattern, T being the closest semantic match since Tile Grid has no toolbar-mode
key to borrow from); Center View got `VIEW_CENTER` (default `H`, previously unbound). Both wired
into `ShortcutActions.order()`/`defaults()`/`label()`/`category()` (View group) and
`editor_shell._build_dispatch()` (`VIEW_SHOW_TILE_GRID` reuses the existing `_toggle_view_pref`
path — `_toggle_view_pref`/`_current_view_pref`/`_on_view_option_toggled` already handled
`Option.TILE_GRID` from the 2026-07-19 move-in, so no shell logic changes needed beyond the dispatch
entry; `VIEW_CENTER` calls the existing `_on_center_view_pressed`). `ToolBar.refresh_keycaps()`
gained an explicit line to sync the Center View button's keycap badge (it sits outside
`BTN_ACTION`/`_buttons` on purpose — momentary, not part of the exclusive tool `ButtonGroup` — so
the existing loop couldn't reach it). Both rebindable via `ShortcutsDialog` for free, same
data-driven precedent as every prior shortcut addition.

Gate: parse check clean · full suite green (934/934) · EXE rebuilt.

---

## 2026-07-25 — Duplicate & Scale's Free mode places genuinely off-grid vertices

User reported the toolbar's Snap and Free buttons produced the same output. Root cause: both
ultimately rounded every new vertex to the integer grid (`TopologyOps._snap_positions`) — Snap
rounded each vertex independently, Free ("best_fit") rounded the whole shape as one unit anchored on
its center. Different rounding strategy, same "always lands on the grid" outcome, so the two were
indistinguishable on many shapes. Asked the user whether Free should genuinely place vertices
off-grid instead (vs. reusing Half-cell elevation, or leaving the current best-fit behavior as-is
and just documenting it) — they picked true fractional vertices.

This reverses the project's own "Vertices stay integer grid coords, always" rule, deliberately
chosen when Half-cell vertex snap was built specifically to avoid float vertex storage (see
`.claude/docs/HALF_CELL_VERTICES.md`). Reversing it now: `VertexStore` (`documents/vertex_store.gd`)
stores `Vector2` instead of `Vector2i`; `TopologyOps._snap_positions`'s Free path
(`free_placement == true`, param renamed from `best_fit` since "round the whole shape as a unit"
no longer describes it) returns the exact scaled position unrounded — no snapping at all — while the
Snap path is unchanged. Every other tool (EditTool drag, AddShapeTool, LineTool, pen-tool vertex
reuse) still only ever writes whole-integer positions; only Free-mode duplicates can be fractional.

Renamed `ToolContext.dup_scale_best_fit` -> `dup_scale_free` and
`DuplicateScaleTool.current_best_fit()` -> `current_free()` throughout (tool_context.gd,
tool_controller.gd, duplicate_scale_tool.gd, topology_ops.gd, and the affected tests) to match the
new semantics.

Mechanical fallout from the storage type change, mechanically widening `Vector2i` -> `Vector2`
wherever it touched a vertex position: `Picker.nearest_vertex`/`_point_in_face` (swapped
`GridSnapper.cell_to_screen` for the already-existing fractional-point `world_to_screen`);
`CanvasView`'s vertex/edge/face draw loops (same swap, `_cell_screen` -> `_world_screen`, ~9 sites)
plus `_fill_loop`/`set_fill_preview` retyped; `EditTool._orig_pos`/`_in_rect`; `editor_shell._nudge`'s
mirror-clamp `origs` array; `ClipboardOps.paste_selection` (was truncating a copied position via
`Vector2i(int(p[0]), int(p[1]))` — only mattered once fractional vertices existed to copy).

Mirror mode's axis/region math (`TopologyOps._mirror_cell`/`_in_region`/`_is_slave`/
`clamp_delta_to_master`) needed real (if small) logic changes, not just retyping: its
`>=`/`<=` region-containment comparisons degrade to float for free, but `clamp_delta_to_master`'s
`mini`/`maxi` bound math needed each bound wrapped in `floori`/`ceili` first, since the clamped drag
delta must stay an exact integer (dragging itself stays grid-only — out of scope) even when the
master origin it's bounding against is fractional. Left one known accepted tradeoff undone:
`mirror_of_vertex`'s self-mirror-on-axis test (`mp == p`, exact equality) can in a rare case fail to
recognize a fractional vertex as sitting exactly on the axis if it arrived there via Duplicate &
Scale's lossy division — worst case a redundant near-coincident extra vertex, not a crash; not worth
an epsilon rewrite of Mirror's deliberately-exact design for this edge case.

`SvgExporter` needed both a format-consistency pass (switched `_face_svg`/`_curved_face_svg`/
`_edge_svg` from ad-hoc `%d`-with-`int()` formatting to the file's own existing `_fmt_num`/
`_fmt_point` helpers, already used by gradients/curves) and one real bug fix: `_face_svg` was
truncating the grid coordinate to `int()` *before* multiplying by `px_per_cell`, not after — harmless
while every vertex was whole-integer, would have silently dropped a fractional vertex's sub-pixel
component entirely on export.

`AssetDocument.FORMAT_VERSION` bumped 26 -> 27 for the storage type widening. Unlike every prior
bump (all additive-key, `.get()`-default), this widens an *existing* key's value type — still zero
migration code needed (`float(5) == 5.0`, old integer JSON parses back identically), just flagged
explicitly in the version-history comment since it's a different flavor of change.

Added test coverage: `vertex_store_test.gd` fractional add/get_pos/JSON round-trip;
`topology_ops_test.gd` rewrote the Free-mode rounding test to assert exact fractional output instead
of center-anchored rounding, added a `clamp_delta_to_master` fractional-origin case and a
`mirror_across_axis` fractional-vertex regression (no crash); `duplicate_scale_tool_test.gd` added
Free-produces-fractional / Snap-stays-integer commit tests.

**Same-day follow-up**: user asked for defensive safety — a Free-mode shape's off-grid geometry
should never be edited afterward, only deleted. Added `TopologyOps.is_off_grid(p)`/
`vertex_is_off_grid`/`edge_is_off_grid` (pure predicates) and gated every geometric mutation in
`EditTool` on them: drag (`_begin_move_from_selection` bails to `IDLE` without populating
`_move_vertices`), Vertex-mode insert-on-press and right-click dissolve, Edge-mode right-click
insert, Curve-mode handle grab and right-click straighten, `cycle_curve_kind()`. Selection stays
unblocked (so delete still reaches it) and Paint/recolor is untouched (not a grid-alignment
concern). No new file — this is entirely `EditTool` + two `TopologyOps` predicates.

## 2026-07-24 — Lighting feature fully removed

Immediately after the SUN→"directional" rename/POINT-removal pass (below), the user asked to drop
the whole Lighting feature outright rather than keep a trimmed-down single-kind version. Removed
everything the 6-milestone feature (see the two entries below) and its follow-up UX fixes added:

**Deleted outright**: `documents/light_data.gd`, `documents/light_store.gd`,
`features/light_field.gd`, `features/light_tool.gd`, `features/light_edit_session.gd`,
`ui/light_edit_popup.gd`, `ui/lights_panel.gd`, `.claude/docs/LIGHTING.md`, and every
`tests/unit/light*_test.gd` file — no trimmed-down replacement.

**Stripped from shared files** (each already carried other, unrelated responsibilities, so edited
rather than deleted): `AssetDocument` lost the `lights: LightStore` field/JSON keys (`FORMAT_VERSION`
26 — an old file's `"lights"` key is now silently ignored, same treatment `mirror_region`'s own
removal got at v22); `editor_shell.gd` lost every light handler/wiring block (`_add_light`,
`_on_light_*`, the Lights dock section, the middle-click light-popup path, the Light toolbar
branch, `ToolContext.live_preview_requested`'s connection); `canvas_view.gd` lost
`_draw_light_handles`/`_draw_light_icon`/`_draw_arrowhead`, the `_LightOverlay` multiply-blend
overlay class and its debounce `Timer`, `pick_light_*`, `set_light_edit`/`set_light_selection`/
`set_pref_lights` and their getters (`set_document`'s `doc.changed` subscription reverted to its
pre-Lighting direct `connect(queue_redraw)` form); `picker.gd` lost `light_anchor`/
`nearest_light_anchor`/`nearest_light_handle`/`LightHandle`/`LIGHT_ARROW_LEN_CELLS`; `toolbar.gd`/
`tool_button.gd` lost `Btn.LIGHT`/`Glyph.LIGHT` and their draw case; `theme_provider.gd` lost
`COLOR_LIGHT_HANDLE`/`COLOR_LIGHT_SELECTED`; `tool_controller.gd`/`shortcut_actions.gd` lost
`Id.LIGHT`/`TOOL_LIGHT`/`VIEW_SHOW_LIGHTS`; `view_options_panel.gd` lost `Option.LIGHTS`;
`game_preview_renderer.gd`/`preview_panel.gd`/`preview_dock.gd` lost `light_texture`/`light_tex`
threading through the `rendered` signal and the Crisp-mode shader's `light_tex` uniform;
`atlas_export_coordinator.gd` lost its `LightField.apply_to_color_image` bake step;
`face_boundary_sampler.gd` lost `layer_ids()` (it existed solely for the light `target_layer` test —
nothing else used it); `topology_ops.gd`'s `delete_layer` lost its dangling-`target_layer` revert
loop; `tool_context.gd` lost the `live_preview_requested` signal (`LightTool.on_dragged` was its only
emitter).

Every touched test file was updated in place rather than deleted (dropping only the light-specific
cases: `asset_document_test.gd`, `canvas_view_test.gd`, `picker_test.gd`, `topology_ops_test.gd`,
`tool_context_test.gd`, `tool_controller_test.gd`, `toolbar_test.gd`, `view_options_panel_test.gd`,
`game_preview_renderer_test.gd`, `preview_panel_test.gd`, `preview_dock_test.gd`,
`face_boundary_sampler_test.gd`) — every `renderer.rendered.connect(...)` lambda in
`game_preview_renderer_test.gd` also needed its trailing `light: ImageTexture` param dropped, since
Godot requires a connected callable's param count to match what the signal now actually emits.
Orphaned `.uid` sidecar files for every deleted script were removed too. Full suite: 999 tests → a
smaller green suite post-removal, no regressions.

## 2026-07-24 — Lighting: renamed SUN to "directional", removed POINT lights entirely

User feedback after using the Lighting feature: the SUN kind was mislabeled ("you actually
implemented a directional light, not sunlight") and the POINT kind (positioned, inner/outer-radius
falloff) wasn't wanted at all — "we should only have the directional one." Rather than keep a
`LightData.Kind` enum with one live branch, removed `kind` entirely: every light is now directional,
so every POINT-only field/code path came out with it.

**Data**: `LightData` lost `kind`, `position`, `inner_radius`, `outer_radius` — down to
`id`/`name`/`enabled`/`color`/`intensity`/`shadow_weight`/`target_layer`/`direction`.
`LightStore.add()` lost its `kind` param, default naming is now `"Directional Light %d"`.

**Bake math**: `LightField` dropped the POINT falloff term and its outer-radius bounding-box edge
culling (`_candidate_edges`/`_segment_bbox_intersects_circle_bbox`, both point-only, deleted) — every
light now contributes uniformly wherever `target_layer` allows, same as SUN always did. Renamed
`SUN_SHADOW_RAY_SLACK_CELLS`/`SUN_EDGE_WARN_THRESHOLD` to drop the now-redundant `SUN_` prefix.

**Interaction**: `Picker.LightHandle` shrank to `{NONE, ROTATE}` (`MOVE`/`RESIZE_INNER`/
`RESIZE_OUTER` gone) — `light_anchor` is unconditionally the doc's content-bbox center now (it never
depended on a real per-light position, since only SUN's derived-anchor branch survives). `LightTool`
dropped its POINT move-on-select branch; selecting a light never starts a drag on its own anymore,
only grabbing the direction arrow does. `CanvasView._draw_light_icon` draws one shape (the ray-burst)
instead of branching; the inner/outer radius ring drawing is gone along with `ThemeProvider
.COLOR_LIGHT_RING_INNER`/`_OUTER`.

**UI**: deleted `ui/light_kind_picker_popup.gd` outright (no more kind to pick) along with
`ToolBar`'s right-click-for-kind wiring, `ToolButton.light_kind`/`set_light_kind_glyph`, and
`SettingsKeys.EDITOR_ADD_LIGHT_KIND`. `LightsPanel` collapsed its two "+ Add Sun"/"+ Add Point Light"
buttons into one "+ Add Light" (`add_requested` signal replaces `add_sun_requested`/
`add_point_requested`). `LightEditPopup` dropped its radius rows and the `is_point`-driven
row-visibility toggling — target-layer and direction rows are just always shown now.
`editor_shell._add_light` lost its `kind` param and POINT-seeding branch (content-bbox-centered
position/radius); the pending-kind-picker flag from the previous entry's Sun-placement fix is gone
along with the picker it was compensating for.

Every touched file's test suite was rewritten alongside it (`light_data_test.gd`,
`light_store_test.gd`, `light_field_test.gd`, `light_tool_test.gd`, `light_edit_popup_test.gd`,
`light_edit_session_test.gd`, `lights_panel_test.gd`, plus the light-touching cases in
`picker_test.gd`/`canvas_view_test.gd`/`asset_document_test.gd`/`topology_ops_test.gd`/
`game_preview_renderer_test.gd`) rather than deleted — occlusion/shadow-weight/target-layer coverage
carried over onto directional lights, only the POINT-specific falloff/radius-drag cases were dropped
outright as no-longer-applicable. `FORMAT_VERSION` stays 25 — old files with a `"kind"`/`"position"`/
`"inner_radius"`/`"outer_radius"` key on a light just have those keys ignored by `LightData
.from_json` now (same silent-drop precedent the FORMAT_VERSION 12-16 Variants removal already set),
no migration code needed.

---

## 2026-07-24 — Lighting UX fixes: toolbar-click placement, and live light/shadow on the main canvas

Two follow-ups after user testing of the Lighting feature (below), same day.

**Toolbar button now places a light, not just activates the tool.** The Light button previously
only activated `LightTool` — with zero lights in the doc and the Lights dock defaulting to
collapsed, clicking it appeared to do nothing. Clicking it (or pressing `K`) now also drops one new
light of the last-picked kind at the doc's content-bbox center, auto-selected and ready to drag,
*unless* the tool is already active (no duplicate on re-click) — `editor_shell._on_toolbar` gained
an early branch capturing `was_active` before switching. Right-click the button for a Sun/Point
picker (new `LightKindPickerPopup`, mirrors the Add button's existing `ShapePickerPopup` exactly);
`ToolButton`/`ToolBar` gained `set_light_kind_glyph` so the button's own icon morphs to match, same
pattern as the Add button's shape glyph. `_add_light` (the shared creation helper) lost its old
implicit tool-switch call to avoid a recursion once `_on_toolbar` started calling it directly — the
Lights-panel's own "+ Add" buttons now switch tools explicitly instead.

**Main canvas now shows the lit/shadowed result live, not just the Preview dock.** Reverses the
original "canvas stays lighting-free, only Preview dock/export show it" design — user feedback was
that a light visibly doing nothing where you're actually looking reads as broken, not "check another
dock." New `CanvasView._LightOverlay` (a second CanvasItem child with `CanvasItemMaterial
.BLEND_MODE_MUL`) redraws every face's shape a second time, UV-mapped into a debounce-rebaked
`LightField.bake_multiplier` texture (0.15s debounce off `doc.changed`, redrawn every frame the base
canvas redraws so pan/zoom stays in sync without re-baking). Full design/tradeoffs (faces-only for
v1, the multiply also tinting grid/vertices/handles since a child draws after its parent's whole
`_draw()`) in `.claude/docs/LIGHTING.md`'s new "Live canvas overlay" section.

Tests: `canvas_view_test.gd` gained rebake-dimension/bounds correctness, the MUL-blend material
assertion, debounce-not-immediate, and null-doc-safety cases. The toolbar/popup wiring lives in
`editor_shell.gd`/`ToolButton`/`ToolBar`'s visual glyph code, both already-accepted untested-by-design
categories in this codebase (no `editor_shell_test.gd`; `ToolButton`/`ShapePickerPopup` have no test
files either) — verified by the full suite staying green plus running the built EXE.

---

## 2026-07-24 — Lighting: authoring-time Sun/Point lights baked into the exported atlas

New feature, landed as six milestone commits. Full design/file-map in `.claude/docs/LIGHTING.md`;
summary here of what shipped and the key decisions made along the way (see that doc for the "why").

Not a game-runtime light — a document-level list of Sun (directional, uniform) and Point (positioned,
inner/outer-radius falloff, optional per-layer scoping via `target_layer`) lights, each with a
`shadow_weight` blending real per-texel occlusion shadows in. The combined falloff+shadow result is
multiplied directly into the exported atlas's existing color channel at export time — no new atlas
channel/page, no game-side shader changes, matching "never runs at game runtime" exactly.

Three explicit design decisions replaced the original ask's "paint into a linked layer how much
light affects" framing, confirmed with the user up front since research found no raster-paint
precedent anywhere in this codebase (everything paintable here is parametric — gradient stops,
node-graph recipes):

1. **Analytic radius/falloff handles, not a raster brush.** Draggable inner/outer radius rings
   (`LightTool`, on-canvas) instead of a freehand mask — reuses the `FaceGradient`-handle-drag idiom,
   no new brush/stroke/undo-per-stroke subsystem.
2. **True per-texel occlusion**, not a fake/uniform darken — `LightField._blocked` does a genuine
   segment-intersection raycast (`Geometry2D.segment_intersects_segment`) against the doc's own
   edges, the first raycast/occlusion code this codebase has ever had.
3. **"Paint into a linked layer" → `target_layer`** — a point light's contribution is masked to
   faces on one layer by id, reusing the existing layer-tag model rather than inventing a paintable
   layer type (`LayerStore` owns zero pixel data, by design, everywhere else in this codebase).

New files: `documents/light_data.gd`/`light_store.gd` (`AssetDocument.lights`, FORMAT_VERSION 25),
`features/light_field.gd` (the pure bake math — falloff blend + occlusion, sibling to `PolygonSdf`),
`features/light_tool.gd` + `features/light_edit_session.gd` (selection/drag + popup-driven live
preview/commit/cancel, mirrors `RecolorSession`/`GradientEditSession`), `ui/lights_panel.gd` +
`ui/light_edit_popup.gd` (dock + full property editor, one aggregate-Dictionary signal shape rather
than `ColorEditPopup`'s per-field style, since this popup has exactly one consumer).

- `main/atlas_export_coordinator.gd` gained a 3-line insertion (`LightField.apply_to_color_image`)
  between `PolygonSdf.bake_color` and packing — `AtlasPacker`/`AtlasWriter`/`AtlasManifest` (v4)
  untouched.
- `GamePreviewRenderer` bakes a third `light_texture` alongside `sdf_texture`/`color_texture` inside
  the existing `crisp_edges` branch; `CRISP_EDGE_SHADER_SRC` (Preview-dock-only) multiplies it in.
  The game-facing `CRISP_EDGE_ATLAS_SHADER_SRC` is untouched — lighting is already permanently baked
  into `color_img` by export time, so there's no separate light atlas to ship.
- New `ToolContext.live_preview_requested` signal — a cheap live-drag hook (calls only
  `_request_preview()`, skipping the shell's full `model_changed` refresh bundle) so dragging a
  light's handles shows the lit result in the Preview dock on the same 0.25s debounce every other
  live edit already rides. `LightTool.on_dragged` is the sole emitter for v1.
- Two real bugs caught by tests during the build, not by the tests being wrong: (1) `LightTool`'s
  first-draft local `enum{NONE,MOVE,...}` renumbered differently than `Picker.LightHandle`'s explicit
  values, so a returned handle silently matched the wrong `match` arm — fixed by having `LightTool`
  use `Picker.LightHandle` directly. (2) `LightField`'s multiplier image was baked into
  `FORMAT_RGBA8` (8-bit), which silently clamps/quantizes the >1.0 brighten headroom a bright light
  legitimately encodes — switched to `FORMAT_RGBAF`.
- v1 scope, disclosed not hidden: live lit preview requires Crisp mode on; shadows are a single
  hard line-of-sight test blended by `shadow_weight`, not multi-sample soft shadows; no light-count
  cap.

Tests: `light_data_test.gd`, `light_store_test.gd`, `light_field_test.gd` (the real math — falloff,
target_layer filtering, occlusion, shadow_weight blending, SUN vs POINT), `light_tool_test.gd`,
`light_edit_session_test.gd`, `light_edit_popup_test.gd`, `lights_panel_test.gd`, plus extensions to
`asset_document_test.gd`, `face_boundary_sampler_test.gd`, `topology_ops_test.gd` (a deleted
layer's dangling `target_layer` reverts to -1), `picker_test.gd`, `canvas_view_test.gd`,
`tool_controller_test.gd`, `toolbar_test.gd`, `tool_context_test.gd`, `game_preview_renderer_test.gd`,
`preview_panel_test.gd`, `preview_dock_test.gd`, `view_options_panel_test.gd`.

---

## 2026-07-24 — Universal copy & paste: shape selections + whole layers, same-doc duplicate or cross-asset paste

New `features/clipboard_ops.gd` (`ClipboardOps`) — Ctrl+C/Ctrl+V for shapes now, alongside the
existing per-layer Duplicate. `copy_selection`/`copy_layer` extract a fully self-contained JSON blob
(vertex positions + `EdgeData`/`FaceData`'s own `to_json()`, with `a`/`b`/`loop` remapped to a local
`0..N-1` index) — never a live doc reference, since only one `AssetDocument` is ever resident
(`editor_shell._doc`) and switching assets discards it. `paste_selection`/`paste_layer` mint entirely
fresh ids in the destination doc via a `vmap`, same idiom `TopologyOps.duplicate_layer` already uses.
`style`/`pattern_recipe` are game-wide library ids (`BorderStyleLibrary`/`TextureLibrary`), so they
resolve identically in any destination doc with zero remapping — only vertex/edge/face ids need it.

- `editor_shell._clipboard: Dictionary` holds the last copy, deliberately untouched by
  `_adopt_document` — survives an asset switch the same way `ToolContext.mirror_region` does, so
  copy → switch asset via the FileSystem dock → paste clones geometry across documents.
- New shortcut `ShortcutActions.SEL_COPY` (Ctrl+C, "Edit" category) — added to `_ARRANGE_MENU_ACTIONS`
  too, so Face/Shape mode's right-click canvas menu gets a free "Copy" entry.
- `REF_PASTE` (Ctrl+V) is now unified: `editor_shell._paste()` checks the internal clipboard first
  (`"selection"` → paste onto the destination doc's active layer, offset `+1,+1` cells so it's
  visibly distinct from the original and immediately draggable; `"kind":"layer"` → new layer, zero
  offset, matching `duplicate_layer`'s own no-offset convention) and only falls through to the
  pre-existing OS-image reference-paste (`_paste_reference`) when the internal clipboard is empty —
  no new keybind, no conflict.
- `LayersPanel` gained a "Copy Layer" context-menu item (`copy_requested(id)`) next to the existing
  "Duplicate Layer" — paste has no separate menu item, Ctrl+V is universal and auto-detects the
  clipboard's kind.
- Found and worked around a pre-existing gap while building this: `_on_layer_delete` cascades a
  layer's edges/faces without pruning `SelectionModel`, so a selection can go stale. `copy_selection`
  defensively skips any selected id the doc no longer has rather than assuming consistency.

Tests: `tests/unit/clipboard_ops_test.gd` (same-doc round trip, curve/style/gradient field survival,
stale-id skip, a genuine two-`AssetDocument` cross-doc paste, layer round trip at zero offset) +
`layers_panel_test.gd`'s new copy-context-menu test.

---

## 2026-07-23 (3) — Gradient brush simplified to always current-color→black; ColorBar loses gradient previews; Alt+G shortcut

Follow-up to (2). Three changes, all user-requested simplifications:

- **`ColorBar` no longer shows the Linear/Radial gradient preview swatches** it inherited from
  `ToolBar` — removed `_linear_preview`/`_radial_preview`/`set_gradient_preview` outright. The bar
  is flat-color-only now: current-color swatch + recent-colors history.
- **Gradient painting no longer has a remembered "template."** `PaintTool._paint_gradient` used to
  read stops from `ctx.gradient` (a live `FaceGradient` synced from whatever the user last touched
  on-canvas — `ToolContext.sync_gradient_template`, persisted via `SettingsKeys.UI_GRADIENT_TEMPLATE`,
  driving the now-removed preview swatches). It now always builds `[Stop(0.0, ctx.color), Stop(1.0,
  Color.BLACK)]` fresh on every paint — the exact color the color bar shows, fading to solid black.
  Manual on-canvas stop edits (drag/insert/remove/recolor) still work unchanged on that one face,
  they just no longer leak into what the *next* gradient paint starts from anywhere else — removed
  every `sync_gradient_template` call site (`PaintTool.on_released`'s STOP branch,
  `PaintTool.on_secondary`, `GradientEditSession.commit()`) along with the signal/method themselves.
  `ToolContext.gradient: FaceGradient` collapsed to `ToolContext.gradient_kind: int` — the one thing
  still worth remembering (Linear vs Radial, so GG/keyboard-jump still lands on whichever was last
  used) — persisted via a new, much smaller `SettingsKeys.UI_GRADIENT_KIND` (an int, not a
  Dictionary of a whole gradient).
- **New shortcut, Alt+G (`ShortcutActions.TOOL_CHANGE_COLOR`)** — opens the color bar's picker
  directly (`ColorBar.open_color_picker()`), same popup the middle-click-on-empty-space fallback
  already used.

Full design in `.claude/docs/GRADIENTS.md` (rewritten) and `.claude/docs/HAND_PAINTED_TEXTURES.md`
is unaffected (Pattern mode's own tinting was never part of the gradient template).

---

## 2026-07-23 (2) — Floating bottom color bar: consolidates Paint/Pattern/Gradient swatches + recent-colors history

New `ui/color_bar.gd` (`ColorBar`) — a floating overlay docked bottom-center in `_canvas_host`,
built the same `_init()`/`ThemeProvider.make_floating_panel_style()`/hand-computed-anchor way as
`ViewOptionsPanel` (`anchor_bottom_center()` mirrors `anchor_top_right()`). Replaces `ToolBar`'s old
per-row `ColorPickerButton`s (one beside Paint, one beside Texture/Pattern mode, added when Pattern
mode shipped, both mirroring the same `ctx.color`) and the Linear/Radial gradient preview swatches
with one consolidated bar: a single current-color swatch, a click-to-reselect recent-colors history
strip, and the relocated gradient previews. `ToolBar` itself goes back to being a plain column of
buttons with no swatches at all.

- **History push is driven by a new `PaintTool.painted(c: Color)` signal**, not the color picker's
  own `color_changed` (which fires on every live drag tick) — `PaintTool` emits it at the three
  places it actually commits a color to the model (flat face fill, pattern face fill, edge stroke),
  not from `_paint_gradient` (gradients are multi-stop, excluded from history by design).
  `push_history` dedupes by moving an existing entry to the front instead of duplicating it, caps at
  `ColorBar.MAX_HISTORY` (8), and persists via a new `SettingsKeys.UI_RECENT_COLORS`
  (`PackedStringArray`, hex, most-recent-first) using the already-existing `Settings
  .get_string_array`/`set_string_array`.
- **Real layout bug hit and fixed while building `anchor_bottom_center()`**: setting the
  `anchor_left`/`anchor_right`/`offset_left`/`offset_right` properties one at a time, then reading
  the live `size.x` property a second time mid-sequence to compute the second offset, picked up an
  already-drifted value (each anchor/offset property setter has a "preserve current on-screen
  position" side effect) — the two horizontal offsets ended up asymmetric around center instead of
  mirrored (a test caught it: expected the bar centered on a 400px-wide host, got it off-center by
  ~17-40px depending on the exact bug). Fixed by computing the target size into a local variable
  once and using only that local for every offset formula, never reading `size` again afterward.
- Also removed one now-redundant line: `editor_shell._on_color_changed` used to re-call
  `_toolbar.set_paint_color(c)` to mirror the OTHER swatch after either one was edited — with only
  one swatch left, that mirroring has nothing to do anymore.

---

## 2026-07-23 (1) — Hand-painted texture fill: node-graph pattern id-link, baked into export

New per-face fill option: link a face to a `TextureRecipe`'s node graph (the same authoring engine
Texturized colors uses) and paint it with any tint color, instead of that feature's implicit
marker-color match. Full design/rationale in the new `.claude/docs/HAND_PAINTED_TEXTURES.md`.

- **New `paint_color` node type** (`TextureNodeTypes`) so a graph can reference the face's own
  tint; `ShaderCodegen` declares the backing uniform unconditionally in all three shader entry
  points rather than adding a second codegen path.
- **`FaceData.pattern_recipe: int = -1`** — an explicit id-link (mirrors `EdgeData.style`'s shape),
  distinct from Texturized colors' implicit color-match. `CanvasView._draw_face_fill`'s priority:
  gradient, then the linked pattern (if any), then the marker-match fallback, then flat fill.
  `FaceStore.set_fill`/`set_gradient`/`set_pattern` keep the three mutually exclusive.
  `AssetDocument.FORMAT_VERSION` 23 → 24.
- **`TextureBaker`** now tints per bake — cache/pending keys widened from bare recipe id to
  `"<id>:<tint hex>"` so one recipe reused with many tints doesn't thrash a single cache entry.
- **Export baking is the real new piece**: `PolygonSdf.bake_color` gained optional
  `pattern_images`/`pattern_uv_scale` params so a linked face's real baked pattern lands in the
  shipped atlas `color_tex` instead of one flat swatch (closing that known gap specifically for
  this feature). `AtlasExportCoordinator` got its own separate `TextureBaker` instance (not the
  shell's live-editing one) and now needs to `await` GPU frames — which meant widening
  `Autosaver.flush()` to `await` its flush action (safe for the other two consumers; a project with
  no hand-painted-texture faces never actually suspends).
- New `PaintTool.PaintMode.PATTERN` (third mode alongside `FLAT`/`GRADIENT`, same shared-instance
  shape), `Btn.PATTERN` toolbar button (key `P`), and `TextureWorkspace.set_context` so a
  `TexturePanel` row click means "link this recipe" in Pattern mode vs. "pick this marker color" in
  Paint mode.

---

## 2026-07-22 (37) — Mirror region: even width, toolbar toggle-off clears it, Esc exempted

Three usability fixes to `MirrorRegionTool` (`features/mirror_region_tool.gd`), all user-reported:

- **Even width enforced.** The mirror midline is `_axis2/2` (`TopologyOps._axis2`); an odd
  `size.x` lands it on a half-cell (between two vertex columns) instead of a grid line/vertex
  column. Both the DRAW commit (`on_released`) and `_resized_region` now extend the region by 1
  cell on whichever side is actually moving (never the fixed anchor) whenever the result would be
  odd. Height is unconstrained — mirroring is left/right-only. The math in `TopologyOps` already
  tolerated either parity (integer-doubled axis, no float comparisons) — this is a UX constraint on
  the drawn rectangle, not a correctness fix.
- **Toolbar re-click now clears the region.** `Btn.MIRROR_REGION` used to be routed only through
  `_BTN_TO_TOOL` in `editor_shell._on_toolbar`, which unconditionally re-activated the tool even
  when already active — unlike the 5 edit-mode buttons (`_BTN_TO_MODE`), which toggle off on
  re-click. `MirrorRegionTool.on_secondary`'s clear body was factored into a new public
  `clear_region()` (same undo-tracked one-step clear); `_on_toolbar` now special-cases
  `Btn.MIRROR_REGION` when it's already active: calls `clear_region()` then `deactivate_all()`.
  Needed a new `ToolController.mirror_region_tool()` getter (parallel to `edit_tool()`/
  `paint_tool()`) for the shell to reach it.
- **Esc no longer deactivates the Mirror tool.** `_on_escape()`'s step 3 (`deactivate_all()` for
  whatever tool is active) now excludes `ToolController.Id.MIRROR_REGION`. Clearing the region is a
  real, undo-tracked document change (it un-gates the slave wipe/rebuild) — it should only happen
  via an explicit action (right-click, or the toolbar re-click above), not as a side effect of the
  same key every other tool uses to back out. Step 1 (`cancel_active()` — an in-progress drag ends
  in place) and step 2 (clear selection) are unaffected; only step 3 is exempted.

See `.claude/docs/MIRROR_MODE.md` for the updated standing-decision text.

---

## 2026-07-20 (36) — Mirror region stopped persisting; moved off AssetDocument onto ToolContext

User request: the Mirror mode region rectangle shouldn't ride along in the saved file/session. Since
`AssetDocument.snapshot()`/`restore()` are literally `to_json()`/`from_json()`, "persisted" meant disk
*and* undo/redo *and* the in-memory `AssetStore` (switching between open assets and back) all at
once — so the fix was moving `mirror_region` off `AssetDocument` entirely, onto `ToolContext` (which
already had a same-named field, previously just a cache refreshed from the doc every
`_sync_mirror_ui()`; it's now the actual store). `AssetDocument.mirror_active()` moved to
`ToolContext.mirror_active()` alongside it; `AssetDocument` no longer knows anything about mirroring.
`FORMAT_VERSION` 21 -> 22 (dropped from `to_json()`/`from_json()`, same "old key just never read
again" treatment as v20's `mirror_on` removal).

Explicitly decided *against* gating the live-mirroring effect (remirror/dimming/guide/pick-skip/drag-
clamp) by "Mirror tool currently selected" — considered first, since the region is now tool/session
state, but rejected: Mirror tool and Edit tool's Vertex/Curve modes are mutually exclusive (one active
tool at a time, same `ButtonGroup`), and `MirrorRegionTool` has no vertex-dragging of its own —
authoring master-side points always happens in Vertex/Curve mode. Gating the effect by "Mirror button
down" would silently turn off live mirroring the instant you switch to actually edit points, defeating
the feature's whole purpose. So the effect stays exactly as before (on whenever `ctx.mirror_region` is
non-degenerate, regardless of active tool) — only *persistence* changed, not runtime behavior.

Two accepted regressions, both confirmed with the user first:
- `SvgExporter`'s hand-drawn sketchy-wobble reflection for slave edges (`_sketchy_edge_svg`/
  `_ribbon_edge_svg`, both in `documents/svg_exporter.gd`) read `doc.mirror_region`/`doc
  .mirror_active()` directly and can run standalone/headless via Atlas Export, with no editor session
  — now that the region is gone from the document, a previously-mirrored slave edge's wobble can't be
  reflected at export/reload time anymore; it renders with its own independently-seeded wobble
  instead, same as an ordinary edge (the on-screen live view in `CanvasView` is unaffected — it reads
  its own pushed cache, which still has a session's live region to work with).
- A narrow undo edge case: undoing a region draw/resize/move reverts the resulting slave geometry
  (real doc data, still fully undo-tracked) but not `ctx.mirror_region` itself (not undo-tracked, by
  design) — so a *subsequent, unrelated* edit will silently re-trigger the wipe/rebuild using the
  still-active region, unless the user right-clicks to clear it first. `editor_shell._after_model_change()`
  gained a `reapply_mirror: bool = true` param specifically so `_undo()`/`_redo()` can skip the
  re-mirror pass (`_after_model_change(false)`) — without this, undoing a region draw would
  immediately resurrect the very slave geometry it just removed, since the region survives the undo.

`TopologyOps.elevate_half_cell` no longer doubles `mirror_region` (nothing left on `doc` to double);
`documents/asset_document.gd`, `features/tool_context.gd`, `features/mirror_region_tool.gd`,
`main/editor_shell.gd`, `features/topology_ops.gd`, `documents/svg_exporter.gd` all touched.
`features/edit_tool.gd`/`features/picker.gd`/`ui/canvas_view.gd` needed zero changes — they already
read `ctx.mirror_region` / a threaded parameter / the canvas's own pushed cache, never `doc
.mirror_region` directly.

## 2026-07-19 (35) — Half-cell vertex snap: toolbar toggle + Ctrl+Wheel shortcut

Follow-on from the atlas evaluation in (34): a discussion of whether sub-cell (0.5) vertex precision
was worth adding, and how. Full history and the "why integer doubling, not float storage" reasoning
now lives in `.claude/docs/HALF_CELL_VERTICES.md` — short version: decimal vertex storage was judged
too invasive (`VertexStore.find_at`'s exact equality, Mirror mode's integer-exact doubled-axis math,
a format bump), so the feature instead doubles a document's entire coordinate space exactly once,
opt-in, the first time the toggle is turned on for that document (`TopologyOps.elevate_half_cell` —
vertices, curve `cp1`/`cp2`, `mirror_region`, `tile_period` all ×2, `px_per_cell` halved to keep the
exported pixel size unchanged). After that, a half-cell position is just an ordinary odd integer —
`VertexStore`/`Picker`/Mirror math needed zero changes.

New per-doc `AssetDocument.vertex_elevated` (sticky, never reverts) bumped `FORMAT_VERSION` 20 -> 21.
New global/session `ToolContext.vertex_half_snap` (Settings-backed, mirrors `curve_snap`'s exact
shape) controls live drag-snap granularity. `EditTool._snap_cell` turned out to need almost no new
logic: the existing drag pipeline already rounds to the nearest whole *native* unit, so once a doc is
elevated that's already half-cell-fine for free — the only new behavior is coarsening back to the
nearest even integer when an elevated doc has the toggle off, so a drag can't accidentally leave a
stray half-cell vertex.

New toolbar toggle button ("½ Snap", next to Curve mode, `ui/toolbar.gd`/`ui/tool_button.gd`) — built
like the existing Center/gear buttons (independent of the exclusive Vertex/Edge/Face/Shape/Curve
`ButtonGroup`) but left as a real persistent toggle rather than a momentary action. Ctrl+Wheel
Up/Down (enable/disable, not a flip) confirmed impossible to route through `ShortcutActions`/
`ShortcutMap` (proven keyboard-`InputEventKey`-only end to end — `_unhandled_key_input` filters out
non-key events before the shortcut map is ever consulted, and its persistence codec is `Key`-enum-
only) — hand-wired directly in `CanvasView._handle_button` instead, mirroring the `f63f2ba`
scroll-to-resize precedent (a boolean-state gate ahead of the existing wheel/zoom branches).

## 2026-07-19 (34) — Atlas pages cropped to content instead of always the full page_size square

User evaluation of the atlas export pipeline surfaced a real waste: `AtlasWriter.compose_pages`
always allocated `Image.create(page_size, page_size, ...)` and wrote that full square PNG regardless
of how sparsely a page was actually filled — the default page size is 4096, so a project with only a
handful of small assets still shipped a full 4096×4096 PNG per page (SDF *and* color, two files).
Confirmed the two other parts of the same evaluation needed no change: per-asset bake dims already
come from `ExportBounds.compute(doc)` (content bbox, not a fixed canvas), and `AtlasPacker` already
shelf-packs tight — the fixed-size-page waste was purely at the write step. Fractional/sub-cell
vertex coordinates were also evaluated (real cost to VertexStore dedup/Mirror mode's integer-exact
axis math/GridSnapper UX for narrow payoff since curve handles already cover most "smoother than
grid" needs) and deliberately not pursued this round.

Added `AtlasWriter.trim_pages(pages, placements, padding)` — crops each composed page to the union
of its own placements' rects (grown by the padding gutter, clamped to the page), leaving
`compose_pages` itself untouched so its existing tests didn't need to change. `AtlasExportCoordinator
.run_export` calls it on both `sdf_pages` and `color_pages` right before `write_pages` — since both
are always composed from the identical `packed.placements` (the existing "can't drift" invariant),
trimming each set independently from the same placements still produces identically-sized pages for
both, no new alignment risk. `page_size` now means only "the cap `AtlasPacker.pack()` used to decide
page splits," not the shipped pixel size.

`atlas_manifest.json` bumped v3 -> v4: added a `page_dims` array (one `{"w","h"}` per page, the real
post-crop size) since a UV lookup needs to normalize by each page's actual dimensions now, not the
nominal `page_size` (a cropped page can be smaller, and different pages can end up different sizes).
Updated the recommended MultiMesh2D "Atlas lookup" recipe in `.claude/docs/PREVIEW_CRISP_EDGES.md`
accordingly, plus `.claude/docs/ATLAS_EXPORT.md` and `CLAUDE.md`'s own manifest-shape mentions.
`tools/export_game_assets.gd` (the standalone one-shot exporter script, mirrors the coordinator's own
steps rather than calling it) needed the same trim + `page_dims` wiring to keep working against the
new `AtlasWriter`/`AtlasManifest` signatures.

## 2026-07-19 (33) — Center View button, content-bbox doc framing, Tile Grid moved to View Options

Three related requests: a manual "recenter the camera" action, freeform docs opening centered on
their actual artwork instead of world origin, and moving the Tile Grid toggle out of the main
toolbar into `ViewOptionsPanel` (now that panel exists specifically for visual-only view prefs).

**Unified camera-centering on `ExportBounds.compute(doc)`.** Confirmed `ExportBounds` already
returns exactly `Rect2i(0,0,tile_period,tile_period)` for a bounded doc — mathematically identical
to what `center_pan`/`fit_to_available` already centered on — so no change was needed there. Added
`CanvasView._pan_to_bounds_center(host_size, bounds)` (shared helper) and a new public
`center_on_content(host_size)` (pan-only, zoom untouched — the manual button's target). Changed
`frame_default_view`'s freeform branch from `_pan = host_size * 0.5` (world origin) to the same
bounds-centering helper, so every doc-adopt (`_refresh_for_document`, already calling
`frame_default_view` on every open/new/switch) now frames on the artwork itself.

**New "Center View" toolbar button** (`ui/toolbar.gd`) — a momentary (non-toggling) `ToolButton`
in the slot vacated by Tile Grid, new `ToolButton.Glyph.CENTER_VIEW` (four inward corner brackets +
center dot), `center_view_pressed` signal wired to `editor_shell._on_center_view_pressed` ->
`_canvas.center_on_content(_canvas_host.size)`.

**Tile Grid moved from `ToolBar` to `ViewOptionsPanel`** as a 5th `Option.TILE_GRID` toggle. Its
right-click-for-scale-popup gesture (`TileGridScalePopup`) is preserved via a new
`tile_grid_scale_requested` signal — `ViewOptionsPanel`'s toggle buttons are plain `Button`s (not
`ToolButton`, which has a built-in `secondary_pressed`), so the right-click is detected directly via
`gui_input`. Gave it a distinct glyph (2x2 array of separated small squares) rather than reusing
`ToolButton.Glyph.TILE_GRID`'s square+crosshair verbatim — that would have looked like a near-twin of
`Option.GRID`'s own existing square+crosshair icon sitting right next to it. `ToolBar.Btn`/
`_buttons` never included Tile Grid (it was already a bespoke standalone button outside the
exclusive-tool `ButtonGroup`), so the move didn't touch tool-switching logic at all.
`ToolButton.Glyph.TILE_GRID`'s enum member + draw case were left in place as dead code, same
precedent as the already-orphaned `Glyph.RESIZE`.

## 2026-07-19 (32) — Fixed frozen rectangle guide + laggy region resize/move

User report: resizing the Mirror region was noticeably delayed, and the rectangle didn't visibly
track the drag at all. Two separate, real bugs, both in `MirrorRegionTool._apply_live()`:

1. **Frozen guide** — `CanvasView._draw_mirror_region()`/`_draw_mirror_region_handles()` draw from
   `CanvasView`'s own cached `_mirror_region`, not `doc.mirror_region` directly. That cache is
   normally refreshed by `editor_shell._sync_mirror_ui()`, itself only called from
   `_after_model_change()` — which only fires on `ctx.model_changed`, i.e. `end_change()`, not the
   mid-drag `emit_live_change()`. So every resize/move tick updated the document's region correctly
   but never told the canvas — the guide + handles sat frozen at the pre-drag position for the whole
   gesture, only snapping to the real position on release. Fix: `_apply_live()` now also calls
   `ctx.canvas.set_mirror_region(...)` directly on every tick.

2. **Lag** — traced to `TopologyOps.mirror_across_axis` (called every motion event via
   `ctx.emit_live_change()`, same as any live drag) doing a full wipe+rebuild of the region's slave
   geometry, and its underlying store queries (`VertexStore.find_at`, `EdgeStore.using_vertex`/
   `find_between`, `FaceStore.using_vertex`) all being O(n) linear scans with no reverse index —
   effectively O(n²)-ish work per motion event on a document with real geometry. Pre-existing in the
   stores (same cost applies to any live-mirror vertex drag), just newly stressed hard by a gesture
   whose bounds can flip classification for a big chunk of the document every frame. Presented two
   fix options: add real O(1) indices to the stores (bigger, fixes it project-wide) or stop
   recomputing mirror geometry live during resize/move specifically (smaller, lower-risk). User chose
   the latter. `_apply_live()` no longer calls `emit_live_change()` at all — only the cheap parts
   stay live (rect guide/handles, and every existing entity's slave/master dimming, since
   `view_is_slave` reads the same now-live-updated canvas cache); the actual slave-geometry
   wipe+rebuild runs once, on release, through the normal `end_change()` path. Trade-off: slave
   geometry doesn't visibly grow/shrink/move mid-drag anymore, only the guide + dimming preview does
   — accepted explicitly. The store-indexing fix stays a candidate follow-up if live-mirror
   performance becomes a problem for ordinary vertex drags too, see `TODO.md`.

## 2026-07-19 (31) — Merged the two Mirror toolbar buttons into one; dropped the on/off flag

User feedback on (29)/(30): two separate Mirror controls (a persistent on/off toggle, key `M`; a
"Region" draw/resize/move tool, key `Shift+M`) were redundant. Asked which of the two visual truths
("mirror enforcing" vs "region tool active") should survive in a merged single button, and whether
to keep the "pause without losing the region" capability — both answered with the simpler option:
the single button behaves exactly like the old Region tool (joins the same exclusive `ButtonGroup`
as Vertex/Edge/Face/Shape/Curve), and there's no separate on/off flag anymore at all — mirroring is
on exactly when `AssetDocument.mirror_region` is a valid (non-degenerate) rectangle.

`AssetDocument.mirror_on: bool` is deleted outright — not deprecated, not kept for back-compat, per
the repo's own no-shims rule. `mirror_active()` collapses to `TopologyOps.is_region_valid
(mirror_region)`. `MirrorRegionTool`'s DRAW-commit no longer writes a flag (also gained
`ctx.selection.clear()` before the symmetrize, moved over from the old `editor_shell._set_mirror`'s
on-branch — it wipes/regenerates slave-side ids, so stale selected ids need clearing right when a
region first goes live); its right-click clear no longer writes a flag either — clearing the region
alone already turns `mirror_active()` false. `editor_shell._toggle_mirror`/`_set_mirror` are deleted
entirely, along with last entry's "redirect into the Region tool" hack (structurally unnecessary now
— the single button always *is* the region tool, nothing to redirect from).
`ui/toolbar.gd`'s `_mirror_btn`/`mirror_toggled`/`set_mirror_active` are gone; the surviving
`Btn.MIRROR_REGION` button switches its glyph back to `ToolButton.Glyph.MIRROR` (more recognizable
than the generic `RESIZE` frame icon now that it's the only mirror control) and its key from
`Shift+M` to plain `M` (freed by `ShortcutActions.VIEW_MIRROR`'s removal). `AssetDocument
.FORMAT_VERSION` → 20.

## 2026-07-19 (30) — Edit-tool mode buttons now toggle off; app boots with no tool active

Follow-up to (29): user reported the new Mirror region tool "did nothing" on drop. Root cause was
UX, not the mirror logic — clicking the plain Mirror on/off toggle before ever drawing a region
just flipped a flag with no visible effect, and the Vertex/Edge/Face/Shape/Curve mode buttons had no
"off" state to contrast against, so it wasn't obvious a *separate* Region tool needed picking first.

Two rounds of fixes. First round (still (29)'s commit): `editor_shell._set_mirror(on)` now redirects
into the Region tool when no region exists yet instead of silently no-opping; `MirrorRegionTool`
gained real cursor feedback (crosshair/resize/move `Control.CursorShape`s via `on_hover` +
`on_pressed`) and its own magenta-tinted draw-preview (`CanvasView.set_mirror_region_preview`,
twin of `set_select_box` but visually distinct) instead of reusing the plain blue selection box.

Second round (this entry), from direct user feedback: make "no tool active" a properly supported,
discoverable state so it's obvious when editing is on vs off, and make it mutually exclusive with
the Region tool. `editor_shell._setup_tools()` now calls `ToolController.deactivate_all()` right
after construction — the app boots with nothing active (canvas is pan/zoom-only until a mode is
picked), replacing the old hardcoded `ToolBar._ready()` call to `set_active(Btn.VERTEX)` (removed
outright; `_refresh_tool_ui()`, which already existed and already handled `active_id() == -1` via
`ToolBar.clear_active()`, is now the only place the toolbar's pressed state comes from).
`editor_shell._on_toolbar` special-cases the 5 mode buttons: re-clicking the currently-active one
now calls `deactivate_all()` instead of re-affirming the same mode — every other toolbar button
(Add/Reference/Line/Paint/Gradient/Region) deliberately keeps the old "always activate" behavior, so
scope stayed narrow to what was asked. The Region tool and the 5 mode buttons turned out to already
be mutually exclusive for free (same `ButtonGroup`, same `ToolController._active`) — no extra wiring
needed there.

Tracing the off-state through surfaced a real, pre-existing latent bug: `ToolController
.set_edit_mode` unconditionally called `_active.deactivate()` when switching into a mode, which
crashes if `_active` is `null` — reachable before this change too (Esc's third-priority "return to
no tool" step already called `deactivate_all()`), just rarely hit in practice since most post-Esc
actions happened to route through the already-null-safe `set_active` instead. Now null-guarded. New
`tests/unit/tool_controller_test.gd` covers this transition plus the Region/mode exclusivity.

## 2026-07-19 (29) — Mirror mode reworked: fixed whole-canvas axis -> user-drawn region

Replaced Mirror mode's original design — a single fixed vertical axis at world x=0, mirroring the
*entire* infinite canvas — with a flexible, user-placed rectangle: `AssetDocument.mirror_region:
Rect2i` (grid cells, empty = undrawn), drawn/resized/moved anywhere via a new `MirrorRegionTool`
(toolbar `Btn.MIRROR_REGION`, key `Shift+M`, glyph reuses the previously-orphaned
`ToolButton.Glyph.RESIZE`). Only geometry **fully inside** the region participates — its left half is
master, its right half is slave (wiped + regenerated); geometry entirely outside, or an edge/face
straddling the region's own boundary (not just the midline), is left alone. `mirror_on: bool` stays
orthogonal to the region (pausing enforcement doesn't lose the drawn rectangle); `mirror_active()`
(`mirror_on AND is_region_valid(mirror_region)`) is the new *effective* flag every consumer reads.

`TopologyOps.mirror_across_axis`/`_is_slave`/`is_slave_vertex`/`_edge`/`_face`/
`clamp_delta_to_master` all swapped their bare `axis: int` param for a `Rect2i region` (kept
`axis_vertical: bool`, still orientation-agnostic and tested both ways, though every real caller now
passes `true` — region-mirroring is left/right only). Reflection stays integer-exact at any region
position/parity via a doubled-axis trick (`2*position + size` is always an integer, so the true
midline can land on a half-cell without ever needing float comparisons for membership/reflection —
only the on-canvas guide line uses the float value, purely cosmetic). `clamp_delta_to_master` became
genuinely 2D: a master vertex is now also bounded by the region's own Y-range and outer X edge, not
just capped at the midline.

Three non-obvious correctness fixes fell out of tracing "straddling geometry is left alone" through
the shared-vertex model, none of them visible from the literal requirement alone:
1. **Dangling-reference guard** — a slave-classified vertex still referenced by a surviving
   (region-straddling) edge/face must not be wiped, even though it's otherwise eligible.
2. **Lazy mirror-vertex creation** — building the master→mirror vertex map eagerly for every
   in-region vertex (as the old algorithm did, safely, since nothing could ever "straddle" an
   infinite axis) created a stray, unreferenced mirror point for a vertex whose only edge is a
   straddling one that itself never gets mirrored. Fixed by memoizing mirror lookups in a closure
   and only calling it from the edge/face loops that already passed the "fully inside" test, plus a
   separate pass for genuinely isolated (no edge, no face) in-region vertices.
3. **Stale `mirror_of` after a resize** — impossible under the old fixed axis (it never moved): a
   former slave edge can fall outside a shrunk/moved region and survive (no longer fully slave) while
   still carrying its old link. `mirror_across_axis` now clears every surviving edge's `mirror_of`
   before regenerating each pass.

Also found and fixed during this pass: `documents/svg_exporter.gd`'s `_sketchy_edge_svg` and
`_ribbon_edge_svg` each independently hardcoded `var axis := 0.0` for the slave-wobble reflection —
never caught before because every existing test's region happened to be anchored at x=0. Both now
compute the real region midline; a new svg_exporter_test.gd regression uses a non-origin-anchored
region specifically so this can't silently regress again.

`Picker`'s five entry points, `EditTool`'s clamp + four box-select filters, and `ToolContext
.mirror_axis` (`int`, -1 off) all swapped to `Rect2i` (`ToolContext.mirror_region`, empty = off).
`ToolContext.emit_live_change()` was changed to read `doc.mirror_on`/`doc.mirror_region` directly
instead of the cached `mirror_region` field — the cache only refreshes on `_after_model_change`
(doesn't fire mid-drag), so a live region resize/move would otherwise re-mirror against stale
pre-drag bounds; no precedent for this hazard existed under the old never-moving axis.
`CanvasView._draw_mirror_axis` (full-viewport line) became `_draw_mirror_region` (a true bounded
rectangle outline + midline clipped to it) plus a new `_draw_mirror_region_handles` (8 resize
handles, shown while `MirrorRegionTool` is active). `editor_shell._mirror_axis_cell()` (hardcoded
`return 0`) is gone outright — there's no fixed axis left to return.

`AssetDocument.FORMAT_VERSION` → 19. **No migration of old `mirror_on:true` files to a derived
region** — checked the real asset store and found a document with `mirror_on:true` whose vertices
span x∈[1,31], so nothing would have qualified as "master" under the axis that file was actually
saved against; any auto-derived region would've been guesswork (same failure pattern that got the
`canvas_cells`→`tile_period` migration reversed same-day, see (18) below). Old files load with an
empty region regardless of their saved `mirror_on` value; `mirror_active()` being false neutralizes
the cosmetic quirk of a stale-looking toggle.

## 2026-07-19 (28) — Single-file asset store: retired one-.svgart-file-per-asset

Second half of the same conversation that shipped (27) — user's follow-up premise: separate `.svgart`
files per asset don't earn their keep either, given assets are already edited one at a time through
the FileSystem dock rather than as loose OS files. Explicitly scoped to **storage format only** after
discussion: each asset stays a fully independent drawing, no shared palette, no composite/glued
geometry — deliberately narrower than "Variants" (multi-canvas-per-file + shared palette + composite
outputs), tried and reverted the same week (DEVLOG 2026-07-18, entries around (18)-(21)) specifically
because merged/shared geometry across assets was the wrong model. This ships anyway because it's a
different axis entirely: *where the bytes live on disk*, not *what an asset is allowed to reference*.

New: `features/asset_store.gd` (`AssetStore`) — in-memory `Dictionary[String, Dictionary]` keyed by a
virtual `/`-separated path with no extension (`"props/chair"`), each entry a raw
`AssetDocument.to_json()` blob. No folder is ever its own entry — purely derived from `/` prefixes
shared by the keys underneath, via `list_tree` (same `{path,name,is_dir,depth,has_children}` row
shape `ProjectBrowser.list_tree` used, so `FileSystemPanel` needed almost no changes beyond its
`refresh()` signature). `rename`/`delete` take either a real key or a folder prefix (bulk). Both guard
against a rename creating a key that's simultaneously a plain asset *and* (via another key's prefix)
a folder — a real ambiguity in a from-scratch derived-tree model, caught and rejected as a conflict
just like a straight name collision (`has_folder`, exercised in `asset_store_test.gd`).
`documents/asset_store_io.gd` (`AssetStoreIO`) is the file-IO half, mirroring `DocumentIO`'s
save/open shape — one JSON container `{format_version, assets}`, `.svgartdb` extension,
`SettingsKeys.DEFAULT_STORE_PATH`.

`ProjectBrowser` and its test are deleted outright — fully superseded, no dual-path left anywhere.
`DocumentIO` is **not** retired: every store entry is still exactly the JSON shape a lone `.svgart`
file always was, and `DocumentIO` is still used by two things — the one-time migration tool
(`tools/migrate_projects_to_store.gd`, a headless `--script`, mirrors `tools/export_game_assets.gd`'s
self-contained style rather than depending on `ProjectBrowser`; non-destructive, leaves original files
on disk, and skips any key already present in the store so it's safe to re-run) — and "Save a copy"
(below).

`editor_shell.gd`: `_store: AssetStore` loads once at boot (`_load_store`, a missing file is a valid
empty first-run state). `_current_path` renamed `_current_key` throughout — a virtual key, not a real
path. `_write_current` (the doc `Autosaver`'s flush action) now serializes the active doc into the
store and writes the *whole store* via `AssetStoreIO.save`, instead of one `DocumentIO.save` per
file. `_do_open`/`_adopt_document` no longer read a separate file from disk on switch — the incoming
asset is already resident in memory; only a genuinely dirty outgoing doc still triggers the normal
debounced disk write. `_atlas_export.run_export` now takes the `AssetStore` directly instead of a
projects-dir path, materializing each key fresh (same "never touches the shell's own active doc"
guarantee as before, just from memory instead of `DocumentIO.open`).

Two file actions got renamed rather than deleted, since their old shape (pick an arbitrary external
path via `FileDialog`) stopped meaning what it used to the moment identity became a store key instead
of a path: **"Save As" → "Save a copy"** (`Ctrl+Shift+S` unchanged) — exports the active asset to an
arbitrary external `.svgart` file via `DocumentIO.save`, but no longer rebases `_current_key` or
renames anything; renaming the active asset is the FileSystem dock's job now (inline rename on its
row, same as any other entry). **"Open" → "Import .svgart file…"** (`Ctrl+O` unchanged) — imports an
arbitrary external `.svgart` file as a brand-new store entry via `DocumentIO.open`, for pulling in a
stray file (e.g. one produced by "Save a copy", or sent by someone else); there's nothing left to
"browse to" for opening an *existing* asset, since every resident one already shows in the dock.
"Show in Explorer" is gone from the dock's context menu — no more per-asset file to reveal.

One real operational consequence, called out explicitly rather than papered over: existing assets
(`tree.svgart`, `rock.svgart`, `terrain.svgart`, etc.) are invisible to the live app the moment this
ships, until the migration tool is actually run once against the pre-existing `projects/` dir — ran
it as part of this same change (see gate below), non-destructively, so the originals are still on
disk as a backup.

Updated: `CLAUDE.md` (new "Single-file asset store" standing decision, Architecture map's
`features/`/`documents/` entries, the top-of-file project blurb — also fixed its already-stale "SVG
export" claim while in there, see (27)), `.claude/docs/ATLAS_EXPORT.md` (asset-store-sourced
iteration instead of projects-dir enumeration). New tests: `asset_store_test.gd`,
`asset_store_io_test.gd`. Deleted: `project_browser_test.gd`.

Gate: parse check clean · full suite green · migration tool run against the real projects dir · EXE
rebuilt.

---

## 2026-07-18 (27) — Autonomous atlas export: killed the manual "Export" dialog

User's premise: manually re-opening the Atlas Export dialog and re-picking files every time an asset
changes doesn't earn its keep — the target dir is already a fixed, user-chosen location (stronghold's
`assets/atlas`), so export should just happen automatically alongside autosave, same as the document
itself already does. Explicitly scoped down from a larger ask (a shared single-file asset store
across the whole editor) to just this piece — see the conversation this shipped from for the fuller
discussion; the storage-format change is deliberately a separate, later piece of work, not bundled in.

`ui/atlas_export_dialog.gd` (`AtlasExportDialog` — file checklist + page-size/target-dir footer) is
deleted outright. `main/atlas_export_coordinator.gd`'s `_on_export_requested(paths, page_size,
target_dir)` became `run_export(projects_dir) -> bool` — no selection argument, it always bakes every
`.svgart` under the projects dir (`ProjectBrowser.list_all_files`), reading `page_size`/`target_dir`
straight from `Settings` instead of a dialog's emitted values, and returning success/failure instead
of firing a completion signal nobody was listening for anymore.

`editor_shell.gd` gained a second debounced `Autosaver`, `_export_saver` (`AUTO_EXPORT_DELAY_SEC =
2.5s`, vs. the document's own `AUTOSAVE_DELAY_SEC = 1.0s` — baking+packing+PNG-encoding every asset
is heavier than a JSON write, so it gets a longer idle window before firing). A new `_mark_dirty()`
helper marks both savers together and replaced every existing `_doc_saver.mark_dirty()` call site, so
every edit that used to only autosave now also queues a re-export. `_export_saver`'s flush action,
`_run_auto_export()`, calls `AtlasExportCoordinator.run_export()` and pushes the result onto a new
`StatusBar.set_export_status(ok)` indicator — the only place a failure (unwritable/unmounted target
dir) surfaces now that there's no dialog to watch. `NOTIFICATION_WM_CLOSE_REQUEST` flushes it
alongside the doc/library savers so a pending bake isn't lost on quit.

The toolbar's "Export →" button and the gear menu's "Atlas Export…" item are both gone —
`ShortcutActions.FILE_EXPORT` (Ctrl+E, relabeled "Export now") now force-flushes `_export_saver`
immediately instead of opening anything, mirroring the existing Ctrl+S/`_save()` forced-flush
pattern for the document.

One real gap surfaced while wiring this up: `SettingsDialog`'s existing "Export target dir" field
turned out to write a *different*, already-dead setting (`SECTION_EXPORT/EXPORT_TARGET_DIR`, a
leftover from the pre-atlas flat-SVG-export era) than the one Atlas Export actually reads
(`SECTION_ATLAS/ATLAS_TARGET_DIR`) — the real atlas target dir had *no* Settings-dialog exposure at
all before this, only ever set via the now-deleted `AtlasExportDialog`'s own footer. Fixed by
repointing `SettingsDialog`'s field at the atlas keys and deleting the dead `EXPORT_TARGET_DIR`/
`DEFAULT_TARGET_DIR` constants outright; added a matching atlas page-size field (previously
dialog-only) right next to it.

Updated: `.claude/docs/ATLAS_EXPORT.md` and `PREVIEW_CRISP_EDGES.md` (both describe the autonomous
flow now, no more dialog); `tests/unit/toolbar_test.gd` (dropped the dead
`atlas_export_requested`/`MoreMenu.ATLAS_EXPORT` test); `tests/unit/settings_dialog_test.gd` (new
`page_size_changed` coverage, `open()`'s new arg).

Gate: parse check clean · full suite green · EXE rebuilt.

---

## 2026-07-18 (26) — Fix: legacy `canvas_cells` migration left nearly every reopened asset bounded

Follow-up to (25), reported same session: reopening `tree.svgart` (an ordinary sprite, not a tile
asset) rendered its canvas bounded at 24×24 instead of infinite. Cause: (25)'s migration fallback
(`tile_period ?? canvas_cells ?? 0`) preserved every pre-existing file's old `canvas_cells` value as
its `tile_period` — but virtually every old file *had* a `canvas_cells` (it was the only option
before this change), whether or not it was ever meant as a genuine seamless-tile period. That left
nearly every reopened legacy asset silently stuck bounded, defeating the whole point of going
infinite.

Fix: dropped the migration entirely. `AssetDocument.from_json` now always defaults `tile_period` to
`0` unless an explicit `tile_period` key is present (`documents/asset_document.gd`) — every
pre-existing file, including the real seamless-tile assets (`terrain.svgart`/`terrain_dirt.svgart`/
`grass.svgart`), reopens freeform now. A genuine tile asset needs its period re-declared once via
`SettingsDialog`'s "Tile period" row — a one-time manual step for the 2-3 files that actually need
it, traded against every other asset (tree/rock/drafts/etc.) working correctly by default. Updated
`asset_document_test.gd` (`test_legacy_canvas_cells_migrates_to_tile_period` →
`test_legacy_canvas_cells_key_is_ignored_defaults_freeform`, asserting freeform now; the
multi-canvas-flatten test's `tile_period` expectation dropped from 16 to 0 for the same reason).

Gate: parse check clean · full suite green · EXE rebuilt.

---

## 2026-07-18 (25) — Infinite canvas: retired the fixed `canvas_cells` size, export auto-sizes from geometry

User's premise: the Atlas/SDF export technique reconstructs crisp output at any resolution from the
real vector geometry, so a pre-declared fixed canvas size no longer earns its keep for ordinary
sprites — remove the toolbar's manual canvas-size control and make the canvas a true infinite grid,
auto-computing the exported asset's pixel size from its actual vertices/curves at export time.

One real exception surfaced during design: floor/wall tile assets (`terrain.svgart`,
`grass.svgart`, etc.) rely on an exact, known repeat period for the Tile Grid seamless-wrap ghost
preview and in-game tile alignment — that can't be derived from geometry after the fact. Resolved
via two clarifying questions to the user: Mirror mode's axis becomes permanently fixed at world
x=0 (was `canvas_cells / 2`); tileable assets get a small per-doc opt-in, `tile_period: int` (0 =
freeform/infinite, the new default; >0 = fixed exact period, behaving byte-identical to the old
fixed-canvas model) — this field *replaces* `canvas_cells` on `AssetDocument` rather than sitting
alongside it.

**New pure class** `features/export_bounds.gd` (`ExportBounds`) is the one place "what region does
this doc export as" gets answered: `compute(doc)` short-circuits to `Rect2i(0,0,tile_period,
tile_period)` when `tile_period > 0`; otherwise walks every vertex plus extra samples along each
curved edge (`EdgeData.sample`, catching bow overshoot past the straight vertex hull), padded by
half the doc's widest edge stroke width (converted px→cells) plus a flat slack margin, then rounded
outward to whole cells — producing a `Rect2i` with a possibly non-zero/negative origin and a
possibly non-square size. `translate()` shifts `FaceBoundarySampler` polygon output by `-bounds
.position` so `PolygonSdf.bake`/`bake_color` (which always sample from world (0,0)) don't need a
new offset parameter threaded through them.

**Threaded through every consumer**: `SvgExporter.to_svg` computes bbox-derived `size_px`/viewBox
and offsets every emitted coordinate (straight and curved faces/edges, gradients, sketchy/dashed/
ribbon strokes — mirror reflection still happens in world space *before* the offset subtraction, so
it composes correctly with the now-fixed axis=0). `GamePreviewRenderer.sdf_bake_dims` changed
signature from a single `canvas_cells` to `(cells_w, cells_h)`, supersampling/capping off the longer
side so a non-square frame's texel density stays even (`{"bake_w","bake_h","cell_size"}`).
`AtlasExportCoordinator` + its two hand-maintained duplicates (`tools/export_game_assets.gd`,
`ui/atlas_export_dialog.gd`'s pack-size estimate) all got the identical bbox→translated-polygons→
`sdf_bake_dims` rewrite. `AtlasPacker`/`AtlasWriter`/`AtlasManifest` needed no changes — already
width/height-agnostic.

**Shape-drop clamp** (`ShapeTypes.grid_corners`, `TopologyOps.default_shape_corners`) now only
clamps into `[0, tile_period]` when `tile_period > 0`; unclamped for freeform. **Reference-image
paste** resolves its fit-size as `tile_period` if set, else a flat `REFERENCE_DEFAULT_FIT_CELLS`
constant (a brand-new freeform doc has no geometry yet to bbox against — paste-then-trace is the
common case). **Preview dock** zoom-seeding (`PreviewDefaults.states_for`) now takes the computed
bbox's longer side instead of `canvas_cells`; `PreviewPanel`'s ring-tiling math still assumes one
square frame size (flagged, not fixed — only bites if a freeform doc manually opts into `rings>0`).

**CanvasView** split every `canvas_cells` read into a bounded/freeform branch: `_draw_grid`/
`_draw_tile_grid` draw across whatever world-space rect is currently visible (`_visible_world_rect
()`, from live pan/zoom) instead of a fixed extent when freeform; `_draw_tiling_ghosts` (the
seamless-wrap preview) is a `tile_period`-only concept now, skipped entirely when freeform;
`_draw_mirror_axis` simplified unconditionally to a full-viewport guide line, since the axis is
always 0 and no longer tied to any canvas extent. `fit_to_available`/`center_pan` — previously the
continuous per-resize self-heal — now no-op for a freeform doc (there's no "whole extent" to
refit), so a window resize never yanks its pan/zoom around; a new `frame_default_view(host_size)`,
called once from `_refresh_for_document` on doc-adopt (not from any resize handler), is the one-time
initial-framing counterpart — centers world origin at a nominal zoom for freeform docs, delegates
straight to `fit_to_available` for bounded ones.

**Retired outright**: the toolbar's "Change canvas size…" menu item + `canvas_size_requested`
signal, `CanvasSizePopup`, `CanvasResize` (the rescale-on-resize op), `SettingsKeys.
GRID_DEFAULT_CELLS`/`DEFAULT_GRID_CELLS`, and `SettingsDialog`'s "Grid default cells" row (no more
"default canvas size for new docs" concept — new docs always start freeform). A doc that wants a
fixed period now sets it via a new `SettingsDialog` "Tile period" row instead (current-doc-only,
same pattern as `px_per_cell`; **non-destructive** — unlike the old `CanvasResize.apply`, changing
`tile_period` never rescales any geometry, it's purely a policy flag).

**Migration**: `FORMAT_VERSION` 17→18; `AssetDocument.to_json`/`from_json` swap `"canvas_cells"` for
`"tile_period"`, with `from_json`'s fallback chain (`tile_period ?? canvas_cells ?? 0`) preserving
every existing file's exact current export size automatically — an old tile asset or an old
incidental fixed-size sprite both keep behaving identically on reopen, with zero explicit migration
branch and no need for the user to redeclare anything.

New `tests/unit/export_bounds_test.gd` (short-circuit, straight-hull bbox, curve-bow widening,
stroke-width padding, empty-doc fallback, negative-origin bbox, `translate()`); reworked
`asset_document_test.gd` (FORMAT_VERSION 18, migration fallback, fresh-doc-is-freeform),
`game_preview_renderer_test.gd` (new `sdf_bake_dims` signature/keys, non-square freeform bake),
`svg_exporter_test.gd` (freeform bbox export, empty-doc fallback, fixed-period-ignores-geometry
sanity check), `canvas_view_test.gd` (`frame_default_view`/`_visible_world_rect`), `settings_dialog_test.gd`/
`toolbar_test.gd` (renamed signal/row, dropped canvas-size menu assertion), `shape_types_test.gd`
(new unclamped-when-freeform case); every other affected suite was a pure `doc.canvas_cells = N` →
`doc.tile_period = N` fixture rename with zero assertion changes (confirmed the `tile_period>0` path
is byte-identical to the old fixed-canvas behavior throughout).

Gate: parse check clean · full suite green · EXE rebuilt.

---

## 2026-07-18 (24) — Add ALT+1/2/5 shortcuts for the View Options toggles

User asked for keyboard shortcuts on the View Options panel's toggle buttons, reusing each
button's "related toolbar command" key with an ALT modifier (their example: Vertices -> ALT+1,
matching Vertex mode's `1`). Edges -> ALT+2 (Edge mode's `2`), Curve handles -> ALT+5 (Curve mode's
`5`). Grid has no toolbar-tool counterpart to borrow from (asked the user; they chose to skip it —
stays mouse-only).

Wired through the existing data-driven shortcut system rather than a one-off key check: three new
`ShortcutActions` ids (`VIEW_SHOW_VERTICES/EDGES/CURVE_HANDLES`, "View" category alongside
`VIEW_TILING`/`VIEW_MIRROR`) with factory-default combos `KEY_1/2/5 | KEY_MASK_ALT`, dispatched in
`editor_shell._build_dispatch()` to a new `_toggle_view_pref(option)` helper that flips the pref via
the same `_on_view_option_toggled` persist+apply path a mouse click uses, then resyncs the panel's
own button pressed-state via `ViewOptionsPanel.set_state()` (silent, so it doesn't loop back through
`option_toggled`). Rebindable via ShortcutsDialog for free — it's fully data-driven off
`ShortcutActions.order()`, no dialog changes needed. Extended `shortcut_map_test.gd`'s existing
`test_resolve_default_keys` with the three new combos; the file's existing generic
`test_defaults_present_for_every_action`/`test_shell_dispatch_covers_every_action` loops already
cover the new ids with no changes needed.

Gate: parse check clean · full suite green (761/761) · EXE rebuilt.

---

## 2026-07-18 (23) — Fix: View Options panel overlapped the right dock by ~12px

Follow-up to (22): the panel was visible now (correct size), but user reported part of it still
hidden — its rightmost sliver sat under the Layers dock.

Traced with a temporary debug print of the real global rects at runtime (canvas_host, the panel,
the right dock): the panel's right edge landed 4px past `_canvas_host`'s actual right edge (which
exactly abuts the right dock's left edge), instead of 8px inside it as intended — a 12px error in
the opposite direction from where it should be.

Root cause, found by dumping the panel's raw `anchor_*`/`offset_*`/`size` properties directly:
`anchor_top_right()` computed its offsets from `size = get_combined_minimum_size()` (or later, a
stylebox-based variant), but at the point `editor_shell._build_draw_view()` called it — synchronous,
during the shell's own off-tree UI construction — that computed size was consistently ~12px short
in both dimensions (124x28 instead of 136x40: the panel's own `PanelContainer` "panel" stylebox
override, just set in `_init()`, hadn't yet been folded into any combined-minimum-size calculation
available at that moment, container or stylebox-resource alike). The four fixed pixel offsets baked
from that too-small size don't self-correct later even once the real 136x40 size resolves — same
underlying "geometry queried before the shell's off-tree UI construction has settled" cause as (21)
and (22), a third symptom of the same root issue, one layer deeper each time.

Real fix this time: stopped trying to make `anchor_top_right()` correct at that inherently-too-early
call site, and instead deferred the call to `_schedule_startup_refit()` — which already exists in
this file specifically to wait two frames for layout to settle before trusting any size
(`_ensure_window_fits_ui`'s docstring already documents this exact class of timing hazard for
`_root_ui.get_combined_minimum_size()`). `_build_draw_view()` now only constructs+parents the panel;
`_schedule_startup_refit()` anchors it once real layout has stabilized. Rewrote the regression test
to match: mounts the panel into a sized host, awaits two frames (`_await_frames`), then asserts the
resulting position sits exactly `margin` px from the host's edges (the previous test only asserted
`size > 0`, which happened to pass on both the buggy and fixed code — not a real regression guard).

Lesson generalized in CLAUDE.md's Gotchas: don't just move a geometry-dependent call later once —
check whether the *whole shell boot sequence* has already established a "wait for settle" point
(`_schedule_startup_refit`) and hook into that, rather than re-deriving a fresh one-off timing fix
per call site.

Gate: parse check clean · full suite green (761/761, one test rewritten not just extended) · EXE
rebuilt · verified via a temporary debug print of the actual runtime rects (removed before commit),
not just reasoning about the code — this bug survived two rounds of code-only fixes precisely
because the timing hazard wasn't directly observed until then.

---

## 2026-07-18 (22) — Fix: View Options panel was rendering at zero size (invisible)

Follow-up to (21): app started fine after that fix, but the panel itself never actually appeared —
user reported it "not visible, behind other panels."

Root cause: `editor_shell._build_draw_view()` positioned it with `_view_options
.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_KEEP_SIZE, 8)` right
after construction. KEEP_SIZE mode bakes its four offsets from the control's *current* `size` at
call time — but a freshly-constructed, not-yet-in-tree Control's `size` is always `(0, 0)` (no
layout pass has run), so the panel got anchored as a genuine zero-size rect: present in the tree,
never invisible-by-z-order as guessed, just literally nothing to draw. Same family of bug as (21)
(a `_ready()`/layout-dependent call made while the shell's UI is still being assembled off-tree
during boot), different symptom — null-deref crash there, silent zero-size rect here.

Fix: added `ViewOptionsPanel.anchor_top_right(margin)`, which sets `size = get_combined_minimum_size()`
*before* calling the preset helper — `get_combined_minimum_size()` is a pure calculation that works
correctly even off-tree (same reason `ShapePickerPopup.open_near` can size itself from
`_hb.get_combined_minimum_size()` before ever being shown), unlike the live `size` property. Kept
the fix inside the class itself (a public `anchor_top_right()` method) rather than as a two-line
incantation at the call site, so the sizing-before-anchoring requirement can't be forgotten by a
future caller — same "make the component foolproof, don't trust caller discipline" instinct as
moving construction to `_init()` in (21). Added a regression test constructing the panel and calling
`anchor_top_right()` with no `_mount()` (reproducing the exact off-tree condition) asserting
`size.x`/`size.y` > 0.

Gate: parse check clean · full suite green (761/761, +1 regression test) · EXE rebuilt. Not
personally re-launched this round — the regression test exercises real Godot layout math
(`get_combined_minimum_size()`), not a mock, so it's a faithful reproduction of the reported bug;
asked the user to confirm visually on their end instead of relaunching the app myself.

---

## 2026-07-18 (21) — Fix: View Options panel crashed the exported EXE on startup

User reported the just-built app wouldn't start at all after (20) below. Headless parse check and
the full test suite (760/760) were both green, which is exactly why this slipped through — neither
exercises the real boot path where the bug lived.

Root cause: `ViewOptionsPanel` built its buttons in `_ready()`, then `editor_shell._build_draw_view()`
called `_view_options.set_state(...)` on it synchronously, still during the shell's own off-tree UI
assembly — the whole `HBoxContainer` subtree `_build_draw_view()`/`_build_ui()` constructs isn't
attached to the live SceneTree until those methods return, so `_ready()` hadn't fired yet and
`_buttons` was still empty. `set_state()` indexed the empty Dictionary and threw `SCRIPT ERROR: Out
of bounds get index`. The debug export template just logs that and keeps going (which is why a
debug build "worked"); the **release** template turns it into a hard segfault on launch, no stack
trace. `ToolBar` — built the exact same way, in the exact same off-tree phase — already has to cope
with this: every one of its `_ready()`-dependent setters (`set_tile_grid_active`, `set_mirror_active`,
`set_add_shape_glyph`) null/has-guards before touching its buttons. My reflex fix (reorder
`add_child` before `set_state`) didn't help, because it's not an ordering bug — `_ready()` for the
*entire* off-tree subtree only fires in one batch, later, when the whole thing finally attaches.

Real fix: moved `ViewOptionsPanel`'s button construction from `_ready()` into `_init()` — same
pattern `DockSection`/`PanelRow` already use — so `_buttons` exists the instant `.new()` returns,
independent of tree-attachment timing. Added the general lesson to CLAUDE.md's Gotchas section
(this class of bug is invisible to headless parse-check and the test suite alike; only actually
launching the built EXE caught it).

Gate: parse check clean · full suite still green (760/760, unchanged) · EXE rebuilt and this time
verified by actually launching `svg-editor.console.exe` and confirming it survives past the crash
point instead of instantly segfaulting.

---

## 2026-07-18 (20) — Add floating View Options panel (grid/edges/vertices/curve-handle toggles)

User asked for a small floating panel in a canvas corner with toggle buttons for canvas display
layers — independent of whatever tool is active (e.g. force vertex handles hidden even in Vertex
mode, or hide grid/edge strokes to see art clearly).

New `ui/view_options_panel.gd` (`ViewOptionsPanel extends PanelContainer`, built in `_ready()` per
the no-`.tscn` rule): four compact icon-only toggle buttons (Grid/Edges/Vertices/Curve handles),
same "real Button + mouse-ignoring glyph child Control" idiom as `ToolButton`/`ShapePickerPopup`,
styled with `ThemeProvider.make_floating_panel_style()` (previously defined but unused anywhere in
the codebase — exactly the rounded/shadowed "island" look it was written for). Mounted as a sibling
of `_canvas` inside `_canvas_host`, anchored `PRESET_TOP_RIGHT` with an 8px margin, so it paints on
top of the canvas in its own corner.

`CanvasView` gained four independent prefs (`_pref_grid`/`_pref_edges`/`_pref_curve_handles`/
`_pref_vertices`, setters `set_pref_*`/getters `is_pref_*`) gating `_draw_grid`/`_draw_edges`/
`_draw_curve_handles` outright, all persisted via new `SettingsKeys.UI_VIEW_SHOW_*` (default true
for grid/edges/curve-handles, since those three were previously unconditional).

Vertices needed a design decision: `_show_vertices` already existed but was **tool-driven**, not a
user preference — `editor_shell._refresh_tool_ui()` auto-computes it (`true` only in Edit tool's
Vertex mode). Rather than replace that logic, the new `_pref_vertices` is an **AND-gate** layered on
top (`vertices_visible() = _show_vertices and _pref_vertices`) — the panel toggle can only suppress
vertices, never force them to show outside Vertex mode. Confirmed default: `_pref_vertices` starts
**false**, so on first launch vertices stay hidden everywhere (including Vertex mode) until the user
flips the panel toggle on once — an intentional one-time discovery step rather than a silent
behavior change for existing users.

Gate: parse check clean · full suite green (760 passed; added `canvas_view_test.gd` pref/AND-gate
cases + new `view_options_panel_test.gd`) · EXE rebuilt.

---

## 2026-07-18 (20) — Fix atlas shader rendering every instance upside down

User confirmed (19)'s trunk fix looked correct in Preview, then reported the real `stronghold` game
render came out upside down — trunk-at-top, canopy-at-bottom, every asset flipped vertically.

Isolated to the MultiMesh/atlas path only — the Preview dock (`CRISP_EDGE_SHADER_SRC`, no
`QuadMesh` involved) already rendered right-side up, confirming the baked PNGs themselves are fine.
Root cause: `CRISP_EDGE_ATLAS_SHADER_SRC`'s `vertex()` remaps `QuadMesh`'s own built-in UV directly
into each instance's atlas rect — but `QuadMesh` is a general-purpose `PrimitiveMesh` whose default
UV is oriented for 3D (Y-up) use, V-flipped relative to Godot's 2D `CanvasItem` texture convention
(V=0 at top). Sampling it as-is in a `MultiMeshInstance2D` reads every instance's texture upside
down. Fixed with a one-line V-flip (`vec2(UV.x, 1.0 - UV.y)`) before the atlas-rect remap, in the
shared shader source so any real game usage following our own documented `QuadMesh`-based
MultiMesh2D pattern (`.claude/docs/PREVIEW_CRISP_EDGES.md`) gets it correct, not just the demo scene.

Re-ran `tools/export_game_assets.gd` to ship the corrected `crisp_edges_atlas.gdshader`; headless
smoke-tested the `stronghold` demo scene (unaffected by a fragment/vertex-only change, but re-ran
anyway since the shader source changed).

Gate: parse check clean · full suite green · EXE rebuilt.

---

## 2026-07-18 (19) — Fix trunk/canopy color bleed: bake_color picked nearest boundary, not containment

User flagged the tree asset's trunk looked visibly deformed/pinched in the Preview dock (all three
sizes), compared to its correct rectangular shape on the main editing canvas.

Root cause in `PolygonSdf.nearest_polygon_index` (feeds `bake_color`, the "whose fill color wins at
this baked texel" pass): it picked whichever polygon's BOUNDARY was geometrically nearest by
unsigned distance, ignoring containment entirely (its own doc comment even said so: "inside or
outside doesn't matter"). For a point genuinely inside the trunk rectangle but near the canopy
blob's edge — trunk and canopy overlap by design, canopy legitimately covering the top of the trunk
per z-order — the canopy's boundary was often closer than the trunk's OWN boundary, so that trunk-
interior pixel got baked as canopy green instead of trunk brown. Visually this ate into the trunk's
shape wherever the two faces' boundaries passed close together — exactly the "pinched" look
reported, and specific to the *baked* raster path (Preview/atlas), never present on the main canvas
(which renders each face's actual polygon fill, unaffected by this bake-time color-selection bug).

Fix: `nearest_polygon_index` now checks containment first — if `p` is inside one or more polygons,
the LAST one in `polygons` (topmost in document z-order, same order `FaceBoundarySampler`/
`CanvasView` already paint in) wins outright, matching plain painter's-algorithm overlap semantics.
Nearest-boundary-by-distance is now only a fallback for points outside every polygon (still needed
so the outer antialiasing halo just past the silhouette resolves to a sensible color, same as
before). Added 2 regression tests (`polygon_sdf_test.gd`) reproducing the exact trunk/canopy
geometry that exposed the bug, plus one confirming the topmost-wins overlap rule.

Re-ran `tools/export_game_assets.gd` to rebake the shipped atlas with the fix; the Preview dock
picks it up live (same `PolygonSdf.bake_color` call, no export step needed to see it there).

Gate: parse check clean · full suite green (regression tests added) · EXE rebuilt.

---

## 2026-07-18 (18) — Fully removed the Variants feature (multi-canvas + per-entity Palette + tag vocabulary)

The idea (added over 2026-07-02 through 2026-07-07, then the export side folded into Atlas Export
on 2026-07-06/07) didn't earn its complexity: one project file holding every hand-drawn variant of
an entity (facing/orientation/equip state), a shared per-entity `Palette`, and a two-level tag
vocabulary, all just to let the game pick the right exported asset. User's call: the same outcome
is simpler as separate `.svgart` files sharing a filename prefix (`rock.svgart`/`rock_large.svgart`)
— no in-app machinery needed at all.

Removed entirely: `documents/document_canvas.gd` (`DocumentCanvas`), `documents/palette.gd`
(`Palette`), `documents/tag_schema.gd`/`tag_schema_io.gd` (`TagSchema`), `main/tag_schema_controller
.gd`, `ui/variants_panel.gd`, `ui/palette_panel.gd`, `ui/tags_panel.gd`, `ui/tag_assign_popup.gd`,
`ui/tag_key_edit_popup.gd`, `documents/canvas_exporter.gd` (`CanvasExporter` — its one surviving
method, `export_name`, has no meaning once a document is back to exactly one drawing), plus every
dedicated test file for the above and the one-shot tools that seeded/exported demo variant content
(`tools/seed_sample_variant_demo.gd`, `tools/export_sample_atlas.gd`, `tools/build_game_assets.gd`,
`tools/export_game_assets.gd` — their job was done; the real assets they produced, `rock`/`tree`/
`grass`/`terrain.svgart`, stay).

`AssetDocument` reverted to owning its four SRP stores (`vertices`/`edges`/`faces`/`layers`) plus
metadata directly — no more `canvases` array/`active_canvas_id`/`add_canvas`/`remove_canvas`/
`rename_canvas`/`get_canvas`/`wrap_canvas`, no `palette`/`tags` fields, no `set_palette_color`/
`remove_palette_color`/`strip_tag_key`/`strip_tag_value`/`rename_tag_key`/`rename_tag_value`.
`FaceData.palette_color_id` and `FaceStore.link_palette_color`/`unlink_palette_color` are gone;
`FaceStore.set_fill` just clears `gradient` now. `FORMAT_VERSION` bumped to 17. Loading an old file
is still automatic: `AssetDocument.from_json` keeps one conditional (`d.has("canvases")`) that
flattens canvas 0 of a FORMAT_VERSION 12-16 file and silently drops any further canvases plus any
`tags`/`palette` keys (top-level or per-canvas) — per user's explicit choice, no attempt to
auto-split multi-canvas files into siblings on load. `rock.svgart`/`terrain.svgart` (2 real canvases
each: small/large, grass/dirt) will lose their second canvas the next time they're opened+saved;
`sample_variant_demo.svgart` (pure demo content for the now-deleted seed script) was deleted outright
instead.

Atlas Export followed the same simplification: `AtlasExportDialog` is now a flat per-file checkbox
list (no per-canvas sub-checkboxes, no tag-filter row); `AtlasExportCoordinator` takes a flat list of
paths and bakes one SDF+color pair per file, no `TagSchema` dependency; `AtlasManifest` bumped to v3
— `Entry` dropped `tags`/`variant_name`, and `assets[name]` is now `{source_path, page, rect}`
directly instead of nesting a `variants` dict (there's only ever one drawing per file now, so the
extra nesting layer was dead weight). `editor_shell.gd` lost `_switch_canvas`/`_refresh_for_active
_canvas` (renamed to `_refresh_for_document`, single caller now), the Variants/Tags/Palette dock
sections, and every handler wiring them.

Updated `CLAUDE.md` (Knowledge base layout, `documents`/`ui`/`main` architecture bullets, Domain
model's Face/canvas description, the Multi-canvas standing decision reworded into this removal
note, Atlas Export standing decision, FORMAT_VERSION bullet) and deleted `.claude/docs/VARIANTS.md`
outright. Trimmed stale `Variants`/`Palette`/tag references out of `ATLAS_EXPORT.md`,
`PREVIEW_CRISP_EDGES.md`, and two now-dead `TODO.md` entries (curated texture/border shortlist UI,
bulk multi-canvas tag assignment) whose subjects no longer exist.

## 2026-07-18 (17) — Fix real-game test: oversized demo instances + unantialiased internal seams

User built refined game-art content (`tools/build_game_assets.gd`: `terrain`/`grass`/`tree`/`rock`,
via `TopologyOps.add_polygon_shape` + a seeded `_blob()` irregular-polygon helper) and a matching
batch exporter (`tools/export_game_assets.gd`, generalizing (16)'s single-file `export_sample_atlas
.gd` to a fixed list packed into one shared atlas), then ran the real `stronghold` demo scene
themselves. Screenshot showed two bugs: everything rendered "giant" and overlapping, and edges
looked blocky/pixelated rather than the crisp diagonal lines the whole feature exists for.

**Bug 1 — demo scene's own scale, not the pipeline.** `crisp_atlas_demo.gd`'s `TILE_SPACING`
(96px) was smaller than the largest baked instance's on-screen size (terrain: 256px native ×
`DISPLAY_SCALE` 2.0 = 512px) — neighbors overlapped — compounded by `camera.zoom = Vector2(3,3)`
(Godot 2D convention: zoom > 1 zooms further IN, not out) on top of the already-oversized grid.
Fixed: `DISPLAY_SCALE` → 1.0, `TILE_SPACING` → 320 (clears the 256px worst case with margin), and
camera position/zoom now computed from the actual grid extent (`GRID_COLUMNS × rows ×
TILE_SPACING`, zoom fixed at 0.5 to view the whole thing) instead of hardcoded guesses.

**Bug 2 — real pipeline gap: internal same-asset seams were never antialiased.** `sdf_tex`/
`sdf_atlas` (the smooth SDF) only encodes distance to an asset's *outer* silhouette boundary — the
union of all its faces. Every boundary *between two faces of the same asset* (terrain's texture
patches, the tree's layered canopy blobs, a rock's shading blob) only ever showed up in
`color_tex`/`color_atlas`, and that texture was hard `filter_nearest` — so those seams rendered raw
pixel-blocky at any zoom, exactly like the diagonal-line problem this whole feature was built to
fix, just relocated to face-interior boundaries instead of the outer edge.

Fix: `color_tex`/`color_atlas` in both `CRISP_EDGE_SHADER_SRC` (Preview dock) and
`CRISP_EDGE_ATLAS_SHADER_SRC` (shipped atlas shader) switched `filter_nearest` → `filter_linear`.
Verified safe against recreating (10)'s dark-fringe bug (which was blending toward a genuinely
*transparent* background texel in the old raw-raster path): `PolygonSdf.bake_color` only ever
returns fully transparent texels when `polygons` is empty for the whole bake — any real asset (at
least one face) is opaque everywhere in that texture, so linear sampling only ever blends between
two real face colors, never toward transparency. `bake_color`'s own algorithm is untouched (still
hard nearest-neighbor per baked texel, one face wins outright) — only the GPU's *display-time*
sampling filter changed.

Re-ran `tools/export_game_assets.gd` to regenerate `stronghold/assets/atlas/` with the corrected
shader (baked textures unchanged, they don't encode the filter mode). Headless smoke-checked the
demo scene (32 instances, 1 page, no errors); real-game confirmation is the user's next step, not
verifiable headlessly.

Gate: parse check clean · 867 tests pass · EXE rebuilt.

---

## 2026-07-17 (16) — Replace per-canvas Crisp export with a shared SDF/color atlas + MultiMesh2D

User rejected (15) outright: "significant implementation error." (15) shipped one texture pair per
canvas, one `Sprite2D`+`ShaderMaterial` per sprite — the actual goal was one shared atlas, one
shader, and the whole exported world rendering through a handful of `MultiMesh2D` drawcalls (one per
atlas page), with a per-sprite atlas-position lookup, not separate files per sprite. User also
confirmed two aggressive follow-ups: replace the old flat-baked Atlas Export/plain-SVG export
outright rather than keep both, and build a real `MultiMeshInstance2D` reference implementation in
`stronghold` this time (reversing the earlier "editor-only" scoping) to actually prove the pipeline.

Researched the existing Atlas Export pipeline in depth first (`AtlasExportCoordinator`/
`AtlasPacker`/`AtlasWriter`/`AtlasManifest`/`CanvasBaker`/`AtlasExportDialog`) rather than building a
fourth from-scratch exporter — `AtlasPacker`'s packing is pure geometry (doesn't care what an item's
image contains), so composing the SAME `placements` twice (once against SDF images, once against
color images) via `AtlasWriter.compose_pages` produces two parallel, geometrically-identical atlas
page sets essentially for free.

**Real tradeoff surfaced during design, flagged to the user before implementing**: `PolygonSdf
.bake_color` only stores a flat per-face representative color — a gradient or texture-recipe fill
degrades to that single swatch once the old flat-baked `CanvasBaker` (which rendered those
correctly) is gone. Accepted as a known gap for this pass (added to `TODO.md`), not solved now.

- `documents/atlas_manifest.gd` — v2 shape: `sdf_page_files`/`color_page_files` (two parallel lists,
  replacing one `page_files`) plus `shader`/`spread_cells` top-level fields.
- `features/game_preview_renderer.gd` — new `CRISP_EDGE_ATLAS_SHADER_SRC`, the MultiMesh-aware
  sibling of `CRISP_EDGE_SHADER_SRC`: same fragment reconstruction math, plus a `vertex()` that reads
  `INSTANCE_CUSTOM` (Godot's per-instance custom-data vec4, set via `MultiMesh
  .set_instance_custom_data`) to remap `UV` into that instance's own rect within the shared atlas.
- `main/atlas_export_coordinator.gd` — bakes SDF+color pairs per canvas (via
  `FaceBoundarySampler`/`PolygonSdf`/`GamePreviewRenderer.sdf_bake_dims`, pure CPU, no more
  `CanvasBaker`/SubViewport dependency) instead of one flat image; packs once, composes/writes pages
  twice, writes the shared shader once. Also folds in `TextureExport.write` (what
  `editor_shell._export_textures()` used to do on its own trigger) and fixes a real bug found along
  the way: entries only ever carried `canvas.tags`, never merged with file-level `doc.tags` the way
  the old `CanvasExporter.export_all` did — now merged, so that inheritance isn't lost now that Atlas
  Export is the only export path.
- Removed entirely (no longer kept alongside, per user's explicit "replace it now"):
  `documents/crisp_edge_export.gd` (this session's own (15) work), `features/canvas_baker.gd`,
  `documents/variant_manifest.gd`, `CanvasExporter.export_all` (trimmed to just the still-shared
  `export_name`), and every editor_shell.gd entry point that drove them (`_export()`/
  `_on_export_path()`/`_export_dialog`, `_export_all_canvases()`, `_export_textures()`,
  `_export_crisp_edges()`) — all three former export triggers (toolbar "Export SVG →", the Variants
  dock's "Export All", the `FILE_EXPORT` shortcut) now open the one `AtlasExportDialog`.
  `tools/seed_sample_variant_demo.gd` trimmed to just save the `.svgart` (its export step is gone).
- `ui/atlas_export_dialog.gd`'s live page-count estimate updated to size items via
  `GamePreviewRenderer.sdf_bake_dims` instead of the old flat `canvas_cells * px_per_cell` — the old
  formula would have wildly overstated page counts against what's actually packed now.
- `stronghold` (separate, previously-untouched project — see (15)'s own greenfield confirmation):
  first real scene, a minimal `MultiMeshInstance2D` proof loading the *actual exported*
  `crisp_edges_atlas.gdshader`/atlas PNGs/manifest and rendering many instances in one drawcall per
  page.

Gate: full suite 867/867 (down from 881 — net effect of deleting `crisp_edge_export_test.gd`,
`canvas_baker_test.gd`, `variant_manifest_test.gd`, and trimming `canvas_exporter_test.gd` to just
`export_name`, versus updating `atlas_manifest_test.gd` for the v2 shape). The atlas shader's actual
on-screen sharpness/batching is EXE-only + the `stronghold` proof scene to verify, same as every
shader-visual claim in this feature's whole history.

---

## 2026-07-17 (15) — Export the Crisp-edges SDF technique to the game

User asked whether "same preview result at every canvas size" meant a smaller export could save
disk/atlas space — answer was no as-is: Crisp never shipped past this editor's own Preview dock.
That motivated actually exporting it, plus writing down the "best patterns" discussion so it's
durable, not just this conversation.

Explored first: this repo's existing "shared shader + registry" export precedent (`TextureExport`/
`ShaderCodegen` — one `.gdshader` covering every asset, dispatched by marker-color match, plus a
JSON registry documenting the contract) and confirmed Border styles has no runtime shader at all
(fully baked to SVG path geometry at export). Also confirmed `stronghold` is genuinely greenfield —
no scenes, no shaders, no TileMap, no atlas consumption anywhere, not even Textures'/Border styles'
own exports have landed there yet (only two orphaned JSONs left over from the removed Shader Tiles
feature). Per explicit user decision: scope stays in `svg-editor` (export + written guidance, no
`stronghold` code — nothing there to integrate with, matches this repo's own "editor never builds
game" rule), export is always-on (every canvas gets its control-texture pair; whether a sprite
actually *uses* the crisp shader in-game is a game-side choice, not an export-time gate).

- `features/game_preview_renderer.gd` — deduped the shader text (`_TiledPreview._SDF_SHADER_SRC` ->
  public `CRISP_EDGE_SHADER_SRC`) and the bake-resolution formula (new `sdf_bake_dims(canvas_cells)
  -> {bake_cells, cell_size}`, replacing the inline calc in `_render()`) onto this class, so the live
  preview and the new export can never silently drift apart — one shared source of truth for both.
- `documents/crisp_edge_export.gd` (new, `CrispEdgeExport`) — mirrors `TextureExport`'s shape (shared
  shader + registry, `_write_text` helper) extended with a per-canvas texture pair, mirrors
  `CanvasExporter`'s per-canvas loop (`export_name`/`wrap_canvas`, reused directly). Writes
  `crisp_edges/crisp_edges.gdshader` + `<canvas>_sdf.png`/`<canvas>_color.png` per canvas (baked via
  `PolygonSdf`/`FaceBoundarySampler` at `sdf_bake_dims`'s resolution) + `crisp_edges_registry.json`.
- `main/editor_shell.gd` — `_export_crisp_edges()` (mirrors `_export_textures()`'s shape), called
  from `_export_all_canvases()` right after the `CanvasExporter.export_all` loop — not from the
  legacy single-svg `_on_export_path`, matching `_export_textures()`'s own existing asymmetry there.
- `.claude/docs/PREVIEW_CRISP_EDGES.md` — new "Exporting to the game" + "Recommended in-game usage
  pattern" sections: sizing (`sprite.texture = color_tex` doubles as quad-size reference + shader
  input, `sprite.scale` to the intended tile size — the actual mechanism behind "ship less data, same
  quality at any zoom"), when to use this vs. Atlas Export (orthogonal strategies, same framing
  `ATLAS_EXPORT.md` already uses for Textures vs. Atlas), a TileMap caveat (not a drop-in fit — one
  material/atlas source per layer, no native per-cell control-texture uniforms), a batching caveat,
  and why it's not combined with Atlas Export yet (`AtlasPacker`/`AtlasWriter`/`AtlasManifest` are
  strictly one-texture-per-item today — added as a `TODO.md` candidate).

Gate: full suite 881/881 — `crisp_edge_export_test.gd` (new, `temp_dir_test_case`, real disk
round-trip: shader content, registry shape, PNG dimensions + a known-face-color pixel check) and new
`sdf_bake_dims` tests are all fully headless, unlike the shader's own on-screen appearance.

---

## 2026-07-17 (7) — Removed Shader Tiles feature

Didn't work out — pulled the whole feature back out. Removed all `shader_tile_*` source/test
files (`documents/`, `features/`, `main/shader_tile_workspace.gd`, `ui/`, `tests/unit/`),
`.claude/docs/SHADER_TILES.md`, the third ribbon workspace + its wiring in `editor_shell.gd`
(`View.SHADER_TILE`, `ShaderTileWorkspace`, dock/panel/grid-view, export, undo/redo routing),
`StatusBar`'s asset-name/grid-size/context fields (were Shader-Tile-only), the
`SECTION_SHADER_TILE`/`SHADER_TILE_LIBRARY_PATH` settings keys, and cross-references in
`CLAUDE.md`/`TEXTURES.md`/`ATLAS_EXPORT.md`/`TODO.md`. Older entries below are left as historical
record (DEVLOG is append-only) — treat anything describing Shader Tiles as dead/removed code.

---

## 2026-07-17 (14) — Preview dock: Crisp — AA band tightened further (0.6 -> 0.25)

User pushed further on (13): since the multiplier is free perf-wise, make it sharper still. Dropped
`ui/preview_panel.gd`'s `_SDF_SHADER_SRC` multiplier from 0.6 to 0.25 — close to the floor before a
literal 0 (a true hard step, which would reintroduce real aliasing/shimmer on a live/moving game
view; acceptable to flirt with here since this is a static preview, but not worth carrying into the
shipped shader). Still a true sub-pixel gradient, never a hard cutoff — same "cost" reasoning as
(13): a constant multiplier, same 2 texture fetches, zero runtime impact regardless of its value.
Gate: full suite unchanged at 872/872 (pure GLSL constant); sharpness itself stays EXE-only to
verify by eye.

---

## 2026-07-17 (13) — Preview dock: Crisp — tighter antialiasing band, still zero runtime cost

User confirmed (12)'s fix works, asked for even sharper without hurting (game) runtime performance.
`fwidth(d)` alone is the widest antialiasing band that avoids aliasing — narrowing it trades a
little of that margin for visible sharpness, at exactly the same 2 texture fetches + few ALU ops per
fragment either way (a tuning constant, not an algorithm change), so it's a genuinely free lever for
the stated goal. `ui/preview_panel.gd`'s `_SDF_SHADER_SRC`: `aa = max(fwidth(d), 0.0001)` ->
`max(fwidth(d) * 0.6, 0.0001)`. Still a true smooth gradient (not a hard step/threshold — that
already failed once, see (11)), just a snugger one. Gate: full suite unchanged at 872/872 (pure GLSL
constant, no testable surface); visual sharpness itself is, as with every pass in this feature,
EXE-only to verify.

---

## 2026-07-17 (12) — Preview dock: Crisp's rounded corners — supersample the bake

User tested (11)'s fix: the edge finally read as a clean smooth line with no residual jaggies or
fringe — but flagged the corners as visibly rounded, which they are (correctly, this time): a
well-known, fundamental limitation of a single-channel SDF baked to a small texture and bilinearly
reconstructed — a corner's true position lives at sub-texel precision the bake never captured. This
is exactly why MSDF (multi-channel SDF) exists for crisp text at any scale; not applicable here, but
the same root cause. Discussed two fixes (bump bake resolution vs. a fully analytic per-fragment
shader with polygon data as uniforms) — went with the resolution bump: much lower risk this deep
into the feature, and shrinks the rounding radius to near-invisible at normal zoom levels.

- `features/game_preview_renderer.gd` — new `SDF_BAKE_SUPERSAMPLE` (8) and `SDF_BAKE_MAX_CELLS`
  (256, an authoring guardrail against a huge canvas making the still-O(pixels × segments) CPU bake
  slow — same spirit as the removed `ShaderTileCell.MAX_RADIUS_CELLS`). Bake dimension is now
  `clampi(canvas_cells * SDF_BAKE_SUPERSAMPLE, 1, SDF_BAKE_MAX_CELLS)`, independent of preview scale
  as before.
- `features/polygon_sdf.gd` — `bake`/`bake_color` gained a `cell_size: float = 1.0` param (texel
  index -> world position scale) so a caller can supersample without `PolygonSdf` itself needing to
  know about canvases/documents; default preserves the exact prior 1:1 behavior, so none of (8)'s
  original tests needed to change. `SDF_SPREAD_CELLS` stays literal grid cells regardless of
  `cell_size` — encode/decode both already only cared that bake and shader agree on the same
  constant, not what unit it nominally represents.

Gate: full suite 872/872 — new `cell_size`-scaling tests deliberately pick texel/scale combinations
where an unscaled (bugged) read would land in the *other* polygon or *outside* the shape entirely,
so they actually catch a regression instead of coincidentally passing either way. Corner sharpness
itself remains an EXE-only visual check, same as every pass in this feature.

---

## 2026-07-17 (11) — Preview dock: Crisp's residual jagged pixels — drop the alpha max() fallback

User tested (10)'s color fix: the smooth line showed correctly, but jagged/blocky pixels from the
old rendering were still visible poking out around it. Root cause: `_TiledPreview`'s shader used
`max(face_coverage, raw.a)` for final alpha — `raw.a` was meant as a stroke/open-line fallback (see
(9)'s design note), but thorvg's own antialiasing band is much WIDER, in screen pixels once zoomed,
than the SDF's ~1-screen-pixel one (fwidth-derived, so it doesn't grow with zoom — that's the whole
feature). Wherever the old wide band extended past the new tight one, `max()` let the old
blurry/jagged pixels leak through outside the clean new edge — exactly the "ghost" the user saw.

Fix: alpha is `face_coverage` alone now, no fallback to the original raster's own alpha; `TEXTURE`
(the original raster) is no longer sampled at all in this shader — `color_tex` supplies RGB,
`sdf_tex` supplies alpha, done. Traded off: strokes/open lines (not modeled by the face-only SDF)
are now simply invisible under Crisp, rather than falling back to their old (blurry) look — an
accepted v1 gap, not a silent bug; TODO.md's existing "extend SDF to strokes/open lines" entry
updated to describe this accurately instead of the no-longer-true fallback behavior.

Gate: full suite 869/869 (no behavior change in the headless-testable bake functions — this fix is
entirely inside the shader string, which stays EXE-only to verify by eye, same as every pass before
it). Three real, distinct bugs found and fixed in this one small feature (blur→jaggy stair-step in
(8), dark color fringe in (10), residual old-render ghosting in (11)) — each only visible in an
actual GPU frame, never caught by the headless test suite; worth remembering next time something
in this class of "runtime shader antialiasing" work looks right on paper.

---

## 2026-07-17 (10) — Preview dock: Crisp's dark edge fringe — separate hard-nearest color texture

User tested (9)'s live-shader fix: edges finally read as smooth lines (no more jaggies), but a dark
halo now hugs the diagonal/curved boundary. Root cause: alpha was fixed (SDF-driven, smooth), but
`c.rgb` was still `texture(TEXTURE, UV)` — the ORIGINAL raster, sampled right at the edge, where
texels are either the fill color or fully transparent (RGBA (0,0,0,0), i.e. black). Under linear
filtering that blends toward black as it approaches the transparent neighbor; even under nearest,
a texel just past the true geometric boundary reads as flat transparent-black while the SDF still
assigns it partial coverage — either way, `max(face_coverage, raw.a)` was keeping a non-zero alpha
at a pixel whose *color* had already gone dark/transparent, showing through as a fringe.

Fix, mirroring the exact split the game's own (now-removed) Shader Tiles feature used — "hard
nearest neighbor... for which cell's color wins... kept apart so the blob boundary can blend softly
while the fill still reads as one shape's flat color, never an average of two":

- `features/face_boundary_sampler.gd` — new `fill_colors(doc)`, same order/indices as `polygons()`
  (both now walk a shared `_visible_faces()` helper so the two can't drift out of sync).
- `features/polygon_sdf.gd` — new `nearest_polygon_index` (closest polygon by *unsigned* distance,
  inside/outside doesn't matter) and `bake_color(polygons, colors, w, h)` — a hard nearest-neighbor
  "whose fill color wins here" control image, deliberately NOT blended/averaged like the smooth SDF.
- `features/game_preview_renderer.gd` — bakes `color_tex` alongside `sdf_tex` when `crisp_edges` is
  on; `rendered` signal gains a fourth `color_texture` param.
- `ui/preview_panel.gd` — `_TiledPreview`'s shader gains a second `color_tex : filter_nearest`
  uniform, sampled instead of `TEXTURE` for the crisp portion's RGB;
  `mix(raw.rgb, fill.rgb, face_coverage)` so strokes/open lines (outside the face-only SDF's
  knowledge — v1 scope) still fall back to the original raster's own look. `set_texture` threaded
  the new texture through `PreviewDock`/`editor_shell` the same way `sdf_tex` was.

Gate: full suite 869/869 — new `bake_color`/`nearest_polygon_index`/`fill_colors` tests, plus a
`GamePreviewRenderer` test asserting `color_tex`'s pixel directly (deep inside a RED face reads
exactly `Color(1,0,0,1)`, not a blend) since that's precisely the class of bug this fixes and it's
cheap to catch it structurally even without a real render. The on-screen "is the fringe actually
gone" check is still EXE-only.

---

## 2026-07-17 (9) — Preview dock: Crisp's SDF reconstruction moved to live display time

User tested (8)'s SDF pass and it still looked jagged/blocky, "way distant" from what was asked.
Real bug, not a checkbox-state issue this time: (8) baked the SDF reconstruction into a fixed
native-resolution bitmap *once* inside `GamePreviewRenderer`, then that finished bitmap just got
nearest/linear-zoomed for display like any other texture — throwing away the entire point of an
SDF. The technique's scale-independence comes from `fwidth` seeing the *actual on-screen*
derivative, which only exists if the reconstruction shader runs at the real displayed resolution
each frame — not once at a small fixed bake size. Baked-then-blitted is barely different from plain
antialiasing, just repackaged; this is why it looked the same as before.

Fix: split what's baked from what's reconstructed.

- `features/game_preview_renderer.gd` — `_run_sdf_pass`/`_SDF_SHADER_SRC` removed entirely. `_render`
  now only bakes the small SDF control texture (pure CPU, `FaceBoundarySampler`/`PolygonSdf.bake` —
  no GPU pass at all for this part anymore) and hands it over unreconstructed. `rendered` signal
  gains a third `sdf_texture: ImageTexture` param (null unless `crisp_edges` is on). `SDF_SPREAD_CELLS`
  made public (was `_SDF_SPREAD_CELLS`) since the decode now happens elsewhere and needs the same
  encode constant.
- `ui/preview_panel.gd` — `_TiledPreview` (the actual `draw_texture_rect` call site, at the row's
  *real* current zoom) gained the SDF shader + a lazily-built `ShaderMaterial` (`_update_material`,
  compiled once, texture/uniform swapped per update — same "compile once" split baker/renderer
  classes already use elsewhere). `material` is set only when an `sdf_tex` is present, so a plain
  (non-crisp) row draws exactly as before. `set_texture` gained the `sdf_tex` param, threaded through
  `PreviewDock.set_texture_for_scale`/`_refresh_row_texture`'s cache and `editor_shell
  ._on_preview_rendered`.
- `main/editor_shell.gd` — Crisp/Nearest tooltips updated: genuinely independent now (the SDF
  texture's own sampler is forced `filter_linear` via a per-uniform shader hint regardless of the
  Nearest checkbox, which now only ever affects the base fill's own sampling).

One upside of the split: crisp_edges' bake no longer touches the GPU/SubViewport at all (only the
library-recipe pass still does), so it went from "EXE-only to verify" to fully headless-testable —
added `test_crisp_edges_on_emits_sdf_texture_at_native_cell_resolution` and siblings, plus
`preview_panel_test.gd` coverage that `_tiled.material` attaches/clears correctly. Gate: full suite
860/860. The actual on-screen "is it smooth now" check is still EXE-only (headless dummy renderer
can't run real draw calls) — that's the one thing left to verify by eye.

---

## 2026-07-17 (8) — Preview dock: Crisp rebuilt as an analytic SDF pass

User tested (7)'s forced-Nearest alpha-threshold approach and rejected it outright: at 16×16 the
binarized diagonal came out as a noisy, uneven notch pattern, not a clean line ("real lines, not
pixels because they break the lines"). Root cause: a naive per-pixel 50%-coverage cutoff can't
approximate a diagonal well at a handful of source pixels — no threshold tuning fixes that without
real line-rasterization, and thresholding is fundamentally the wrong tool for "smooth line," not
just under-tuned.

Rebuilt the crisp-edges pass around the standard SDF-vector/SDF-font technique instead: bake an
*analytic* signed distance field from the actual face-boundary geometry (not derived from thorvg's
raster at all, so it doesn't re-inherit the raster's own quantization), then reconstruct the edge in
the fragment shader via `fwidth`-based `smoothstep` — a screen-space-derivative antialiasing width,
so the edge stays a clean ~1-screen-pixel-wide line at *any* zoom, never blurry, never jagged.

- `features/face_boundary_sampler.gd` (new, `FaceBoundarySampler`) — pure `AssetDocument` -> one
  closed polygon (grid-cell space) per visible face, walking each loop side via the same
  `doc.edges.find_between` + `EdgeData.sample` idiom `SvgExporter._curved_face_svg` uses to build a
  curved boundary `<path>`, but emitting raw points instead of SVG commands. `EdgeData.sample`
  always expects canonical a/b order (curve handles are endpoint-anchored), so a loop side walked
  backwards samples canonically and reverses the point list after — tracing the same curve
  tail-first is enough for a flat point set, no need to re-derive the backwards curve the way
  `oriented_svg_tail` does for path-command emission.
- `features/polygon_sdf.gd` (new, `PolygonSdf`) — analytic signed distance to a polygon (negative
  inside), built on `Geometry2D.is_point_in_polygon`/`get_closest_point_to_segment` rather than
  hand-rolled point-in-polygon/point-to-segment math; a union of several faces' own SDFs is just
  `min()` across each face's *own* signed distance (the exact union SDF, not an approximation).
  `bake()` rasterizes this into a small control image at the doc's native `canvas_cells` resolution
  *regardless of requested preview scale* — cheap, and the shader's bilinear `sdf_tex` sampling +
  `fwidth` reconstruct a clean edge at any zoom from that one small bake, so cost never scales with
  how far a preview row is zoomed.
- `features/game_preview_renderer.gd` — `_CRISP_SHADER_SRC` (threshold) replaced by
  `_SDF_SHADER_SRC` (SDF reconstruction, `uniform sampler2D sdf_tex : filter_linear` — an explicit
  per-uniform filter override, since `_rect`'s own `texture_filter` is NEAREST for the main
  `TEXTURE`/raster sampler and SDF reconstruction specifically needs bilinear-filtered distance
  samples). `_render`'s crisp branch now calls new `_run_sdf_pass` (bakes via
  `FaceBoundarySampler`/`PolygonSdf`, then runs the shared `_run_shader_pass` helper) instead of
  passing the raw raster through a threshold. Coverage falls back to `max(sdf_coverage,
  original_alpha)` so strokes/open lines — not modeled by this face-only SDF, v1 scope, see
  `TODO.md` candidate — keep their existing (unchanged) look instead of vanishing under the pass.
- `main/editor_shell.gd` — **reverted** (7)'s force-Nearest-on coupling: that was only true for the
  now-rejected threshold approach (binary pixel data needs nearest sampling to read as crisp at
  all). The SDF replacement wants the opposite — its whole value is a smooth line under *linear*
  zoom, so forcing Nearest on would undo it. The two checkboxes are independent again; tooltips
  updated to say what each actually does.

Gate: full suite green, `polygon_sdf_test.gd`/`face_boundary_sampler_test.gd` (new, fully
headless-testable pure geometry) plus the existing hash test; the GPU shader pass itself is, like
the recipe-shader path before it, EXE-only to verify visually.

---

## 2026-07-17 (7) — Preview dock: Crisp forces Nearest filter on

User tested (6)'s "Crisp" toggle and reported the diagonal edge still looked blurry, with a
screenshot annotated to show the crisp edge they expected. The screenshot had Crisp checked but
Nearest filter *unchecked* — Crisp only binarizes the source texture's alpha
(`GamePreviewRenderer`'s extra shader pass); it says nothing about how `PreviewPanel`'s
`_TiledPreview` *displays* that texture. Zooming any texture 16× with the default
`TEXTURE_FILTER_LINEAR` bilinear-blends across texel boundaries — including one Crisp already made
perfectly binary — so the display still shows a soft gradient band roughly `zoom` px wide. The two
checkboxes were never meaningfully independent: Crisp's whole effect is only visible under nearest
sampling, which is also the real in-game condition (pixel-art import) the feature previews.

Fix, purely in `editor_shell.gd`'s header-checkbox wiring: turning Crisp on forces
`preview_nearest_cb.button_pressed = true` (emits its own `toggled`, so the existing Settings-write +
`_preview.set_nearest_filter` path runs unchanged, no duplicated logic) and disables the checkbox so
it can't be unchecked out from under Crisp; turning Crisp off re-enables it, leaving whatever checked
state it landed on. Same forcing applied at boot if Crisp was left on from a prior session (also
self-heals a stale `preview_nearest_filter: false` in Settings written before this fix existed).
No changes to `GamePreviewRenderer`/`PreviewDock`/`PreviewPanel` — both pieces were already correct
in isolation, this only couples them. Gate: full suite green (no new unit-testable surface — pure UI
wiring in a `_build_*` method, same untested-by-design category the rest of `editor_shell.gd`'s
layout code is in).

---

## 2026-07-17 (6) — Preview dock: "Crisp" alpha-threshold toggle

User asked (looking at the Shader Tiles preview at 16/32/64px) whether a runtime shader could make
diagonal edges as crisp as straight ones under nearest-filter zoom. Root cause: `GamePreviewRenderer`
rasterizes via the same thorvg path (`Image.load_svg_from_string`) Godot's own importer uses at
game-import time — axis-aligned edges land on whole pixels (crisp by construction), diagonal edges
get genuine partial-coverage antialiasing that nearest-filter zoom just repeats blocky. Real in-game
behavior, not a preview artifact.

Added a "Crisp" checkbox next to the existing "Nearest filter" one in the Preview dock header
(`preview_crisp_cb`, same `Settings`-persisted-bool pattern as `preview_nearest_cb`,
`editor_shell.gd`). It threads a `crisp_edges` bool through `GamePreviewRenderer.request()`/
`_render()`, which — when set — runs the rasterized frame through one extra offscreen SubViewport
pass with a new hard alpha-threshold shader (`_CRISP_SHADER_SRC`: `COLOR = vec4(c.rgb, step(0.5,
c.a))`), chained after the existing library-recipe shader pass when one also runs. `_content_hash`
gained a trailing `crisp_edges` param so toggling forces a re-render. The two shader passes now
share one `_run_shader_pass(img, shader_src, params)` helper instead of duplicating the
Shader/ShaderMaterial/SubViewport boilerplate.

This is a plain, content-independent Godot `canvas_item` shader — the real fix ships in stronghold
(this app never builds the game); prototyped here first so the technique is visible before handing
it off, same GLSL copy-paste-ready either way. Gate: full suite green (new
`test_content_hash_changes_when_crisp_edges_changes`; the crisp GPU pass itself, like the
recipe-shader path, isn't exercisable under the headless dummy renderer — verify visually via the
built EXE).

---

## 2026-07-17 (5) — Shader Tiles: fix magenta "unresolved fill" glitch

User reproduced it right after trying (4)'s new tap-to-inspect gesture: a small solid-magenta patch
where a plain-colored cell should be. Root cause was a latent bug in the original shipped code,
only ever *exposed* by the new inspector: `_recipe_option.add_item("Flat color", -1)` passes an
explicit `-1` expecting it to literally mean "no recipe" (matching `ShaderTileCell.recipe_id == -1`),
but Godot's `OptionButton` treats an explicit `-1` id as its own "auto-assign" sentinel — verified
directly with a throwaway probe script (`OptionButton.add_item("x", -1)` → `get_item_id(0)` is
really `0`, and `get_item_index(-1)` always returns `-1`, "not found"). So every place that did
`get_item_index(-1)` → `select(maxi(idx, 0))` → `get_selected_id()` silently returned `0` instead of
`-1`, corrupting `_brush_recipe_id` even though the dropdown still visibly read "Flat color" (index
0's label). Tapping *any* flat cell via the new `_on_cell_selected` triggered exactly this, so the
very next painted cell got stamped `recipe_id: 0` — unresolvable in a project with zero texture
recipes (or any project without a recipe id 0; `TextureLibrary._next_id` starts at 1 so this never
collides with a real recipe), rendering as `ShaderTileCodegen`'s magenta "no cell won" fallback.
Confirmed against the user's actual `stronghold/assets/textures/shader_tile_library.json` — exactly
one stray `"recipe_id": 0` cell per asset, both at the same grid index, matching a
tap-then-paint testing sequence.

Fix: two small helpers (`_select_recipe_in_dropdown`/`_current_selected_recipe_id`) that key off
"Flat color" always being index 0 by construction, instead of round-tripping through its real
(but semantically meaningless to us) item id. All three call sites that used to do the broken
lookup (`_ready()`'s `item_selected` connection, `set_texture_library`, `_on_cell_selected`) now go
through them. Regression tests added (`shader_tile_grid_view_test.gd`): selecting a flat cell keeps
`_brush_recipe_id` at -1, `set_texture_library` doesn't flip it to 0 when nothing was previously
chosen. Existing corrupted cells in a live project aren't auto-migrated — right-click (erase) or
repaint fixes them, same as any other stray cell edit.

Gate: full suite 940/940.

## 2026-07-17 (4) — Shader Tiles: fix drift from original vision

Trying the v1 feature surfaced that its scope (a small 8x8 repeating-background-terrain chunk) had
drifted from what was actually wanted: each grid cell is a pre-encoded shape+size+rotation
instruction, and a full grid of them is meant to be a whole game visual asset (a creature, an
object) — the architecture (control-texture + shared runtime shader) already fit that, the UI and
some defaults didn't.

- **Per-asset `tiling` flag** — `ShaderTileAsset.tiling` (default `false` for new assets, defaults
  to `true` reading a legacy file with no key, since those were always cross-edge-wrapping). Threaded
  through `ShaderTileCodegen` (`uniform bool tiling`, gates the 3x3 neighbor fetch on an `in_range`
  check — an out-of-range non-tiling neighbor decodes as empty rather than wrapping),
  `ShaderTileBaker` (uniform + hash), `ShaderTileExport` (registry `"tiling"` key + encoding doc), and
  a GDScript-side `ShaderTileGrid.neighbor_cell(x, y, tiling)` parity method (`wrapped_cell` itself
  stays dead-code-in-production, same status as before).
- **Grid resize** — new `ShaderTileGridResize` (mirrors `CanvasResize`: its own preset list `[8, 16,
  32, 64, 128]`, `neighbors()`/`apply()` crop-pad top-left-anchored, cells cloned not aliased) plus a
  new `ShaderTileGridSizePopup` (mirrors `CanvasSizePopup`, plus a tiling checkbox shown only when
  creating). `ShaderTilePanel`'s "+ New Chunk" button (now "+ New Asset…") and a new "Resize Grid…"
  button in `ShaderTileGridView`'s tool column both open it; `ShaderTileWorkspace.new_asset(w, h,
  tiling)` and the new `resize_asset(w, h)` (reuses the existing per-asset `History` — a resize is
  just one more undoable snapshot) wire the popup's two signals through.
- **Fixed the "size/rotation are useless" complaint** — the toolbar's Size X/Y/Rotation/Shape/
  Color/Fill fields were write-only brush defaults with no way to see or tweak an already-painted
  cell's real values. `ShaderTileGridView._PaintArea` now distinguishes a tap (press+release, no
  drag) from a drag: a tap emits the new `cell_selected(x, y)` (loads the cell's existing values
  into the toolbar, inspect-only, never mutates) while a drag emits `cell_painted` (renamed from
  `cell_clicked`, commits a stroke — one emit per newly-entered cell, not per motion event, so
  dragging in place doesn't spam the undo stack). Painting a never-touched cell now needs a drag
  instead of a bare click, stated as the deliberate trade-off it is.
- **SQUARE/CIRCLE ignoring `size_y`** turned out to be by design (only RECT is the two-axis
  primitive) rather than a dispatch bug — locked in with regression tests
  (`shader_tile_sdf_test.gd`/`shader_tile_codegen_test.gd`) instead of "fixed," and the toolbar now
  hides the Size Y row unless RECT is the active shape (`_update_size_y_visibility`, also fires for
  free when the per-cell inspector above sets the shape button).
- **Zoom** — `_PaintArea.set_zoom` (a display-only stretch factor; it already sits in a
  `ScrollContainer` so no panning logic was needed) plus an `HSlider` (0.25x-4x) in the tool column,
  needed now that grids can be far bigger than 8x8.
- **Relabeling** — dropped "chunk" from every user-facing string/local var (`StatusBar
  .set_chunk_name` -> `set_asset_name`, `"+ New Chunk"` -> `"+ New Asset…"`, `ShaderTileWorkspace
  .active_chunk_changed` -> `active_asset_changed`) without renaming any class (`ShaderTileAsset`/
  `ShaderTileLibrary`/etc. stay as-is — the shared-library architecture itself wasn't in question,
  just the "this is a small repeating chunk" framing baked into its labels).

Gate: full suite 937/937.

## 2026-07-17 (3) — Shader Tiles: workspace chrome matched to Draw

UI-only pass, no data model change. Shader Tiles v1 shipped with plain default-Godot chrome that
diverged from every other workspace's polish. Brought into line:

- `ShaderTilePanel` gained an `embedded` flag (mirrors `TexturePanel`'s) and is now wrapped in a
  `DockSection` in `EditorShell._build_shader_tile_view()` — collapsible, consistent header, like
  Layers/Borders/Textures.
- `ShaderTileGridView`'s brush controls (Shape/Size X/Size Y/Rotation/Color/Fill) moved out of a
  horizontal stock-Godot row above the canvas into a left-docked vertical tool column (`extends
  HBoxContainer` now, not `VBoxContainer`) — visually mirrors `ToolBar` sitting left of `CanvasView`
  in Draw, same `PanelContainer` chrome (free via the app's global `PanelContainer` stylebox). The
  Shape `OptionButton` became 4 icon toggle buttons (None/Square/Rect/Circle, `ButtonGroup`,
  hand-drawn glyphs following `ShapePickerPopup`'s precedent) with `ThemeProvider
  .make_tool_active_style()` as the pressed look — same accent-tinted "this is active" language
  every tool toggle in the app uses. All existing brush-state field names (`_brush_shape`,
  `_size_x_spin`, `_size_y_spin`, `_rotation_spin`, `_brush_color`, `_recipe_option`) were kept
  unchanged so `shader_tile_grid_view_test.gd` needed zero edits.
- `_PaintArea` swapped its hardcoded placeholder/grid colors for `ThemeProvider.COLOR_CANVAS_BG`/
  `COLOR_GRID`, and gained a hover-cell highlight (`COLOR_VERTEX_HOVER`, the app's dedicated cyan
  hover hue — never the accent-blue selection color) via `InputEventMouseMotion` in `_gui_input`.
- The shared `StatusBar` (visible under every ribbon view, previously never updated for Shader
  Tile — it kept showing stale Draw fields) gained `set_chunk_name`/`set_grid_size` and a
  `set_shader_tile_context(on)` toggle that hides the Draw-only fields (zoom/selection/layer/
  canvas-size) while Shader Tile is active and restores them on switching back; `cursor cell` stays
  shared (reused for the hovered paint-grid cell). `ShaderTileWorkspace` gained one new signal,
  `active_chunk_changed(name, w, h)`, fired from `edit_asset`/`_on_rename`/the delete-while-open
  path — the shell wires it straight to the two new StatusBar setters.

Gate: full suite 902/902, zero test edits.

## 2026-07-17 (2) — Shader Tiles: per-chunk undo/redo

User asked for it directly after trying the feature. Every other game-wide library here (Textures,
Border styles) deliberately has no undo — editing a recipe/style is library-level, rare, and
deliberate (see CLAUDE.md "Border styles"). That reasoning doesn't hold for a paint grid: clicking
cells is direct-manipulation click-work, the same category `EditTool`'s vertex drags are already in,
where misclicks are routine and undo is the expected safety net.

Added a plain `History` (whole-grid JSON snapshot per edit — a chunk's grid is a handful of cells,
so a diff/patch stack wasn't worth building) owned by `ShaderTileWorkspace`, scoped to whichever chunk
is currently open and cleared on switching to a different one (`edit_asset` clears when `id !=
_editing_id`) so undo can't jump across chunks. `ShaderTileGridView` stays a pure tool with zero
`History`/Settings coupling — it gained one new signal, `about_to_change(asset_id)`, emitted
synchronously right before `_on_cell_clicked`/`_on_cell_right_clicked` mutate the grid (mirrors
`ToolContext.begin_change()`'s "push before mutating" shape without the direct dependency);
`ShaderTileWorkspace._on_view_about_to_change` is the one listener that actually snapshots
`asset.grid.to_json()` at that instant, guaranteed pre-mutation since GDScript signal dispatch is
synchronous. `ShaderTileWorkspace.undo()`/`redo()` restore `asset.grid` from the popped snapshot,
invalidate the baker, re-bake, and refresh the panel/view exactly like a normal edit does.
`EditorShell._undo()`/`_redo()` (the existing Ctrl+Z/Ctrl+Y dispatch) branch on `_shader_tile_view.visible`
— one physical shortcut routes to whichever workspace's own history is active, Draw's document
`History` otherwise unchanged.

Caught one GDScript gotcha writing the test for the pre-mutation signal ordering: a lambda closure
here captures a local variable *by value*, not by reference — assigning to it from inside the lambda
does not propagate back to the enclosing test function (unlike Python/JS closures). Had to capture
into an `Array` and `.append()` instead (a reference type), same trick `test_click_emits_changed_
with_the_assets_id` already used one test up — worth remembering next time a test wants to observe a
signal's payload from outside.

**Gate**: parse check clean · full suite 902/902 green (8 new: `shader_tile_grid_view_test.gd`'s two
`about_to_change`-ordering tests + new `shader_tile_workspace_test.gd`, 6 tests covering undo/redo/
history-clear-on-switch) · EXE rebuilt (~100 MB).

---

## 2026-07-17 — Shader Tiles: runtime-shader-rendered chunks (new asset class, end to end)

New feature cluster, built in one pass after a design discussion (recorded as a plan doc, not
DEVLOG — the design reasoning itself lives in CLAUDE.md's "Shader Tiles" standing decision, this
entry just tracks what shipped). Every existing shader in this app only recolors pixels already
shaped by SVG rasterization (`ShaderCodegen.library_shader`'s marker-color match); Shader Tiles is
the first render family where the shader *generates the shape* from a small authored control-data
grid, so a game tile's rocks/rubble/foliage can deform (size/rotation/shape) and blend across cell
boundaries (metaball-style) purely at render time.

Scope, settled via user Q&A before writing any code: a **repeating tileable chunk** (not a
whole-map canvas — the game's TileMap repeats it, keeping this app's "isolated piece, game
assembles the world" split intact), **cross-cell blob overlap** (not clipped to one cell),
per-pixel params **encoded in the control texture's own color channels** (not baked shader
constants), and **runtime-mutable** (the game rewrites cells live for damage/growth — this app only
authors the initial content + shader + a documented encoding schema, same as every other game-wide
library here).

Built bottom-up in one continuous pass, each layer's tests green before the next:

1. **Data + math** — `documents/shader_tile_cell.gd` (`ShaderTileCell`: shape/size_x/size_y/rotation/
   color-or-recipe-id, two-RGBA8-texel encode/decode, quantized to the 1/255 grid a real PNG would
   store), `documents/shader_tile_grid.gd` (`ShaderTileGrid`: cell storage + `wrapped_cell` seamless-tiling
   neighbor lookup + `to_shape_image`/`to_color_image`), `features/shader_tile_sdf.gd` (`ShaderTileSdf`: pure
   square/rect/circle SDF + polynomial `smooth_union`, a GDScript reference validated by its own
   tests — including a rotation-consistency test checking a geometric invariant rather than
   re-deriving the rotation formula — before the GLSL port had to match it).
2. **Shader + offscreen bake** — `documents/shader_tile_codegen.gd` (`ShaderTileCodegen`: the
   shared runtime shader, a line-for-line GLSL port of `ShaderTileSdf`'s formulas, 3x3 neighbor sample +
   smooth-union blend + hard-nearest color pick, reusing `ShaderCodegen.recipe_function` unchanged
   for a cell linked to a texture recipe), `features/shader_tile_baker.gd` (`ShaderTileBaker`: mirrors
   `TextureBaker`'s offscreen-SubViewport/cached-by-hash idiom, but splits shader recompile
   (library-hash-keyed) from texture-uniform swap (grid-hash-keyed) since a paint edit never needs
   the former).
3. **Library + authoring UI** — `documents/shader_tile_asset.gd`/`shader_tile_library.gd`/`shader_tile_library_io.gd`
   (id/name/grid, game-wide collection + its own `shader_tile_library.json`, straight `BorderStyleLibrary`
   mirror), `ui/shader_tile_panel.gd` (`ShaderTilePanel`: docked chunk list, `TexturePanel`'s list-row shape
   trimmed to one mode), `ui/shader_tile_grid_view.gd` (`ShaderTileGridView`: brush row + click-to-paint
   canvas that always shows the actual shader-rendered live preview, never raw cell data; mutates
   the live `ShaderTileAsset.grid` in place, no clone/Save, same contract as `TextureGraphEditor`),
   `main/shader_tile_workspace.gd` (`ShaderTileWorkspace`: the coordinator, borrows the shell's
   `TextureWorkspace.library` by reference for recipe-linking, same pattern
   `BorderStylesController.setup()` already uses). Wired into `editor_shell.gd` as a third ribbon
   workspace (`View.SHADER_TILE`, alongside `DRAW`/`TEXTURES` — `_set_view` generalized from a bool to an
   enum).
4. **Export** — `documents/shader_tile_export.gd` (`ShaderTileExport`: `shader_tile.gdshader` + one shape/color
   control-texture PNG pair per chunk + `shader_tile_registry.json`, the last carrying an explicit
   `encoding` block documenting the exact channel/quantization contract so the game's own
   runtime-mutation code can write into the control texture without drifting out of sync — mirrors
   `TextureExport`'s shader+registry pairing), hooked into the shell's existing `_on_export_path`
   right alongside `_export_textures()`.

Deliberately deferred (v1 is minimal-viable, same stance as `VariantsPanel`/`AtlasExportDialog`):
in-app chunk resize (fixed at creation), and node-graph-authored shapes (fixed square/rect/circle
SDF primitives only — combining Shader Tiles with `TextureNodeTypes`' node graph would need a new
sampler2D `PortType` + a uniform-declaration mechanism that doesn't exist yet). See `TODO.md`.

**Gate**: parse check clean · full suite 894/894 green (62 new: `shader_tile_cell_test.gd`,
`shader_tile_grid_test.gd`, `shader_tile_sdf_test.gd`, `shader_tile_asset_test.gd`, `shader_tile_library_test.gd`,
`shader_tile_library_io_test.gd`, `shader_tile_codegen_test.gd`, `shader_tile_baker_test.gd`,
`shader_tile_export_test.gd`, `shader_tile_grid_view_test.gd`) · EXE rebuilt (~100 MB).

---

## 2026-07-07 — Tags Redesign direction "1a": pinned File row, pill-picker assign popup

Sourced from a claude.ai/design brainstorm doc (`Tags Redesign.dc.html`, project
`ea29e83f-edba-42b5-88a2-1277e2c4ea2c`) sketching three unpicked directions for the same-day UX
redesign above; user picked **1a — Polished**. Two changes on top of that redesign, both UI-only —
`documents/tag_schema.gd`/`AssetDocument` tag storage/merge is untouched:

1. **File row joins the Variants list.** The separate `VariantsPanel` footer "File Tags…" button
   is gone; the file's own `AssetDocument.tags` now get a pinned row at the top of the variant
   list, built from the exact same `_Row` control as a variant row (same dot/chip drawing, same
   `TagAssignPopup`). `PanelRow` gained one hook, `_show_trash()` (mirrors `_rename_enabled()`),
   so the file row can opt out of both rename and delete without duplicating `_gui_input`.
2. **`TagAssignPopup` becomes a pill-picker.** Dropped the per-key `OptionButton` for an
   `HFlowContainer` of flat `Button` pills — click a value to assign it, click the already-assigned
   one again to clear (replaces the old "(none)" dropdown entry), with a "↺ inherit" link next to
   any key holding its own override. Reused `VariantsPanel`'s own ●/○ marker-glyph idiom for
   own/inherited pill state instead of inventing new iconography. The existing inline "+ New
   value…" bridge (2026-07-07 above) moved from an `OptionButton` sentinel to a trailing "+" pill;
   a new "+ New tag type…" row at the bottom of the popup (two inline `LineEdit`s: key + optional
   first value) lets a brand-new key be created without ever leaving the popup or opening the Tags
   dock (`TagAssignPopup.new_key_requested` → `TagSchemaController.add_key_with_value`, mirrors
   `add_value_for_key`'s shape exactly). Content now scrolls (`ScrollContainer`, matching the
   design doc's own `overflow:auto`) since pill rows can wrap to more than one line — the old
   fixed-height popup estimate couldn't have absorbed that safely.

Direction 1b (merge Tag Types vocabulary into the same panel, with per-key usage dots showing which
variants set it) and 1c (kill the popup entirely, inline accordion expansion per row) were sketched
in the same doc but not picked — `ui/tags_panel.gd` (the "Tag Types" dock) needed no changes at all
for 1a, since its value-badge/inline-rename shape already matched the design almost exactly.

**Gate**: parse check clean · full suite 832/832 green (added/updated coverage in
`tag_assign_popup_test.gd`, `variants_panel_test.gd`, `tag_schema_controller_test.gd`,
`panel_row_test.gd`) · EXE rebuilt (~100 MB).

---

## 2026-07-07 — Variant Tags UX redesign: discoverability, assignment speed, visibility

Discussed and planned with the user before implementation, targeting three concrete gaps found by
re-reading the whole Tags feature end to end (see `CLAUDE.md` "Variant tags" for the full writeup):

1. **Discoverability.** `TagsPanel`'s dock lived in the Textures column, collapsed by default — a
   different screen region entirely from where assignment happens (`VariantsPanel` row glyph, in
   `right_vb`). Moved `TagsPanel` into `right_vb`, directly under Variants, defaulting expanded.
   Also: `VariantsPanel._Row`'s tag-glyph dot only drew when a canvas already had tags, leaving an
   untagged row's live click target completely invisible — now always drawn (hollow when untagged,
   filled once tagged).
2. **Assignment speed.** Assigning a brand-new value required leaving `TagAssignPopup`, finding the
   (collapsed, wrong-column) schema dock, adding the value there, then reopening the assign popup —
   a 4-popup round trip for the single most common case. Added an inline "+ New value…" sentinel to
   each key's dropdown that swaps to a `LineEdit` in place; committing calls the new
   `TagSchemaController.add_value_for_key` and `TagAssignPopup.refresh()` (rebuilds rows without
   repositioning the popup). Deliberately did *not* merge schema management into the assign popup —
   kept the existing surface separation (same grounds as the Textured-Borders
   texture-swatch-in-popup experiment cut 2026-07-04). Bulk/multi-canvas assignment stayed out of
   scope — no multi-select machinery exists on `VariantsPanel` to build on, and this bridge already
   kills the dominant real pain point; deferred shape logged in `TODO.md`.
3. **Visibility.** Both `VariantsPanel` and `TagsPanel` rows were tooltip-only for their assigned
   tags/allowed values. Added always-visible inline summaries reusing the existing
   `ThemeProvider.COLOR_KEYCAP_BG`/`COLOR_KEYCAP_TEXT` keycap-badge idiom (no new theme colors): a
   capped `key:value, key:value` chip on `VariantsPanel` rows, and up to 3 value badges + "+N"
   overflow (or a dim "no values yet" placeholder) on `TagsPanel` rows. Added
   `PanelRow._right_reserved_w()` so the shared name-ellipsis width calculation accounts for a
   subclass's own right-side glyphs — this also fixed a pre-existing bug where `VariantsPanel`'s
   20px tag-glyph column was never subtracted from the available name width.

Also fixed a data-loss trap found while tracing the delete/rename cascades: renaming a tag *value*
was delete-then-re-add only (`TagKeyEditPopup` had add+delete, no rename), and
`AssetDocument.strip_tag_value` unconditionally erases the assignment everywhere it's used — so a
value typo fix silently unassigned every variant using it, project-wide. Added a real migrating
path mirroring key rename exactly: `TagSchema.rename_value`, `AssetDocument.rename_tag_value`,
`TagSchemaController.value_renamed`/`_on_value_rename_requested`, and inline double-click-to-rename
on `TagKeyEditPopup`'s value rows (Enter/blur commits, Escape cancels — mirrors `PanelRow
.begin_rename`'s contract even though those rows are plain `HBoxContainer`s).

---

## 2026-07-06 — Atlas Export: multi-file variant baking into shared atlas pages + manifest

New feature, discussed and planned with the user before implementation. Origin question: "why
export both a final rendered atlas image AND a Godot shader — wasn't the shader just there to
render Textures at runtime?" The resolution that unblocked the whole design: the runtime
`ShaderCodegen.library_shader` marker-substitution shader and a texture atlas solve two
*orthogonal* problems — procedural-pattern substitution vs. drawcall batching via a shared
texture+material — not two steps of one pipeline. Once separated, the answer became: bake the
procedural patterns into real pixels at export time (so the shipped atlas needs zero runtime
shader) and pack everything into shared atlas pages (so the game can batch many sprites into far
fewer drawcalls). Additive — the existing per-canvas `CanvasExporter`/`SvgExporter` SVG export and
the runtime shader mechanism are untouched.

Key precedent found and reused rather than reinvented: `features/game_preview_renderer.gd`
(`GamePreviewRenderer._render`) already rasterizes a canvas via `Image.load_svg_from_string` and,
when the texture library has recipes, re-runs the raster through `ShaderCodegen.library_shader` via
an offscreen SubViewport/ShaderMaterial — 90% of "bake one canvas to final pixels" already existed.
`features/canvas_baker.gd` (`CanvasBaker`) adapts that exact shape at the canvas's actual export
resolution (`canvas_cells * px_per_cell`, not that renderer's own low-resolution preview-scale
convention).

Shipped: `documents/atlas_packer.gd` (`AtlasPacker` — pure shelf/row bin packer, `Item`/
`Placement`/`Result`, descending-height sort, padding+edge-extend gutter per item to guard against
texture-filter bleed, oversized items skipped rather than clipped) + `documents/atlas_writer.gd`
(`AtlasWriter` — pure CPU `Image.blit_rect` page composition + PNG writing) +
`documents/atlas_manifest.gd` (`AtlasManifest` — `atlas_manifest.json`, nests `VariantManifest`'s
`{filename: tags}` shape one level deeper for multi-asset scope) + `main/atlas_export_coordinator.gd`
(`AtlasExportCoordinator` — the first coordinator to load multiple `AssetDocument`s at once via
`DocumentIO.open`, one per selected file, never touching the shell's own active document) +
`ui/atlas_export_dialog.gd` (`AtlasExportDialog` — minimal-viable file/variant checklist + optional
tag filter + page-size/target-dir footer). Small supporting extractions: `CanvasExporter
.export_name` (factored out of `export_all` so both export paths share identical naming) and
`ProjectBrowser.list_all_files` (a recursive-all sibling to the UI-scoped `list_tree`). Reachable
via the toolbar's gear "More" menu (`ToolBar.MoreMenu.ATLAS_EXPORT`), alongside Canvas Size and
Keyboard Shortcuts. Full design rationale in CLAUDE.md's new "Atlas Export" Standing decision.

Two locked-in-advance decisions worth remembering: multiple size-capped atlas pages rather than one
monolithic atlas (a naive "whole game, one drawcall" reading of "atlas" overclaims — GPU max
texture dimension is a real ceiling; realistically it's one drawcall per page/material), and a JSON
manifest rather than a generated `.gd` script (matches `VariantManifest`/`TextureExport`'s existing
precedent — data stays data, inspectable and hot-reloadable).

Test-writing gotcha hit (worth remembering for any future test touching a typed `Array` of a
nested/inner class, e.g. `Array[AtlasPacker.Placement]`): `test_case.gd`'s `assert_empty`/
`assert_not_empty` unconditionally stringify the container for their fallback failure message
(`_s(container)` runs even when the assertion passes, since the message argument is built eagerly).
`var_to_str` on an empty typed array whose element type is a nested class (declared via `class X
extends RefCounted` inside another script, so it has no on-disk resource path of its own) throws
"Failed to encode a path to a custom script for an array type" as a logged engine ERROR — the test
still passes, but stderr is no longer clean. Fix: use `assert_size(container, 0)` instead of
`assert_empty(container)` for any such typed-array container; `assert_size` only stringifies the
int sizes, never the container itself.

Also corrected a stale CLAUDE.md rule while writing `AtlasExportDialog`: "pre-build UI in `.tscn`
scenes" was never actually followed — there are only two `.tscn` files in the whole project. Every
dialog/panel here (`SettingsDialog`, `TagAssignPopup`, `FileSystemPanel`, ...) is code-built in
`_ready()`. Rule text updated to match actual practice rather than aspiration.

---

## 2026-07-06 — Variant tags follow-up: add file-level tags, canvas overrides on conflict

Same day, right after Variant tags shipped (next entry down) the user said it "wasn't working" —
turned out to be a design gap, not a bug: their original ask was tags settable at **two** levels,
"set to each file art and optionally to each variant," but the first cut only implemented the
per-variant half. Added `AssetDocument.tags` (file-wide defaults, `FORMAT_VERSION` 15->16) —
`CanvasExporter.export_all` now merges `doc.tags` with each canvas's own `tags`
(`Dictionary.merge(c.tags, true)`, canvas value wins on a shared key) into the `variants.json`
manifest, so a canvas with zero tags of its own can still show up there via file-wide inheritance —
untagged-at-either-level canvases are still excluded, so a fully untagged project is unaffected.

UI: `VariantsPanel` grew a "File Tags…" footer button opening the same `TagAssignPopup` used for
per-variant assignment, just targeting `AssetDocument.tags` instead of one canvas's. Extended
`TagAssignPopup.edit()` with an optional `inherited_tags` param — when editing a canvas's own tags,
its unset keys' "(none)" option now reads "(inherit: <file value>)" instead, so it's visible
in-popup that a variant is following the file default rather than having no tag at all. `editor_shell`
tracks which of the two the popup is currently open for via a small `_editing_doc_tags` bool
alongside the existing `_editing_tags_canvas_id` sentinel.

`AssetDocument.strip_tag_key`/`strip_tag_value`/`rename_tag_key` (the schema-removal cascades) were
extended to also touch the file-wide `tags` dict, not just each canvas's — a schema key deletion
now genuinely removes it everywhere it could be set.

---

## 2026-07-06 — Variant tags: project-wide key/value vocabulary for exported SVG lookup

New feature: tag each Variant (`DocumentCanvas`) with key/value pairs (facing: north, equip:
sword, ...) so the stronghold game can pick the right exported SVG by entity state instead of
guessing from filenames. User explicitly wanted the vocabulary itself **project-wide** — one
shared set of keys/values reused across every `.svgart` asset — not per-entity like `Palette`, so
it's modeled as a third game-wide library alongside Textures/Border styles rather than living on
`AssetDocument`.

Shipped: `documents/tag_schema.gd` (`TagSchema` — key is its own identity, no numeric id, since it
travels verbatim into the export manifest) + `documents/tag_schema_io.gd` (own `tag_schema.json`,
mirrors `BorderStyleLibraryIO`) + `main/tag_schema_controller.gd` (`TagSchemaController`, its own
`Autosaver` + the `TagsPanel` dock + `TagKeyEditPopup`) + `DocumentCanvas.tags` (the per-variant
assignment, `FORMAT_VERSION` 14->15) + `documents/variant_manifest.gd` (`VariantManifest.write` —
the `variants.json` manifest `CanvasExporter.export_all` now writes alongside the SVGs, skipped
entirely when no canvas has any tags) + `ui/tag_assign_popup.gd` (`TagAssignPopup`, opened from a
small tag-glyph on a `VariantsPanel` row). Full design rationale in CLAUDE.md's new "Variant tags"
Standing decision.

One addition beyond the original plan: `TagSchema.rename_key`/`AssetDocument.rename_tag_key` — a
tag key has no separate id to rename around (unlike a `BorderStyle`), so without a rename path a
typo at creation time would be permanent (delete+recreate only). Rename lives on `TagsPanel`'s row
itself via the inherited `PanelRow` inline-rename idiom, not a popup field.

Gotcha hit while wiring autosave: `AssetDocument.changed` is connected *only* to `CanvasView`'s
`queue_redraw` — it does not mark the document dirty for autosave. Every new tag-mutation handler
in `editor_shell.gd` calls `_doc_saver.mark_dirty()` explicitly, same pattern as
`_on_grid_cells_changed`/`_on_curved_faces_changed` for other non-undo document-field edits. Worth
remembering for any future per-canvas metadata field — `doc.emit_changed()` alone is not enough to
get it saved.

Also caught a GDScript lambda gotcha while writing `tags_panel_test.gd`: a lambda closure captures
outer *local* variables by value at creation time, not by reference — `var got := 0; ...connect(func(): got += 1)`
never updates the outer `got` (int is a value type). The rest of the test suite dodges this by
accumulating into an `Array`/`Dictionary` instead (mutating shared reference-type data works fine
under the same by-value capture). Fixed by matching that existing convention.

---

## 2026-07-06 — Rename "Canvases" dock to "Variants"

Naming feedback on the same-day multi-canvas work: "Canvases" read wrong for the user-facing
concept (a creature's facings, a furniture orientation, an equip state). Renamed the presentation
layer only — `ui/canvases_panel.gd` → `ui/variants_panel.gd` (`CanvasesPanel` → `VariantsPanel`),
dock title "Canvases" → "Variants", "+ Add Canvas" → "+ Add Variant", default row label
"Canvas %d" → "Variant %d". Left the domain model's own naming alone (`DocumentCanvas`,
`AssetDocument.canvases`, `add_canvas`/`remove_canvas`/`rename_canvas`, `editor_shell.gd`'s
`_switch_canvas`/`_refresh_canvases`/`_on_canvas_*` handlers) — "canvas" is still exactly right
there (a real topology/drawing surface); "Variant" is specifically the *label* for what that
canvas represents to the artist, not a rename of the underlying concept.

---

## 2026-07-06 — Cut ExportOutput/CanvasTransform entirely: canvas name IS the export identity

Same day, third pass at the multi-canvas feature. After cutting Composite (previous entry, same
day), the user pushed back on what remained too: the `ExportOutput`/`CanvasTransform` layer (one
canvas exporting as several rotated/flipped variants) still didn't match their model. Their point:
"it will NEVER be the case that a simple TRANSFORM change would be enough — the artist would
always need to draw new forms, and maybe reuse same palette variables." Confirmed and agreed —
there's no scenario where an artist wants a mechanically-derived variant instead of drawing the
real thing, so an Output-as-distinct-from-Canvas indirection layer never earns its complexity.
Collapsed the two concepts: a `DocumentCanvas`'s own `name` field is now its export identity,
period.

Deleted `documents/export_output.gd`, `documents/output_exporter.gd`, `features/canvas_transform
.gd`, `ui/output_edit_popup.gd`, `ui/outputs_panel.gd` + their tests. Added
`documents/canvas_exporter.gd` (`CanvasExporter.export_all(doc, target_dir)` — one
`<canvas.name>.svg` per canvas; a single unnamed canvas exports as the document's own name, so the
common non-variant case behaves exactly as before). `AssetDocument` dropped `outputs`/
`next_output_id`/`add_output`/`remove_output`/`rename_output`/`get_output` entirely — `outputs`/
`next_output_id` in an old file are now just silently unread, no migration needed (removing an
unused key is inherently backward-safe, unlike the flat-vs-nested `canvases` shape change, which is
still the one real migration branch). `FORMAT_VERSION` 13 → 14. `CanvasesPanel` gained the
"Export All" button that used to live on the now-deleted `OutputsPanel` — renaming a canvas row
renames its export file. `Palette` (previous entry) is entirely unaffected — it was never coupled
to Output/Transform, living on `AssetDocument` itself and shared across canvases regardless of how
each one gets exported.

Regenerated `projects/sample_variant_demo.svgart` (`tools/seed_sample_variant_demo.gd`) once more:
two independently hand-drawn canvases, `chair_north` and `chair_east` (the corner coordinates for
the second are computed inline in the seed script for a legible mirrored demo, but that's a
one-off authoring convenience in a throwaway generator script, not a reusable in-app feature —
CanvasTransform itself is gone), both linking the same "wood" palette color. 738 tests green.

---

## 2026-07-06 — Cut Composite outputs; add a per-entity named Palette

Real-world feedback on the multi-canvas/variant-outputs feature (shipped earlier the same day)
after the user actually tried it: the Composite case — baking 2+ canvases into one output, demoed
as a "chair" + "cushion" glued together — didn't match the real need. Restated: one entity, several
visual variants driven by real-time game status (facing, damage state, equip state); each variant
is its own complete drawing, never assembled from separate glued-together parts. What should carry
over between variants isn't merged geometry, it's shared paint — the user specifically named
Colors, Textures, and Borders. Textures/Borders already had this property (game-wide libraries + an
id link with a resolved-cache convention); the gap was Colors.

**Cut Composite**: `ExportOutput` flattened from `{id, output_name, layers:[{canvas_id,transform}]}`
to `{id, output_name, canvas_id, transform}` — every Output is Direct or Transformed, one canvas,
no merging. Deleted `features/composite_builder.gd` + its test. `OutputExporter.resolve()`
simplified to a single `CanvasTransform.apply` + `wrap_canvas`, no composite branch.
`ui/output_edit_popup.gd` dropped its multi-row layer list for one canvas picker + one transform
picker. `ExportOutput.from_json` tolerates the old nested shape (takes `layers[0]`) since real
files — including the user's own sample — were already saved in it.

**Added `documents/palette.gd`** (`Palette`, mirrors `BorderStyleLibrary`'s id-keyed-collection
idiom but lives on `AssetDocument` itself, per-entity): named `ColorEntry{id,name,color}` slots +
`texture_recipe_ids`/`border_style_ids` (a curated shortlist into the existing game-wide libraries
— UI for that shortlist deferred, see `TODO.md`). `FaceData.palette_color_id` (-1: unlinked) links
a face's fill to an entry, same resolved-cache convention as `EdgeData.style`.
`FaceStore.link_palette_color`/`unlink_palette_color` mirror `set_fill`/`clear_gradient`.
`AssetDocument.set_palette_color(id, color)` is the one genuinely new behavior: walks *every*
canvas re-resolving `fill` on every linked face — editing the palette once updates every variant.
`ToolContext.palette_color` + a branch in `PaintTool`'s flat-fill path; picking a raw toolbar color
clears it back to -1. New `ui/palette_panel.gd` (`PalettePanel`, mirrors `BordersPanel`'s row-list
shape, lives in the Textures/Borders dock column) + a third `_editing_palette_color_id` sentinel in
`editor_shell.gd` demuxing the shared `ColorEditPopup`'s commit/cancel signals (live-preview
re-resolves cross-canvas on every drag tick).

`FORMAT_VERSION` 12 → 13. Regenerated `projects/sample_variant_demo.svgart` (`tools/
seed_sample_variant_demo.gd`): dropped the "cushion" canvas/`chair_with_cushion` output, kept
`chair_north` (Direct) + `chair_east` (Transformed), added a "wood" palette color linked to the
chair's face. Verified headlessly (throwaway script, not committed): editing "wood" and
re-exporting changes the fill in both `chair_north.svg` and `chair_east.svg` consistently — the
concrete behavior the whole feature exists for. 764 tests green (new: `palette_test.gd`; extended:
`asset_document_test.gd`, `face_data_test.gd`, `face_store_test.gd`, `paint_tool_test.gd`,
`export_output_test.gd`, `output_exporter_test.gd`, `output_edit_popup_test.gd`; new
`palette_panel_test.gd`; deleted `composite_builder_test.gd`).

Also fixed a real bug from the earlier entry the same day: the Canvases/Outputs `DockSection`s were
created without `expand_when_open=true` (unlike Layers, which has it) — their row lists existed
correctly in the tree (confirmed by the first, insufficient headless check, which only asserted
`get_child_count()`) but were laid out at ~zero height, so nothing rendered. Root-caused by
re-running the actual exported EXE headlessly (not just source) with the user's own real
`settings.cfg` (confirms session-restore reopens the exact file) and printing row *sizes*, not just
counts — `size (238, 35)` before the fix vs `(238, 222)` after. Also improved the FileSystem dock
per user feedback: a filled/tinted (`ThemeProvider.COLOR_FOLDER`) folder glyph instead of a
thin outline indistinguishable from a file's, plus `PanelRow._ellipsized` (shared by every dock
row) so a truncated name gets a trailing "…" and a hover tooltip instead of a hard mid-glyph clip.

---

## 2026-07-06 — Multi-canvas assets + variant outputs (rotation/facing/baked equip combos)

Built to hold everything needed for a family of near-identical assets — furniture rotations,
creature facings, baked equip combos — in one project file instead of a separate `.svgart`/`.svg`
pair per variant. See `CLAUDE.md` "Multi-canvas assets + variant outputs" for the full design;
summary of what landed:

- New `documents/document_canvas.gd` (`DocumentCanvas`): one independent topology (the four
  SRP stores + `canvas_cells`/`px_per_cell`/`curved_faces`/`mirror_on`/`preview_states`/
  `reference`) — exactly the shape `AssetDocument` itself used to be.
- `AssetDocument` restructured to own `canvases: Array[DocumentCanvas]` + `active_canvas_id` +
  `outputs: Array[ExportOutput]`, with its old fields (`vertices`/`edges`/`faces`/`layers`/etc.)
  turned into computed properties forwarding to the active canvas — confirmed via grep that no
  call site anywhere reassigns those fields directly (only scalars like `canvas_cells` are ever
  reassigned, always via `doc.<field> = value`), so this needed zero edits to the ~290 existing
  call sites in `features/`/`ui/`/`main/`. `FORMAT_VERSION` bumped 11 → 12; `from_json` gained
  exactly one real conditional (`d.has("canvases")`) to migrate a legacy flat file into canvas id 0.
- New `documents/export_output.gd` (`ExportOutput` + nested `Layer`): an ordered
  `(canvas_id, CanvasTransform.Kind)` stack — 1 entry/no transform = Direct, 1 entry/a transform =
  Transformed, 2+ entries = Composite, one shape instead of a `kind` enum with three branches.
- New `features/canvas_transform.gd` (`CanvasTransform`): pure rotate/flip of a whole
  `DocumentCanvas` (vertex positions as points, edge `cp1`/`cp2`/gradient `p0`/`p1` handled as
  vectors vs. points respectively) — exact-integer, no rounding, since a square grid rotated/
  flipped around its own center always lands back on the lattice.
- New `features/composite_builder.gd` (`CompositeBuilder`): pure merge of several canvases —
  remaps vertex/edge/face/layer ids per source (the one genuinely new piece of logic, no existing
  precedent to lean on) so same-numbered ids across canvases never collide; layers append
  bottom-to-top in the caller's list order.
- New `documents/output_exporter.gd` (`OutputExporter`): `resolve()`/`export_all()`, wraps a
  transformed/merged canvas in a throwaway `AssetDocument` via new `AssetDocument.wrap_canvas` —
  `SvgExporter`/`SvgWriter` needed **zero** changes, confirmed by `tests/unit/svg_exporter_test.gd`
  needing no edits at all. Empty `doc.outputs` falls back to one synthesized (never-persisted)
  Direct export named after the document, so a plain single-asset project's export behaves exactly
  like before.
- New minimal UI: `ui/canvases_panel.gd`, `ui/outputs_panel.gd`, `ui/output_edit_popup.gd` (a
  Save/Cancel form, not click-outside-commits like `ColorEditPopup`, since it edits several
  structural fields — name + an ordered canvas/transform list — at once). `editor_shell.gd` gained
  `_switch_canvas`/`_refresh_for_active_canvas` (factored out of `_adopt_document`'s existing tail)
  and `_export_all_outputs`.
- 740 tests green (add: `document_canvas_test`, `canvas_transform_test`,
  `composite_builder_test`, `export_output_test`, `output_exporter_test`, `canvases_panel_test`,
  `outputs_panel_test`, `output_edit_popup_test`; extended `asset_document_test`). A handful of
  pre-existing `asset_document_test.gd` cases tested sub-canvas-level JSON-shape fallback
  tolerance (legacy missing `mirror_on`/`reference`/`curved_faces`/`preview_states` keys) by
  erasing top-level keys from `AssetDocument.to_json()` — now nested under `canvases`, those
  erasures were no-ops, silently weakening (or in three cases, breaking) the tests. Moved that
  coverage into `document_canvas_test.gd` operating directly on `DocumentCanvas.to_json()`'s own
  (still-flat) shape, since that's genuinely where the fallback logic lives now.
- Known v1 gap, not solved: a source canvas with `mirror_on = true` **and** sketchy/dashed strokes
  reflects its slave-edge wobble across an axis computed at `SvgExporter` render time from
  `canvas_cells`/`EdgeData.mirror_of`, not from (rotated) vertex positions — a 90°/270°-rotated
  Transformed output of such a canvas may render that wobble slightly off.

---

## 2026-07-06 — Live gradient preview swatches on the toolbar

Extended yesterday's flat-color swatch treatment to the Linear/Radial toolbar buttons: each now
shows a real rendered gradient preview (`ToolBar.set_gradient_preview`, two read-only `TextureRect`s
beside the buttons) instead of `ToolButton`'s static hand-drawn fade-rect/ring glyphs.

Discovered along the way that `ToolContext.gradient` (the "paint next" template) was write-once —
only `.kind` ever changed, via the toolbar buttons; `.stops` stayed frozen at the coded white→
transparent default forever, since every on-canvas gradient edit (`PaintTool`'s stop drag/insert/
remove, `GradientEditSession`'s popup commit) mutated only the specific face's own gradient, never
the shared template. A preview swatch would have been static and useless without fixing that, so
added `ToolContext.sync_gradient_template(fg)` (clones kind+stops, emits new
`gradient_template_changed` signal) called from the three commit points where a face's stops
actually change: `PaintTool.on_secondary` (remove), `PaintTool.on_released`'s `STOP` branch (drag/
insert), `GradientEditSession.commit()`. Axis-only handle drags don't touch stops, so they're
excluded — same carve-out `_paint_gradient`'s same-kind restyle already uses.

The template's kind+stops now persist across restarts too (`SettingsKeys.UI_GRADIENT_TEMPLATE`,
new `Settings.get_dictionary`/`set_dictionary` pair mirroring the existing `get_string_array`/
`set_string_array` shape) — same treatment as `UI_PAINT_COLOR`. Persisting/rebaking is driven by
the dedicated `gradient_template_changed` signal (plus a direct call from the toolbar's kind-click
branch, which has no face to sync from), not the generic `_after_model_change()` — that fires on
every edit app-wide, which would mean a disk write on totally unrelated edits.

`GradientBaker.get_texture()`'s bake body was extracted into a shared `_bake(fg, kind_override,
size)`, reused by a new `get_preview_texture(fg, kind_override)` — cached per kind (not per face id,
since there's only ever one template) so the Linear and Radial swatches can each preview the same
current stops in their own fill mode regardless of which one is presently active.

Preview is deliberately read-only, no click interaction — unlike the flat swatch's
`ColorPickerButton`, a gradient has multiple stops, and this codebase already rejected a popup-based
stop-list editor in favor of on-canvas direct manipulation (see "Gradient fills" below).

---

## 2026-07-05 — Fold Paint dock into the toolbar

Removed the right dock's "Paint" `DockSection`/`ColorPanel` (a flat-color swatch + a Linear/Radial
"Gradient kind" toggle) entirely — redundant floor space now that which brush is active (flat vs.
gradient) already lives on the toolbar. Both controls moved directly into `ToolBar`:

- A thin `ColorPickerButton` swatch (`ToolBar._swatch`, 18px wide × full button height) sits beside
  the Paint button in its own row. `set_paint_color`/`get_paint_color`/`open_color_picker` mirror
  `ColorPanel`'s old API; `color_changed` replaces its signal of the same name. The texture-marker
  collision warning (previously a label under the swatch) is now a tooltip + warning-colored border
  outline on the swatch itself (`set_color_warning`).
- The single Gradient button split into two — **Gradient Linear** and **Gradient Radial**
  (`Btn.GRADIENT_LINEAR`/`GRADIENT_RADIAL`, `Glyph.GRADIENT_LINEAR` keeps the old fade-rect glyph,
  `GRADIENT_RADIAL` is new concentric-ring fade) — each with its own rebindable shortcut
  (`ShortcutActions.TOOL_GRADIENT_LINEAR` default `U`, `TOOL_GRADIENT_RADIAL` default `Shift+U`,
  replacing the single `TOOL_GRADIENT`). Both still route to `ToolController.Id.GRADIENT`/the same
  `PaintTool` instance and stay in the toolbar's single `ButtonGroup`; `editor_shell._on_toolbar`
  sets `ctx.gradient.kind` from which one was pressed. Since two `Btn` values now map to the same
  `ToolController.Id`, `_current_btn()`/the GG-double-tap/`U` keyboard jump can no longer use a
  blind `_BTN_TO_TOOL.find_key(id)` — added `_gradient_btn_for_kind()` (mirrors the existing
  `Id.EDIT` special case) so the toolbar highlight and keyboard shortcuts land on whichever kind is
  actually current, instead of always resetting to Linear.

Kept the toolbar flat, no new grouping box/label around the swatch or the two Gradient buttons —
per the same-day revert of tool-column grouping labels.

---

## 2026-07-05 — Fix: opaque PopupPanel background centralized in ThemeProvider

Follow-up to the dock panel UX audit. Checked whether other popups share the translucent-background
bug `ColorEditPopup` had before its fix (2026-07-04 (5)): all 7 `PopupPanel` subclasses
(`ColorEditPopup`, `SettingsDialog`, `ShortcutsDialog`, `ShapePickerPopup`, `CanvasSizePopup`,
`TileGridScalePopup`, `NodeSearchPopup`) confirmed affected — none overrode the panel stylebox, and
`ThemeProvider.make_theme()`'s existing stylebox only targeted `PanelContainer`, not `PopupPanel`.
Fixed once, centrally: `make_theme()` now also sets a solid `StyleBoxFlat` for `"panel"`/
`"PopupPanel"`, inherited by every popup in the app via the theme `editor_shell` already assigns
itself. Removed `ColorEditPopup`'s now-redundant per-instance override (added just yesterday) —
one shared fix instead of six more one-off copies.

---

## 2026-07-04 (6) — Dock panel UX audit: BordersPanel joins DockSection, shared row hover/active paint

User asked for a wider pass: audit all dock panel components for consistency, consider
layout/grouping changes, and hunt for other hover/click bugs like the Borders flicker fixed
earlier today. Went through Plan mode with 3 Explore agents first (consistency survey, footgun
hunt, layout/column survey) before touching anything — see the plan file this session for the
full writeup. Findings and fixes:

- **Footgun audit: clean.** No other instance of the Borders-flicker bug class (an overlapping
  `Control` toggling `.visible` from a parent's `mouse_entered`/`mouse_exited`) exists anywhere in
  the UI code — `PanelRow`'s hand-drawn-glyph + manual-hit-test idiom is the only hover-reveal
  pattern in use elsewhere, and it's safe by construction. Added `accept_event()` to
  `BordersPanel._Row`/`_NoneRow._gui_input` while in the file anyway, matching every other row
  type's convention (low risk today — no global click-away listener exists — but future-proofing).
- **Layout/grouping: confirmed no change needed there.** Folding Textures/Preview into the right
  dock was already tried and reverted (2026-07-02 (15) → 2026-07-03) after user testing showed dead
  space around the canvas; now a `CLAUDE.md` standing decision, not revisited. The one real
  structural outlier was `BordersPanel` being the only right-dock section NOT wrapped in a
  `DockSection` — it hand-rolled its own accordion header/collapse state, duplicating
  `DockSection`'s exact header styling. Fixed: `DockSection` gained `set_subtitle(text)` (appends
  "— text" to the header without touching collapse state/persistence); `BordersPanel` dropped
  `_header_btn`/`_collapsed`/`_set_collapsed`/`_update_header_text` entirely and gained
  `active_name_changed(name)`, emitted from `refresh()`/`set_active()`; `editor_shell
  ._build_draw_view()` now wraps it in `DockSection.new("Borders", _borders, false)` and wires
  `_borders.active_name_changed.connect(section.set_subtitle)` — same active-style-name-in-header
  behavior as before, but every right-dock section is now uniformly a plain content Control inside
  a `DockSection`, no exceptions.
- **Consistency: closed the biggest gap — Borders/Texture-list rows had no hover feedback at all**
  and used a full-row `modulate` tint for "active" instead of `PanelRow`'s accent-wash-background +
  left-stripe convention (used by Layers/FileSystem). Added `ThemeProvider.draw_row_state_bg(node,
  rect, is_active, is_hovered)` (lifted verbatim from `panel_row.gd`'s old inline paint code, now
  named constants `ROW_HOVER_ALPHA`/`ROW_ACTIVE_ALPHA`) and pointed `PanelRow`, `BordersPanel._Row`/
  `_NoneRow`, and `TexturePanel._Row` (list mode only — grid-mode thumbnail tiles keep their
  existing modulate-only tint, a reasonable icon-grid convention, not part of this fix) at the same
  helper. Also added matching `add_theme_constant_override("separation", …)` to Borders'/Texture's
  list containers (Layers/FileSystem already had it) and a `ThemeProvider.COLOR_WARNING` constant
  replacing `ColorPanel`'s inline warning-red literal.
- **Deliberately left alone**: forcing `BordersPanel`/`TexturePanel` rows to literally
  `extends PanelRow` (their content is a full-bleed line-preview/thumbnail Control, not
  `PanelRow`'s "icon glyphs at a fixed x" shape — sharing just the paint helper gets the visual
  consistency without a forced inheritance change); `ReferencePanel`'s bare label vs. `ColorPanel`'s
  header-styled one, and `LayersPanel`'s ad-hoc dim-alpha vs. `ReferencePanel`'s native `.disabled`
  — different widget roles/mechanisms, not a clean unification.

---

## 2026-07-04 (5) — Fix: border style editor's double scrollbar; removed border texture-swatch picker

User reported the border style editor popup (`ColorEditPopup.edit_border`) still looked broken —
both a vertical *and* horizontal scrollbar. Root cause: its `ScrollContainer` defaulted to
`SCROLL_MODE_AUTO` on both axes, and the texture-recipe swatch row (one fixed-size `Button` per
registered texture, unwrapped `HBoxContainer`) grew wider than the popup's fixed 320px width once a
library had more than a handful of recipes, triggering the horizontal bar. Fixed the container
directly (`scroll.horizontal_scroll_mode = SCROLL_MODE_DISABLED`, same fix `TexturePanel` already
uses for the identical reason) — vertical-only, content stretches to the popup's width instead.

User also asked to drop the ability to put a procedural texture pattern on a border at all (the
swatch-picker row was the single biggest source of the overflow, and nobody had asked for the
feature since it shipped earlier today — see 2026-07-04 (3)). Removed end to end:
- `ColorEditPopup`: deleted the texture-swatch row, `set_texture_resolver`, `_refresh_texture_
  swatches`, `_update_texture_swatch_highlight`, `_on_texture_baked`, and `_StylePreview`'s
  `recipe`/`texture`/`tiling` fields.
- `BordersPanel`: deleted `set_texture_resolver`/`_on_texture_baked` and `_Preview`'s
  `library`/`baker` fields — a row's line-preview is always a flat/sketchy/dashed line now.
- `BorderStylesController.setup()` dropped its `texture_library`/`texture_baker` params entirely.
- `CanvasView._edge_needs_ribbon`/`_draw_ribbon_edge` no longer check `_texture_library` for edges
  (faces are unaffected — `_draw_face_fill` still does). `SvgExporter._edge_svg`/`_ribbon_edge_svg`
  dropped their `texture_library`/`recipe` params and the marker-color `<polygon>` branch entirely;
  `SvgExporter.to_svg`/`SvgWriter.write` lost their now-fully-dead `texture_library` param.

Bug found while doing that cleanup: with the texture branch gone, `_draw_ribbon_edge` (and its
`BordersPanel`/`ColorEditPopup` preview twins) fell back to a plain `draw_polyline` for the
non-textured case — which never applied `cap`/`join` at all (Godot's polyline draw has no cap/join
concept). That meant Cap/Join were already *dead controls* before today: the only path that ever
rendered them via `StrokeRibbon.build_polygon` (the one geometry actually cap/join-aware) was gated
behind "and a texture is picked." Fixed by always building the ribbon polygon once in the
dashed/multi-line path, dropping the texture condition — cap/join now render in canvas preview, the
Borders dock row preview, and the style editor's live preview, matching what already exported
correctly to SVG.

---

## 2026-07-04 (4) — Fix: Borders dock delete button flicker; moved delete into the style editor popup

User reported the Borders dock's row-level ✕ (hover-reveal delete) flickered on hover and its click
didn't register. Root cause: `BordersPanel._Row` toggled `.visible` on the overlapping `_delete_btn`
from the row's own `mouse_entered`/`mouse_exited`. Godot recomputes which control is topmost under
the cursor whenever an occluding child's visibility changes; showing the button occludes the row,
which fires the row's `mouse_exited`, which hides the button again, which un-occludes the row,
which fires `mouse_entered` again — an infinite loop, hence the flicker, and the click landing
mid-flip never reliably hit the button.

First fix: swap `.visible` toggling for `modulate.a` fading (alpha doesn't participate in Godot's
mouse-picking, so no hover-recompute loop). Tests passed and the flicker was confirmed gone — but
the user tried it again and said it still wasn't working reliably, so rather than keep debugging an
overlapping-Button-on-a-hover-toggled-row design, the button was removed from the row entirely.

Delete now lives inside `ColorEditPopup`'s `edit_border` mode as a "Delete style" button
(`border_delete_requested` signal → `BorderStylesController._on_delete_from_popup` → the existing
`_on_delete_requested` unlink-then-remove-from-library logic, unchanged). No arm/confirm dance
needed there since opening the popup is already a deliberate double-click. `BordersPanel._Row` lost
`_delete_btn`/`_armed`/`delete_pressed` entirely — just the line-preview + click/double-click.

Also fixed while in there: `ColorEditPopup` (a `PopupPanel`) had no explicit theme override, so it
inherited the engine's default (semi-transparent) panel style — hard to read over canvas art. Added
a solid `StyleBoxFlat` (`ThemeProvider.COLOR_PANEL_BG`) via `add_theme_stylebox_override("panel", …)`
in `_ready()`.

See CLAUDE.md "Border styles" for the standing note on why a future row-hover-delete should copy
`PanelRow`'s hand-drawn-glyph pattern instead of an overlapping `Button`.

---

## 2026-07-04 (3) — Textured Borders: procedural texture patterns + dash/cap/join/multi-line strokes

User asked to expand Border styles' capabilities, UI, and UX, drawing on how comparable game-art/
vector tools (Figma, Illustrator, Photoshop stroke panels) treat dash/cap/join/multi-line as
baseline stroke capability. This closes the two things `BorderStyle` was explicitly left
extensible for but never built (see the 2026-06-29 "Border styles" and "Handmade-like lines"
entries): edge-stroke *textures* and dashed/dotted strokes.

**Key design call, made with the user up front**: texture orientation is **world-anchored**
(absolute world/pixel-position UV) rather than path-flowing/arc-length. Tradeoff: the pattern
won't rotate to follow a bent/diagonal edge (same known limitation a mirrored textured face
already has). Payoff: a textured border rasterizes pixel-for-pixel like a textured face, so the
*entire* existing Texturized-colors pipeline (`TextureLibrary.recipe_for_color`,
`ShaderCodegen.library_shader`, `TextureBaker`, `TextureExport`) needed **zero changes** — a
border becomes texturable purely because its resolved stroke color matches a registered marker,
exactly like a face's fill. Confirmed by reading `SvgExporter._face_svg`: a face already exports
as a flat marker-colored fill with no texture-specific code at all, since the game's shared
`textures.gdshader` matches by *rasterized pixel color*, blind to whether that pixel came from a
face or a border. The only genuinely new code needed was turning a stroke's centerline into a
fillable polygon — a line has no polygon to fill/UV-map, unlike a face's loop.

**New pure geometry** (`features/dash_splitter.gd`, `features/stroke_ribbon.gd` — same
zero-dependency style as `SketchStroke`): `DashSplitter.split(base, dash_length, dash_gap)` walks
a polyline by cumulative arc length into "on"/"off" runs (0/0 = solid, unchanged fast path).
`StrokeRibbon.offset(base, distance)` is a cheap per-point-normal translated copy (used directly
for the non-textured multi-line/double-stroke path); `StrokeRibbon.build_polygon(base, width, cap,
join)` builds a real closed ribbon polygon — two offset side rails with join geometry at interior
bends (miter, falling back to bevel past `MITER_LIMIT` or on a near-180° reversal; round; bevel)
and cap geometry at both ends (butt/round/square).

**Model**: `BorderStyle`/`EdgeData` both gained `dash_length`/`dash_gap`/`cap`/`join`/
`line_count`/`line_gap`, defaults chosen to reproduce today's hardcoded export literals exactly
(`Cap.ROUND`/`Join.ROUND`, matching the old hardcoded `"round"`), so every pre-existing document/
style is byte-identical on load/export. `AssetDocument.FORMAT_VERSION` bumped 9→10 — documentation
only, confirmed by reading `EdgeData.from_json`, which never branches on the stored version, only
`.get(key, default)` per field.

**Rendering** (`CanvasView`): a new `_edge_needs_ribbon(e)` predicate (dashed, or multi-line, or
resolved stroke matches a texture marker) gates a new, more expensive `_draw_ribbon_edge` path —
every edge that doesn't use any of these new capabilities takes the *exact* pre-existing fast path
(`draw_line`/`draw_polyline`/sketchy loop), zero behavior change for every document that exists
today. The ribbon path's pipeline: `SketchStroke.passes` (unchanged) → `StrokeRibbon.offset` ×
`line_count` (centered parallel copies) → `DashSplitter.split` per copy → each "on" segment either
a flat `draw_polyline`/`draw_polygon`, or — when textured and baked — `draw_colored_polygon` with
UVs from `_face_uvs` **completely unchanged**, since it was already a pure function of screen-space
points, not face-specific.

**Export** (`SvgExporter`): the identical pipeline in export-px, emitting a filled
`<polygon fill="#markerhex">` for the textured case (mirrors `_face_svg`'s own literal-marker-fill
pattern exactly — no new export-contract code needed) or plain `<path>`/`<line>` elements with
`stroke-dasharray`/parametrized `stroke-linecap`/`stroke-linejoin` for the non-textured
dashed/capped/joined/multi-line case. Deliberately did NOT use native SVG `stroke-dasharray` for
the *textured* case (a dashed stroke would likely also rasterize correctly) — guarantees
pixel-parity with the already-proven face-fill texture path rather than betting on
stroke-vs-fill rasterization equivalence in thorvg, the same risk-averse call this project already
made once (rejecting an editor-side raster trick for mirrored textured faces, see 2026-07-03 (8)).
`to_svg`/`SvgWriter.write` grew an optional trailing `texture_library` param (default `null`,
every existing call site/test unchanged); `GamePreviewRenderer` now passes its own `library`
through, so the in-app game-preview panel shows textured borders correctly with no other change —
strongly validating the "falls out almost for free" framing.

**UI**: `ColorEditPopup.edit_border` gained cap/join segmented-button rows, a dash-preset dropdown
(Solid/Dashed/Dotted/Custom, driving length/gap spinboxes), a line-count/gap row, and a
texture-recipe swatch picker (baked thumbnails via the existing `TiledPreviewRect`) — clicking a
swatch just sets the color picker to that recipe's marker color, riding the *existing*
`color_previewed` wiring with no new signal. A new `_StylePreview` inner widget draws a synthetic
bent sample through the same ribbon/dash pipeline live while editing, so cap/join is visible even
though a real straight 2-point edge has nothing for "join" to act on. `BordersPanel`'s row preview
got the same treatment (`set_texture_resolver`). Two real bugs caught only by the test suite:
seeding the cap/join toggle buttons via `.button_pressed = true` fired the outward preview signal
during seeding (fixed with `set_pressed_no_signal`, `BaseButton`'s no-signal setter, same idea as
`SpinBox.set_value_no_signal` the file already used); and setting `ColorPicker.color = x` directly
does *not* emit `color_changed` in this engine version, so a texture-swatch click silently did
nothing until the handler explicitly called `_on_picker_changed` too.

**Deferred** (flagged in code + here, not silently swallowed): true arbitrary-angle miter joins
fall back to bevel past `MITER_LIMIT`, by design; cross-edge corner joins (two separate `EdgeData`
records meeting at a shared vertex) are out of scope, same independent-draw behavior as before; a
solid (non-dashed/non-multi-line/non-textured) curved/sketchy edge with a non-default `join`
exports correctly but won't change the live canvas preview (ribbon path isn't triggered for join
alone); only a 2-number `(dash_length, dash_gap)` pair is modeled, not SVG's full dash-array
generality.

647 tests pass (2 new suites — `dash_splitter_test.gd`, `stroke_ribbon_test.gd`,
`border_styles_controller_test.gd` [no prior dedicated suite for that coordinator] — plus every
touched file's suite extended); parse clean; EXE builds.

---

## 2026-07-04 (2) — Texture Graph Editor: per-node preview thumbnails, slider params, tooltips

User asked how to make the texture graph friendlier to newcomers unfamiliar with shaders, calling
out live previews between nodes and sensible slider ranges as concrete examples. Three additions:

- **Per-node preview thumbnails.** `TextureGraph.topo_sort_from(root_id)` (`texture_graph.gd:118`)
  was already root-agnostic, not Output-node-specific, so `ShaderCodegen.recipe_function`'s
  node-emission loop was factored out into a shared `_emit_nodes`, reused by a new
  `ShaderCodegen.node_preview_shader(recipe, node_id)` — builds a standalone
  `vec4 preview_<id>(vec2 uv)` rooted at any node, casting FLOAT/VEC2 outputs to vec4 (magenta
  fallback for a missing node or a cycle, mirroring `recipe_function`'s own). `TextureBaker` grew a
  parallel node-scoped bake path (`get_node_texture`/`invalidate_node`/`invalidate_all_nodes`, keyed
  by `Vector2i(recipe.id, node_id)`, `node_baked` signal) reusing the same offscreen
  `SubViewport`/serialized queue. `TexturePanel`'s inline `_Thumb` (2×2-tiled swatch draw) was
  lifted out to standalone `ui/tiled_preview_rect.gd` (`TiledPreviewRect`) so both the recipe-list
  dock and the new per-node thumbnail share one draw path. The thumbnail lives *inside*
  `TextureNodeUI`'s existing output row (wrapped in an `HBoxContainer` with the "out" label) rather
  than as a new row above it — keeps row-index == slot-index intact, so no other `set_slot` call
  needed renumbering. `TextureGraphEditor` requests a preview for every `_node_uis` entry after
  `_rebuild_graph_edit()` and on a debounce timer (`_preview_debounce_timer`, 0.15s) off
  `_emit_changed()` — needed because the new slider (below) fires `value_changed` continuously
  while dragging, and undebounced would've queued a whole-graph bake plus one per node on every
  motion event.
- **Slider + spinbox param widgets with per-param ranges.** `TextureNodeTypes.ParamDef` gained
  `min_value`/`max_value`/`step` (previously every numeric param used one hardcoded
  `SpinBox(-1000..1000, step 0.01)` regardless of meaning). Ranges set per how each param is
  actually used in its `_glsl_*` generator: `scale` (tile-count params) `1..64 step 1`, `seed`
  `-100..100 step 1`, and the normalized 0-1 signal params (`clamp`/`remap`/`smoothstep`'s
  min/max/edge/in/out) `0..1 step 0.01`. `TextureNodeUI._make_param_row` now builds an `HSlider` +
  small `SpinBox` pair sharing those bounds, synced both ways. Hit a real GDScript gotcha getting
  the sync guard right: **lambdas capture enclosing locals by value, not by reference** — a bare
  `var syncing := false` gave the slider's and spinbox's closures each their own private copy, so
  the re-entrancy guard never actually blocked the second signal and every edit double-emitted
  `param_changed`. Fixed by boxing the flag in a one-element `Array` (a reference type, so both
  closures see the same mutation).
- **Tooltips.** `NodeTypeDef`/`ParamDef` gained a `description: String`, shown as `tooltip_text` on
  the node title bar and each param row's label — one short sentence per node type/param naming
  what it does in plain terms (e.g. Voronoi: "Cellular noise — distance to the nearest random point
  per tile").

592 tests pass (26 new/changed across `texture_node_types_test.gd`, `shader_codegen_test.gd`,
`texture_baker_test.gd`, `texture_node_ui_test.gd`, `texture_graph_editor_test.gd`); EXE builds
clean. Actual per-node bake rendering isn't exercisable headlessly (same GPU-rendering constraint as
the existing whole-graph preview bake) — flagged for the user to eyeball in the built EXE.

---

## 2026-07-04 — Texture Graph Editor: UE-Blueprint-style graph UX (alt-click break, drag-to-search-create, right-click menus)

User asked how graph links were disconnected (only via GraphEdit's built-in drag-wire-off-pin
gesture) and asked for Unreal-Blueprint-style UX on top. Added four gestures, all in
`TextureGraphEditor` (`ui/texture_graph_editor.gd`) — `TextureNodeUI`/`GraphNode` itself is
untouched, deliberately, since overriding `_gui_input` on a `GraphNode` risked racing the engine's
own native title-drag/port-drag-to-connect handling:

- **Alt+click a pin breaks its link(s) instantly.** Hooked at `connection_drag_started` (fires at
  mouse-down on any pin, before a drag even begins) — checks `Input.is_key_pressed(KEY_ALT)`, then
  calls the new pure mutation `_break_link_at_pin`. Split the Input-key check out of the mutation
  itself so the mutation stays unit-testable without faking OS key state.
- **Drag a pin to empty canvas → searchable node-creation popup, filtered by compatible port type,
  auto-wired.** `connection_to_empty`/`connection_from_empty` each stash what's needed (source/target
  id+port, spawn position) in a `_pending` dict and open the new `NodeSearchPopup`, filtered to node
  types with a matching input (dragged-from-output case) or matching output (dragged-from-input
  case). Picking a type in `_on_search_type_selected` creates the node and completes the wire.
- **Right-click empty canvas → same unfiltered search popup; right-click a node → context menu**
  (Delete / Duplicate / Break All Links) — one shared `popup_request` handler hit-tests each
  `TextureNodeUI`'s live `.position`/`.size` rect against the click point to pick which.

New reusable `ui/node_search_popup.gd` (`NodeSearchPopup extends PopupPanel`): a `LineEdit` filter
box + `ItemList`, up/down arrows browse results while the box keeps focus, Enter/double-click/click
all confirm through one `_confirm(index)` path, emitting `type_selected`.

Model: `TextureGraph.remove_node`'s existing "scrub every other node's dangling input" loop was
extracted into a standalone `disconnect_output(source_id)` (removes links leaving a node's output
without touching the node itself or its own inputs) — reused by the alt-click-output-pin case and by
the node context menu's "Break All Links" (which also clears the node's own `inputs` for the other
direction).

577 tests pass (32 new/changed across `texture_graph_test.gd`, `texture_graph_editor_test.gd`, and
the new `node_search_popup_test.gd`); EXE builds clean. The actual mouse gestures (Alt+drag,
drag-to-empty, right-click) aren't exercisable headlessly — flagged for the user to manually verify
in the built EXE, since exact `GraphEdit` signal coordinate-space semantics (`release_position`,
`popup_request`'s position) were reasoned from documentation/memory, not confirmed against a local
API reference.

---

## 2026-07-03 (8) — Mirror mode: sketchy border wobble now mirrors exactly (raster-mirror idea investigated, rejected)

User asked whether Mirror mode's slave half should instead be rendered as a flipped **raster image**
of the master, reasoning it'd handle complex parts (textures, sketchy borders) better than
duplicating vector geometry (entry (7) below). Investigated and rejected as a wholesale approach:

- **Textures can't visually flip either way.** `ShaderCodegen`'s UV convention (and
  `CanvasView._face_uvs`) samples by absolute world/pixel position, not shape-relative — a texture
  pattern just continues across the mirror axis today, vector or raster. The real in-game asset is
  thorvg-rasterized from the exported **vector** `.svg` using that same absolute-position shared
  shader; an editor-only raster-mirror preview would show something the shipped asset never does — a
  preview/export mismatch, not a fix. `SvgExporter`/`SvgWriter` have zero raster path and must stay
  vector (`editor never produces raster`).
- **Sketchy (hand-drawn) borders WERE a real, narrower bug**, fixed here with no raster/architecture
  change: `SketchStroke` seeds its wobble off the edge's own integer id, and `mirror_across_axis`
  creates the slave edge with a brand-new id — so the slave's hand-drawn wobble was independently
  random, not a mirror of the master's.

**Design note:** the first idea discussed (just reuse the *same* RNG seed on both edges) turns out
to not reliably look mirrored — the bowing term's perpendicular `normal` is derived from each edge's
own span direction, and a mirrored span's normal isn't simply the master's normal reflected (e.g. a
horizontal edge's bow would flip the *wrong* way under same-seed reuse). The actual fix: render the
slave's wobble as the **master's own computed stroke points, geometrically reflected** — exact by
construction, not approximate.

Implementation: `EdgeData.mirror_of: int = -1` — "this edge is Mirror mode's slave copy of edge N" —
stamped only by `TopologyOps.mirror_across_axis` when it creates a slave edge (it already has the
master's own id in hand there); persists via the same conditional-omit JSON pattern as `style`, no
`FORMAT_VERSION` bump. `CanvasView._draw_sketchy_edge` and `SvgExporter._sketchy_edge_svg` both check
it: if set and mirror is currently on, compute the wobble from the master's own base points + own id,
then reflect every output point across the axis before drawing/emitting, instead of running
`SketchStroke` independently on the slave's own (already-mirrored) geometry. No cross-layer
dependency needed — the field lives on `EdgeData` (`documents/`), so `SvgExporter` never has to call
into `TopologyOps` (`features/`); `CanvasView` (already depending on `features/`) uses the same
pattern for the on-screen preview. A degenerate self-reference guard (an edge whose own mirror
resolves back to itself) was drafted but proved unreachable given the master/slave axis partition —
any master-side edge whose reflection would dedupe onto itself must have both endpoints exactly on
the axis, which the existing "lying entirely on the axis" early-exit already catches first — so it
was dropped rather than kept as untested dead code.

## 2026-07-03 (7) — Mirror mode: live drag, read-only slave half, axis clamp, persistence, toolbar button

Brought Mirror mode up to parity with the polygon_2d_plus addon it was modeled on — the existing
live-symmetry core (`TopologyOps.mirror_across_axis`, key `M`) only re-symmetrized on commit and had
no persistence, no read-only slave half, and no toolbar affordance. Five gaps closed:

1. **Live drag.** `ToolContext.emit_live_change()` — the mid-drag counterpart of `end_change()` —
   re-runs the idempotent `mirror_across_axis` before `doc.emit_changed()`. `EditTool`'s MOVE/handle/
   insert-on-edge paths call it instead of a bare `emit_changed()`, so the slave half tracks a drag
   in real time instead of only catching up on release. Went through a ToolContext hook rather than a
   `doc.changed` listener specifically to avoid a reentrancy guard — the hook only ever runs once per
   motion event, by construction.
2. **Read-only, dimmed slave half.** New pure classifiers `TopologyOps.is_slave_vertex/_edge/_face`
   (edge/face slave requires **ALL** vertices strictly slave — one touching the axis stays
   interactive, since its own mirror position is itself). `Picker`'s 5 entry points take a trailing
   `mirror_axis: int = -1` and skip slave hits; `CanvasView` passes its axis state through and dims
   slave draws by `MIRROR_SLAVE_DIM` (0.45× alpha) in `_draw_faces`/`_draw_edges`/`_draw_vertices`.
   `EditTool`'s box-select (`_box_vertices/_box_edges/_box_faces/_box_shapes`) filters the same way.
3. **Axis-cross clamp.** `TopologyOps.clamp_delta_to_master(origs, delta, axis_vertical, axis)` caps
   a rigid move so no master-side origin crosses the axis (landing exactly on it is fine); slave-side
   origins in the set are ignored so an axis-straddling edge can still be dragged by its master end.
   Wired into `EditTool`'s MOVE drag and `editor_shell._nudge`. Curve handles are exempt — `cp1`/`cp2`
   are free-vector offsets, legitimately allowed to bow across the axis.
4. **Persistence.** The flag moved from a shell-local bool into `AssetDocument.mirror_on`
   (`FORMAT_VERSION` 8 → 9, `.get("mirror_on", false)` fallback for older files) — it now survives
   save/reopen, and rides undo/redo for free since snapshots reuse `to_json()`.
5. **Toolbar button.** A `ToolButton.Glyph.MIRROR` (dashed axis, filled-left/hollow-right triangle)
   toggle next to Tile Grid, wired both ways: press emits `ToolBar.mirror_toggled`, and
   `editor_shell._sync_mirror_ui()` (new single sync point — pushes the doc flag to `ctx.mirror_axis`,
   the canvas guide/dimming, the status hint, and the button) keeps it honest after the `M` key, undo/
   redo, doc load, and canvas-cells changes (the axis cell moves with `canvas_cells / 2`).

Known limitation, not closed here: gradient axis/stop geometry (`FaceGradient.p0/p1`) is never
mirrored or clamped — `mirror_across_axis` only ever copies a face's flat `fill` to its slave twin,
so a gradient's on-canvas handles stay a purely master-side concern. Candidate follow-up in
`TODO.md`.

## 2026-07-03 (6) — PreviewDock's bottom edge glued to column bottom; shared dock-column helper

Screenshot showed the Preview column's "Add preview…" button sitting well above the column's true
bottom edge — every other dock column's trailing control (Files' "+ New", ToolBar's Size/Keys,
Textures' "New texture…") sat flush with the row bottom instead. Root cause: `FileSystemPanel`/
`LayersPanel`/`TexturePanel` all share one idiom — an internal vertical-only `ScrollContainer`
(h-scroll disabled so the widest row's width still propagates up) around the scrollable list, with
the trailing button added as a **sibling after** the scroll. `PreviewDock` never had this; its rows
+ "Add preview…" were both plain children with no scroll, and the height cap instead lived outside
the class (`editor_shell._build_draw_view` wrapping the *whole* `PreviewDock` in an external
`ScrollContainer`, from (4) below) — which caps the reported minimum height fine, but a
`ScrollContainer` doesn't stretch its child to fill leftover viewport space, so with few rows open
the button never reached the true bottom.

Fix: moved the `ScrollContainer` inside `PreviewDock` itself (wraps `_rows_container`, `_add_btn`
glued after as a sibling — same shape as `TexturePanel`'s own `_scroll`), `size_flags_vertical =
EXPAND_FILL` on `PreviewDock` itself, and dropped the shell's external wrapper — `editor_shell.gd`
now hands `_preview` straight to `DockSection.new("Preview", _preview, ...)`, mirroring the Textures
column's own `DockSection.new("Textures", _textures, ...)` exactly.

Also extracted `editor_shell._build_dock_column(min_width)` (a `PanelContainer` with
`custom_minimum_size`/`size_flags_vertical=EXPAND_FILL`) — the 4 dock columns (Files/right/Textures/
Preview) each built this ad hoc before, with the same two lines repeated 5 times (right dock built
twice, once per workspace) at slightly different literal widths (200/250/160/160). No behavior
change — same width floors, just one construction path instead of five.

## 2026-07-03 (5) — Default preview rows' Zoom now adapts to canvas_cells

The 3 default Preview-dock rows (scale 1×/2×/4×) had a hardcoded Zoom {4,2,1} baked into
`SettingsKeys.DEFAULT_PREVIEW_STATES`, so a document's on-screen preview size scaled directly with
its own canvas_cells — the user's `32x32 draft` and `64x64 draft` test files rendered at visibly
different on-screen sizes for what should be the same "default 3-sample" view.

Fix: new pure `features/preview_defaults.gd` (`PreviewDefaults.states_for(canvas_cells)`) computes
each row's Zoom so all 3 land on the same 256px on-screen target regardless of canvas_cells (a
32-cell canvas gets {8,4,2}, a 64-cell canvas gets {4,2,1} — matches what the user's own two test
files already showed), snapped to the nearest power-of-two `PreviewPanel` actually offers (1..16).
Wired into every seeding path: `AssetDocument`'s field default and both `from_json` fallbacks (now
canvas_cells-aware instead of a flat constant), `PreviewDock.set_states`'s empty-array fallback
(new optional `canvas_cells` param), and `editor_shell._new_document` sets `doc.preview_states`
explicitly right after `doc.canvas_cells` is resolved from Settings (the field initializer alone
can't know that value yet, since `AssetDocument.new()` runs before `_new_document` overrides
canvas_cells from the user's grid-default-cells setting). `SettingsKeys.DEFAULT_PREVIEW_STATES`
removed — nothing computes a canvas-agnostic default anymore.

## 2026-07-03 (4) — Preview dock's uncapped row stack, the real "vertically broken" culprit

(3)'s window-growth clamp fixed the general case but the user hit it again reliably: opening any
document with a 64×64-or-bigger canvas (their real "64x64 draft" / "32x32 draft" files) still broke
the layout. Re-ran the same debug-probe-screenshot technique from (3), this time loading the user's
actual last-session document instead of a fresh blank one — `_root_ui.get_combined_minimum_size()`
was `(1398, 1804)` against a window clamped to `1440` tall, so the `view` HBoxContainer (and
everything in it, including `_canvas_host`) still rendered at its own computed minimum height
(Godot containers never shrink below that, regardless of the parent window being smaller) and
overflowed ~360px past the visible window bottom — window-size clamping alone can't stop this,
since it bounds the window request, not the content's own minimum-size demand.

Root cause: `PreviewDock` stacks one uncapped-height `PreviewPanel` row per open resolution with
**no** `ScrollContainer` (was even documented as deliberate: "canvas shrinks to make room, the
window itself doesn't resize" — untrue in practice, since `view`'s own min-height is the max of
its children's, so a tall Preview column forces the whole row to that height regardless of
`_canvas_host`'s `EXPAND_FILL`). The user's `64x64 draft` document had 3 preview rows open
(64×64/128×128/256×256), each a few hundred px tall. `TexturePanel` already avoided this exact trap
with its own internal `ScrollContainer` (vertical-only — horizontal disabled so true content width
still propagates for column sizing); `PreviewDock` had no equivalent.

Fix: `editor_shell._build_draw_view` now wraps `_preview` in a vertical-only `ScrollContainer`
before handing it to `DockSection`, same trick. Also had to flip that `DockSection`'s
`expand_when_open` from `false` to `true` (matching Textures' own) — otherwise the section shrinks
to its new (now near-zero, since content no longer dictates height) natural minimum instead of
claiming the column's leftover height, which briefly regressed to an empty-looking Preview column
mid-fix. Confirmed via the same screenshot technique: `min_ui` dropped to `(1398, 814)`, comfortably
under the window, with the extra rows now scrolling inside the column instead of forcing overflow.

## 2026-07-03 (3) — Canvas panel "vertically broken": unbounded window growth, not a layout race

User reported the canvas rendering blank, then rendering as a tiny sliver pinned near the bottom
of the panel, across several rebuilds. First two attempts (see below) chased a suspected
`_canvas_host.resized`-signal timing race — plausible given Godot's Container `queue_sort()` is
deferred — but a headless repro test of that exact race passed cleanly, and the user's own
Settings weren't reproducing it either. Per their ask, wrote a throwaway debug scene
(`debug_probe.gd`/`.tscn`, deleted after use — not committed) that instantiates the real
`editor_shell.tscn`, lets it run for real frames (not `--headless`, which uses a dummy renderer
that can't produce real pixels), and dumps `get_window().size` / `_canvas_host.size` /
`CanvasView`'s resolved zoom+pan alongside a `get_viewport().get_texture().get_image().save_png()`
snapshot (the CLAUDE.md gotchas' own documented technique) — letting Claude verify a UI fix
visually without depending on the user to paste a screenshot.

The dump showed the real cause: `get_window().size` was `(1923, 3457)` — `_ensure_window_fits_ui`
(main/editor_shell.gd) grows the window to fit the whole UI's combined minimum size with **no
upper bound**, and this session's Textures/Preview docks (a couple dozen texture recipes, several
preview thumbnail groups — both `GridContainer`/`VBoxContainer` with no `ScrollContainer`) drove
that combined minimum past any real monitor. The OS still only grants the screen's actual size, so
`_canvas_host`'s `EXPAND_FILL` share of the *requested* 3457px height rendered as a tall sliver,
almost entirely scrolled off the visible window — exactly the "way down" / blank symptom reported,
and unrelated to any signal ordering.

Fix: `_ensure_window_fits_ui` clamps window growth to
`DisplayServer.screen_get_usable_rect(win.current_screen).size`. Reran the same debug-probe
screenshot after the fix — window now settles at `(1923, 1440)` (the real screen), canvas
properly centered and fully visible. An undersized-for-content window now just clips/overflows
visibly, same as any other tight layout, rather than silently growing off the desktop.

The two earlier (superseded, but kept — still correct fixes for the race they targeted) attempts:
`CanvasView.center_pan`/`fit_to_available` now read the *host's* size instead of a stale self
`size`, and `CanvasView` self-heals its own zoom/pan on its own `NOTIFICATION_RESIZED` (racy
against a sibling/parent's `resized` signal; never racy against its own) instead of depending on
`_canvas_host.resized` wiring in the shell at all. Neither was the actual bug here, but both are
strictly more robust than the original fixed-`Vector2(60, 60)`-pan design and stay.

## 2026-07-03 (2) — Canvas panel grows to fill leftover space again; hard-fixed size reversed

User explicitly asked to reverse the 800×800-hard-fixed decision ((13)/(14) below) after restoring
the Textures/Preview columns left visible dark padding around the canvas at typical window sizes.
`_canvas_host` is `SIZE_EXPAND_FILL` again (no `CenterContainer`, no fixed `custom_minimum_size`,
no separate `canvas_wrap` — `CanvasView._draw` already paints its own full-rect `COLOR_CANVAS_BG`
background, so a themed wrapper Control was never actually needed for the "no gray hole" fix; the
real cause of (14)'s hole was the *fixed* host leaving unpainted margin, not the missing wrapper
per se). `_fit_zoom_to_canvas` now reads `_canvas_host.size` (the smaller of width/height) instead
of a `CANVAS_PANEL_PX` constant, and `_canvas_host.resized` calls it — so the rendered grid always
fills whatever room the window/docks leave it, growing/shrinking live as columns collapse/expand
or the window resizes, instead of staying at one constant pixel footprint. Guards on `size <= 0`
for the pre-layout frame before the first `resized` signal fires.

## 2026-07-03 — Textures/Preview back to dedicated columns, now DockSection-minimizable

User revision-tested (15): the fold-everything-into-one-right-dock layout left a huge dark
surround around the (deliberately hard-fixed 800×800) canvas panel — the two removed columns'
width all went to `canvas_wrap`'s leftover-space fill — and they wanted Textures + Preview back
as their own columns anyway, just collapsible. So `_build_draw_view` gives each its own
`PanelContainer` column again (min-width floor now on the panel, not the column, so collapsing
isn't floored) with the whole column wrapped in a `DockSection` — a click minimizes it to its
header strip. Right dock keeps the Layers/Paint/Borders/Reference sections. Same Settings keys, so
the 2026-07-02 build's persisted collapsed state carries over (both start collapsed for anyone who
ran that build; expand once and it sticks). Standing decision reworded in `CLAUDE.md`.

## 2026-07-02 (15) — Main-UI simplification: shell split into coordinators, dedupe, 4-column layout

User judged the main UI overengineered; a six-commit simplification pass (each committed green:
parse check → suite → next phase) took `editor_shell.gd` from 1763 to ~1360 lines (with ~490 of
the moved logic now in four small, unit-testable classes) and the Draw workspace from six dock
columns to four. What changed, in order:

1. **`core/autosaver.gd`** — the document, texture-library, and border-library autosaves each
   duplicated a `Timer` + dirty flag + mark/flush/save trio in the shell. `Autosaver` is one
   debounced dirty-flag writer (flush action returns `false` → stays dirty, retried on the next
   edit/flush); the shell keeps one instance for the document, the two libraries' live inside
   their coordinators (below). Unit-tested (`autosaver_test.gd`).
2. **Table-driven toolbar mapping + `_adopt_document`** — `_on_toolbar`'s 22-line `match` and
   `_current_btn`'s if-chain collapsed into two const `Btn -> ToolController.Id / EditTool.Mode`
   dicts walked forward and inverted via `find_key`; `_new_document`/`_do_open`'s duplicated
   15-line reset tail merged into `_adopt_document(doc, path)` (both still flush the outgoing doc
   *before* path-pick/file-read — ordering matters for re-opening the current file and for
   `_unique_new_path` seeing a pending untitled write).
3. **`ui/panel_row.gd`** — `LayersPanel._Row` and `FileSystemPanel._Row` hand-rolled identical
   hover tracking, active/hover background painting, hover-only trash glyph, and inline-rename
   LineEdit machinery. `PanelRow` owns the idiom; subclasses keep only their own glyphs via
   `_draw_content` / `_pre_input` / `_on_row_pressed` hooks. `BordersPanel._Row` (child-widget ✕,
   no rename) and `TexturePanel._Row` (HBoxContainer of real widgets) are structurally different
   and deliberately stay independent.
4. **`main/texture_workspace.gd`** — everything texture-recipe-shaped moved out of the shell:
   library + baker + its Autosaver + the recipe open in the graph editor, and the wiring of BOTH
   `TexturePanel` docks in one place (`_refresh_docks()` replaced every hand-paired double call).
   Upward signals only: `repaint_needed`, `open_requested`, `paint_color_selected`.
5. **`main/border_styles_controller.gd`** — same treatment for border styles: library + Autosaver
   + active-style resolution into `ToolContext` + apply-to-selection + live style editing. Key
   simplification: it owns its OWN `ColorEditPopup` instance (only ever `edit_border` mode), so
   the shell's shared popup handles just recolors + gradient stops and every `_editing_border_id`
   demux branch in the preview/commit/cancel handlers vanished.
6. **`ui/dock_section.gd` + the 4-column layout** — the standalone Textures and Preview columns
   folded into the right dock as collapsible `DockSection`s (divider + ▸/▾ header button, same
   look as BordersPanel's own accordion, expanded-state persisted per section via Settings).
   Right dock top-to-bottom: Layers (expanded, takes leftover height) / Paint / Borders (its own
   accordion — its header shows the active style name) / Reference image / Textures / Preview,
   the last three collapsed by default. Panels dropped their self-headers; `TexturePanel` gained
   an `embedded` flag (its header row also hosts the Columns/Size dropdowns, which stay).
   `_request_preview` now also no-ops while the Preview section is collapsed (the section's
   `toggled` signal catches up on expand) — same idea as the existing Textures-workspace guard.

Also unified in passing: `PanelRow._end_rename` emits only when the trimmed name is non-empty AND
actually changed (FileSystemPanel's behavior; LayersPanel previously re-emitted unchanged names).

## 2026-07-02 (14) — Fix: fixed canvas panel had an unpainted gray "hole" around it

(13)'s `SIZE_SHRINK_CENTER` correctly sized/centered `_canvas_host` (verified with an isolated
throwaway probe scene — plain Controls/Containers in the same shape as `_build_draw_view`,
dumping computed rects to a file since the real app hangs headless with `--headless` non-editor
mode, apparently from `TextureBaker`'s SubViewport bake never completing without a GPU). The
geometry was right; what wasn't was the *paint*. Every other dock (`files_dock`, `right`,
`textures_dock`, `preview_dock`) is a `PanelContainer`, which gets a themed dark background for
free (`ThemeProvider` registers a `PanelContainer` stylebox). `_canvas_host` was a bare `Control`
with no background at all — so any padding between the fixed 800×800 square and the window edge
(inevitable any time the window is bigger than exactly chrome+800px, which is the common case) showed
raw unpainted viewport clear-color: a flat, undecorated gray patch against the rest of the dark
theme. That's what read as "broken."

Fix: wrap `_canvas_host` in a `PanelContainer` (`canvas_wrap`, `SIZE_EXPAND_FILL`, themed like
every sibling dock) + a `CenterContainer` (`canvas_center`) that centers the fixed-size host inside
it — `CenterContainer` is the idiomatic Godot tool for "center a child at its minimum size, ignore
extra space," replacing the manual `SIZE_SHRINK_CENTER` flag combo with the purpose-built
container. Reprobed the exact same isolated scene with this structure before touching the real
file — `canvas_wrap` filled the row, `canvas_host` centered inside at exactly 800×800, both axes.

## 2026-07-02 (13) — Canvas panel is a hard-fixed 800x800px square; corrupted window size reset

(12)'s revert to `SIZE_EXPAND_FILL` was the wrong call — user explicitly wants the panel to never
expand, full stop, not "expand but zoom keeps the grid at a constant apparent size." Went back to
a fixed-size host, this time with a plain constant instead of a Settings-derived reference (simpler,
and doesn't quietly go stale if the user later changes the "default cells" Settings value):

- `CANVAS_PANEL_PX := 800.0` (new const). `_canvas_host` is `SIZE_SHRINK_CENTER` (both axes) with
  `custom_minimum_size = Vector2(CANVAS_PANEL_PX, CANVAS_PANEL_PX)`, set once at build time and
  never touched again — no more per-setting resize helper.
- `_fit_zoom_to_canvas()` simplified to a direct pixel formula:
  `zoom = CANVAS_PANEL_PX / (doc.canvas_cells * _canvas_cell_px)` — this fits the grid to the fixed
  800px square regardless of `canvas_cells` *and* regardless of the "canvas zoom base" px-per-cell
  setting, so `_on_canvas_px_changed` now also just re-fits zoom instead of touching any panel size
  (that Settings control's effect is now purely "how finely zoomed the grid looks", not "how big
  the panel is" — the panel was never what it was resizing anyway once this landed).
- Also separately fixed the actual symptom in the user's live session: `settings.cfg`'s
  `[ui] window_size` was stuck at `2690, 1796` (grown huge by the pre-(9) runaway-resize bug,
  never shrinks since window-fit is grow-only) — a fixed 800px panel centered inside that would
  reproduce the exact same huge-blank-margins complaint regardless of the panel/window code being
  correct now. Reset to `1600, 900` directly in the user's persisted config.

## 2026-07-02 (12) — Revert (11)'s literal fixed-size Control; keep only the zoom-fit part

(11)'s `SIZE_SHRINK_CENTER` + fixed `custom_minimum_size` on `_canvas_host` broke badly on a real
window: the persisted session window was 2690×1796 (grown huge by the pre-fix runaway
canvas_cells-driven resizing from earlier in this thread), and a 768×768 fixed-size canvas
centered inside a 1796-tall row leaves roughly 500px of blank, unpainted space *above and below*
the actual canvas — which is exactly what the reported screenshot showed (a big flat-gray gap,
then the real dark canvas content further down). Window-fit is grow-only and never shrinks an
already-oversized persisted window back down, so this would've bitten on any window taller than
the fixed reference, not just an edge case.

Reverted `_canvas_host` back to `SIZE_EXPAND_FILL` (its original, always-safe behavior — fills
whatever space the docks leave it, exactly like every other dock). Dropped the now-unused
`_panel_reference_px()`/`_refresh_canvas_panel_size()`/`custom_minimum_size` machinery. Kept
everything from (11) that doesn't touch layout: `_fit_zoom_to_canvas()` (zoom = reference cells /
doc.canvas_cells) and the fully doc-independent `_ensure_window_fits_ui()`. The load-bearing
insight survives — `CanvasView._draw_grid`'s rendering is driven by `_pan`/`_zoom`/`canvas_cells`,
never by the host Control's actual size — so the grid still renders at a constant on-screen
footprint no matter what `canvas_cells` is or how big the surrounding panel happens to be; the
panel itself just goes back to naturally following the window like every other dock, instead of
fighting it.

## 2026-07-02 (11) — Canvas panel is now truly fixed-size; window never sizes off canvas_cells

(10) only stopped the Size-button path from resizing the window — startup/New/Open still called
the old `_fit_window_to_canvas`, which sized the window off `doc.canvas_cells` (still using
whatever zoom `CanvasView` happened to have, unreset across doc switches). Reopening a doc whose
`canvas_cells` differed from what the window/zoom were last set for reproduced the exact same
clipped/cut-off panel the whole thread had been chasing. Root fix: make the canvas panel
genuinely fixed-size, and route every `canvas_cells`-changing path through one zoom-fit helper
instead of ever touching the window.

- `main/editor_shell.gd`: the canvas's host `Control` (`_canvas_host`, promoted from a local var)
  is now `SIZE_SHRINK_CENTER` (was `SIZE_EXPAND_FILL`) with a `custom_minimum_size` of
  `_panel_reference_cells() * _canvas_cell_px` pixels — `_panel_reference_cells()` reads the
  Settings "default grid cells" (32 out of the box), **never** the open document's own
  `canvas_cells`. The panel no longer stretches to fill leftover window space or grows for a big
  grid; it's a fixed square, centered in its column.
- New `_fit_zoom_to_canvas()`: `CanvasView.set_zoom(reference_cells / doc.canvas_cells)` —
  absolute, not relative to whatever zoom was already set, so the grid always renders at exactly
  the reference-cells footprint regardless of the actual `canvas_cells`. Called from
  `_new_document()`, `_do_open()`, `_on_grid_cells_changed()`, and `_on_canvas_size_chosen()` — every
  place `doc.canvas_cells` can change. Replaces (10)'s relative `old_cells/new_cells` zoom multiply
  in `_on_canvas_size_chosen` for the same reason (deterministic > compounding across repeated
  resizes).
- New `_refresh_canvas_panel_size()`: updates `_canvas_host`'s fixed pixel size (reference cells ×
  `_canvas_cell_px`) — called only when the *reference* itself changes: `_on_grid_cells_changed`
  (the Settings "default cells" spinbox, which now legitimately resizes the panel since it's
  changing what "default" means) and `_on_canvas_px_changed` (the on-screen zoom-base spinbox).
- `_fit_window_to_canvas` renamed `_ensure_window_fits_ui`: strips all `canvas_cells`/`_canvas.size`
  math, purely floors the window at `_root_ui.get_combined_minimum_size()` (still grow-only, still
  a no-op maximized/fullscreen) — window sizing is now 100% independent of document content.
- Net effect: the canvas panel's on-screen pixel size never changes for any `canvas_cells` reason
  (Size-button resize, opening a doc with a different size, or the legacy grid-cells setting review
  above) — only its zoom does, and the window only ever grows to fit the fixed UI, never the grid.

## 2026-07-02 (10) — Canvas-size resize no longer touches the window — zoom compensates instead

(6)-(9) all grew the window to keep the resized grid visible at 1:1, but that's not what a canvas
resize should feel like — the panel/window shouldn't move at all, only the grid + zoom. Since
`CanvasResize.apply` already rescales every vertex/curve-offset/gradient-axis position by
`new_cells/old_cells`, compensating `CanvasView`'s zoom by the *inverse* ratio
(`old_cells/new_cells`) with pan left untouched reproduces the exact same on-screen pixels the
panel already had — `screen = pan + world_pos * (base_cell_px * zoom)`, and since
`world_pos_new = world_pos_old * k` and `zoom_new = zoom_old / k`, the product is unchanged.
- `ui/canvas_view.gd`: new `set_zoom(z)` — a direct, non-pivoting setter (unlike `zoom_at`'s
  mouse-wheel screen-anchor pivot), just clamps + redraws + emits `view_changed`.
- `main/editor_shell.gd` `_on_canvas_size_chosen`: captures `old_cells` before `CanvasResize.apply`,
  calls `_canvas.set_zoom(_canvas.get_zoom() * old_cells / cells)` after, and no longer calls
  `_fit_window_to_canvas()` — the window-fit path stays exactly as (9) left it for startup/new/open,
  just no longer invoked from a canvas-size change.
- Test: `tests/unit/canvas_view_test.gd` `test_set_zoom_is_direct_and_clamped`.

## 2026-07-02 (9) — Window-fit also floors at the whole UI's own minimum size

(8)'s grow-only fit still wasn't enough: it only grows the window relative to the *canvas*'s
needed pixel size, with no awareness of the toolbar/docks' own minimum height — so a small
canvas (or a bad `UI_WINDOW_SIZE` persisted from a session while the window was still clipped by
(7)'s bug) left the window shorter than the UI actually needs, still clipping the bottom toolbar
buttons. `_build_ui`'s root `VBoxContainer` (holds the file bar, the body row with the toolbar/
docks/canvas, and the status bar) is now kept as `_root_ui`; `_fit_window_to_canvas` additionally
floors both `win.size` axes at `_root_ui.get_combined_minimum_size()`, which recursively rolls up
every visible child's minimum size — so the window is guaranteed at least big enough for the full
UI regardless of canvas size or whatever was last persisted.

## 2026-07-02 (8) — Fix regression from (7): height-fit shrank the window and clipped the toolbar

(7)'s exact-fit-both-axes made `_fit_window_to_canvas` shrink `win.size.y` down to match a small
canvas too, not just grow it. Unlike width — where the toolbar/docks are fixed-*width* columns
next to a flexible canvas, so shrinking window width only ever shrinks the canvas — the toolbar
column and canvas are siblings in the same row and share the row's *height*; the toolbar has its
own fixed minimum height (its stack of ~10 buttons + the Size/gear pair), taller than a small
canvas needs. Shrinking the window to exactly fit e.g. a 16-cell canvas left the window shorter
than the toolbar's minimum, clipping its bottom buttons off-screen — reproduced on launch with the
`draft`/`untitled` docs, matching the reported screenshot (Size/gear buttons missing below Ref).
Fix: both axes are now **grow-only** (`maxf(desired - _canvas.size, 0.0)`) — never shrinks the
window, only grows it when the canvas doesn't fit, which is all "the canvas panel must never be
smaller than the grid" actually requires.

## 2026-07-02 (7) — Fix: window fit only grew width, never height, so a tall canvas got cut off

`_fit_window_to_canvas` (`main/editor_shell.gd`) only ever adjusted `win.size.x` — height was
whatever the restored/default window happened to be, unrelated to `canvas_cells`. Growing the
canvas (via the new Size toolbar button, or opening a document with a bigger `canvas_cells` than
the window was last sized for) left the bottom of the grid clipped, needing a manual window resize
or pan/zoom to see. Now resizes both axes with the same delta-based trick (`desired - _canvas.size`)
so the canvas panel never renders smaller than the grid, at startup and on every resize.

## 2026-07-02 (6) — Canvas size toolbar button: rescales content to fit

A `SettingsDialog` grid-cells change already existed but only changed the drawn grid extent —
existing vertices/curves/gradients/reference stayed put, so the art no longer filled the canvas.
Added a dedicated toolbar action for the common case: resize the canvas and have the content scale
proportionally to match, one undo step.

- `features/canvas_resize.gd` (new): `CanvasResize.SIZES` = `[16, 32, 64, 128, 256]`.
  `neighbors(current)` returns the adjacent size(s) only (one step at a time — 32 offers 16/64, not
  256), falling back to the full list for a non-canonical `canvas_cells` (pre-feature doc, or a
  custom value from the free-form Settings spinbox). `apply(doc, new_cells)` scales every grid-space
  quantity by `new_cells/canvas_cells`: vertex positions (rounded via `roundi`, same as
  `GridSnapper.world_to_cell` — a downscale can round two close vertices onto the same cell, or a
  curve handle look very slightly off; accepted rather than adding vertex-merge/dedup logic for a
  rare cosmetic case), edge `cp1`/`cp2` curve offsets, face `FaceGradient.p0`/`p1`, and
  `ReferenceImage.rect` (position + size) — then sets `doc.canvas_cells`. `px_per_cell` is
  deliberately left untouched (exported pixel size scales with `canvas_cells` same as it always
  has), so this needed no new export-side knob.
- `ui/tool_button.gd`: new `Glyph.RESIZE` (nested frame + corner diagonal).
- `ui/toolbar.gd`: new momentary "Size" button (same `toggle_mode = false`, kept-out-of-`_group`
  shape as the gear/Settings button) next to the gear; `canvas_size_requested(global_rect)` signal.
- `ui/canvas_size_popup.gd` (new): mirrors `ShapePickerPopup` — small button row, but listing
  `CanvasResize.neighbors(doc.canvas_cells)` as plain size labels instead of shape glyphs.
- `main/editor_shell.gd`: `_on_canvas_size_chosen` wraps `CanvasResize.apply` in
  `_ctx.begin_change()`/`end_change()` (one undo step, same shape as `_toggle_mirror`'s symmetrize),
  then the same post-resize refresh `_on_grid_cells_changed` already does (redraw, status, preview,
  `_fit_window_to_canvas`) — minus persisting a new `Settings` default, since this is a one-off
  content edit, not "change my default for new docs".
- Tests: `tests/unit/canvas_resize_test.gd` (neighbors adjacency/fallback, scale up/down + rounding,
  curve-offset/gradient-axis/reference-rect scaling, same-size no-op).

## 2026-07-02 (5) — BordersPanel row redesign: no name, hover trash, dblclick-edit

Denser Borders dock row: style names were dead weight nobody read, and the always-visible ✎/✕
buttons ate width the color/width preview line could use instead.

- `ui/borders_panel.gd` `_Row`: `HBoxContainer` → plain `Control` so the preview can fill the full
  row (`PRESET_FULL_RECT`) while the delete button floats on top instead of sharing a layout slot.
  Dropped the name `Label`, the inline-rename `LineEdit`, and the `name_committed`/
  `style_rename_requested` signal chain — a style's name is still editable, just from inside
  `ColorEditPopup.edit_border`'s own name field, not the row.
- Dropped the separate ✎ button; **double-click the row** now emits `edit_pressed` directly.
- ✕ is a `_delete_btn` anchored top-right, `visible = false` until `mouse_entered`/`mouse_exited`
  toggle it (mirrors `LayersPanel._Row`'s hover-reveal trash). First press arms it (font recolors
  to a warning red, no signal yet); second press while still armed emits `delete_pressed` and
  resets. `mouse_exited` disarms too — no timers, matches the row's own hover lifecycle.
- `main/editor_shell.gd`: removed the now-dead `style_rename_requested` connection and
  `_on_border_style_rename` handler.

## 2026-07-02 (4) — Color popup: middle-click instead of GG, GG repurposed to Gradient

Replaced the keyboard-only "double-tap G opens the color picker" gesture with a direct mouse one:
middle-click whatever you want to recolor (face, edge, gradient stop) and the popup opens right
there, in any tool — not just Paint, and not tied to the current selection like GG was.

- `CanvasView`: middle button press/release with movement under `MIDDLE_CLICK_MOVE_TOL` (4px) now
  emits `middle_clicked(at: Vector2)` (global screen pos) instead of only panning; panning itself
  is unchanged, this only adds a click/drag distinction on top of it.
- `EditorShell._on_canvas_middle_clicked`: hit-tests directly under the cursor
  (`CanvasView.pick_at_cursor`) and routes to whichever popup fits — a gradient stop
  (`_begin_stop_color_edit`, also now shared with the existing left-click-no-drag-on-a-stop path),
  a border-styled edge (`_open_border_style_editor`), or a plain single face/edge
  (`RecolorSession.begin` with just that one id). Nothing under the cursor falls back to
  `ColorPanel.open_picker()` (the current paint color). Replaces the old selection-based
  `_open_color_picker()`, which is deleted.
- `ColorEditPopup.edit`/`edit_border` gained an optional `at: Vector2` anchor (sentinel `(-1,-1)`
  keeps the old centered behavior, still used by the Borders dock's ✎ and "New style…", which have
  no click position to anchor to) — `_popup_sized` now opens a `Rect2i` at `at` (clamped to the
  screen) instead of always `popup_centered`.
- `_paint_key`'s double-tap branch (GG) no longer opens the picker — it now calls `_on_toolbar
  (ToolBar.Btn.GRADIENT)`, identical to pressing `U`. First press already switches to Paint, so GG
  reads as "Paint, then Gradient."

See `CLAUDE.md` "Color popup = middle-click" for the standing rule.

---

## 2026-07-02 (3) — Gradient UX fixes: dedicated tool, radial render bug, bigger handles

User feedback after using on-canvas gradient editing: handles were fiddly to grab, Paint showed
shape vertices (wrong — Face mode already hides them), gradient painting wanted its own toolbar
button separate from flat Paint so its handles stay reliably reachable, and radial gradients
looked broken. All four addressed:

1. **Radial gradient render bug (the real find)** — `documents/face_gradient.gd:uv_for`'s RADIAL
   branch collapsed direction to a fixed ray (`axis_t`'s distance *ratio* only, never an angle).
   `ui/canvas_view.gd:_gradient_uvs` computes this UV only at each polygon vertex, and
   `draw_colored_polygon` linearly interpolates UV across triangle interiors — but distance-ratio
   is nonlinear in world position, so per-vertex interpolation never reconstructed it away from the
   vertices. Since `make_default`'s default radius (half the bbox width) is smaller than most
   shapes' corner distance, every vertex clamped to the same outer-stop color and the whole face
   rendered as a flat fill with the true center color never appearing anywhere on screen. Fixed by
   preserving the full 2D offset direction — within the radius this is a genuine affine function of
   world position (scale + translate), so per-vertex linear interpolation reconstructs it exactly,
   and the GPU's per-pixel sample of the already-correct 2D radially-symmetric baked texture gives a
   real circular falloff. Zero changes needed to `GradientBaker`/`SvgExporter`/`CanvasView` itself.
   `axis_t` (a genuinely 1D concept, used only for scalar stop placement) is untouched.
2. **Dedicated Gradient toolbar tool** — new `ToolBar.Btn.GRADIENT`/`ToolButton.Glyph.GRADIENT`
   (default key `U`), routed through `ToolController.Id.GRADIENT` to the *same* `PaintTool`
   instance as flat Paint (`Id.PAINT`) — gradient-vs-flat was already `ToolContext.paint_mode`, not
   a separate tool class, so `set_active` just forces the right one before activating. All gradient
   handle/stop interaction in `PaintTool` is now gated on `paint_mode == GRADIENT`: the flat tool
   never shows/grabs a gradient face's handles at all, even one it's clicking, full separation. New
   `PaintTool.activate()` shows handles immediately on switching to the Gradient tool over an
   already-selected gradient face, not waiting for a hover event. Fixed a latent bug surfaced by
   more frequent tool-switching: `deactivate()` wasn't calling `ctx.end_change()` for an open
   change, silently dropping the last dragged position's redraw/autosave-dirty notification.
   `ColorPanel` drops its now-redundant Flat/Gradient toggle; Linear/Radial stays, always visible.
   Also fixed vertices staying visible while painting (`editor_shell._refresh_tool_ui`'s
   vertex-hiding check broadened from Face-edit-mode-only to include Paint/Gradient).
3. **Bigger, shape-differentiated handles** — gradient interactions get their own, more generous
   pick tolerance (`CanvasView.GRADIENT_PICK_TOL`, 14px vs. the shared 9px `PICK_TOL`). `p0` draws
   as a circle ("move the whole axis"), `p1` as a square ("resize/rotate"), stops as diamonds — all
   bigger, mirroring how Figma's own on-canvas gradient handles differentiate the roles; the stop
   nearest the cursor gets an accent-colored outline as a hover cue. `Picker.GRADIENT_STOP_OFFSET_PX`
   bumped 10→20px to stay clear of the larger pick tolerance (otherwise a stop's nudged hit-test
   circle reaches back and swallows clicks meant for the raw axis point, breaking the
   stop-vs-axis-handle disambiguation — caught by a full-suite run after the tolerance bump).

Considered and explicitly deferred: a docked Figma-style gradient panel (kind dropdown + inline
gradient bar + stop rows with hex/alpha fields), reusing the reference screenshot the user
attached — kept the scope to canvas-only polish instead, preserving the "everything on-canvas, no
popup" direction from the same-day entry above. See `TODO.md`.

**Verified:** parse clean · full suite green after each of the 3 code milestones (505 tests) · EXE
rebuilt after each.

---

## 2026-07-02 (2) — On-canvas gradient stop editing (Figma-style), replacing the popup stop-list

Follow-up to the same-day entry below: the popup's stop-list editor (offset slider/color swatch/
delete row per stop, "Add stop" button, Linear/Radial dropdown) was clunky next to direct
manipulation, so stop add/move/remove moved entirely onto the canvas. Only a stop's actual RGBA
color still needs a popup — the existing plain `ColorEditPopup.edit(color)` mode, unmodified.

1. **Projection math** — `documents/face_gradient.gd`: `uv_for` refactored to extract its per-kind
   parameter projection into `axis_t(world)` (shared with the new interaction code); added
   `point_at(t)` and `stop_points()`.
2. **Picker + rendering** — `features/picker.gd`: `gradient_stop_screen_points` (nudges each stop
   `GRADIENT_STOP_OFFSET_PX` perpendicular off the raw axis, so a stop at the common default offset
   0.0/1.0 never hit-test-collides with the `p0`/`p1` axis handle), `nearest_gradient_stop`,
   `gradient_axis_hit` (click-on-the-line detection for adding a stop). `ui/canvas_view.gd`:
   `_draw_gradient_handles` now also draws each stop as an opaque color-swatch circle at its
   nudged position with a thin tick back to its true point on the line.
3. **PaintTool write-path** — `features/paint_tool.gd` grows a third state (`STOP`) alongside the
   existing axis-handle `HANDLE` state: dragging an existing stop marker changes its offset;
   grabbing one with zero movement instead emits `stop_color_edit_requested`; clicking empty space
   on the axis inserts a stop (color interpolated via `Gradient.sample`) and immediately starts
   dragging it, one undo step regardless of further movement (mirrors `EditTool`'s vertex-on-edge
   insert gesture); right-click removes a stop. `ToolController.paint_tool()` accessor added so the
   shell can wire the new signal. Click-vs-drag is disambiguated by comparing the press cell to the
   current cell (like `EditTool`'s own MOVE-state threshold), not a pixel distance, since
   `CanvasView.pointer_dragged` fires on every motion event regardless of whether the cell changed.
4. **Popup/panel cleanup** — `ui/color_edit_popup.gd` loses `edit_gradient()` and all its private
   stop-row/kind-dropdown machinery, back to its plain/border two-mode shape. `ui/color_panel.gd`
   loses the "Edit gradient…" button (nothing left for it to open). `main/editor_shell.gd`: GG on a
   gradient face is now a guarded no-op (protects the gradient from the flat-recolor fallback,
   nothing left for it to open otherwise); new `_on_stop_color_edit_requested` opens the plain
   popup for one stop, routed through the existing (unchanged) `GradientEditSession` via a new
   `_editing_gradient_stop_idx` field. The "current gradient" paint template has no popup either
   now — it always starts from the coded default and gets customized on-canvas per-face.

**Verified:** parse clean · full suite green after each of the 4 code milestones (499 tests after
cleanup) · EXE rebuilt after each.

---

## 2026-07-02 — Gradient painting on faces (linear + radial)

Added gradient fills for faces (N-stop linear/radial), painted with a new brush alongside flat
color, with on-canvas draggable axis handles (Illustrator-style) instead of numeric fields — see
`CLAUDE.md` "Gradient fills" for the full design rationale. Built in six ordered milestones, each
parse-clean + green-tests before the next:

1. **Data model** — `documents/face_gradient.gd` (new): `FaceGradient` (`Kind.LINEAR/RADIAL`,
   ordered `Stop{offset,color}` list kept sorted, absolute fractional `p0`/`p1` axis points,
   `to_gradient()` → Godot `Gradient`, `uv_for()` projects a world point to a clamped 0..1 UV,
   `make_default(kind, template_stops, bbox)` fits a fresh gradient to a face's bbox). `FaceData`
   gets a nullable `gradient` field (omitted from JSON when null — zero migration) and keeps `fill`
   synced to the gradient's first stop for code that reads it directly (ghost-copy preview,
   texture-marker matching). `FaceStore.set_gradient`/`clear_gradient`/`has_gradient`;
   `set_fill` now also clears any gradient. `AssetDocument.FORMAT_VERSION` 7 → 8.
2. **Rendering read-path** — `features/gradient_baker.gd` (new): `GradientBaker` builds/caches a
   `GradientTexture2D` per face-id, keyed by content hash — no shader/SubViewport pipeline needed
   (`GradientTexture2D` builds its own image). `ui/canvas_view.gd`: `_draw_face_fill` draws the
   baked texture (gradient wins over a texture-marker match if a face somehow has both);
   `set_gradient_handles`/`_draw_gradient_handles` overlay the axis guide line + endpoint dots
   (+ a radius circle for RADIAL), mirroring the existing curve-handle overlay.
3. **Export** — `documents/svg_exporter.gd`: `_gradient_defs` emits one `<linearGradient>`/
   `<radialGradient>` per gradient face in a single `<defs>` block (`userSpaceOnUse`, coords scaled
   by `px_per_cell` like everything else), `_face_svg`/`_curved_face_svg` swap to
   `fill="url(#gradN)"` (omitting `fill-opacity` — the per-stop `stop-opacity` already carries
   alpha). Omitted entirely with no gradients (byte-identical export for untouched documents).
   Verified thorvg accepts the output (`img.load_svg_from_string` round-trip test).
4. **Picker + PaintTool write-path** — `features/picker.gd`: `nearest_gradient_handle` (scoped to
   one face, unlike the multi-edge-scoped `nearest_curve_handle`). `features/paint_tool.gd`:
   `PaintMode.FLAT/GRADIENT`; a gradient-mode click either restyles an existing same-kind gradient
   in place (keeps geometry, replaces stops) or builds a fresh bbox-fit default; owns the handle
   grab/drag (lazy-undo), mirroring `EditTool`'s Curve-mode handle state — chosen over a 6th
   `EditTool` mode since a gradient axis is a paint concern, not a topology one.
5. **UI wiring** — `ui/color_panel.gd`: Flat/Gradient toggle (+ Linear/Radial + "Edit gradient…"
   when Gradient is active). `ui/color_edit_popup.gd`: third `edit_gradient(kind, stops)` mode —
   kind dropdown + per-stop rows (offset slider/color swatch/delete), reusing the existing shared
   color picker for whichever stop is selected; resolves to `gradient_committed`/
   `gradient_cancelled`. `features/gradient_edit_session.gd` (new): `GradientEditSession` mirrors
   `RecolorSession`'s live-preview/commit/cancel shape for a face's stops/kind (axis geometry stays
   on-canvas). `main/editor_shell.gd`: GG on a gradient face opens the stop editor via
   `GradientEditSession`; the dock's own "Edit gradient…" edits the reusable `ctx.gradient`
   template instead (not undo-tracked, same as the flat paint-color swatch).
6. **Docs** — this entry; `CLAUDE.md` "Gradient fills" standing decision; `TODO.md` deferred
   edge-stroke gradients + paint-template persistence.

**New files:** `documents/face_gradient.gd`, `features/gradient_baker.gd`,
`features/gradient_edit_session.gd` + one `tests/unit/*_test.gd` per new/touched source file.

**Verified:** parse clean · full suite green after each milestone (485 tests) · EXE rebuilt after
each milestone.

---

## 2026-06-30 (3) — FileSystem dock (ProjectBrowser + FileSystemPanel)

Added a projects-dir browser dock that lives between the toolbar and canvas, giving persistent
in-app access to `.svgart` project files without a FileDialog.

**New files:**
- `features/project_browser.gd` (`ProjectBrowser`) — pure disk logic: `list_tree(root, expanded)`
  returns a flat display-ordered array of row dicts `{path, name, is_dir, depth, has_children}`,
  filtering to `.svgart` + dotfiles excluded, folders before files alphabetically, children only
  emitted when `expanded.get(path, false)`. `rename` preserves file extension; `delete` recurses
  dirs. Fully unit-tested (`tests/unit/project_browser_test.gd`, 14 tests).
- `ui/filesystem_panel.gd` (`FileSystemPanel`) — dock view (VBoxContainer): header "Files" +
  scroll list + footer "New" / "↺ Refresh" buttons. Inner `_Row extends Control` (custom-drawn,
  matching `LayersPanel._Row` pattern): folder glyph with tab-nub + chevron (filled triangle,
  ▸/▾), doc glyph (rectangle with dog-ear), hover-only trash delete, double-click inline rename
  (same LineEdit pattern), right-click PopupMenu (Open/Rename/Delete; dirs get Rename/Delete only).
  Expand/collapse toggles via `_expanded` dict, rebuilt on each toggle. Active-doc row gets accent
  bg + left bar, same as Layers rows.

**Modified:**
- `main/editor_shell.gd`: `var _filesystem: FileSystemPanel`; dock added in `_build_draw_view()`
  after `_toolbar` (200 px `PanelContainer`); signal connections in `_build_ui()`;
  `_refresh_filesystem()` helper; `_on_fs_rename` (updates `_current_path`/`_doc.name`/title if
  the active doc is renamed), `_on_fs_delete` (falls back to `_new_document()` if active doc
  deleted); `_refresh_filesystem()` called from `_new_document`, `_do_open`, `_on_save_path`.

**Not changed:** model, persistence, SVG export, format version.

---

## 2026-06-30 (2) — Textures dock display: 2 independent dropdowns (Columns × Size), not fixed modes

Follow-up to the same-day entry below: the 5-button Rows/Compact/Grid2/3/4 toggle bundled column
count and thumbnail size into one fixed choice each, so switching column count also unexpectedly
resized the thumbnails (Grid2/3/4 each had their own hardcoded `THUMB_GRID*` constant). Replaced
the toggle row with **2 independent `OptionButton` dropdowns**: Columns (1–6, `COLUMN_OPTIONS`)
and Size (Small/Medium/Large/XLarge = 32/48/64/96px, `Size` enum + `SIZE_PX`/`SIZE_LABELS`) — any
combination is now reachable, e.g. 4 columns at XLarge. `Mode` enum, `MODE_GLYPHS`/`MODE_TOOLTIPS`,
the 5 toggle buttons, and the 5 fixed `THUMB_*` constants are gone; `_columns > 1` now decides
list-vs-grid layout (was `_mode in GRID_MODES`), `show_label := _columns <= 1`. API renamed to
match: `set_display_mode(mode)`/`display_mode_changed(mode)` → `set_display_settings(columns,
size)`/`display_settings_changed(columns, size)`; Settings key `TEXTURE_PANEL_VIEW` split into
`TEXTURE_PANEL_COLUMNS`/`TEXTURE_PANEL_SIZE` (`editor_shell._on_texture_panel_display_settings_changed`
persists both and syncs the sibling dock, same shared+silent-seed contract as before). `_rebuild()`
clearing both containers (not just the active one) carries over unchanged — that fix was orthogonal
to the mode-vs-dropdown question.

**Verified**: parse clean · `tests\run_tests.ps1` 403/403 green · EXE rebuilt (~100 MB).

---

## 2026-06-30 — Textures dock: 5 display modes (Rows/Compact/Grid 2/3/4)

`TexturePanel` (`ui/texture_panel.gd`) header gained a row of 5 toggle buttons (`ButtonGroup`,
glyphs ▭ ≡ ▦2 ▦3 ▦4) switching `_mode: Mode` (`ROWS`/`COMPACT`/`GRID2`/`GRID3`/`GRID4`). `_scroll`'s
single child now swaps between the existing `_list` (`VBoxContainer`, Rows/Compact) and a new
`_grid` (`GridContainer`, columns = 2/3/4) via `_apply_container_for_mode`; `_rebuild()` (the old
`refresh()` body) clears **both** containers every call — an earlier version only cleared the
active one, which silently doubled rows when switching back to a previously-used mode since the
prior container's children lingered. `_Row` gained `thumb_size`/`show_label` ctor params (per-mode
thumb size constants `THUMB_COMPACT`/`THUMB_GRID2/3/4`); Grid-mode rows hide name/✎/✕ and rely on
`tooltip_text` for the name plus a new right-click `PopupMenu` (Edit/Delete) — mirrors
`PreviewPanel`'s right-click settings-menu idiom — so editing/deleting stays reachable without
inline buttons. Double-click-to-rename stays Rows/Compact-only (no label to double-click in Grid).

Mode is **shared and persisted** across both `TexturePanel` instances (Draw-workspace paint-pick
dock + Textures-workspace load-into-graph dock) via one new `SettingsKeys.TEXTURE_PANEL_VIEW` int
key: `editor_shell._on_texture_panel_display_mode_changed` writes the setting and pushes the new
mode to the sibling panel via `set_display_mode()` (silent — mirrors `PreviewDock.set_states`'s
no-re-emit boot-seed contract), so picking a mode in one dock instantly matches the other.

Added `tests/unit/texture_panel_test.gd` coverage for mode switching (container swap + column
count, no-emit on `set_display_mode`, grid row label/tooltip, right-click Edit). Fixed two existing
row-child-index assumptions (`get_child(3)`/`get_child(count-1)`) that broke once `_Row` gained a
trailing `PopupMenu` child.

**Verified**: parse clean · `tests\run_tests.ps1` 401/401 green · EXE rebuilt (~100 MB).

---

## 2026-06-29 — Double-click rename on Textures/Borders dock rows; Edge mode loses its quick-bend handle

Two small UX fixes, no model/format changes.

**Double-click-to-rename, `TexturePanel`/`BordersPanel`.** Both `_Row` classes (`ui/texture_panel.gd`,
`ui/borders_panel.gd`) gained the same inline-`LineEdit`-over-`Label` idiom `LayersPanel._Row` already
had: double-click swaps the name `Label` for a `LineEdit` (Enter/blur commits, Esc cancels), emitting a
new `renamed(id, new_name)` row signal → panel-level `recipe_rename_requested`/`style_rename_requested`
→ `editor_shell._on_texture_recipe_rename`/`_on_border_style_rename` (sets `.name` on the live library
object, marks the library dirty for debounced autosave, refreshes both docks). Texture rename also
pokes `TextureGraphEditor.load_recipe` if that exact recipe happens to be open in the graph editor, so
its own name field doesn't go stale. This is a *second*, faster path alongside the existing ones (the
graph editor's own name field; the border GG-popup's name field) — not a replacement.

**Edge mode no longer shows/grabs the chord-midpoint curve handle.** Previously both Edge mode and
Curve mode displayed a bend handle on the hovered/selected edge (`EditTool.on_hover`/`on_pressed`
gated on `mode == Mode.EDGE or mode == Mode.CURVE`); pressing exactly on a straight edge's chord
midpoint would bend it to QUAD even outside Curve mode, which read as an accidental-bend trap since
that point sits ON the normal select/move chord too. Both gates in `features/edit_tool.gd` now check
`mode == Mode.CURVE` only — Edge mode always selects/moves the edge body, full stop; bending an edge
is exclusively the dedicated Curve tool's job now. See `CLAUDE.md` "Curved edges" (updated). Adjusted
`tests/unit/edit_tool_test.gd`'s Edge-mode bend tests accordingly (now assert no handle/no bend) and
moved the bow-then-straighten setup in `test_curve_mode_right_click_straightens_bowed_edge` to create
its initial bow via Curve mode instead of Edge mode.

---

## 2026-06-29 — Open lines (pen tool), reusing border styles on free edges

Reversed `TODO.md`'s "Open polylines" deferral (closed-shapes-only, from the editing overhaul).
New `Btn.LINE`/`ToolController.Id.LINE` toolbar tool (default key `L`): click-chains points into a
standalone open polyline — no face, ever.

**Why this was small.** The shared-vertex model never actually required edges to belong to a face —
`EdgeData` has no `face_id`, and rendering (`_draw_edges`), picking (`Picker.nearest_edge`),
persistence (`EdgeStore.to_json`/`from_json`), and SVG export (`SvgExporter._edge_svg`) all already
iterate edges independent of faces. `VertexStore.find_at` even shipped earlier with a docstring
anticipating this. So the only real gap was a *creation gesture* — `LineTool` — plus one new pure op,
`TopologyOps.add_open_polyline(doc, cells, layer, stroke, width, style, ...)`, a thin compose of the
two existing primitives `vertex_at_or_create` + `connect_vertices` (shared-vertex reuse + self-edge
rejection/dedup, both already tested) with **no face creation** at the end.

**`LineTool`** (`features/line_tool.gd`, new): accumulates clicked cells in `_cells` —
**preview-only**, no model writes until commit. `on_pressed`: clicking the last-placed point again
(which is also what a double-click at the same cell produces) finishes the chain instead of adding a
zero-length segment; otherwise appends. `on_secondary` (right-click) pops the last point.
`cancel()` (Esc) abandons the chain with nothing created; `confirm()` (Enter) and `deactivate()`
(switching tools) both commit it as one undo step via `add_open_polyline`. Stays in the Line tool
after finishing — no hand-off to another mode, since a line isn't a "shape to deform next." New
`ShortcutActions.GESTURE_CONFIRM` (Enter) is the mirror of the existing `GESTURE_CANCEL` (Esc); both
route through new `Tool.confirm()`/`ToolController.confirm_active()` (a no-op for every other tool).

**Border styles needed zero new code.** `EdgeData.style` + resolved `stroke/width/roughness/bowing/
sketch_passes` already exist on every edge; `LineTool._finish()` just threads `ctx.border_style` +
the resolved fields into `add_open_polyline`, the same way `AddShapeTool` already threads them into
`add_polygon_shape`. Every existing border path — `BordersPanel` row-click → `BorderApplySession`
over selected edges, live GG-edit → `_resolve_style_to_edges`, hand-drawn sketchy rendering
(`SketchStroke`, seeded by edge id) — works on a line's edges immediately, since none of that code
ever checked face membership.

**Canvas preview**: `CanvasView.set_line_preview(cells, cursor)`/`clear_line_preview()` (mirrors
`set_shape_preview`), drawn as placed-point dots + a rubber-band segment to the cursor — open only,
no closing segment, no fill.

---

## 2026-06-29 — Handmade-like lines: hand-drawn ("sketchy") border styles

Closed `TODO.md`'s "Handmade-like lines" item. The note wondered whether this needed the
Texturized-colors shader strategy (marker color → GLSL → bake) or a simpler alternative — it's the
latter: hand-drawn wobble is a *geometric* problem (perturb the stroke path), not a pixel one, so no
shader/baker/marker-color/export-contract was needed, and the existing border-style infrastructure
(library, dock, apply-session, GG-edit popup, edge `style` link) carried the whole feature with just
new fields + a shared perturbation function.

**Model.** `BorderStyle` gains `roughness`/`bowing`/`sketch_passes` (all default 0/0/1 = solid,
omitted from JSON at defaults); `EdgeData` gains the same three as a resolved cache, same treatment
as `stroke`/`width` — rendering/export read them unchanged, no library lookups. `is_sketchy()` on
both (`roughness > 0 or bowing > 0`) is the fast-path check every caller uses before reaching for
`SketchStroke`. `AssetDocument.FORMAT_VERSION` 4→5 (the usual `.get(...)` fallback, no migration).

**`features/sketch_stroke.gd`** (new, pure): `SketchStroke.passes(base, roughness, bowing,
passes_n, seed)` densifies a base world/grid-cell polyline (so jitter has room to read as hand-drawn
rather than bent corners), then per pass applies a seeded per-point Gaussian jitter (`roughness`)
plus one perpendicular half-sine bow across the whole span (`bowing`); endpoints stay pinned so
adjacent edges still meet at shared corners. Seeded by the edge id (and pass index) via
`RandomNumberGenerator`, so it's deterministic — same edge always wobbles the same way.

**Rendering + export — one shared base, two renderers.** `CanvasView`'s curved-edge sampling helper
was factored into `_edge_world_points(e, screen_len)` (straight chord or `EdgeData.sample`, now
reused by both the smooth and sketchy paths); `_draw_sketchy_edge` feeds it through
`SketchStroke.passes` and `draw_polyline`s each pass. `SvgExporter._sketchy_edge_svg` builds the same
kind of base (scaled by `px_per_cell` instead of zoom) and emits **one `<path>` with multiple
`M…L…` subpaths**, one per pass — plain geometry, so it rasterizes through Godot's thorvg importer
into the game texture exactly like any other stroke (no SVG metadata survives, but this isn't
relying on any). Both are seeded by the same edge id, so on-screen preview and the exported SVG
match pixel-for-pixel. Face fills are untouched — only edge strokes go sketchy, Rough.js-style.

**Apply/edit flow** mirrors the existing border-style wiring exactly: `BorderApplySession`
snapshots/restores/copies the three new fields alongside `style`/`stroke`/`width`;
`ColorEditPopup.edit_border` gained roughness/bowing sliders + a passes spinbox, emitting
`sketch_previewed` (live, no undo, same shape as `width_previewed`) and an extended
`border_committed(name, color, width, roughness, bowing, passes)`; `EditorShell._resolve_style_to_edges`
re-resolves all three onto every linked edge; `ToolContext` carries the resolved trio for
`AddShapeTool`. New edges thread them the same way `style`/`stroke`/`width` already did — added as
trailing optional params (default 0/0/1) on `EdgeStore.add`, `TopologyOps.connect_vertices`/
`add_polygon_shape`/`add_default_shape`, and copied through `insert_vertex_on_edge`/
`dissolve_vertex`/`mirror_across_axis` from the source edge(s) being split/merged/mirrored.
`BordersPanel`'s row preview draws wobbly when the style is sketchy, so the dock telegraphs the look
before you paint with it.

Deferred (see `TODO.md`): dashed/dotted strokes, hand-drawn *fills*, edge-stroke textures.

---

## 2026-06-29 — Border styles: named, reusable edge/face/shape borders

Closed `TODO.md`'s "Border lines" item. Modeled on Texturized colors: a game-wide named-style
library, a dock to manage it, and a live reference link so editing a style updates every element
using it — but resolving to plain SVG `stroke`/`stroke-width` instead of a shader.

**Model.** `BorderStyle` (id/name/color/width) + `BorderStyleLibrary` (id-keyed collection,
`seed_default_if_empty()` so there's always an "Outline" to paint with) + `BorderStyleLibraryIO`
(own `border_styles.json`, mirrors `TextureLibraryIO`) — all new, under `documents/`.
`EdgeData` gains `style: int = -1` (the linked `BorderStyle` id, omitted from JSON when unlinked);
`stroke`/`width` stay as the *resolved cache* so rendering/export need no changes. A face/shape's
"border" is just its boundary edges' style — no new per-face field, since the shared-vertex model
already means adjacent faces share an edge and its border. `AssetDocument.FORMAT_VERSION` 3→4
(loading an older file defaults `style` to -1 via the existing `.get(...)` fallback pattern, no
migration code).

**Topology.** `TopologyOps.add_polygon_shape`/`add_default_shape`/`connect_vertices` take an
optional `style` to link new edges; `insert_vertex_on_edge`/`dissolve_vertex`/
`mirror_across_axis` carry an edge's `style` through same as `stroke`/`width` already did. New
`boundary_edge_ids(doc, face_id)` maps a face/shape to its boundary edges (walks the loop via
`EdgeStore.find_between`) — how a face selection becomes "its edges" for style application.

**Rendering fix.** `CanvasView._draw_edges` was hardcoding on-screen stroke width to 2/3/6px
regardless of `e.width` (width was already serialized + exported to SVG, just never drawn) — now
`maxf(1.0, e.width * zoom)`, with selected/hover as a floor on top rather than a fixed override.
Ghost-copy preview got the same fix.

**Apply/edit flow.** `BorderApplySession` (mirrors `RecolorSession`) links+resolves a style onto a
face/edge selection with one undo step. `ui/borders_panel.gd` (mirrors `TexturePanel`, line-preview
swatch instead of a thumbnail) lists styles; a row click sets the active style for new shapes
*and* applies it to the current selection (`BorderApplySession`) in one action. `ColorEditPopup`
gains a `edit_border(name, color, width)` mode (name field + width spinbox alongside the existing
picker) resolving to new `border_committed`/`border_cancelled` signals instead of
`color_committed`/`edit_cancelled`, so the same popup serves both fill-recolor and border-style
editing without cross-wiring. GG on a face still does the old fill recolor; GG on an edge linked to
a style now opens that style's editor instead — editing it re-resolves onto every edge that links
to it (`editor_shell._resolve_style_to_edges`), live during drag (no history) and landed on
commit (one document-dirty mark + debounced library autosave; style edits don't push a document
undo step, same as a texture recipe re-bake). An edge with no linked style — e.g. loaded from a
pre-this-feature document — falls back to the old plain color-only recolor.

**Removed.** `ColorPanel`'s stroke-width spinbox (`UI_STROKE_WIDTH`/`DEFAULT_STROKE_WIDTH`) — width
is now a border-style property, not a paint-panel default. `AddShapeTool` no longer derives a new
shape's outline from `ctx.color.darkened(0.35)`; it now links `ctx.border_style` and takes its
resolved `ctx.stroke_color`/`ctx.width`.

Deferred (see `TODO.md`): edge-stroke *textures*, and "Handmade-like lines" (dash/hand-drawn
styling) — `BorderStyle` is left extensible for both.

---

## 2026-06-29 — Texturized colors: 3 polish-tier follow-ups (collision warning, perlin/voronoi, layout persistence)

Closed three items from `TODO.md`'s Texturized-colors follow-up list.

**Flat-vs-marker collision warning.** `ColorPanel` gains a `_warning` label + `set_warning(text)`
(mirrors `TextureGraphEditor`'s own warning label) — stays pure UI, no `TextureLibrary` reference.
`editor_shell._refresh_color_warning(c)` looks up `_texture_library.recipe_for_color(c)` (same
0.02 epsilon the game shader matches on) and pushes the message; called from `_on_color_changed`
and once at boot (after `set_defaults`, which doesn't emit) so an already-colliding saved paint
color warns on launch too. Non-blocking, per user decision — the color stays usable.

**Perlin + Voronoi noise nodes.** `TextureNodeTypes` gains `TYPE_PERLIN`/`TYPE_VORONOI`, same
shape as `value_noise` (one `uv` input, `scale`/`seed` params, FLOAT output ~0..1). Both reuse
value_noise's `mod(cell, period)` tiling trick: Perlin hashes each lattice corner to a gradient
angle and bilerps the corner dot-products with a quintic fade (remapped `*0.5+0.5`); Voronoi
hashes a feature point per 3x3 neighbor cell (neighbor *coordinates* wrapped by period before
hashing, distance itself unwrapped) and outputs the F1 (nearest) distance. Palette/codegen needed
no changes — both are registry-driven. Added two demo recipes to exercise them (now required by
`test_every_node_type_used_at_least_once`): "Marble" (perlin → smoothstep → gradient) and "Cracked
Stone" (voronoi → smoothstep → gradient, dark cracks at cell boundaries). Demo set grows 20 → 22;
their markers are hand-picked HSV extremes (`_EXTRA_MARKERS`) since they fall outside the existing
two-ring procedural scheme.

**Node-graph layout persistence.** `TextureGraphEditor` now connects `GraphEdit.end_node_move` →
writes every `TextureNodeUI.position_offset` back into its `NodeEntry.position`, then emits a new
`layout_changed(recipe_id)` signal — separate from `changed` because a pure layout move is not
pixel-visible, so the shell's handler (`_on_texture_layout_changed`) only debounce-autosaves
(`_mark_texture_dirty`) without the baker-invalidate/dock-refresh/canvas-redraw `changed` triggers.
`NodeEntry.position` already serialized; no model change needed.

Remaining follow-ups (`.svg` `.import` lossless/nearest patch, edge-stroke textures) are unstarted.

---

## 2026-06-28 — Textures dock: real baked thumbnails + own Draw-workspace column

`TexturePanel` rows showed a flat 16×16 `ColorRect` of `marker_color` — not the recipe's actual
pattern. Rows now carry a `_Thumb` (64×64 `Control`, custom `_draw`) that tiles the baker's 128px
bake 2×2 into itself so the seamless repeat reads at a glance, falling back to the flat marker color
until the first bake lands. `TexturePanel.set_baker(TextureBaker)` wires the panel to the shared
baker (call before the first `refresh()`); `refresh()` now requests each row's bake via
`baker.get_texture(recipe)` and tracks rows by id (`_rows_by_id`) so the async `baked(id)` signal
can push the result into the right row once the GPU frame lands — mirrors the existing
`TextureGraphEditor._refresh_preview`/`_on_baked` pattern. `_list` is wrapped in a `ScrollContainer`
since rows are taller now.

In the Draw workspace, Textures no longer shares the 250px Layers/Color/Reference column — it got
squeezed at the bottom with the bigger rows. It now sits in its own 240px `PanelContainer` at the
end of the dock row (`editor_shell._build_draw_view`), giving the list real room. The Textures
workspace's own dock (`_textures_dock`, already alone above the live Preview) picked up the same
thumbnail rows for free. Both panel instances get `set_baker(_texture_baker)` in `_ready` before
their first `refresh`. Guarded by new `texture_panel_test.gd` cases (fallback-color-without-baker,
manual `set_texture`, `_rows_by_id` indexing) — kept GPU/async-free for headless safety, per the
existing `texture_baker_test.gd` convention.

---

## 2026-06-28 — 10 demo textures + two GraphEdit connection-rendering bugs

Authored 10 demo procedural textures for the *stronghold* target game (Witcher-like
medieval-fantasy), and in reviewing them in the live editor uncovered two real
`TextureGraphEditor` connection bugs.

**Demo textures** (`tools/demo_texture_recipes.gd` — `DemoTextureRecipes.build()`): a complexity
ramp from a 3-node Tiled Floor up to ~11-node Mossy Cobblestone / Arcane Rune Floor, together
exercising every `TextureNodeTypes` type. Built via the real `TextureGraph` API (so they open and
edit normally in the Textures workspace), markers spread on the hue wheel to clear
`TextureLibrary.MIN_MARKER_DISTANCE`. `tools/seed_demo_textures.gd` (headless `--script`) serializes
them to the game-wide `texture_library.json`, replacing the empty stub. Guarded by
`tests/unit/demo_texture_recipes_test.gd` (10 recipes, markers spaced, every graph codegens with no
magenta fallback, all node types used, JSON round-trip).

**Bug 1 — slot vs port off-by-one.** `_rebuild_graph_edit`/`_on_connection_request`/
`_on_disconnection_request` treated a GraphEdit *port* index as a *slot/row* index. The output sits
on row 0 so inputs are on rows 1+, but `connect_node`/`connection_request` count ports *per side*
(first input == port 0). Passing `input_idx + 1` (and `to_port - 1`) drew single-input links to a
nonexistent port (not drawn) and multi-input links one slot off. Fixed to use the port index
directly. Two old tests had baked the wrong convention in; corrected + added
`test_load_rebuilds_connections_at_correct_input_ports`.

**Bug 2 — recipe-switch name collision.** `_rebuild_graph_edit` cleared old node UIs with deferred
`queue_free()`. Each `TextureNodeUI` is named `"n<id>"` and graph ids restart per recipe, so on a
recipe *switch* the previous recipe's `n1..` were still in the tree when the new `n1..` were added —
a name collision that silently renamed the new nodes, so `connect_node` wired to the dying old node
and the connection vanished. Only the first recipe loaded at boot rendered correctly; every switch
after was partially/fully unwired (intermittent by node count/timing). Fixed by `clear_connections()`
+ synchronous `remove_child` before rebuilding. Guarded by
`test_switching_recipes_rewires_connections`. Both bugs were verified against real rendered frames
(headless can't draw connection lines), since `get_connection_list()` alone looked correct.

**Gate**: parse clean · 273 tests green · EXE rebuilt.

---

## 2026-06-27 — Textures workspace UI/UX cleanup

Follow-up polish on the Textures workspace after the ribbon switch.

- **Header no longer stretches half-empty.** `TextureGraphEditor._ready` was rebuilt around two
  small builders (`_build_header`, `_build_palette`). The name/marker/tiling row now lives in a
  `PanelContainer` bar with `size_flags_vertical = SHRINK_BEGIN`, and the warning + palette get the
  same shrink-begin flag — so header furniture hugs the top at natural height and only the
  `GraphEdit` canvas (`EXPAND_FILL`) grows. The previous bar relied on default `SIZE_FILL` and
  could read as a tall blank band above the node graph.
- **Node palette wraps** (`HBoxContainer` → `HFlowContainer`, with a leading "Add node:" label) so
  all 13 `+ Type` buttons stay visible/reachable on a narrow editor instead of clipping off-right.
- **Preview thumbnail** bumped 36→48 px and labelled, behind a `VSeparator`.
- **New nodes spawn clear of GraphEdit's built-in top-left zoom toolbar.** Spawn origin moved to
  `_SPAWN_ORIGIN = (60, 140)` (+`_SPAWN_CASCADE` per node) in `TextureGraphEditor._on_add_node`;
  the seeded UV→Output skeleton in `EditorShell._new_texture` moved to `(60,160)`/`(380,160)`.
  Regression test `test_add_node_spawns_clear_of_graph_toolbar` asserts spawn `y > 50`.
- **Ribbon toggle padding.** `EditorShell._view_button` now pads its accent "pressed" stylebox
  (content margins 10/10/4/4) so the active workspace button's label keeps the same inset/width as
  the inactive one (no width jump, no clipped "Draw").

---

## 2026-06-27 — Textures workspace: header row height bug + node-spawn centering

Follow-up to the polish pass above, after closer inspection of a built screenshot.

- **Root cause of the still-tall header row: `TextureRect.expand_mode` default
  (`EXPAND_KEEP_SIZE`) ignores `custom_minimum_size` and forces the control to the *baked
  texture's pixel size* once a texture is assigned** — the 30×30 preview swatch was blowing back
  out to the bake resolution the instant a recipe loaded. Fix wasn't a bigger box, it was moving
  the box: `TextureGraphEditor.get_preview_control()` now sets `expand_mode =
  TextureRect.EXPAND_IGNORE_SIZE` and hands the `_preview` node to `EditorShell
  ._build_textures_view`, which mounts it (in a `CenterContainer`, under a "Preview" header +
  divider) at the bottom of the Textures workspace's recipe-list dock — below `_textures_dock`,
  not in the graph editor's header bar. The header (`_build_header`) is back to just Name/Marker/
  Tiling; a toolbar row and a result swatch don't belong in the same bar regardless of sizing.
- **Empty `_warning` label no longer reserves a blank row.** It's `visible = false` until there's
  actually a marker-collision message (`_set_warning` helper); previously an empty `Label` still
  claimed its line height between the header and the node palette.
- **Header panel margins tightened** (`content_margin_top/bottom = 3.0`) — was relying on the
  default panel stylebox's roomier padding.
- **Seeded/added nodes now get framed centred in the GraphEdit viewport** instead of relying on a
  fixed spawn coordinate to merely clear the corner zoom toolbar. `TextureGraphEditor._process`
  (only running while `_needs_center` is set, right after `load_recipe`) computes the bounding box
  of the just-built `_node_uis` and centers `scroll_offset` on it once the GraphEdit has a real
  laid-out size — `_SPAWN_ORIGIN`/`_SPAWN_CASCADE` still place new nodes' graph-space coordinates,
  this just stops the *view* from parking them under the toolbar on first load.

---

## 2026-06-27 — Textures workspace: ribbon Draw/Textures switch replaces the modal node-graph dialog

Promoted the node-graph texture editor (phase 3, below) from a modal popup to a full workspace.
A top-ribbon `[Draw][Textures]` toggle (`EditorShell._build_file_bar`/`_set_view`) swaps the
central+docked area between the normal SVG drawing view (toolbar + canvas + Layers/Color/Texture-
pick/Reference dock, now built by `_build_draw_view`) and a new Textures view
(`_build_textures_view`): a full-area node-graph editor plus its own `TexturePanel` recipe-list
dock. Both views are built once and just toggle `visible` — switching back to Draw and returning
to Textures later resumes exactly where the graph editor was (scroll/zoom, in-flight edits), since
nothing is freed.

**`TextureEditorDialog` → `TextureGraphEditor`** (`ui/texture_editor_dialog.gd` renamed to
`ui/texture_graph_editor.gd`): root changed from `PopupPanel` to `VBoxContainer`, and `edit()`
(which cloned the recipe via `to_json()`/`from_json()` so Cancel could discard changes) became
`load_recipe()`, which takes the *live* `TextureRecipe` object already stored in the shell's
`TextureLibrary` and edits it **in place** — no clone, no Save/Cancel buttons, matching the app's
existing "no Save button, autosaves" rule for `.svgart` documents. Every mutation (node add/
connect/disconnect/delete, name/tiling/marker field change) now emits `changed(recipe_id)` instead
of waiting for a Save click. A colliding marker color reverts the picker to the recipe's current
color and shows the warning label, rather than just disabling a Save button — there's no commit
gate left to hang the check on, so the picker itself enforces `TextureLibrary.MIN_MARKER_DISTANCE`
synchronously. Added `clear()` (back to an empty-state placeholder label) for when the recipe
being edited gets deleted out from under the editor.

**Shell wiring** (`main/editor_shell.gd`): `_edit_texture(id)` loads a recipe and switches to the
Textures view; `_new_texture()` adds a blank UV→Output draft straight into the library (picking a
free marker color from a small fixed palette, `_free_marker_color`) and opens it the same way.
`TexturePanel`'s row-click/✎/"New texture…" signals now route through these from *both* docks —
the Draw view's dock still uses row-click to select the paint-with recipe (unchanged), but ✎/New
now jump to the Textures workspace instead of popping the old dialog. `_on_texture_graph_changed`
(the `changed` handler) re-bakes the `TextureBaker` cache, refreshes both `TexturePanel`s, repaints
the canvas, and starts a second debounced autosave timer (`_texture_autosave_timer`, mirroring the
document's `_autosave_timer`) that flushes the whole library to `texture_library.json` after
`AUTOSAVE_DELAY_SEC` of inactivity — flushed immediately on row-delete and on app close, same as
the document autosave.

No new keyboard shortcut was added for the ribbon switch (mouse-only, like the file-bar buttons
already were).

---

## 2026-06-27 — Texturized colors, phase 1: pure model + shader codegen + export contract

Started the "Texturized colors" `TODO.md` item: special "marker" colors that the *stronghold* game
renders as a procedural texture (grass, wood, …) via a shared Godot shader, authored in-editor via
a node graph (later phase). This phase ships the pure model + GLSL codegen + game-export contract
only — no UI yet.

**Key design call:** the editor exports a flat `.svg`; Godot imports it through thorvg to a
rasterized `CompressedTexture2D` — no SVG metadata survives that import, only pixels. So a "texture
color" can only work as a **marker color**: the game runs one shared `canvas_item` shader that
matches each sampled pixel against a registry of marker colors (within an epsilon, to absorb
anti-aliasing/compression) and substitutes that recipe's procedural color. This needed **zero**
changes to `FaceData`/`EdgeData`/`AssetDocument`/`SvgExporter` — a face's existing `fill: Color` is
already the marker, so `.svgart`/`.svg` round-trip it for free, no `FORMAT_VERSION` bump.

- **`documents/texture_node_types.gd`** (`TextureNodeTypes`): pure registry of node-type defs
  (id, input ports, single output type, params, a GLSL-generating `Callable`). Starter set: `uv`,
  `color_constant`, `gradient`, `checker`, `stripes`, `value_noise` (a tiling-safe hashed/bilerped
  noise — perlin/voronoi can register as additional types later with no architecture change),
  `mix`/`add`/`multiply`, `clamp`/`remap`/`smoothstep`, `output`.
- **`documents/texture_graph.gd`** (`TextureGraph`): nodes (`NodeEntry`: type + params + named-port
  → source-node-id wiring + editor-only `position`) and `topo_sort_from(root)` (cycle → empty array).
  JSON round-trips param values using each param's declared type (Color params serialize as hex via
  `TextureNodeTypes` lookup, not a bare number).
- **`documents/shader_codegen.gd`** (`ShaderCodegen`): pure `TextureGraph` → `vec4 recipe_<id>(vec2
  uv)` (topo-sorted node lines; a missing Output node or a cycle degrades to a magenta error color
  instead of failing); `TextureLibrary` → the full `textures.gdshader`, whose `fragment()` reads
  `pixel_uv = UV / TEXTURE_PIXEL_SIZE` (source-pixel coords, so tiling scale stays consistent
  regardless of in-game sprite zoom) and dispatches to whichever recipe's marker color the sampled
  albedo matches within `EPSILON = 0.02`.
- **`documents/texture_recipe.gd`** / **`texture_library.gd`**: `TextureRecipe` (id, name,
  marker_color, tiling, graph) and `TextureLibrary` (the recipe collection + `recipe_for_color`
  lookup + `is_marker_available` uniqueness check, `MIN_MARKER_DISTANCE = 0.08` so two recipes can't
  collide under the shader's matching epsilon). Game-wide, not per-document.
- **`documents/texture_library_io.gd`** / **`texture_export.gd`**: `TextureLibraryIO` (the editor's
  own `texture_library.json` save/load, mirrors `DocumentIO`) vs. `TextureExport` (writes the
  game-facing `textures.gdshader` + `texture_registry.json` to a target dir, mirrors `SvgWriter`) —
  two distinct files for two distinct audiences, the editor's source of truth vs. the regenerated
  game contract.
- **`core/settings_keys.gd`**: new `SECTION_TEXTURE` (`TEXTURE_LIBRARY_PATH`,
  `TEXTURE_ACTIVE_RECIPE`), default library path under the stronghold assets target dir.
- Tests: `tests/unit/texture_{node_types,graph,recipe,library,library_io,export}_test.gd` +
  `shader_codegen_test.gd` (25 new tests; topo-sort/cycle, marker epsilon-matching/uniqueness, JSON
  round-trips, codegen structure incl. the magenta fallbacks, export file IO).

Not yet built (later phases, see `TODO.md`): the `TextureBaker` (bakes a recipe to a tiling
`ImageTexture` via an offscreen `SubViewport` running this same generated shader) that
`CanvasView._draw_faces` will use for a live procedural preview on painted faces; the node-graph
editor UI (`GraphEdit`-based); paint-tool/shell wiring to actually select and apply a recipe.

---

## 2026-06-27 — Texturized colors, phase 2: live canvas preview + paint wiring

Built on phase 1's pure model (see the entry below) to make a texture recipe actually paintable and
visible: a baker that renders the procedural pattern, CanvasView drawing it on faces, a minimal
panel to pick/add/delete recipes, and shell wiring + an export step.

- **`features/texture_baker.gd`** (`TextureBaker`, a `Node`): renders `ShaderCodegen.preview_shader`
  through a reused offscreen `SubViewport`+`ColorRect`+`ShaderMaterial` (`BAKE_SIZE = 128`),
  producing one tile period of the pattern as an `ImageTexture`. Baking is asynchronous (`await
  RenderingServer.frame_post_draw`); `get_texture(recipe)` returns the cached bake (keyed by a
  content hash of the recipe's graph, so an edited graph re-bakes) or `null` while a fresh one is
  queued, emitting `baked` once it lands so a caller just `queue_redraw()`s. Bakes are serialized
  through a one-at-a-time queue since a single `SubViewport` is reused. **Not exercised by the
  headless test suite** — compiling a `Shader` still allocates RenderingServer RIDs that the dummy
  renderer never finishes releasing before process exit ("leaked at exit"), so, like `CanvasView`'s
  own pixel rendering, this is verified by running the EXE instead; `tests/unit/texture_baker_test.gd`
  covers only the pure hash/cache/invalidate bookkeeping.
- **`documents/shader_codegen.gd`**: added `preview_shader(recipe)` — `COLOR = recipe_<id>(UV)` over
  the full quad (distinct from `library_shader`'s marker-matching `fragment()`), so the baker
  renders the pattern directly without needing a marker color to match against.
- **`ui/canvas_view.gd`**: `set_texture_resolver(library, baker)` wires both in; `_draw_face_fill`
  (replacing the direct `draw_colored_polygon(pts, f.fill)` call in `_draw_faces`) looks up
  `library.recipe_for_color(f.fill)` and, once that recipe's bake is ready, draws the face with
  `draw_colored_polygon(pts, Color.WHITE, uvs, tex)` instead — falling back to the flat marker color
  while baking is in flight. `_face_uvs` derives each UV from `_screen_to_world(point) *
  px_per_cell / recipe.tiling` (a new private helper factored out of the existing `cursor_world()`,
  the inverse of `_world_screen`/`_cell_screen`) — source-pixel units divided by the tiling period,
  matching `ShaderCodegen.library_shader`'s convention exactly, so editor preview and game render
  agree regardless of pan/zoom. `texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED` (new `_ready()`)
  so UVs past 1.0 tile instead of clamping.
- **`ui/texture_panel.gd`** (`TexturePanel`, new dock panel under `ColorPanel`): a minimal
  select-to-paint list — each recipe is a swatch + name row (inner `_Row` owns its own
  `_gui_input`, mirrors `LayersPanel._Row`) that emits `recipe_selected`/`recipe_delete_requested`;
  an inline name/marker-color/tiling row emits `recipe_add_requested`. No node-graph authoring here
  — that's the next phase; a newly-added recipe gets a placeholder checker graph from the shell so
  there's immediately something to bake/paint.
- **`main/editor_shell.gd`**: `_setup_textures()` (called early in `_ready()`, before `_build_ui()`)
  creates the `TextureBaker` and loads the (game-wide) `TextureLibrary` via `TextureLibraryIO.open`
  at `SettingsKeys.TEXTURE_LIBRARY_PATH`. Selecting a recipe just sets `ctx.color = marker_color` —
  `PaintTool`/`AddShapeTool` already paint with `ctx.color` unmodified, so no tool-side change was
  needed. Add/delete persist immediately via `TextureLibraryIO.save` (no debounce — these are
  discrete, infrequent actions, unlike continuous drags). `_export_textures()` (called after a
  successful SVG export) writes the shared `textures.gdshader` + `texture_registry.json` to
  `target_dir/textures/` — cheap and idempotent, so the game contract always matches the current
  library; written at the export target's root since it's game-wide, not per-asset.
- Tests: `tests/unit/texture_panel_test.gd` (row click/delete/add, active-highlight),
  `shader_codegen_test.gd` (+`preview_shader`), `canvas_view_test.gd` (+`_screen_to_world` round
  trip, `set_texture_resolver` safety), `texture_baker_test.gd` (hash/cache/invalidate only, see
  above) — 12 new tests.

Not yet built (phase 3, see `TODO.md`): the node-graph editor dialog to actually design a recipe's
pattern (today every new recipe gets the same placeholder checker graph).

---

## 2026-06-27 — Texturized colors, phase 3: node-graph editor

Replaces the placeholder-checker-graph stopgap from phase 2 with the real built-in texture-maker:
a `GraphEdit`-based dialog to actually design a recipe's pattern. `TextureNodeTypes`/`TextureGraph`/
`ShaderCodegen` (phase 1) needed no changes — they were already designed for this.

- **`ui/texture_node_ui.gd`** (`TextureNodeUI extends GraphNode`): builds one `GraphNode` from a
  `TextureGraph.NodeEntry` + its `TextureNodeTypes.NodeTypeDef` — a fixed row order
  `[output, input.., param..]` (output always row/slot 0, so a connection's `from_port` is always
  0 and only `to_port` needs mapping back to a named input). Param rows (no port) get a live
  widget — `ColorPickerButton` for a VEC4 (color) param, `SpinBox` for FLOAT — emitting
  `param_changed(node_id, param_name, value)` on edit.
- **`ui/texture_editor_dialog.gd`** (`TextureEditorDialog extends PopupPanel`): hosts the
  name/marker-color/tiling fields, a small live-preview `TextureRect`, a node-type palette (one
  "+ Label" button per `TextureNodeTypes.ids()`), and the `GraphEdit` itself. `edit(recipe,
  library, baker, is_new)` clones the recipe (`TextureRecipe.from_json(recipe.to_json())`) so
  Cancel discards every change; Save validates (non-empty name, marker color not colliding —
  `TextureLibrary.is_marker_available`) and emits `recipe_saved(recipe, is_new)`. `GraphEdit`'s
  `connection_request`/`disconnection_request`/`delete_nodes_request` signals translate straight
  into `TextureGraph.connect_input`/`disconnect_input`/`remove_node` calls (mapping `to_port - 1`
  to the target node type's `def.inputs[idx].name`), then resync the visual via `connect_node`/
  `disconnect_node` or a full `_rebuild_graph_edit()`. Live preview reuses the shell's
  `TextureBaker` **under the same recipe id** as the original (not a separate scratch id), so the
  dialog and the canvas share one cache entry — editing live-updates what's already painted.
  **Gotcha hit:** `GraphEdit` owns its own internal furniture child (`_connection_layer`) that
  shows up in a plain `get_children()` call — `_rebuild_graph_edit()`'s clear-and-rebuild loop had
  to filter to `is TextureNodeUI` instead of freeing every child, or it was tearing down GraphEdit's
  own connection-line renderer on every edit.
- **`documents/texture_library.gd`**: added `replace(recipe)` (overwrites the stored recipe by id;
  no-op if that id isn't present) — how a saved edit gets committed back.
- **`ui/texture_panel.gd`**: dropped the inline name/marker-color/tiling/+ add row (that's the
  dialog's job now); each row gets an Edit (✎) button (`recipe_edit_requested`) alongside the
  existing select/delete; a single "New texture…" button (`new_texture_requested`, no args — the
  dialog collects the new recipe's fields) replaces it.
- **`main/editor_shell.gd`**: `_on_texture_new_requested` opens the editor on a throwaway draft
  (`id = -1`, a bare `UV -> Output` skeleton so there's something to wire immediately) — nothing
  touches the library until Save. `_on_texture_recipe_saved` does the two different commits: a new
  draft calls `TextureLibrary.add()` (which only takes name/marker/tiling) then copies the
  designed graph in via JSON; an edit calls `TextureLibrary.replace()` directly and invalidates that
  recipe's bake. Both re-validate the marker color before writing (defense in depth — the dialog
  already gates Save on this).
- Tests: `texture_node_ui_test.gd` (row/slot layout, param-widget signal), `texture_editor_dialog_test.gd`
  (add/connect/disconnect/delete on the working graph, save emits committed fields, marker collision
  disables Save — baker always passed as `null` so these never touch real shader compilation, same
  reasoning as `texture_baker_test.gd`), rewritten `texture_panel_test.gd`, `+replace` in
  `texture_library_test.gd` — 14 new tests (260 total). **Gotcha hit (test-writing, not project
  code):** a lambda closing over a local `int` counter (`var got := 0; ... func(): got += 1`)
  silently fails — GDScript closures capture primitives by value, not by reference; the existing
  `var got: Array = []; got.append(...)` idiom used throughout this suite works because Array is a
  reference type. Stick to that idiom for future signal-capture assertions.

Texturized colors is now feature-complete end to end: paint a marker color (via the node-graph
editor or by picking an existing recipe), see the real procedural pattern live on the canvas, export
writes the `.svg` (marker color in `fill`) plus the shared `textures.gdshader` +
`texture_registry.json` to the game's assets folder. Remaining follow-ups are polish-tier — see
`TODO.md`.

---

## 2026-06-27 — Autosave replaces the Save button

Removed the explicit "Save" action from the UI; the editor now saves on its own.

- **`main/editor_shell.gd`**: a new doc gets `_current_path` immediately — `_unique_new_path()`
  picks the first free `untitled[-N].svgart` in the projects dir, but nothing is written to disk
  until the first real edit. Every site that used to just set `_dirty = true` (`_after_model_change`,
  grid-cells/px-per-cell/curved-faces settings handlers) now also calls `_schedule_autosave()`, which
  (re)starts a one-shot `Timer` (`AUTOSAVE_DELAY_SEC = 1.0`); its `timeout` calls `_flush_autosave()`,
  which writes via `DocumentIO.save` if still dirty. A burst of edits (e.g. a drag) collapses into one
  write, 1s after the last change.
- `_save()` (still bound to Ctrl+S, no longer a button) just forces the pending write now
  (`_autosave_timer.stop()` + `_flush_autosave()`) instead of the old "save, or prompt if no path yet"
  logic — there's always a path now.
- `_new_document()`/`_do_open()` call `_save()` first, flushing the **outgoing** doc before it's
  replaced — otherwise a New/Open inside the debounce window would drop the last edit.
- Quitting flushes too: `_ready()` calls `get_tree().set_auto_accept_quit(false)`, and
  `_notification(NOTIFICATION_WM_CLOSE_REQUEST)` calls `_flush_autosave()` then `get_tree().quit()`.
- File bar is now New / Open / **Save As** / Export. `Save As` is unchanged — it's "save a copy under
  a new name/location," the only way to rename the project file, distinct from autosave's job.

---

## 2026-06-27 — Dock the left toolbar (was a floating island)

`ToolBar` moves from a floating overlay pinned over the canvas's top-left corner to a real left
column in the `body` HBox, sized/positioned by the container instead of manual anchors/offsets —
mirrors the right dock (`LayersPanel`/`ColorPanel`/`ReferencePanel`).

- **`main/editor_shell.gd`** `_build_ui()`: `_toolbar` now added to `body` as the first child
  (`size_flags_vertical = SIZE_EXPAND_FILL`), before `canvas_host`. `canvas_host` no longer parents
  the toolbar.
- **`ui/toolbar.gd`**: dropped the rounded/shadowed `make_floating_panel_style()` override so it
  inherits the theme's flat `PanelContainer` style (matches the right dock); removed the manual
  `anchor_*`/`offset_*` floating-layout code (`_apply_float_layout`, `MARGIN`) now that a container
  owns its rect. Added an expand-fill spacer `Control` before the settings gear so the gear pins to
  the bottom of the full-height column instead of sitting right under the last tool button.
- `ThemeProvider.make_floating_panel_style()` left in place (unused for now, cheap to keep for a
  future popup) — only `ToolBar` referenced it.

---

## 2026-06-27 — Curved edges (quadratic/cubic bezier) + curved faces

Reverses the "grid-limited straight lines only" deferral. Edges can now bow (quadratic, one handle)
or S-curve (cubic, two handles); vertices stay integer-grid, only the curve's control offsets are
fractional. Two ways to bend a line: a quick chord-midpoint grab in Edge mode, or a dedicated Curve
mode with both cubic handles, straighten, and kind-cycling. Faces can optionally bow their fill to
match a curved boundary. Built in 7 ordered milestones, each left the parse check + full test suite
green before the next.

- **`documents/edge_data.gd`**: `EdgeData` gained `curve:CurveKind` (STRAIGHT/QUAD/CUBIC) + `cp1`/
  `cp2:Vector2` **offsets** (not positions) — QUAD's `cp1` offsets the chord midpoint; CUBIC's
  `cp1`/`cp2` offset endpoints `a`/`b` respectively, so a curve rides along for free when its
  vertices move or mirror (same reason edges don't store positions at all). All curve math lives
  here, pure and shared by every caller: `abs_controls`/`handle_points` (absolute control points —
  the latter never empty, so even a STRAIGHT edge has a grabbable midpoint), `set_control_from_world`
  (drag → offset, promotes STRAIGHT→QUAD/CUBIC), `sample` (polyline approximation), `svg_tail`/
  `oriented_svg_tail` (SVG path commands, the latter reversible for walking a face boundary either
  way), `subdivide` (de Casteljau split, for insert-vertex-on-edge), `nearest_t` (project a point
  onto the curve, for subdivide's parameter), `cycle_kind`. JSON omits curve keys when STRAIGHT, so
  old files round-trip byte-identical.
- **`documents/asset_document.gd`**: `FORMAT_VERSION` 2→3, new `curved_faces:bool` field +
  JSON key. Both load with plain `.get(...)` defaults — no explicit migration code, an old `.svgart`
  just loads straight/flat.
- **`features/grid_snapper.gd`**: added `world_to_screen` (fractional grid-space point → screen,
  alongside the integer-cell-only `cell_to_screen`) for drawing/picking curve handles.
- **`ui/canvas_view.gd`**: curved edges draw via a sampled `draw_polyline` (`_curve_screen_points`,
  steps scaled to on-screen chord length); curved faces (`AssetDocument.curved_faces`) fill/outline
  by walking the loop edge-by-edge (`_curved_face_points`, reusing `_curve_screen_points`, oriented
  per edge vs. loop direction) instead of the straight corner list. New overlay
  `set_curve_handles(edge_id)`/`_draw_curve_handles` draws the anchor→handle guide line(s) + dot(s)
  for whichever edge Edge/Curve mode is showing.
- **`features/picker.gd`**: `nearest_edge` measures a curved edge's sampled polyline, not its chord;
  new `nearest_curve_handle(doc, screen, ..., scope_edge_ids)` hit-tests handles, scoped to specific
  edges (the hovered/selected one) so a handle elsewhere can't steal a click. New `MODE_CURVE`.
- **`features/edit_tool.gd`**: new `HANDLE` drag state (`_try_grab_handle`/`_drag_handle`, lazy-undo
  like the existing `MOVE` state) shared by both interactions. **Edge mode**: hovering any edge shows
  its chord-midpoint handle; pressing exactly on it bends to QUAD (checked before the normal
  select/move, since a straight edge's handle sits ON the chord — elsewhere on the chord still
  selects/moves as before). New **Curve mode**: shows the hovered/selected edge's handle(s) (both
  for CUBIC), press only selects (never moves the body), right-click straightens (`curve =
  STRAIGHT`, cp data kept in case you cycle back), and `cycle_curve_kind()` walks the lone selected
  edge STRAIGHT→QUAD→CUBIC→STRAIGHT.
- **`features/topology_ops.gd`**: `insert_vertex_on_edge` subdivides a curved edge at the parameter
  nearest the click (`EdgeData.nearest_t` + `subdivide`) so both halves keep the bow — the new
  vertex itself stays the exact clicked grid cell, only the two halves' control offsets come from
  the (fractional) split. `dissolve_vertex` already fell back to straight for free (`EdgeStore.add`
  never carries curve data) — added a regression test, no code change needed.
  `mirror_across_axis` now reflects `cp1`/`cp2` (negates the axis component) so a mirrored curve
  keeps its bow.
- **`documents/svg_exporter.gd`**: curved edges emit `<path d="M.. Q../C..">` instead of `<line>`;
  curved faces (`doc.curved_faces`) emit a closed `<path>` walking the boundary instead of
  `<polygon>` — straight sides still emit `L`, so the path degrades to a polygon shape when nothing
  on the loop is actually curved.
- **`features/tool_context.gd`**: new `curve_snap:bool` (round a dragged handle's absolute position
  to the grid) — a plain shared field like `color`/`width`, seeded from `Settings` by the shell.
- **UI wiring** (`ui/toolbar.gd`, `ui/tool_button.gd`, `features/shortcut_actions.gd`,
  `ui/settings_dialog.gd`, `main/editor_shell.gd`): new toolbar `Curve` button (`4`) + glyph (bowed
  curve with a control dot, vs. Edge's straight line); new shortcuts `mode_curve` (`4`) and
  `curve_cycle_kind` (`C`); `SettingsDialog` gained "Snap curve handles to grid" and "Faces follow
  curved edges" checkboxes (the latter, like grid-cell/px-per-cell, applies to the current doc too,
  not just future ones) backed by new `SettingsKeys.EDITOR_CURVE_SNAP`/`EXPORT_CURVED_FACES`.
- Tests: `tests/unit/edge_data_test.gd` (new — curve JSON round-trip, sampling, subdivision,
  `nearest_t`, oriented SVG tails, kind cycling); extended `grid_snapper_test.gd`,
  `canvas_view_test.gd`, `picker_test.gd`, `edit_tool_test.gd`, `topology_ops_test.gd`,
  `svg_exporter_test.gd`, `asset_document_test.gd` (v2-file-loads-straight regression),
  `settings_dialog_test.gd`, `toolbar_test.gd`. 206 suite tests passing.

---

## 2026-06-26 — Curved-faces default flipped on; Shape/Curve shortcut order fixed

Two bug reports from using the new Curve mode: (1) bowing an edge left the face fill flat/unbowed —
`AssetDocument.curved_faces` was a real per-doc toggle (Settings → "Faces follow curved edges") but
defaulted **off**, so a freshly-bowed edge always looked clipped by the still-flat fill; (2) the
toolbar's Shape/Curve shortcut numbers didn't match their visual order — Shape (which sits *above*
Curve in the tool island) had keycap `S` while Curve had `4`, so the numeric sequence read `1 2 3 [S] 4`
instead of `1 2 3 4 5`.

- **`core/settings_keys.gd`**: `DEFAULT_CURVED_FACES` flipped `false` → `true` — new documents (and
  the Settings-seeded default for the checkbox) now bow their fill to match curved edges out of the
  box.
- **`documents/asset_document.gd`**: `from_json`'s legacy-load fallback for the `curved_faces` key
  decoupled from that constant — hardcoded to `false` instead. A pre-curve (`FORMAT_VERSION` < 3)
  `.svgart` never had bowed fills, so loading one must keep rendering flat even though *new* docs now
  default to bowed; same key, two different "no value present" meanings (new-doc default vs.
  legacy-file migration), so one shared constant was wrong once they diverged.
- **`features/shortcut_actions.gd`**: `MODE_SHAPE` defaults gained `KEY_4` (primary) alongside the
  existing `KEY_S` (kept as a secondary mnemonic, same pattern as Vertex's `1`+`V`); `MODE_CURVE`
  moved to `KEY_5`. **`ui/toolbar.gd`**: badges/tooltips updated to match (Shape shows "4", Curve
  shows "5") — `tests/unit/toolbar_test.gd`'s tooltip assertion updated accordingly.
- **`tests/unit/svg_exporter_test.gd`**: two tests asserting the flat-`<polygon>` export path now set
  `doc.curved_faces = false` explicitly, since that path is no longer the `AssetDocument.new()` default.

---

## 2026-06-26 — Layers panel redesign (custom rows, drag reorder, lock enforcement)

Right-dock `LayersPanel` rebuilt around custom-drawn rows instead of generic `Button`/`CheckButton`
rows + a shared bottom rename field. New per-row affordances: eye + lock vector glyphs (drawn like
`ToolButton`'s glyphs), double-click-to-rename inline, drag-and-drop reorder, and a hover-only trash
glyph for delete. The old top `+`/`Del`/▲▼ button bar is gone — `+` is now a full-width "Add Layer"
row below the list; delete lives per-row. `ColorPanel`/`ReferencePanel` got a matching light restyle
(bright section header + divider via new `ThemeProvider` helpers).

- **`ui/layers_panel.gd`** (rewritten): inner class `_Row extends Control` owns drawing + input for
  one row — eye/lock/trash hit-rects checked before select/rename in `_gui_input` (grab-on-press,
  mirroring `EditTool`'s idiom); double-click starts an overlay `LineEdit` for rename (Enter commits,
  Esc cancels via a `_rename_cancelled` flag consumed by the `focus_exited` handler); drag via
  `_get_drag_data`/`_can_drop_data`/`_drop_data` (first codebase use of Godot's native D&D). Drop
  target conversion: the panel caches `_ui_order` (top-first ids from the last `refresh()`) and
  `_on_row_drop` maps the dragged id's new top-first slot back to a bottom-first `LayerStore` index
  via `store_index = ui_order.size() - 1 - insert_at` (reversal of the display order). New signals:
  `lock_set(id, locked)`, `reorder_requested(id, to_index)` (replaces old `move_requested(id, delta)`).
- **`features/picker.gd` + `features/edit_tool.gd`**: lock is now enforced, not just stored — locked
  layers are skipped in `nearest_edge`/`topmost_face` and in `EditTool`'s box-select, the same way
  hidden layers already were. Vertices stay pickable regardless (shared/layer-agnostic), so a vertex
  on a locked shape can still move if another unlocked shape shares it — documented as a known
  shared-vertex-model limitation in both files' header comments.
- **`theme/theme_provider.gd`**: added `make_header(text)` (bright, 15px section title) and
  `make_divider()` (thin `HSeparator`), reused by all three right-dock panels.
- **`main/editor_shell.gd`**: `_on_layer_lock` (live tweak, no undo step, mirrors
  `_on_layer_visibility`) and `_on_layer_reorder` (replaces `_on_layer_move`) wired to the panel's new
  signals.
- Tests: new `tests/unit/layers_panel_test.gd` (refresh ordering, eye/lock/trash/name hit-rects,
  rename commit + Esc-cancel, drop→store-index math in both directions); extended `picker_test.gd`
  (locked layer's edge/face unpickable) and `edit_tool_test.gd` (box-select skips a locked layer).

---

## 2026-06-26 — Multi-shape Add tool

Add tool now drops 5 basic shapes (Square/Triangle/Diamond/Hexagon/Octagon), not just a square.
Switch shape by double-pressing `A` (cycles) or right-clicking the Add toolbar button (horizontal
picker panel). The Add button glyph morphs to the active shape; the choice persists via `Settings`.

- **`features/shape_types.gd`** (new, `ShapeTypes`): pure registry — `Type` enum, `ORDER` (cycle
  order), `unit_corners(t)` (float corners centered at origin, CW from top — shared by creation,
  canvas preview, and every glyph so they never drift), `grid_corners(t, canvas_cells, center, half)`
  (scales/rounds/translates, then clamps each corner independently to the canvas — same clamp math
  the square always used, verified identical via `test_grid_corners_square_matches_default_shape_corners`),
  `next(t)` (cycle helper).
- **`features/topology_ops.gd`**: added `add_polygon_shape(doc, corners, layer, fill, stroke, width)`
  — generic N-corner version of the old square-only inline build (vertices → edges around the loop →
  face). `add_default_shape` is now a thin wrapper over it + `default_shape_corners` (unchanged,
  kept for back-compat/existing tests).
- **`features/add_shape_tool.gd`**: gained `shape_type` (defaults to SQUARE), `set_shape_type(t)` /
  `cycle_shape_type()` (+ `shape_type_changed` signal); `on_pressed`/preview now go through
  `ShapeTypes.grid_corners` + `TopologyOps.add_polygon_shape`. Deliberately does **not** touch
  `Settings` itself (kept a pure tool, like `ColorPanel`) — the shell persists on `shape_type_changed`.
- **`ui/tool_button.gd`**: `_Glyph` gained `shape_type` (-1 = use the fixed `Glyph` icon); when set,
  draws the `ShapeTypes.unit_corners` outline instead — this is how the Add button morphs. Added a
  `secondary_pressed` signal via the `gui_input` signal (NOT an overridden `_gui_input` — Button's
  native `_gui_input` isn't `super`-callable from GDScript, so right-click detection has to live
  alongside the native click handling, not replace it).
- **`ui/toolbar.gd`**: `add_options_requested(global_rect)` re-emits the Add button's
  `secondary_pressed`; `set_add_shape_glyph(t)` forwards to the button.
- **`ui/shape_picker_popup.gd`** (new, `ShapePickerPopup`): `PopupPanel` + `HBoxContainer` of small
  shape-outline buttons (same `ShapeTypes.unit_corners` draw path), `open_near(rect)` clamped
  on-screen. Picking emits `shape_chosen(t)` and closes — no live-preview/commit state needed
  (unlike `ColorEditPopup`), a click is the whole interaction.
- **`editor_shell`**: `_add_key(allow_double)` mirrors `_paint_key`'s double-tap pattern (`_last_a_ms`)
  — double-press-A calls `cycle_shape_type()` instead of reopening Add. `_on_add_shape_type_changed`
  is the one place that calls `Settings.set_int(SECTION_EDITOR, EDITOR_ADD_SHAPE, t)` + updates the
  toolbar glyph; seeded at boot in `_setup_tools`.
- **`core/settings_keys.gd`**: added `EDITOR_ADD_SHAPE`.
- New `tests/unit/shape_types_test.gd`; extended `topology_ops_test.gd` (`add_polygon_shape` for
  triangle/hexagon) and `add_shape_tool_test.gd` (shape switching, cycling, preview refresh).

## 2026-06-26 — Custom app icon

Replaced the default Godot robot `icon.svg` with an on-theme design — dark rounded-square
background, a vertex/edge/face triangle motif (one vertex highlighted orange, echoing the
edit-tool selection color) — and built `icon.ico` for the Windows EXE.

- **`icon.svg`**: redrawn using `theme/theme_provider.gd`'s palette (`COLOR_CANVAS_BG`,
  `COLOR_EDGE`, `COLOR_ACCENT`, `COLOR_VERTEX`, `COLOR_VERTEX_SELECTED`) instead of arbitrary colors.
- **`icon.ico`** (new, committed binary): 6 sizes (16/32/48/64/128/256) rasterized from `icon.svg` via
  a throwaway headless-Godot script (`Image.load_svg_from_string` at each scale — no external SVG
  rasterizer needed) then packed with Pillow. Gotcha: Pillow's ICO writer skips any `sizes` entry
  larger than the base image you call `.save()` on — base must be the *largest* frame, with smaller
  ones passed via `append_images`, or it silently drops everything past the base's own size.
- **`export_presets.cfg`**: `application/icon` and `application/console_wrapper_icon` now point at
  `res://icon.ico` (previously empty, so the EXE got the generic Godot icon).

## 2026-06-26 — Settings panel

A modal `SettingsDialog` (gear button on the tool island, replacing its direct route to the
shortcuts editor) exposes: grid default cells, export px-per-cell, on-screen canvas zoom base,
export target dir (+ Browse), and the debug-log toggle. A "Keyboard shortcuts…" button inside it
opens the unchanged `ShortcutsDialog`.

- **`ui/settings_dialog.gd`** (new): same `PopupPanel` shape as `ShortcutsDialog` — runtime-built,
  pure view + typed-signal emitter (`grid_cells_changed`/`px_per_cell_changed`/`canvas_px_changed`/
  `target_dir_changed`/`debug_log_changed`/`shortcuts_requested`), no Settings/document access.
  `open(cells, px_per_cell, canvas_px, target_dir, log_on)` seeds controls via `set_value_no_signal`/
  `set_pressed_no_signal` (mirrors `ReferencePanel.set_state`) so seeding never re-emits.
- **`editor_shell`**: owns the dialog; handlers persist to `Settings` *and* apply the live
  side-effect — grid cells/px-per-cell write through to the **current** `_doc` (not just future new
  docs, per standing decision), canvas px calls `CanvasView.set_base_cell_px()`, debug toggle calls
  `DebugLog.set_enabled()`.
- **`CanvasView`**: `BASE_CELL_PX` const stays as the default; a new `_base_cell_px` var (settable via
  `set_base_cell_px()`) replaces every internal use, so the on-screen zoom base is Settings-driven
  without disturbing the export-time `px_per_cell` math (separate, unaffected).
- **Paint defaults now persist**: `ColorPanel.set_defaults(color, width)` seeds the swatch/width from
  `Settings` (`ui/paint_color` — key existed, was unused; new `ui/stroke_width`) without emitting;
  `editor_shell` saves on every `color_changed`/`width_changed`.
- **Deferred:** theme/palette customization (`ThemeProvider`'s 24+ hardcoded `COLOR_*` constants) — no
  Settings integration exists; left as a `TODO.md` candidate, large refactor.

## 2026-06-26 — Rebindable keyboard shortcuts

Every app keyboard shortcut (tools, file ops, undo/redo, mirror/tiling/reference/paste/delete/cancel/
nudge) is now user-rebindable, persisted, and editable in a modal dialog opened by a gear button on
the tool island. Replaces the two hardcoded `match` blocks that were in `editor_shell._unhandled_key_input`.

- **Approach:** a pure, data-driven `ShortcutMap` persisted via the existing `Settings` autoload —
  **not** Godot's native InputMap (matches the "pure logic, unit-testable" rule and the ConfigFile
  settings store). A *combo* is an `int`: a keycode OR'd with `KEY_MASK_*` bits — exactly what
  `InputEventKey.get_keycode_with_modifiers()` returns and `OS.get_keycode_string()` renders
  ("Ctrl+S"); `OS.find_keycode_from_string()` round-trips it for persistence.
- **`ShortcutActions`** (`features/shortcut_actions.gd`, new): pure registry — StringName action ids,
  `defaults()` (mirrors the old hardcoded bindings exactly), `order()`/`label()`/`category()` for the
  dialog. Single source of truth shared by the map, the shell dispatch, and the dialog.
- **`ShortcutMap`** (`features/shortcut_map.gd`, new): action id → list of combos + a cached reverse
  map for O(1) `resolve()`. `rebind`/`add_combo`/`remove_combo`/`reset`/`reset_all`, `conflict()`, and
  **override-only** persistence (`load`/`save`) — only actions differing from defaults are written to
  `Settings` `SECTION_INPUT` (key = action id, value = combo strings); a reset erases the override via
  new `Settings.erase_key()`.
- **`editor_shell`**: `_unhandled_key_input` now `resolve()`s the key to an action and dispatches via
  `_build_dispatch()` (id → Callable table; the dispatch-coverage test asserts it covers every id).
  Owns the `ShortcutMap` (loaded on boot) and the dialog; on a rebind it mutates → `save()` →
  `_toolbar.refresh_keycaps()` → `dialog.refresh()`.
- **`ShortcutsDialog`** (`ui/shortcuts_dialog.gd`, new): modal `PopupPanel` (ColorEditPopup pattern),
  rows grouped by category, combos as clickable chips (click = recapture, ✕ = remove [kept ≥1], + =
  add alias), per-row + global Reset. Capture listens via `window_input` for the next non-modifier
  key; **Esc cancels the capture** (consumed so it doesn't close the dialog); a combo already bound
  elsewhere is rejected with an inline warning (no silent steal). Emits intents; the shell mutates.
- **`ToolBar`/`ToolButton`**: a non-toggle **gear button** (new `SETTINGS` cog glyph) at the island
  bottom emits `settings_requested`; `ToolButton.set_keys()` + `ToolBar.refresh_keycaps()` repaint the
  per-button keycaps live from the bindings (via a `Btn → action id` map).
- **Paint/GG:** unified under one `TOOL_PAINT` action (defaults `G`, `B`); the double-tap-opens-picker
  logic stays in `_paint_key`, so doubling *any* paint binding now opens the picker (was G-only).
- Tests: `tests/unit/shortcut_map_test.gd` — resolve, conflict, rebind/add/remove/reset, override-only
  round-trip, and the shell dispatch-coverage guard.

---

## 2026-06-26 — Reference-image tracing (Ctrl+V, R)

**Ctrl+V** pastes a clipboard image as a tracing aid behind the grid; the **Reference tool (R)**
repositions/rescales it; a panel toggles visibility and opacity. The image is a guide only — never
exported, never snapped to the integer grid.

- **`ReferenceImage`** (`documents/reference_image.gd`, new): holds the bitmap + placement. Persisted
  as an **embedded base64 PNG** in `.svgart` (`png_b64` is the source of truth — works for a
  clipboard-pasted image with no source path), so it survives reopen. Placement (`rect`) is a
  **fractional** `Rect2` in grid cells (unlike art geometry, which stays integer-snapped — this is a
  guide, not exported topology). `set_from_image()` aspect-fits the bitmap centered in the canvas.
  `AssetDocument.reference` is serialized alongside the four stores; `FORMAT_VERSION` bumped 1→2,
  but `from_json` tolerates a missing `reference` key (old files load with an empty one).
- **`ReferenceTool`** (`features/reference_tool.gd`, new): press-drag the body to move, a corner to
  rescale from the opposite corner — all in fractional cell space via `CanvasView.cursor_world()` /
  new `world_pick_tol()`. Mirrors `EditTool`'s drag lifecycle: the undo snapshot is taken lazily on
  the first actual movement (a click that doesn't drag costs no undo step), and Esc ends the gesture
  in place rather than rolling it back. Wired into `ToolController` as `Id.REFERENCE`.
- **`CanvasView`**: `_draw_reference_image()` (grid → reference → tiling-ghosts → faces/edges/
  vertices) and `_draw_reference_handles()` (outline + 4 corner squares, shown only while the
  Reference tool is active via `set_reference_edit()`).
- **`ToolBar`/`ToolButton`**: new `Ref` button (glyph = framed mountain), shortcut `R`.
- **`ReferencePanel`** (`ui/reference_panel.gd`, new): show/hide checkbox + opacity slider + Clear
  button, docked under `ColorPanel`. Visibility/opacity are live view tweaks (no undo step), matching
  `_on_layer_visibility`'s convention.
- **`SvgExporter`** untouched — it only walks faces/edges, so the reference is excluded by
  construction (covered by a regression test, not just by omission).

**Tests**: `reference_image_test` (new, 5), `reference_tool_test` (new, 5), `asset_document_test`
(+2: round-trip, v1 back-compat), `svg_exporter_test` (+1: never exported), `toolbar_test` (button
count 6→7).

---

## 2026-06-26 — Live Mirror mode (M)

**M** toggles live symmetry: a vertical axis through the canvas center where the **right half is
continuously rebuilt as a mirror of the left** after every edit. You author the left; the right
follows. The mirrored half is real, exportable, undoable geometry — not just a render ghost.

- **`TopologyOps.mirror_across_axis(doc, axis_vertical, axis)`** (pure, idempotent): wipes everything
  touching a strictly-slave vertex (x > axis), maps each surviving master vertex to its reflection via
  `vertex_at_or_create` (on-axis vertices map to themselves → **shared**), then mirrors authored edges
  (`connect_vertices`, dedup; edges entirely on the axis skipped) and faces (loop reversed so winding
  flips). Horizontal axis supported too. **No persistent vertex-pair map** — treating one side as the
  master and regenerating the slave is simpler than threading pairing through every op, and the
  idempotence makes it safe to re-run on every change. (Explicit pairing/locking stays a separate TODO.)
- **`editor_shell`**: `KEY_M` → `_toggle_mirror()` flips the flag, shows the axis + status hint, and
  (when enabling) symmetrizes the current art as one undo step. `_apply_mirror_if_on()` runs from
  `_after_model_change` (the single chokepoint hit by tool `end_change` and undo/redo), so the slave is
  rebuilt after each completed action; idempotence keeps undo/redo correct. Axis = `canvas_cells / 2`.
  New/Open reset the mode off (`_set_mirror_off`). Known quirk: while the mode is enforcing symmetry,
  the *initial* symmetrize can't be undone via Ctrl+Z (toggle M off instead) — every other edit undoes
  fine because the prior state was already symmetric.
- **`CanvasView`**: `set_mirror_axis(on, vertical, cell)` / `is_mirror_axis()` draw a magenta
  (`ThemeProvider.COLOR_MIRROR_AXIS`) guide line across the canvas. **`StatusBar.set_mirror`** shows a
  "mirror ⇋" hint.

**Note on timing**: the slave updates on each completed action (e.g. on drag *release*), not every
intermediate frame of a drag — fine for a grid editor; the master shows the in-progress edit live.

**Tests**: `topology_ops_test` (+4: master→slave duplication; on-axis sharing; idempotence; authored
slave geometry replaced) + `canvas_view_test.test_mirror_axis_visibility_toggles`. 103 pass.

---

## 2026-06-26 — Seamless-tiling preview (T)

For a tile-based game, you need to see how an asset's edges wrap. **T** toggles a preview that draws
**8 faint copies** of the art around the central tile, offset by ±`canvas_cells` in each direction —
so seams across the tile boundary are visible at a glance.

- **`CanvasView`**: `set_tiling_preview` / `toggle_tiling_preview` / `is_tiling_preview` (view-only
  state, persists across documents). `_draw_tiling_ghosts` iterates the 8 neighbor offsets and draws
  each layer's faces + edges at `pos + offset` with the fill/stroke alpha scaled by `TILING_GHOST_ALPHA`
  (0.28). Drawn right after the grid, behind the real art, so the central tile stays primary.
- **`editor_shell`**: `KEY_T` → `_toggle_tiling()` (mirrors the toolbar shortcuts); pushes the state to
  the status bar.
- **`StatusBar`**: `set_tiling(on)` shows a "tiling ⊞" hint when on, blank when off.

**Tests**: `canvas_view_test.test_tiling_preview_toggles` (state round-trips; toggle returns the new
state). Pixel output is verified in the EXE, as with the other rendering. 98 pass.

---

## 2026-06-26 — Face-mode bucket-fill + mode-aware box-select + edge-mode insert

Two polygon_2d_plus deferred features (the easy/core, fully-testable pair).

**Fill an enclosed edge-loop (Face mode).** You can now have loose edges that bound a region with no
fill, and fill them by clicking inside:
- **`TopologyOps.enclosing_loop(doc, p)`** — pure planar face-finding over the shared-vertex graph.
  Builds directed half-edges (darts; reverse of `d` is `d ^ 1`), orders each vertex's outgoing darts
  by direction angle, then walks every face orbit via `next_around[reverse(d)]` (sharpest turn at each
  corner). Returns the **smallest-area** simple loop whose polygon contains `p` (so the minimal
  enclosing cycle wins over the outer boundary), or empty if `p` isn't enclosed. `fill_enclosed_loop`
  wraps it with a dedup (`face_exists_for_loop`, compares loops as vertex sets) + `close_face`.
- **`EditTool` Face mode**: a plain click (press+release, no drag) on empty enclosed space fills the
  loop on the active layer with the current color (one undo) and selects the new face; a *drag* still
  box-selects. Hovering empty enclosed space shows a **ghost fill preview** of the loop (reuses the
  shape-preview colors) via `CanvasView.set_fill_preview`. New `CanvasView.cursor_world()` gives the
  fill the real (fractional) click point, not the snapped cell (which can land on an edge/corner).

**Mode-aware box-select (multi-edge).** `EditTool._apply_box` was mode-agnostic (always added
vertices + edges + faces). Now each mode boxes only its own kind — Vertex→vertices, Edge→**edges**,
Face→faces, Shape→whole connected components (`connected_component` per boxed vertex) — mirroring
click-select. An Edge-mode drag now yields a clean multi-edge selection.

**Edge-mode insert.** Right-click in Edge mode inserts a vertex on the edge under the cursor
(`insert_vertex_on_edge`), splitting it and selecting the two halves — the Edge-mode counterpart to
Vertex-mode right-click=dissolve (pressing an edge in Edge mode selects/moves it, so insert needed its
own gesture).

**Tests**: `topology_ops_test` (+5: enclosing_loop finds a square / empty when outside / picks the
minimal of two adjacent faces; fill creates + dedups; rejects an open region) and `edit_tool_test`
(+5: Face-mode click fills + hover previews; Edge/Vertex box-select are kind-filtered; Edge-mode
right-click inserts). 97 pass.

---

## 2026-06-26 — Live recolor of the selection (GG) with preview + commit/cancel

GG now does more than open a picker: with a **face/edge selected**, it live-recolors the selection as
you drag the picker, committing on Enter/click-outside and rolling back on Esc.

- **`RecolorSession`** (`features/`, pure logic over the document + `ToolContext`): `begin(faces,
  edges)` snapshots the selected faces' fills + edges' strokes; `preview(c)` live-applies the color
  with **no history** (dragging the picker doesn't spam undo, just redraws); `commit(c)` rewinds to
  the originals then re-applies once inside `begin_change/end_change` so the whole drag collapses into
  **one undo step** (and is skipped entirely if nothing changed); `cancel()` restores the originals.
- **`ColorEditPopup`** (`ui/`, a `PopupPanel` + `ColorPicker`): emits `color_previewed` while dragging,
  and resolves each session to exactly one outcome — Esc → `edit_cancelled`, Enter → `color_committed`,
  clicking outside → `color_committed` (a plain hide defaults to commit). Per the ColorPicker gotcha:
  `wrap_controls=false`, picker in a `ScrollContainer`, popup size clamped to the screen.
- **`editor_shell`** wires the two: `_open_color_picker` starts a `RecolorSession` when faces/edges are
  selected (seeded with the selected face's fill) and opens the popup; otherwise it falls back to the
  swatch picker (edit the current paint color). Faces recolor their fill, edges their stroke — so it
  works whether you selected a face (Face mode) or a whole shape (Shape mode).

**Tests**: `recolor_session_test` (preview = no history; commit = one undo reverting to original;
cancel/unchanged = no history; edge strokes) + `color_edit_popup_test` (Esc/Enter/click-outside
resolution + preview relay). 87 pass.

---

## 2026-06-26 — GG opens the color picker + visible shortcut keycaps on tool buttons

- **`GG` (double-tap G)** opens the paint color picker. `G` still activates the Paint tool; a second
  G within `DOUBLE_PRESS_MS` (350ms) pops `ColorPanel.open_picker()` (the swatch's built-in
  `ColorPickerButton` popup, centered). `editor_shell._paint_key` does the timing; `B` stays a plain
  Paint alias (no double-tap).
- **Shortcut keycaps on the tool buttons**: each `ToolButton` now draws a small badge (top-right) with
  its key, so shortcuts are visible without hovering for the tooltip — Add `A`, Vertex `1`, Edge `2`,
  Face `3`, Shape `S`, Paint `G` **and** `GG`. `setup` now takes a `keys: PackedStringArray` + an
  explicit tooltip; the Paint tooltip reads "Paint (G) · color picker (GG)". New `COLOR_KEYCAP_*`.

**Tests**: `color_panel_test` (open_picker shows the popup), updated `toolbar_test` (Paint tooltip
advertises GG). 76 pass.

---

## 2026-06-26 — Add-square placement preview + bolder face hover-to-select

Two more previews, both following the live cursor (continuous hover from the proximity fix).

- **Add-tool ghost square**: while the Add tool is active, a faint-filled, accent-outlined ghost of
  the default square (with corner dots echoing the vertex handles to come) tracks the cursor, so you
  see exactly where/what a click will drop before committing. Driven by `AddShapeTool` (`activate`
  previews at the current cursor; `on_hover` follows it; `deactivate` clears it — including the
  hand-off to Vertex mode after placement). The square geometry is computed once by a new pure
  `TopologyOps.default_shape_corners` (shared by `add_default_shape` and the preview), so the ghost
  always matches the real placement, including canvas-edge clamping. `CanvasView.set_shape_preview`
  draws it.
- **Face hover-to-select**: recolored the face hover to the same **vivid cyan** as the edge hover
  (`COLOR_FACE_HOVER` / `_OUTLINE`) and thickened the hover outline (2 → 3px), so hovering a face to
  select it reads as a clear, consistent "this one" cue (selection keeps its orange outline).

**Tests**: new `add_shape_tool_test` (hover/activate show the preview, deactivate clears it, press
adds the square + emits `shape_added`) and a `topology_ops_test` for `default_shape_corners`
(centered, canvas-edge clamped, and matching what `add_default_shape` builds). 75 pass.

---

## 2026-06-26 — Fix: proximity hover missed edges within the current cell

**Bug**: hovering near an edge sometimes triggered no highlight even with the cursor right on it.
Root cause — hover/pick was driven by `CanvasView.cursor_moved`, which only fires when the snapped
**grid cell** changes, but `Picker.nearest_edge` tests the exact pixel cursor against a 9px tolerance
(finer than a 24px cell). Moving *within* one cell from far-from-edge to on-the-edge never re-ran the
pick, so the highlight never appeared.

**Fix**: added a dedicated `CanvasView.pointer_hovered(cell)` signal emitted on **every** (non-pan,
non-drag) motion; `ToolController` routes it to the active tool's `on_hover` instead of `cursor_moved`.
`cursor_moved` stays cell-granular for the status bar (no spam). Now proximity hover re-picks
continuously and tracks sub-cell movement. Regression test in `canvas_view_test` (two motions in the
same cell → two `pointer_hovered`, one `cursor_moved`).

---

## 2026-06-26 — Hover polish + number/G mode shortcuts

Small interaction-polish pass on the canvas + tool shortcuts. **UI-only** — no model/IO/topology
touched.

- **Removed the always-on cursor circle.** `CanvasView._draw_cursor()` drew a ring at the snapped
  grid cell on *every* frame, which read as a permanent marker over the grid. Dropped the call and
  the function; the hover highlights below are the only cursor feedback now.
- **Stronger hover highlights** (all three edit modes), via new `ThemeProvider` colors:
  - *Vertex*: a soft translucent halo (`COLOR_VERTEX_HOVER_GLOW`) + a brighter/thicker ring + the
    dot enlarged by 1px while hovered (was just a thin 1.5px ring).
  - *Edge*: a **bold recolor + thicken** (user's pick over glow/animated options) — a hovered edge
    (when not selected) switches to vivid cyan `COLOR_EDGE_HOVER` (`33e1ff`) and jumps to
    `HOVER_EDGE_WIDTH` (6px), markedly thicker than normal strokes (2px) or the orange selection
    (3px). Maximum contrast, no animation; selection keeps its own treatment.
  - *Face*: brighter fill overlay (`COLOR_FACE_HOVER` alpha 0.20 → 0.28) **plus** a bright hover
    outline (`COLOR_FACE_HOVER_OUTLINE`) so a hovered face reads even over a busy fill.
- **Insert-point preview** (Vertex mode hovering an edge): a hollow ghost handle with a "+" is drawn
  at the exact cell a press would drop the new vertex (`insert_vertex_on_edge` uses the snapped
  cursor cell). `EditTool.on_hover` feeds the cell to `CanvasView.set_insert_preview`; it clears when
  the hover leaves the edge, on press (the gesture commits it), and on mode/tool change. Edge mode
  shows no ghost — a press there selects the whole edge, not an insertion.
- **Mode shortcuts**: `1`/`2`/`3` now select Vertex/Edge/Face and `G` selects Paint (the old
  `V`/`E`/`F`/`B` still work as aliases). The tool-island tooltips now advertise the new primary
  keys (`Vertex (1)` … `Paint (G)`).

**Verified**: 70 unit tests pass (`toolbar_test` asserts the advertised shortcut hints; `edit_tool_test`
covers the insert-point preview appearing in Vertex mode, clearing off-edge and on press, and absent in
Edge mode); parse clean; EXE rebuilt (~100 MB). Hover/cursor visuals are draw-only — confirmed in the EXE.

---

## 2026-06-26 — Floating left tool island (UI refinement from `polygon_2d_plus`)

Replaced the flat horizontal tool strip with the addon's **floating left island** look, refined for a
standalone app. **UI-only change** — `ToolBar`'s public contract (`action_selected`, `set_active`,
`enum Btn`) is unchanged, so all `editor_shell` wiring stayed put.

- **`ToolBar`** is now a `VBoxContainer` of tall toggle buttons inside a rounded, shadowed dark
  `PanelContainer`, floated over the **top-left of the canvas** (anchors 0; sized to content + pinned
  at a 12px margin, deferred — mirrors the addon's island sizing). Groups: Add · Vertex/Edge/Face/
  Shape · Paint.
- **`ToolButton`** (new `class_name`, `ui/tool_button.gd`): a `Button` (toggle, `FOCUS_NONE`) with a
  mouse-ignoring child `Control` that `_draw()`s a **custom vector glyph** (square / dot / line /
  triangle / hexagon / paint-bar) over the name — colored `COLOR_TEXT_BRIGHT` when active. The addon
  pulls `EditorIcons`; we can't (not an editor plugin), so we draw glyphs from the `ThemeProvider`
  palette.
- **`ThemeProvider`**: added `make_floating_panel_style()` (island bg/border/shadow/radius) +
  `make_tool_active_style()` (accent-tinted pressed) + `COLOR_TEXT_BRIGHT`, keeping styling central.
- **`editor_shell._build_ui`**: the canvas now fills a `canvas_host` Control with the island floated
  over it (canvas uses `_gui_input`, so the overlay captures clicks only over its own rect; pan/zoom
  work elsewhere). Right Layers/Color panel stays docked.

**Verified**: 67 unit tests pass (incl. new `toolbar_test`: one button per action, exactly-one-active,
press emits `action_selected`); parse clean; a windowed screenshot confirms the rounded island over
the canvas with the six glyph+label buttons and Vertex accent-highlighted; EXE builds.

---

## 2026-06-25 — Editing overhaul: Polygon2D-style modes (replaces click-to-place tools)

The phase-1 click-to-place pen/face/select tools felt clunky. Reworked editing to feel like Godot's
Polygon2D node, modeled on the `polygon_2d_plus` addon's vertex/edge/face/shape modes (we borrowed
the interaction, not its triangulation). **Interaction-only change** — the 4-store model,
persistence, and SVG export were kept.

- **New `topology_ops`** (pure, tested): `add_default_shape` (square = 4 verts + 4 boundary edges +
  1 face), `insert_vertex_on_edge` (split edge + insert into adjacent face loops — the headline op),
  `dissolve_vertex` (merge 2 incident edges + shrink loops, else cascade), `connected_component`
  (BFS for Shape mode). Edges and face loops are kept in sync.
- **`EditTool`** (one tool, modes Vertex/Edge/Face/Shape) + **`AddShapeTool`** (drop default square →
  auto-switch to Vertex) + kept **`PaintTool`**; routed by a rewritten `ToolController`. Removed
  `pen_tool` / `face_tool` / `select_tool` (and their suites). Grab-on-press; drag deforms;
  box-select on empty; **Vertex mode: press an edge → insert + drag a vertex (one undo); right-click
  → dissolve**. Shift = cardinal/45° lock; arrow keys nudge; Esc cancels.
- **`Picker.pick_for_mode`** (mode-aware hit-testing) + **`CanvasView`** hover state & highlights
  (vertex halo / thick hovered edge / face overlay), a `secondary_pressed` (right-click) signal, and
  vertex-handle hiding in Face mode. Toolbar: Add · Vertex · Edge · Face · Shape · Paint (A/V/E/F/S/B).
- Decisions (from the user): **create = drop a default square then deform** (no pen); **closed
  filled shapes only** (no open polylines). A "shape" = face + boundary edges (fill + stroke).

**Verified**: 64 unit tests pass (incl. insert/dissolve/component + EditTool press/drag/dissolve);
parse clean; a scripted screenshot deformed a square into a house/pentagon via insert-on-edge;
full-shell smoke clean; EXE builds.

---

## 2026-06-25 — Phase 1 editor complete (domain → tools → file IO)

Built the full phase-1 editor on top of the bootstrap, in committed stages (each parse → tests
→ build green):

- **Domain core** (`documents/`, `features/`): shared-vertex graph — `VertexStore`, `EdgeStore`,
  `FaceStore`, `LayerStore` (+ `EdgeData`/`FaceData`/`LayerData`), coordinated by `AssetDocument`
  (metadata + a single JSON form reused for file IO *and* undo snapshots). `GridSnapper` (pure
  screen↔cell), `TopologyOps` (vertex reuse, edge dedup, close-face, vertex move, delete-cascade,
  layer delete), `SelectionModel` (multi-kind), `History` (snapshot undo/redo).
- **Persistence**: `DocumentIO` (`.svgart` JSON save/open), `SvgExporter` (pure model → SVG:
  per-visible-layer `<g>`, faces `<polygon>`, edges `<line>`, cells scaled to integer px),
  `SvgWriter` (writes SVG to disk, creates dirs).
- **UI** (`ui/`, `theme/`): `ThemeProvider` (dark), `CanvasView` (renders grid/faces/edges/
  vertices, pan/zoom-to-cursor, routes input as grid-cell signals, pen-preview + select-box
  overlays, screen-space `Picker` hit-testing), `ToolBar`, `LayersPanel`, `ColorPanel`,
  `StatusBar`.
- **Tools** (`features/`): `ToolContext` + base `Tool` + `ToolController`; `PenTool` (continuous
  edges / outline close), `FaceTool` (filled polygon), `SelectTool` (click/shift-multi/box-select
  + drag-move, edges/faces follow), `PaintTool` (recolor fill/stroke).
- **Shell** (`main/editor_shell.gd`): file bar (New/Open/Save/Save As/Export) + dialogs, tool +
  panel wiring, keyboard (V/P/F/B tools, Ctrl+Z/Y undo/redo, Ctrl+N/O/S/Shift+S, Ctrl+E export,
  Delete, Esc-cancel), and session restore (reopen last `.svgart` on launch).

**Integration**: SVG exports default into `stronghold/assets/…` (configurable). A test loads an
exported SVG via Godot's own SVG engine (`Image.load_svg_from_string`) — the importer's path — so
assets are guaranteed to import into the game.

**Decisions made along the way** (now in `CLAUDE.md`): pen = outline edges (no auto-fill),
face = fill only (no edges); one undo snapshot per pen/face stroke; export only *visible* layers
(WYSIWYG); editor UI built procedurally in `editor_shell` (panels are SRP classes, convertible to
scenes later) rather than one large hand-authored `.tscn`.

**Verified**: 61 unit tests pass; parse clean; windowed render of a filled square + outline +
vertices confirmed; full-app screenshot confirms layout; EXE builds (~100 MB).

---

## 2026-06-25 — Project bootstrap (phase 1, step 1)

Created the `svg-editor` project skeleton, mirroring the IDE (`godot-ide`) architecture and
AI-driven workflow, to draw vector SVG game assets for *stronghold*.

**What was set up**
- **Build/test infra** (copied/adapted from the IDE): `build_exe.ps1` (headless export →
  `build/svg-editor.exe`, single EXE, PCK embedded, via the reliable `Start-Process` pattern);
  `export_presets.cfg` ("Windows" preset, `embed_pck=true`, product "SVG Editor", excludes
  `tests/*`, `*.md`, `_editor_debug.log`; no custom icon yet — `.ico` is a later nicety);
  `tests/run_tests.ps1` + the in-repo runner (`tests/framework/*`, `tests/test_main.tscn`) +
  `tests/unit/smoke_test.gd`.
- **Core infra**: `core/settings.gd` (`Settings` autoload, ConfigFile + typed getters/setters,
  incl. `get_color/set_color`) registered in `project.godot`; `core/settings_keys.gd`
  (`SettingsKeys` — sections editor/ui/grid/export/debug + project defaults incl.
  `DEFAULT_TARGET_DIR = stronghold/assets`); `core/debug_log.gd` (`DebugLog` — flat, immediately
  flushed `[area] message` log at `svg-editor/_editor_debug.log`).
- **Shell placeholder**: `main/editor_shell.tscn` + `editor_shell.gd` (enables `DebugLog` from
  settings; placeholder label). Set as `run/main_scene`; window 1600×900; GL Compatibility kept.
- **Docs**: this `DEVLOG.md`, `CLAUDE.md` (rules + architecture + standing decisions), `TODO.md`.
- `.gitignore` extended for `build/` and `_editor_debug.log`. `.claude/settings.local.json` perms.

**Standing decisions recorded** (see `CLAUDE.md`): shared-vertex topological model; `.svgart`
project file is source of truth + `.svg` export; integer grid / straight lines only (no curves);
vector-fill paint (no raster); export into stronghold assets; in-repo test runner.

**Gate**: parse check clean · `tests\run_tests.ps1` green (smoke) · first `build_exe.ps1` produces
`build/svg-editor.exe`.
