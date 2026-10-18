extends "res://tests/framework/shell_test_case.gd"
## AssetLibraryController: Assets-column store ops -- delete, Recycle Bin, Copy as Grid / Update Grid, SVG key
## suffix on rename / duplicate / restore, render category.


## The undo stack belongs to the OPEN document -- editing another asset's render category must not
## push its JSON here, or Ctrl+Z would stamp that asset over what is on screen.
func test_render_category_on_another_asset_pushes_nothing() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("other", AssetDocument.new())
	var v := shell._history.version()
	shell._assets.apply_render_category("other", "prop", "")
	assert_eq(shell._history.version(), v)
	shell._assets.apply_render_category(shell._current_key, "prop", "")
	assert_ne(shell._history.version(), v)
	shell._undo()
	assert_eq(shell._doc.render_category, "")



## --- Assets panel delete / boot document ----------------------------------------------------------

## Real bug: deleting the open "untitled" minted a fresh blank under the key it had just freed, so the
## row never went away. The open asset's neighbour opens instead.
func test_deleting_the_open_asset_opens_its_neighbour() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", AssetDocument.new())
	var first := shell._current_key
	shell._assets.on_delete(first)
	assert_false(shell._store.has(first))
	assert_eq(shell._current_key, "zeta")
	assert_eq(shell._store.size(), 1)


func test_deleting_the_only_asset_starts_a_blank_one() -> void:
	var shell := await _mount_shell()
	shell._assets.on_delete(shell._current_key)
	assert_eq(shell._store.size(), 1)
	assert_true(shell._store.has(shell._current_key))


func test_deleting_another_asset_keeps_the_open_one() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", AssetDocument.new())
	var open_key := shell._current_key
	shell._assets.on_delete("zeta")
	assert_false(shell._store.has("zeta"))
	assert_eq(shell._current_key, open_key)


## --- Recycle Bin (.claude/docs/RECYCLE_BIN.md) ---------------------------------------------------

func _drawn_doc() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(2, 2))
	return doc


## The open asset's latest edits (still inside the autosave debounce) go to the bin with it.
func test_deleting_the_open_drawn_asset_bins_it_with_its_unsaved_edits() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", AssetDocument.new())
	var key := shell._current_key
	var layer: int = shell._doc.layers.order()[0]
	TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer, Color.RED)
	shell._assets.on_delete(key)
	assert_false(shell._store.has(key))
	assert_eq(shell._current_key, "zeta")
	assert_eq(shell._store.bin.size(), 1)
	var e := shell._store.bin.entry(shell._store.bin.ids()[0])
	assert_eq(e["key"], key)
	var binned := AssetDocument.new()
	binned.from_json(e["doc"])
	assert_eq(binned.faces.size(), 1)


func test_deleting_a_blank_asset_skips_the_bin() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", AssetDocument.new())
	shell._assets.on_delete("zeta")
	assert_false(shell._store.has("zeta"))
	assert_eq(shell._store.bin.size(), 0)


## Persisted with the store, so the bin survives a restart.
func test_the_bin_is_saved_with_the_store() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", _drawn_doc())
	shell._assets.on_delete("zeta")
	var reloaded := AssetStoreIO.open(shell._store_path())
	assert_not_null(reloaded)
	assert_eq(reloaded.bin.size(), 1)
	assert_false(reloaded.has("zeta"))


func test_restore_puts_the_asset_back_without_switching_the_open_one() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", _drawn_doc())
	var open_key := shell._current_key
	shell._assets.on_delete("zeta")
	var id: int = shell._store.bin.ids()[0]
	shell._assets.on_bin_restore([id] as Array[int], false)
	assert_true(shell._store.has("zeta"))
	assert_eq(shell._store.bin.size(), 0)
	assert_eq(shell._current_key, open_key)
	assert_eq(AssetStoreIO.open(shell._store_path()).bin.size(), 0)


