extends "res://tests/framework/node_test_case.gd"
## AssetClassWriter: generated static_assets.gd/dynamic_assets.gd/_render_common.gd source text,
## built from a fake Array[AtlasManifest.Entry] -- no real bake/export needed, matching
## AtlasManifest's own test style (build_* is directly assertable, no disk round-trip). Category/
## facing are passed explicitly through `_entry()`'s trailing params. `_entry()`'s `source_path` param
## (its 2nd) doubles as each row's actual StringName path value now (2026-08-21 (3), see
## AssetClassWriter's own doc comment) -- deliberately distinct from `asset_name` in the collision
## tests below, to prove the identifier can collide (const_case) while the path never does. Creature
## "family" has no param of its own -- it's derived from `asset_name` itself (a trailing "_<facing>"
## suffix stripped, see AssetClassNaming.creature_family_from_name), so `_entry()`'s `asset_name`
## values below are deliberately name-prefixed like "wolf_n"/"wolf_e" wherever a test needs grouping.
##
## Each generated file now holds exactly ONE shared `Renderer`/`Data` pair (not one class per asset/
## family, see AssetClassWriter's own doc comment for the collapse) -- per-asset/family generated
## output is just one `const NAME := &"path"` StringName constant + one entry in a shared
## `const _ROWS: Dictionary[StringName, Dictionary]` (2026-08-21 (3) -- replaced an `enum { ... }` +
## positional `Array[Dictionary]` shape, itself replacing an earlier `static var NAME: Data` +
## `_static_init()` assignment shape; see AssetClassWriter's own doc comment).
## `_DUMMY_COMMON` is a real, hand-written fixture standing in for a real export's generated
## _render_common.gd (which the shared `Renderer` classes preload() by path) -- see its own doc
## comment. `_DUMMY_SHADER`/`_DUMMY_TEXTURE` are real, always-present repo files used only by the
## build_render_common_source tests below, since a real export's res://... paths point into the
## GAME project and wouldn't resolve from svg-editor's own res:// root during tests.

const _DUMMY_SHADER := "res://tests/fixtures/dummy.gdshader"
const _DUMMY_TEXTURE := "res://icon.svg"
const _DUMMY_COMMON := "res://tests/fixtures/dummy_render_common.gd"


func _entry(asset_name: String, source_path: String, page: int, rect: Rect2i,
		render_category: String = "", creature_facing: String = "") -> AtlasManifest.Entry:
	return AtlasManifest.Entry.new(asset_name, source_path, page, rect, 0, render_category, creature_facing)


func _page_dims() -> Array[Vector2i]:
	return [Vector2i(100, 100)]


func _pages(n: int) -> PackedStringArray:
	var out := PackedStringArray()
	for i in n:
		out.append(_DUMMY_TEXTURE)
	return out


## Compiles `src` and returns a fresh instance -- this suite compiles via
## GDScript.new()+source_code+reload() (no real class_name registration happens for a script loaded
## this way, the same reason _render_common.gd had to become an independent preloaded file rather
## than a nested-class-reachable member, see AssetClassWriter's own doc comment). Every per-asset
## declaration is a compile-time `const`, so there's no static-constructor call needed here at all --
## `.new()` alone is enough.
func _compiled_instance(src: String) -> RefCounted:
	var script := GDScript.new()
	script.source_code = src
	assert_eq(script.reload(), OK)
	return script.new()


func test_static_source_has_class_name_and_one_const_per_prop() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "class_name StaticAssets")
	assert_contains(src, "const ROCK_A := &\"rock_a\"")
	assert_contains(src, "ROCK_A: {_KEY_PAGE:")


func test_static_source_names_collide_get_auto_suffixed_but_paths_stay_distinct() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock", "a1", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("rock", "a2", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_WIND_PLANT),
	]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "const ROCK := &\"a1\"")
	assert_contains(src, "const ROCK_2 := &\"a2\"")


## An asset named e.g. "tree" const-cases to "TREE" -- no longer risks shadowing Godot's native `Tree`
## class the way the old per-asset `class Tree extends ...:` codegen briefly did earlier this session,
## since a plain member identifier (a `const`, formerly an `enum` member, formerly a `static var`)
## never triggers the editor's "hides a native class" warning. Locks in that the ClassDB.class_exists
## suffix guard was correctly removed, not just forgotten.
func test_static_source_name_matching_native_class_name_is_not_suffixed() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("tree", "tree", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "const TREE := &\"tree\"")
	assert_false(src.contains("TREE_2"))


