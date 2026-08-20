# Vertex/edge color paint (mesh-vertex-color style)

Per-vertex explicit color overrides that auto-interpolate across a face's own corners, like
standard 3D mesh vertex-color painting. See CLAUDE.md's Domain model / architecture map for a
one-line pointer here, and DEVLOG.md 2026-08-19 for the build entry.

## Why this exists / non-breaking guarantee

Requested to evaluate whether reintroducing per-vertex/per-edge color is safe and cheap for the
atlas export + Godot runtime shader. It is, because the bake pipeline already generalized an
extension point for exactly this shape of addition (see "Why it rides existing rails" below).

**The core guarantee**: a face renders/bakes exactly as it did before this feature unless at least
one of its own loop vertices has an explicit painted color. There is no new `FaceData.PaintKind`
enum value and no per-face mode toggle to migrate — `VertexStore` gained a sparse, empty-by-default
color map (`documents/vertex_store.gd`'s `_color: Dictionary[int, Color]`), so every pre-existing
`.svgart`/`.svgartdb` file has zero entries in it and renders/exports byte-identical.

This reverses one specific line from the project's original tool-design rationale (CLAUDE.md's
Domain model): *"Modeled on polygon_2d_plus addon's modes — borrow interaction, not its
triangulation/per-vertex-color."* That carve-out predates this feature; noted here rather than
silently contradicted.

## Data model

`documents/vertex_store.gd`: `set_color(id, c)` / `get_color(id) -> Color` / `has_color(id) ->
bool` / `clear_color(id)`, mirroring the existing `_pos` API shape. JSON round-trips via an
optional `"colors"` key (hex-string values, same idiom `FaceData.to_json` uses) — omitted entirely
when nothing's painted, so an old file's JSON is untouched. `AssetDocument.FORMAT_VERSION` 42 → 43.

Edges carry no color field of their own — "paint an edge" is a UI convenience (see below) that
expands to its two endpoint vertex ids, not a new persisted concept. This matches the project's
existing "an edge has no visual of its own" stance from the Lines/Outlines removal — a "colored
edge" here is really just its two vertices, same as a face's boundary is really just its loop.

## Interpolation algorithm

`features/vertex_color_field.gd` (`VertexColorField`, pure `RefCounted`):
`build_sampler(corners: PackedVector2Array, colors: PackedColorArray) -> Callable(Vector2) ->
Color`.

**Mean value coordinates** (Hormann & Floater) — for a query point `p`, each corner's weight comes
from the tangent-half-angles `p` sees it under (`tan(θ/2)` terms from consecutive corner
directions), normalized to sum to 1. No triangulation of any kind is involved. Two properties hold
exactly (provable for mean value coordinates on any simple polygon): a query exactly at a corner
returns that corner's own color, and a query on a straight boundary edge is the exact 2-point
linear blend of that edge's two endpoint colors — the second one is what gives "auto-gradient
between connected vertices" along a face's own boundary.

Accepted limitation: weights can go slightly negative near a reflex (concave) corner — a known,
harmless property of mean value coordinates (the field stays continuous and well-defined, just not
a strict 0..1 blend right at a sharp concave point).

### `build_boundary_sampler` — the real entry point, not `build_sampler` directly

`build_sampler` above takes colors known only at a fixed, caller-supplied set of points — feed it
just the face's raw loop corners (as v1 through v3 all did) and colors are only ever known at those
few straight-line corner positions, never along a bowed boundary edge's own curve between them.
That undersells the feature on exactly the shapes it's meant for: painting both endpoints of one
curved edge the same color made only those 2 points red, with the whole bowed curve between them
left to whatever the *interior* MVC blend happened to produce from every OTHER corner too — not
"this edge is red," which is what a user painting an edge red actually expects (reported after fix
(3) below: a crescent's whole inner curve should read as a red rim, not just its handful of
vertices).

