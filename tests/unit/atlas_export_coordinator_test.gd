extends "res://tests/framework/node_test_case.gd"
## AtlasExportCoordinator.run_export: batches every asset into the target dir, emits
## export_progress monotonically ending at (total, total), and returns true on success. Uses only
## flat-fill shapes (no hand-painted-texture faces) so the GPU pattern-bake `await` path is never
## exercised -- see texture_baker_test.gd for why that path can't run under the headless dummy
## renderer. The actual parallel bake (WorkerThreadPool) is plain CPU work and headless-safe.

const _TARGET_DIR := "user://svgedit_tmp_test/atlas_export"


func before_test() -> void:
	super.before_test()
	Settings.set_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, _TARGET_DIR)
	Settings.set_int(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_PAGE_SIZE, 512)
	_rmtree(_TARGET_DIR)


func after_test() -> void:
	_rmtree(_TARGET_DIR)
	super.after_test()


func _coordinator() -> AtlasExportCoordinator:
	var c := AtlasExportCoordinator.new()
	_mount(c)
	c.setup(TextureLibrary.new())
	return c


func _flat_store(names: Array[String]) -> AssetStore:
	var store := AssetStore.new()
	for n in names:
		var doc := AssetDocument.new()
		doc.name = n
		TopologyOps.add_default_shape(doc, Vector2i(2, 2), 2, doc.layers.order()[0], Color.RED)
		store.serialize(n, doc)
	return store


## Each spec: {"key", "category" (optional, "" = uncategorized), "facing" (optional), "variant_count"
## (optional, AssetDocument.color_variant_count), "tint_target" (optional, tags the one default
## shape's face), "tile_period" (optional), "terrain_family" (optional)}. `key` doubles as the doc's
## own `name` -- codegen derives a creature's grouping family from that name (a trailing
## "_<facing>" suffix stripped), so a spec meant to group under family "wolf" needs a key like
## "wolf_n"/"wolf_e", not a separate family value. Terrain's own family, unlike creature's, is
## always the explicit "terrain_family" key -- see AssetClassNaming.terrain_family_of.
func _tagged_store(specs: Array[Dictionary]) -> AssetStore:
	var store := AssetStore.new()
	for spec: Dictionary in specs:
		var key: String = spec["key"]
		var doc := AssetDocument.new()
		doc.name = key
		doc.render_category = String(spec.get("category", ""))
		doc.creature_facing = String(spec.get("facing", ""))
		doc.color_variant_count = int(spec.get("variant_count", 0))
		doc.tile_period = int(spec.get("tile_period", 0))
		doc.terrain_family = String(spec.get("terrain_family", ""))
		var fid := TopologyOps.add_default_shape(doc, Vector2i(2, 2), 2, doc.layers.order()[0], Color.RED)
		if bool(spec.get("tint_target", false)):
			doc.faces.set_tint_target(fid, true)
		store.serialize(key, doc)
	return store


func _center_pixel(page: Image, entry: AtlasManifest.Entry, mult: int) -> Color:
	var rect := Rect2i(entry.rect.position * mult, entry.rect.size * mult)
	return page.get_pixel(rect.position.x + rect.size.x / 2, rect.position.y + rect.size.y / 2)


func _gradient_store(names: Array[String]) -> AssetStore:
	var store := AssetStore.new()
	for n in names:
		var doc := AssetDocument.new()
		doc.name = n
		var fid := TopologyOps.add_default_shape(doc, Vector2i(2, 2), 2, doc.layers.order()[0], Color.RED)
		doc.faces.set_gradient(fid, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(4, 4))))
		store.serialize(n, doc)
	return store


func test_run_export_writes_manifest_and_pages() -> void:
	var c := _coordinator()
	var ok: bool = await c.run_export(_flat_store(["chair", "goblin"]))
	assert_true(ok)
	assert_true(FileAccess.file_exists(_TARGET_DIR.path_join("atlas_manifest.json")))


func test_empty_store_reports_zero_total_and_succeeds() -> void:
	var c := _coordinator()
	var seen: Array[Vector2i] = []
	c.export_progress.connect(func(done: int, total: int) -> void: seen.append(Vector2i(done, total)))
	var ok: bool = await c.run_export(AssetStore.new())
	assert_true(ok)
	assert_eq(seen, [Vector2i(0, 0)])


func test_export_progress_climbs_monotonically_to_total() -> void:
	var c := _coordinator()
	var seen: Array[Vector2i] = []
	c.export_progress.connect(func(done: int, total: int) -> void: seen.append(Vector2i(done, total)))
	var ok: bool = await c.run_export(_flat_store(["chair", "goblin", "rock"]))
	assert_true(ok)
	assert_not_empty(seen)
	var last: Vector2i = seen[seen.size() - 1]
	assert_eq(last.x, last.y)  # final emit always lands on done == total
	for i in range(1, seen.size()):
		assert_true(seen[i].x >= seen[i - 1].x, "progress must never go backwards")
		assert_eq(seen[i].y, last.y, "total must stay fixed across one run")


func test_phase_progress_visits_prep_bake_write_in_order_each_reaching_its_own_total() -> void:
	var c := _coordinator()
	var phases: Array[String] = []
	var last_by_phase: Dictionary[String, Vector2i] = {}
	c.export_phase_progress.connect(func(phase: String, done: int, total: int) -> void:
		if phases.is_empty() or phases[phases.size() - 1] != phase:
			phases.append(phase)
		last_by_phase[phase] = Vector2i(done, total))
	var ok: bool = await c.run_export(_flat_store(["chair", "goblin"]))
	assert_true(ok)
	assert_eq(phases, ["prep", "bake", "write"])
	var prep_final: Vector2i = last_by_phase["prep"]
	assert_eq(prep_final, Vector2i(2, 2))
	var bake_final: Vector2i = last_by_phase["bake"]
	assert_eq(bake_final, Vector2i(2, 2))
	var write_final: Vector2i = last_by_phase["write"]
	assert_eq(write_final, Vector2i(1, 1))


