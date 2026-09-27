# Generated game-side asset classes — StaticAssets / DynamicAssets

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature). Covers the codegen step Atlas Export now also runs: three ready-to-use
GDScript files, written alongside the atlas pages/manifest/shader this doc's sibling,
`ATLAS_EXPORT.md`, already covers — read that one first for the packing/writing pipeline itself; this
doc only covers what's layered on top of it.

## What it is

2026-08-20: Atlas Export gained a third artifact type beyond atlas pages + `atlas_manifest.json` —
GDScript files written into the same target dir on every export: `static_assets.gd`
(`class_name StaticAssets`), `dynamic_assets.gd` (`class_name DynamicAssets`), `_render_common.gd`
(no `class_name` — see "Why a third, common-only file" below), (2026-08-21) `assets_demo.gd`/
`.tscn`, a generic usage-reference scene — see "Generated demo scene" below — and (2026-08-22)
`visual_assets.gd` (`class_name VisualAssets`), a thin enum facade — see "VisualAssets: enum facade
over StaticAssets/DynamicAssets" below. **Each of the two named
render-class files holds
exactly ONE shared `Renderer` class + ONE shared `Data` class (`extends Resource`, plain fields, no
`@export`) — never one class per asset (collapsed 2026-08-20 (3), see "Codegen collapsed into shared
Renderer/Data classes" below).** A static-batchable asset / creature family is just one
`const NAME := &"unique/path"` StringName constant + one entry in a shared `const _ROWS:
Dictionary[StringName, Dictionary]` lookup table (2026-08-21 (3), see "Identifiers became const
StringName paths" below — replaced an intermediate unscoped-`enum`-+-positional-`Array` shape, itself
replacing an earlier `static var NAME: Data` + `_static_init()` shape); game code calls the shared
`StaticAssets.spawn(StaticAssets.ROCK_A)` / `DynamicAssets.spawn(DynamicAssets.WOLF)` instead of
hand-writing manifest-lookup + MultiMesh-wiring boilerplate per asset. Only two real
`class_name`s are ever registered regardless of library size (hundreds of assets would otherwise mean
hundreds of global class names) — true both before and after the collapse, but the collapse also
means the GENERATED FILE ITSELF no longer grows one duplicated ~35-line class per asset.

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
`preload()` from inside the shared `Renderer` class (in both `static_assets.gd` and
`dynamic_assets.gd` — now just ONE `preload()` site per file instead of one per asset/family, since
2026-08-20 (3)'s collapse) — a preload of a genuinely different file needs neither the global class
table nor any nested-class scoping trick, so it works identically whether the hosting project has
scanned anything yet or not.

## Standing decision

**`StaticAssets.Renderer` (one shared class, not one per asset): grow-only slot array + tombstones +
a free-list, never swap-and-shrink.** `place(xform) -> int` returns a PERMANENT slot index — never
remapped by another instance's `remove()`. This is the correct simple choice specifically because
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

A `Renderer` instance's own atlas UV rect never varies per instance (unlike the page-batching recipe
`PREVIEW_CRISP_EDGES.md` documents, where `INSTANCE_CUSTOM` differs per instance because many
DIFFERENT assets share one draw call) — it's read from the injected `Data.uv` (was a baked `const _UV`
per asset class before the 2026-08-20 (3) collapse) and stamped identically onto every slot.
`_render_common.gd`'s `get_static_material(page, variant)` is a lazy cache keyed by `(page,
"base"|"wind")`, so every `Renderer` instance on the same page/variant shares one `ShaderMaterial` —
safe because the only thing that varies per instance (the UV rect) already travels via
`INSTANCE_CUSTOM`, not a uniform.

**`DynamicAssets.Renderer` (one shared class, not one per family): `MeshInstance2D` + `QuadMesh` + a
per-node `ShaderMaterial.duplicate()`.** A `ShaderMaterial`'s uniforms are global to that one
Resource, so a shared material can't hold a different `atlas_uv_rect` per creature.
`Resource.duplicate()` (default, `subresources = false`) deep-copies just the material's own
`shader_parameter/*` overrides while leaving the referenced `Shader` and page `Texture2D`s shared —
every creature gets an independently-settable UV uniform with zero duplicate texture loads or shader
compiles. `_render_common.gd`'s `get_dynamic_material_template(page)` is a per-page cache of a
TEMPLATE material that's never assigned to a live node directly, only ever `.duplicate()`d from.
`set_facing(name)` swaps which `Data.facings` entry (baked at codegen time from all of that family's
manifest entries, injected into `Renderer._init` — was a per-family `const _FACINGS` before the
collapse) drives the uniform; `Data.default_facing` is the alphabetically-first member key — **open
question, not yet resolved**: a top-down game may prefer defaulting to a south/down-facing member
when present. Revisit once real creature assets exist rather than guessing at a heuristic now.
Sizing/placement is plain inherited `Node2D.position`/`rotation`/`scale` — no wrapper API, matching
how `StaticAssets.Renderer.place()` also bakes size into the caller-supplied `Transform2D`.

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
  `creature_family_from_name` (name-based family derivation, see above) plus `const_case` identifier
  sanitization (SCREAMING_SNAKE_CASE identifiers — a `const` name today, was an `enum` member before
  2026-08-21 (3), a `static var` name before that, PascalCase CLASS names before that; `pascal_case`
  itself was removed with the 2026-08-20 (3) collapse below since there's no per-asset/family class
  left to name). No longer touches `AssetStore`/paths at all.
- `AssetClassWriter` — `build_render_common_source` (unchanged) + `build_static_assets_source`/
  `build_dynamic_assets_source` (pure text builders, directly assertable, each emitting one shared
  `Renderer`/`Data` pair via `_static_data_class`/`_static_renderer_class`/`_dynamic_data_class`/
  `_dynamic_renderer_class`, then one `const NAME := &"path"` StringName constant + one `const _ROWS:
  Dictionary[StringName, Dictionary]` entry per asset/family (2026-08-21 (3), via
  `_static_row_text`/`_dynamic_row_text`) — both now read from `_collect_static_rows`/
  `_collect_dynamic_rows`, see "Generated demo scene" below) +
  `build_demo_scene_source`/`build_demo_scene_tscn` (same "Generated demo scene" section) + a thin
  `write` — same split as `AtlasManifest`. Reads only `Array[AtlasManifest.Entry]` + `page_dims` + filenames;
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
  `content_hash` uses) directly into `list_tree_for_category`'s row dict, for `FileSystemPanel`'s per-row badge —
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

## 2026-08-20 (3): Codegen collapsed into shared Renderer/Data classes

The original one-`class`-per-asset (StaticAssets) / one-`class`-per-family (DynamicAssets) design —
each generated inner class ~25-35 lines, byte-identical except 3-4 baked `const`s — was flagged as
duplicated generated code (a real screenshot of `static_assets.gd`'s repeated `class Rock extends
MultiMeshInstance2D:` boilerplate) and replaced the same day with Godot Resources decoupling data from
logic, at the user's explicit request. Each generated file now holds exactly ONE shared `Renderer`
class (`extends MultiMeshInstance2D`/`Node2D`, all the place/move/remove/clear or set_facing logic,
written once) + ONE shared `Data` class (`extends Resource`, plain `var` fields, deliberately no
`@export` — matches the sibling stronghold project's own existing Resource-based data-blueprint
convention, `bp_gd/bp_plant.gd` et al, confirmed by reading it before choosing this shape). A static
asset / creature family is now just `static var NAME: Data` + one `Data.new(...)` assignment inside a
shared `static func _static_init() -> void:` (Godot 4.4+'s static-constructor hook, available at this
project's 4.7.1 target) — game code calls the shared `StaticAssets.spawn(StaticAssets.ROCK_A) ->
Renderer` / `DynamicAssets.spawn(DynamicAssets.WOLF) -> Renderer`, replacing the old
`StaticAssets.RockA.new()`/`DynamicAssets.Wolf.new()` per-asset-class call.

Per-asset/family identifiers changed from PascalCase class names (`pascal_case`) to SCREAMING_SNAKE
`static var` names (`AssetClassNaming.const_case`, same tokenization, upcased-and-`_`-joined instead
of capitalized-and-concatenated) — collision suffixing (`AssetClassWriter._unique_name`) is otherwise
unchanged, MINUS its brief `ClassDB.class_exists` native-class-collision guard (added earlier the same
session for a real reported bug: an asset named "tree" generating `class Tree extends
MultiMeshInstance2D:`, silently shadowing Godot's own `Tree` control and tripping its "hides a native
class" editor warning) — that guard is now dead weight and was removed, since a `static var` never
triggers that warning; a `test_static_source_name_matching_native_class_name_is_not_suffixed`
regression test locks in the removal (a "tree"-named asset now correctly stays unsuffixed).

Declaration order in generated output is `Data` before `Renderer` in both files (not the reverse) —
`Renderer._init(data: Data)`/`spawn(data: Data) -> Renderer` type-reference the sibling nested class,
and while outer-method-referencing-its-own-nested-classes is the well-established-safe GDScript
direction (the documented broken case, above, is nested-class-reaching-INTO-its-ENCLOSING-class, not
sibling-to-sibling), ordering data first removes even the theoretical risk for zero cost.

`tests/unit/asset_class_writer_test.gd`'s 3 "exercise real MultiMesh/ShaderMaterial semantics" tests
needed a new invocation pattern since there's no more per-asset nested class to pull via
`script.get_script_constant_map()`: `_compiled_instance(src)` compiles the source via the suite's
existing `GDScript.new()`+`source_code`+`reload()` path, then EXPLICITLY calls `._static_init()` on
the resulting instance before returning it — rather than trust Godot's "runs once automatically" static-
constructor timing for this unusual anonymous-script load path (the same path whose lack of real
`class_name` registration is why `_render_common.gd` had to be an independent file in the first
place), the explicit call removes the doubt outright (harmless — every `_static_init()` assignment is
idempotent). Direct member access on the `RefCounted`-typed instance local (`inst.ROCK_A`,
`inst.spawn(...)`) works fine despite the declared static type not knowing those members — confirmed
empirically by the passing suite, the same "duck-type through a script-extended base type" mechanic
the PRE-EXISTING suite already relied on (`rock.place(...)` on a plain `MultiMeshInstance2D`-typed
local).

## 2026-08-21: Generated demo scene

The user first asked for a demo scene showing how game code actually uses `StaticAssets`/
`DynamicAssets` (the project's only runnable scene until then, `stronghold/scenes/crisp_atlas_demo
.gd`, predates this codegen entirely and hand-parses `atlas_manifest.json` purely to prove
draw-call batching — not an example of the real API). A first version was hand-authored directly
into `stronghold/scenes/assets_demo.gd`/`.tscn`, but it hardcoded specific asset names
(`StaticAssets.ROCK`, `DynamicAssets.HUMAN`, ...) that happened to exist in the library at the time —
the user pointed out this should instead be **generated by svg-editor itself**, same as every other
render-class file, so it stays correct as the library changes and produces a valid result even
starting from zero exported assets. The hand-authored version was deleted the same day.

`AssetClassWriter.build_demo_scene_source(entries, page_dims) -> String` / `build_demo_scene_tscn
(demo_script_res_path) -> String` generate `assets_demo.gd`/`.tscn`, written by `write()` alongside
the other 3 files (same `target_dir`, no new `SettingsKeys` entry). The script is fully
self-contained — it builds its own `Camera2D` in `_ready()` rather than depending on any
stronghold-authored file (e.g. the existing `rts_camera_2d.gd` pan/zoom script), so it has zero
coupling to anything outside what svg-editor itself writes.

**Generic by construction, never asset-name-specific.** It scatters `StaticAssets.spawn(...).place()`
copies of EVERY resolved static row and spawns EVERY resolved dynamic row as a child `Node2D`
(`DynamicAssets.spawn(...)`), whatever they happen to be named — then demonstrates `place()`/
`remove()` live via left/right click on the FIRST static row specifically because "first" is the one
selection that stays well-defined regardless of library contents. With zero rows of either kind
(a fresh export, nothing tagged yet) it still compiles and runs, printing a hint instead of
referencing anything — the "correct format for a new export" starting from empty was the explicit
ask.

**Size is baked in as a literal, not read at runtime.** Neither `Data` class exposes an asset's own
pixel size (`shared_quad()` is a unit quad — see the Standing decision above, "size baked into the
caller-supplied Transform2D, no wrapper API"), so *something* has to know it. The hand-authored
version re-parsed `atlas_manifest.json` at runtime purely for this; the generated version doesn't
need to, since the entries are in hand at CODEGEN time: `AssetClassWriter._display_size` is each
entry's frame in cells (manifest v12 `size_cells`) at `DEMO_PX_PER_CELL` = 8 -- one world scale for
every asset (2026-09-26; `rect.size`, used before, holds fewer texels per cell past a 32-cell frame,
so a big asset placed at a smaller scale than a small one) — each
`_scatter_static(...)`/`d<i>.scale = ...` call in the generated source just has the right
`Vector2(w, h)` written straight into it.

**Shared row resolution, not a third independent name-derivation pass.** `build_static_assets_source`
and `build_dynamic_assets_source` each used to loop `entries` and mint collision-suffixed
`const_case` names inline; a third builder needing the SAME names (to correctly emit
`StaticAssets.ROCK_A` / `DynamicAssets.WOLF` references) would have been a third, easy-to-desync copy
of that logic. Both were refactored to call new private helpers instead — `_collect_static_rows`/
`_collect_dynamic_rows(entries, page_dims) -> Array[Dictionary]` — which `build_demo_scene_source`
also calls, so all three generated files are guaranteed to agree on a name (verified by
`asset_class_writer_test.gd`'s `test_demo_scene_names_match_the_real_static_and_dynamic_sources`, a
same-collision-input regression check across all three builders). This was a pure extraction — the
existing `test_static_source_*`/`test_dynamic_source_*` tests needed no changes, same exact output.

**Can't be `reload()`-compiled by this project's own test suite, unlike the other two files.**
`static_assets.gd`/`dynamic_assets.gd` are self-contained (their only external reference is one
`preload()` of a real file, `_render_common.gd`), so `asset_class_writer_test.gd` can
`GDScript.new()+source_code+reload()` them directly to prove they're valid GDScript. `assets_demo.gd`
references `StaticAssets`/`DynamicAssets` as globals that only exist in the *stronghold* project after
a real export — svg-editor's own project never registers those class names, so a standalone compile
attempt fails with an unresolved identifier regardless of correctness — even the zero-entries branch
still declares `var _click_renderer: StaticAssets.Renderer` at the field level (correctly, since
`StaticAssets` always exists as a global class in the real target project regardless of whether it
currently has any entries), so there's no branch of this generator whose output can be
`reload()`-compiled from inside svg-editor's own project. Test coverage for `build_demo_scene_source`
is therefore substring/structural assertions only — the same "can only be verified in the real target
project" boundary this doc already documents for shader sway correctness and MultiMesh transform
readback under the headless dummy driver. Verify a real export's
output by regenerating `stronghold/assets/atlas/assets_demo.gd`/`.tscn` for real and headless-running
it a few frames (`Godot ... --headless --path . --quit-after 60` from inside `stronghold/`) to confirm
no runtime errors against whatever the current real library actually contains.

## 2026-08-21 (2): per-asset identifiers became an enum + row table

From a screenshot of the generated `static_assets.gd`'s `static var TERRAIN: Data` / `static var
ROCK_LARGE: Data` / ... block, the user pointed out every one of these is the same type, and asked for
them to become enum items instead, minimizing the parameters needed to instance one. The call shape
was already right (`StaticAssets.spawn(StaticAssets.ROCK_A)`), but getting there needed TWO generated
declarations per asset — a `static var ROCK_A: Data` plus a `ROCK_A = Data.new(...)` line inside a
shared `static func _static_init() -> void:` — and that `_static_init()` static-constructor mechanism
was the trickiest part of the 2026-08-20 (3) collapse below (its "runs once automatically" timing
isn't trustworthy for an anonymously-compiled script, the reason `asset_class_writer_test.gd`'s
`_compiled_instance` helper used to call it explicitly).

Per-asset/family identifiers are now a plain unscoped `enum { ROCK_A, FERN }` (no enum type name —
just int constants directly on the class) plus a positional `const _ROWS: Array[Dictionary]`, index
`i` holding row `i`'s own asset data:
```gdscript
enum { ROCK_A, FERN }

const _ROWS: Array[Dictionary] = [
	{"page": 0, "variant": "base", "uv": Color(...)},   # ROCK_A
	{"page": 0, "variant": "wind", "uv": Color(...)},   # FERN
]

static func spawn(kind: int) -> Renderer:
	var row: Dictionary = _ROWS[kind]
	return Renderer.new(Data.new(row["page"], row["variant"], row["uv"]))
```
An `Array[Dictionary]` indexed by the enum member's own ordinal, not a `Dictionary[int, Dictionary]`
keyed BY the enum members — deliberately, to avoid relying on "are enum members legal as `const`
dict-literal keys" (untested in this codebase); positional indexing has no such question, since both
the enum and the array are built from the exact same `rows` list in the exact same order
(`_collect_static_rows`/`_collect_dynamic_rows`, added in the "Generated demo scene" section above,
unaffected by this change). The trailing `# NAME` comment on each row is documentation only.

**`Data`/`Renderer` are UNCHANGED — only identifier STORAGE collapsed further, not the logic/data
split itself.** `Data` stays a real `Resource` (the user's own explicit choice earlier in this same
session, matching `bp_gd/bp_plant.gd`'s convention) — `spawn(kind: int)` just builds one on demand
from the looked-up row instead of the caller (or `_static_init()`) having pre-built one. `spawn`'s own
signature is the only thing that changed, from `spawn(data: Data) -> Renderer` to `spawn(kind: int) ->
Renderer` — every existing `StaticAssets.NAME`/`DynamicAssets.NAME` reference (this doc, the demo
generator's own output, real game code already written against the old shape) needed ZERO call-site
changes, since an unscoped enum member and a `static var` are both just plain `ClassName.NAME` access.

**The whole `_static_init()` static-constructor-timing question is gone, not just worked around.**
Every per-asset declaration is now a compile-time `enum`/`const`, available the instant the script
loads — no constructor call needed in ANY context, including `asset_class_writer_test.gd`'s own
`GDScript.new()+reload()` compiles. `_compiled_instance`'s explicit `inst._static_init()` call was
deleted outright (there's nothing left to call); its 3 downstream tests (`place`/`remove`/growth,
facing-swap) needed no other changes — `inst.ROCK_A`/`inst.spawn(...)` duck-type exactly as before,
`ROCK_A` now just resolves to an `int` instead of a pre-built `Data` object. `spawn()`'s body text is
also now unconditional regardless of row count (no more `if rows.is_empty(): append("\tpass")` special
case anywhere in `AssetClassWriter`) — an empty batch is simply `enum {}` / `const _ROWS:
Array[Dictionary] = []`, and `spawn()` would only ever be called with an out-of-range `kind` if game
code passed one that was never a real declared member, which isn't this generator's problem to guard
against (same "trust the caller" boundary the rest of this codebase's generated API already has).

## 2026-08-21 (3): identifiers became const StringName paths

Same day, one more turn: the user asked for the `enum` above to become `const` `StringName`
constants instead, each value "a unique path for each asset" rather than an opaque `int` ordinal.
Confirmed via AskUserQuestion: the path is the asset's own `AtlasManifest.Entry.source_path` — the
stable AssetStore virtual path (e.g. `"props/rock_a"`), already guaranteed unique by the store itself,
so no suffixing is ever needed at the VALUE level (unlike the const_case'd IDENTIFIER, which still can
collide and still gets `_unique_name`-suffixed exactly as before — two different paths, e.g.
`"props/rock-a"` and `"creatures/rock_a"`, can const-case to the same `ROCK_A`). A creature family
(several facing entries merged into one row) has no single real `source_path` of its own, so it uses
its own derived family string instead (e.g. `"wolf"`) — synthetic but still unique, since two
different families never share a derived name (the same `_unique_name` guarantee that already applied
to the family's IDENTIFIER now also covers its path).

```gdscript
const ROCK_A := &"props/rock_a"
const FERN := &"plants/fern"

const _ROWS: Dictionary[StringName, Dictionary] = {
	&"props/rock_a": {"page": 0, "variant": "base", "uv": Color(...)},   # ROCK_A
	&"plants/fern": {"page": 0, "variant": "wind", "uv": Color(...)},   # FERN
}

static func spawn(kind: StringName) -> Renderer:
	var row: Dictionary = _ROWS[kind]
	return Renderer.new(Data.new(row["page"], row["variant"], row["uv"]))
```

`_ROWS`'s own keys are the raw `&"..."` literal again, not a reference to the sibling `const ROCK_A`
symbol — same "don't introduce an untested GDScript const/collection edge case" caution the (2) section
above already applied when it chose a positional `Array` over a `Dictionary` keyed BY enum members; a
const-to-const reference as a dict-literal key is normally unremarkable in GDScript (e.g. `const B :=
A + 1`), but repeating one short literal string costs nothing and removes the question entirely. This
also fully retires the ONE thing the enum design still needed bookkeeping for — row `i` in `_ROWS` had
to correspond to enum member `i`, mitigated only by a non-load-bearing trailing comment; a dict keyed
directly by each asset's own path has no positional dependency left at all (the `# NAME` comment stays,
purely for human readability now).

`Data`/`Renderer` are UNCHANGED again — only the identifier's own type changed (`StringName` instead
of `int`), and `StaticAssets.ROCK_A`/`DynamicAssets.WOLF` call sites (this doc, the demo generator's
own output, real game code) needed zero changes, same as every prior step of this identifier's
evolution — a `const`, an unscoped `enum` member, and a `static var` are all just `ClassName.NAME`
access. `_collect_static_rows`/`_collect_dynamic_rows` each gained a `"path"` key (`e.source_path` for
static rows; the already-computed `raw_family` string for dynamic rows) alongside their existing
`"name"`/`"size"` keys — no new derivation needed for the dynamic side, just stashing a value the loop
already had in hand.

## 2026-08-21 (4): hardcoded strings in the generated output became named StringName constants

Same day, one more turn: the user asked for hardcoded string/StringName VALUES in the GENERATED
`stronghold`-side code (not svg-editor's own source, which already follows this discipline) to become
named `const` StringName constants — the classic "extract a magic string" cleanup, applied to what
`AssetClassWriter` writes into another project rather than to this project's own code.

**Scope: lookups and comparisons, not the literal data table itself.** `_ROWS`'s own per-row
dictionaries (e.g. `{"page": 0, "variant": "base", "uv": Color(...)}`) keep their literal keys AND
values — that's a data table, not a repeated magic string, and (more importantly) making `_ROWS`'s own
`const` initializer reference an external symbol via qualified member access on another preloaded
resource, as a dict KEY or VALUE inside its own top-level `const`, is exactly the kind of untested
GDScript const-folding edge case this generator has deliberately avoided twice already this same day
(enum-member-as-dict-key, const-referencing-sibling-const-as-dict-key) — no reason to risk a third for
zero real benefit. What DID get extracted: every place the generated code reads a literal string to
*look something up* — `row["page"]` in `spawn()`, `first["page"]`/`f["uv"]` in
`DynamicAssets.Renderer`, the `set_shader_parameter("sdf_atlas"/"color_atlas"/"spread_cells"/
"atlas_uv_rect", ...)` names, and the `variant == "wind"` comparison. These all live inside ordinary
function BODIES, not `const` initializers, so referencing a constant there is unambiguously safe —
the same pattern `_Common.shared_quad()`/`_Common.HIDDEN_XFORM` already used before this turn.

`_render_common.gd` gained the shared vocabulary (`KEY_PAGE`/`KEY_VARIANT`/`KEY_UV`/`KEY_FACINGS`/
`KEY_DEFAULT_FACING`/`VARIANT_WIND`/`PARAM_SDF_ATLAS`/`PARAM_COLOR_ATLAS`/`PARAM_SPREAD_CELLS`/
`PARAM_ATLAS_UV_RECT`, all `&"..."` StringName literals, no leading underscore — same public tier as
`HIDDEN_XFORM`, not the file-local `_BASE_SHADER`-style privates) rather than either `static_assets.gd`
or `dynamic_assets.gd` — specifically because `DynamicAssets.Renderer` (a NESTED class) needs several
of them too (`first[KEY_PAGE]`, `f[KEY_UV]`, the 3 `set_shader_parameter` names in `set_facing`), and a
nested class has no lexical access to its own enclosing class's members (the same limitation that put
`shared_quad()`/`HIDDEN_XFORM` there in the first place — see this doc's "Why a third, common-only
file" section above). `_static_renderer_class` needed no changes at all — `Data` is a real typed
`Resource`, so it only ever does `_data.page`/`_data.variant`/`_data.uv` property access, never a
dict-key string literal.

**`spawn()` (outer-class-level code on `StaticAssets`/`DynamicAssets` themselves, not inside
`Renderer`) needed its OWN `const _Common := preload(common_res_path)`** — the copy inside `Renderer`
is scoped to that nested class only; an outer class doesn't automatically see a nested class's own
members either, so both `build_static_assets_source`/`build_dynamic_assets_source` now emit a second,
identically-named `_Common` declaration at the outer level (harmless — nested-class scope and
outer-class scope never collide). `spawn()` bodies became `Data.new(row[_Common.KEY_PAGE],
row[_Common.KEY_VARIANT], row[_Common.KEY_UV])` (static) / `Data.new(row[_Common.KEY_FACINGS],
row[_Common.KEY_DEFAULT_FACING])` (dynamic).

A StringName key subscripting a plain String-keyed `Dictionary` (every `_ROWS` row's own inner dict
was, and still is, written with quoted `"page"`-style String literal keys, not `&"page"`) works
identically to a String key for Dictionary lookup — a documented Godot guarantee (`StringName`'s own
class docs: "for e.g. dictionary lookup, StringName keys behave the same as String keys") —
independently reconfirmed here by the SAME deep runtime tests this whole identifier evolution has
relied on at every step (`test_generated_static_asset_place_remove_reuses_slot`, `..._grows_capacity`,
`test_generated_dynamic_asset_set_facing_updates_own_material_uniform`): they exercise `spawn()` →
`Data.new(...)` → `Renderer._init`/`set_facing` against REAL `MultiMesh`/`ShaderMaterial` objects, so
any mistake in the `_Common.KEY_*`/`PARAM_*` wiring would have surfaced as a real runtime failure, not
just a parse error. `tests/fixtures/dummy_render_common.gd` (the hand-written stand-in this suite uses
for testing `build_static_assets_source`/`build_dynamic_assets_source` in isolation, since a real
export's `common_res_path` points into the GAME project and wouldn't resolve from svg-editor's own
`res://` root) had to gain the same 10 constants to keep working — a real, if small, "keep two files in
sync" cost this design carries going forward, called out directly in that fixture's own doc comment.

**2026-08-21 (5), same day, confirmed by actually trying it**: the user asked whether `_ROWS`'s own
literal data table (still hardcoded `"page"`/`"variant"`/`"uv"` keys and `"base"`/`"wind"` values,
plus repeating each row's own `&"path"` literal a second time right below its sibling `const NAME`)
could also be routed through constants — either the sibling `const NAME` as the dict KEY, or
`_Common.KEY_PAGE`/`_Common.VARIANT_WIND` as the inner keys/values. Tried directly: GDScript's
compiler rejects BOTH with `"Assigned value for constant '_ROWS' isn't a constant expression."` — a
`const` dict-literal initializer can only ever hold actual literals (or expressions the compiler can
fold from literals, like `preload()`), never a reference to a sibling `const` used as a dict key, and
never qualified member access on another preloaded resource (`_Common.KEY_PAGE`) as either a key or a
value. This confirms — rather than just theorizes, as the (4) section above had to — that this file's
own standing caution about "don't introduce an untested GDScript const/collection edge case" was
correct here specifically; `_ROWS`'s own literal data table stays exactly as it was.

**Correction, same day, (6): the (5) conclusion above was half wrong — it conflated two different
things into one combined experiment and blamed both for the single failure.** The user pushed back
(a mockup showing `_ROWS` keyed by bare sibling `const` names like `TERRAIN:`, with `row_page`/
`row_base`/etc. ALSO declared as same-file `const`s and used unqualified, never through a `_Common.`
prefix) and asked directly why that pattern wasn't used everywhere. Re-tested with the two variables
isolated:
- A `const` dict-literal referencing an **already-declared sibling `const` from the SAME file/class**
  as a dict key (`TERRAIN: {...}`) or value (`_VARIANT_WIND`) — **works fine.** This is what (5)'s
  combined test never actually isolated; it was blamed alongside the other failure.
- Qualified member access on **another preloaded resource** (`_Common.KEY_PAGE`) as a dict key or
  value inside a `const` initializer — **still genuinely rejected**, exactly as (5) found
  (`"Assigned value for constant '_ROWS' isn't a constant expression"`). This is a real GDScript
  limitation: constant-folding a qualified property lookup through a `preload()`d resource doesn't
  happen at compile time, only for the resource reference itself.

`_ROWS`'s own literal data table is NOT hardcoded anymore, in either generated file — it went through
the fix once this was isolated. `static_assets.gd`/`dynamic_assets.gd` each gained their OWN
same-file-local `_KEY_PAGE`/`_KEY_VARIANT`/`_KEY_UV`/`_VARIANT_BASE`/`_VARIANT_WIND` (static) /
`_KEY_FACINGS`/`_KEY_DEFAULT_FACING`/`_KEY_PAGE`/`_KEY_UV` (dynamic) constants, and `_ROWS` is keyed by
the bare sibling `const NAME` identifier directly (e.g. `TERRAIN: {_KEY_PAGE: 0, _KEY_VARIANT:
_VARIANT_BASE, _KEY_UV: Color(...)}`) instead of repeating `&"terrain"` as a literal a second time.
The per-facing keys inside a dynamic row (`"n"`/`"e"`/`"s"`/`"w"`) and the `default_facing` VALUE stay
raw literals still — genuine per-row DATA (which facing a member actually is), not a structural key
name, so there's nothing to extract there.

**A real, worthwhile simplification fell out of this too: `spawn()` no longer needs `_Common` at
all.** (4)'s original design gave `spawn()` (outer-class-level code) its own second `const _Common :=
preload(...)` specifically so it could reach `_Common.KEY_PAGE`-style constants for its `_ROWS`
lookups. Once `spawn()` switched to the new same-file-local `_KEY_*` consts, that outer-level
`_Common` preload became pure dead weight and was removed — the nested `Renderer` class keeps its own
copy, unaffected, still needed for `shared_quad()`/`get_static_material()`/etc. `_render_common.gd`
itself shed 3 constants that only existed for the old design (`KEY_VARIANT`/`KEY_FACINGS`/
`KEY_DEFAULT_FACING`) — `KEY_PAGE`/`KEY_UV`/`VARIANT_WIND`/`PARAM_*` stay, since `DynamicAssets
.Renderer` (a genuinely NESTED class, unlike `spawn()`) still has no lexical access to its own
enclosing class's members and still needs the cross-file route for those.

## 2026-08-21 (5): runtime wind-effect control panel in the generated demo scene

The user asked to be able to tune wind-swayed plants' `wind_speed`/`wind_strength`/`wind_phase_scale`
uniforms (`CRISP_EDGE_ATLAS_WIND_SHADER_SRC`, "Three shader variants, one shared fragment" above) while
the game is actually running, not just at shader-compile-time. Since all wind-tagged static assets on
one atlas page already share ONE cached `ShaderMaterial` (`get_static_material(page, "wind")`), there's
no per-instance state to manage — a runtime panel just needs to poke that shared material's uniforms.

`AssetClassWriter.build_demo_scene_source` gained a private `_wind_pages(static_rows) -> Array[int]`
(distinct pages touched by ≥1 wind-variant row, first-encounter order) and, **only when that's
non-empty**, generates a small runtime panel into `assets_demo.gd`: a toggle `Button` ("Wind") + a
`CanvasLayer`-hosted `PanelContainer` of 3 `HSlider`s (Speed `[0,5]`/Strength `[0,0.3]`/Phase Scale
`[0,1]`), each wired to `_set_wind_param(param, value)`, which loops `_WIND_PAGES` calling
`_Common.get_static_material(page, _Common.VARIANT_WIND).set_shader_parameter(param, value)` — a drag
immediately re-sways every currently-placed wind instance on that page, since they all share that one
material object. No dead UI for a library with nothing wind-tagged exported — the whole block (consts,
`_ready()`'s trailing `_build_wind_panel()` call, and the 6 generated functions) is omitted outright
when `_wind_pages` is empty.

`_render_common.gd` gained 3 more shared `PARAM_WIND_SPEED`/`PARAM_WIND_STRENGTH`/
`PARAM_WIND_PHASE_SCALE` StringName constants (same vocabulary as the existing `PARAM_SDF_ATLAS`/etc.
block, 2026-08-21 (4)'s idiom) — the demo script's own `const _Common := preload(common_res_path)` is a
NEW preload just for this feature (`build_demo_scene_source` never needed `_Common` before; `spawn()`
itself dropped its own cross-file `_Common` need at (6) above, unrelated).

Slider default values (`WIND_SPEED_DEFAULT`/`WIND_STRENGTH_DEFAULT`/`WIND_PHASE_SCALE_DEFAULT`, 1.5/
0.08/0.35) live as named consts on `GamePreviewRenderer`, next to the wind shader source, threaded
through `AtlasExportCoordinator.run_export` → `AssetClassWriter.write` → `build_demo_scene_source` and
baked as literal starting slider values. They're a deliberately flagged DUPLICATE of the shader
string's own literal `uniform float wind_speed = 1.5;` defaults, not derived from them — confirmed
(same as the const-folding history throughout this doc) that a `const` initializer can't reference a
sibling const through the `%` string-format operator, so the shader source keeps its own literals and
these are called out via doc comment as needing manual sync on future edits, same "keep two files in
sync" cost `dummy_render_common.gd`'s own header already accepts elsewhere in this feature.

Not headless-testable end-to-end for the same reason the wind shader's own sway direction isn't (see
"Three shader variants, one shared fragment" above, and `build_demo_scene_source`'s own established
"can't be `reload()`-compiled... only substring/structural assertions" boundary) — `tests/unit/
asset_class_writer_test.gd` covers the generated TEXT (panel present/wired when a wind row exists,
absent when none does), not runtime slider-drag behavior; verify that visually against a real export
via the mandated EXE build.

## 2026-08-22: `VisualAssets` — enum facade over StaticAssets/DynamicAssets

The user had hand-drafted `stronghold/assets/atlas/visual_assets.gd` as a wanted-shape stub (4 enums
grouping assets by how they move, each with a `get_*_path()` returning `&""` behind a `# TODO: read
from static_assets.gd`) and asked for Atlas Export's own codegen to generate it for real, so game code
can write `VisualAssets.Static.ROCK_A` — compiler-checked autocomplete/range-checking — instead of a
raw StringName path literal. `AssetClassWriter.build_visual_assets_source(entries) -> String` now
generates it as a 6th artifact, written by `write()` alongside the other 5 (`VISUAL_ASSETS_FILENAME :=
"visual_assets.gd"`), overwriting the hand-drafted stub in place under the same "AUTO-GENERATED... do
not hand-edit" contract every other generated file already has.

**Pure additive facade — `StaticAssets`/`DynamicAssets`'s own StringName-keyed internals are
untouched.** `VisualAssets` has no `preload()` and no reference to either class; it only maps an enum
member to the same StringName path value those classes' own `const NAME := &"path"` declarations
already carry. Game code still calls the real spawn functions itself:
`StaticAssets.spawn(VisualAssets.get_immutable_path(VisualAssets.Static.ROCK_A))` /
`DynamicAssets.spawn(VisualAssets.get_mesh_move_path(VisualAssets.MeshMove.WOLF))`.

**Category mapping — confirmed with the user via AskUserQuestion, one enum per existing
`AssetClassNaming.RENDER_CATEGORY_*` value, no new render_category added:**
- `RENDER_CATEGORY_PROP` → `Static` ("like rocks") — `get_immutable_path`
- `RENDER_CATEGORY_WIND_PLANT` → `ShaderMove` ("like plants, moved by wind") — `get_shader_move_path`
- `RENDER_CATEGORY_CREATURE` → `MeshMove` ("like walking creatures") — `get_mesh_move_path`, one
  member per creature FAMILY (`AssetClassNaming.creature_family_from_name`), not per facing entry —
  same grouping `DynamicAssets` itself uses, so the returned path always matches a real
  `DynamicAssets` const
- `RENDER_CATEGORY_FX` → `Vx` ("like bullets and spells") — `get_vx_path`. This finally gives FX a
  real distinct treatment in generated output — it still codegens identically to Prop inside
  `StaticAssets` itself (`AssetClassNaming.codegen_variant` collapses both to `"base"`), but now reads
  as its own category at the facade layer, so a stronghold dev can't mix up a decorative prop and a
  bullet/spell asset by accident.

**Identifiers kept verbatim from the user's own stub, not normalized to this generator's usual
PascalCase** (`StaticAssets`/`DynamicAssets`) — confirmed with the user: `class_name VisualAssets`,
enum names `Static`/`ShaderMove`/`MeshMove`/`Vx`, getter names `get_immutable_path`/
`get_shader_move_path`/`get_mesh_move_path`/`get_vx_path`, matching the file the user had already
written against.

**`none` is a PERMANENT index-0 sentinel in every enum, even once real rows exist — confirmed with the
user.** A default-constructed `var s: VisualAssets.Static` is `0` in GDScript; keeping `none` pinned to
index 0 means an uninitialized/unset selection reads safely as "nothing" instead of silently aliasing
whatever the first real asset happens to be. Every getter returns `&""` for `none`. An empty category
(nothing of that render_category exported yet) is just `enum { none }` + a 1-element path array —
matches the stub's own pre-export state exactly.

**Path lookup is a positional `Array[StringName]` indexed by the enum's own ordinal, not a
`Dictionary` keyed by enum member** — deliberately, the same caution `_static_row_text`'s own doc
comment already applies elsewhere in this file: an enum member used as a `const` dict-literal key is
an untested GDScript edge case this generator has avoided since the 2026-08-21 (2) entry above (it's
exactly why static/dynamic identifiers moved OFF an unscoped `enum` in the first place, toward the
StringName-`const` shape they have today). Positional-by-ordinal sidesteps the question entirely —
`_STATIC_PATHS[Static.ROCK_A]` is plain array indexing, no const-folding involved — and mirrors that
same 2026-08-21 (2) design (an `enum` + positional `Array`), just index-shifted by 1 for the `none`
sentinel.

**Two new small row-collectors in `AssetClassWriter`, deliberately separate from
`_collect_static_rows`/`_collect_dynamic_rows`** (those merge prop+fx+wind_plant into one "static"
bucket and need uv/page/size for the real `Renderer` data this facade never returns):
`_collect_visual_rows_by_render_category(entries, render_category)` (exact-match filter, used for
Static/ShaderMove/Vx) and `_collect_visual_mesh_move_rows(entries)` (creature family grouping, a
small standalone pass rather than threading `page_dims` through just to reuse
`_collect_dynamic_rows`).

**Fully self-contained, unlike `assets_demo.gd`** — no external class reference at all, so
`tests/unit/asset_class_writer_test.gd` can real `GDScript.new()+source_code+reload()`-compile it and
call its getters directly (same as `static_assets.gd`/`dynamic_assets.gd`), rather than being limited
to substring/structural assertions the way the demo scene's tests are.

## 2026-08-22 (2): lowercase identifiers everywhere + the redundant path array removed

Same day, one more round of user feedback on the `VisualAssets` facade above, once it existed to react
to: (1) enum values/identifiers across ALL the generated scripts should be lowercase, not
SCREAMING_SNAKE_CASE; (2) `VisualAssets`'s per-category `Array[StringName]` path table is redundant —
GDScript's named enums are themselves Dictionary-like at runtime, so the path can be read straight back
off the enum member's own declared name; (3) once that's true, `StaticAssets`/`DynamicAssets` no longer
need their own per-asset `const NAME := &"path"` declarations either — `VisualAssets` can be the only
place a per-asset symbol is declared at all.

**Confirmed the enum-as-Dictionary claim empirically before relying on it** (`--headless --script`
against a throwaway probe script, not assumed): a named GDScript enum `enum Foo { none, rock_a }`
supports `Foo.keys()`, `Foo.values()`, and — the one this design uses — `Foo.find_key(1) == "rock_a"`.
`StringName(Foo.find_key(member))` is therefore a complete, allocation-free replacement for a parallel
lookup array.

**`AssetClassNaming.const_case` renamed to `snake_case` and now lowercases instead of upcasing** — same
sanitization (split on `/`/`_`/`-`/whitespace, drop non-alnum, prefix `_` if the result would start
with a digit or be empty), just `.to_lower()` instead of `.to_upper()`. `"rock_a"` → `"rock_a"` (was
`"ROCK_A"`), `""` → `"_asset"` (was `"_ASSET"`).

**`name` and `path` collapsed into ONE value everywhere — the `snake_case`'d identifier itself IS the
literal StringName `_ROWS` is keyed by now, not a separate real/synthetic store path.**
`_collect_static_rows`/`_collect_dynamic_rows` (in `AssetClassWriter`) no longer carry a `path` field
at all — `AtlasManifest.Entry.source_path` is still read as the collision-suffixing SEED for a static
row's identifier (via `asset_name`, unchanged), but the real AssetStore path string itself (e.g.
"props/rock_a", preserving the folder) is no longer what game code ultimately spawns with; only the
sanitized lowercase identifier is. This is an internal-key semantics change, not a player- or
dev-visible one — the key was always an opaque `_ROWS` lookup value, never shown anywhere, and
uniqueness is still guaranteed (now entirely by `_unique_name`'s collision suffixing, the same
mechanism that already guarded the identifier tier before this change).

**`StaticAssets`/`DynamicAssets` no longer emit per-asset `const NAME := &"path"` declarations at
all** — `build_static_assets_source`/`build_dynamic_assets_source`'s per-row loop that used to emit
those is gone; `_ROWS` is now built directly with a literal `&"name"` StringName as each entry's key
(`_static_row_text`/`_dynamic_row_text`), since there's no more sibling `const` to reference the way
2026-08-21 (6) relied on. `VisualAssets` is now the ONLY place a per-asset/family symbol is declared —
game code gets the StringName by calling e.g. `VisualAssets.get_immutable_path(VisualAssets.Static
.ROCK_A)`, never `StaticAssets.ROCK_A` directly (that symbol no longer exists).

**`VisualAssets`'s two bespoke `_collect_visual_*` row-collectors (2026-08-22, above) were deleted —
`build_visual_assets_source` now reuses `_collect_static_rows`/`_collect_dynamic_rows` directly, the
SAME calls `build_static_assets_source`/`build_dynamic_assets_source` make**, then buckets the
already-computed static rows into Static/ShaderMove/Vx by each row's own (newly-added) raw
`render_category` field. This is more than a simplification — it fixes a real correctness gap the
first design had: `StaticAssets._ROWS` shares ONE collision-suffixing namespace across prop+wind_plant+
fx (they're all "static" underneath), but the original `_collect_visual_rows_by_render_category`
suffixed each of Static/ShaderMove/Vx INDEPENDENTLY, so two same-named assets in different categories
(e.g. a prop "rock" and an fx "rock") could each resolve to the SAME un-suffixed identifier in their
own enum while silently colliding with each other inside `StaticAssets._ROWS` (last-write-wins,
losing one asset's row entirely). Reusing the exact same row list `StaticAssets` itself was built from
makes a `VisualAssets` enum member's name provably identical, by construction, to the real `_ROWS` key
— `test_visual_assets_source_collision_spans_categories_sharing_static_rows` locks this in. MeshMove
has no such risk (creature families are the DynamicAssets category's own single namespace already),
but reuses `_collect_dynamic_rows` the same way for consistency/DRY.

**The redundant `Array[StringName]` per category is gone; each getter is now 2 lines.**
`_visual_category_source` no longer takes an `array_const` param — `get_immutable_path(s: Static) ->
StringName: return StringName(Static.find_key(s))`, and equivalently for the other 3. `none`'s getter
behavior changed as a direct consequence: it used to return `&""` (a hand-written special case in the
array's own index-0 slot); now, with no special-casing at all, `find_key(0)` legitimately returns the
literal string `"none"` itself. A caller that spawns with that StringName hits the exact same
`_ROWS[kind]` KeyError every other invalid `kind` already produces (`spawn()`'s established
"trust the caller" boundary, see the 2026-08-21 (2)/(3) entries above) — no worse than the old `&""`
behavior, which also had no matching `_ROWS` entry and would ALSO have KeyError'd on an actual spawn
attempt.

**`assets_demo.gd`'s generated scatter/spawn calls now route through `VisualAssets` too** — was
`StaticAssets.spawn(StaticAssets.ROCK_A)`/`DynamicAssets.spawn(DynamicAssets.WOLF)`, now
`StaticAssets.spawn(VisualAssets.get_immutable_path(VisualAssets.Static.ROCK_A))` (or the
ShaderMove/Vx equivalent, picked per row via a new small `_visual_ref_for_render_category(render
_category) -> PackedStringArray` returning `[enum_name, getter_name]`) /
`DynamicAssets.spawn(VisualAssets.get_mesh_move_path(VisualAssets.MeshMove.WOLF))` — the demo scene
is meant to be a real usage reference, so it has to reflect the same call shape real game code now
uses.

## 2026-08-23: `spawn_*` convenience methods, trimmed float literals, 128×128 demo grid

User feedback on the generated `assets_demo.gd`: the instantiate-one-asset call was too verbose
(`_scatter_static(VisualAssets.get_immutable_path(VisualAssets.Static.TERRAIN_DIRT), Vector2(256.000000, 256.000000), SCATTER_COUNT, rng)`),
`Vector2`/float literals padded whole numbers with `.000000`, and the demo's world should be a
128×128 grid rather than an arbitrary 1600×1200 pixel canvas.

**`spawn_*` convenience methods, one per `VisualAssets` category, added to `StaticAssets`/
`DynamicAssets` (not to `VisualAssets` itself).** `StaticAssets` gets `spawn_immutable(kind:
VisualAssets.Static)`/`spawn_shader_move(kind: VisualAssets.ShaderMove)`/`spawn_vx(kind:
VisualAssets.Vx)` (it renders all 3 static-ish categories through one shared `_ROWS`/`Renderer`,
but `VisualAssets` splits them into 3 differently-typed enums for naming purposes, so 3 distinctly-
named methods are needed — GDScript has no method overloading); `DynamicAssets` gets just
`spawn_mesh_move(kind: VisualAssets.MeshMove)`. Each is a 1-line
`return spawn(VisualAssets.get_..._path(kind))`, named 1:1 off the getter it wraps via a new
`_spawn_method_name(getter_name)` helper (`get_immutable_path` -> `spawn_immutable`). Considered
putting a `Render()`-style method on `VisualAssets` instead (what the user first asked for by name)
— rejected: `VisualAssets` is deliberately a thin facade with **zero reference** to either render
class (see its own doc comment above), and confirmed with the user to keep it that way; the
convenience instead lives on the classes that already own spawning, which also means the shorter
call works in real game code, not just the generated demo. Net effect: `StaticAssets.spawn(
VisualAssets.get_immutable_path(VisualAssets.Static.ROCK_A))` shrinks to
`StaticAssets.spawn_immutable(VisualAssets.Static.ROCK_A)`.

**`_float_lit` trims trailing zeros/the decimal point instead of always padding to 6 places.** A
whole number (`v == roundf(v)`) emits as a bare int (`256` not `256.000000`); a fractional value
keeps `%.6f` precision but strips trailing zeros (`0.5` not `0.500000`). Applies everywhere a float
gets baked into generated source — `Vector2`/`Color` literals, wind defaults, `spread_cells` — not
just the demo scene.

**The demo scene's world is now a 128×128 grid of 32px cells (4096×4096 total), replacing the old
hardcoded `Vector2(1600, 1200)`.** No tile/cell-size constant exists anywhere else in stronghold
yet — this is scoped to the demo scene only, not a project-wide convention. The generated file
declares `GRID_CELLS`/`CELL_SIZE` and derives `WORLD_SIZE := Vector2(GRID_CELLS, GRID_CELLS) *
CELL_SIZE` itself (not just a baked pixel size), and `_scatter_static`'s random placement snaps to
grid-cell centers (`floor(rng.randf_range(0.0, GRID_CELLS)) * CELL_SIZE + CELL_SIZE * 0.5` per
axis) instead of floating anywhere in `WORLD_SIZE` — confirmed with the user this scatter-snapping
was in scope, the single-instance dynamic-family placement and the camera centering/zoom were not
(both already derive from `WORLD_SIZE` and pick up the new bounds automatically). `_scatter_static`
itself now takes an already-spawned `renderer: StaticAssets.Renderer` instead of a raw `kind:
StringName` — the caller spawns via the new `spawn_*` method and passes the `Renderer` straight in,
since spawning is no longer something `_scatter_static` needs to do itself.

## 2026-08-25: Reverted to Godot's default naming convention

The user asked to drop the ad hoc casing choices from 2026-08-22/2026-08-22 (2) above and go back
to Godot's default style-guide casing for everything this feature generates — this was a pure
identifier-casing revert, not an architecture change (the enum-facade shape, positional/StringName-
keyed `_ROWS` lookups, `spawn_*` convenience methods, the `none` sentinel, and row-collection reuse
are all untouched).

**Both prior customizations reverted, confirmed via AskUserQuestion:**
- The `VisualAssets`-family identifiers kept verbatim from the user's hand-drafted stub ("Identifiers
  kept verbatim..." above) go back to this generator's normal PascalCase: `Visual_asset` →
  `VisualAssets`, `Shader_move` → `ShaderMove`, `Mesh_move` → `MeshMove`. `VX` becomes strict
  PascalCase `Vx` (confirmed with the user rather than kept as an all-caps acronym) — `Static` was
  already PascalCase, unaffected. Getter names (`get_immutable_path` etc.) are functions, already
  snake_case under Godot's default convention, so they don't change.
- `AssetClassNaming.snake_case` (2026-08-22 (2), lowercasing) reverted to its original name and
  behavior, `const_case`, emitting `CONSTANT_CASE` again — Godot's default for consts/enum values.
  This flows through to every per-asset/family `_ROWS` key and `VisualAssets` enum member: `rock_a` →
  `ROCK_A`, `wolf` → `WOLF`, etc. `none` stays a permanent lowercase literal sentinel, unaffected —
  it was never derived from `const_case` in the first place.

Purely mechanical everywhere it touched: the 2 `AssetClassNaming.const_case` call sites in
`_collect_static_rows`/`_collect_dynamic_rows`, the enum-name string literals in
`build_visual_assets_source`/`_visual_ref_for_render_category`, and every generated-source string
referencing `_VisualAssets.Static`/`.ShaderMove`/`.MeshMove`/`.Vx` across
`build_static_assets_source`/`build_dynamic_assets_source`/`build_demo_scene_source`. Tests
(`asset_class_naming_test.gd`, `asset_class_writer_test.gd`, `atlas_export_coordinator_test.gd`,
`tests/fixtures/dummy_visual_assets.gd`) updated to match — same coverage, new expected casing, no
new test cases needed since this changed no behavior beyond spelling.

## 2026-09-07: RimWorld-like camera controls in the generated demo scene

The user asked for `assets_demo.gd`'s camera to support WASD panning, mouse-wheel zooming, and a
free-form drag pan on top of the existing click-to-place/remove demo -- previously the camera was
built once in `_ready()` and never moved again. Same zero-coupling/raw-`Input` constraint as the rest
of this feature (see "Generated demo scene" above): `Input.is_physical_key_pressed`,
`MOUSE_BUTTON_WHEEL_UP`/`_DOWN`, `Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)`, never
`Input.is_action_pressed` -- this generator can't also write custom input actions into the target
project's `project.godot`.

**Camera now lives in a `_camera: Camera2D` field** instead of the old per-call
`get_viewport().get_camera_2d()` in `_unhandled_input` -- `_ready()` is the sole creator of the
scene's one-and-only camera, so a field is simpler and cheaper than a per-frame viewport lookup once
`_process` also needs it for WASD.

**Zoom bounds (`_zoom_min`/`_zoom_max`) are computed in `_ready()` relative to the runtime
fit-to-viewport zoom (`CAMERA_ZOOM_MIN_FACTOR`/`MAX_FACTOR`, 0.5x/6x), not an absolute baked
constant** -- `WORLD_SIZE` is fixed at codegen time but the real viewport isn't, so an absolute
minimum could sit above the actual initial zoom on a small viewport and snap the view on the first
scroll. `_zoom_camera(factor)` also re-centers on `get_global_mouse_position()` before changing zoom,
the usual "zoom toward cursor" feel.

**Drag-pan is bound to the middle mouse button**, since right-click is already the click-demo's
"remove last placed" gesture -- distinct buttons mean the two never compete. No dragging bool field:
`_unhandled_input`'s `InputEventMouseMotion` branch just checks
`Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)` live.

**Camera controls are appended even in the "nothing exported yet" branch**, unlike the click/remove
demo (still gated on `_click_renderer != null`) -- `build_demo_scene_source` builds the merged
`_unhandled_input` body into a local `input_lines` once and appends it, plus a new
`_camera_control_funcs()` helper (mirroring `_wind_panel_funcs()`'s separation), in both the
early-return and normal paths, so a totally empty library still gets a movable, zoomable camera.

Same non-headless-testable boundary as the rest of this feature -- `tests/unit/
asset_class_writer_test.gd` only asserts on the generated TEXT; whether WASD/wheel-zoom/middle-drag
actually feel right is only checked visually via a real export + the mandated EXE build.

## Related precedent this feature builds on

- `ATLAS_EXPORT.md` — the packing/writing pipeline this codegen step rides alongside; read it first.
- `PREVIEW_CRISP_EDGES.md` — the SDF baking technique + the original (still-current) MultiMesh-per-
  page consumption recipe this doc's per-asset/per-family recipes are a finer-grained sibling to.
- `ColorEditPopup`/`LayersPanel`'s opacity/color-tag popups — the "anchor at a right-click screen
  position, mutate-then-`_mark_dirty()`" UI idioms `RenderCategoryPopup` and its FileSystemPanel
  wiring reuse.
