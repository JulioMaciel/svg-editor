extends "res://tests/framework/test_case.gd"
## Tests for AssetStore pure in-memory logic (list_tree_for_category, rename, delete, materialize/serialize,
## content_hash). No disk involved — see asset_store_io_test.gd for the save/load round-trip.


func _make_store() -> AssetStore:
	# a/
	#   x
	#   sub/
	#     deep
	# b
	var s := AssetStore.new()
	s.from_json({
		"a/x": {},
		"a/sub/deep": {},
		"b": {},
	})
	return s


func test_tree_rows_flat_no_expansion() -> void:
	var s := _make_store()
	var rows := s.list_tree_for_category("", {})
	# Without expansion: folders at depth 0, then files at depth 0; children of 'a' hidden.
	assert_size(rows, 2)
	assert_true(rows[0]["is_dir"])
	assert_eq(rows[0]["name"], "a")
	assert_eq(rows[0]["depth"], 0)
	assert_true(rows[0]["has_children"])
	assert_false(rows[1]["is_dir"])
	assert_eq(rows[1]["name"], "b")
	assert_eq(rows[1]["depth"], 0)


func test_tree_rows_expanded_dir() -> void:
	var s := _make_store()
	var rows := s.list_tree_for_category("", {"a": true})
	# [a/(0), sub/(1), x(1), b(0)]
	assert_size(rows, 4)
	assert_eq(rows[0]["name"], "a")
	assert_eq(rows[1]["name"], "sub")
	assert_eq(rows[1]["depth"], 1)
	assert_true(rows[1]["is_dir"])
	assert_eq(rows[2]["name"], "x")
	assert_eq(rows[2]["depth"], 1)
	assert_eq(rows[3]["name"], "b")


func test_tree_rows_nested_expansion() -> void:
	var s := _make_store()
	var rows := s.list_tree_for_category("", {"a": true, "a/sub": true})
	# [a/(0), sub/(1), deep(2), x(1), b(0)]
	assert_size(rows, 5)
	assert_eq(rows[2]["name"], "deep")
	assert_eq(rows[2]["depth"], 2)


func test_tree_rows_empty_store() -> void:
	var s := AssetStore.new()
	assert_empty(s.list_tree_for_category("", {}))


func test_tree_rows_include_render_category_for_file_rows() -> void:
	var s := AssetStore.new()
	s.from_json({
		"a/x": {"render_category": "creature"},
		"b": {},
	})
	var by_name: Dictionary = {}
	for r: Dictionary in s.list_tree_for_category("creature", {"a": true}) + s.list_tree_for_category("", {}):
		by_name[r["name"]] = r
	assert_eq(String((by_name["x"] as Dictionary)["render_category"]), "creature")
	assert_eq(String((by_name["b"] as Dictionary)["render_category"]), "")


func test_tree_dir_rows_have_empty_render_category() -> void:
	var s := AssetStore.new()
	s.from_json({"a/x": {"render_category": "prop"}})
	var rows := s.list_tree_for_category("prop", {})
	assert_true(rows[0]["is_dir"])
	assert_eq(String(rows[0]["render_category"]), "")


func test_list_tree_for_category_filters_to_matching_files_only() -> void:
	var s := AssetStore.new()
	s.from_json({
		"chair": {"render_category": "prop"},
		"wolf": {"render_category": "creature"},
		"rock": {},
	})
	var rows := s.list_tree_for_category("prop", {})
	assert_size(rows, 1)
	assert_eq(rows[0]["name"], "chair")


func test_list_tree_for_category_uncategorized_means_empty_string_not_unfiltered() -> void:
	var s := AssetStore.new()
	s.from_json({
		"chair": {"render_category": "prop"},
		"rock": {},
	})
	var rows := s.list_tree_for_category("", {})
	assert_size(rows, 1)
	assert_eq(rows[0]["name"], "rock")


