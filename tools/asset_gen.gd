extends Node
## Headless asset-generation CLI: import an SVG file into the real asset library, render any asset
## the way the game will show it, and promote an approved draft into a categorized game asset.
##
## Exists for the reference-image workflow in .claude/docs/ASSET_GENERATION.md -- an agent authoring
## an asset from a reference image needs to write geometry and then SEE it at game scale, and
## CLAUDE.md forbids launching the EXE for a visual check. Every command is a thin shell over
## already-shipped code (SvgImport.parse, AssetStoreIO, AssetPreviewRenderer); nothing here
## reimplements model or bake logic.
##
## Run: Godot_v4.7.1-stable_win64.exe --headless --path <project> res://tools/asset_gen.tscn -- <cmd> ...
## Or, much shorter: .\tools\asset_gen.ps1 <cmd> ...
##
## A scene rather than `--script` because that is this repo's convention for tools that may touch
## the Settings autoload (`--script` does not load autoloads; tests/run_tests.ps1 does the same) --
## no command does today, but `promote` is the natural place for an export trigger to land later.
##
## GOTCHA: the app holds the whole store in memory and rewrites library.svgartdb wholesale on save,
## so a save from an open editor AFTER a command here silently clobbers what was written. Close the
## editor, or reopen the store in it, before and after a run.

const COMMANDS := "import | render | preview | promote | delete | list | to-grid | build"


func _ready() -> void:
	DebugLog.sandbox("user://asset_gen_logs")  # a CLI run must not evict real sessions from _logs/
	get_tree().quit(_run(OS.get_cmdline_user_args()))


func _run(args: PackedStringArray) -> int:
	if args.is_empty():
		return _die("usage: asset_gen <%s> [args]  (see the header of tools/asset_gen.gd)" % COMMANDS)
	var rest := args.slice(1)
	match args[0]:
		"import": return _cmd_import(rest)
		"render": return _cmd_render(rest)
		"preview": return _cmd_preview(rest)
		"promote": return _cmd_promote(rest)
		"delete": return _cmd_delete(rest)
		"list": return _cmd_list(rest)
		"to-grid": return _cmd_to_grid(rest)
		"build": return _cmd_build(rest)
	return _die("unknown command '%s' -- expected one of: %s" % [args[0], COMMANDS])


# --- commands ----------------------------------------------------------------------------------


## import <svg-file> <store-key> [--px N] [--tint a,b] [--name X]
## Parses the SVG, wraps it in an SVG-kind AssetDocument and writes it into the store. Deliberately
## leaves render_category/creature_facing EMPTY -- see `promote`. An SVG asset's store key ends with a
## hidden "_svg" (SvgAssetKey): it is appended to <store-key> unless already there, `doc.name` defaults
## to the key's shown name, and the final key is printed -- later commands take that literal key.
func _cmd_import(args: PackedStringArray) -> int:
	var positional := _positional(args)
	if positional.size() < 2:
		return _die("usage: import <svg-file> <store-key> [--px N] [--tint a,b] [--name X]")
	var flags := _flags(args)
	var svg_path := ProjectSettings.globalize_path(positional[0])
	if not FileAccess.file_exists(svg_path):
		return _die("no such file: " + svg_path)
	var text := FileAccess.get_file_as_string(svg_path)
	if text.is_empty():
		return _die("empty or unreadable: " + svg_path)
	var key := SvgAssetKey.ensure(positional[1])
	var px := _flag_int(flags, "px", SettingsKeys.DEFAULT_PX_PER_CELL)

	var parsed := SvgImport.parse(text, px)
	var tree: SvgTree = parsed["tree"]
	var warnings: PackedStringArray = parsed["warnings"]
	for w in warnings:
		print("  warning: ", w)
	if tree.is_empty():
		return _die("parsed no nodes out of " + svg_path)

	var doc := AssetDocument.new()
	doc.make_svg()
	doc.px_per_cell = px
	doc.svg = tree
	doc.name = _flag_string(flags, "name", SvgAssetKey.doc_name(key, true))
	var tinted := _apply_tint_targets(tree, _flag_string(flags, "tint", ""))

	var store := _open_store()
	if store == null:
		return 1
	store.serialize(key, doc)
	if not _save_store(store):
		return 1
	var bounds := ExportBounds.compute(doc)
	print("imported %s -> %s  (%d nodes, export frame %dx%d cells, %d tint target(s))"
			% [svg_path.get_file(), key, tree.size(), bounds.size.x, bounds.size.y, tinted])
	return 0


