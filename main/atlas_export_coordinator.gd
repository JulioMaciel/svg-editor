class_name AtlasExportCoordinator
extends Node
## Owns the Atlas Export batch pipeline (SRP, same downward-calls/upward-signals shape as
## TextureWorkspace/OutlineStylesController): given every asset in the in-memory AssetStore,
## materializes each into a fresh AssetDocument — never touching the shell's own live document —
## bakes each one's face-fill geometry (AtlasBoundarySampler, which also carries real per-pixel
## gradient fills) into an SDF + color control-texture pair (AtlasBake over PolygonSdf — the same
## bake AssetPreviewRenderer runs, see .claude/docs/PREVIEW_CRISP_EDGES.md),
## packs the results ONCE with AtlasPacker (pure geometry — both textures in a pair are always the
## same size, so one packing pass places both), composes/writes TWO parallel atlas page sets via
## AtlasWriter (sdf pages + color pages, same placements, so they can never drift out of alignment),
## writes the shared crisp_edges_atlas.gdshader (+ its wind variant) once, writes
## atlas_manifest.json via AtlasManifest, and generates game-side StaticAssets/DynamicAssets render
## classes via AssetClassWriter (see .claude/docs/GAME_ASSET_CLASSES.md). This is the ONE export
## path. Manual-only: the
## only two triggers are StatusBar's pending-export pill (`export_requested`) and Ctrl+E
## (`ShortcutActions.FILE_EXPORT`) — both flush `editor_shell._export_saver`, whose flush action
## calls `run_export` directly. There is no autonomous/debounced auto-export (that design existed
## briefly, reverted 2026-08-04 — see CLAUDE.md's own "Atlas Export is... manual-only" standing
## decision).

## Emitted repeatedly during run_export so the status bar can render a progress bar instead of
## freezing while a big batch bakes -- `done`/`total` are a single combined counter spanning both
## the per-asset prep phase (materialize + geometry sampling + any GPU pattern bake) and the
## parallel SDF/color bake phase below, so it climbs monotonically start to finish. (0, 0) means an
## empty store -- nothing to show.
signal export_progress(done: int, total: int)
## Progress within whichever phase is currently running -- `phase` is "prep" (one asset materialized/
## sampled at a time, sequential) or "bake" (the parallel SDF/color pass; `done` counts individual
## worker tasks finishing, not a fixed order). `done`/`total` reset to 0/N at the start of each phase.
## Lets a detailed progress UI (AtlasExportProgressDialog) show "what's happening right now"
## alongside export_progress's whole-batch number.
signal export_phase_progress(phase: String, done: int, total: int)
## One human-readable line per notable event (an asset cached/prepped/baked, a materialize failure,
## the final page/manifest write) -- no timestamp attached; a log view stamps its own wall-clock time
## relative to whenever it started watching, not this coordinator's internal timing.
signal export_item_logged(message: String)

const PADDING_PX := 2
const SDF_PAGE_BASE_NAME := "atlas_sdf"
const COLOR_PAGE_BASE_NAME := "atlas_color"
const SHADER_FILENAME := "crisp_edges_atlas.gdshader"
const WIND_SHADER_FILENAME := "crisp_edges_atlas_wind.gdshader"

var _library: TextureLibrary

## Why the last `run_export` failed ("" after a success): the failing steps with their Error names and the target
## dir. The status bar shows it as the "export ✗ FAILED" tooltip.
var last_failure: String = ""
## Own TextureBaker instance for hand-painted-texture faces (see CLAUDE.md "Texturized colors" /
## "Hand-painted texture fill") — deliberately NOT the shell's live-editing TextureWorkspace.baker.
## Export runs off its own independent debounce and can fire mid-edit; sharing one
## single-SubViewport/one-bake-at-a-time queue would make live-preview and export bakes
## stutter/starve each other.
var _pattern_baker := TextureBaker.new()


func _init() -> void:
	add_child(_pattern_baker)


func setup(library: TextureLibrary) -> void:
	_library = library


