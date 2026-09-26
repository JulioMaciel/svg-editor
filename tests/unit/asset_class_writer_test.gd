extends "res://tests/framework/node_test_case.gd"
## AssetClassWriter: generated static_assets.gd/dynamic_assets.gd/_render_common.gd/visual_assets.gd
## source text, built from a fake Array[AtlasManifest.Entry] -- no real bake/export needed, matching
## AtlasManifest's own test style (build_* is directly assertable, no disk round-trip). Category/
## facing are passed explicitly through `_entry()`'s trailing params. `_entry()`'s `source_path` param
## (its 2nd) is no longer read by codegen at all (2026-08-22) -- the `_ROWS`/enum-member identifier is
## now derived purely from `asset_name` via `AssetClassNaming.const_case`, CONSTANT_CASE, and IS the
## real StringName key too (no separate "real store path" kept, see AssetClassWriter's own doc comment).
## Creature "family" has no param of its own -- it's derived from `asset_name` itself (a trailing
## "_<facing>" suffix stripped, see AssetClassNaming.creature_family_from_name), so `_entry()`'s
## `asset_name` values below are deliberately name-prefixed like "wolf_n"/"wolf_e" wherever a test
## needs grouping.
##
## Each generated file now holds exactly ONE shared `Renderer`/`Data` pair (not one class per asset/
## family, see AssetClassWriter's own doc comment for the collapse) -- per-asset/family generated
## output is just one entry in a shared `const _ROWS: Dictionary[StringName, Dictionary]`, keyed by a
## literal CONSTANT_CASE StringName (2026-08-22 -- no more per-asset `const NAME := &"path"` declaration
## on StaticAssets/DynamicAssets themselves; that identifier now lives in exactly one place, `VisualAssets`'s
## own enum member name, see AssetClassWriter's own doc comment and GAME_ASSET_CLASSES.md).
## `_DUMMY_COMMON` is a real, hand-written fixture standing in for a real export's generated
## _render_common.gd (which the shared `Renderer` classes preload() by path) -- see its own doc
## comment. `_DUMMY_SHADER`/`_DUMMY_TEXTURE` are real, always-present repo files used only by the
## build_render_common_source tests below, since a real export's res://... paths point into the
## GAME project and wouldn't resolve from svg-editor's own res:// root during tests.

const _DUMMY_SHADER := "res://tests/fixtures/dummy.gdshader"
const _DUMMY_TEXTURE := "res://icon.svg"
const _DUMMY_COMMON := "res://tests/fixtures/dummy_render_common.gd"
const _DUMMY_VISUAL_ASSETS := "res://tests/fixtures/dummy_visual_assets.gd"


func _entry(asset_name: String, source_path: String, page: int, rect: Rect2i,
		render_category: String = "", creature_facing: String = "", variant_index: int = -1,
		tile_period: int = 0, terrain_family: String = "") -> AtlasManifest.Entry:
	return AtlasManifest.Entry.new(asset_name, source_path, page, rect, 0, render_category, creature_facing, variant_index,
		tile_period, terrain_family)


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


func test_static_source_has_class_name_and_one_row_per_prop() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	assert_contains(src, "class_name StaticAssets")
	assert_contains(src, "&\"ROCK_A\": {_KEY_PAGE:")


## Float literals baked into generated source drop the old always-6-decimal padding -- whole
## numbers emit as bare ints, fractional values keep only the digits they need.
func test_float_literals_trim_trailing_zeros() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	# uv = Color(0/100, 0/100, 10/100, 10/100) -- 0 drops to bare int, 0.1 keeps just what it needs.
	assert_contains(src, "_KEY_UV: Color(0, 0, 0.1, 0.1)")


## StaticAssets gets one `spawn_*` convenience method per VisualAssets category it can render
## (prop/wind_plant/fx all share StaticAssets' _ROWS/Renderer, but VisualAssets splits them into 3
## differently-typed enums for naming purposes -- see AssetClassWriter's own top-of-file doc
## comment) -- each just folds `spawn(VisualAssets.get_..._path(kind))` into one call.
func test_static_source_has_spawn_convenience_methods_typed_to_visual_assets() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	assert_contains(src, "static func spawn_immutable(kind: _VisualAssets.Static) -> Renderer:")
	assert_contains(src, "\treturn spawn(_VisualAssets.get_immutable_path(kind))")
	assert_contains(src, "static func spawn_shader_move(kind: _VisualAssets.ShaderMove) -> Renderer:")
	assert_contains(src, "\treturn spawn(_VisualAssets.get_shader_move_path(kind))")
	assert_contains(src, "static func spawn_vx(kind: _VisualAssets.Vx) -> Renderer:")
	assert_contains(src, "\treturn spawn(_VisualAssets.get_vx_path(kind))")