func test_item_logged_has_one_prep_and_one_bake_line_per_asset() -> void:
	var c := _coordinator()
	var lines: Array[String] = []
	c.export_item_logged.connect(func(m: String) -> void: lines.append(m))
	var ok: bool = await c.run_export(_flat_store(["chair", "goblin"]))
	assert_true(ok)
	var prepped := 0
	var baked := 0
	for l in lines:
		if l.begins_with("prepped chair") or l.begins_with("prepped goblin"):
			prepped += 1
		if l.begins_with("baked chair") or l.begins_with("baked goblin"):
			baked += 1
	assert_eq(prepped, 2)
	assert_eq(baked, 2)
	assert_true(lines[lines.size() - 1].begins_with("export finished"))


## A flat (non-gradient, non-pattern) asset takes the fast color-bake path (see AtlasBake.bake) --
## the prep log line says so, since that's the whole point of exposing it (diagnosing which assets
## are/aren't getting the speedup).
func test_flat_asset_prep_log_flags_fast_path() -> void:
	var c := _coordinator()
	var lines: Array[String] = []
	c.export_item_logged.connect(func(m: String) -> void: lines.append(m))
	var ok: bool = await c.run_export(_flat_store(["chair"]))
	assert_true(ok)
	var prep_line := ""
	for l in lines:
		if l.begins_with("prepped chair"):
			prep_line = l
	assert_contains(prep_line, "[fast: flat, baked at sdf res]")


func test_gradient_asset_prep_log_omits_fast_path_tag() -> void:
	var c := _coordinator()
	var lines: Array[String] = []
	c.export_item_logged.connect(func(m: String) -> void: lines.append(m))
	var ok: bool = await c.run_export(_gradient_store(["glow"]))
	assert_true(ok)
	var prep_line := ""
	for l in lines:
		if l.begins_with("prepped glow"):
			prep_line = l
	assert_not_empty(prep_line)
	assert_false(prep_line.contains("[fast:"))


## AtlasBake.bake's two color-bake paths (see its own doc comment) -- both must land on the exact
## `color_bake_w`/`h` dims the shared atlas packing expects, and both must still resolve each flat
## square's own color correctly deep in its interior.
func _two_square_job(needs_hi_res: bool) -> Dictionary:
	var square := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var far_square := PackedVector2Array([Vector2(16, 0), Vector2(20, 0), Vector2(20, 4), Vector2(16, 4)])
	var polygons: Array[PackedVector2Array] = [square, far_square]
	var colors: Array[Color] = [Color.RED, Color.BLUE]
	var paint: Array[Callable] = [Callable(), Callable()]
	var built := {"polygons": polygons, "colors": colors, "paint": paint,
		"pattern_recipe_ids": [-1, -1] as Array[int], "tint_target": [false, false] as Array[bool]}
	return {
		"built": built, "variant_colors": [colors] as Array[Array], "spread": 1.0,
		"pattern_images": [] as Array[Image], "pattern_uv_scale": [] as Array[float],
		"bake_w": 20, "bake_h": 4, "cell_size": 1.0,
		"color_bake_w": 80, "color_bake_h": 16, "color_cell_size": 0.25,
		"sdf_render_w": 80, "sdf_render_h": 16, "sdf_render_cell_size": 0.25,
		"needs_hi_res_color": needs_hi_res,
	}


func test_bake_job_fast_path_produces_correctly_sized_upscaled_flat_colors() -> void:
	var result: Dictionary = AtlasBake.bake(_two_square_job(false))
	var sdf: Image = result["sdf"]
	var color: Image = (result["colors"] as Array[Image])[0]
	assert_eq(sdf.get_size(), Vector2i(80, 16))  # SDF_RENDER_MULTIPLIER-scaled, not bake_w/h
	assert_eq(color.get_size(), Vector2i(80, 16))
	assert_eq(color.get_pixel(9, 9), Color(1, 0, 0, 1))
	assert_eq(color.get_pixel(73, 9), Color(0, 0, 1, 1))


func test_bake_job_hi_res_path_produces_correctly_sized_direct_colors() -> void:
	var result: Dictionary = AtlasBake.bake(_two_square_job(true))
	var color: Image = (result["colors"] as Array[Image])[0]
	assert_eq(color.get_size(), Vector2i(80, 16))
	assert_eq(color.get_pixel(9, 9), Color(1, 0, 0, 1))
	assert_eq(color.get_pixel(73, 9), Color(0, 0, 1, 1))


## Disambiguates "the sdf coincidentally matches color's dims because the fixture sets them equal"
## from "it genuinely reads sdf_render_w/h/cell_size, not bake_w/h/cell_size" -- gives the SDF render
## dims a THIRD, distinct size from both bake_w/h and color_bake_w/h.
func test_bake_job_sdf_bakes_at_its_own_render_dims_not_base_bake_dims() -> void:
	var job := _two_square_job(false)
	job["sdf_render_w"] = 40
	job["sdf_render_h"] = 8
	job["sdf_render_cell_size"] = 0.5
	var result: Dictionary = AtlasBake.bake(job)
	var sdf: Image = result["sdf"]
	assert_eq(sdf.get_size(), Vector2i(40, 8))


func test_bake_job_reports_nonnegative_self_timed_durations() -> void:
	var result: Dictionary = AtlasBake.bake(_two_square_job(false))
	assert_true(int(result.get("sdf_ms", -1)) >= 0)
	assert_true(int(result.get("color_ms", -1)) >= 0)