## Bakes + packs + writes every asset in `store` into the atlas target dir. page_size/target_dir are
## read straight from Settings — SettingsDialog is the only place they're edited now (see CLAUDE.md
## "Atlas Export"). Called only by editor_shell's manual triggers (see this class's own doc comment
## above) — never automatically. Returns true on success — editor_shell's Autosaver-driven trigger
## uses this to decide whether to retry.
##
## Three phases: (1) prep, sequential on the main thread — for each asset, first checks whether its
## cache hash (`_cache_hash`: `AssetStore.content_hash`, cheap, no `materialize()` needed, plus every
## texture recipe it links) matches the PREVIOUS export's recorded hash (read back from the old
## atlas_manifest.json at the very top of this function, via `AtlasManifest.read`) and its old baked
## pixels can still be recovered (`AtlasWriter.load_cached_region` cropping the old page PNGs, each
## verified against its recorded MD5) -- a cache hit skips materialize/geometry-sampling/bake
## entirely for that asset. A cache miss (new asset, changed content, or a stale/missing/corrupt/
## rewritten old page -- never a crash, just a fallback) runs the full prep (`AtlasBake.prepare` +
## any GPU pattern bake -- `await` only actually suspends when the batch has a hand-painted-texture
## face) -- also `await get_tree().process_frame`s once per asset regardless, so a large batch keeps
## yielding to the main loop; (2) the actual SDF/color pixel bake (`AtlasBake.bake` -- pure CPU math
## over already-prepped data, no Node/Viewport access) for whichever assets actually missed cache,
## dispatched one WorkerThreadPool task PER ASSET (not a single group task, and one per asset rather
## than per colour variant: the variants share one SDF) so each asset's own completion can be
## detected and reported individually; (3) packing/writing (fast relative to baking) stays
## sequential, uniform across cache-hit and freshly-baked assets alike by this point. Emits
## `export_progress` (whole-batch), `export_phase_progress` (current phase only), and
## `export_item_logged` (one line per notable event, including which cache outcome each asset hit)
## throughout -- AtlasExportProgressDialog is the intended consumer of all three, StatusBar only needs
## `export_progress`.
## True while a `run_export` is in flight. A second one started meanwhile would bake and write the same atlas pages and
## manifest alongside the first, so callers refuse instead (`EditorShell._run_export`).
var running: bool = false
## Set on quit: unstarted bake tasks become no-ops and the run stops after the in-flight ones, so closing the window never
## waits for a whole export.
var cancel_requested: bool = false


func run_export(store: AssetStore) -> bool:
	if running:
		last_failure = "an export is already running"
		return false
	running = true
	cancel_requested = false
	var ok: bool = await _export_job(store)
	running = false
	return ok