func test_static_source_names_collide_get_auto_suffixed() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock", "a1", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("rock", "a2", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_WIND_PLANT),
	]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	assert_contains(src, "&\"ROCK\": {_KEY_PAGE:")
	assert_contains(src, "&\"ROCK_2\": {_KEY_PAGE:")


func test_static_source_plants_reference_wind_material_others_base() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("fern", "fern", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_WIND_PLANT),
		_entry("rock_a", "rock_a", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
	]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	assert_contains(src, "_KEY_VARIANT: _VARIANT_WIND")
	assert_contains(src, "_KEY_VARIANT: _VARIANT_BASE")


func test_fx_category_also_codegens_as_static_base() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("spark", "spark", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_FX)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	assert_contains(src, "&\"SPARK\": {_KEY_PAGE:")
	assert_contains(src, "_KEY_VARIANT: _VARIANT_BASE")


func test_uncategorized_entry_is_skipped_gracefully() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("thing", "thing", 0, Rect2i(0, 0, 10, 10))]
	var static_src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	var dynamic_src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	assert_false(static_src.contains("thing"))
	assert_false(dynamic_src.contains("thing"))


func test_dynamic_source_groups_facings_under_one_family_row() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
		_entry("wolf_e", "wolf_e", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "e"),
	]
	var src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	assert_contains(src, "class_name DynamicAssets")
	assert_contains(src, "\"n\": [Color(")
	assert_contains(src, "\"e\": [Color(")
	assert_eq(src.count("&\"WOLF\": {_KEY_PAGE: 0, _KEY_FACINGS:"), 1)


## DynamicAssets only ever renders `VisualAssets.MeshMove` rows, so it gets exactly one
## convenience method (unlike StaticAssets' 3) -- folds spawn(VisualAssets.get_mesh_move_path(kind))
## into one call.
func test_dynamic_source_has_spawn_mesh_move_convenience_method() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
	]
	var src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	assert_contains(src, "static func spawn_mesh_move(kind: _VisualAssets.MeshMove) -> Renderer:")
	assert_contains(src, "\treturn spawn(_VisualAssets.get_mesh_move_path(kind))")


## Every source path/rect combo across all N color variants shares one family, all landing on the
## same page -- each facing collapses two variant siblings into ONE `Array[Color]` of 2 uv rects
## (see .claude/docs/CREATURE_COLOR_VARIANTS.md) rather than two separate `_ROWS` entries.
func test_dynamic_source_multiple_variants_produce_array_of_uv_rects_for_one_facing() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("human__v0", "human", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "", 0),
		_entry("human__v1", "human", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "", 1),
	]
	var src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	assert_eq(src.count("&\"HUMAN\": {_KEY_PAGE:"), 1)
	assert_contains(src, "\"default\": [Color(")
	# Isolate the row's own line -- the Renderer body itself legitimately has its own "Color()"
	# occurrences (empty-slot placeholders in _init/_grow_to/_uv_for), unrelated to this row's data.
	var row_line := ""
	for line in src.split("\n"):
		if line.begins_with("\t&\"HUMAN\":"):
			row_line = line
	assert_not_empty(row_line)
	assert_eq(row_line.count("Color("), 2)