func test_static_source_plants_reference_wind_material_others_base() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("fern", "fern", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_WIND_PLANT),
		_entry("rock_a", "rock_a", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
	]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "_KEY_VARIANT: _VARIANT_WIND")
	assert_contains(src, "_KEY_VARIANT: _VARIANT_BASE")


func test_fx_category_also_codegens_as_static_base() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("spark", "spark", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_FX)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "const SPARK := &\"spark\"")
	assert_contains(src, "_KEY_VARIANT: _VARIANT_BASE")


func test_uncategorized_entry_is_skipped_gracefully() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("thing", "thing", 0, Rect2i(0, 0, 10, 10))]
	var static_src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	var dynamic_src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_false(static_src.contains("THING"))
	assert_false(dynamic_src.contains("THING"))


func test_dynamic_source_groups_facings_under_one_family_row() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
		_entry("wolf_e", "wolf_e", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "e"),
	]
	var src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "class_name DynamicAssets")
	assert_contains(src, "const WOLF := &\"wolf\"")
	assert_contains(src, "\"n\": {")
	assert_contains(src, "\"e\": {")
	assert_eq(src.count("WOLF: {_KEY_FACINGS:"), 1)


## Cross-project reference gap: assets_demo.gd's own generated `_click_renderer: StaticAssets.Renderer`
## etc. reference `StaticAssets`/`DynamicAssets` as globals that only exist once a real export writes
## them into the GAME project -- svg-editor's own project never has them, so unlike static_assets.gd/
## dynamic_assets.gd (self-contained modulo one preload() of a real fixture file), this suite can only
## assert on the generated TEXT, never `GDScript.new()+reload()` it (see AssetClassWriter's own top-of-
## file doc comment).
func test_demo_scene_scatters_every_static_row_and_spawns_every_dynamic_family() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("fern", "fern", 0, Rect2i(10, 0, 8, 12), AssetClassNaming.RENDER_CATEGORY_WIND_PLANT),
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 20, 6, 6), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
		_entry("wolf_e", "wolf_e", 0, Rect2i(6, 20, 6, 6), AssetClassNaming.RENDER_CATEGORY_CREATURE, "e"),
	]
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_contains(src, "extends Node2D")
	assert_contains(src, "StaticAssets.ROCK_A")
	assert_contains(src, "StaticAssets.FERN")
	assert_contains(src, "DynamicAssets.WOLF")
	assert_contains(src, "_click_renderer = s0")
	assert_contains(src, "func _scatter_static(kind: StringName,")
	assert_contains(src, "func _unhandled_input(")
	# fern is wind-tagged -- the runtime wind panel must be generated and wired to its own page.
	assert_contains(src, "func _build_wind_panel() -> void:")
	assert_contains(src, "const _WIND_PAGES: Array[int] = [0]")
	assert_contains(src, "_Common.PARAM_WIND_SPEED")
	assert_contains(src, "_Common.PARAM_WIND_STRENGTH")
	assert_contains(src, "_Common.PARAM_WIND_PHASE_SCALE")
	assert_contains(src, "\t_build_wind_panel()")


## No wind-tagged row at all (only a plain Prop) -- the wind panel must be omitted entirely, no dead
## UI for a library with nothing to control.
func test_demo_scene_omits_wind_panel_when_nothing_wind_tagged() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
	]
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_false(src.contains("_build_wind_panel"))
	assert_false(src.contains("_WIND_PAGES"))
	assert_false(src.contains("_Common"))


func test_demo_scene_empty_export_still_parses_and_hints() -> void:
	var entries: Array[AtlasManifest.Entry] = []
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_contains(src, "nothing exported yet")
	assert_false(src.contains("_scatter_static(StaticAssets"))
	assert_false(src.contains("DynamicAssets.spawn("))


func test_demo_scene_names_match_the_real_static_and_dynamic_sources() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock", "a1", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("rock", "a2", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
	]
	var static_src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	var demo_src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_contains(static_src, "const ROCK := &\"a1\"")
	assert_contains(static_src, "const ROCK_2 := &\"a2\"")
	assert_contains(demo_src, "StaticAssets.ROCK,")
	assert_contains(demo_src, "StaticAssets.ROCK_2,")


func test_demo_scene_tscn_references_generated_script_path() -> void:
	var tscn := AssetClassWriter.build_demo_scene_tscn("res://assets/atlas/assets_demo.gd")
	assert_contains(tscn, "[gd_scene format=3]")
	assert_contains(tscn, "res://assets/atlas/assets_demo.gd")