func _export_job(store: AssetStore) -> bool:
	var page_size := Settings.get_int(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_PAGE_SIZE, SettingsKeys.DEFAULT_ATLAS_PAGE_SIZE)
	var target_dir := Settings.get_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, SettingsKeys.DEFAULT_ATLAS_TARGET_DIR)
	var manifest_path := target_dir.path_join("atlas_manifest.json")

	var keys := name_claim_order(store)
	if keys.is_empty():
		export_progress.emit(0, 0)
		export_item_logged.emit("nothing to export -- store is empty")
		return true

	# Whole-asset export cache: read back what the PREVIOUS run recorded -- a missing/corrupt/absent
	# manifest just means every asset misses cache (AtlasManifest.read never throws). Keyed by
	# `source_path` (the stable AssetStore key), NOT `asset_name` (which can be collision-suffixed
	# differently run to run) -- see AtlasManifest's own v5 doc comment. A source now maps to an
	# ARRAY of entries, not one -- a creature with color_variant_count > 1 bakes N sibling entries
	# sharing one source_path (see AtlasManifest's own v8 doc comment), sorted by variant_index so a
	# cache hit recovers every sibling in a stable, deterministic order.
	var old := AtlasManifest.read(manifest_path)
	# A manifest written by an older BAKE format is not reusable even where a content hash matches:
	# the hash fingerprints the stored document, never the math that turned it into pixels. Dropping
	# the whole cache on a version mismatch is what makes a bake fix (2026-09-07's internal-seam
	# antialiasing) actually reach assets nobody has edited since -- see AtlasManifest.VERSION.
	var cache_usable: bool = old["ok"] and int(old["version"]) == AtlasManifest.VERSION
	if old["ok"] and not cache_usable:
		export_item_logged.emit("atlas format changed (manifest v%d -> v%d) -- re-baking every asset" % [
			int(old["version"]), AtlasManifest.VERSION])
	var old_by_key: Dictionary[String, Array] = {}
	if cache_usable:
		for entry: AtlasManifest.Entry in (old["entries"] as Dictionary).values():
			if not old_by_key.has(entry.source_path):
				old_by_key[entry.source_path] = [] as Array[AtlasManifest.Entry]
			(old_by_key[entry.source_path] as Array).append(entry)
		for k: String in old_by_key:
			(old_by_key[k] as Array).sort_custom(func(a: AtlasManifest.Entry, b: AtlasManifest.Entry) -> bool: return a.variant_index < b.variant_index)
	var old_page_cache: Dictionary = {}  # page filename -> Image, memoized across this whole run

	# Assumed 1:1 prep-step-to-bake-step budget -- a materialize failure (or a cache hit, which also
	# claims both credits up front since it never reaches the bake phase either) below just claims its
	# own credits early; the final emit always snaps to total_steps regardless, so this estimate only
	# affects mid-run smoothness, never correctness.
	var total_steps := keys.size() * 2 + 1
	var done_steps := 0
	export_progress.emit(done_steps, total_steps)
	export_item_logged.emit("starting export of %d asset(s)" % keys.size())

	var items: Array[AtlasPacker.Item] = []                     # every asset this run -- cache hit or fresh
	var entries: Dictionary[String, AtlasManifest.Entry] = {}   # every asset, keyed by asset_name
	var sdf_images: Dictionary = {}                             # asset name -> Image, every asset
	var color_images: Dictionary = {}                           # asset name -> Image, every asset
	var jobs: Array[Dictionary] = []                            # FRESH-BAKE-ONLY -- one AtlasBake job per cache miss
	var job_names: Array[Array] = []                            # index-aligned with jobs: each job's asset names, one per variant
	var used_names: Dictionary = {}  # asset name -> times seen, for collision auto-suffix
	var pattern_cache: Dictionary = {}  # "<recipe id>:<tint hex>" -> Image, memoized across this whole run

	var prep_count := 0
	for key in keys:
		prep_count += 1
		var h := _cache_hash(store, key)
		var old_entries: Array = old_by_key.get(key, [])
		var cache_tag := ""

		if not old_entries.is_empty() and (old_entries[0] as AtlasManifest.Entry).content_hash == h:
			var all_cached := true
			var recovered: Array[Dictionary] = []
			for oe: AtlasManifest.Entry in old_entries:
				var cached := _load_cached_images(oe, old, target_dir, old_page_cache)
				if not cached["ok"]:
					all_cached = false
					break
				recovered.append({"entry": oe, "sdf": cached["sdf"], "color": cached["color"]})
			if all_cached:
				# Named exactly as a fresh bake would name it (the asset's own name, suffixed only
				# against THIS run's collisions), never by the old manifest's name -- a suffix an
				# earlier collision forced would otherwise stick for as long as the cache holds.
				var base_name := _unique_asset_name(store.name_of(key), used_names)
				var last_cached_name := ""
				var last_size := Vector2i.ZERO
				for rv: Dictionary in recovered:
					var oe: AtlasManifest.Entry = rv["entry"]
					var cached_name := base_name if oe.variant_index < 0 else \
						_unique_asset_name("%s__v%d" % [base_name, oe.variant_index], used_names)
					items.append(AtlasPacker.Item.new(cached_name, oe.rect.size.x, oe.rect.size.y))
					entries[cached_name] = AtlasManifest.Entry.new(cached_name, key, 0, Rect2i(), h,
						oe.render_category, oe.creature_facing, oe.variant_index, oe.tile_period, oe.terrain_family,
						oe.size_cells, oe.origin_cells)
					sdf_images[cached_name] = rv["sdf"]
					color_images[cached_name] = rv["color"]
					last_cached_name = cached_name
					last_size = oe.rect.size
				done_steps += 2
				export_progress.emit(done_steps, total_steps)
				export_phase_progress.emit("prep", prep_count, keys.size())
				if recovered.size() == 1:
					export_item_logged.emit("cached %s  (sdf %dx%d) -- unchanged since last export" % [
						last_cached_name, last_size.x, last_size.y])
				else:
					export_item_logged.emit("cached %s  (%d variants, sdf %dx%d) -- unchanged since last export" % [
						key, recovered.size(), last_size.x, last_size.y])
				await get_tree().process_frame
				continue
			cache_tag = " [cache: stale]"  # hash matched but not every sibling's old page/rect could be recovered
		elif cache_usable:
			cache_tag = " [cache: new]" if old_entries.is_empty() else " [cache: changed]"
		# else: no prior manifest at all -- leave cache_tag empty, no per-asset noise on a first export

		var doc: AssetDocument = store.materialize(key)
		if doc == null:
			DebugLog.line("[atlas] failed to materialize %s" % key)
			export_item_logged.emit("FAILED to materialize %s" % key)
			done_steps += 2
			export_progress.emit(done_steps, total_steps)
			export_phase_progress.emit("prep", prep_count, keys.size())
			continue
		if doc.render_category == AssetClassNaming.RENDER_CATEGORY_TERRAIN and doc.tile_period <= 0:
			# A terrain asset with no fixed period has no square to tile -- ExportBounds would fall back
			# to freeform bbox math, which TerrainWrap has no period to wrap against. Skip rather than
			# bake garbage; the Render Category popup's own Terrain box makes this hard to hit in practice.
			export_item_logged.emit("SKIPPED %s: terrain needs a tile period > 0 (set via Render Category…)" % key)
			done_steps += 2
			export_progress.emit(done_steps, total_steps)
			export_phase_progress.emit("prep", prep_count, keys.size())
			continue
		var base_asset_name := _unique_asset_name(doc.name, used_names)
		var job := AtlasBake.prepare(doc)
		var bounds: Rect2i = job["bounds"]
		var built: Dictionary = job["built"]
		var raster: PackedInt32Array = built.get("raster_ids", PackedInt32Array())
		if not raster.is_empty():
			export_item_logged.emit("WARNING: %s has %d SVG node(s) that need a raster fallback -- left out of the atlas" % [
				key, raster.size()])
		var base_colors: Array[Color] = built["colors"]
		var paint: Array[Callable] = built["paint"]
		var tint_target: Array[bool] = built["tint_target"]
		for fid in doc.faces.ids():
			var tf := doc.faces.get_face(fid)
			if tf != null and tf.tint_target and (tf.gradient != null or tf.pattern_recipe != -1):
				export_item_logged.emit("WARNING: %s face %d tagged tint_target but has a gradient/pattern -- ignored" % [key, fid])
		var pattern := await _build_pattern_arrays(doc, built["pattern_recipe_ids"], base_colors, paint, pattern_cache)
		job["pattern_images"] = pattern["images"]
		job["pattern_uv_scale"] = pattern["uv_scale"]

		# Color-variant bake: N siblings of the same geometry, differing only in `colors[idx]` for
		# every tint_target face -- one job, one SDF, one colour image per variant. See
		# .claude/docs/CREATURE_COLOR_VARIANTS.md.
		var variant_count := _effective_variant_count(doc, tint_target)
		var variant_colors: Array[Array] = []
		var names: Array[String] = []
		for variant_index in variant_count:
			var colors: Array[Color] = base_colors.duplicate()
			if variant_count > 1:
				var t := (float(variant_index) + 0.5) / float(variant_count)  # stratified, not pure-random -- offline bake, coverage over randomness
				var jitter_seed := hash("%s#%d" % [key, variant_index])  # stable AssetStore key + index, NEVER wall-clock/doc name -- re-exports of an unchanged doc stay pixel-identical
				var variant_color := SkinTonePalette.sample(t, jitter_seed)
				for idx in colors.size():
					if tint_target[idx]:
						colors[idx] = variant_color
			variant_colors.append(colors)
			var asset_name := base_asset_name if variant_count <= 1 else _unique_asset_name("%s__v%d" % [base_asset_name, variant_index], used_names)
			names.append(asset_name)
			items.append(AtlasPacker.Item.new(asset_name, job["bake_w"], job["bake_h"]))
			var vi := variant_index if variant_count > 1 else -1
			entries[asset_name] = AtlasManifest.Entry.new(asset_name, key, 0, Rect2i(), h,
				doc.render_category, doc.creature_facing, vi, doc.tile_period, doc.terrain_family,
				bounds.size, bounds.position)
		job["variant_colors"] = variant_colors
		jobs.append(job)
		job_names.append(names)
		done_steps += 1
		export_progress.emit(done_steps, total_steps)
		export_phase_progress.emit("prep", prep_count, keys.size())
		var variant_note := "" if variant_count <= 1 else "%d variants, " % variant_count
		export_item_logged.emit("prepped %s  (%ssdf %dx%d, color %dx%d%s, %d polygon(s))%s" % [
			base_asset_name, variant_note, job["sdf_render_w"], job["sdf_render_h"], job["color_bake_w"], job["color_bake_h"],
			"" if job["needs_hi_res_color"] else " [fast: flat, baked at sdf res]",
			(built["polygons"] as Array).size(), cache_tag])
		await get_tree().process_frame

	if items.is_empty():
		export_progress.emit(total_steps, total_steps)
		return true

	# --- Parallel bake phase (fresh-bake assets only -- cache hits already fully populated above):
	# one WorkerThreadPool task per asset (not a single group task) so each asset's own completion can
	# be detected and logged individually -- real per-item timing is exactly what a "why is this slow"
	# investigation needs, a single aggregate count can't show which specific asset is the bottleneck.
	# `bake_results[i]` is written by exactly one worker (its own `i`), never resized/appended to while
	# tasks are in flight -- safe without a Mutex. ---
	export_phase_progress.emit("bake", 0, jobs.size())
	if jobs.is_empty():
		export_item_logged.emit("all %d asset(s) served from cache -- no fresh bake needed" % items.size())
	else:
		export_item_logged.emit("baking %d asset(s) across %d worker thread(s)" % [jobs.size(), OS.get_processor_count()])
	var bake_results: Array[Dictionary] = []
	bake_results.resize(jobs.size())
	var task_ids: Array[int] = []
	for i in jobs.size():
		var job: Dictionary = jobs[i]
		var idx := i
		task_ids.append(WorkerThreadPool.add_task(func() -> void:
			if not cancel_requested:
				bake_results[idx] = AtlasBake.bake(job)))

	var task_done: Array[bool] = []
	task_done.resize(task_ids.size())
	var baked_done := 0
	while baked_done < task_ids.size() and not cancel_requested:
		for i in task_ids.size():
			if not task_done[i] and WorkerThreadPool.is_task_completed(task_ids[i]):
				task_done[i] = true
				baked_done += 1
				var r: Dictionary = bake_results[i]
				export_item_logged.emit("baked %s  (%d/%d)  own: sdf %dms + color %dms = %dms" % [
					(job_names[i] as Array)[0], baked_done, task_ids.size(),
					r.get("sdf_ms", -1), r.get("color_ms", -1), int(r.get("sdf_ms", 0)) + int(r.get("color_ms", 0))])
				export_phase_progress.emit("bake", baked_done, task_ids.size())
				export_progress.emit(mini(done_steps + baked_done, total_steps), total_steps)
		if baked_done < task_ids.size():
			await get_tree().process_frame
	for tid in task_ids:
		WorkerThreadPool.wait_for_task_completion(tid)
	if cancel_requested:
		last_failure = "cancelled"
		return false
	done_steps = mini(done_steps + jobs.size(), total_steps)
	export_progress.emit(done_steps, total_steps)

	for i in jobs.size():
		var names: Array = job_names[i]
		var colors: Array[Image] = bake_results[i]["colors"]
		for k in names.size():
			sdf_images[names[k]] = bake_results[i]["sdf"]  # one SDF, shared by every variant
			color_images[names[k]] = colors[k]
		if (jobs[i] as Dictionary).get("is_terrain", false):
			_check_terrain_coverage(bake_results[i]["sdf"], names[0])

	export_phase_progress.emit("write", 0, 1)
	var pack_cap := packing_cap(page_size)
	# A creature or terrain family renders from one page, so its members pack as one block.
	for item in items:
		var e: AtlasManifest.Entry = entries[item.key]
		item.group = AssetClassNaming.page_group(e.render_category, e.asset_name, e.variant_index,
			e.creature_facing, e.terrain_family)
	var packed := AtlasPacker.pack(items, pack_cap, PADDING_PX)
	for skipped_name in packed.skipped:
		export_item_logged.emit("SKIPPED %s: larger than one atlas page" % skipped_name)
	var page_count := 0
	var final_entries: Array[AtlasManifest.Entry] = []
	for placement in packed.placements:
		page_count = maxi(page_count, placement.page + 1)
		var entry: AtlasManifest.Entry = entries[placement.key]
		entry.page = placement.page
		entry.rect = placement.rect
		final_entries.append(entry)

	# Every terrain asset's atlas gutter must WRAP (to its own opposite edge) instead of edge-extend
	# (see AtlasWriter._wrap_extend's own doc comment) -- built from `entries`, not the prep loop's
	# local `is_terrain` var, so a cache-hit asset (which never runs that loop body this run) still
	# gets the right treatment; a fresh and a cached terrain always agree on render_category anyway
	# (a content-hash match already proves it, see this file's own top-of-function doc comment).
	var wrap_keys: Dictionary = {}
	for name: String in entries:
		if (entries[name] as AtlasManifest.Entry).render_category == AssetClassNaming.RENDER_CATEGORY_TERRAIN:
			wrap_keys[name] = true

	# The SDF pass reuses the exact SAME layout, scaled up by SDF_RENDER_MULTIPLIER (position, size,
	# page canvas, and padding gutter all scaled together) rather than a second AtlasPacker.pack()
	# call — see GamePreviewRenderer.hi_res_sdf_dims. `entry.rect`/`page_dims` below stay expressed in
	# the UNSCALED (packing) space regardless — `page_dims` divides the SDF page's own real (scaled)
	# size back down by the same multiplier, an EXACT recovery (every input was scaled by the same
	# integer, so Rect2i's integer math is exactly scale-equivariant) — so the manifest's numbers, and
	# the whole-asset export cache's `old_entry.rect`-as-packing-footprint assumption, are completely
	# unaffected by this resolution change; only the shipped PNG's own real pixel size grows.
	var sdf_render_multiplier := GamePreviewRenderer.SDF_RENDER_MULTIPLIER
	var sdf_render_placements := AtlasPacker.scale_placements(packed.placements, sdf_render_multiplier)
	var sdf_render_padding := PADDING_PX * sdf_render_multiplier
	var sdf_render_canvas_size := AtlasPacker.placements_extent(sdf_render_placements) + sdf_render_padding
	var sdf_pages := AtlasWriter.compose_pages(sdf_render_placements, sdf_images, page_count,
		sdf_render_canvas_size, sdf_render_padding, wrap_keys, PolygonSdf.SDF_FORMAT)
	# The color pass reuses the exact SAME layout, scaled up by COLOR_BAKE_MULTIPLIER (position, size,
	# page canvas, and padding gutter all scaled together) rather than a second AtlasPacker.pack()
	# call — see GamePreviewRenderer.color_bake_dims. The manifest still records the SDF-scale
	# page/rect numbers below (unchanged) — UV = rect / page_dims is the identical fraction either way.
	var color_multiplier := GamePreviewRenderer.COLOR_BAKE_MULTIPLIER
	var color_placements := AtlasPacker.scale_placements(packed.placements, color_multiplier)
	var color_padding := PADDING_PX * color_multiplier
	# A TIGHT canvas sized to the actual scaled content, not the nominal page_size cap (almost never
	# actually filled) times color_multiplier.
	var color_canvas_size := AtlasPacker.placements_extent(color_placements) + color_padding
	var color_pages := AtlasWriter.compose_pages(color_placements, color_images, page_count,
		color_canvas_size, color_padding, wrap_keys)
	# Crop each page down to its actual occupied content before writing — page_size stays only the
	# packing cap, not the shipped pixel size (see CLAUDE.md "Atlas Export").
	sdf_pages = AtlasWriter.trim_pages(sdf_pages, sdf_render_placements, sdf_render_padding)
	color_pages = AtlasWriter.trim_pages(color_pages, color_placements, color_padding)
	var page_dims: Array[Vector2i] = []
	for page in sdf_pages:
		page_dims.append(page.get_size() / sdf_render_multiplier)
	var sdf_written := AtlasWriter.write_pages(sdf_pages, target_dir, SDF_PAGE_BASE_NAME)
	var color_written := AtlasWriter.write_pages(color_pages, target_dir, COLOR_PAGE_BASE_NAME)
	var sdf_page_files: PackedStringArray = sdf_written["files"]
	var color_page_files: PackedStringArray = color_written["files"]
	var pages_err: Error = sdf_written["error"] if sdf_written["error"] != OK else color_written["error"]
	if pages_err != OK:
		DebugLog.line("[atlas] page write FAILED (%d)" % pages_err)
		export_item_logged.emit("FAILED to write an atlas page (error %d)" % pages_err)
	AtlasWriter.remove_stale_pages(target_dir, SDF_PAGE_BASE_NAME, sdf_page_files.size())
	AtlasWriter.remove_stale_pages(target_dir, COLOR_PAGE_BASE_NAME, color_page_files.size())
	for file in sdf_page_files + color_page_files:
		var import_err := AtlasWriter.ensure_import_params(target_dir.path_join(file), AtlasWriter.PAGE_IMPORT_PARAMS)
		if import_err != OK:
			export_item_logged.emit("WARNING: could not set import settings for %s (error %d)" % [file, import_err])

	var shader_err := _write_text(target_dir.path_join(SHADER_FILENAME), GamePreviewRenderer.CRISP_EDGE_ATLAS_SHADER_SRC)
	if shader_err != OK:
		DebugLog.line("[atlas] shader write FAILED (%d)" % shader_err)
	var wind_shader_err := _write_text(target_dir.path_join(WIND_SHADER_FILENAME), GamePreviewRenderer.CRISP_EDGE_ATLAS_WIND_SHADER_SRC)
	if wind_shader_err != OK:
		DebugLog.line("[atlas] wind shader write FAILED (%d)" % wind_shader_err)

	var exported_at := Time.get_datetime_string_from_system()
	var manifest_err := AtlasManifest.write(final_entries, sdf_page_files, color_page_files, pack_cap,
		page_dims, SHADER_FILENAME, GamePreviewRenderer.SDF_SPREAD_CELLS, exported_at, manifest_path,
		sdf_written["md5"], color_written["md5"])

	# Generates game-side StaticAssets/DynamicAssets render classes from the same manifest data --
	# see .claude/docs/GAME_ASSET_CLASSES.md. atlas_res_prefix is the res://-relative mount point of
	# target_dir as seen from inside the GAME project (can't be derived from an absolute path).
	var atlas_res_prefix := Settings.get_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_RES_PATH_PREFIX, SettingsKeys.DEFAULT_ATLAS_RES_PATH_PREFIX)
	var classes_err := AssetClassWriter.write(final_entries, page_dims, GamePreviewRenderer.SDF_SPREAD_CELLS,
		SHADER_FILENAME, WIND_SHADER_FILENAME,
		sdf_page_files, color_page_files, atlas_res_prefix, target_dir,
		GamePreviewRenderer.WIND_SPEED_DEFAULT, GamePreviewRenderer.WIND_STRENGTH_DEFAULT,
		GamePreviewRenderer.WIND_PHASE_SCALE_DEFAULT)
	if classes_err == OK:
		DebugLog.line("[atlas] asset classes -> %s" % target_dir)
	else:
		DebugLog.line("[atlas] asset classes FAILED (%d)" % classes_err)

	# Re-exports the marker-color shader + registry alongside the atlas — cheap, idempotent, so the
	# game always has the current texture contract too. This is now the ONE export action, so it
	# folds in what editor_shell._export_textures() used to do on its own trigger (see
	# .claude/docs/PREVIEW_CRISP_EDGES.md).
	var textures_dir := target_dir.path_join("textures")
	var textures_err := TextureExport.write(_library, textures_dir)
	if textures_err == OK:
		DebugLog.line("[atlas] textures -> %s" % textures_dir)
	else:
		DebugLog.line("[atlas] textures FAILED (%d) %s" % [textures_err, textures_dir])

	var skipped_count := packed.skipped.size()
	var summary := "[atlas] exported %d asset(s) across %d page(s) -> %s%s" % [
		final_entries.size(), page_count, target_dir,
		(" (%d skipped: too large)" % skipped_count) if skipped_count > 0 else ""]
	DebugLog.line(summary)

	var ok := pages_err == OK and shader_err == OK and wind_shader_err == OK and manifest_err == OK \
		and classes_err == OK and textures_err == OK
	last_failure = "" if ok else _failure_reason({"atlas page write": pages_err, "shader write": shader_err,
		"wind shader write": wind_shader_err, "manifest write": manifest_err, "asset classes write": classes_err,
		"textures write": textures_err}, target_dir)
	export_phase_progress.emit("write", 1, 1)
	export_item_logged.emit(summary.trim_prefix("[atlas] "))
	export_item_logged.emit("export finished: %s" % ("OK" if ok else "FAILED"))
	export_progress.emit(total_steps, total_steps)  # always land on exactly 100%, packing/writing included
	return ok