## A family's facings/variants must all render from ONE atlas page (a MultiMeshInstance2D binds one
## material for its whole life) -- when packing puts some of a family's images on a different page
## than the rest, the minority is dropped (with a logged warning) rather than attempted, since
## there's no way to render it through the shared material. See
## .claude/docs/CREATURE_COLOR_VARIANTS.md.
func test_dynamic_rows_drop_facing_on_non_dominant_page() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
		_entry("wolf_e", "wolf_e", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "e"),
		_entry("wolf_s", "wolf_s", 1, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "s"),
	]
	var dims: Array[Vector2i] = [Vector2i(100, 100), Vector2i(100, 100)]
	var src := AssetClassWriter.build_dynamic_assets_source(entries, dims, _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	assert_contains(src, "&\"WOLF\": {_KEY_PAGE: 0,")
	assert_contains(src, "\"n\": [Color(")
	assert_contains(src, "\"e\": [Color(")
	assert_false(src.contains("\"s\": ["))


## Cross-project reference gap: assets_demo.gd's own generated `_click_renderer: StaticAssets.Renderer`
## etc. reference `StaticAssets`/`DynamicAssets`/`VisualAssets` as globals that only exist once a real
## export writes them into the GAME project -- svg-editor's own project never has them, so unlike
## static_assets.gd/dynamic_assets.gd/visual_assets.gd (self-contained modulo one preload() of a real
## fixture file), this suite can only assert on the generated TEXT, never `GDScript.new()+reload()` it
## (see AssetClassWriter's own top-of-file doc comment).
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
	assert_contains(src, "StaticAssets.spawn_immutable(VisualAssets.Static.ROCK_A)")
	assert_contains(src, "StaticAssets.spawn_shader_move(VisualAssets.ShaderMove.FERN)")
	assert_contains(src, "DynamicAssets.spawn_mesh_move(VisualAssets.MeshMove.WOLF)")
	assert_contains(src, "_click_renderer = s0")
	assert_contains(src, "func _scatter_static(renderer: StaticAssets.Renderer,")
	assert_contains(src, "func _unhandled_input(")
	# fern is wind-tagged -- the runtime wind panel must be generated and wired to its own page.
	assert_contains(src, "func _build_wind_panel() -> void:")
	assert_contains(src, "const _WIND_PAGES: Array[int] = [0]")
	assert_contains(src, "_Common.PARAM_WIND_SPEED")
	assert_contains(src, "_Common.PARAM_WIND_STRENGTH")
	assert_contains(src, "_Common.PARAM_WIND_PHASE_SCALE")
	assert_contains(src, "\t_build_wind_panel()")
	# DynamicAssets is MultiMesh-batched now (2026-08-22) -- one .place() call per family, not
	# .position=/.scale= on a per-creature node.
	assert_contains(src, "d0.place(Transform2D(0.0,")
	assert_false(src.contains("d0.position ="))
	assert_false(src.contains("d0.scale ="))


## RimWorld-like camera controls (2026-09-07): field/const declarations.
func test_demo_scene_declares_camera_field_and_zoom_consts() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_contains(src, "var _camera: Camera2D")
	assert_contains(src, "const CAMERA_PAN_SPEED := 800")
	assert_contains(src, "const CAMERA_ZOOM_STEP := 1.1")
	assert_contains(src, "const CAMERA_ZOOM_MIN_FACTOR := 0.5")
	assert_contains(src, "const CAMERA_ZOOM_MAX_FACTOR := 6")


## _ready() now stores the camera in the `_camera` field and derives `_zoom_min`/`_zoom_max` from
## the runtime fit-to-viewport zoom -- the old per-call `get_viewport().get_camera_2d()` lookup is
## gone since `_process` also needs the camera every frame for WASD.
func test_demo_scene_ready_stores_camera_in_a_field() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_contains(src, "\t_camera = Camera2D.new()")
	assert_contains(src, "\tvar initial_zoom := minf(viewport_size.x / WORLD_SIZE.x, viewport_size.y / WORLD_SIZE.y)")
	assert_contains(src, "\t_zoom_min = initial_zoom * CAMERA_ZOOM_MIN_FACTOR")
	assert_contains(src, "\t_zoom_max = initial_zoom * CAMERA_ZOOM_MAX_FACTOR")
	assert_false(src.contains("get_viewport().get_camera_2d()"))


## WASD pans every frame via raw physical-key checks (no InputMap action -- this generator never
## touches the target project's project.godot), scaled by the current zoom so screen-space pan
## speed feels constant at any zoom level.
func test_demo_scene_process_pans_with_raw_wasd_keys() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_contains(src, "func _process(delta: float) -> void:")
	assert_contains(src, "Input.is_physical_key_pressed(KEY_A)")
	assert_contains(src, "Input.is_physical_key_pressed(KEY_D)")
	assert_contains(src, "Input.is_physical_key_pressed(KEY_W)")
	assert_contains(src, "Input.is_physical_key_pressed(KEY_S)")
	assert_contains(src, "CAMERA_PAN_SPEED * delta / _camera.zoom")


## No control anywhere in the generated demo goes through Input.is_action_* -- this generator has
## no way to also write custom input actions into the target project's project.godot.
func test_demo_scene_never_uses_input_map_actions() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_false(src.contains("is_action"))


## Mouse wheel zooms (via `_zoom_camera`); a middle-mouse drag pans freely -- right-click stays the
## click-demo's own "remove last placed" gesture, so the two never compete for the same button.
func test_demo_scene_wheel_zooms_and_middle_drag_pans() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_contains(src, "MOUSE_BUTTON_WHEEL_UP")
	assert_contains(src, "_zoom_camera(CAMERA_ZOOM_STEP)")
	assert_contains(src, "MOUSE_BUTTON_WHEEL_DOWN")
	assert_contains(src, "_zoom_camera(1.0 / CAMERA_ZOOM_STEP)")
	assert_contains(src, "Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)")
	assert_contains(src, "_camera.position -= event.relative / _camera.zoom")
	assert_contains(src, "func _zoom_camera(factor: float) -> void:")


## `_zoom_camera` clamps to the `_zoom_min`/`_zoom_max` fields `_ready()` derived and re-centers on
## the mouse's global position before applying the new zoom, so the point under the cursor stays
## put ("zoom toward cursor").
func test_demo_scene_zoom_toward_cursor_keeps_focus_stationary() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_contains(src, "clampf(old_zoom * factor, _zoom_min, _zoom_max)")
	assert_contains(src, "_camera.position = focus + (_camera.position - focus) * (old_zoom / new_zoom)")


## Camera controls must work even with nothing exported yet -- the "nothing exported yet" early
## return must NOT skip _process/_unhandled_input/_zoom_camera, and the click-place guard must stay
## intact (there's no _click_renderer to place with).
func test_demo_scene_camera_controls_present_even_with_nothing_exported() -> void:
	var entries: Array[AtlasManifest.Entry] = []
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_contains(src, "nothing exported yet")
	assert_contains(src, "func _process(delta: float) -> void:")
	assert_contains(src, "func _unhandled_input(")
	assert_contains(src, "func _zoom_camera(factor: float) -> void:")
	assert_contains(src, "MOUSE_BUTTON_WHEEL_UP")
	assert_contains(src, "if _click_renderer == null or not (event is InputEventMouseButton and event.pressed):")


## The existing click-to-place demo now reads the mouse position off the `_camera` field instead of
## a locally re-fetched `get_viewport().get_camera_2d()`.
func test_demo_scene_click_place_still_uses_camera_field_for_mouse_position() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_contains(src, "_placed_ids.append(_click_renderer.place(Transform2D(0.0, _click_size, 0.0, _camera.get_global_mouse_position())))")


## A creature family with baked color variants gets one placed instance PER variant (stacked
## vertically), each with an explicit variant_index -- unlike a plain family (single instance, no
## 3rd arg), so the demo actually shows the feature working instead of always defaulting to variant 0.
func test_demo_scene_shows_one_placed_instance_per_color_variant() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("human__v0", "human", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "", 0),
		_entry("human__v1", "human", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "", 1),
		_entry("human__v2", "human", 0, Rect2i(20, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "", 2),
	]
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_contains(src, "3 baked color variants")
	assert_contains(src, "d0.place(Transform2D(0.0, Vector2(10, 10), 0.0, ")
	assert_eq(src.count("d0.place(Transform2D(0.0,"), 3)
	assert_contains(src, "\"\", 0)")
	assert_contains(src, "\"\", 1)")
	assert_contains(src, "\"\", 2)")


## A plain creature family (no variants) keeps the single-instance `.place()` call unchanged -- no
## 3rd arg, no "baked color variants" comment.
func test_demo_scene_plain_creature_family_keeps_single_instance_place() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
	]
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_false(src.contains("baked color variants"))
	assert_eq(src.count("d0.place(Transform2D(0.0,"), 1)
	# World size (4096,4096) -> family index 0's anchor pos is (200, 2048); no 3rd arg at all.
	assert_contains(src, "\td0.place(Transform2D(0.0, Vector2(10, 10), 0.0, Vector2(200, 2048)))")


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
	assert_false(src.contains("DynamicAssets.spawn_mesh_move("))


