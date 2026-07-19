extends SceneTree
## One-time migration: folds every existing per-file .svgart under the projects dir into the single
## AssetStore file (see features/asset_store.gd, documents/asset_store_io.gd — replaced one-
## .svgart-file-per-asset, see CLAUDE.md "Single-file asset store"). Deliberately non-destructive:
## original .svgart files are left untouched on disk afterward, and an entry already present in the
## store is never overwritten — so this is safe to re-run (e.g. after adding more files to the old
## projects dir later); it only ever fills in keys that aren't in the store yet. Run once via:
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/migrate_projects_to_store.gd


func _initialize() -> void:
	var root := SettingsKeys.DEFAULT_PROJECTS_DIR
	var store := AssetStoreIO.open(SettingsKeys.DEFAULT_STORE_PATH)
	if store == null:
		print("existing store file failed to parse -- aborting, nothing written")
		quit(1)
		return

	var found := PackedStringArray()
	_walk(root, root, found)

	var migrated := 0
	var skipped := 0
	for key in found:
		if store.has(key):
			print("skipped (already in store) %s" % key)
			skipped += 1
			continue
		var full_path := root.path_join(key + "." + DocumentIO.EXTENSION)
		var doc := DocumentIO.open(full_path)
		if doc == null:
			print("skipped (failed to open) %s" % full_path)
			continue
		store.serialize(key, doc)
		migrated += 1
		print("migrated %s" % key)

	var err := AssetStoreIO.save(store, SettingsKeys.DEFAULT_STORE_PATH)
	if err == OK:
		print("wrote %d asset(s) (%d already present) -> %s" % [migrated, skipped, SettingsKeys.DEFAULT_STORE_PATH])
	else:
		print("FAILED to write store (%d) -> %s" % [err, SettingsKeys.DEFAULT_STORE_PATH])
	quit(0 if err == OK else 1)


## Recursively collects every .svgart file under `dir`, as its path relative to `root` with the
## extension stripped — exactly the key it'll get in the store.
func _walk(dir: String, root: String, out: PackedStringArray) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full := dir.path_join(entry)
			if DirAccess.dir_exists_absolute(full):
				_walk(full, root, out)
			elif entry.get_extension() == DocumentIO.EXTENSION:
				var rel := full.trim_prefix(root).trim_prefix("/")
				out.append(rel.get_basename())
		entry = d.get_next()
	d.list_dir_end()