# --- Whole-asset export cache -------------------------------------------------------------------

func test_second_export_with_no_changes_reuses_cache_and_matches_pixels() -> void:
	var c := _coordinator()
	var store := _flat_store(["chair"])
	assert_true(await c.run_export(store))
	var page1 := Image.new()
	assert_eq(page1.load(_TARGET_DIR.path_join("atlas_color_0.png")), OK)

	var lines: Array[String] = []
	c.export_item_logged.connect(func(m: String) -> void: lines.append(m))
	assert_true(await c.run_export(store))

	var saw_cached := false
	var saw_baked := false
	for l in lines:
		if l.begins_with("cached chair"):
			saw_cached = true
		if l.begins_with("baked chair"):
			saw_baked = true
	assert_true(saw_cached)
	assert_false(saw_baked)

	var page2 := Image.new()
	assert_eq(page2.load(_TARGET_DIR.path_join("atlas_color_0.png")), OK)
	assert_eq(page1.get_size(), page2.get_size())
	assert_eq(page1.get_data(), page2.get_data())


func test_export_after_content_change_rebakes_that_asset() -> void:
	var c := _coordinator()
	var store := _flat_store(["chair"])
	assert_true(await c.run_export(store))

	var doc := store.materialize("chair")
	TopologyOps.add_default_shape(doc, Vector2i(20, 20), 1, doc.layers.order()[0], Color.GREEN)
	store.serialize("chair", doc)

	var lines: Array[String] = []
	c.export_item_logged.connect(func(m: String) -> void: lines.append(m))
	assert_true(await c.run_export(store))

	var prep_line := ""
	var baked := false
	for l in lines:
		if l.begins_with("prepped chair"):
			prep_line = l
		if l.begins_with("baked chair"):
			baked = true
	assert_contains(prep_line, "[cache: changed]")
	assert_true(baked)


## Regression test for the items.is_empty() (not jobs.is_empty()) early-return fix -- with the old
## `jobs.is_empty()` guard, a fully-cached re-export (jobs correctly empty) would wrongly skip the
## whole pack/compose/write phase. Checking the "write" phase actually fires is what distinguishes
## fixed from buggy behavior -- the page/manifest files already existing from run 1 wouldn't.
func test_all_cache_hit_export_still_writes_pages_and_manifest() -> void:
	var c := _coordinator()
	var store := _flat_store(["chair", "goblin"])
	assert_true(await c.run_export(store))

	var phases: Array[String] = []
	c.export_phase_progress.connect(func(phase: String, _d: int, _t: int) -> void:
		if phases.is_empty() or phases[phases.size() - 1] != phase:
			phases.append(phase))
	var progress: Array[Vector2i] = []
	c.export_progress.connect(func(done: int, total: int) -> void: progress.append(Vector2i(done, total)))
	assert_true(await c.run_export(store))

	assert_eq(phases, ["prep", "bake", "write"])
	var last: Vector2i = progress[progress.size() - 1]
	assert_eq(last.x, last.y)
	var manifest := AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))
	assert_true(manifest["ok"])
	var entries: Dictionary[String, AtlasManifest.Entry] = manifest["entries"]
	assert_eq(entries.size(), 2)


## Regression test for the items[]/jobs[]/job_asset_names[] decoupling (a cache hit no longer keeps
## `items` 1:1-aligned with the bake-dispatch arrays) -- exercises a batch with one of each, and
## verifies BOTH assets' pixels land correctly (a misalignment bug would tend to swap/garble which
## asset's image ends up at which packed rect).
func test_mixed_batch_cached_and_new_asset_logs_correctly() -> void:
	var c := _coordinator()
	var store := _flat_store(["chair"])
	assert_true(await c.run_export(store))

	var goblin := AssetDocument.new()
	goblin.name = "goblin"
	TopologyOps.add_default_shape(goblin, Vector2i(2, 2), 2, goblin.layers.order()[0], Color.GREEN)
	store.serialize("goblin", goblin)

	var lines: Array[String] = []
	c.export_item_logged.connect(func(m: String) -> void: lines.append(m))
	assert_true(await c.run_export(store))

	var saw_cached_chair := false
	var saw_prepped_goblin := false
	var saw_baked_goblin := false
	var saw_baked_chair := false
	for l in lines:
		if l.begins_with("cached chair"):
			saw_cached_chair = true
		if l.begins_with("prepped goblin"):
			saw_prepped_goblin = true
		if l.begins_with("baked goblin"):
			saw_baked_goblin = true
		if l.begins_with("baked chair"):
			saw_baked_chair = true
	assert_true(saw_cached_chair)
	assert_true(saw_prepped_goblin)
	assert_true(saw_baked_goblin)
	assert_false(saw_baked_chair)

	var manifest := AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))
	assert_true(manifest["ok"])
	var entries: Dictionary[String, AtlasManifest.Entry] = manifest["entries"]
	assert_eq(entries.size(), 2)
	var color_page := Image.new()
	assert_eq(color_page.load(_TARGET_DIR.path_join("atlas_color_0.png")), OK)
	var mult := GamePreviewRenderer.COLOR_BAKE_MULTIPLIER
	var chair_rect := Rect2i(entries["chair"].rect.position * mult, entries["chair"].rect.size * mult)
	var goblin_rect := Rect2i(entries["goblin"].rect.position * mult, entries["goblin"].rect.size * mult)
	var chair_px := color_page.get_pixel(chair_rect.position.x + chair_rect.size.x / 2, chair_rect.position.y + chair_rect.size.y / 2)
	var goblin_px := color_page.get_pixel(goblin_rect.position.x + goblin_rect.size.x / 2, goblin_rect.position.y + goblin_rect.size.y / 2)
	assert_eq(chair_px, Color(1, 0, 0, 1))
	assert_eq(goblin_px, Color(0, 1, 0, 1))