## render <svg-file> <out.png> [--px N] [--px-per-cell N] [--bg #rrggbb]
## Straight from a file to a picture, never touching the store -- the fast iterate loop while an
## asset is still being drafted.
func _cmd_render(args: PackedStringArray) -> int:
	var positional := _positional(args)
	if positional.size() < 2:
		return _die("usage: render <svg-file> <out.png> [--px N] [--px-per-cell N] [--bg #rrggbb]")
	var flags := _flags(args)
	var svg_path := ProjectSettings.globalize_path(positional[0])
	if not FileAccess.file_exists(svg_path):
		return _die("no such file: " + svg_path)
	var px := _flag_int(flags, "px", SettingsKeys.DEFAULT_PX_PER_CELL)
	var parsed := SvgImport.parse(FileAccess.get_file_as_string(svg_path), px)
	var tree: SvgTree = parsed["tree"]
	var warnings: PackedStringArray = parsed["warnings"]
	for w in warnings:
		print("  warning: ", w)
	if tree.is_empty():
		return _die("parsed no nodes out of " + svg_path)
	var doc := AssetDocument.new()
	doc.make_svg()
	doc.px_per_cell = px
	doc.svg = tree
	return _write_preview(doc, positional[1], flags)


## preview <store-key> <out.png> [--px-per-cell N] [--bg #rrggbb]
func _cmd_preview(args: PackedStringArray) -> int:
	var positional := _positional(args)
	if positional.size() < 2:
		return _die("usage: preview <store-key> <out.png> [--px-per-cell N] [--bg #rrggbb]")
	var store := _open_store()
	if store == null:
		return 1
	var key := positional[0]
	if not store.has(key):
		return _die("no asset '%s' in the store (try: list)" % key)
	var doc := store.materialize(key)
	if doc == null:
		return _die("could not materialize " + key)
	return _write_preview(doc, positional[1], _flags(args))


## promote <src-key> <dst-key> [--category C] [--facing F] [--variants N] [--name X]
## Copies an approved draft to its real home and stamps the game metadata a draft deliberately never
## carries. `--name` defaults to the destination key's own file part (an SVG asset's hidden "_svg"
## stripped -- the destination key gets it appended, like `import`), which is what
## AssetClassNaming.creature_family_from_name reads to derive the codegen family.
func _cmd_promote(args: PackedStringArray) -> int:
	var positional := _positional(args)
	if positional.size() < 2:
		return _die("usage: promote <src-key> <dst-key> [--category C] [--facing F] [--variants N] [--name X]")
	var flags := _flags(args)
	var store := _open_store()
	if store == null:
		return 1
	var src := positional[0]
	var dst := positional[1]
	if not store.has(src):
		return _die("no asset '%s' in the store (try: list)" % src)
	var doc := store.materialize(src)
	if doc == null:
		return _die("could not materialize " + src)
	if doc.is_svg():
		dst = SvgAssetKey.ensure(dst)
	var category := _flag_string(flags, "category", "")
	if not category.is_empty() and not AssetClassNaming.RENDER_CATEGORIES.has(category):
		return _die("unknown --category '%s' -- expected one of: %s"
				% [category, ", ".join(AssetClassNaming.RENDER_CATEGORIES)])
	var facing := _flag_string(flags, "facing", "")
	if not facing.is_empty() and not AssetClassNaming.FACINGS.has(facing):
		return _die("unknown --facing '%s' -- expected one of: %s"
				% [facing, ", ".join(AssetClassNaming.FACINGS)])
	doc.name = _flag_string(flags, "name", SvgAssetKey.doc_name(dst, doc.is_svg()))
	doc.render_category = category
	doc.creature_facing = facing
	doc.color_variant_count = _flag_int(flags, "variants", 0)
	store.serialize(dst, doc)
	if not _save_store(store):
		return 1
	print("promoted %s -> %s  (name=%s category=%s facing=%s variants=%d)"
			% [src, dst, doc.name, doc.render_category, doc.creature_facing, doc.color_variant_count])
	return 0


## delete <store-key> [<store-key> ...]
func _cmd_delete(args: PackedStringArray) -> int:
	var positional := _positional(args)
	if positional.is_empty():
		return _die("usage: delete <store-key> [<store-key> ...]")
	var store := _open_store()
	if store == null:
		return 1
	var removed := 0
	for key in positional:
		if store.delete(key):
			removed += 1
			print("deleted ", key)
		else:
			print("  not found: ", key)
	if removed > 0 and not _save_store(store):
		return 1
	return 0


