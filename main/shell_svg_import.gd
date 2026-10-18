class_name ShellSvgImport
extends RefCounted
## Bringing SVG into the editor: Paste SVG (into an open SVG / grid asset, or a new one), Paste as Grid, the Trace Image result,
## the "Open SVG" file handler and the empty SVG asset. A friend of EditorShell: each path ends in the shell's mint / adopt
## sequence. .claude/docs/SVG_ASSETS.md

const PASTED_BASE := "pasted"  # the asset-pair base a pasted SVG lands under (`pasted_svg` + `pasted`)

const TRACED_BASE := "traced"  # ... and a Trace Image result (`traced_svg` + `traced`; RASTER_TRACE.md)

var _shell: EditorShell


func _init(owner: EditorShell) -> void:
	_shell = owner


## Ctrl+Shift+V / "Paste SVG": SVG markup off the OS clipboard (SVG_ASSETS.md). An open SVG document takes it as new nodes
## (one undo step); an open GRID asset takes its converted shapes on the active layer (`_land_svg_in_grid`, one undo
## step); with nothing open it gets a brand-new asset via the mint-key / adopt sequence. Not folded into
## `EditCommandsController.paste`, which arbitrates the in-process clipboards.
func paste() -> void:
	var px_per_cell := _shell._doc.px_per_cell if _shell._doc != null else SettingsKeys.DEFAULT_PX_PER_CELL
	var parsed := SvgSource.from_clipboard(px_per_cell)
	if parsed.is_empty():
		return
	var tree: SvgTree = parsed["tree"]
	var warnings: PackedStringArray = parsed["warnings"]

	if _shell._doc != null and _shell._doc.is_svg():
		_shell._ctx.begin_change()
		_shell._svg_selection.select_many(_shell._doc.svg.graft(tree))
		_shell._ctx.end_change()
		_shell._svg_tree.after_change()
	elif _shell._doc != null:
		land_in_grid(tree)
		return
	else:
		var doc := AssetDocument.new()
		doc.make_svg()
		doc.px_per_cell = px_per_cell
		doc.svg = tree
		var key := _shell._mint_key(doc, "pasted")
		_shell._adopt_new_asset(doc, key)
	DebugLog.line("[svg] pasted %d node(s)%s" % [
		tree.size(), "" if warnings.is_empty() else " -- " + ", ".join(warnings)])


## `_paste_svg` into the open GRID asset: `SvgGridPaste` converts `tree` at the asset's own cell size (holes stay rings,
## nothing runs before the conversion) and lands it on the active layer as ONE undo step, the new shapes and Lines
## selected. Refused (status line + log, no undo step) when the grid can hold nothing of it. Split out so the headless
## runner, which has no OS clipboard, can drive it.
func land_in_grid(tree: SvgTree) -> void:
	await ShellBusy.run(_shell, "Paste SVG: working...", Signal(), _land_in_grid_now.bind(tree))


func _land_in_grid_now(tree: SvgTree) -> void:
	var plan := SvgGridPaste.plan(tree, _shell._doc)
	var refusal: String = plan["refusal"]
	if not refusal.is_empty():
		DebugLog.line("[svg] paste into grid refused: %s" % refusal)
		_shell._status.set_action_result("Paste SVG: %s" % refusal)
		return
	var layer := _shell._ctx.active_layer
	_shell._ctx.begin_change()
	var ids := SvgGridPaste.land(_shell._doc, plan["grid"], layer)
	_shell._ctx.end_change()
	_shell._ctx.select_result(ids)
	var report: Dictionary = plan["report"]
	var warnings: Array[String] = plan["warnings"]
	var text := "%d shape(s), %d hole(s), %d Line(s)" % [
		(ids["faces"] as Array).size(), int(report["holes"]), (ids["lines"] as Array).size()]
	DebugLog.line("[svg] pasted into L%d: %s%s" % [
		layer, text, "" if warnings.is_empty() else " -- " + ", ".join(warnings)])
	_shell._status.set_action_result("Pasted SVG: %s" % text)