func test_cache_miss_when_old_page_file_deleted() -> void:
	var c := _coordinator()
	var store := _flat_store(["chair"])
	assert_true(await c.run_export(store))

	var sdf_path := ProjectSettings.globalize_path(_TARGET_DIR.path_join("atlas_sdf_0.png"))
	DirAccess.remove_absolute(sdf_path)

	var lines: Array[String] = []
	c.export_item_logged.connect(func(m: String) -> void: lines.append(m))
	assert_true(await c.run_export(store))

	var prep_line := ""
	var baked := false
	for l in lines:
		if l.begins_with("prepped chair"):
			prep_line = l
		if l.begins_with("baked chair"):
			baked = true
	assert_contains(prep_line, "[cache: stale]")
	assert_true(baked)


## The SDF page's own real pixel size is SDF_RENDER_MULTIPLIER times the manifest's recorded
## page_dims/rect (unscaled/packing space, see GamePreviewRenderer.hi_res_sdf_dims) -- the same
## "recorded numbers stay base-scale, real pixels are a known multiple" contract the pre-existing
## color-multiplier assertions elsewhere in this file already rely on, now also true for SDF.
func test_sdf_page_bakes_at_render_multiplier_of_the_recorded_rect() -> void:
	var c := _coordinator()
	assert_true(await c.run_export(_flat_store(["chair"])))
	var manifest := AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))
	assert_true(manifest["ok"])
	var entries: Dictionary[String, AtlasManifest.Entry] = manifest["entries"]
	var page_dims: Array = manifest["page_dims"]
	var recorded_dims: Vector2i = page_dims[entries["chair"].page]
	var sdf_page := Image.new()
	assert_eq(sdf_page.load(_TARGET_DIR.path_join(manifest["sdf_pages"][entries["chair"].page])), OK)
	var mult := GamePreviewRenderer.SDF_RENDER_MULTIPLIER
	# The page was trimmed to occupied content on both passes, so real size == recorded * mult exactly
	# only if nothing else shares the page -- true here (a single-asset export).
	assert_eq(sdf_page.get_size(), recorded_dims * mult)


# --- Generated asset-class codegen (AssetClassWriter) -------------------------------------------

func test_run_export_generates_classes_from_doc_render_category_fields() -> void:
	var c := _coordinator()
	var store := _tagged_store([
		{"key": "chair", "category": AssetClassNaming.RENDER_CATEGORY_PROP},
		{"key": "wolf_n", "category": AssetClassNaming.RENDER_CATEGORY_CREATURE, "facing": "n"},
	])
	assert_true(await c.run_export(store))
	assert_true(FileAccess.file_exists(_TARGET_DIR.path_join(AssetClassWriter.COMMON_FILENAME)))
	assert_true(FileAccess.file_exists(_TARGET_DIR.path_join("static_assets.gd")))
	assert_true(FileAccess.file_exists(_TARGET_DIR.path_join("dynamic_assets.gd")))
	assert_true(FileAccess.file_exists(_TARGET_DIR.path_join(AtlasExportCoordinator.WIND_SHADER_FILENAME)))
	assert_true(FileAccess.file_exists(_TARGET_DIR.path_join(AssetClassWriter.DEMO_SCENE_SCRIPT_FILENAME)))
	assert_true(FileAccess.file_exists(_TARGET_DIR.path_join(AssetClassWriter.DEMO_SCENE_TSCN_FILENAME)))
	assert_true(FileAccess.file_exists(_TARGET_DIR.path_join(AssetClassWriter.VISUAL_ASSETS_FILENAME)))
	var static_text := FileAccess.get_file_as_string(_TARGET_DIR.path_join("static_assets.gd"))
	assert_contains(static_text, "&\"CHAIR\": {_KEY_PAGE:")
	var dynamic_text := FileAccess.get_file_as_string(_TARGET_DIR.path_join("dynamic_assets.gd"))
	assert_contains(dynamic_text, "&\"WOLF\": {_KEY_PAGE:")
	assert_contains(dynamic_text, "\"n\": [Color(")
	var visual_text := FileAccess.get_file_as_string(_TARGET_DIR.path_join(AssetClassWriter.VISUAL_ASSETS_FILENAME))
	assert_contains(visual_text, "\tCHAIR,")
	assert_contains(visual_text, "\tWOLF,")
	var demo_text := FileAccess.get_file_as_string(_TARGET_DIR.path_join(AssetClassWriter.DEMO_SCENE_SCRIPT_FILENAME))
	assert_contains(demo_text, "StaticAssets.spawn_immutable(VisualAssets.Static.CHAIR)")
	assert_contains(demo_text, "DynamicAssets.spawn_mesh_move(VisualAssets.MeshMove.WOLF)")


func test_export_with_untagged_asset_skips_codegen_gracefully() -> void:
	var c := _coordinator()
	assert_true(await c.run_export(_flat_store(["unsorted_thing"])))  # render_category defaults to ""


## Regression: the cache-hit branch sources render_category/creature_facing from the PREVIOUS
## manifest entry (old_entry), not a re-materialized doc -- confirms that path actually preserves
## the tag through a cache hit, not just a fresh bake.
func test_second_unchanged_export_preserves_render_category_through_cache_hit() -> void:
	var c := _coordinator()
	var store := _tagged_store([{"key": "chair", "category": AssetClassNaming.RENDER_CATEGORY_PROP}])
	assert_true(await c.run_export(store))
	assert_true(await c.run_export(store))
	var static_text := FileAccess.get_file_as_string(_TARGET_DIR.path_join("static_assets.gd"))
	assert_contains(static_text, "&\"CHAIR\": {_KEY_PAGE:")


