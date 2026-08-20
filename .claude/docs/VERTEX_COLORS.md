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

Triangulates the face's corner polygon once via `Geometry2D.triangulate_polygon` (the same call
`ui/canvas_view.gd`'s own linear-gradient rendering already uses for its clipped "band" region),
then the returned sampler finds which triangle contains a given point and blends that triangle's 3
corner colors via plain barycentric weights. A point outside every triangle (a curved boundary's
bow can push a sampled point slightly past the straight corner polygon) falls back to the nearest
triangle's clamped-barycentric blend.

Deliberately **not** full mean-value / generalized-barycentric coordinates (the textbook technique
for arbitrary n-gon vertex-color interpolation): triangle-barycentric is cheaper (no per-pixel
`tan`/`atan2`), reuses a technique already proven correct in this codebase, and is automatically
continuous everywhere two triangles share an edge — barycentric interpolation *along* a triangle
edge collapses to a plain 2-point linear blend of that edge's own two corner colors. That's exactly
what gives "auto-gradient between connected vertices" along every boundary edge for free, with no
special-casing of edges vs. interior. The one place this simpler scheme shows versus mean-value: a
concave face's fill can show a subtle gradient-direction crease along the triangulation's internal
diagonal (values still agree exactly at the diagonal, since both triangles share that edge's two
corner colors — only the *direction* the color ramps can visibly kink there). Accepted tradeoff;
revisit with mean-value coordinates only if this is reported as visible in practice.

## Bake path (atlas export)

`features/stroke_boundary_sampler.gd`'s `_append_face`: checked *after* the existing gradient
check (gradient still wins outright if a face somehow has both — same "wins outright" precedent
gradient already has over pattern). If any of `f.loop`'s vertices has `doc.vertices.has_color`,
builds `corners` (loop positions, `+offset` same as the polygon build) and `colors` (painted color
per vertex, `f.fill` fallback for an unpainted one) and appends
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

**This wasn't the first implementation.** v1 triangulated the already-boundary-sampled `pts`
(screen space — same points a curved face's bowed boundary already produced) directly and
submitted one `canvas_item_add_triangle_array` call, each point's color evaluated from the shared
`VertexColorField` sampler — the same GPU-per-vertex-color technique
`_append_gradient_triangles` uses for LINEAR gradient. That technique only produces correct
results when the color function is affine/linear across the whole fill region, so *any*
triangulation of it samples correctly regardless of which diagonals get picked. `VertexColorField`'s
field is **not** globally linear — it's piecewise, one affine ramp per corner-triangle, with real
slope discontinuities at the seams. On a concave/curved shape (many near-collinear boundary sample
points, few real corners — reported on a crescent-moon test shape, `human_s/test/Shape 2`),
`Geometry2D.triangulate_polygon(pts)` picked long, unstable diagonals, and interpolating a
non-linear field across one of those diagonals produced visible streaking that changed with camera
zoom (boundary sampling density — and hence the triangulation — isn't stable across zoom levels).
Fixed by switching to `features/vertex_color_baker.gd` (`VertexColorBaker`), a small offline
raster bake cached by content hash (mirrors `GradientBaker`/`TexturedGradientBaker`'s own
cache-by-hash idiom) — same fix RADIAL gradient and `TexturedGradientBaker` already needed for the
identical reason (their own color functions aren't linear either). **The exported atlas never had
this bug**: `PolygonSdf.bake_color` already evaluates `VertexColorField`'s sampler once per output
pixel directly (see above) — no triangulation of any kind is involved on that path, so only the
live editor preview needed fixing.

Wired as a third branch parallel to the existing `f.gradient != null` checks at 3 touch points:
`_draw_face_fill`'s pattern branch, its non-pattern tail, and `_draw_face_tint_fallback`.

**Known, accepted gap**: a face with both a linked hand-painted texture AND painted vertices shows
the vertex-color fill *alone* in the live editor canvas — there's no pixel-space compositor
equivalent to `TexturedGradientBaker` for this specific combination, so it falls through to
`_draw_face_tint_fallback` (texture skipped) rather than attempting a live composite. The
*exported* atlas still composites both correctly, since export rides the already-generic
`paint`-Callable path above, unaffected by this editor-only simplification. Revisit only if this
combination turns out to be a real, common use case.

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