## A terrain-only export (no static/dynamic rows at all) must NOT hit the "nothing exported yet"
## early return, and must fill a band with the exported terrain family.
func test_demo_scene_terrain_only_export_fills_a_band() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("grass_a", "grass_a", 0, Rect2i(0, 0, 16, 16), AssetClassNaming.RENDER_CATEGORY_TERRAIN, "", -1, 16, "grass"),
	]
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	# "nothing exported yet" also appears verbatim in this file's own static doc comment (always
	# present regardless of export state), so check the RUNTIME print statement specifically --
	# not just the bare phrase -- to actually prove the early return didn't fire.
	assert_false(src.contains("print(\"AssetsDemo: nothing exported yet"))
	assert_contains(src, "TerrainAssets.spawn_terrain(VisualAssets.Terrain.GRASS)")
	assert_contains(src, ".fill(Rect2i(0 * terrain_band_w, 0, terrain_band_w, GRID_CELLS), CELL_SIZE, SEED)")


## Two exported terrain families must land in non-overlapping side-by-side bands, not both filling
## the same full square (which would just show whichever one drew last).
func test_demo_scene_two_terrain_families_get_separate_bands() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("grass_a", "grass_a", 0, Rect2i(0, 0, 16, 16), AssetClassNaming.RENDER_CATEGORY_TERRAIN, "", -1, 16, "grass"),
		_entry("dirt_a", "dirt_a", 0, Rect2i(16, 0, 16, 16), AssetClassNaming.RENDER_CATEGORY_TERRAIN, "", -1, 16),
	]
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_contains(src, "var terrain_band_w := GRID_CELLS / maxi(1, 2)")
	assert_contains(src, "TerrainAssets.spawn_terrain(VisualAssets.Terrain.GRASS)")
	assert_contains(src, "TerrainAssets.spawn_terrain(VisualAssets.Terrain.DIRT_A)")
	assert_contains(src, ".fill(Rect2i(0 * terrain_band_w, 0, terrain_band_w, GRID_CELLS), CELL_SIZE, SEED)")
	assert_contains(src, ".fill(Rect2i(1 * terrain_band_w, 0, terrain_band_w, GRID_CELLS), CELL_SIZE, SEED)")