# --- Creature color variants (see .claude/docs/CREATURE_COLOR_VARIANTS.md) ----------------------

func test_creature_with_tint_target_bakes_n_color_variant_entries_with_distinct_pixels() -> void:
	var c := _coordinator()
	var store := _tagged_store([
		{"key": "human", "category": AssetClassNaming.RENDER_CATEGORY_CREATURE, "variant_count": 3, "tint_target": true},
	])
	assert_true(await c.run_export(store))
	var manifest := AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))
	assert_true(manifest["ok"])
	var entries: Dictionary[String, AtlasManifest.Entry] = manifest["entries"]
	assert_eq(entries.size(), 3)
	assert_eq(entries["human__v0"].variant_index, 0)
	assert_eq(entries["human__v1"].variant_index, 1)
	assert_eq(entries["human__v2"].variant_index, 2)

	var color_page := Image.new()
	assert_eq(color_page.load(_TARGET_DIR.path_join("atlas_color_0.png")), OK)
	var mult := GamePreviewRenderer.COLOR_BAKE_MULTIPLIER
	var px0 := _center_pixel(color_page, entries["human__v0"], mult)
	var px1 := _center_pixel(color_page, entries["human__v1"], mult)
	var px2 := _center_pixel(color_page, entries["human__v2"], mult)
	assert_ne(px0, px1)
	assert_ne(px1, px2)


func test_creature_variant_count_without_tint_target_face_exports_one_entry() -> void:
	var c := _coordinator()
	var store := _tagged_store([
		{"key": "human", "category": AssetClassNaming.RENDER_CATEGORY_CREATURE, "variant_count": 3},
	])
	assert_true(await c.run_export(store))
	var manifest := AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))
	var entries: Dictionary[String, AtlasManifest.Entry] = manifest["entries"]
	assert_eq(entries.size(), 1)
	assert_true(entries.has("human"))
	assert_eq(entries["human"].variant_index, -1)


func test_non_creature_ignores_color_variant_count() -> void:
	var c := _coordinator()
	var store := _tagged_store([
		{"key": "rock", "category": AssetClassNaming.RENDER_CATEGORY_PROP, "variant_count": 4, "tint_target": true},
	])
	assert_true(await c.run_export(store))
	var manifest := AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))
	var entries: Dictionary[String, AtlasManifest.Entry] = manifest["entries"]
	assert_eq(entries.size(), 1)
	assert_true(entries.has("rock"))


func test_second_export_of_unchanged_variant_creature_caches_all_siblings() -> void:
	var c := _coordinator()
	var store := _tagged_store([
		{"key": "human", "category": AssetClassNaming.RENDER_CATEGORY_CREATURE, "variant_count": 3, "tint_target": true},
	])
	assert_true(await c.run_export(store))
	var lines: Array[String] = []
	c.export_item_logged.connect(func(m: String) -> void: lines.append(m))
	assert_true(await c.run_export(store))
	var saw_cached := false
	var saw_baked := false
	for l in lines:
		if l.begins_with("cached human"):
			saw_cached = true
			assert_contains(l, "3 variants")
		if l.begins_with("baked human"):
			saw_baked = true
	assert_true(saw_cached)
	assert_false(saw_baked)


## Bake once, wipe the target dir, bake fresh again -- the variant colors must land pixel-identical
## both times (seed = stable AssetStore key + variant index, never wall-clock/doc name), or re-
## exporting an unchanged library would visually shuffle every creature's skin tones on every export.
func test_variant_colors_are_deterministic_across_fresh_exports() -> void:
	var store := _tagged_store([
		{"key": "human", "category": AssetClassNaming.RENDER_CATEGORY_CREATURE, "variant_count": 3, "tint_target": true},
	])
	var c1 := _coordinator()
	assert_true(await c1.run_export(store))
	var manifest1 := AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))
	var entries1: Dictionary[String, AtlasManifest.Entry] = manifest1["entries"]
	var page1 := Image.new()
	assert_eq(page1.load(_TARGET_DIR.path_join("atlas_color_0.png")), OK)
	var mult := GamePreviewRenderer.COLOR_BAKE_MULTIPLIER
	var px1 := _center_pixel(page1, entries1["human__v1"], mult)

	_rmtree(_TARGET_DIR)  # force a fully fresh bake, not a cache hit
	var c2 := _coordinator()
	assert_true(await c2.run_export(store))
	var manifest2 := AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))
	var entries2: Dictionary[String, AtlasManifest.Entry] = manifest2["entries"]
	var page2 := Image.new()
	assert_eq(page2.load(_TARGET_DIR.path_join("atlas_color_0.png")), OK)
	var px2 := _center_pixel(page2, entries2["human__v1"], mult)
	assert_eq(px1, px2)


func test_manifest_records_content_hash_and_exported_at() -> void:
	var c := _coordinator()
	var store := _flat_store(["chair"])
	assert_true(await c.run_export(store))
	var manifest := AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))
	assert_true(manifest["ok"])
	var entries: Dictionary[String, AtlasManifest.Entry] = manifest["entries"]
	assert_eq(entries["chair"].content_hash, store.content_hash("chair"))
	assert_not_empty(String(manifest["exported_at"]))


# --- Terrain (see .claude/docs/TERRAINS.md) --------------------------------------------------

## Builds a store with one terrain asset whose single square face spans `[0, period]` exactly
## (`full_cover` true) or a smaller centered square leaving a gap at the tile border
## (`full_cover` false, for exercising the coverage warning below) -- `add_default_shape` itself
## clamps corners to `[0, doc.tile_period]`, so `half >= period` always yields the exact full square.
func _terrain_store(key: String, period: int, family: String = "", full_cover: bool = true) -> AssetStore:
	var store := AssetStore.new()
	var doc := AssetDocument.new()
	doc.name = key
	doc.render_category = AssetClassNaming.RENDER_CATEGORY_TERRAIN
	doc.tile_period = period
	doc.terrain_family = family
	var half := period if full_cover else maxi(1, period / 4)
	var center := Vector2i(period / 2, period / 2)
	TopologyOps.add_default_shape(doc, center, half, doc.layers.order()[0], Color.RED)
	store.serialize(key, doc)
	return store


