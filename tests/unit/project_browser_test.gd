extends "res://tests/framework/temp_dir_test_case.gd"
## Tests for ProjectBrowser pure file logic (list_tree, rename, delete, new_folder).


func _make_tree() -> void:
	# ROOT/
	#   a/
	#     x.svgart
	#     sub/
	#       deep.svgart
	#   b.svgart
	#   note.txt        <- filtered out
	#   .dotfile        <- filtered out
	DirAccess.make_dir_recursive_absolute(ROOT + "/a/sub")
	_write(ROOT + "/a/x.svgart", "{}")
	_write(ROOT + "/a/sub/deep.svgart", "{}")
	_write(ROOT + "/b.svgart", "{}")
	_write(ROOT + "/note.txt", "ignored")
	_write(ROOT + "/.dotfile", "ignored")


func test_list_tree_flat_no_expansion() -> void:
	_make_tree()
	var rows := ProjectBrowser.list_tree(ROOT, {})
	# Without expansion: folders at depth 0, then files at depth 0; children of 'a' hidden.
	# Expected: [a/ (dir,0), b (file,0)]
	assert_size(rows, 2)
	assert_true(rows[0]["is_dir"])
	assert_eq(rows[0]["name"], "a")
	assert_eq(rows[0]["depth"], 0)
	assert_true(rows[0]["has_children"])
	assert_false(rows[1]["is_dir"])
	assert_eq(rows[1]["name"], "b")
	assert_eq(rows[1]["depth"], 0)


func test_list_tree_expanded_dir() -> void:
	_make_tree()
	var expanded: Dictionary = {}
	expanded[ROOT + "/a"] = true
	var rows := ProjectBrowser.list_tree(ROOT, expanded)
	# With 'a' expanded: [a/(0), sub/(1), x(1), b(0)]
	assert_size(rows, 4)
	assert_eq(rows[0]["name"], "a")
	assert_eq(rows[0]["depth"], 0)
	assert_eq(rows[1]["name"], "sub")
	assert_eq(rows[1]["depth"], 1)
	assert_true(rows[1]["has_children"])
	assert_eq(rows[2]["name"], "x")
	assert_eq(rows[2]["depth"], 1)
	assert_eq(rows[3]["name"], "b")
	assert_eq(rows[3]["depth"], 0)


func test_list_tree_nested_expansion() -> void:
	_make_tree()
	var expanded: Dictionary = {}
	expanded[ROOT + "/a"] = true
	expanded[ROOT + "/a/sub"] = true
	var rows := ProjectBrowser.list_tree(ROOT, expanded)
	# [a/(0), sub/(1), deep(2), x(1), b(0)]
	assert_size(rows, 5)
	assert_eq(rows[2]["name"], "deep")
	assert_eq(rows[2]["depth"], 2)


func test_list_tree_filters_non_svgart_and_dotfiles() -> void:
	_make_tree()
	var rows := ProjectBrowser.list_tree(ROOT, {})
	for r: Dictionary in rows:
		assert_true(r["is_dir"] or (r["name"] as String) != "note")
		assert_false((r["name"] as String).begins_with("."))


func test_list_tree_empty_dir() -> void:
	var rows := ProjectBrowser.list_tree(ROOT, {})
	assert_empty(rows)


func test_list_tree_missing_dir() -> void:
	var rows := ProjectBrowser.list_tree("user://nonexistent_dir_xyz", {})
	assert_empty(rows)


func test_list_all_files_finds_every_svgart_regardless_of_expansion() -> void:
	_make_tree()
	var files := ProjectBrowser.list_all_files(ROOT)
	assert_size(files, 3)
	assert_has(files, ROOT + "/a/x.svgart")
	assert_has(files, ROOT + "/a/sub/deep.svgart")
	assert_has(files, ROOT + "/b.svgart")


func test_list_all_files_filters_non_svgart_and_dotfiles() -> void:
	_make_tree()
	var files := ProjectBrowser.list_all_files(ROOT)
	for f: String in files:
		assert_eq(f.get_extension(), "svgart")


func test_list_all_files_empty_dir() -> void:
	var files := ProjectBrowser.list_all_files(ROOT)
	assert_size(files, 0)


func test_list_all_files_missing_dir() -> void:
	var files := ProjectBrowser.list_all_files("user://nonexistent_dir_xyz")
	assert_size(files, 0)


func test_rename_file() -> void:
	_write(ROOT + "/old.svgart", "{}")
	var new_path := ProjectBrowser.rename(ROOT + "/old.svgart", "new")
	assert_eq(new_path, ROOT + "/new.svgart")
	assert_true(FileAccess.file_exists(ROOT + "/new.svgart"))
	assert_false(FileAccess.file_exists(ROOT + "/old.svgart"))


func test_rename_file_conflict() -> void:
	_write(ROOT + "/a.svgart", "{}")
	_write(ROOT + "/b.svgart", "{}")
	var result := ProjectBrowser.rename(ROOT + "/a.svgart", "b")
	assert_eq(result, "")
	assert_true(FileAccess.file_exists(ROOT + "/a.svgart"))


func test_rename_same_name_noop() -> void:
	_write(ROOT + "/x.svgart", "{}")
	var result := ProjectBrowser.rename(ROOT + "/x.svgart", "x")
	assert_eq(result, ROOT + "/x.svgart")
	assert_true(FileAccess.file_exists(ROOT + "/x.svgart"))


func test_rename_dir() -> void:
	DirAccess.make_dir_recursive_absolute(ROOT + "/olddir")
	_write(ROOT + "/olddir/f.svgart", "{}")
	var new_path := ProjectBrowser.rename(ROOT + "/olddir", "newdir")
	assert_eq(new_path, ROOT + "/newdir")
	assert_true(DirAccess.dir_exists_absolute(ROOT + "/newdir"))
	assert_false(DirAccess.dir_exists_absolute(ROOT + "/olddir"))


func test_delete_file() -> void:
	_write(ROOT + "/del.svgart", "{}")
	var err := ProjectBrowser.delete(ROOT + "/del.svgart")
	assert_eq(err, OK)
	assert_false(FileAccess.file_exists(ROOT + "/del.svgart"))


func test_delete_dir_recursive() -> void:
	DirAccess.make_dir_recursive_absolute(ROOT + "/sub")
	_write(ROOT + "/sub/f.svgart", "{}")
	var err := ProjectBrowser.delete(ROOT + "/sub")
	assert_eq(err, OK)
	assert_false(DirAccess.dir_exists_absolute(ROOT + "/sub"))


func test_new_folder() -> void:
	var err := ProjectBrowser.new_folder(ROOT, "myfolder")
	assert_eq(err, OK)
	assert_true(DirAccess.dir_exists_absolute(ROOT + "/myfolder"))


func test_new_folder_conflict() -> void:
	DirAccess.make_dir_recursive_absolute(ROOT + "/existing")
	var err := ProjectBrowser.new_folder(ROOT, "existing")
	assert_eq(err, ERR_ALREADY_EXISTS)