func test_list_tree_for_category_prunes_folder_with_no_matching_descendants() -> void:
	var s := AssetStore.new()
	s.from_json({
		"props/chair": {"render_category": "prop"},
		"creatures/wolf": {"render_category": "creature"},
	})
	var rows := s.list_tree_for_category("prop", {"props": true, "creatures": true})
	# Only the "props" folder (and its matching child) should appear -- "creatures" has zero
	# prop-category descendants, so it's pruned entirely, not shown empty.
	var names: Array = []
	for r: Dictionary in rows:
		names.append(r["name"])
	assert_has(names, "props")
	assert_has(names, "chair")
	assert_false(names.has("creatures"))


func test_list_tree_for_category_folder_with_mixed_descendants_keeps_only_matching() -> void:
	var s := AssetStore.new()
	s.from_json({
		"a/chair": {"render_category": "prop"},
		"a/wolf": {"render_category": "creature"},
	})
	var rows := s.list_tree_for_category("prop", {"a": true})
	var names: Array = []
	for r: Dictionary in rows:
		names.append(r["name"])
	assert_has(names, "a")
	assert_has(names, "chair")
	assert_false(names.has("wolf"))


func test_category_counts_buckets_every_asset_including_uncategorized() -> void:
	var s := AssetStore.new()
	s.from_json({
		"chair": {"render_category": "prop"},
		"table": {"render_category": "prop"},
		"wolf": {"render_category": "creature"},
		"rock": {},
	})
	var counts := s.category_counts()
	assert_eq(int(counts["prop"]), 2)
	assert_eq(int(counts["creature"]), 1)
	assert_eq(int(counts[""]), 1)


func test_render_category_of_peeks_the_stored_value() -> void:
	var s := AssetStore.new()
	s.from_json({"chair": {"render_category": "prop"}, "rock": {}})
	assert_eq(s.render_category_of("chair"), "prop")
	assert_eq(s.render_category_of("rock"), "")
	assert_eq(s.render_category_of("missing"), "")


func test_category_counts_empty_store() -> void:
	var s := AssetStore.new()
	assert_true(s.category_counts().is_empty())


func test_all_keys_finds_every_asset() -> void:
	var s := _make_store()
	var keys := s.all_keys()
	assert_size(keys, 3)
	assert_has(keys, "a/x")
	assert_has(keys, "a/sub/deep")
	assert_has(keys, "b")


func test_rename_file() -> void:
	var s := _make_store()
	var new_key := s.rename("b", "renamed")
	assert_eq(new_key, "renamed")
	assert_true(s.has("renamed"))
	assert_false(s.has("b"))


func test_rename_file_keeps_parent_folder() -> void:
	var s := _make_store()
	var new_key := s.rename("a/x", "y")
	assert_eq(new_key, "a/y")
	assert_true(s.has("a/y"))
	assert_false(s.has("a/x"))


func test_rename_file_conflict() -> void:
	var s := AssetStore.new()
	s.from_json({"a": {}, "b": {}})
	var result := s.rename("a", "b")
	assert_eq(result, "")
	assert_true(s.has("a"))


## A rename must never leave one key simultaneously a plain asset and (via another key's prefix) a
## folder — renaming a file onto an existing folder's name is rejected just like a plain conflict.
func test_rename_file_onto_existing_folder_name_is_rejected() -> void:
	var s := _make_store()
	var result := s.rename("a/x", "sub")  # "a/sub" is already a folder (from "a/sub/deep")
	assert_eq(result, "")
	assert_true(s.has("a/x"))


## Same guard, the other direction: renaming a folder onto an existing plain asset's name.
func test_rename_folder_onto_existing_file_name_is_rejected() -> void:
	var s := AssetStore.new()
	s.from_json({"a/x": {}, "b": {}})
	var result := s.rename("a", "b")
	assert_eq(result, "")
	assert_true(s.has("a/x"))
	assert_true(s.has("b"))


func test_rename_same_name_noop() -> void:
	var s := _make_store()
	var result := s.rename("b", "b")
	assert_eq(result, "b")
	assert_true(s.has("b"))