## Terrain is the backmost layer -- its fill() calls must appear before the first static-scatter
## line in the generated source (CanvasItem siblings draw in add order at the same z_index).
func test_demo_scene_terrain_is_added_before_static_scatter() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("grass_a", "grass_a", 0, Rect2i(0, 0, 16, 16), AssetClassNaming.RENDER_CATEGORY_TERRAIN, "", -1, 16, "grass"),
		_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
	]
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	var terrain_idx := src.find("TerrainAssets.spawn_terrain(")
	var static_idx := src.find("_scatter_static(StaticAssets")
	assert_true(terrain_idx >= 0)
	assert_true(static_idx >= 0)
	assert_true(terrain_idx < static_idx, "terrain must be added before the static scatter so it draws behind")


func test_demo_scene_names_match_the_real_static_and_dynamic_sources() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock", "a1", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("rock", "a2", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
	]
	var static_src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	var demo_src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_contains(static_src, "&\"ROCK\": {_KEY_PAGE:")
	assert_contains(static_src, "&\"ROCK_2\": {_KEY_PAGE:")
	assert_contains(demo_src, "VisualAssets.Static.ROCK)")
	assert_contains(demo_src, "VisualAssets.Static.ROCK_2)")


## Demo world is a 128x128 grid of 32px cells (4096x4096 total) -- WORLD_SIZE is derived from
## GRID_CELLS/CELL_SIZE in the generated file itself, and the scatter loop's random placement
## snaps to grid-cell centers rather than floating anywhere in WORLD_SIZE.
func test_demo_scene_declares_128_cell_grid_at_32px() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_demo_scene_source(entries, _page_dims(), _DUMMY_COMMON,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	assert_contains(src, "const GRID_CELLS := 128")
	assert_contains(src, "const CELL_SIZE := 32")
	assert_contains(src, "const WORLD_SIZE := Vector2(GRID_CELLS, GRID_CELLS) * CELL_SIZE")
	assert_contains(src, "floor(rng.randf_range(0.0, GRID_CELLS)) * CELL_SIZE + CELL_SIZE * 0.5")


func test_demo_scene_tscn_references_generated_script_path() -> void:
	var tscn := AssetClassWriter.build_demo_scene_tscn("res://assets/atlas/assets_demo.gd")
	assert_contains(tscn, "[gd_scene format=3]")
	assert_contains(tscn, "res://assets/atlas/assets_demo.gd")


func test_render_common_source_references_all_shader_and_page_paths() -> void:
	var src := AssetClassWriter.build_render_common_source(1.0,
		_DUMMY_SHADER, _DUMMY_SHADER, _pages(2), _pages(2))
	assert_eq(src.count("preload(\"%s\")" % _DUMMY_SHADER), 2)
	assert_eq(src.count("preload(\"%s\")" % _DUMMY_TEXTURE), 4)


## Locks in the shared KEY_PAGE/KEY_UV/VARIANT_WIND/PARAM_* StringName constant vocabulary
## (2026-08-21 (4)/(6)) -- both material-cache functions read shader parameter names and the variant
## check through these instead of raw literals. Only KEY_PAGE/KEY_UV, not KEY_VARIANT/KEY_FACINGS/
## KEY_DEFAULT_FACING, live here -- those moved to same-file-local `_KEY_*` consts on
## StaticAssets/DynamicAssets themselves once `spawn()` turned out not to need the cross-file
## indirection at all (see test_spawn_and_rows_read_through_local_key_constants below). No
## `PARAM_ATLAS_UV_RECT`/single-shader material template anymore (2026-08-22) -- DynamicAssets is
## MultiMesh-batched now too and calls `get_static_material` directly, same as StaticAssets.
func test_render_common_source_declares_key_and_param_constants() -> void:
	var src := AssetClassWriter.build_render_common_source(1.0,
		_DUMMY_SHADER, _DUMMY_SHADER, _pages(1), _pages(1))
	assert_contains(src, "const KEY_PAGE := &\"page\"")
	assert_contains(src, "const KEY_UV := &\"uv\"")
	assert_contains(src, "const VARIANT_WIND := &\"wind\"")
	assert_contains(src, "const PARAM_SDF_ATLAS := &\"sdf_atlas\"")
	assert_contains(src, "const PARAM_COLOR_ATLAS := &\"color_atlas\"")
	assert_contains(src, "const PARAM_SPREAD_CELLS := &\"spread_cells\"")
	assert_contains(src, "const PARAM_WIND_SPEED := &\"wind_speed\"")
	assert_contains(src, "const PARAM_WIND_STRENGTH := &\"wind_strength\"")
	assert_contains(src, "const PARAM_WIND_PHASE_SCALE := &\"wind_phase_scale\"")
	assert_false(src.contains("PARAM_ATLAS_UV_RECT"))
	assert_false(src.contains("get_dynamic_material_template"))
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
	var static_src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	assert_eq(static_src.count("const _Common := preload("), 1, "only the nested Renderer's own copy should remain, no outer-class-level one")
	assert_contains(static_src, "const _KEY_PAGE := &\"page\"")
	assert_contains(static_src, "Data.new(row[_KEY_PAGE], row[_KEY_VARIANT], row[_KEY_UV])")
	assert_false(static_src.contains("row[\"page\"]"))
	assert_false(static_src.contains("row[_Common."))

	var dynamic_src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	assert_eq(dynamic_src.count("const _Common := preload("), 1, "only the nested Renderer's own copy should remain, no outer-class-level one")
	assert_contains(dynamic_src, "const _KEY_FACINGS := &\"facings\"")
	assert_contains(dynamic_src, "Data.new(row[_KEY_PAGE], row[_KEY_FACINGS], row[_KEY_DEFAULT_FACING])")
	assert_false(dynamic_src.contains("row[\"facings\"]"))
	assert_false(dynamic_src.contains("row[_Common."))


func test_generated_render_common_source_parses_cleanly() -> void:
	var src := AssetClassWriter.build_render_common_source(1.0,
		_DUMMY_SHADER, _DUMMY_SHADER, _pages(1), _pages(1))
	var script := GDScript.new()
	script.source_code = src
	assert_eq(script.reload(), OK)


func test_generated_static_assets_source_parses_cleanly() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("fern", "fern", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_WIND_PLANT),
	]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	var script := GDScript.new()
	script.source_code = src
	assert_eq(script.reload(), OK)


