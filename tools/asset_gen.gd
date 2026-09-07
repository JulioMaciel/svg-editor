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
## the Settings autoload (see tools/seed_terrain_demo.gd) -- no command does today, but `promote`
## is the natural place for an export trigger to land later.
##
## GOTCHA: the app holds the whole store in memory and rewrites library.svgartdb wholesale on save,
## so a save from an open editor AFTER a command here silently clobbers what was written. Close the
## editor, or reopen the store in it, before and after a run.

const COMMANDS := "import | render | preview | promote | delete | list"


func _ready() -> void:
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
	return _die("unknown command '%s' -- expected one of: %s" % [args[0], COMMANDS])


# --- commands ----------------------------------------------------------------------------------


## import <svg-file> <store-key> [--px N] [--tint a,b] [--name X]
## Parses the SVG, wraps it in an SVG-kind AssetDocument and writes it into the store. Deliberately
## leaves render_category/creature_facing EMPTY -- see `promote`.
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
	var key := positional[1]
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
	doc.name = _flag_string(flags, "name", key.get_file())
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
## carries. `--name` defaults to the destination key's own file part, which is what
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
	var category := _flag_string(flags, "category", "")
	if not category.is_empty() and not AssetClassNaming.RENDER_CATEGORIES.has(category):
		return _die("unknown --category '%s' -- expected one of: %s"
				% [category, ", ".join(AssetClassNaming.RENDER_CATEGORIES)])
	var facing := _flag_string(flags, "facing", "")
	if not facing.is_empty() and not AssetClassNaming.FACINGS.has(facing):
		return _die("unknown --facing '%s' -- expected one of: %s"
				% [facing, ", ".join(AssetClassNaming.FACINGS)])
	doc.name = _flag_string(flags, "name", dst.get_file())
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
