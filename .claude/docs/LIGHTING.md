# Lighting — authoring-time directional lights baked permanently into the exported atlas

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture
map and Standing decisions sections).

## What it is

A document-level list of lights (`AssetDocument.lights: LightStore`), each a **directional** light:
affects the whole document uniformly from a fixed `direction` (or one layer, scoped via
`target_layer`), no position — infinite distance, like sunlight. This is **never a game-runtime
light** — there is no light shader shipped to the game. Instead, every light's combined tint +
shadow contribution is baked as a per-texel brightness multiplier and multiplied directly into the
exported atlas's existing color channel at export time (`AtlasExportCoordinator`), the same way
`PolygonSdf.bake_color` already resolves "whose flat color wins here" — lighting just rides the same
analytic CPU bake pipeline as one more step, with zero new atlas channels/pages and zero game-side
shader changes. The main canvas itself shows the live lit/shadowed result too
(`CanvasView._LightOverlay`, a second multiply-blended draw pass — see "Live canvas overlay" below),
not just the Preview dock (whose own live Crisp-mode shader bakes the identical multiplier
independently, for its SDF-antialiased reconstruction).

**Directional-only, not directional + point (2026-07-24 removal).** v1 shipped both a SUN
(directional) and a POINT (positioned, inner/outer-radius falloff) kind. User testing found the
POINT kind added a distinct control surface (position drag, two radius rings) for a use case that
turned out not to be wanted — the point light was removed outright, and SUN was renamed to
"directional" (its accurate name — it was never analogous to a positioned point light with falloff,
just a fixed-angle light with no distance term). `LightData` no longer has a `kind` field at all;
every light is directional. See DEVLOG.md 2026-07-24 for the removal.

## Standing decision

**Analytic direction/shadow-weight handles, not a raster brush.** The original idea was "paint how
much a light affects" freehand into a mask. Repo-wide research found no raster-paint precedent
anywhere in this codebase — every paintable thing is parametric/vector (gradient stops, node-graph
texture recipes) — so a literal brush-into-pixel-mask subsystem would be the only one of its kind
here, a large unproven addition. Confirmed instead: a light's direction arrow (dragged directly
on-canvas, `LightTool`) plus `shadow_weight` give the control surface, without inventing
brush/stroke/undo-per-stroke machinery. "Paint into a linked layer" is resolved as `target_layer`: a
light's contribution is masked to faces whose `layer` field matches, reusing the existing
layer-id-tag model (`LayerStore`/`LayerData` own zero pixel data — a layer can't hold a painted mask
without breaking what every other consumer already assumes a layer id means).

**True per-texel occlusion, not a fake/uniform darken.** `shadow_weight` (0..1, per light) blends
between "shadows fully ignored" (0) and "hard shadow" (1) via a single binary line-of-sight test per
light per texel (`LightField._blocked`) — `Geometry2D.segment_intersects_segment` against every
other face's boundary edges (a face never shadows itself — the ray starts strictly inside its own
boundary). This is the one genuinely new geometric primitive this feature introduces; no
raycast/segment-intersection code existed anywhere in this codebase before it. No multi-sample soft-
shadow/penumbra approximation — `shadow_weight`'s own lerp already gives a continuous dial from
"clear" to "crisp," and real area-light sampling would be N× the segment tests for a look nobody
asked for.

