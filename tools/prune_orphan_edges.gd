extends SceneTree
## One-time cleanup: removes edges that no face boundary and no Line chain uses, then every vertex
## left with no edge/face reference -- the same OrphanScan the editor runs on open (and offers to
## clear from its stray-geometry prompt). Traced to the (now-fixed) TopologyOps.delete_shape bug: it
## deleted a shape's Border/Hole FACES (Layer Border holes included) but only collected the shape's
## OWN boundary edges, so a Hole's/Border's freshly-minted edges and vertices stayed behind -- drawn
## as stray vertex handles in Vertex mode, owned by nothing. prune_orphan_vertices.gd cannot see
## them (each vertex still has an edge), which is why this exists.
## DRY RUN by default -- prints what it would remove and writes nothing. Pass --apply to write:
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/prune_orphan_edges.gd
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/prune_orphan_edges.gd -- --apply
## Close the editor first: its autosave would otherwise write the old store back over the result.


func _initialize() -> void:
	var apply := OS.get_cmdline_user_args().has("--apply")
	var total_edges := 0
	var total_verts := 0

	var store := AssetStoreIO.open(SettingsKeys.DEFAULT_STORE_PATH)
	if store == null:
		print("store file failed to parse -- aborting")
		quit(1)
		return
	var store_dirty := false
	for key in store.all_keys():
		var doc := store.materialize(key)
		var found := OrphanScan.clear(doc)  # mutates only the throwaway materialized doc
		if OrphanScan.is_clean(found):
			continue
		total_edges += (found["edges"] as Array).size()
		total_verts += (found["vertices"] as Array).size()
		print("store: %s -- %d orphan edge(s), %d orphan vertex(es)" % [
			key, (found["edges"] as Array).size(), (found["vertices"] as Array).size()])
		if apply:
			store.serialize(key, doc)
			store_dirty = true
	if store_dirty:
		var err := AssetStoreIO.save(store, SettingsKeys.DEFAULT_STORE_PATH)
		if err != OK:
			print("FAILED to write store (%d) -> %s" % [err, SettingsKeys.DEFAULT_STORE_PATH])
	print("%s -- %d orphan edge(s), %d orphan vertex(es)" % [
		"applied" if apply else "dry run (pass -- --apply to write)", total_edges, total_verts])
	quit(0)
