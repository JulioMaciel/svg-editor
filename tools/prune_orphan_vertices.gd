extends SceneTree
## One-time cleanup: removes orphan vertices (no edge, no face using them) left behind by the
## delete_layer bug fixed alongside this tool -- delete_layer used to remove a layer's edges/faces
## directly instead of routing through delete_edge/delete_face, so it never pruned the vertices
## those entities left stranded (see TopologyOps.delete_layer). Scans every asset in the single-file
## store plus every loose .svgart under the projects dir, since either could carry pre-fix garbage.
## Non-destructive to anything else: only removes vertices with zero edge/face references, leaves
## geometry, layers, and everything else untouched. Run via:
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/prune_orphan_vertices.gd


func _initialize() -> void:
	var total_pruned := 0
	var touched_assets := 0

	var store := AssetStoreIO.open(SettingsKeys.DEFAULT_STORE_PATH)
	if store == null:
		print("store file failed to parse -- aborting store pass")
	else:
		var store_dirty := false
		for key in store.all_keys():
			var doc := store.materialize(key)
			var pruned := _prune(doc)
			if pruned > 0:
				store.serialize(key, doc)
				store_dirty = true
				touched_assets += 1
				total_pruned += pruned
				print("store: %s -- pruned %d orphan vertex(es)" % [key, pruned])
		if store_dirty:
			var err := AssetStoreIO.save(store, SettingsKeys.DEFAULT_STORE_PATH)
			if err != OK:
				print("FAILED to write store (%d) -> %s" % [err, SettingsKeys.DEFAULT_STORE_PATH])

	var root := SettingsKeys.DEFAULT_PROJECTS_DIR
	var loose := PackedStringArray()
	_walk(root, root, loose)
	for rel in loose:
		var full_path := root.path_join(rel + "." + DocumentIO.EXTENSION)
		var doc := DocumentIO.open(full_path)
		if doc == null:
			print("loose: skipped (failed to open) %s" % full_path)
			continue
		var pruned := _prune(doc)
		if pruned > 0:
			var err := DocumentIO.save(doc, full_path)
			if err == OK:
				touched_assets += 1
				total_pruned += pruned
				print("loose: %s -- pruned %d orphan vertex(es)" % [rel, pruned])
			else:
				print("loose: FAILED to write (%d) -> %s" % [err, full_path])

	print("done -- %d orphan vertex(es) pruned across %d asset(s)" % [total_pruned, touched_assets])
	quit(0)


## Removes every vertex in `doc` with no edge and no face referencing it. Returns the count removed.
func _prune(doc: AssetDocument) -> int:
	var pruned := 0
	for vid in doc.vertices.ids():
		if doc.edges.using_vertex(vid).is_empty() and doc.faces.using_vertex(vid).is_empty():
			doc.vertices.remove(vid)
			pruned += 1
	return pruned


## Recursively collects every .svgart file under `dir`, as its path relative to `root` with the
## extension stripped -- same walk migrate_projects_to_store.gd uses.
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
