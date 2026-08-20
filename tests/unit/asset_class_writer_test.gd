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
## `_DUMMY_COMMON` is a real, hand-written fixture standing in for a real export's generated
## _render_common.gd (which the static/dynamic builders preload() by path) -- see its own doc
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


func test_static_source_has_class_name_and_one_inner_class_per_prop() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "class_name StaticAssets")
	assert_contains(src, "class RockA extends MultiMeshInstance2D:")


func test_static_source_names_collide_get_auto_suffixed() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock", "a1", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("rock", "a2", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_WIND_PLANT),
	]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "class Rock extends MultiMeshInstance2D:")
	assert_contains(src, "class Rock_2 extends MultiMeshInstance2D:")


## An asset named e.g. "tree" pascal-cases to "Tree", a real Godot engine class (Control) -- an inner
## `class Tree extends ...:` compiles but shadows it and triggers the editor's own "hides a native
## class" warning, so it must get auto-suffixed the same as a real name collision would.
func test_static_source_name_colliding_with_native_class_gets_suffixed() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("tree", "tree", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_false(src.contains("class Tree extends MultiMeshInstance2D:"))
	assert_contains(src, "class Tree_2 extends MultiMeshInstance2D:")


func test_static_source_plants_reference_wind_material_others_base() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("fern", "fern", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_WIND_PLANT),
		_entry("rock_a", "rock_a", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
	]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "const _VARIANT := \"wind\"")
	assert_contains(src, "const _VARIANT := \"base\"")


func test_fx_category_also_codegens_as_static_base() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("spark", "spark", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_FX)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "class Spark extends MultiMeshInstance2D:")
	assert_contains(src, "const _VARIANT := \"base\"")


func test_uncategorized_entry_is_skipped_gracefully() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("thing", "thing", 0, Rect2i(0, 0, 10, 10))]
	var static_src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	var dynamic_src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_false(static_src.contains("class Thing"))
	assert_false(dynamic_src.contains("class Thing"))


func test_dynamic_source_groups_facings_under_one_family_class() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
		_entry("wolf_e", "wolf_e", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "e"),
	]
	var src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	assert_contains(src, "class_name DynamicAssets")
	assert_contains(src, "class Wolf extends Node2D:")
	assert_contains(src, "\"n\": {")
	assert_contains(src, "\"e\": {")
	assert_eq(src.count("class Wolf extends Node2D:"), 1)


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
## AssetClassWriter._static_inner_class's own doc comment on _grow_to).
func test_generated_static_asset_place_remove_reuses_slot() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON)
	var script := GDScript.new()
	script.source_code = src
	assert_eq(script.reload(), OK)
	var consts := script.get_script_constant_map()
	var rock_a_class: GDScript = consts["RockA"]
	var rock: MultiMeshInstance2D = rock_a_class.new()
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
	var script := GDScript.new()
	script.source_code = src
	assert_eq(script.reload(), OK)
	var consts := script.get_script_constant_map()
	var rock_a_class: GDScript = consts["RockA"]
	var rock: MultiMeshInstance2D = rock_a_class.new()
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
	var script := GDScript.new()
	script.source_code = src
	assert_eq(script.reload(), OK)
	var consts := script.get_script_constant_map()
	var wolf_class: GDScript = consts["Wolf"]
	var a: Node2D = wolf_class.new()
	var b: Node2D = wolf_class.new()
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