## The packing cap for a `page_size` setting. `page_size` caps the SHIPPED page -- what the game
## uploads to the GPU -- but packing runs in the packing space, which the SDF and colour pages then
## scale up by up to 4x; packing against `page_size` itself shipped pages 4x over it (16384 square at
## the 4096 default, past many GPUs' texture limit). Never below the largest sprite a bake can make
## plus its gutter, so no asset is ever skipped for a small setting (the page then ships a little over).
static func packing_cap(page_size: int) -> int:
	var finest := maxi(GamePreviewRenderer.SDF_RENDER_MULTIPLIER, GamePreviewRenderer.COLOR_BAKE_MULTIPLIER)
	return maxi(page_size / finest, GamePreviewRenderer.SDF_BAKE_MAX_CELLS + PADDING_PX * 2)


## Flags a terrain asset whose baked SDF does NOT fully cover its own tile square -- the single
## most likely terrain-authoring mistake (the base fill face doesn't actually span the full
## tile_period square), caught here as a warning log line instead of shipping as a mystery
## transparent gap once the game tiles the patch. Checks only the outermost texel ring (any texel
## whose encoded SDF value is basically "fully outside," `enc > 0.99` -- see PolygonSdf.bake's own
## `enc = clamp(d/spread*0.5+0.5, 0, 1)` encoding, where 1.0 means the boundary is at least a whole
## spread away) -- a covering fill's own edge sits ON the tile boundary, so a correctly
## authored terrain never reaches that value at the very edge.
func _check_terrain_coverage(sdf_img: Image, asset_name: String) -> void:
	var w := sdf_img.get_width()
	var h := sdf_img.get_height()
	for x in w:
		if sdf_img.get_pixel(x, 0).r > 0.99 or sdf_img.get_pixel(x, h - 1).r > 0.99:
			export_item_logged.emit("WARNING: terrain %s does not fully cover its tile" % asset_name)
			return
	for y in h:
		if sdf_img.get_pixel(0, y).r > 0.99 or sdf_img.get_pixel(w - 1, y).r > 0.99:
			export_item_logged.emit("WARNING: terrain %s does not fully cover its tile" % asset_name)
			return