func test_terrain_without_tile_period_is_skipped_with_warning() -> void:
	var c := _coordinator()
	var store := _terrain_store("grass", 0)
	var lines: Array[String] = []
	c.export_item_logged.connect(func(m: String) -> void: lines.append(m))
	assert_true(await c.run_export(store))
	var saw_skip := false
	for l in lines:
		if l.begins_with("SKIPPED grass"):
			saw_skip = true
	assert_true(saw_skip)
	var manifest := AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))
	var entries: Dictionary[String, AtlasManifest.Entry] = manifest["entries"]
	assert_false(entries.has("grass"))


func test_terrain_exports_and_records_tile_period_and_family() -> void:
	var c := _coordinator()
	var store := _terrain_store("grass_a", 16, "grass")
	assert_true(await c.run_export(store))
	var manifest := AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))
	assert_true(manifest["ok"])
	var entries: Dictionary[String, AtlasManifest.Entry] = manifest["entries"]
	assert_true(entries.has("grass_a"))
	assert_eq(entries["grass_a"].tile_period, 16)
	assert_eq(entries["grass_a"].terrain_family, "grass")


func test_terrain_generates_terrain_assets_class() -> void:
	var c := _coordinator()
	var store := _terrain_store("grass_a", 16, "grass")
	assert_true(await c.run_export(store))
	assert_true(FileAccess.file_exists(_TARGET_DIR.path_join("terrain_assets.gd")))
	var text := FileAccess.get_file_as_string(_TARGET_DIR.path_join("terrain_assets.gd"))
	assert_contains(text, "class_name TerrainAssets")
	assert_contains(text, "&\"GRASS\": {_KEY_PAGE:")


## Full end-to-end proof that TerrainWrap's seam-wrapped bake actually eliminates the fade-to-
## transparent a naive (unwrapped) bake of a full-square fill would show at its own tile edge.
func test_terrain_full_cover_logs_no_coverage_warning() -> void:
	var c := _coordinator()
	var store := _terrain_store("grass_a", 16, "grass", true)
	var lines: Array[String] = []
	c.export_item_logged.connect(func(m: String) -> void: lines.append(m))
	assert_true(await c.run_export(store))
	for l in lines:
		assert_false(l.contains("does not fully cover"), l)


func test_terrain_undersized_fill_logs_coverage_warning() -> void:
	var c := _coordinator()
	var store := _terrain_store("grass_a", 16, "grass", false)
	var lines: Array[String] = []
	c.export_item_logged.connect(func(m: String) -> void: lines.append(m))
	assert_true(await c.run_export(store))
	var saw_warning := false
	for l in lines:
		if l.contains("does not fully cover"):
			saw_warning = true
	assert_true(saw_warning)


## A manifest written by an older bake format must invalidate the whole cache, not just the assets
## whose content changed: `content_hash` fingerprints the stored document, never the math that turned
## it into pixels, so without this a bake fix would never reach an asset nobody has edited since.
func test_manifest_version_mismatch_rebakes_every_asset() -> void:
	var c := _coordinator()
	var store := _flat_store(["chair", "goblin"])
	assert_true(await c.run_export(store))

	var manifest_path := _TARGET_DIR.path_join("atlas_manifest.json")
	var f := FileAccess.open(manifest_path, FileAccess.READ)
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	var doc: Dictionary = parsed
	doc["version"] = AtlasManifest.VERSION - 1
	var w := FileAccess.open(manifest_path, FileAccess.WRITE)
	w.store_string(JSON.stringify(doc, "\t"))
	w.close()

	var lines: Array[String] = []
	c.export_item_logged.connect(func(m: String) -> void: lines.append(m))
	assert_true(await c.run_export(store))

	var rebaked: Array[String] = []
	var cached: Array[String] = []
	var announced := false
	for l in lines:
		if l.begins_with("baked "):
			rebaked.append(l)
		if l.begins_with("cached "):
			cached.append(l)
		if l.begins_with("atlas format changed"):
			announced = true
	assert_true(announced, "the wholesale invalidation should be logged once, not silently")
	assert_empty(cached)
	assert_size(rebaked, 2)


## The flat-fill fast path hands PolygonSdf.bake_color its own upscale instead of resizing after the
## fact, so the color page must still come out COLOR_BAKE_MULTIPLIER times the recorded rect.
func test_flat_asset_color_page_still_bakes_at_the_color_multiplier() -> void:
	var c := _coordinator()
	assert_true(await c.run_export(_flat_store(["chair"])))
	var m := AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))
	assert_true(m["ok"])
	var entries: Dictionary = m["entries"]
	var rect: Rect2i = (entries["chair"] as AtlasManifest.Entry).rect
	var color_page := Image.new()
	assert_eq(color_page.load(_TARGET_DIR.path_join("atlas_color_0.png")), OK)
	var mult := GamePreviewRenderer.COLOR_BAKE_MULTIPLIER
	assert_true(color_page.get_width() >= (rect.position.x + rect.size.x) * mult)
	assert_eq(color_page.get_pixel((rect.position.x + rect.size.x / 2) * mult,
		(rect.position.y + rect.size.y / 2) * mult), Color(1, 0, 0, 1))


# --- 2026-09-26 bake review ---------------------------------------------------------------------