func test_purge_drops_the_entry_for_good() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", _drawn_doc())
	shell._assets.on_delete("zeta")
	shell._assets.on_bin_purge(shell._store.bin.ids())
	assert_eq(shell._store.bin.size(), 0)
	assert_false(shell._store.has("zeta"))
	assert_eq(AssetStoreIO.open(shell._store_path()).bin.size(), 0)


func test_the_open_bin_popup_follows_a_restore() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", _drawn_doc())
	shell._assets.on_delete("zeta")
	shell._assets.on_recycle_bin_requested(Rect2(0.0, 0.0, 28.0, 28.0))
	assert_true(shell._assets.bin_popup.visible)
	assert_eq(shell._assets.bin_popup.bin_rows().size(), 1)
	shell._assets.on_bin_restore(shell._store.bin.ids(), false)
	assert_eq(shell._assets.bin_popup.bin_rows().size(), 0)
	shell._assets.bin_popup.hide()


func test_delete_restore_and_purge_log_their_lines() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", _drawn_doc())
	shell._store.serialize("blank", AssetDocument.new())
	LogCapture.start()
	shell._assets.on_delete("zeta")
	shell._assets.on_delete("blank")
	var id: int = shell._store.bin.ids()[0]
	shell._assets.on_recycle_bin_requested(Rect2(0.0, 0.0, 28.0, 28.0))
	shell._assets.on_bin_restore([id] as Array[int], false)
	shell._assets.on_delete("zeta")
	var id2: int = shell._store.bin.ids()[0]
	shell._assets.on_bin_purge([id2] as Array[int])
	shell._assets.bin_popup.hide()
	assert_eq(LogCapture.lines("[fs] deleted"), PackedStringArray([
		"[fs] deleted zeta bin=#%d dropped=0" % id,
		"[fs] deleted blank bin=- dropped=1",
		"[fs] deleted zeta bin=#%d dropped=0" % id2,
	]))
	assert_eq(LogCapture.lines("[bin]"), PackedStringArray([
		"[bin] open n=1",
		"[bin] restored #%d zeta -> zeta" % id,
		"[bin] purged #%d zeta" % id2,
	]))


func test_restore_and_open_switches_to_the_restored_asset() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", _drawn_doc())
	shell._assets.on_delete("zeta")
	shell._assets.on_recycle_bin_requested(Rect2(0.0, 0.0, 28.0, 28.0))
	shell._assets.on_bin_restore(shell._store.bin.ids(), true)
	assert_eq(shell._current_key, "zeta")
	assert_false(shell._assets.bin_popup.visible)


func test_a_folder_delete_restores_as_one_group() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("props/a", _drawn_doc())
	shell._store.serialize("props/b", _drawn_doc())
	shell._assets.on_delete("props")
	assert_size(shell._store.bin.list_grouped(), 1)
	LogCapture.start()
	shell._assets.on_bin_restore(shell._store.bin.ids(), false)
	assert_true(shell._store.has("props/a"))
	assert_true(shell._store.has("props/b"))
	assert_eq(LogCapture.lines("[bin]"), PackedStringArray(["[bin] restored n=2 renamed=0"]))
	assert_eq(shell._status._action_result.text, "Restored 2 assets")


func test_empty_bin_purges_everything_and_saves() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("a", _drawn_doc())
	shell._store.serialize("b", _drawn_doc())
	shell._assets.on_delete("a")
	shell._assets.on_delete("b")
	LogCapture.start()
	shell._assets.on_bin_empty()
	assert_eq(shell._store.bin.size(), 0)
	assert_eq(AssetStoreIO.open(shell._store_path()).bin.size(), 0)
	assert_eq(LogCapture.lines("[bin]"), PackedStringArray(["[bin] emptied n=2"]))
	assert_eq(shell._status._action_result.text, "Emptied the Recycle Bin (2 assets deleted forever)")
	assert_eq(shell._filesystem._bin_glyph.count, 0)