## `key`'s cache fingerprint: its stored entry's `AssetStore.content_hash`, plus -- for an asset
## with hand-painted-texture faces -- every linked recipe's own content. A recipe lives in the
## TextureLibrary, not in the asset, so editing one left the asset's hash untouched and the cache
## kept shipping the old pattern's pixels.
func _cache_hash(store: AssetStore, key: String) -> int:
	var h := store.content_hash(key)
	var rids := store.pattern_recipe_ids(key)
	if rids.is_empty():
		return h
	var parts: Array = [h]
	for rid in rids:
		var recipe: TextureRecipe = _library.get_recipe(rid) if _library != null else null
		parts.append(hash(JSON.stringify(recipe.to_json())) if recipe != null else -1)
	return hash(parts)


## Attempts to recover `old_entry`'s previously-baked SDF+color pixels straight from the last run's
## written atlas pages, for a cache-hit asset (see run_export's own doc comment) -- `{"ok": false}` on
## any failure (page index out of range, page file missing/unreadable/no longer the MD5 the manifest
## recorded, or `old_entry.rect` no longer valid against that page -- e.g. a manually-cleared/
## corrupted target dir, or pages rewritten by an export whose manifest never landed), never a crash;
## the caller falls back to a full fresh bake for just that one asset. Both regions are derived purely
## from `old_entry.rect` (unscaled/packing space) scaled by each texture's own multiplier
## (GamePreviewRenderer.hi_res_sdf_dims / color_bake_dims's own exact relationship) -- no geometry
## recomputation needed for a cache hit at all. `old` is `AtlasManifest.read`'s dictionary.
static func _load_cached_images(old_entry: AtlasManifest.Entry, old: Dictionary, target_dir: String,
		page_cache: Dictionary) -> Dictionary:
	var sdf_pages: PackedStringArray = old["sdf_pages"]
	var color_pages: PackedStringArray = old["color_pages"]
	var sdf_md5: PackedStringArray = old["sdf_page_md5"]
	var color_md5: PackedStringArray = old["color_page_md5"]
	var page := old_entry.page
	if page < 0 or page >= mini(mini(sdf_pages.size(), color_pages.size()), mini(sdf_md5.size(), color_md5.size())):
		return {"ok": false}
	if sdf_md5[page].is_empty() or color_md5[page].is_empty():
		return {"ok": false}
	var sdf_multiplier := GamePreviewRenderer.SDF_RENDER_MULTIPLIER
	var sdf_rect := Rect2i(old_entry.rect.position * sdf_multiplier, old_entry.rect.size * sdf_multiplier)
	var sdf := AtlasWriter.load_cached_region(target_dir.path_join(sdf_pages[page]), sdf_rect, page_cache, sdf_md5[page])
	if not sdf["ok"]:
		return {"ok": false}
	var color_multiplier := GamePreviewRenderer.COLOR_BAKE_MULTIPLIER
	var color_rect := Rect2i(old_entry.rect.position * color_multiplier, old_entry.rect.size * color_multiplier)
	var color := AtlasWriter.load_cached_region(target_dir.path_join(color_pages[page]), color_rect, page_cache, color_md5[page])
	if not color["ok"]:
		return {"ok": false}
	return {"ok": true, "sdf": sdf["image"], "color": color["image"]}