Fixed (2026-08-19 (4)) by `build_boundary_sampler(doc, f)` / `boundary_corners_and_colors(doc, f)`:
walks the face's loop same as `FaceBoundarySampler.face_polygon` does for rendering, but instead of
just the corner positions, samples each edge densely via `EdgeData.sample()` (`BOUNDARY_STEPS`
segments — same density `FaceBoundarySampler.CURVE_STEPS` renders the boundary itself at) and gives
each sample point a color LINEARLY interpolated along that edge's own curve parameter, from its
loop-walk start vertex's color to its end vertex's (painted, else `f.fill` fallback). Two same-
colored adjacent vertices now produce a long, dense run of that one color along their whole shared
curve — which then dominates the MVC blend for any nearby interior point (many nearby same-colored
boundary samples outweigh a few far ones) — giving the actual expected "whole inner curve glows
red, fading toward the outer curve" result. A straight-edged shape is unaffected either way: a
straight edge's own `sample()` call degrades to exactly its 2 endpoints, the same input
`build_sampler` would've gotten directly, so nothing changes for a shape with no curves.
`build_sampler` itself is unchanged and still used directly by tests as the pure primitive.

### v1 used triangulation instead — and it was wrong, not just a cheaper approximation

The first implementation (2026-08-19) triangulated the corner polygon once via
`Geometry2D.triangulate_polygon` (the same call `ui/canvas_view.gd`'s own linear-gradient
rendering uses for its clipped "band" region), then found which triangle contained a point and
blended that triangle's 3 corners via plain barycentric weights. The reasoning at the time: cheaper
(no per-pixel trig), reuses a technique already proven in this codebase, and is continuous across
any two triangles sharing an edge (so still gives the boundary-edge-exact property above).

That reasoning missed the actual failure mode: **ear-clipping a concave polygon necessarily invents
internal diagonals that bridge across the shape** (there's no way to triangulate a non-convex
polygon using only edges between geometrically-adjacent points — some diagonal has to cut across).
Linearly blending two very different corner colors along one of those diagonals is mathematically
"continuous" (both triangles sharing it agree exactly at the diagonal) but reads as a hard, visible
color *seam*, because the interpolation's gradient *direction* kinks there. Reported on a
crescent-moon test shape (`human_s/test/Shape 2`, painted red on its inner curve fading to pink
outward) as triangular wedge artifacts fanning across the fill — not subtle, and it affected BOTH
the editor preview and the exported atlas equally, since both call the exact same sampler (see
"Bake path" below). The "cheaper, no per-pixel trig" tradeoff wasn't worth it: every consumer only
ever evaluates this sampler while baking a small offline `Image` (never per live frame — see
"Editor canvas preview" below), so the per-pixel cost of mean value coordinates is irrelevant.
Switched outright 2026-08-19 (3), no partial/hybrid kept.

## Bake path (atlas export)

`features/stroke_boundary_sampler.gd`'s `_append_face`: checked *after* the existing gradient
check (gradient still wins outright if a face somehow has both — same "wins outright" precedent
gradient already has over pattern). If any of `f.loop`'s vertices has `doc.vertices.has_color`,
calls `VertexColorField.boundary_corners_and_colors(doc, f)` for the dense boundary points/colors,
translates the points by `offset` (same as the polygon build), and appends
`VertexColorField.build_sampler(corners, colors)` as that face's `paint[i]` entry. A face with no
painted corner falls through to the pre-existing `paint.append(Callable())`, unchanged.

### Why it rides existing rails, unmodified

`PolygonSdf.bake_color` (`features/polygon_sdf.gd`) already took a `paint: Array[Callable]` param
specifically so "a face gradient and a stroke gradient are genuinely different formulas" could each
close over their own math "entirely out of this file" (its own doc comment). A vertex-color face's
sampler is just a third kind of Callable slotted into that same array — **zero changes** to
`bake_color` itself.

Two downstream consumers in `main/atlas_export_coordinator.gd` already generalize off "is
`paint[i]` valid," not "is this specifically a gradient":
- `_build_pattern_arrays` treats any valid `paint[i]` as "bake the linked texture NEUTRAL/white so
  `bake_color`'s own multiply-composite branch applies the tint" — a vertex-color-tinted, texture-
  linked face composites correctly with no new code.