## A delete says where the asset went, badges the bin button and pulses it.
func test_a_delete_reports_to_the_status_bar_and_pulses_the_bin() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", _drawn_doc())
	shell._assets.on_delete("zeta")
	assert_eq(shell._status._action_result.text, "Moved zeta to the Recycle Bin")
	assert_eq(shell._filesystem._bin_glyph.count, 1)
	assert_gt(shell._filesystem._bin_glyph.pulse, 0.0)
	shell._store.serialize("blank", AssetDocument.new())
	shell._assets.on_delete("blank")
	assert_eq(shell._status._action_result.text, "Deleted blank (empty, not kept)")


func test_a_restore_under_a_taken_name_says_so() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", _drawn_doc())
	shell._assets.on_delete("zeta")
	shell._store.serialize("zeta", AssetDocument.new())
	shell._assets.on_bin_restore(shell._store.bin.ids(), false)
	assert_true(shell._store.has("zeta_restored"))
	assert_eq(shell._status._action_result.text, "Restored zeta as zeta_restored (name was taken)")


## --- Copy as Grid Asset ---------------------------------------------------------------------------
## The Assets column's SVG-only conversion action (see SvgToGrid). Non-destructive, writes a NEW
## store entry, does not switch the active document, and takes no undo entry -- it edits a DIFFERENT
## AssetDocument than the open one, same rule AssetLibraryController.apply_render_category's non-current branch states.

## Seeds a stored SVG asset under `key` holding one filled square, WITHOUT opening it.
func _store_svg_asset(shell: EditorShell, key: String) -> void:
	var doc := AssetDocument.new()
	doc.make_svg()
	var id := doc.svg.add(SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(10.0, 0.0))
	sp.add_anchor(Vector2(10.0, 10.0))
	sp.add_anchor(Vector2(0.0, 10.0))
	doc.svg.get_node(id).subpaths.append(sp)
	shell._store.serialize(key, doc)


func test_copy_as_grid_writes_the_grid_twin_under_the_plain_name() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._assets.on_copy_as_grid("vector_svg")
	assert_true(shell._store.has("vector"))
	var made := shell._store.materialize("vector")
	assert_false(made.is_svg())
	assert_size(made.faces.ids(), 1)
	assert_eq(made.name, "vector")


func test_copy_as_grid_leaves_the_source_untouched() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._assets.on_copy_as_grid("vector_svg")
	assert_true(shell._store.materialize("vector_svg").is_svg())


func test_copy_as_grid_does_not_switch_the_active_document() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	var key_before := shell._current_key
	shell._assets.on_copy_as_grid("vector_svg")
	assert_eq(shell._current_key, key_before)


func test_copy_as_grid_pushes_no_undo_entry() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._history.clear()
	shell._assets.on_copy_as_grid("vector_svg")
	assert_false(shell._history.can_undo())


func test_copy_as_grid_on_a_grid_asset_writes_nothing() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("plain", AssetDocument.new())
	var size_before := shell._store.size()
	shell._assets.on_copy_as_grid("plain")
	assert_eq(shell._store.size(), size_before)


func test_copy_as_grid_numbers_past_a_collision() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._assets.on_copy_as_grid("vector_svg")
	shell._assets.on_copy_as_grid("vector_svg")
	assert_true(shell._store.has("vector"))
	assert_true(shell._store.has("vector-2"))


func test_copy_as_grid_keeps_the_sources_folder() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "art/vector_svg")
	shell._assets.on_copy_as_grid("art/vector_svg")
	assert_true(shell._store.has("art/vector"))


func test_the_twin_and_its_source_show_under_one_name_in_the_assets_panel() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._assets.on_copy_as_grid("vector_svg")
	var shown: Array = []
	for r: Dictionary in shell._store.list_tree_for_category("", {}):
		if String(r["path"]) in ["vector", "vector_svg"]:
			shown.append(String(r["name"]))
	assert_eq(shown, ["vector", "vector"])