## Builds PolygonSdf.bake_color's `pattern_images`/`pattern_uv_scale` arrays for `doc`, same
## order/indices as `colors`/`paint` and `pattern_ids` (== AtlasBoundarySampler.build(doc)'s own
## "pattern_recipe_ids" — independent of `paint` now, a face can have both, see CLAUDE.md
## "Hand-painted texture fill"). `cache` (shared across the whole run_export batch) memoizes one
## bake per (recipe id, tint) pair — the same recipe+tint combo reused across many faces/files only
## ever renders once. A face with no link, or a link that no longer resolves (recipe deleted from
## another session), gets a null image entry — PolygonSdf.bake_color falls back to the flat
## colors[]/paint[] swatch for those, same graceful degrade CanvasView's own live draw already has.
##
## A face with a valid `paint[i]` (gradient-tinted) bakes its pattern NEUTRAL (white) instead of
## `colors[i]` — PolygonSdf.bake_color's new composite branch applies the gradient as a per-pixel
## multiply itself, so baking any other tint in here would double-apply it. A flat-tinted face
## (no `paint[i]`) is unaffected, unchanged from before texture became an independent overlay: still
## baked with its own actual tint color via the shader's `paint_color` uniform, same as always.
func _build_pattern_arrays(doc: AssetDocument, pattern_ids: Array[int], colors: Array[Color],
		paint: Array[Callable], cache: Dictionary) -> Dictionary:
	var images: Array[Image] = []
	var uv_scale: Array[float] = []
	for i in pattern_ids.size():
		var rid: int = pattern_ids[i]
		var recipe: TextureRecipe = _library.get_recipe(rid) if rid != -1 and _library != null else null
		if recipe == null:
			images.append(null)
			uv_scale.append(0.0001)
			continue
		var gradient_tinted := i < paint.size() and paint[i].is_valid()
		var tint := Color.WHITE if gradient_tinted else colors[i]
		var cache_key := "%d:%s" % [rid, tint.to_html(true)]
		if not cache.has(cache_key):
			cache[cache_key] = await _pattern_baker.bake_now(recipe, tint)
		images.append(cache[cache_key])
		uv_scale.append(recipe.tiling / float(maxi(1, doc.px_per_cell)))
	return {"images": images, "uv_scale": uv_scale}