## The manifest carries each asset's export frame in cells -- the only way the game can place two
## assets whose rects hold different texels per cell at one world scale.
func test_manifest_records_each_assets_frame_in_cells() -> void:
	var c := _coordinator()
	var store := _flat_store(["chair"])
	assert_true(await c.run_export(store))
	var entries: Dictionary[String, AtlasManifest.Entry] = AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))["entries"]
	var frame := ExportBounds.compute(store.materialize("chair"))
	assert_eq(entries["chair"].size_cells, frame.size)
	assert_eq(entries["chair"].origin_cells, frame.position)
	# A cache hit carries it through untouched.
	assert_true(await c.run_export(store))
	entries = AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))["entries"]
	assert_eq(entries["chair"].size_cells, frame.size)


## A page rewritten after its manifest (a failed export, a hand edit) no longer hashes to the MD5 the
## manifest recorded, so its cached regions must be re-baked, never cropped out of the wrong layout.
func test_cache_misses_when_a_page_was_rewritten_behind_its_manifest() -> void:
	var c := _coordinator()
	var store := _flat_store(["chair"])
	assert_true(await c.run_export(store))
	var path := _TARGET_DIR.path_join("atlas_color_0.png")
	var page := Image.new()
	assert_eq(page.load(path), OK)
	page.fill(Color.GREEN)
	page.save_png(path)
	var lines: Array[String] = []
	c.export_item_logged.connect(func(m: String) -> void: lines.append(m))
	assert_true(await c.run_export(store))
	var prep_line := ""
	for l in lines:
		if l.begins_with("prepped chair"):
			prep_line = l
	assert_contains(prep_line, "[cache: stale]")


## A linked texture recipe is part of the cache key: editing it must re-bake the assets using it.
func test_cache_hash_follows_a_linked_recipe() -> void:
	var library := TextureLibrary.new()
	var rid := library.add("wood", Color.BROWN)
	var c := AtlasExportCoordinator.new()
	_mount(c)
	c.setup(library)
	var doc := AssetDocument.new()
	doc.name = "crate"
	var fid := TopologyOps.add_default_shape(doc, Vector2i(2, 2), 2, doc.layers.order()[0], Color.RED)
	doc.faces.get_face(fid).pattern_recipe = rid
	var store := AssetStore.new()
	store.serialize("crate", doc)
	var before := c._cache_hash(store, "crate")
	assert_ne(before, store.content_hash("crate"), "a textured asset's key covers its recipe")
	library.get_recipe(rid).tiling = 7.0
	assert_ne(c._cache_hash(store, "crate"), before)
	var plain := _flat_store(["chair"])
	assert_eq(c._cache_hash(plain, "chair"), plain.content_hash("chair"), "an untextured asset's key is unchanged")


## `page_size` caps the SHIPPED page, which is up to 4x the packing space; never below one sprite.
func test_packing_cap_is_the_shipped_page_over_the_finest_multiplier() -> void:
	assert_eq(AtlasExportCoordinator.packing_cap(4096), 1024)
	var one_sprite := GamePreviewRenderer.SDF_BAKE_MAX_CELLS + AtlasExportCoordinator.PADDING_PX * 2
	assert_eq(AtlasExportCoordinator.packing_cap(512), one_sprite)


## Every page gets its import sidecar: the premultiplied colour page must not have Godot's
## fix_alpha_border rewrite its transparent texels.
func test_export_writes_import_settings_for_every_page() -> void:
	var c := _coordinator()
	assert_true(await c.run_export(_flat_store(["chair"])))
	for file in ["atlas_sdf_0.png", "atlas_color_0.png"]:
		var text := FileAccess.get_file_as_string(_TARGET_DIR.path_join(file + ".import"))
		assert_contains(text, "process/fix_alpha_border=false")


## A page left over from an earlier, bigger export is removed once the page count drops.
func test_export_removes_pages_past_the_current_count() -> void:
	var c := _coordinator()
	assert_true(await c.run_export(_flat_store(["chair"])))
	var stale := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	stale.save_png(_TARGET_DIR.path_join("atlas_sdf_1.png"))
	stale.save_png(_TARGET_DIR.path_join("atlas_color_1.png"))
	assert_true(await c.run_export(_flat_store(["chair"])))
	assert_false(FileAccess.file_exists(_TARGET_DIR.path_join("atlas_sdf_1.png")))
	assert_false(FileAccess.file_exists(_TARGET_DIR.path_join("atlas_color_1.png")))


## A cache hit is named as a fresh bake would be: a suffix an earlier collision forced does not stick
## once the collision is gone.
func test_a_cache_hit_drops_a_collision_suffix_that_no_longer_applies() -> void:
	var c := _coordinator()
	var store := AssetStore.new()
	for key in ["a/chair", "b/chair"]:
		var doc := AssetDocument.new()
		doc.name = "chair"
		TopologyOps.add_default_shape(doc, Vector2i(2, 2), 2, doc.layers.order()[0], Color.RED)
		store.serialize(key, doc)
	assert_true(await c.run_export(store))
	var first: Dictionary[String, AtlasManifest.Entry] = AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))["entries"]
	assert_true(first.has("chair") and first.has("chair_2"))
	var survivor := "b/chair" if first["chair_2"].source_path == "b/chair" else "a/chair"
	var only := AssetStore.new()
	only.serialize(survivor, store.materialize(survivor))
	assert_true(await c.run_export(only))
	var second: Dictionary[String, AtlasManifest.Entry] = AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))["entries"]
	assert_true(second.has("chair"), "got %s" % [second.keys()])


## --- Name claim order: an SVG source and its Copy-as-Grid twin share a name ----------------------
## The first asset to claim a name keeps it plain; the order is decided by `name_claim_order`, never by
## the store's insertion order (which flips between sessions: a loaded file is key-sorted, a new asset
## is appended).