## The twin's row is a lookalike of its source's, so Copy as Grid flashes it.
func test_copy_as_grid_flashes_the_new_twins_row() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._assets.on_copy_as_grid("vector_svg")
	assert_true(await _await_until(func() -> bool:
		var row := shell._filesystem._row_for("vector")
		return row != null and row.is_highlighted(), 3000))


## --- Update Grid Asset ---------------------------------------------------------------------------
## Re-converting an SVG into its existing grid twin (the grid asset under the same name) REPLACES that
## asset (no "-2" pile-up), keeps its game metadata, reloads it if it is open, and only acts after the
## dialog's Replace.

## Adds a second square to the stored SVG asset `key`, so a re-conversion visibly differs.
func _grow_svg_asset(shell: EditorShell, key: String) -> void:
	var doc := shell._store.materialize(key)
	var id := doc.svg.add(SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.closed = true
	for p: Vector2 in [Vector2(20, 0), Vector2(30, 0), Vector2(30, 10), Vector2(20, 10)]:
		sp.add_anchor(p)
	doc.svg.get_node(id).subpaths.append(sp)
	shell._store.serialize(key, doc)


func test_update_grid_replaces_the_copy_in_place_and_keeps_its_metadata() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._assets.on_copy_as_grid("vector_svg")
	var grid := shell._store.materialize("vector")
	grid.render_category = "prop"
	shell._store.serialize("vector", grid)
	_grow_svg_asset(shell, "vector_svg")
	shell._assets.replace_grid_asset("vector_svg", "vector")
	assert_false(shell._store.has("vector-2"))
	var made := shell._store.materialize("vector")
	assert_size(made.faces.ids(), 2, "the new conversion replaced the old one")
	assert_eq(made.render_category, "prop", "the copy's own category survives")
	assert_eq(made.name, "vector")


func test_update_grid_reloads_the_open_copy_with_a_fresh_history() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._assets.on_copy_as_grid("vector_svg")
	shell._do_open("vector")
	shell._ctx.begin_change()
	TopologyOps.add_default_shape(shell._doc, Vector2i(40, 40), 2, shell._doc.layers.order()[0], Color.RED)
	shell._ctx.end_change()
	_grow_svg_asset(shell, "vector_svg")
	shell._assets.replace_grid_asset("vector_svg", "vector")
	assert_eq(shell._current_key, "vector")
	assert_size(shell._doc.faces.ids(), 2, "the open document IS the new conversion, the hand edit gone")
	assert_false(shell._history.can_undo())
	assert_size(shell._store.materialize("vector").faces.ids(), 2)


func test_update_grid_asks_before_touching_anything() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._assets.on_copy_as_grid("vector_svg")
	_grow_svg_asset(shell, "vector_svg")
	shell._assets.on_update_grid("vector_svg")
	assert_true(shell._assets.replace_dialog.visible)
	assert_size(shell._store.materialize("vector").faces.ids(), 1, "nothing replaced yet")
	shell._assets.replace_dialog.hide()  # a dismissal (no Replace) leaves the copy alone
	assert_size(shell._store.materialize("vector").faces.ids(), 1)


func test_update_grid_without_a_twin_asks_nothing() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._assets.on_update_grid("vector_svg")
	assert_false(shell._assets.replace_dialog.visible)


## "x_svg_svg" shows as "x_svg", whose twin key "x_svg" holds ANOTHER svg asset: that is no grid asset
## to replace, so the dialog never opens (Update would otherwise overwrite an SVG with a grid doc).
func test_update_grid_never_targets_an_svg_asset_sitting_at_the_twin_key() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "x_svg_svg")
	_store_svg_asset(shell, "x_svg")
	shell._assets.on_update_grid("x_svg_svg")
	assert_false(shell._assets.replace_dialog.visible)
	assert_true(shell._store.materialize("x_svg").is_svg())