## list [key-prefix]
func _cmd_list(args: PackedStringArray) -> int:
	var positional := _positional(args)
	var prefix := positional[0] if positional.size() > 0 else ""
	var store := _open_store()
	if store == null:
		return 1
	var shown := 0
	for key in store.all_keys():
		if not prefix.is_empty() and not key.begins_with(prefix):
			continue
		var doc := store.materialize(key)
		if doc == null:
			continue
		var bounds := ExportBounds.compute(doc)
		print("%-40s %-5s %-10s %-2s %dx%d cells"
				% [key, "svg" if doc.is_svg() else "grid", doc.render_category,
					doc.creature_facing, bounds.size.x, bounds.size.y])
		shown += 1
	print("%d asset(s)%s" % [shown, "" if prefix.is_empty() else " under '%s'" % prefix])
	return 0


## to-grid <svg-key> <out-dir> [--px-per-cell N] [--no-render x]
## Runs SvgGridPipeline (the exact Copy as Grid / Paste as Grid conversion) on a stored SVG asset in
## memory -- never touches the store -- and writes side-by-side preview PNGs plus a console report:
## the pipeline summary and per-stage times, every warning, a rough pixel-level silhouette mismatch
## between the two renders, and downstream-cost proxies (`_print_grid_metrics`). Exists to
## sanity-check the conversion's faithfulness against real library assets without
## launching the EXE (CLAUDE.md's no-launch rule) or writing to library.svgartdb -- a thin shell over
## SvgGridPipeline + AssetPreviewRenderer, same as every other command here.
func _cmd_to_grid(args: PackedStringArray) -> int:
	var positional := _positional(args)
	if positional.size() < 2:
		return _die("usage: to-grid <svg-key> <out-dir> [--px-per-cell N]")
	var store := _open_store()
	if store == null:
		return 1
	var key := positional[0]
	if not store.has(key):
		return _die("no asset '%s' in the store (try: list)" % key)
	var src := store.materialize(key)
	if src == null or not src.is_svg():
		return _die("'%s' is not an SVG asset" % key)

	var t0 := Time.get_ticks_msec()
	var result := SvgGridPipeline.run(src)
	var elapsed := Time.get_ticks_msec() - t0
	var doc: AssetDocument = result["doc"]
	if doc == null:
		var fail_warnings: Array[String] = result["warnings"]
		return _die("conversion failed: %s" % ", ".join(fail_warnings))
	var report: Dictionary = result["report"]
	print("%s: %s, %d ms %s" % [key, SvgGridPipeline.summary_line(report), elapsed, str(report["ms"])])
	var warnings: Array[String] = result["warnings"]
	for w in warnings:
		print("  warning: ", w)
	if _flags(args).has("no-render"):  # timing runs -- the per-pixel mismatch below takes minutes
		_print_grid_metrics(doc)
		return 0

	var px := _flag_int(_flags(args), "px-per-cell", 32)
	var bg := AssetPreviewRenderer.DEFAULT_BG
	var svg_img := AssetPreviewRenderer.render(src, px, bg)
	# Same pixels per SOURCE cell on both sides, so the two renders line up for the mismatch count.
	var grid_img := AssetPreviewRenderer.render(doc, maxi(1, roundi(float(px) / float(report["scale"]))), bg)

	var out_dir := ProjectSettings.globalize_path(positional[1])
	DirAccess.make_dir_recursive_absolute(out_dir)
	var name := SvgAssetKey.shown(key.get_file())  # not "maga_svg_svg.png" for the key "maga_svg"
	var svg_path := out_dir.path_join(name + "_svg.png")
	var grid_path := out_dir.path_join(name + "_grid.png")
	svg_img.save_png(svg_path)
	grid_img.save_png(grid_path)

	print("wrote %s" % svg_path)
	print("wrote %s" % grid_path)
	# Only meaningful when the two frames line up pixel for pixel. A scaled conversion's frame carries
	# ExportBounds' fixed 1-cell slack at a different relative size, so its render is offset and the
	# top-left-aligned count below would mostly measure that offset.
	if svg_img.get_size() == grid_img.get_size():
		print("mismatch: %.2f%%" % (_silhouette_mismatch(svg_img, grid_img, bg) * 100.0))
	else:
		print("mismatch: n/a -- renders differ in size (%s vs %s); compare the PNGs by eye" % [
			svg_img.get_size(), grid_img.get_size()])
	_print_grid_metrics(doc)
	return 0