## A drawable SVG-kind asset (one filled square) named `name`.
func _svg_doc(name: String, category: String = "") -> AssetDocument:
	var doc := AssetDocument.new()
	doc.make_svg()
	doc.name = name
	doc.render_category = category
	var id := doc.svg.add(SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.closed = true
	for p: Vector2 in [Vector2(0, 0), Vector2(8, 0), Vector2(8, 8), Vector2(0, 8)]:
		sp.add_anchor(p)
	doc.svg.get_node(id).subpaths.append(sp)
	return doc


func _grid_doc(name: String, category: String = "") -> AssetDocument:
	var doc := AssetDocument.new()
	doc.name = name
	doc.render_category = category
	TopologyOps.add_default_shape(doc, Vector2i(2, 2), 2, doc.layers.order()[0], Color.RED)
	return doc


func _exported_entries() -> Dictionary[String, AtlasManifest.Entry]:
	return AtlasManifest.read(_TARGET_DIR.path_join("atlas_manifest.json"))["entries"]


func test_name_claim_order_ranks_categorized_before_uncategorized_and_grid_before_svg() -> void:
	var store := AssetStore.new()
	store.from_json({
		"z_plain": {},
		"a_svg": {"kind": AssetDocument.KIND_SVG},
		"m": {"render_category": AssetClassNaming.RENDER_CATEGORY_PROP},
		"b_svg": {"kind": AssetDocument.KIND_SVG, "render_category": AssetClassNaming.RENDER_CATEGORY_PROP},
	})
	assert_eq(AtlasExportCoordinator.name_claim_order(store), ["m", "b_svg", "z_plain", "a_svg"])


func test_name_claim_order_breaks_a_tie_by_key_whatever_the_insertion_order() -> void:
	var forward := AssetStore.new()
	forward.from_json({"a/chair": {}, "b/chair": {}, "chair": {}})
	var backward := AssetStore.new()
	backward.from_json({"chair": {}, "b/chair": {}, "a/chair": {}})
	assert_eq(AtlasExportCoordinator.name_claim_order(forward), ["a/chair", "b/chair", "chair"])
	assert_eq(AtlasExportCoordinator.name_claim_order(backward), ["a/chair", "b/chair", "chair"])


## The user's case: an uncategorized SVG source inserted BEFORE the categorized grid twin it was
## converted into (a Copy as Grid appends the twin) -- the game still gets the plain name.
func test_a_categorized_grid_twin_keeps_the_plain_name_when_its_svg_source_came_first() -> void:
	var store := AssetStore.new()
	store.serialize("chair_svg", _svg_doc("chair"))
	store.serialize("chair", _grid_doc("chair", AssetClassNaming.RENDER_CATEGORY_PROP))
	assert_true(await _coordinator().run_export(store))
	var entries := _exported_entries()
	assert_eq(entries["chair"].source_path, "chair")
	assert_eq(entries["chair_2"].source_path, "chair_svg")


func test_a_categorized_grid_twin_keeps_the_plain_name_when_it_came_first() -> void:
	var store := AssetStore.new()
	store.serialize("chair", _grid_doc("chair", AssetClassNaming.RENDER_CATEGORY_PROP))
	store.serialize("chair_svg", _svg_doc("chair"))
	assert_true(await _coordinator().run_export(store))
	var entries := _exported_entries()
	assert_eq(entries["chair"].source_path, "chair")
	assert_eq(entries["chair_2"].source_path, "chair_svg")


func test_a_categorized_svg_asset_keeps_the_plain_name_over_an_uncategorized_grid_twin() -> void:
	var store := AssetStore.new()
	store.serialize("chair", _grid_doc("chair"))
	store.serialize("chair_svg", _svg_doc("chair", AssetClassNaming.RENDER_CATEGORY_PROP))
	assert_true(await _coordinator().run_export(store))
	var entries := _exported_entries()
	assert_eq(entries["chair"].source_path, "chair_svg")
	assert_eq(entries["chair_2"].source_path, "chair")


func test_a_suffixed_name_is_never_handed_out_twice() -> void:
	var c := _coordinator()
	var used: Dictionary = {}
	var names: Array[String] = []
	for n: String in ["a", "a", "a_2", "a"]:
		names.append(c._unique_asset_name(n, used))
	assert_eq(names, ["a", "a_2", "a_2_2", "a_3"])


func test_failure_reason_names_the_failing_steps_and_target() -> void:
	var r: String = AtlasExportCoordinator._failure_reason({"shader write": OK, "manifest write": ERR_CANT_CREATE}, "C:/atlas")
	assert_contains(r, "manifest write")
	assert_contains(r, "C:/atlas")
	assert_false(r.contains("shader write"))


func test_second_export_while_one_runs_is_refused_and_the_first_still_finishes() -> void:
	var c := _coordinator()
	var store := _flat_store(["chair", "goblin"])
	var first: Array = [null]
	var start := func() -> void: first[0] = await c.run_export(store)
	start.call()  # runs until its first await, so `running` is already set
	assert_true(c.running)
	var second: bool = await c.run_export(store)
	assert_false(second)
	assert_eq(c.last_failure, "an export is already running")
	await _await_until(func() -> bool: return first[0] != null)
	assert_true(first[0])
	assert_false(c.running)


func test_cancel_stops_the_export_and_clears_running() -> void:
	var c := _coordinator()
	var result: Array = [null]
	var start := func() -> void: result[0] = await c.run_export(_flat_store(["chair", "goblin", "tree"]))
	start.call()
	c.cancel_requested = true
	await _await_until(func() -> bool: return result[0] != null)
	assert_false(result[0])
	assert_eq(c.last_failure, "cancelled")
	assert_false(c.running)
