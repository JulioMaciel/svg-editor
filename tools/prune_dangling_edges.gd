extends SceneTree
## One-time cleanup: removes edges whose "a" or "b" vertex id no longer exists in VertexStore --
## the inverse of prune_orphan_vertices.gd's problem. Traced to the (now-fixed) EditTool bug where
## Vertex/Edge/Curve mode could still grab a Component/Shape-Component instance's own cloned
## geometry: a Vertex-mode press-on-edge minted a new vertex and split the edge, but the very same
## gesture's live-change immediately re-ran ShapeComponentOps/ComponentOps resync, which
## unconditionally re-derives the instance's tracked vertices/edges from its instance_*_map and has
## no notion of an untracked extra -- so the freshly-split edge survived as a dangling reference
## once its far endpoint (never added to any map) got overwritten/removed on a later tick, while the
## stray edge pointing at it did not. Renders as a straight line to VertexStore.get_pos's
## Vector2.ZERO fallback for the missing id -- a stray chord shooting off toward the origin. Scans
## every asset in the single-file store plus every loose .svgart under the projects dir, since
## either could carry pre-fix garbage. Non-destructive to anything else: only removes edges with a
## dangling endpoint, leaves geometry, layers, and everything else untouched. Run via:
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/prune_dangling_edges.gd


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
				print("store: %s -- pruned %d dangling edge(s)" % [key, pruned])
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
				print("loose: %s -- pruned %d dangling edge(s)" % [rel, pruned])
			else:
				print("loose: FAILED to write (%d) -> %s" % [err, full_path])

	print("done -- %d dangling edge(s) pruned across %d asset(s)" % [total_pruned, touched_assets])
	quit(0)


## Removes every edge in `doc` whose "a" or "b" endpoint has no VertexStore entry. Returns the
## count removed.
func _prune(doc: AssetDocument) -> int:
	var pruned := 0
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		if e != null and (not doc.vertices.has(e.a) or not doc.vertices.has(e.b)):
			doc.edges.remove(eid)
			pruned += 1
	return pruned


## Recursively collects every .svgart file under `dir`, as its path relative to `root` with the
## extension stripped -- same walk migrate_projects_to_store.gd/prune_orphan_vertices.gd use.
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
