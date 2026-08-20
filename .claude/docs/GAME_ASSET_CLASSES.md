# Generated game-side asset classes — StaticAssets / DynamicAssets

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature). Covers the codegen step Atlas Export now also runs: three ready-to-use
GDScript files, written alongside the atlas pages/manifest/shader this doc's sibling,
`ATLAS_EXPORT.md`, already covers — read that one first for the packing/writing pipeline itself; this
doc only covers what's layered on top of it.

## What it is

2026-08-20: Atlas Export gained a third artifact type beyond atlas pages + `atlas_manifest.json` —
three GDScript files, written into the same target dir on every export: `static_assets.gd`
(`class_name StaticAssets`), `dynamic_assets.gd` (`class_name DynamicAssets`), and `_render_common.gd`
(no `class_name` — see "Why a third, common-only file" below). The two named files each hold one
INNER class per asset (or, for creatures, per asset FAMILY) — game code `preload()`s the file and
instantiates an inner class directly instead of hand-writing manifest-lookup + MultiMesh-wiring
boilerplate per asset. Only two real `class_name`s are ever registered regardless of library size
(hundreds of assets would otherwise mean hundreds of global class names).

**Why two files, not one.** `MultiMeshInstance2D` batches *many same-looking instances* into one
draw call — the right fit for anything placed repeatedly and rarely changing appearance once placed:
static props, wind-swayed plants, and projectiles/bullets (bullets are just static props with heavy
place/remove churn — see the free-list design below, no separate pooling class needed). A live
creature needs individually-tracked state (which facing it's showing, low instance count) — a
MultiMesh instance is an anonymous array slot, not a handle worth driving gameplay through, so
creatures get a plain `Node2D` instead. `StaticAssets` covers the first group, `DynamicAssets` the
second.

**Category/grouping signal is a real, UI-driven `AssetDocument` field, not the asset's store path
(2026-08-20, superseding this doc's original folder-convention design the same day — see "Manual
category tagging" below).** `render_category`/`creature_facing` are set per-asset via the FileSystem
dock's right-click "Render Category…" popup (`RenderCategoryPopup`), never derived from the asset's
virtual `/`-path — the store's folder tree remains a pure organizational convenience for the dock,
with zero semantic meaning to codegen. `AssetClassNaming.codegen_category`/`codegen_variant`
(`documents/asset_class_naming.gd`) decode the stored value: `render_category` `"prop"`/`"fx"` →
static/base; `"wind_plant"` → static/wind (sways); `"creature"` → dynamic, with `creature_facing` (a
fixed `n`/`e`/`s`/`w`) becoming a `set_facing()` key. An empty/unrecognized `render_category` is
silently skipped from codegen (not an error). **Grouping family has no field of its own (removed
2026-08-20, one bump after it was added) — `AssetClassNaming.creature_family_from_name(asset_name,
creature_facing)` derives it straight from the asset's own name instead**, stripping a trailing
`"_<facing>"` suffix (case-insensitive) when present — "wolf_n" + facing "n" → family "wolf" — same
information the field carried, one less thing to fill in by hand, and matches the project's existing
"a creature facing... each get their own file, sharing a filename prefix" naming convention
(`CLAUDE.md`'s domain model). A name that doesn't carry the matching suffix falls back to being its
own singleton family rather than erroring.

**Why a third, common-only file.** The shared unit quad + per-page material caches (`shared_quad`,
`get_static_material`, `get_dynamic_material_template`) were originally written as static members of
`StaticAssets`/`DynamicAssets` themselves, called from each inner class via a qualified self-reference
(`StaticAssets._shared_quad()`). That fails to compile for a GENERATED script whose `class_name`
hasn't gone through the hosting project's global class scan yet — a real risk in any freshly-updated
checkout, and the exact failure this feature's own test suite hit immediately (`GDScript.new()` +
`.source_code` + `.reload()`, which never registers a class_name at all, reproduces it reliably).
GDScript nested classes also have no LEXICAL access to their enclosing class's members (an unqualified
call from inside a nested class fails too — confirmed empirically, not assumed). `_render_common.gd`
sidesteps both: it's an independent file with no self-reference of its own, reached via a plain
`preload()` from inside every inner class (in both `static_assets.gd` and `dynamic_assets.gd`) — a
preload of a genuinely different file needs neither the global class table nor any nested-class
scoping trick, so it works identically whether the hosting project has scanned anything yet or not.

## Standing decision

**`StaticAssets` inner classes: grow-only slot array + tombstones + a free-list, never
swap-and-shrink.** `place(xform) -> int` returns a PERMANENT slot index — never remapped by another
instance's `remove()`. This is the correct simple choice specifically because
`MultiMesh.instance_count`'s setter reallocates and WIPES the whole transform/custom-data buffer on
any capacity change — a swap-with-last-visible-slot scheme would need its own handle-indirection
table on top of that same unavoidable reallocation cost, for no benefit. A removed instance is hidden
via a shared `HIDDEN_XFORM` (zero-scale `Transform2D`) rather than touching
`visible_instance_count` — one fewer counter to keep in sync with the free-list; the cost (a handful
of zero-area vertex invocations for tombstoned slots) is negligible at the "hundreds, not thousands"
scale this targets. Growth doubles capacity (`_grow_to`), saving every live transform first since the
resize wipes them. **This same class covers bullets/projectiles for free** — repeated
`place()`/`remove()` churn just recycles free-list slots; no separate pooling wrapper exists or is
needed.

Each inner class's own atlas UV rect never varies per instance (unlike the page-batching recipe
`PREVIEW_CRISP_EDGES.md` documents, where `INSTANCE_CUSTOM` differs per instance because many
DIFFERENT assets share one draw call) — it's baked as a `const _UV` and stamped identically onto
every slot. `_render_common.gd`'s `get_static_material(page, variant)` is a lazy cache keyed by
`(page, "base"|"wind")`, so every asset class on the same page/variant shares one `ShaderMaterial` —
safe because the only thing that varies per instance (the UV rect) already travels via
`INSTANCE_CUSTOM`, not a uniform.