func test_render_common_source_references_all_shader_and_page_paths() -> void:
	var src := AssetClassWriter.build_render_common_source(1.0,
		_DUMMY_SHADER, _DUMMY_SHADER, _DUMMY_SHADER, _pages(2), _pages(2))
	assert_eq(src.count("preload(\"%s\")" % _DUMMY_SHADER), 3)
	assert_eq(src.count("preload(\"%s\")" % _DUMMY_TEXTURE), 4)


## Locks in the shared KEY_PAGE/KEY_UV/VARIANT_WIND/PARAM_* StringName constant vocabulary
## (2026-08-21 (4)/(6)) -- both material-cache functions read shader parameter names and the variant
## check through these instead of raw literals. Only KEY_PAGE/KEY_UV, not KEY_VARIANT/KEY_FACINGS/
## KEY_DEFAULT_FACING, live here -- those moved to same-file-local `_KEY_*` consts on
## StaticAssets/DynamicAssets themselves once `spawn()` turned out not to need the cross-file
## indirection at all (see test_spawn_and_rows_read_through_local_key_constants below).
func test_render_common_source_declares_key_and_param_constants() -> void:
	var src := AssetClassWriter.build_render_common_source(1.0,
		_DUMMY_SHADER, _DUMMY_SHADER, _DUMMY_SHADER, _pages(1), _pages(1))
	assert_contains(src, "const KEY_PAGE := &\"page\"")
	assert_contains(src, "const KEY_UV := &\"uv\"")
	assert_contains(src, "const VARIANT_WIND := &\"wind\"")
	assert_contains(src, "const PARAM_SDF_ATLAS := &\"sdf_atlas\"")
	assert_contains(src, "const PARAM_COLOR_ATLAS := &\"color_atlas\"")
	assert_contains(src, "const PARAM_SPREAD_CELLS := &\"spread_cells\"")
	assert_contains(src, "const PARAM_ATLAS_UV_RECT := &\"atlas_uv_rect\"")
	assert_contains(src, "const PARAM_WIND_SPEED := &\"wind_speed\"")
	assert_contains(src, "const PARAM_WIND_STRENGTH := &\"wind_strength\"")
	assert_contains(src, "const PARAM_WIND_PHASE_SCALE := &\"wind_phase_scale\"")
	assert_contains(src, "variant == VARIANT_WIND")
	assert_contains(src, "set_shader_parameter(PARAM_SDF_ATLAS,")
	assert_eq(src.count("\"sdf_atlas\""), 1, "the literal should appear exactly once -- inside PARAM_SDF_ATLAS's own declaration, never re-hardcoded at a call site")


## Locks in that spawn()'s own body AND `_ROWS`'s own dict-literal keys/values read through
## same-file-local `_KEY_*`/`_VARIANT_*` consts, not raw string literals -- and that there's no more
## outer-class-level `_Common` preload at all (2026-08-21 (6); superseded (4)'s original design, which
## went through `_Common` for this -- turned out unnecessary once it was confirmed a `const`
## dict-literal CAN reference an already-declared sibling `const` from its own file, just not
## qualified member access on ANOTHER preloaded resource -- see GAME_ASSET_CLASSES.md). The nested
## `Renderer` class's own `_Common` copy (needed for `shared_quad()`/`get_static_material()`/etc.,
## unrelated to this) is untouched, so `_Common := preload(...)` legitimately still appears once,
## indented, inside `Renderer` -- just never a second time at the outer class level.
func test_spawn_and_rows_read_through_local_key_constants() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
	]
	var static_src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_eq(static_src.count("const _Common := preload("), 1, "only the nested Renderer's own copy should remain, no outer-class-level one")
	assert_contains(static_src, "const _KEY_PAGE := &\"page\"")
	assert_contains(static_src, "Data.new(row[_KEY_PAGE], row[_KEY_VARIANT], row[_KEY_UV])")
	assert_false(static_src.contains("row[\"page\"]"))
	assert_false(static_src.contains("row[_Common."))

	var dynamic_src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_eq(dynamic_src.count("const _Common := preload("), 1, "only the nested Renderer's own copy should remain, no outer-class-level one")
	assert_contains(dynamic_src, "const _KEY_FACINGS := &\"facings\"")
	assert_contains(dynamic_src, "Data.new(row[_KEY_FACINGS], row[_KEY_DEFAULT_FACING])")
	assert_false(dynamic_src.contains("row[\"facings\"]"))
	assert_false(dynamic_src.contains("row[_Common."))