## Ctrl+Alt+V / "Paste as Grid": the pasted SVG is stored as its own asset (the lossless source) but never ADOPTED -- its
## `SvgGridPipeline` conversion beside it (`AssetStore.unique_pair_base`) is what opens. Always mints, never grafts into
## an open SVG doc.
func paste_as_grid() -> void:
	var px_per_cell := trace_px_per_cell()
	# A raster on the clipboard (no text) is traced instead: the Trace Image workspace (RASTER_TRACE.md).
	if DisplayServer.clipboard_get().strip_edges().is_empty() and DisplayServer.clipboard_has_image():
		_shell._trace.open_with_clipboard(px_per_cell)
		return
	var parsed := SvgSource.from_clipboard(px_per_cell)
	if parsed.is_empty():
		return
	land_as_grid(parsed["tree"], px_per_cell)


## The cell size a traced image lands at: the open asset's own, so a trace matches what is already drawn.
func trace_px_per_cell() -> int:
	return _shell._doc.px_per_cell if _shell._doc != null else SettingsKeys.DEFAULT_PX_PER_CELL


## The workspace's Accept: the traced tree lands as the `traced_svg` source and its grid conversion `traced` opens.
func on_trace_applied(tree: SvgTree, px_per_cell: int) -> void:
	land_as_grid(tree, px_per_cell, TRACED_BASE)


## `_paste_svg_as_grid` past the clipboard read: stores `tree` as a new SVG asset, converts it beside itself and opens the
## conversion (split out: the headless runner has no OS clipboard). `base` names the pair ("pasted" for SVG markup,
## "traced" for a Trace Image result).
func land_as_grid(tree: SvgTree, px_per_cell: int, base: String = PASTED_BASE) -> void:
	await ShellBusy.run(_shell, "Paste as Grid: working...", Signal(), _land_as_grid_now.bind(tree, px_per_cell, base))


func _land_as_grid_now(tree: SvgTree, px_per_cell: int, base: String) -> void:
	_shell._save()  # flush first -- the outgoing doc may be an unwritten untitled that unique_pair_base must see
	var src := AssetDocument.new()
	src.make_svg()
	src.px_per_cell = px_per_cell
	src.svg = tree
	# The pair shares one name: the source's key is "<base>_svg", its conversion lands on "<base>".
	var key := SvgAssetKey.stored(_shell._store.unique_pair_base(base))
	src.name = SvgAssetKey.doc_name(key, true)
	_shell._store.serialize(key, src)
	_shell._mark_dirty()
	DebugLog.line("[svg] pasted %d node(s) as grid source %s" % [tree.size(), key])
	var grid_key := _shell._assets.convert_svg_asset(src, key)
	if grid_key.is_empty():
		_shell._assets.refresh_filesystem()  # the SVG source still landed
		return
	_shell._adopt_document(_shell._store.materialize(grid_key), grid_key)


## The "Open SVG" file handler: reads an .svg from disk and mints it as a new asset named after the file (new artwork,
## never grafted into the open document).
func open_path(path: String) -> void:
	var px_per_cell := Settings.get_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_PX_PER_CELL, SettingsKeys.DEFAULT_PX_PER_CELL)
	var parsed := SvgSource.from_file(path, px_per_cell)
	if parsed.is_empty():
		return
	var tree: SvgTree = parsed["tree"]
	var warnings: PackedStringArray = parsed["warnings"]

	_shell._save()  # flush first -- the outgoing doc may be an unwritten untitled that _mint_key must see
	var doc := AssetDocument.new()
	doc.make_svg()
	doc.px_per_cell = px_per_cell
	doc.svg = tree
	var key := _shell._mint_key(doc, SvgSource.key_base(path))
	_shell._adopt_new_asset(doc, key)
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, key)
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_SVG_DIR, path.get_base_dir())
	_shell._window_state.ensure_fits_ui()
	DebugLog.line("[svg] opened %s -> %s (%d node(s))%s" % [
		path, key, tree.size(), "" if warnings.is_empty() else " -- " + ", ".join(warnings)])


## Creates an empty SVG-kind asset -- the "author one from scratch" path, alongside _paste_svg's
## "bring one in". Mirrors _new_document exactly other than the kind.
func new_document() -> void:
	_shell._save()  # flush first -- the outgoing doc may be an unwritten untitled that _mint_key must see
	var doc := AssetDocument.new()
	doc.make_svg()
	doc.px_per_cell = Settings.get_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_PX_PER_CELL, SettingsKeys.DEFAULT_PX_PER_CELL)
	var key := _shell._mint_key(doc, "untitled")
	_shell._adopt_new_asset(doc, key)
	_shell._window_state.ensure_fits_ui()
	DebugLog.line("[svg] new SVG asset %s" % key)