**`DynamicAssets` inner classes: `MeshInstance2D` + `QuadMesh` + a per-node
`ShaderMaterial.duplicate()`.** A `ShaderMaterial`'s uniforms are global to that one Resource, so a
shared material can't hold a different `atlas_uv_rect` per creature. `Resource.duplicate()` (default,
`subresources = false`) deep-copies just the material's own `shader_parameter/*` overrides while
leaving the referenced `Shader` and page `Texture2D`s shared — every creature gets an independently-
settable UV uniform with zero duplicate texture loads or shader compiles.
`_render_common.gd`'s `get_dynamic_material_template(page)` is a per-page cache of a TEMPLATE material
that's never assigned to a live node directly, only ever `.duplicate()`d from. `set_facing(name)` swaps which
`_FACINGS` entry (baked at codegen time from all of that family's manifest entries) drives the
uniform; `_DEFAULT_FACING` is the alphabetically-first member key — **open question, not yet
resolved**: a top-down game may prefer defaulting to a south/down-facing member when present. Revisit
once real creature assets exist rather than guessing at a heuristic now. Sizing/placement is plain
inherited `Node2D.position`/`rotation`/`scale` — no wrapper API, matching how `StaticAssets.place()`
also bakes size into the caller-supplied `Transform2D`.

**Three shader variants, one shared fragment.** `GamePreviewRenderer._ATLAS_COMMON_SRC` (renamed from
the old monolithic `CRISP_EDGE_ATLAS_SHADER_SRC`, 2026-08-20) holds the sdf/color-sampling +
coverage/premultiply-unpack logic as exactly ONE copy — it has a real bug-fix history (see
`PREVIEW_CRISP_EDGES.md`) and must never fork. Three `vertex()`-only variants concatenate onto it as
`const` string addition:
- `CRISP_EDGE_ATLAS_SHADER_SRC` — unchanged behavior, `atlas_rect = INSTANCE_CUSTOM` (the page-batching
  MultiMesh recipe, and what `StaticAssets`' "base" variant uses).
- `CRISP_EDGE_ATLAS_WIND_SHADER_SRC` — same `INSTANCE_CUSTOM` read, plus vertex-space sway:
  `VERTEX.x += sin(TIME*wind_speed + dot(world_pos, wind_phase_scale)) * wind_strength *
  height_weight`, where `height_weight = 1.0 - quad_uv.y` so the sprite's authored base/anchor point
  never moves, and `world_pos` (via `MODEL_MATRIX`, per-INSTANCE in a MultiMeshInstance2D) desyncs
  neighboring instances' phase. What `StaticAssets`' "wind" variant (`plants/`) uses.
- `CRISP_EDGE_SINGLE_SHADER_SRC` — for `DynamicAssets`, which has no `INSTANCE_CUSTOM` channel at all
  (not a MultiMesh): reads a real `uniform vec4 atlas_uv_rect` instead.

Sway direction/pivot correctness isn't headless-testable (same established boundary as the base
shader's own crispness — see `PREVIEW_CRISP_EDGES.md`); verify visually against a real plant asset
via the mandated EXE build before trusting it.

**`SettingsKeys.ATLAS_RES_PATH_PREFIX`** (section `SECTION_ATLAS`, default `"res://assets/atlas/"`,
edited in `SettingsDialog`'s Atlas Export section next to the target dir) — the generated files'
`preload()` calls need a `res://`-relative path as seen from INSIDE the game project;
`ATLAS_TARGET_DIR` is an absolute filesystem path svg-editor can't derive that from, so this is its
own explicit setting rather than computed.

## File map

Data (`documents/`):
- `AssetClassNaming` — pure stored-value decoder (`codegen_category`/`codegen_variant`) plus
  `creature_family_from_name` (name-based family derivation, see above) plus `pascal_case` identifier
  sanitization. No longer touches `AssetStore`/paths at all.
- `AssetClassWriter` — `build_render_common_source`/`build_static_assets_source`/
  `build_dynamic_assets_source` (pure text builders, directly assertable) + a thin `write` — same
  split as `AtlasManifest`. Reads only `Array[AtlasManifest.Entry]` + `page_dims` + filenames;
  `Entry.render_category`/`creature_facing` are sourced from `AssetDocument` at export-prep time (a
  fresh bake reads the materialized doc directly; a whole-asset cache hit reuses the previous
  manifest entry's own values verbatim); `Entry.asset_name` feeds `creature_family_from_name`.
- `AssetDocument.render_category`/`creature_facing` — the persisted fields themselves
  (`FORMAT_VERSION` 45).
- `AtlasManifest.Entry` — carries the same 2 fields (manifest v7) so a cache hit can reuse them
  without re-materializing the doc.

Feature (`features/`):
- `GamePreviewRenderer` — owns all three shader source consts now (see "Standing decision" above),
  same file `PREVIEW_CRISP_EDGES.md` already documents for the base shader + bake-dims math.
- `AssetStore._walk` — peeks each file entry's raw `render_category` (same "raw dict peek" idiom
  `content_hash` uses) directly into `list_tree`'s row dict, for `FileSystemPanel`'s per-row badge —
  no `materialize()` needed per row on every dock refresh.

UI (`ui/`):
- `RenderCategoryPopup` — the "Render Category…" editor (4 category buttons, hand-rolled exclusivity
  so re-clicking the active one clears back to uncategorized; fixed N/E/S/W facing buttons, visible
  only for Creature — no family field, see above). Deliberately requires an explicit Confirm —
  clicking outside CANCELS here, unlike `ColorEditPopup`/the layers-panel opacity popup, which both
  already apply their value live on every drag tick and so treat an outside click as "keep what you
  saw." This popup has no live preview, so an accidental outside click shouldn't silently mutate a
  possibly-not-even-open asset's stored data.
- `FileSystemPanel` — a small per-file-row badge plus a "Render Category…" context-menu item (files
  only), reusing `PanelRow._right_reserved_w()`'s existing badge-reservation seam (same technique
  `LayersPanel._Row`'s color-tag dot already uses). The badge is colored (`ThemeProvider
  .COLOR_CATEGORY_*`) AND carries a small per-category glyph drawn in a fixed dark ink
  (`_Row._draw_glyph_prop`/`_wind_plant`/`_fx`/`_creature` — hexagon/grass-tuft/spark/paw-print) so
  the category still reads without relying on color alone. A Creature row with a facing set also
  draws that facing as its own single-letter label (`_Row._has_facing_label`/`_facing_label_left_x`,
  N/E/S/W) directly beside the badge, visible without hovering; hovering still shows a two-line
  tooltip (name, then `_Row._badge_tooltip` — for Creature, the uppercased facing too, e.g. "Creature
  (N)").

Coordinator (`main/`):
- `AtlasExportCoordinator.run_export` — writes `crisp_edges_atlas_wind.gdshader`/
  `crisp_edges_atlas_single.gdshader` alongside the existing base shader, then calls
  `AssetClassWriter.write` right after the manifest write (everything it needs — `final_entries`,
  `page_dims`, page filenames — is already in scope there). All new write-step error codes fold into
  the run's overall `ok` result the same way the pre-existing shader/manifest/textures writes do.
- `editor_shell.gd._on_fs_render_category_requested`/`_on_render_category_committed` — opens the
  popup seeded from the live doc (if it's the active asset) or a throwaway `materialize()`, and
  persists the commit via the exact same pattern `_on_fs_rename`/`_on_fs_delete`/`_on_fs_duplicate`
  already use: mutate the store directly (or the live doc), then `_mark_dirty()` — the debounced
  flush writes the WHOLE store, so an out-of-band mutation to a non-active asset persists for free.

## 2026-08-20 (2): Manual category tagging replaced the folder convention

The original design above (folder-prefixed virtual paths as the category/family/facing signal) was
replaced the same day it shipped, after the user tried it and found manually typing
`"props/rock_a"`-style names tedious and error-prone. Full cutover, no path fallback:
`AssetClassNaming.category_for_path`/`variant_for_category`/`static_class_name`/`dynamic_family`/
`dynamic_member_key` (and their private path-splitting helpers) were removed outright. 4 stored
`render_category` values (`RENDER_CATEGORY_PROP`/`WIND_PLANT`/`FX`/`CREATURE`) even though Prop and
FX still codegen identically as "static/base" today — kept distinct so a user's FX pick doesn't
silently alias to Prop in the saved data if FX ever gets its own codegen treatment. `creature_facing`
is a fixed N/E/S/W picker, never free text (by explicit user choice — narrower than "any named
variant," but simpler UI). `AssetDocument.FORMAT_VERSION` 44, `AtlasManifest` v6 — see
`documents/asset_document.gd`'s own dated comment block for the full field-by-field rationale.

## Related precedent this feature builds on

- `ATLAS_EXPORT.md` — the packing/writing pipeline this codegen step rides alongside; read it first.
- `PREVIEW_CRISP_EDGES.md` — the SDF baking technique + the original (still-current) MultiMesh-per-
  page consumption recipe this doc's per-asset/per-family recipes are a finer-grained sibling to.
- `ColorEditPopup`/`LayersPanel`'s opacity/color-tag popups — the "anchor at a right-click screen
  position, mutate-then-`_mark_dirty()`" UI idioms `RenderCategoryPopup` and its FileSystemPanel
  wiring reuse.