func test_generated_dynamic_assets_source_parses_cleanly() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
		_entry("wolf_e", "wolf_e", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "e"),
	]
	var src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	var script := GDScript.new()
	script.source_code = src
	assert_eq(script.reload(), OK)


## Locks in the empty-batch shape too -- `const _ROWS: Dictionary[StringName, Dictionary] = {}` (with
## no per-asset row declarations at all) must still be legal GDScript (spawn()'s own body is
## unconditional text, no "pass" placeholder branch to separately verify).
func test_generated_static_assets_source_parses_cleanly_when_empty() -> void:
	var entries: Array[AtlasManifest.Entry] = []
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	assert_contains(src, "const _ROWS: Dictionary[StringName, Dictionary] = {}")
	var script := GDScript.new()
	script.source_code = src
	assert_eq(script.reload(), OK)


## Deepest check -- exercises the generated free-list logic against real MultiMesh semantics,
## including the instance_count-wipe trap the design has to work around (see
## AssetClassWriter._static_renderer_class's own doc comment on _grow_to). `spawn()` is called with a
## bare `&"ROCK_A"` StringName literal directly -- there's no more `inst.ROCK_A` const to read it off
## of (removed 2026-08-22; that identifier now lives only on `VisualAssets`, which this suite doesn't
## need here since the literal value is already known).
func test_generated_static_asset_place_remove_reuses_slot() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	var inst := _compiled_instance(src)
	var rock: MultiMeshInstance2D = inst.spawn(&"ROCK_A")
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
	var src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	var inst := _compiled_instance(src)
	var rock: MultiMeshInstance2D = inst.spawn(&"ROCK_A")
	_mount(rock)
	var seen_ids: Dictionary[int, bool] = {}
	for i in 21:
		var id: int = rock.place(Transform2D(0.0, Vector2(i, i)))
		assert_false(seen_ids.has(id), "place() should never hand out a live id twice")
		seen_ids[id] = true
	assert_eq(seen_ids.size(), 21)
	assert_true(int(rock.get("_capacity")) >= 21, "capacity must have grown past the initial 8 to hold 21 live instances")


## DynamicAssets is MultiMesh-batched now too (2026-08-22, see .claude/docs/CREATURE_COLOR_VARIANTS.md)
## -- exercises the generated free-list logic against real MultiMesh semantics, same style as the
## static side's own test above. Deliberately does NOT assert on get_instance_custom_data readback --
## confirmed empirically (same limitation the static side's own test above already documents for
## get_instance_transform_2d) that MultiMesh per-instance buffer storage doesn't round-trip AT ALL
## under the headless dummy rendering driver, custom_data included -- same "verify visually via the
## EXE build" boundary GAME_ASSET_CLASSES.md already documents for shader correctness.
func test_generated_dynamic_asset_place_set_uv_reuses_slot() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
		_entry("wolf_e", "wolf_e", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "e"),
	]
	var src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	var inst := _compiled_instance(src)
	var wolf: MultiMeshInstance2D = inst.spawn(&"WOLF")
	_mount(wolf)
	var id_n: int = wolf.place(Transform2D(), "n")
	var id_e: int = wolf.place(Transform2D(), "e")
	assert_ne(id_e, id_n)
	wolf.set_uv(id_n, "e")  # exercises the call path -- effect unreadable here, see doc comment above
	wolf.remove(id_n)
	var id_c: int = wolf.place(Transform2D(), "e")
	assert_eq(id_c, id_n, "tombstoned slot should be reused, not a fresh one")