func test_generated_render_common_source_parses_cleanly() -> void:
	var src := AssetClassWriter.build_render_common_source(1.0,
		_DUMMY_SHADER, _DUMMY_SHADER, _DUMMY_SHADER, _pages(1), _pages(1))
	var script := GDScript.new()
	script.source_code = src
	assert_eq(script.reload(), OK)


func test_generated_static_assets_source_parses_cleanly() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("fern", "fern", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_WIND_PLANT),
	]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	var script := GDScript.new()
	script.source_code = src
	assert_eq(script.reload(), OK)


func test_generated_dynamic_assets_source_parses_cleanly() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
		_entry("wolf_e", "wolf_e", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "e"),
	]
	var src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	var script := GDScript.new()
	script.source_code = src
	assert_eq(script.reload(), OK)


## Locks in the empty-batch shape too -- `const _ROWS: Dictionary[StringName, Dictionary] = {}` (with
## no `const NAME := ...` declarations at all) must still be legal GDScript (spawn()'s own body is
## unconditional text, no "pass" placeholder branch to separately verify).
func test_generated_static_assets_source_parses_cleanly_when_empty() -> void:
	var entries: Array[AtlasManifest.Entry] = []
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "const _ROWS: Dictionary[StringName, Dictionary] = {}")
	var script := GDScript.new()
	script.source_code = src
	assert_eq(script.reload(), OK)


## Deepest check -- exercises the generated free-list logic against real MultiMesh semantics,
## including the instance_count-wipe trap the design has to work around (see
## AssetClassWriter._static_renderer_class's own doc comment on _grow_to). `inst.ROCK_A` is a
## `StringName` (its own real source_path, "rock_a") rather than a pre-built `Data` object or an int
## ordinal, but `spawn()` still takes it positionally, so this call site is unaffected either way.
func test_generated_static_asset_place_remove_reuses_slot() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	var inst := _compiled_instance(src)
	var rock: MultiMeshInstance2D = inst.spawn(inst.ROCK_A)
	_mount(rock)
	var id_a: int = rock.place(Transform2D())
	var id_b: int = rock.place(Transform2D())
	rock.remove(id_a)
	var id_c: int = rock.place(Transform2D())
	assert_eq(id_c, id_a, "tombstoned slot should be reused, not a fresh one")
	assert_ne(id_b, id_a)


## Exercises the doubling-growth path -- more places than the initial capacity of 8, verifying it
## doesn't crash (the real risk: MultiMesh.instance_count wiping the buffer on resize) and that ids
## stay unique across a resize. Deliberately does NOT assert on `get_instance_transform_2d` readback
## across the resize -- confirmed empirically (see this suite's own history) that MultiMesh
## per-instance transform storage doesn't round-trip AT ALL under the headless dummy rendering
## driver, resize or not (a RenderingServer-buffer limitation, not a generated-code bug) -- same
## "verify visually via the EXE build" boundary GAME_ASSET_CLASSES.md already documents for shader
## correctness. `_capacity`/`_live_count` are plain (unenforced-private) script vars, readable via
## `.get()` for a real, in-environment check that growth actually happened.
func test_generated_static_asset_grows_capacity_and_ids_stay_unique() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	var inst := _compiled_instance(src)
	var rock: MultiMeshInstance2D = inst.spawn(inst.ROCK_A)
	_mount(rock)
	var seen_ids: Dictionary[int, bool] = {}
	for i in 21:
		var id: int = rock.place(Transform2D(0.0, Vector2(i, i)))
		assert_false(seen_ids.has(id), "place() should never hand out a live id twice")
		seen_ids[id] = true
	assert_eq(seen_ids.size(), 21)
	assert_true(int(rock.get("_capacity")) >= 21, "capacity must have grown past the initial 8 to hold 21 live instances")


## Exercises DynamicAssets' generated facing-swap against real ShaderMaterial semantics -- the
## per-node .duplicate() must give each instance an independently-settable atlas_uv_rect uniform.
func test_generated_dynamic_asset_set_facing_updates_own_material_uniform() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
		_entry("wolf_e", "wolf_e", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "e"),
	]
	var src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	var inst := _compiled_instance(src)
	var a: Node2D = inst.spawn(inst.WOLF)
	var b: Node2D = inst.spawn(inst.WOLF)
	_mount(a)
	_mount(b)
	# Default facing is "e" (alphabetically first of "e"/"n") -- both start there, so `a` must move to
	# a DIFFERENT facing than `b`'s (untouched) default for this test to mean anything.
	a.set_facing("n")
	var mesh_a: MeshInstance2D = a.get_child(0)
	var mesh_b: MeshInstance2D = b.get_child(0)
	var mat_a: ShaderMaterial = mesh_a.material
	var mat_b: ShaderMaterial = mesh_b.material
	assert_ne(mat_a.get_shader_parameter("atlas_uv_rect"), mat_b.get_shader_parameter("atlas_uv_rect"))