## Post-conversion size and downstream-cost proxies for the converted grid doc -- the acceptance
## numbers for changes to the SVG -> grid pipeline (see .claude/docs/SVG_ASSETS.md): the export
## frame, compound-shape counts (a holed outline becomes one compound of hole-free pieces), and one
## cold whole-document Simplify plan at its default strength.
func _print_grid_metrics(doc: AssetDocument) -> void:
	var frame := ExportBounds.compute(doc)
	var parts := CompoundOps.parts_by_primary(doc)
	var part_count := 0
	for primary: int in parts:
		part_count += (parts[primary] as Array).size()
	print("grid: frame %dx%d cells, px/cell %d, %d vertices, %d edges, %d faces, %d compound part(s) in %d shape(s)" % [
		frame.size.x, frame.size.y, doc.px_per_cell, doc.vertices.size(), doc.edges.size(),
		doc.faces.ids().size(), part_count, parts.size()])

	var ids: Array[int] = []
	for fid in doc.faces.ids():
		ids.append(fid)
	var t0 := Time.get_ticks_msec()
	var plan := ShapeSimplify.plan(doc, ids, ShapeSimplify.DEFAULT_STRENGTH, null, false)
	print("simplify @%d%%: %d -> %d vertices over %d shapes, %d skipped large, %d ms (cold, not applied)" % [
		int(ShapeSimplify.DEFAULT_STRENGTH), int(plan["before"]), int(plan["after"]), int(plan["shapes"]),
		int(plan["skipped_large"]), Time.get_ticks_msec() - t0])


## Fraction of the two images' overlapping region where one render is "painted" (its color differs
## from `bg`) and the other isn't -- a rough, resolution-dependent proxy for how much the fitted
## silhouette moved, not an exact metric. Compares against `bg` rather than alpha because
## SdfComposite.compose always writes fully-opaque pixels (background included).
func _silhouette_mismatch(a: Image, b: Image, bg: Color) -> float:
	var w := mini(a.get_width(), b.get_width())
	var h := mini(a.get_height(), b.get_height())
	if w == 0 or h == 0:
		return 1.0
	var diff := 0
	for y in h:
		for x in w:
			var painted_a := _color_distance(a.get_pixel(x, y), bg) > 0.05
			var painted_b := _color_distance(b.get_pixel(x, y), bg) > 0.05
			if painted_a != painted_b:
				diff += 1
	return float(diff) / float(w * h)


## Plain Euclidean RGB distance -- Color has no built-in `distance_to` (unlike Vector2/3).
func _color_distance(a: Color, b: Color) -> float:
	var dr := a.r - b.r
	var dg := a.g - b.g
	var db := a.b - b.b
	return sqrt(dr * dr + dg * dg + db * db)


## build <spec.json> <store-key> [--replace 1] [--preview out.png] [--px-per-cell N] [--bg #rrggbb]
## Builds a GRID asset from a piece spec (features/piece_builder.gd) and writes it into <store-key>,
## keeping that key's px_per_cell. Refuses to overwrite an asset that already has shapes unless
## --replace 1: an edit made in the editor since the last build must never vanish silently.
func _cmd_build(args: PackedStringArray) -> int:
	var pos := _positional(args)
	if pos.size() != 2:
		return _die("usage: build <spec.json> <store-key> [--replace 1] [--preview out.png]")
	var flags := _flags(args)
	var spec_path := pos[0]
	if not FileAccess.file_exists(spec_path):
		return _die("no spec file at %s" % spec_path)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(spec_path))
	if not (parsed is Dictionary):
		return _die("%s is not a JSON object" % spec_path)
	var spec: Dictionary = parsed
	var key := pos[1]
	var store := _open_store()
	if store == null:
		return 1
	var previous: AssetDocument = store.materialize(key) if store.has(key) else null
	if previous != null and not previous.faces.ids().is_empty() and _flag_string(flags, "replace", "0") != "1":
		return _die("%s already has %d shapes; pass --replace 1 to rebuild it" % [key, previous.faces.ids().size()])
	var doc := AssetDocument.new()
	doc.name = key
	if previous != null:
		doc.px_per_cell = previous.px_per_cell
	for warning in PieceBuilder.populate(doc, spec):
		print("warning: %s" % warning)
	store.serialize(key, doc)
	if not _save_store(store):
		return 1
	print("built %s: %d layers, %d shapes, %d vertices, export frame %s" % [
		key, doc.layers.order().size(), doc.faces.ids().size(), doc.vertices.size(),
		str(ExportBounds.compute(doc).size)])
	if flags.has("preview"):
		return _write_preview(doc, str(flags["preview"]), flags)
	return 0