## Same growth/resize risk as the static side's own test (MultiMesh.instance_count wipes the whole
## buffer on any capacity change) -- verifies it doesn't crash and ids stay unique across a resize.
func test_generated_dynamic_asset_grows_capacity_and_ids_stay_unique() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
	]
	var src := AssetClassWriter.build_dynamic_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	var inst := _compiled_instance(src)
	var wolf: MultiMeshInstance2D = inst.spawn(&"WOLF")
	_mount(wolf)
	var seen_ids: Dictionary[int, bool] = {}
	for i in 21:
		var id: int = wolf.place(Transform2D(0.0, Vector2(i, i)), "n")
		assert_false(seen_ids.has(id), "place() should never hand out a live id twice")
		seen_ids[id] = true
	assert_eq(seen_ids.size(), 21)
	assert_true(int(wolf.get("_capacity")) >= 21, "capacity must have grown past the initial 8 to hold 21 live instances")


## visual_assets.gd: a thin, fully self-contained enum facade (no preload(), no reference to
## StaticAssets/DynamicAssets) over the 4 render_category values -- prop->Static, wind_plant->
## ShaderMove, creature->MeshMove, fx->Vx (see build_visual_assets_source's own doc comment). Being
## self-contained means (unlike assets_demo.gd) this suite can real GDScript.new()+reload()-compile it
## and call its getters directly, same as static_assets.gd/dynamic_assets.gd. Enum member names are
## CONSTANT_CASE (Godot's default for enum values -- reverted 2026-08-25 from the lowercase style
## tried 2026-08-22, see GAME_ASSET_CLASSES.md) and each getter reads its path straight back off the
## enum member's own declared name via `EnumType.find_key()` reflection, not a separate parallel array
## -- confirmed empirically (a named GDScript enum is itself Dictionary-like at runtime).
func test_visual_assets_source_has_class_name_and_four_enums() -> void:
	var entries: Array[AtlasManifest.Entry] = []
	var src := AssetClassWriter.build_visual_assets_source(entries, _page_dims())
	assert_contains(src, "class_name VisualAssets")
	assert_contains(src, "enum Static {")
	assert_contains(src, "enum ShaderMove {")
	assert_contains(src, "enum MeshMove {")
	assert_contains(src, "enum Vx {")


func test_visual_assets_source_maps_each_render_category_to_its_own_enum() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock_a", "props/rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("fern", "plants/fern", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_WIND_PLANT),
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
		_entry("wolf_e", "wolf_e", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "e"),
		_entry("spark", "fx/spark", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_FX),
	]
	var src := AssetClassWriter.build_visual_assets_source(entries, _page_dims())
	var inst := _compiled_instance(src)
	# The real store path ("props/rock_a" etc) is no longer what's returned -- codegen never reads
	# source_path at all now, only asset_name (see this file's own top-of-file doc comment).
	assert_eq(inst.get_immutable_path(inst.Static.ROCK_A), &"ROCK_A")
	assert_eq(inst.get_shader_move_path(inst.ShaderMove.FERN), &"FERN")
	assert_eq(inst.get_vx_path(inst.Vx.SPARK), &"SPARK")
	# wolf_n/wolf_e collapse into ONE MeshMove member, same family grouping DynamicAssets uses.
	assert_eq(inst.get_mesh_move_path(inst.MeshMove.WOLF), &"WOLF")
	assert_false(src.contains("wolf_n"))
	assert_false(src.contains("wolf_e"))


## `none` is a PERMANENT index-0 sentinel in every enum, even with real rows present -- a
## default-constructed `var s: Static` is `0` in GDScript, so it must read as "nothing selected"
## rather than aliasing whatever the first real asset happens to be. The getter has no special case for
## it, though -- `find_key(0)` legitimately returns the literal member name "none" itself, same "trust
## the caller" boundary spawn() already has for an unknown kind (see build_visual_assets_source's own
## doc comment).
func test_visual_assets_source_none_sentinel_returns_its_own_literal_name() -> void:
	var entries: Array[AtlasManifest.Entry] = [_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP)]
	var src := AssetClassWriter.build_visual_assets_source(entries, _page_dims())
	var inst := _compiled_instance(src)
	assert_eq(inst.get_immutable_path(inst.Static.none), &"none")
	assert_eq(inst.get_shader_move_path(inst.ShaderMove.none), &"none")
	assert_eq(inst.get_mesh_move_path(inst.MeshMove.none), &"none")
	assert_eq(inst.get_vx_path(inst.Vx.none), &"none")