- The `needs_hi_res_color` scan (any valid `paint[i]` → supersampled color bake) picks up a
  vertex-color face automatically too.

The runtime shader (`features/game_preview_renderer.gd`'s `CRISP_EDGE_ATLAS_SHADER_SRC`) needed
**zero changes** — it only ever samples a flat pre-baked `color_atlas` texture; every bit of the
new color math happens offline at bake time, same as gradients and patterns already did.

`documents/svg_writer.gd`/`SvgExporter` (the flat `.svg` writer) is legacy/retired — not part of
the live game asset pipeline (see `main/atlas_export_coordinator.gd`'s own header comment: "baked
CanvasBaker/per-canvas SvgExporter export was retired in favor of this"). Out of scope, untouched.

## Editor canvas preview

`ui/canvas_view.gd`: `_face_vertex_colors(f) -> PackedColorArray` (empty = inactive) mirrors the
bake-side "any painted corner, `f.fill` fallback for the rest" logic. `_draw_vertex_color_fill`
draws the face's bbox-rasterized `VertexColorBaker` output via `draw_colored_polygon` +
`_bbox_uvs`, same call shape RADIAL gradient and the linked-texture-composite branch already use.

**This wasn't the first implementation, and it took two fixes to get right.** v1 (2026-08-19)
triangulated the already-boundary-sampled `pts` (screen space — same points a curved face's bowed
boundary already produced) directly and submitted one `canvas_item_add_triangle_array` call, each
point's color evaluated from the shared `VertexColorField` sampler — the same GPU-per-vertex-color
technique `_append_gradient_triangles` uses for LINEAR gradient. That technique only produces
correct results when the color function is affine/linear across the whole fill region, so *any*
triangulation of it samples correctly regardless of which diagonals get picked.

Fix (2), same day: switched to `features/vertex_color_baker.gd` (`VertexColorBaker`), a small
offline raster bake cached by content hash (mirrors `GradientBaker`/`TexturedGradientBaker`'s own
cache-by-hash idiom) — same fix RADIAL gradient and `TexturedGradientBaker` already needed, since
their own color functions aren't affine/linear either. This removed the *zoom-dependent*
instability (boundary sampling density, and hence which triangulation diagonals got picked, isn't
stable across zoom levels) — but the underlying `VertexColorField` sampler being evaluated was
`Geometry2D.triangulate_polygon(corners)` + barycentric internally, which is *itself* wrong on a
concave polygon (see "v1 used triangulation instead" above) — so the bake was now stable/
zoom-independent, but still baked a genuinely wrong, seamed field. **This part of the bug affected
the exported atlas too**, not just the editor — `PolygonSdf.bake_color` evaluates that exact same
sampler once per output pixel (see "Bake path" above), so the seams were baked into shipped assets
as well, not just the live canvas.

Fix (3): switched `VertexColorField`'s own algorithm to mean value coordinates (see "Interpolation
algorithm" above) — no triangulation, no diagonals, so nothing left to be wrong on a concave shape.
Both `VertexColorBaker`'s editor-preview raster and `PolygonSdf.bake_color`'s per-pixel export bake
call the exact same corrected sampler, so this one fix covers both consumers.

Fix (4), follow-up: (3) fixed the seams but colors were still only known at the face's few raw loop
corners, so a whole painted curved edge didn't read as a colored rim, only its 2 endpoints did (see
"`build_boundary_sampler` — the real entry point" above). Fed `VertexColorBaker` the dense boundary
data the export path now uses too.

Fix (5), follow-up: (4) made a real, separate problem worse rather than causing it — a genuine
perf regression ("the app got absurdly heavy and slow" once a document had vertex-color faces).
`_draw_vertex_color_fill` runs on *every canvas redraw* (any hover, pan, or unrelated edit repaints
the whole canvas, not just what changed), and (4) had it call
`VertexColorField.boundary_corners_and_colors(_doc, f)` — the expensive dense curve-sampling walk —
*unconditionally*, every single time, purely to hand `VertexColorBaker.get_texture` a `(corners,
colors)` pair it would then usually throw away on a cache hit (having also just stringified those
same dense arrays to build the cache-comparison key, itself not cheap at ~150+ points). So every
vertex-color face was paying full boundary-resampling cost on every idle redraw, whether or not it
had actually changed — not a bake-frequency problem, a "doing the expensive prep work before even
checking the cache" problem.

Fixed by moving that decision inside `VertexColorBaker` itself and keying it on something CHEAP to
compute: `_key(doc, f)` reads only `f.loop`'s own vertex positions/colors (a handful) plus each
boundary edge's raw curve fields via `EdgeData.to_json()` (same idiom `GradientBaker` already
hashes a `FaceGradient` by) — no bezier sampling, no dense array, no large string. Only on an
actual cache MISS does `get_texture` call `boundary_corners_and_colors` and re-bake.
`CanvasView._draw_vertex_color_fill` now just passes `doc`/`f` straight through and never touches
the dense boundary itself. The atlas-export path (`StrokeBoundarySampler`) is unaffected and
unchanged — it only ever runs once per manual export, so its own unconditional
`boundary_corners_and_colors` call was never the problem.