## Returns 1 (no variants) unless `doc` is a creature with `color_variant_count > 1` AND at least one
## face is a valid tint target -- avoids baking N pixel-identical images when variant_count is set but
## nothing is actually tagged to vary. See .claude/docs/CREATURE_COLOR_VARIANTS.md.
static func _effective_variant_count(doc: AssetDocument, tint_target: Array[bool]) -> int:
	if doc.render_category != AssetClassNaming.RENDER_CATEGORY_CREATURE:
		return 1
	if doc.color_variant_count <= 1:
		return 1
	for t in tint_target:
		if t:
			return doc.color_variant_count
	return 1


## Every asset key in the order assets CLAIM their name (`_unique_asset_name`: the first claimant of a
## name keeps it plain, a later one is suffixed): categorized before uncategorized, grid before SVG within
## each, then by key. An SVG asset and its Copy-as-Grid twin share a name (.claude/docs/SVG_ASSETS.md "The
## hidden _svg suffix"), so the plain game-facing name must never depend on store insertion order -- which
## flips between sessions, a loaded file being key-sorted and a new asset appended -- nor on an
## uncategorized twin: the asset the game uses keeps the name. Pure, testable without baking.
static func name_claim_order(store: AssetStore) -> Array[String]:
	var keys := store.all_keys()
	keys.sort_custom(func(a: String, b: String) -> bool:
		var rank_a := _claim_rank(store, a)
		var rank_b := _claim_rank(store, b)
		return a < b if rank_a == rank_b else rank_a < rank_b)
	return keys