## visual_asset.gd: a thin, fully self-contained enum facade (no preload(), no reference to
## StaticAssets/DynamicAssets) over the 4 render_category values -- prop->Static, wind_plant->
## Shader_move, creature->Mesh_move, fx->VX (see build_visual_asset_source's own doc comment). Being
## self-contained means (unlike assets_demo.gd) this suite can real GDScript.new()+reload()-compile it
## and call its getters directly, same as static_assets.gd/dynamic_assets.gd.
func test_visual_asset_source_has_class_name_and_four_enums() -> void:
	var entries: Array[AtlasManifest.Entry] = []
	var src := AssetClassWriter.build_visual_asset_source(entries)
	assert_contains(src, "class_name Visual_asset")
	assert_contains(src, "enum Static {")
	assert_contains(src, "enum Shader_move {")
	assert_contains(src, "enum Mesh_move {")
	assert_contains(src, "enum VX {")


func test_visual_asset_source_maps_each_render_category_to_its_own_enum() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock_a", "props/rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("fern", "plants/fern", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_WIND_PLANT),
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
		_entry("wolf_e", "wolf_e", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "e"),
		_entry("spark", "fx/spark", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_FX),
	]
	var src := AssetClassWriter.build_visual_asset_source(entries)
	var inst := _compiled_instance(src)
	assert_eq(inst.get_immutable_path(inst.Static.ROCK_A), &"props/rock_a")
	assert_eq(inst.get_shader_move_path(inst.Shader_move.FERN), &"plants/fern")
	assert_eq(inst.get_vx_path(inst.VX.SPARK), &"fx/spark")
	# wolf_n/wolf_e collapse into ONE Mesh_move member, same family grouping DynamicAssets uses.
	assert_eq(inst.get_mesh_move_path(inst.Mesh_move.WOLF), &"wolf")
	assert_false(src.contains("WOLF_N"))
	assert_false(src.contains("WOLF_E"))


## `none` is a PERMANENT index-0 sentinel in every enum, even with real rows present -- a
## default-constructed `var s: Static` is `0` in GDScript, so it must read as "nothing selected"
## rather than aliasing whatever the first real asset happens to be.
func test_visual_asset_source_none_sentinel_returns_empty_path() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "props/rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_visual_asset_source(entries)
	var inst := _compiled_instance(src)
	assert_eq(inst.get_immutable_path(inst.Static.none), &"")
	assert_eq(inst.get_shader_move_path(inst.Shader_move.none), &"")
	assert_eq(inst.get_mesh_move_path(inst.Mesh_move.none), &"")
	assert_eq(inst.get_vx_path(inst.VX.none), &"")


## Empty export -- every enum must still compile with only `none`, and every getter must still return
## a valid (empty) StringName, not crash on an out-of-range array index.
func test_visual_asset_source_empty_export_still_parses_and_returns_empty_paths() -> void:
	var entries: Array[AtlasManifest.Entry] = []
	var src := AssetClassWriter.build_visual_asset_source(entries)
	var inst := _compiled_instance(src)
	assert_eq(inst.get_immutable_path(inst.Static.none), &"")
	assert_eq(inst.get_shader_move_path(inst.Shader_move.none), &"")
	assert_eq(inst.get_mesh_move_path(inst.Mesh_move.none), &"")
	assert_eq(inst.get_vx_path(inst.VX.none), &"")


## Name collisions get auto-suffixed per category, same as StaticAssets/DynamicAssets -- two Prop
## entries both named "rock" must not collide into one enum member.
func test_visual_asset_source_names_collide_get_auto_suffixed() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock", "a1", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("rock", "a2", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
	]
	var src := AssetClassWriter.build_visual_asset_source(entries)
	var inst := _compiled_instance(src)
	assert_eq(inst.get_immutable_path(inst.Static.ROCK), &"a1")
	assert_eq(inst.get_immutable_path(inst.Static.ROCK_2), &"a2")


func test_generated_visual_asset_source_parses_cleanly() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock_a", "props/rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
	]
	var src := AssetClassWriter.build_visual_asset_source(entries)
	var script := GDScript.new()
	script.source_code = src
	assert_eq(script.reload(), OK)