## --- Renaming an SVG asset -----------------------------------------------------------------------

func test_renaming_the_open_svg_asset_keeps_its_hidden_suffix_and_shows_the_new_name() -> void:
	var shell := await _mount_shell()
	shell._svg_import.open_path(_write_fixture_svg("vic.svg", _DRAWABLE_SVG))
	shell._assets.on_rename("vic_svg", "head")
	assert_eq(shell._current_key, "head_svg")
	assert_eq(shell._doc.name, "head")
	assert_true(shell._store.has("head_svg"))
	assert_false(shell._store.has("vic_svg"))


func test_renaming_a_closed_svg_asset_syncs_its_stored_name() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._assets.on_rename("vector_svg", "shape")
	assert_true(shell._store.has("shape_svg"))
	assert_eq(shell._store.name_of("shape_svg"), "shape")


func test_duplicating_an_svg_asset_keeps_the_hidden_suffix_last() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._assets.on_duplicate("vector_svg")
	assert_true(shell._store.has("vector_copy_svg"))
	assert_eq(shell._store.name_of("vector_copy_svg"), "vector_copy")


func test_restoring_an_svg_asset_onto_a_taken_key_keeps_the_hidden_suffix_last() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._assets.on_delete("vector_svg")
	_store_svg_asset(shell, "vector_svg")  # the key is taken again
	var ids: Array[int] = shell._store.bin.ids()
	shell._assets.on_bin_restore(ids, false)
	assert_true(shell._store.has("vector_restored_svg"))
	assert_eq(shell._store.name_of("vector_restored_svg"), "vector_restored")



## --- A -> B -> A within a session (AssetSessions) ---------------------------------------------------

func _store_blank_grid(shell: Node, key: String) -> void:
	var doc := AssetDocument.new()
	doc.name = key
	shell._store.serialize(key, doc)


func test_switching_away_and_back_keeps_undo_selection_and_camera() -> void:
	var shell := await _mount_shell()
	var a: String = shell._current_key
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 2, shell._doc.layers.order()[0], Color.RED)
	shell._ctx.begin_change("Test edit")
	shell._doc.faces.get_face(fid).fill = Color.BLUE
	shell._ctx.end_change()
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	shell._canvas.set_view_center(Vector2(12, 9), 3.0)
	shell._save()
	_store_blank_grid(shell, "other")
	shell._do_open("other")
	assert_false(shell._history.can_undo(), "the other asset starts with a clean history")
	shell._do_open(a)
	assert_true(shell._history.can_undo(), "A's undo survived the round trip")
	assert_eq(shell._history.undo_label(), "Test edit")
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE), [fid])
	assert_eq(shell._canvas.view_center_cell(), Vector2(12, 9))
	assert_lt(absf(shell._canvas.get_zoom() - 3.0), 0.001)


func test_an_asset_changed_behind_the_editors_back_loses_its_remembered_session() -> void:
	var shell := await _mount_shell()
	var a: String = shell._current_key
	shell._ctx.begin_change("Test edit")
	shell._ctx.end_change()
	shell._save()
	_store_blank_grid(shell, "other")
	shell._do_open("other")
	var rewritten := AssetDocument.new()
	rewritten.name = a
	TopologyOps.add_default_shape(rewritten, Vector2i(8, 8), 2, rewritten.layers.order()[0], Color.RED)
	shell._store.serialize(a, rewritten)
	shell._do_open(a)
	assert_false(shell._history.can_undo(), "stale history would undo into the wrong art")


func test_previous_asset_action_goes_back_and_forth() -> void:
	var shell := await _mount_shell()
	var a: String = shell._current_key
	_store_blank_grid(shell, "other")
	shell._open_previous_asset()  # nothing left yet
	assert_eq(shell._current_key, a)
	shell._do_open("other")
	shell._open_previous_asset()
	assert_eq(shell._current_key, a)
	shell._open_previous_asset()
	assert_eq(shell._current_key, "other")
