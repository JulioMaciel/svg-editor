# Creature color variants (baked skin-tone randomization)

Lets the game show creatures (e.g. humans) with varied, plausible-random skin color for world
variability — generated at asset-**export** time, never at runtime, so it costs nothing there. Enabled
by converting `DynamicAssets` from a per-node design to the same `MultiMeshInstance2D` batching
`StaticAssets` already used, since that's what makes "N baked skin-tone variants" free: a variant is
just another pre-baked sub-image, selected the exact same way a facing already is.

## Standing decision: DynamicAssets is MultiMesh-batched, not per-node

**Before:** `DynamicAssets.Renderer extends Node2D`, wrapping one `MeshInstance2D` per live creature,
each with its own `.duplicate()`d `ShaderMaterial` (so it could independently set an `atlas_uv_rect`
uniform via `crisp_edges_atlas_single.gdshader`). This meant **1 draw call per live creature
instance**, regardless of how many creatures shared the same kind — an architectural cost unrelated to
color, discovered while evaluating whether runtime skin recoloring would hurt performance.

**After:** `DynamicAssets.Renderer extends MultiMeshInstance2D`, one shared `Renderer` per creature
**family**, mirroring `StaticAssets.Renderer`'s `place()/move()/remove()/clear()` slot-pool shape
exactly — plus a new `set_uv(id, facing_name, variant_index)` (replaces the old per-node
`set_facing()`), and per-instance `uv` now **varies per slot** via `MultiMesh.set_instance_custom_data`
(the static side still stamps one fixed `uv` into every slot — that's unchanged, out of scope here).
Reuses the plain `crisp_edges_atlas.gdshader` (already `INSTANCE_CUSTOM`-driven) directly — no new
shader. `crisp_edges_atlas_single.gdshader`, `_render_common.gd`'s `get_dynamic_material_template`,
and the `PARAM_ATLAS_UV_RECT` uniform are all gone — dead code once nothing duplicates a material
per creature anymore.

**Why this is safe for creatures that are never recolored:** the shader is unconditional — every
creature of a kind pays the exact same fragment cost whether or not any variant differs, because
"variant" is nothing but which pre-baked pixels a fixed-cost lookup lands on. There's no branch, no
extra texture sample, no per-instance uniform beyond the one `INSTANCE_CUSTOM` vec4 the atlas-rect
trick already spent.

**Constraint this creates:** a `MultiMeshInstance2D` binds exactly ONE `ShaderMaterial` — one
`sdf_atlas`/`color_atlas` page pair — for its whole life, unlike the old per-instance-duplicated-
material design where each creature could independently point at any page. So every facing × variant
image belonging to one family must land on the **same** atlas page. `AssetClassWriter._collect_dynamic_rows`
picks whichever page the *most* entries for a family actually landed on (`_dominant_page`) and **drops
+ logs a warning** for any facing/variant on a different page, rather than attempting to render it —
there's no way to, through one shared material. At this project's stated scale (hundreds, not
thousands of assets) this should be rare, but isn't proven impossible; a future fix, if it bites on a
real large export, is packing each creature family as one atomic block during `AtlasPacker.pack`.

## Baking N color variants

1. **Author-side tag:** `FaceData.tint_target: bool` marks a face's flat fill as the recolor target
   (e.g. a human's skin faces). Set via the Layers panel shape-row context menu — "Mark as Tint
   Target" / "Remove Tint Target" (`ui/layers_panel.gd`, mirrors the existing Add/Remove Border pair)
   — only offered for a flat-fill face (no gradient, no linked pattern). `FaceStore.set_tint_target`.
2. **Author-side count:** `AssetDocument.color_variant_count: int` (0/1 = no variants) — only
   meaningful when `render_category == "creature"`. Set via `RenderCategoryPopup`'s "Color Variants"
   spinbox (visible only for Creature, alongside the existing facing row).
3. **Bake:** `AtlasExportCoordinator.run_export`'s per-asset prep loop computes
   `_effective_variant_count(doc, tint_target)` — 1 unless the doc is a creature, `color_variant_count
   > 1`, AND at least one face is a **valid** tint target (a tagged face whose flat-fill fallback is
   bypassed by a gradient, linked pattern, or a per-vertex color override downgrades to `false` in
   `StrokeBoundarySampler.build`'s new `tint_target` array — silently, matching this codebase's
   established graceful-degrade convention; the coordinator separately logs a `WARNING:` line for that
   case). `polygons`/`paint`/pattern arrays/bake dims are computed **once** per source (variant-
   invariant); only `colors[idx]` differs per variant, via a `duplicate()`d copy of the base array.
4. **Color generation:** `features/skin_tone_palette.gd`'s `SkinTonePalette` — pure, deterministic
   anchor-interpolation (a small curated light→dark real skin-tone swatch list, `base_color(t)`) plus a
   small seeded HSV jitter (`sample(t, jitter_seed)`). Anchor-interpolation, not a naive random
   RGB/HSV box, because skin occupies a narrow band of color space that a straight random sample
   escapes easily (grays/greens/purples). `t` is **stratified** across N variants
   (`(variant_index + 0.5) / variant_count`), not pure-random, since the bake is offline/one-time —
   coverage matters more than randomness. `jitter_seed := hash("<AssetStore key>#<variant_index>")` —
   stable-key + index, **never** wall-clock or the mutable doc name, so re-exporting an unchanged
   asset bakes pixel-identical variant colors every time (required for both visual stability and the
   caching scheme below). The curated anchor hex values are placeholders — tune freely, this is
   content, not architecture.
5. **N sibling manifest entries:** `AtlasManifest.Entry` gained `variant_index: int` (v8, -1 = "not a
   variant bake"). N variants share one `source_path`, get distinct suffixed `asset_name`s
   (`"<base>__v<N>"`), and N separate `AtlasPacker.Item`/job/manifest entries — verified neither
   `AtlasPacker` nor `AtlasWriter` assume a 1:1 `asset_name`↔`source_path` mapping (the existing
   collision-suffix machinery already handles N names per source key).
6. **Whole-asset export cache:** `old_by_key` changed from `source_path -> Entry` to `source_path ->
   Array[Entry]` (sorted by `variant_index`) — a cache hit recovers **all** N siblings' pixels; if any
   one sibling's cached pixels can't be recovered, **all** N re-bake (all-or-nothing per source key —
   simpler than partial recovery, and failure should be rare). A `content_hash` match already proves a
   fresh bake would recompute the same N (variant count is a pure function of `render_category`/
   `color_variant_count`/every face's `tint_target`, all part of the hashed JSON), so no re-derivation
   is needed on the cache-hit path.
7. **Codegen:** `AssetClassWriter._collect_dynamic_rows` strips a variant sibling's `"__v<N>"` suffix
   using the **typed** `variant_index` field (never a string/regex guess — a naive suffix strip would
   break `AssetClassNaming.creature_family_from_name`'s own trailing-facing-suffix check, e.g.
   `"wolf_n__v2"` no longer ends with `"_n"`) before resolving the family. Each facing's generated
   value becomes an `Array[Color]` of uv rects (one per variant, size 1 when the asset has none)
   instead of a single rect.
8. **Runtime API:** `DynamicAssets.Renderer.place(xform, facing_name, variant_index)` /
   `set_uv(id, facing_name, variant_index)` pick a variant the same way a facing always has —
   `_uv_for` clamps an out-of-range `variant_index` into the array. A RimWorld-like colony sim wants a
   pawn's appearance stable across saves, not re-randomized on load — callers should derive
   `variant_index` from a persisted per-pawn seed (`seed % variants.size()`), not re-roll it live.

## Considered alternative, documented for future discussion — not implemented

**Per-instance shader uniforms** instead of MultiMesh batching: the `instance uniform` shader
qualifier + `CanvasItem.set_instance_shader_parameter()` (available in Godot 4.7.1). Every creature of
a kind would share one `Material` RID (no `.duplicate()`); Godot's built-in 2D batcher can then
opportunistically merge consecutive same-material draws.

- **Why not now:** today's need is purely "which baked sub-image" — fully served by the chosen
  MultiMesh approach's single `INSTANCE_CUSTOM` vec4, which gives a **guaranteed** single draw call
  per family, not an opportunistic one.
- **Why it might matter later:** continuous runtime per-instance effects layered on a baked image
  (damage flash, death fade, selection highlight) need more per-instance float budget than one vec4 —
  `MultiMesh.custom_data` is capped at exactly one `Color`, already fully spent on the uv rect.
  Instance shader uniforms aren't capped that way.
- **Genre-specific risk:** this is a RimWorld-like top-down colony sim — Y-sorting is near-certain
  (needed for correct visual layering by vertical position) and interleaves draw order across
  different creatures/objects, which can defeat the 2D batcher's opportunistic same-material merging
  (it requires *consecutive* same-material draws in actual render order). `MultiMesh` is
  architecturally immune to this since it's one instanced draw regardless of order.
- If creatures ever need such effects, a plausible hybrid: keep MultiMesh batching as the default, and
  pop a creature out to a one-off per-node `MeshInstance2D` (with instance uniforms) only while a
  special effect is actively running on it, returning it to the shared batch afterward — keeping the
  escape-hatch population small.

## Testing note

`MultiMesh` per-instance buffer storage (`get_instance_transform_2d`/`get_instance_custom_data`)
does not round-trip under the headless dummy rendering driver used by this repo's test suite — a
known, pre-existing limitation (the static side's own generated-code tests already document this for
transforms; confirmed empirically here to apply to `custom_data` too). Tests exercise what's
observable headless — slot allocation/reuse, growth not crashing, ids staying unique — and defer
actual pixel/uniform correctness to a real EXE build, same boundary `GAME_ASSET_CLASSES.md` already
documents for shader correctness generally.