static func _claim_rank(store: AssetStore, key: String) -> int:
	var uncategorized := 2 if store.render_category_of(key).is_empty() else 0
	return uncategorized + (1 if store.kind_of(key) == AssetDocument.KIND_SVG else 0)


## Auto-suffixes on asset-name collision (two different source files resolving to the same name)
## so the batch export keeps going rather than one asset silently overwriting the other. Records the
## suffixed name it hands out too, so a later asset literally named "a_2" cannot land on the "a_2" an
## earlier "a" collision already took.
func _unique_asset_name(name: String, used_names: Dictionary) -> String:
	var base := name if not name.is_empty() else "untitled"
	if not used_names.has(base):
		used_names[base] = 1
		return base
	var n: int = used_names[base]
	var suffixed := base
	while used_names.has(suffixed):
		n += 1
		suffixed = "%s_%d" % [base, n]
	used_names[base] = n
	used_names[suffixed] = 1
	DebugLog.line("[atlas] asset name collision: '%s' -> '%s'" % [base, suffixed])
	return suffixed


static func _write_text(path: String, text: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.close()
	return OK


static func _failure_reason(errors: Dictionary, target_dir: String) -> String:
	var parts: PackedStringArray = []
	for step: String in errors:
		var err: int = errors[step]
		if err != OK:
			parts.append("%s: %s" % [step, error_string(err)])
	return "%s (target: %s)" % [", ".join(parts), target_dir]