## Empty export -- every enum must still compile with only `none`, and every getter must still return
## without crashing (no array to index out-of-range on anymore -- `find_key` reflection has no such
## failure mode at all).
func test_visual_assets_source_empty_export_still_parses_and_getters_still_work() -> void:
	var entries: Array[AtlasManifest.Entry] = []
	var src := AssetClassWriter.build_visual_assets_source(entries, _page_dims())
	var inst := _compiled_instance(src)
	assert_eq(inst.get_immutable_path(inst.Static.none), &"none")
	assert_eq(inst.get_shader_move_path(inst.ShaderMove.none), &"none")
	assert_eq(inst.get_mesh_move_path(inst.MeshMove.none), &"none")
	assert_eq(inst.get_vx_path(inst.Vx.none), &"none")


## Name collisions get auto-suffixed per category, same as StaticAssets/DynamicAssets -- two Prop
## entries both named "rock" must not collide into one enum member.
func test_visual_assets_source_names_collide_get_auto_suffixed() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock", "a1", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("rock", "a2", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
	]
	var src := AssetClassWriter.build_visual_assets_source(entries, _page_dims())
	var inst := _compiled_instance(src)
	assert_eq(inst.get_immutable_path(inst.Static.ROCK), &"ROCK")
	assert_eq(inst.get_immutable_path(inst.Static.ROCK_2), &"ROCK_2")


## Two DIFFERENT static-ish categories (prop and fx) both containing an asset named "rock" must still
## suffix against EACH OTHER, not just within their own `VisualAssets` enum -- because both ultimately
## share ONE `StaticAssets._ROWS` namespace (prop+wind_plant+fx are all "static" underneath). Locks in
## that build_visual_assets_source reuses `_collect_static_rows`'s own single collision pass instead of
## suffixing each of Static/ShaderMove/Vx independently (which would let two different categories both
## resolve to the same un-suffixed "ROCK" and silently collide in StaticAssets._ROWS).
func test_visual_assets_source_collision_spans_categories_sharing_static_rows() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock", "a1", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("rock", "a2", 0, Rect2i(10, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_FX),
	]
	var static_src := AssetClassWriter.build_static_assets_source(entries, _page_dims(), _DUMMY_COMMON, _DUMMY_VISUAL_ASSETS)
	var visual_src := AssetClassWriter.build_visual_assets_source(entries, _page_dims())
	assert_contains(static_src, "&\"ROCK\": {_KEY_PAGE:")
	assert_contains(static_src, "&\"ROCK_2\": {_KEY_PAGE:")
	var inst := _compiled_instance(visual_src)
	assert_eq(inst.get_immutable_path(inst.Static.ROCK), &"ROCK")
	assert_eq(inst.get_vx_path(inst.Vx.ROCK_2), &"ROCK_2")


func test_generated_visual_assets_source_parses_cleanly() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		_entry("rock_a", "rock_a", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_PROP),
		_entry("wolf_n", "wolf_n", 0, Rect2i(0, 0, 10, 10), AssetClassNaming.RENDER_CATEGORY_CREATURE, "n"),
	]
	var src := AssetClassWriter.build_visual_assets_source(entries, _page_dims())
	var script := GDScript.new()
	script.source_code = src
	assert_eq(script.reload(), OK)


## Placement sizes come from each asset's frame in cells, so two assets whose rects hold different
## texels per cell still share one world scale; an entry without a frame keeps its rect's size.
func test_display_size_is_the_frame_in_cells_at_one_scale() -> void:
	var big := AtlasManifest.Entry.new("tree", "tree", 0, Rect2i(0, 0, 256, 256), 0, "prop", "", -1, 0, "",
		Vector2i(64, 64))
	var small := AtlasManifest.Entry.new("bush", "bush", 0, Rect2i(0, 0, 256, 256), 0, "prop", "", -1, 0, "",
		Vector2i(32, 32))
	assert_eq(AssetClassWriter._display_size(big), Vector2(64, 64) * AssetClassWriter.DEMO_PX_PER_CELL)
	assert_eq(AssetClassWriter._display_size(small), Vector2(32, 32) * AssetClassWriter.DEMO_PX_PER_CELL)
	var legacy := AtlasManifest.Entry.new("rock", "rock", 0, Rect2i(0, 0, 48, 40), 0)
	assert_eq(AssetClassWriter._display_size(legacy), Vector2(48, 40))
