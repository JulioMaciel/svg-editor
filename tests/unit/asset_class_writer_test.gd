extends "res://tests/framework/node_test_case.gd"
## AssetClassWriter: generated static_assets.gd/dynamic_assets.gd/_render_common.gd source text,
## built from a fake Array[AtlasManifest.Entry] -- no real bake/export needed, matching
## AtlasManifest's own test style (build_* is directly assertable, no disk round-trip). Category/
## facing are passed explicitly through `_entry()`'s trailing params (never encoded in
## `source_path`, which is just an opaque store key now -- see AssetClassNaming/AssetClassWriter's
## own doc comments for the cutover away from the old folder-path convention). Creature "family" has
## no param of its own -- it's derived from `asset_name` itself (a trailing "_<facing>" suffix
## stripped, see AssetClassNaming.creature_family_from_name), so `_entry()`'s `asset_name` values
## below are deliberately name-prefixed like "wolf_n"/"wolf_e" wherever a test needs grouping.
##
## Each generated file now holds exactly ONE shared `Renderer`/`Data` pair (not one class per asset/
## family, see AssetClassWriter's own doc comment for the collapse) -- per-asset/family generated
## output is just a `static var NAME: Data` declaration + an assignment inside `_static_init()`.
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


## Compiles `src` and returns a fresh instance, then explicitly re-runs _static_init() -- this suite
## compiles via GDScript.new()+source_code+reload() (no real class_name registration happens for a
## script loaded this way, the same reason _render_common.gd had to become an independent preloaded
## file rather than a nested-class-reachable member, see AssetClassWriter's own doc comment), so
## rather than trust Godot 4.4+'s "static constructor runs once automatically" timing for this
## unusual load path, call it explicitly -- harmless since every static var assignment inside is
## idempotent (a second call just reassigns the same values).
func _compiled_instance(src: String) -> RefCounted:
	var script := GDScript.new()
	script.source_code = src
	assert_eq(script.reload(), OK)
	var inst: RefCounted = script.new()
	inst._static_init()
	return inst


func test_static_source_has_class_name_and_one_static_var_per_prop() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "class_name StaticAssets")
	assert_contains(src, "static var ROCK_A: Data")


func test_static_source_names_collide_get_auto_suffixed() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock", "a1", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("rock", "a2", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_WIND_PLANT),
	]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "static var ROCK: Data")
	assert_contains(src, "static var ROCK_2: Data")


## An asset named e.g. "tree" const-cases to "TREE" -- no longer risks shadowing Godot's native `Tree`
## class the way the old per-asset `class Tree extends ...:` codegen briefly did earlier this session,
## since a `static var` identifier never triggers the editor's "hides a native class" warning. Locks
## in that the ClassDB.class_exists suffix guard was correctly removed, not just forgotten.
func test_static_source_name_matching_native_class_name_is_not_suffixed() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("tree", "tree", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "static var TREE: Data")
	assert_false(src.contains("TREE_2"))


func test_static_source_plants_reference_wind_material_others_base() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("fern", "fern", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_WIND_PLANT),
		_entry("rock_a", "rock_a", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
	]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "Data.new(0, \"wind\", ")
	assert_contains(src, "Data.new(0, \"base\", ")


func test_fx_category_also_codegens_as_static_base() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("spark", "spark", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_FX)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "static var SPARK: Data")
	assert_contains(src, "Data.new(0, \"base\", ")


func test_uncategorized_entry_is_skipped_gracefully() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("thing", "thing", 0, Rect2i(0, 0, 10, 10))]
	var static_src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	var dynamic_src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_false(static_src.contains("THING"))
	assert_false(dynamic_src.contains("THING"))


func test_dynamic_source_groups_facings_under_one_family_data_constant() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
		_entry("wolf_e", "wolf_e", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "e"),
	]
	var src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "class_name DynamicAssets")
	assert_contains(src, "static var WOLF: Data")
	assert_contains(src, "\"n\": {")
	assert_contains(src, "\"e\": {")
	assert_eq(src.count("static var WOLF: Data"), 1)


## Cross-project reference gap: assets_demo.gd's own generated `_click_renderer: StaticAssets.Renderer`
## etc. reference `StaticAssets`/`DynamicAssets` as globals that only exist once a real export writes
## them into the GAME project -- svg-editor's own project never has them, so unlike static_assets.gd/
## dynamic_assets.gd (self-contained modulo one preload() of a real fixture file), this suite can only
## assert on the generated TEXT, never `GDScript.new()+reload()` it (see AssetClassWriter's own top-of-
## file doc comment) -- except the empty-entries branch below, which references neither class at all.
func test_demo_scene_scatters_every_static_row_and_spawns_every_dynamic_family() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("fern", "fern", 0, Rect2i(10, 0, 8, 12), AssetClassNaming.RENDER_CATEGORY_WIND_PLANT),
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 20, 6, 6), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
		_entry("wolf_e", "wolf_e", 0, Rect2i(6, 20, 6, 6), AssetClassNaming.RENDER_CATEGORY_CREATURE, "e"),
	]
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims())
	assert_contains(src, "extends Node2D")
	assert_contains(src, "StaticAssets.ROCK_A")
	assert_contains(src, "StaticAssets.FERN")
	assert_contains(src, "DynamicAssets.WOLF")
	assert_contains(src, "_click_renderer = s0")
	assert_contains(src, "func _scatter_static(")
	assert_contains(src, "func _unhandled_input(")


## NOT reload()-compiled here -- even with zero entries the generated source still declares
## `var _click_renderer: StaticAssets.Renderer` (correctly typed, since `StaticAssets` always exists
## as a global class in the real target project regardless of whether it currently has any entries)
## -- svg-editor's own project just never registers that class, so this hits the same cross-project
## reference gap as every other demo-scene test (see this suite's own top-of-file doc comment).
func test_demo_scene_empty_export_still_parses_and_hints() -> void:
	var entries: Array[AtlasManifest.Entry] = []
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims())
	assert_contains(src, "nothing exported yet")
	assert_false(src.contains("_scatter_static(StaticAssets"))
	assert_false(src.contains("DynamicAssets.spawn("))


func test_demo_scene_names_match_the_real_static_and_dynamic_sources() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock", "a1", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("rock", "a2", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
	]
	var static_src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	var demo_src := AssetClassWriter.build_demo_scene_source(entries, _page_dims())
	assert_contains(static_src, "static var ROCK: Data")
	assert_contains(static_src, "static var ROCK_2: Data")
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


## Deepest check -- exercises the generated free-list logic against real MultiMesh semantics,
## including the instance_count-wipe trap the design has to work around (see
## AssetClassWriter._static_renderer_class's own doc comment on _grow_to).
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