func test_rename_folder() -> void:
	var s := _make_store()
	var new_prefix := s.rename("a", "renamed")
	assert_eq(new_prefix, "renamed")
	assert_true(s.has("renamed/x"))
	assert_true(s.has("renamed/sub/deep"))
	assert_false(s.has("a/x"))
	assert_false(s.has("a/sub/deep"))


func test_rename_folder_conflict() -> void:
	var s := AssetStore.new()
	s.from_json({"a/x": {}, "b/x": {}})
	var result := s.rename("a", "b")  # would collide: "b/x" already exists
	assert_eq(result, "")
	assert_true(s.has("a/x"))  # untouched — no partial rename


func test_rename_unknown_key_returns_empty() -> void:
	var s := _make_store()
	assert_eq(s.rename("nope", "whatever"), "")


func test_delete_file() -> void:
	var s := _make_store()
	assert_true(s.delete("b"))
	assert_false(s.has("b"))


func test_delete_folder_recursive() -> void:
	var s := _make_store()
	assert_true(s.delete("a"))
	assert_false(s.has("a/x"))
	assert_false(s.has("a/sub/deep"))
	assert_true(s.has("b"))


func test_delete_unknown_returns_false() -> void:
	var s := _make_store()
	assert_false(s.delete("nope"))


func test_neighbor_key_is_the_next_key_after_the_removed_one() -> void:
	var s := AssetStore.new()
	s.from_json({"untitled": {}, "untitled-3": {}})
	assert_eq(s.neighbor_key("untitled-2", ""), "untitled-3")


func test_neighbor_key_falls_back_to_the_last_key_before() -> void:
	var s := AssetStore.new()
	s.from_json({"a": {}, "b": {}})
	assert_eq(s.neighbor_key("c", ""), "b")


func test_neighbor_key_skips_past_a_removed_folder() -> void:
	var s := _make_store()
	s.delete("a")
	assert_eq(s.neighbor_key("a", ""), "b")


func test_neighbor_key_prefers_the_removed_asset_category() -> void:
	var s := AssetStore.new()
	s.from_json({"b": {}, "c": {"render_category": "prop"}, "z": {"render_category": "prop"}})
	assert_eq(s.neighbor_key("d", "prop"), "z")
	assert_eq(s.neighbor_key("a", "prop"), "c")


func test_neighbor_key_uses_any_category_once_its_own_is_empty() -> void:
	var s := AssetStore.new()
	s.from_json({"b": {"render_category": "prop"}})
	assert_eq(s.neighbor_key("a", ""), "b")


func test_neighbor_key_is_empty_for_an_empty_store() -> void:
	assert_eq(AssetStore.new().neighbor_key("a", ""), "")


func test_materialize_and_serialize_round_trip() -> void:
	var s := AssetStore.new()
	var doc := AssetDocument.new()
	doc.name = "thing"
	doc.vertices.add(Vector2i(1, 2))
	s.serialize("thing", doc)
	assert_true(s.has("thing"))
	var loaded := s.materialize("thing")
	assert_not_null(loaded)
	assert_eq(loaded.name, "thing")
	assert_eq(loaded.vertices.size(), 1)


func test_materialize_unknown_key_returns_null() -> void:
	var s := AssetStore.new()
	assert_null(s.materialize("nope"))


func test_content_hash_stable_for_unchanged_entry() -> void:
	var s := AssetStore.new()
	var doc := AssetDocument.new()
	doc.name = "thing"
	s.serialize("thing", doc)
	assert_eq(s.content_hash("thing"), s.content_hash("thing"))


func test_content_hash_changes_when_entry_content_changes() -> void:
	var s := AssetStore.new()
	var doc := AssetDocument.new()
	doc.name = "thing"
	s.serialize("thing", doc)
	var h1 := s.content_hash("thing")
	doc.vertices.add(Vector2i(1, 2))
	s.serialize("thing", doc)
	assert_ne(s.content_hash("thing"), h1)


func test_content_hash_matches_hash_of_stored_json() -> void:
	var s := AssetStore.new()
	var doc := AssetDocument.new()
	doc.name = "thing"
	doc.vertices.add(Vector2i(3, 4))
	s.serialize("thing", doc)
	assert_eq(s.content_hash("thing"), hash(JSON.stringify(doc.to_json())))