**Bakes into the existing color channel, no new atlas channel/page.** `LightField
.apply_to_color_image` multiplies its bake result into `color_img` in `AtlasExportCoordinator
.run_export()` before `AtlasPacker`/`AtlasWriter` ever run — `AtlasManifest` stays v4
(`sdf_pages`/`color_pages`), untouched. This is a deliberate, disclosed trade-off: lighting is
permanent once exported (can't be toggled/re-lit by the game at runtime without a re-export), in
exchange for zero game-side shader/pipeline work — matches the "not game runtime" requirement
directly. The multiplier itself is computed in `FORMAT_RGBAF` (32-bit float), not `RGBA8` — a bright
light legitimately encodes above 1.0 mid-bake (see the blend formula below), and an 8-bit
intermediate silently clamps/quantizes that headroom away before the multiply ever happens; the
*final* `color_img` stays `RGBA8` and clamps for real there, which is the correct place for it (LDR
saturation is expected in the shipped texture).

**Live preview rides a new, narrower `ToolContext.live_preview_requested` signal, not the existing
`model_changed`.** `model_changed` triggers the shell's full layers-panel-rebuild + dirty-mark +
status-refresh bundle (`_after_model_change`) — too heavy to fire on every drag-motion event.
`live_preview_requested` calls only `_request_preview()` (`GamePreviewRenderer.request(...)`, which
itself just reassigns fields and restarts its own 0.25s debounce `Timer`) — cheap enough to call on
every tick, with the existing debounce doing the real burst-collapsing. `LightTool.on_dragged` is the
sole emitter for v1; other live-drag tools (`PaintTool`'s gradient handle, `MirrorRegionTool`)
deliberately don't emit it, same reasoning `MirrorRegionTool._apply_live`'s own doc comment already
gives for skipping a full rebuild on every drag tick.

## Live canvas overlay (`CanvasView._LightOverlay`)

**Reversed 2026-07-24 (see `../../DEVLOG.md`):** the main canvas was originally deliberately
lighting-free — only the Preview dock and export showed the lit result, to keep `CanvasView`'s own
`_draw()` cheap and free of a live-shaded rendering path. User testing found this confusing (a light
you just placed visibly does nothing where you're actually looking), so the main canvas now shows
the live lit/shadowed result too, via a second CanvasItem child (`_LightOverlay`) with its own
`CanvasItemMaterial.BLEND_MODE_MUL` — it redraws every face's shape a second time, textured with a
debounce-rebaked `LightField.bake_multiplier()` image, multiplying into whatever the base `_draw()`
already drew beneath it (flat/gradient/pattern fill, and incidentally the grid/vertices/handles too,
since a child always draws after its parent's own `_draw()` regardless of what specifically produced
it — accepted, not isolated further, for v1). Faces only, not edge strokes, for v1.

Two separate cadences, not one: **rebaking** the texture (`CanvasView._rebake_light_overlay`, the
actual `LightField.bake_multiplier` CPU cost) only happens on `doc.changed`, debounced
`LIGHT_OVERLAY_DEBOUNCE_SEC` (0.15s — snappier than `GamePreviewRenderer`'s own 0.25s, since this is
the primary edit view, not a secondary dock); **redrawing** the overlay with whatever texture is
already cached happens every single time the base canvas redraws for any reason at all (`_draw()`
unconditionally calls `_light_overlay.queue_redraw()`), so panning/zooming stays in sync without
ever triggering a rebake. `set_document` bakes synchronously (not debounced) so a freshly adopted
document never shows a stale/empty overlay for that first frame. Bakes at the same
`GamePreviewRenderer.sdf_bake_dims` resolution/budget every other bake off this doc already uses —
light/shadow contribution is low-frequency, doesn't need the SDF/color bakes' supersampling, but
reusing the same constant avoids inventing a second tuned budget.

## Blend formula (`LightField.bake_multiplier`)

Per texel `p`, owned by face `owner_idx` (via `PolygonSdf.nearest_polygon_index`, reused as-is — the
same containment-first/nearest-boundary-fallback logic `bake_color` already relies on) on layer
`owner_layer`:

For each **enabled** light `L` (`target_layer == -1` or `== owner_layer`, else skipped entirely):
- **Occlusion `o`**: `1.0` if `shadow_weight <= 0` (skips the raycast entirely); else `1.0 -
  shadow_weight` if blocked, else `1.0`. The occlusion ray looks backward from `p` toward where the
  light "is" (`p - direction_vector * ray_len`, `ray_len` an honest finite proxy for infinite
  distance — nothing further out than the bake area's own diagonal + a small slack can possibly
  occlude it anyway).
- Contribution: `total += (L.color * L.intensity - Color(1,1,1,1)) * o` — additive-above-neutral,
  order-independent (no last-light-wins ambiguity). No falloff term — a directional light is uniform
  everywhere it reaches.

Final texel = `clamp(Color(1,1,1,1) + total, 0, 2)` per channel — neutral white (no change to
`color_img`) wherever no light reaches a texel or the doc has zero lights (an `O(1)` `Image.fill`
fast path short-circuits that case entirely, so a no-lights doc costs nothing extra at bake/export/
preview time).

## Performance budget

- Texel count is already capped by the shared `GamePreviewRenderer.sdf_bake_dims()` grid
  (`SDF_BAKE_MAX_CELLS = 256`) every other bake (SDF, color) already uses — free inheritance, no new
  guardrail needed.
- A directional light has no radius to cull occlusion candidates by — every edge is a candidate for
  every enabled, shadow-casting light. Past a soft threshold (`LightField.EDGE_WARN_THRESHOLD =
  2000` total edges), a `DebugLog` warning fires rather than silently truncating (wrong shadows are
  strictly worse than slow ones).
- No hard cap on light count — a known, disclosed scaling limit, same honest-gap style
  `PREVIEW_CRISP_EDGES.md`'s own "v1 scope" section uses elsewhere in this codebase.

## v1 scope — known, accepted gaps

- **Preview dock's own lit reconstruction still requires Crisp mode.** `light_texture` there is only
  baked inside `GamePreviewRenderer._render()`'s existing `if crisp_edges:` branch — the non-Crisp
  raw-raster preview path has no shader at all to sample a light texture into. Disclosed, not a
  hidden limitation. The main canvas overlay (`CanvasView._LightOverlay`) is independent of this —
  it always shows lighting, with its own separate bake, regardless of the Crisp checkbox.
- **Canvas overlay is faces only, not edge strokes.** See "Live canvas overlay" above.
- **Canvas overlay's multiply also tints grid/vertices/handles** wherever they happen to sit under a
  lit/shadowed area — a child CanvasItem draws after its parent's whole `_draw()`, not scoped to
  just the face-fill draw calls. See "Live canvas overlay" above.
- **Single hard-shadow test, not multi-sample soft shadows.** See Standing decision above.
- **No light-count cap.** See Performance budget above.
- **Lighting is permanent once exported**, not toggleable by the game at runtime — see Standing
  decision above.

## File map

Data (`documents/`):
- `LightData` — `name`/`enabled`/`color`/`intensity`/`shadow_weight`/`target_layer`/`direction`
  (radians, always present). Plain data + JSON. No `kind` field — every light is directional.
- `LightStore` — id-keyed dict + insertion-order array (mirrors `LayerStore`'s shape; unlike
  `LayerStore`'s z-order, the order here has no bake meaning — `LightField` blends every enabled
  light additively, order-independent). `AssetDocument.lights` (FORMAT_VERSION 25).

Feature (`features/`):
- `LightField` — pure per-texel bake math (`bake_multiplier`/`apply_to_color_image`), sibling to
  `PolygonSdf`; the one file with genuinely new geometry (occlusion raycast).
- `LightTool` — selects a light (its anchor is *derived*, the doc's own content-bbox center via
  `ExportBounds.compute`, never persisted, purely a "where to draw/grab the direction arrow"
  concern) and drags its direction arrow once selected. Creation/deletion/rename/enabled-toggle all
  live in `LightsPanel` instead.
- `LightEditSession` — live preview/commit/cancel shape (mirrors `RecolorSession`/
  `GradientEditSession`), snapshotting a light's fields via its own `to_json()`/`from_json()`.
- `Picker.light_anchor`/`nearest_light_anchor`/`nearest_light_handle` (`LightHandle{NONE, ROTATE}`)
  — scoped like `nearest_gradient_handle`.
- `FaceBoundarySampler.layer_ids(doc)` — layer id per visible face, same index order as
  `polygons()`/`fill_colors()`, so `LightField` can test a texel's owning face against a light's
  `target_layer` without re-deriving which face an index came from.
- `ToolContext.live_preview_requested` — see Standing decision above.

UI (`ui/`):
- `ToolBar`/`ToolButton` — `Btn.LIGHT`/`Glyph.LIGHT` (ray-burst glyph), default key `K`.
- `LightsPanel` — list dock (mirrors `LayersPanel`'s row idiom): enabled toggle + glyph per row, one
  full-width **+ Add Light** button, right-click opens the edit popup directly (no context menu).
- `LightEditPopup` — full property editor (name/color/intensity/shadow_weight/enabled/target-
  layer/direction, all always shown). One aggregate `Dictionary` signal shape
  (`previewed`/`committed`) rather than `ColorEditPopup`'s one-typed-signal-per-field style — that
  granularity exists there because different sessions care about different field subsets; this popup
  has exactly one consumer (`LightEditSession`), so one aggregate shape is simpler. Triggered via the
  existing middle-click-anchored-at-click convention (gated on the Light tool being active) or a
  Lights-panel row's right-click.
- `CanvasView._draw_light_handles` — every light's anchor dot always draws (gated on the View
  Options `Option.LIGHTS` toggle, default on); the selected light additionally gets its direction
  arrow only while `LightTool` is active — mirrors Mirror region's own "guide always visible, resize
  handles only while the tool is active" split.
- `CanvasView._LightOverlay` / `_rebake_light_overlay` / `_on_doc_changed` — the live lit/shadowed
  multiply overlay on the main canvas itself — see "Live canvas overlay" above.
- `GamePreviewRenderer` — bakes `light_texture` alongside `sdf_texture`/`color_texture` inside the
  `crisp_edges` branch; `CRISP_EDGE_SHADER_SRC` (single-sprite, Preview-dock-only) multiplies it into
  `fill.rgb` before the coverage calc. `CRISP_EDGE_ATLAS_SHADER_SRC` (the game-facing shader) is
  untouched — lighting is already permanently baked into `color_img` at export time, so there's no
  separate light atlas to add.

Export (`main/`):
- `AtlasExportCoordinator.run_export()` — one 3-line insertion (`LightField
  .apply_to_color_image(...)`) between `PolygonSdf.bake_color` and packing. No test file for this
  coordinator itself, matching its existing untested-by-design convention (see
  `PREVIEW_CRISP_EDGES.md`) — correctness is covered by `light_field_test.gd`'s own
  `apply_to_color_image` cases.

## Related precedent this feature departs from

- No raster-paint feature exists anywhere else in this codebase to follow — see Standing decision
  above for why that's deliberate, not an oversight.
- `MirrorRegionTool`'s region is transient `ToolContext` session state, never persisted — a light is
  **not** analogous: its params (direction/color/intensity/shadow_weight/target-layer) are themselves
  the persisted authored content (nothing else derives and re-bakes them the way slave geometry
  re-derives from a mirror region), so `LightStore` lives on `AssetDocument`, not `ToolContext`.
