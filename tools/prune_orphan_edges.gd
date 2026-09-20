extends SceneTree
## One-time cleanup: removes edges that no face boundary and no Line chain uses, then every vertex
## left with no edge/face reference. Traced to the (now-fixed) TopologyOps.delete_shape bug: it
## deleted a shape's Border/Hole FACES (Layer Border holes included) but only collected the shape's
## OWN boundary edges, so a Hole's/Border's freshly-minted edges and vertices stayed behind -- drawn
## as stray vertex handles in Vertex mode, owned by nothing. prune_orphan_vertices.gd cannot see
## them (each vertex still has an edge), which is why this exists.
## An edge counts as used when some face loop or Line chain has its two endpoints ADJACENT (never
## by edge id, so a same-pair duplicate is kept rather than guessed at). SVG-kind docs hold none of
## these stores and are skipped by construction.
## DRY RUN by default -- prints what it would remove and writes nothing. Pass --apply to write:
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/prune_orphan_edges.gd
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/prune_orphan_edges.gd -- --apply
## Close the editor first: its autosave would otherwise write the old store back over the result.

var _apply := false


func _initialize() -> void:
	_apply = OS.get_cmdline_user_args().has("--apply")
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
		var counts := _prune(doc)
		if counts[0] == 0 and counts[1] == 0:
			continue
		total_edges += counts[0]
		total_verts += counts[1]
		print("store: %s -- %d orphan edge(s), %d orphan vertex(es)" % [key, counts[0], counts[1]])
		if _apply:
			store.serialize(key, doc)
			store_dirty = true
	if store_dirty:
		var err := AssetStoreIO.save(store, SettingsKeys.DEFAULT_STORE_PATH)
		if err != OK:
			print("FAILED to write store (%d) -> %s" % [err, SettingsKeys.DEFAULT_STORE_PATH])
	print("%s -- %d orphan edge(s), %d orphan vertex(es)" % [
		"applied" if _apply else "dry run (pass -- --apply to write)", total_edges, total_verts])
	quit(0)


## Removes (or, on a dry run, only counts -- `doc` is discarded either way) every unused edge and
## then every unreferenced vertex. Returns [edges, vertices].
func _prune(doc: AssetDocument) -> Array[int]:
	var used: Dictionary[Vector2i, bool] = {}
	for fid in doc.faces.ids():
		var loop := doc.faces.get_face(fid).loop
		for i in loop.size():
			used[_pair(int(loop[i]), int(loop[(i + 1) % loop.size()]))] = true
	for lid in doc.lines.ids():
		var chain := doc.lines.get_line(lid).chain
		for i in chain.size() - 1:
			used[_pair(int(chain[i]), int(chain[i + 1]))] = true
	var edges := 0
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		if e != null and not used.has(_pair(e.a, e.b)):
			doc.edges.remove(eid)
			edges += 1
	var verts := 0
	for vid in doc.vertices.ids():
		if doc.edges.using_vertex(vid).is_empty() and doc.faces.using_vertex(vid).is_empty() \
				and not _in_any_line(doc, vid):
			doc.vertices.remove(vid)
			verts += 1
	return [edges, verts]


func _in_any_line(doc: AssetDocument, vid: int) -> bool:
	for lid in doc.lines.ids():
		if doc.lines.get_line(lid).chain.has(vid):
			return true
	return false


func _pair(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))