func test_content_hash_unknown_key_returns_zero() -> void:
	var s := AssetStore.new()
	assert_eq(s.content_hash("nope"), 0)


func test_duplicate_file() -> void:
	var s := _make_store()
	var new_key := s.duplicate("b")
	assert_eq(new_key, "b_copy")
	assert_true(s.has("b_copy"))
	assert_true(s.has("b"))  # original untouched


func test_duplicate_file_keeps_parent_folder() -> void:
	var s := _make_store()
	var new_key := s.duplicate("a/x")
	assert_eq(new_key, "a/x_copy")
	assert_true(s.has("a/x_copy"))


func test_duplicate_numbers_past_first_collision() -> void:
	var s := _make_store()
	s.duplicate("b")  # "b_copy"
	var third := s.duplicate("b")
	assert_eq(third, "b_copy2")


func test_duplicate_is_independent_copy() -> void:
	var s := AssetStore.new()
	var doc := AssetDocument.new()
	doc.name = "thing"
	doc.vertices.add(Vector2i(1, 2))
	s.serialize("thing", doc)
	var new_key := s.duplicate("thing")
	var copy := s.materialize(new_key)
	copy.vertices.add(Vector2i(3, 4))
	s.serialize(new_key, copy)
	var original := s.materialize("thing")
	assert_eq(original.vertices.size(), 1)  # mutating the copy didn't touch the original


func test_duplicate_folder_returns_empty() -> void:
	var s := _make_store()
	assert_eq(s.duplicate("a"), "")


func test_duplicate_unknown_key_returns_empty() -> void:
	var s := _make_store()
	assert_eq(s.duplicate("nope"), "")


func test_size_and_has() -> void:
	var s := _make_store()
	assert_eq(s.size(), 3)
	assert_true(s.has("b"))
	assert_false(s.has("nope"))


func test_tree_rows_peek_kind_for_svg_entry() -> void:
	var s := AssetStore.new()
	var grid := AssetDocument.new()
	var svg := AssetDocument.new()
	svg.make_svg()
	s.serialize("plain", grid)
	s.serialize("vector_svg", svg)
	var rows := s.list_tree_for_category("", {})
	var by_name: Dictionary = {}
	for r: Dictionary in rows:
		by_name[r["name"]] = r
	# to_json is sparse and omits "kind" entirely for a grid doc, so "" is the identifying default.
	assert_eq(by_name["plain"]["kind"], "")
	assert_eq(by_name["vector"]["kind"], AssetDocument.KIND_SVG)


func test_list_tree_for_category_peeks_kind() -> void:
	var s := AssetStore.new()
	var svg := AssetDocument.new()
	svg.make_svg()
	s.serialize("vector_svg", svg)
	var rows := s.list_tree_for_category("", {})
	assert_size(rows, 1)
	assert_eq(rows[0]["kind"], AssetDocument.KIND_SVG)


# --- the hidden "_svg" key suffix (SvgAssetKey) ---------------------------------------------------

## A stored entry the way AssetDocument.to_json writes it: "kind" only for a non-grid document.
func _svg_entry(name: String = "") -> Dictionary:
	return {"kind": AssetDocument.KIND_SVG, "name": name}


func test_kind_of_peeks_the_stored_kind() -> void:
	var s := AssetStore.new()
	s.from_json({"v_svg": _svg_entry(), "plain": {}})
	assert_eq(s.kind_of("v_svg"), AssetDocument.KIND_SVG)
	assert_eq(s.kind_of("plain"), "")
	assert_eq(s.kind_of("nope"), "")


func test_shown_name_hides_the_suffix_of_an_svg_asset_only() -> void:
	var s := AssetStore.new()
	s.from_json({"art/face_svg": _svg_entry(), "art/odd_svg": {}})
	assert_eq(s.shown_name("art/face_svg"), "face")
	assert_eq(s.shown_name("art/odd_svg"), "odd_svg")  # a GRID asset that merely ends in "_svg"
	assert_eq(s.shown_name("nope"), "nope")


