class_name ProjectBrowser
extends RefCounted
## Pure, disk-only file-browser logic for the projects directory.
## No UI, no Settings — all filesystem reads and writes go through DirAccess/FileAccess.
## The panel calls these statics; the shell calls rename/delete/new_folder after a signal.


## Returns a flat, display-ordered list of visible rows under `root`.
## Each entry: { path:String, name:String, is_dir:bool, depth:int, has_children:bool }.
## Folders sort before files at each level, both alphabetically.
## A folder's children only appear when expanded.get(path, false) is true.
## `root` itself is not included — callers receive its direct children at depth 0.
static func list_tree(root: String, expanded: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	_walk(root, expanded, -1, result)
	return result


static func _walk(dir_path: String, expanded: Dictionary, depth: int, result: Array[Dictionary]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	var dirs: Array[String] = []
	var files: Array[String] = []
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full := dir_path.path_join(entry)
			if DirAccess.dir_exists_absolute(full):
				dirs.append(entry)
			elif entry.get_extension() == DocumentIO.EXTENSION:
				files.append(entry)
		entry = dir.get_next()
	dir.list_dir_end()
	dirs.sort()
	files.sort()
	var row_depth := depth + 1
	for d: String in dirs:
		var full := dir_path.path_join(d)
		result.append({
			"path": full,
			"name": d,
			"is_dir": true,
			"depth": row_depth,
			"has_children": _has_children(full),
		})
		if expanded.get(full, false):
			_walk(full, expanded, row_depth, result)
	for f: String in files:
		result.append({
			"path": dir_path.path_join(f),
			"name": f.get_basename(),
			"is_dir": false,
			"depth": row_depth,
			"has_children": false,
		})


## Every .svgart file under `root`, recursively, regardless of any UI expansion state (unlike
## `list_tree`, which only descends into folders the caller marks expanded). Used by Atlas Export
## to enumerate every selectable project file up front.
static func list_all_files(root: String) -> PackedStringArray:
	var result := PackedStringArray()
	_walk_all(root, result)
	return result


static func _walk_all(dir_path: String, result: PackedStringArray) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full := dir_path.path_join(entry)
			if DirAccess.dir_exists_absolute(full):
				_walk_all(full, result)
			elif entry.get_extension() == DocumentIO.EXTENSION:
				result.append(full)
		entry = dir.get_next()
	dir.list_dir_end()


## True if `dir_path` contains at least one .svgart file or non-dot subdirectory.
static func _has_children(dir_path: String) -> bool:
	var d := DirAccess.open(dir_path)
	if d == null:
		return false
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full := dir_path.path_join(entry)
			if DirAccess.dir_exists_absolute(full) or entry.get_extension() == DocumentIO.EXTENSION:
				d.list_dir_end()
				return true
		entry = d.get_next()
	d.list_dir_end()
	return false


## Renames a file or folder. For files, `new_name` is the bare basename (extension preserved).
## Returns the new path on success, or "" on failure (name conflict or OS error).
static func rename(old_path: String, new_name: String) -> String:
	var ext := old_path.get_extension()
	var full_new_name := new_name + ("." + ext if not ext.is_empty() else "")
	var new_path := old_path.get_base_dir().path_join(full_new_name)
	if old_path == new_path:
		return old_path
	if FileAccess.file_exists(new_path) or DirAccess.dir_exists_absolute(new_path):
		return ""
	if DirAccess.rename_absolute(old_path, new_path) == OK:
		return new_path
	return ""


## Deletes a file, or recursively removes a directory. Returns Error.
static func delete(path: String) -> Error:
	if FileAccess.file_exists(path):
		return DirAccess.remove_absolute(path)
	return _rmtree(path)


static func _rmtree(dir_path: String) -> Error:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return ERR_CANT_OPEN
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var full := dir_path.path_join(entry)
			if DirAccess.dir_exists_absolute(full):
				var err := _rmtree(full)
				if err != OK:
					dir.list_dir_end()
					return err
			else:
				var err2 := DirAccess.remove_absolute(full)
				if err2 != OK:
					dir.list_dir_end()
					return err2
		entry = dir.get_next()
	dir.list_dir_end()
	return DirAccess.remove_absolute(dir_path)


## Creates a new subfolder inside `parent`. Returns Error.
static func new_folder(parent: String, name: String) -> Error:
	var path := parent.path_join(name)
	if DirAccess.dir_exists_absolute(path):
		return ERR_ALREADY_EXISTS
	return DirAccess.make_dir_recursive_absolute(path)