# --- helpers -----------------------------------------------------------------------------------


func _write_preview(doc: AssetDocument, out_path: String, flags: Dictionary) -> int:
	var px_per_cell := _flag_int(flags, "px-per-cell", 32)
	var bg := AssetPreviewRenderer.DEFAULT_BG
	var bg_hex := _flag_string(flags, "bg", "")
	if not bg_hex.is_empty():
		if not Color.html_is_valid(bg_hex):
			return _die("--bg '%s' is not a valid html color" % bg_hex)
		bg = Color.html(bg_hex)
	var img := AssetPreviewRenderer.render(doc, px_per_cell, bg)
	var absolute := ProjectSettings.globalize_path(out_path)
	DirAccess.make_dir_recursive_absolute(absolute.get_base_dir())
	var err := img.save_png(absolute)
	if err != OK:
		return _die("could not write %s (error %d)" % [absolute, err])
	print("wrote %s  (%dx%d)" % [absolute, img.get_width(), img.get_height()])
	return 0


## Turns `--tint a,b` into SvgNode.tint_target flags, matched against node NAMES (which SvgImport
## takes from each element's `id` attribute). Warns per unmatched name rather than failing: a
## generator that renamed a shape should hear about it, but the asset itself is still valid.
func _apply_tint_targets(tree: SvgTree, names: String) -> int:
	if names.strip_edges().is_empty():
		return 0
	var wanted := {}
	for raw in names.split(",", false):
		wanted[raw.strip_edges()] = false
	var hits := 0
	for id in tree.ids():
		var n := tree.get_node(id)
		if n == null or not wanted.has(n.name):
			continue
		# A gradient silently cancels tint_target on the SVG side (features/svg_flatten.gd:235), so
		# a tinted node that carries one would export as an untinted asset with no warning at all.
		if n.gradient != null:
			print("  warning: --tint '%s' ignored -- the node has a gradient, which cancels tinting" % n.name)
			continue
		n.tint_target = true
		wanted[n.name] = true
		hits += 1
	for name: String in wanted:
		if not bool(wanted[name]):
			print("  warning: --tint '%s' matched no node id in the SVG" % name)
	return hits


## Null (with the error already printed) when the store cannot be read -- every caller returns 1.
func _open_store() -> AssetStore:
	var store := AssetStoreIO.open(SettingsKeys.DEFAULT_STORE_PATH)
	if store == null:
		_die("could not read the asset store at " + SettingsKeys.DEFAULT_STORE_PATH)
	return store


func _save_store(store: AssetStore) -> bool:
	var err := AssetStoreIO.save(store, SettingsKeys.DEFAULT_STORE_PATH)
	if err != OK:
		_die("could not write the asset store (error %d)" % err)
		return false
	return true


## Every argument that is not a `--flag` or a flag's value.
func _positional(args: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	var i := 0
	while i < args.size():
		if args[i].begins_with("--"):
			i += 2
			continue
		out.append(args[i])
		i += 1
	return out


## `--key value` pairs. A trailing `--key` with no value is recorded as an empty string.
func _flags(args: PackedStringArray) -> Dictionary:
	var out := {}
	var i := 0
	while i < args.size():
		if args[i].begins_with("--"):
			out[args[i].substr(2)] = args[i + 1] if i + 1 < args.size() else ""
			i += 2
			continue
		i += 1
	return out


func _flag_string(flags: Dictionary, key: String, fallback: String) -> String:
	if not flags.has(key):
		return fallback
	var value: String = flags[key]
	return fallback if value.is_empty() else value


func _flag_int(flags: Dictionary, key: String, fallback: int) -> int:
	var text := _flag_string(flags, key, "")
	return int(text) if text.is_valid_int() else fallback


## Prints to stderr and yields the failure exit code, so every failing branch reads `return _die(...)`
## and the ONE quit lives in _ready.
func _die(message: String) -> int:
	printerr(message)
	return 1