func test_an_svg_row_shows_its_name_without_the_suffix_but_keeps_the_real_path() -> void:
	var s := AssetStore.new()
	s.from_json({"maga5.5_svg": _svg_entry()})
	var rows := s.list_tree_for_category("", {})
	assert_size(rows, 1)
	assert_eq(rows[0]["name"], "maga5.5")
	assert_eq(rows[0]["path"], "maga5.5_svg")


func test_an_svg_asset_and_its_grid_twin_list_under_one_name_svg_first() -> void:
	var s := AssetStore.new()
	s.from_json({"maga": {}, "maga_svg": _svg_entry()})
	var rows := s.list_tree_for_category("", {})
	assert_size(rows, 2)
	assert_eq(rows[0]["name"], "maga")
	assert_eq(rows[0]["kind"], AssetDocument.KIND_SVG)
	assert_eq(rows[1]["name"], "maga")
	assert_eq(rows[1]["kind"], "")


func test_files_sort_by_the_name_shown_not_by_the_raw_key() -> void:
	var s := AssetStore.new()
	# raw key order is "a1" < "a_svg" ('1' < '_'), the order the user reads is "a" then "a1"
	s.from_json({"a1": {}, "a_svg": _svg_entry()})
	var rows := s.list_tree_for_category("", {})
	assert_eq(rows[0]["name"], "a")
	assert_eq(rows[1]["name"], "a1")


func test_the_twin_pair_stays_together_between_siblings_that_sort_between_their_keys() -> void:
	var s := AssetStore.new()
	s.from_json({"m": {}, "m-2": {}, "m_copy": {}, "m_svg": _svg_entry()})
	var names: Array = []
	for r: Dictionary in s.list_tree_for_category("", {}):
		names.append(String(r["path"]))
	assert_eq(names, ["m_svg", "m", "m-2", "m_copy"])


func test_rename_of_an_svg_asset_keeps_the_hidden_suffix_and_syncs_the_name() -> void:
	var s := AssetStore.new()
	s.from_json({"art/face_svg": _svg_entry("face")})
	assert_eq(s.rename("art/face_svg", "head"), "art/head_svg")
	assert_true(s.has("art/head_svg"))
	assert_false(s.has("art/face_svg"))
	assert_eq(s.name_of("art/head_svg"), "head")


func test_rename_of_a_grid_asset_syncs_the_stored_name_too() -> void:
	var s := AssetStore.new()
	s.from_json({"chair": {"name": "chair"}})
	assert_eq(s.rename("chair", "stool"), "stool")
	assert_eq(s.name_of("stool"), "stool")


func test_rename_of_an_svg_asset_onto_a_taken_svg_key_is_rejected() -> void:
	var s := AssetStore.new()
	s.from_json({"a_svg": _svg_entry("a"), "b_svg": _svg_entry("b")})
	assert_eq(s.rename("a_svg", "b"), "")
	assert_true(s.has("a_svg"))


func test_an_svg_asset_may_be_renamed_onto_the_name_of_a_grid_asset() -> void:
	var s := AssetStore.new()
	s.from_json({"a_svg": _svg_entry("a"), "b": {}})
	assert_eq(s.rename("a_svg", "b"), "b_svg")
	assert_true(s.has("b"))
	assert_true(s.has("b_svg"))


func test_rename_of_an_svg_asset_to_its_own_shown_name_is_a_noop() -> void:
	var s := AssetStore.new()
	s.from_json({"a_svg": _svg_entry("a")})
	assert_eq(s.rename("a_svg", "a"), "a_svg")
	assert_true(s.has("a_svg"))


func test_renaming_a_folder_leaves_its_svg_assets_suffix_alone() -> void:
	var s := AssetStore.new()
	s.from_json({"art/face_svg": _svg_entry("face")})
	assert_eq(s.rename("art", "gfx"), "gfx")
	assert_true(s.has("gfx/face_svg"))
	assert_eq(s.name_of("gfx/face_svg"), "face")