Fix (6), follow-up: (5) fixed the redraw-frequency half of the perf problem but not zooming
specifically — reported as "still quite broken on zooming." Root cause: (5)'s cheap key still had
one view-dependent ingredient, `world_bbox`, computed by the CALLER via `CanvasView._world_bbox(pts)`
from the currently on-screen `pts`. A curved face's screen-space boundary is sampled at a
ZOOM-DEPENDENT density (`_curve_screen_points`'s own doc comment: "finely enough… to look smooth at
any zoom without over-sampling tiny edges"), so `world_bbox`'s exact floating-point extent shifted
slightly on every zoom tick, which changed `str(world_bbox)` in the key, which forced a full
expensive rebake continuously while zooming — not just once per zoom level, every single frame of a
smooth scroll-wheel zoom gesture. Fixed by making `VertexColorBaker` compute its OWN bbox
internally, from the same dense world-space boundary corners the bake already needs on a cache
miss (`_bbox_of(corners)`) — `get_texture` no longer takes a `world_bbox` param at all. A new
`get_bbox(face_id)` reads back the cached bbox right after a `get_texture` call, for the caller's
own UV-mapping math (`_bbox_uvs`, unchanged).

### Fix (7) — the actual root cause: baking in WORLD space at all, not just which trigger reported it

Next report: "still quite broken" on *moving* a shape. (5) and (6) each fixed one reported trigger
(idle redraw, zooming) without questioning the underlying design: the bake was keyed AND rasterized
against every vertex's ABSOLUTE world position. Moving a shape — the single most common gesture on
any shape, Shape/Face-mode drag translating every vertex by the same delta — looked exactly like
"the content changed" and forced the full dense-boundary-resample-plus-128×128-mean-value-
coordinate bake on every single drag frame, same as an actual reshape would.

This is where checking how the closest SIBLING feature actually works would have caught the design
flaw up front: `GradientBaker` never rebakes when a gradient-filled shape moves, because it doesn't
bake position at all — it bakes a position-INDEPENDENT pattern (a plain 0..1 `GradientTexture2D`
ramp) once, and positions it via cheap per-vertex UV math at DRAW time (`CanvasView._gradient_uvs`,
`fg.uv_for(...)`). `VertexColorBaker` baked the opposite way: literal world coordinates baked
directly into the pixels, so the bake and the shape's absolute position were never actually
separable — every earlier fix in this file patched a symptom of that coupling without removing it.

Fixed by baking in a translation-invariant LOCAL frame instead: `_key`/the bake itself both work
relative to `f.loop[0]`'s own current position (the "origin"), not absolute coordinates. A rigid
translation shifts every vertex — including the origin itself — by the identical delta, so every
RELATIVE position is unchanged, the key is unchanged, and `get_texture` is a pure cache hit with
zero rebake work. `get_bbox(face_id, doc, f)` reconstructs the CURRENT world-space rect cheaply
(one vertex read + one add) from the cached local bbox and the current origin, on every call, so
the drawn position is always correct even on frames where the bake itself was a cache hit. Only a
genuine RESHAPE (a vertex moving relative to the others, not the whole shape moving together) or a
recolor still triggers a real rebake — unavoidable, since the field genuinely changed then.
`EdgeData.cp1`/`cp2` needed no special handling for this — they're already fractional OFFSETS, not
absolute positions, per the domain model, so they were translation-invariant from the start.

Wired as a third branch parallel to the existing `f.gradient != null` checks at 3 touch points:
`_draw_face_fill`'s pattern branch, its non-pattern tail, and `_draw_face_tint_fallback`.

### Fix (8) — vertex-color + linked texture now composites in the editor too, not just export

Originally shipped with a known gap: a face with both a linked hand-painted texture AND painted
vertices showed the vertex-color fill *alone* in the live editor canvas (no pixel-space compositor
existed for this specific combination, so it fell through to `_draw_face_tint_fallback`, texture
skipped) even though the *exported* atlas already composited both correctly (export rides the
generic `paint`-Callable path above, which never had this gap). Reported as a real discrepancy
between the game runtime (textured correctly) and the editor canvas (flat, no texture) on the same
asset, so it moved from "revisit if this ever matters" to "fix now."

`features/textured_vertex_color_baker.gd` (`TexturedVertexColorBaker`) closes it — mirrors
`TexturedGradientBaker` (bake the recipe's pattern NEUTRAL/white once via the shared `TextureBaker`,
multiply it component-wise by the tint's own per-pixel color), just with `VertexColorField`'s
sampler as the tint instead of a `FaceGradient`'s `axis_t`/`sample`.

The TINT half is baked/keyed in the same translation-invariant LOCAL frame `VertexColorBaker`'s own
(7) fix uses (moving this combo's shape must not force a rebake either — `tests/unit/textured_
vertex_color_baker_test.gd`'s `test_key_is_unchanged_by_translating_the_whole_face` is the direct
regression test). The PATTERN half deliberately does NOT get that same treatment: a linked
texture's tiling is anchored to the world grid (`ShaderCodegen`'s `pixel_uv / tiling` convention,
same as the plain flat-tint case's `CanvasView._face_uvs`), so its correct phase genuinely depends
on the shape's absolute position. **Accepted tradeoff**: this composite's pattern phase is
effectively frozen to wherever the shape was at its last actual bake (a genuine reshape/recolor/
re-link, not a plain move) rather than staying perfectly world-anchored during a drag — a minor,
editor-preview-only cosmetic approximation. The exported atlas is unaffected either way
(`PolygonSdf.bake_color`'s existing composite branch already handles this per-pixel, exactly,
with no such approximation).

### Fix (9) — v1 of (8) shipped but never actually showed the texture: wrong `TextureBaker` entry point

Follow-up report: "texture still not visible on app canvas" — (8) shipped a compositor, but nothing
ever appeared. Root cause: `_bake()` called `TextureBaker.bake_now(recipe, Color.WHITE)`, a
low-level primitive `TextureBaker`'s own doc comment explicitly scopes to *"a direct one-shot
`await`... not the polling-cache shape `get_texture` is built for a redraw loop."* Calling it from
an async method that's itself re-invoked on every canvas redraw is exactly what that comment warns
against — it bypasses `TextureBaker`'s own queue/`_baking` serialization entirely, directly
mutating the one shared `_rect.material`/`_viewport` that `TextureBaker`'s real queued bakes (used
by every OTHER textured face on the canvas) are also actively touching, racing against them rather
than sharing one orderly queue.

**`TexturedGradientBaker` had the identical defect** — its own doc comment even claimed the neutral
pattern bake was "via the shared TextureBaker so the two share one cache/queue," but its code also
called `bake_now`, not `get_texture`. Whether this made the gradient+texture combo actually reliable
in practice was never independently confirmed in this project; found while root-causing (9), fixed
alongside rather than left as a second copy of the same mistake.

Fixed in both classes by switching to `TextureBaker.get_texture(recipe, Color.WHITE)` — the real
queued/cached, redraw-loop-safe entry point (its cache key already widens to include tint, so this
call genuinely shares one cache entry with every other white-tint request, including a future
gradient+texture composite on a different face using the same recipe). This made both classes
**synchronous**: `get_texture` returns null immediately if the underlying pattern hasn't baked yet,
with no bake of its own to await — `CanvasView` already redraws whenever `TextureBaker.baked` fires
(`_on_texture_baked`), so the very next redraw after the underlying pattern lands naturally re-polls
and composites, same frame. Both classes lost their own `_pending` dict and `baked` signal
entirely (nothing left to signal — there's no async state of their own anymore), and `CanvasView`
lost the now-pointless `_textured_gradient_baker.baked`/`_textured_vertex_color_baker.baked`
connections in `_ready()`. Both `_key` functions gained a `pattern_tex: ImageTexture` parameter —
its own identity (a fresh object only when `TextureBaker`'s cache entry actually changed) stands in
for "recipe + tint + current graph content," so editing the linked recipe's graph is correctly
picked up without this class needing to separately hash it.

`ui/canvas_view.gd`: new `_textured_vertex_color_baker` field, wired identically to
`_textured_gradient_baker` (`set_texture_resolver` calls `set_baker`, `_ready` connects `baked` to
a `queue_redraw()` handler). `_draw_face_fill`'s pattern branch gained a third case alongside
gradient-wins/flat-tint: `elif not vcolors.is_empty(): ...` calls the new baker, falling through to
`_draw_face_tint_fallback` (vertex-color alone) while a fresh composite bake is still in flight —
same "not ready yet" convention every other pattern branch already uses.

### Fix (10) — composite appeared (per (9)) but the pattern was wrong scale: missing `* px_per_cell`

Follow-up report, once (9) made the composite actually render: "on the app the texture looks largely
expanded and smooth, while on Godot, the texture looks hard and compacted" — same recipe, same face,
visibly different pattern scale between the editor canvas and the exported game asset.

Root cause: both `TexturedVertexColorBaker.get_texture` and `TexturedGradientBaker.get_texture`
computed `pat_uv := world / tiling`, with `world` in **grid-cell** units. But `recipe.tiling` is
defined in real **pixels** — `ShaderCodegen.library_shader`'s actual runtime convention is
`(pixel_uv * pattern_scale) / tiling`, and `CanvasView._face_uvs` (the plain flat-tint pattern path,
which never showed this bug) already does the grid-cell→pixel conversion: `(_screen_to_world(p) *
px_per_cell) / tiling`. Both composite bakers were missing that `* px_per_cell` factor entirely,
making the pattern repeat `px_per_cell` times less often than it should — each tile stretched
`px_per_cell`x too large, exactly matching the reported "expanded and smooth" look.

`PolygonSdf.bake_color` (the export path) never had this bug: its sample point `p` is constructed
directly in real pixel coordinates (`Vector2((x + 0.5) * cell_size, ...)`, where the caller's
`cell_size` already carries the px-per-cell conversion), so `p / tiling` was correct there without
any extra factor — the divergence was specific to these two editor-only composite classes.

Fixed by threading `px_per_cell` into the pattern UV math in both classes:
`TexturedVertexColorBaker` already takes `doc`, so it just reads `doc.px_per_cell` directly (no
signature change) and folds it into `_key` too (a per-doc px-per-cell change now correctly busts the
cache). `TexturedGradientBaker` has no `AssetDocument` reference of its own, so `get_texture`/`_key`
both gained an explicit `px_per_cell: float` parameter — `CanvasView`'s one call site passes
`float(_doc.px_per_cell)`.

Regression coverage (both `*_baker_test.gd` files): a synthetic 2×2 black/white checkerboard pattern
baked at a known `tiling`/`px_per_cell`, with every vertex/gradient stop pinned to flat white so only
the pattern's own UV frequency drives variation — asserts the composite shows many more black/white
transitions along a scanline than the pre-fix math (missing the `px_per_cell` factor) could ever
produce over the same world-space range. Doesn't exercise the real GPU bake (same headless carve-out
every `*_baker_test.gd` in this suite already documents) but does exercise the actual UV math that
was wrong.

### Fix (11) — scale was right (per (10)), resolution wasn't: fixed 128² bake vs. Godot's live shader

Follow-up comparison, once (10) landed: much closer, but Godot's render still showed visibly
more/smaller/crisper dots than the editor's. Worked out the concrete numbers from the reported
face (`projects/library.svgartdb` face 76: recipe 5 "Speckled Stone", `tiling` 18px; doc
`px_per_cell` 16; loop bbox ≈ 19×18 grid cells ⇒ ≈ 304×288 real pixels ⇒ ≈ 17 tile periods across
the shape's width) to confirm the hypothesis before touching code, rather than guessing at another
UV tweak.

Root cause: both composite classes pre-rasterize into a **fixed 128×128** `Image` once, then
stretch that over the shape's polygon via UVs — regardless of how many real screen/world pixels the
shape actually spans. Godot's own `library_shader` instead evaluates the recipe function fresh **per
screen pixel, every frame** — always at full display resolution, at any zoom. With ~17 periods
packed into only 128 texels (≈7.5 texels/period at 1:1, worse once the editor's own zoom multiplies
the on-screen size further), the editor's bake was a genuine downsample relative to Godot's
effectively-unlimited resolution — visually softer, with adjacent dots partially blurring together.

Fixed by deriving each composite's own bake resolution from the shape's real-pixel extent instead
of a hardcoded constant: `size := clampi(int(max(bbox.size.x, bbox.size.y) * px_per_cell), 64, 512)`
— `TexturedGradientBaker` from `world_bbox`, `TexturedVertexColorBaker` from its own `local_bbox`
(same translation-invariant frame (8)/(10) already use). Clamped to bound memory/CPU cost for very
large or very tiny shapes; still an approximation (resolution fixed at bake time, not re-derived
live per zoom the way the shader is — an accepted editor-preview-only gap, same category as the
pattern-phase-frozen-during-drag tradeoff (8) already documents), but now tracks actual content
size rather than an arbitrary one-size-fits-all constant. No cache-key change needed — the derived
size is purely a function of data (`world_bbox`/vertex positions) the key already covers, so a
resize is naturally covered by the same invalidation that already fires on a real reshape. Both
`const SIZE := 128`s were replaced with `MIN_SIZE`/`MAX_SIZE` bounds. Existing (10) regression tests
needed no changes — they assert relative transition counts, which hold regardless of the exact
output resolution.

## Paint / clear ops and UI

`features/paint_apply.gd`: `apply_vertex_color(ctx, vertex_ids)` / `clear_vertex_color(ctx,
vertex_ids)` — one-shot, one undo step each, mirroring `apply_flat`'s shape exactly (no live-drag-
preview session, unlike `_flat_recolor_session` — a deliberate v1 scope cut; can be layered on
later without touching the data model).

`ui/paint_panel.gd`: existing "Paint as Flat"/"Paint as Gradient" buttons renamed to "Fill Shape
(Flat)"/"Fill Shape (Gradient)" for shape-scope clarity, since there's now a sibling vertex-scoped
action in the same column. New "Vertex Color" section below the Gradient block: "Paint Selected
Vertices" / "Clear Vertex Color", enabled via `set_vertex_selection_count(n)` (mirrors
`set_selection_count`'s disabled-when-empty idiom).

`main/editor_shell.gd`: `_vertex_color_target_ids()` unions `_selection.of_kind(SelectionModel
.Kind.VERTEX)` with both endpoints of every selected `EDGE` (deduped) — "paint the selected edges"
is exactly "paint their endpoint vertices." Wired from the panel's two new signals
(`vertex_paint_requested`/`vertex_clear_requested`) into `_apply_vertex_color_to_selection`/
`_clear_vertex_color_selection`.