func test_duplicate_of_an_svg_asset_puts_copy_before_the_hidden_suffix() -> void:
	var s := AssetStore.new()
	s.from_json({"face_svg": _svg_entry("face")})
	assert_eq(s.duplicate("face_svg"), "face_copy_svg")
	assert_eq(s.duplicate("face_svg"), "face_copy2_svg")
	assert_eq(s.name_of("face_copy_svg"), "face_copy")
	assert_eq(s.name_of("face_copy2_svg"), "face_copy2")
	assert_eq(s.kind_of("face_copy_svg"), AssetDocument.KIND_SVG)


func test_duplicate_syncs_the_copys_stored_name_to_its_key() -> void:
	var s := AssetStore.new()
	s.from_json({"chair": {"name": "chair"}})
	assert_eq(s.duplicate("chair"), "chair_copy")
	assert_eq(s.name_of("chair_copy"), "chair_copy")
	assert_eq(s.name_of("chair"), "chair")


func test_duplicate_of_a_grid_asset_whose_name_ends_in_svg_keeps_it_plain() -> void:
	var s := AssetStore.new()
	s.from_json({"odd_svg": {}})
	assert_eq(s.duplicate("odd_svg"), "odd_svg_copy")


func test_unique_key_numbers_past_taken_keys_and_folders() -> void:
	var s := _make_store()  # "a" is a folder, "b" an asset
	assert_eq(s.unique_key("fresh"), "fresh")
	assert_eq(s.unique_key("b"), "b-2")
	assert_eq(s.unique_key("a"), "a-2")
	s.serialize("b-2", AssetDocument.new())
	assert_eq(s.unique_key("b"), "b-3")


func test_unique_key_keeps_the_suffix_after_the_number() -> void:
	var s := AssetStore.new()
	s.from_json({"vic_svg": _svg_entry("vic")})
	assert_eq(s.unique_key("vic", SvgAssetKey.SUFFIX), "vic-2_svg")
	assert_eq(s.unique_key("other", SvgAssetKey.SUFFIX), "other_svg")


func test_unique_key_reserves_nothing() -> void:
	var s := _make_store()
	var k := s.unique_key("b")
	assert_false(s.has(k))  # naming only -- the caller writes the entry


func test_unique_pair_base_skips_a_base_taken_by_either_half() -> void:
	var s := AssetStore.new()
	s.from_json({"pasted": {}})  # the grid half is taken
	assert_eq(s.unique_pair_base("pasted"), "pasted-2")
	s.from_json({"pasted_svg": _svg_entry("pasted")})  # the svg half is taken
	assert_eq(s.unique_pair_base("pasted"), "pasted-2")
	s.from_json({"pasted": {}, "pasted_svg": _svg_entry("pasted"), "pasted-2": {}})
	assert_eq(s.unique_pair_base("pasted"), "pasted-3")
	assert_eq(s.unique_pair_base("other"), "other")


func test_grid_twin_of_finds_the_grid_asset_at_the_plain_name() -> void:
	var s := AssetStore.new()
	s.from_json({"art/face_svg": _svg_entry("face"), "art/face": {}})
	assert_eq(s.grid_twin_of("art/face_svg"), "art/face")


func test_grid_twin_of_is_empty_without_a_twin() -> void:
	var s := AssetStore.new()
	s.from_json({"lonely_svg": _svg_entry("lonely")})
	assert_eq(s.grid_twin_of("lonely_svg"), "")


func test_grid_twin_of_never_offers_an_svg_asset_as_the_twin() -> void:
	var s := AssetStore.new()
	# "x_svg_svg" shows as "x_svg": its twin key "x_svg" holds another SVG asset, not a grid one
	s.from_json({"x_svg_svg": _svg_entry("x_svg"), "x_svg": _svg_entry("x")})
	assert_eq(s.grid_twin_of("x_svg_svg"), "")


func test_grid_twin_of_a_grid_or_unknown_key_is_empty() -> void:
	var s := AssetStore.new()
	s.from_json({"plain": {}})
	assert_eq(s.grid_twin_of("plain"), "")
	assert_eq(s.grid_twin_of("nope"), "")


func test_name_of_reads_the_stored_name_without_materializing() -> void:
	var store := AssetStore.new()
	var doc := AssetDocument.new()
	doc.name = "goblin"
	store.serialize("creatures/goblin_a", doc)
	assert_eq(store.name_of("creatures/goblin_a"), store.materialize("creatures/goblin_a").name)
	assert_eq(store.name_of("nope"), "")


func test_pattern_recipe_ids_lists_each_linked_recipe_once() -> void:
	var store := AssetStore.new()
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	for i in 3:
		var fid := TopologyOps.add_default_shape(doc, Vector2i(4 * i, 0), 1, layer, Color.RED)
		doc.faces.get_face(fid).pattern_recipe = 7 if i < 2 else 3
	TopologyOps.add_default_shape(doc, Vector2i(20, 0), 1, layer, Color.RED)
	store.serialize("crate", doc)
	assert_eq(store.pattern_recipe_ids("crate"), PackedInt32Array([3, 7]))
	store.serialize("plain", AssetDocument.new())
	assert_empty(store.pattern_recipe_ids("plain"))


# --- Recycle Bin: trash / restore / free_key -----------------------------------------------------

## A stored entry with something drawn (one vertex) -- `trash` bins it instead of dropping it.
func _drawn(name: String = "untitled") -> Dictionary:
	var doc := AssetDocument.new()
	doc.name = name
	doc.vertices.add(Vector2i(1, 1))
	return doc.to_json()


func test_trash_moves_a_drawn_asset_into_the_bin() -> void:
	var s := AssetStore.new()
	s.from_json({"chair": _drawn("chair"), "b": {}})
	var r := s.trash("chair", 500)
	assert_false(s.has("chair"))
	assert_eq(r["dropped"], 0)
	var binned: Array[int] = r["binned"]
	assert_size(binned, 1)
	var e := s.bin.entry(binned[0])
	assert_eq(e["key"], "chair")
	assert_eq(e["deleted_at"], 500)
	assert_eq((e["doc"] as Dictionary)["name"], "chair")


func test_trash_drops_a_blank_asset_outright() -> void:
	var s := AssetStore.new()
	s.from_json({"untitled": {}})
	var r := s.trash("untitled", 1)
	assert_false(s.has("untitled"))
	assert_empty(r["binned"])
	assert_eq(r["dropped"], 1)
	assert_eq(s.bin.size(), 0)


func test_trash_of_a_folder_bins_each_drawn_asset_and_drops_the_blanks() -> void:
	var s := AssetStore.new()
	s.from_json({"f/a": _drawn(), "f/sub/b": _drawn(), "f/blank": {}, "other": _drawn()})
	var r := s.trash("f", 9)
	assert_size(r["binned"], 2)
	assert_eq(r["dropped"], 1)
	assert_eq(s.all_keys(), ["other"] as Array[String])
	var keys: Array[String] = []
	for e: Dictionary in s.bin.list_recent():
		keys.append(String(e["key"]))
	keys.sort()
	assert_eq(keys, ["f/a", "f/sub/b"] as Array[String])


func test_trash_of_an_unknown_key_changes_nothing() -> void:
	var s := _make_store()
	var r := s.trash("nope", 1)
	assert_empty(r["binned"])
	assert_eq(r["dropped"], 0)
	assert_eq(s.size(), 3)


func test_restore_puts_the_asset_back_under_its_own_key() -> void:
	var s := AssetStore.new()
	s.from_json({"props/chair": _drawn("chair")})
	var id: int = (s.trash("props/chair", 1)["binned"] as Array[int])[0]
	assert_eq(s.restore(id), "props/chair")
	assert_false(s.bin.has(id))
	assert_eq(s.materialize("props/chair").name, "chair")
	assert_eq(s.materialize("props/chair").vertices.size(), 1)


func test_restore_onto_a_taken_key_uses_a_restored_sibling_and_renames() -> void:
	var s := AssetStore.new()
	s.from_json({"chair": _drawn("chair")})
	var id: int = (s.trash("chair", 1)["binned"] as Array[int])[0]
	s.serialize("chair", AssetDocument.new())
	assert_eq(s.restore(id), "chair_restored")
	assert_eq(s.materialize("chair_restored").name, "chair_restored")
	assert_true(s.has("chair"))


func test_restore_onto_a_key_now_used_as_a_folder_uses_a_restored_sibling() -> void:
	var s := AssetStore.new()
	s.from_json({"a": _drawn("a")})
	var id: int = (s.trash("a", 1)["binned"] as Array[int])[0]
	s.serialize("a/inner", AssetDocument.new())
	assert_eq(s.restore(id), "a_restored")


func test_restore_under_a_folder_that_became_an_asset_moves_to_the_root() -> void:
	var s := AssetStore.new()
	s.from_json({"f/x": _drawn("x")})
	var id: int = (s.trash("f/x", 1)["binned"] as Array[int])[0]
	s.serialize("f", AssetDocument.new())
	assert_eq(s.restore(id), "x")
	assert_false(s.has_folder("f"))


func test_restore_of_an_unknown_id_returns_empty() -> void:
	assert_eq(AssetStore.new().restore(3), "")


func test_free_key_counts_up_restored_suffixes() -> void:
	var s := AssetStore.new()
	s.from_json({"chair": {}, "chair_restored": {}})
	assert_eq(s.free_key("chair"), "chair_restored2")
	assert_eq(s.free_key("table"), "table")


## A stored SVG entry with one node (so `trash` bins it instead of dropping it as blank).
func _drawn_svg(name: String) -> Dictionary:
	var doc := AssetDocument.new()
	doc.make_svg()
	doc.name = name
	doc.svg.add(SvgNode.Kind.PATH)
	return doc.to_json()


func test_free_key_of_an_svg_asset_puts_restored_before_the_hidden_suffix() -> void:
	var s := AssetStore.new()
	s.from_json({"face_svg": _svg_entry("face"), "face_restored_svg": _svg_entry("face_restored")})
	assert_eq(s.free_key("face_svg", true), "face_restored2_svg")
	assert_eq(s.free_key("table_svg", true), "table_svg")


func test_restore_of_an_svg_asset_onto_a_taken_key_keeps_the_suffix_last_and_renames() -> void:
	var s := AssetStore.new()
	s.from_json({"face_svg": _drawn_svg("face")})
	var id: int = (s.trash("face_svg", 1)["binned"] as Array[int])[0]
	s.serialize("face_svg", AssetDocument.new())
	assert_eq(s.restore(id), "face_restored_svg")
	assert_eq(s.materialize("face_restored_svg").name, "face_restored")
	assert_true(s.materialize("face_restored_svg").is_svg())


func test_restore_of_an_svg_asset_onto_its_own_key_leaves_its_name_alone() -> void:
	var s := AssetStore.new()
	s.from_json({"face_svg": _drawn_svg("face")})
	var id: int = (s.trash("face_svg", 1)["binned"] as Array[int])[0]
	assert_eq(s.restore(id), "face_svg")
	assert_eq(s.materialize("face_svg").name, "face")


func test_trash_of_a_folder_is_one_batch_named_after_the_folder() -> void:
	var s := AssetStore.new()
	s.from_json({"f/a": _drawn(), "f/b": _drawn()})
	var ids: Array[int] = s.trash("f", 3)["binned"]
	var units := s.bin.list_grouped()
	assert_size(units, 1)
	assert_eq(units[0]["folder"], "f")
	assert_eq(units[0]["batch"], ids[0])


func test_trash_of_one_asset_is_no_batch() -> void:
	var s := AssetStore.new()
	s.from_json({"f/a": _drawn()})
	var id: int = (s.trash("f/a", 3)["binned"] as Array[int])[0]
	assert_false(s.bin.entry(id).has("batch"))
