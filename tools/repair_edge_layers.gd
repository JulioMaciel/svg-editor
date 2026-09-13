extends SceneTree
## One-time cleanup: puts every face's boundary edges back on that face's own layer. Shapes moved
## off a layer used to leave their edges behind -- Face mode selects faces only, and
## move_selection_to_layer moved exactly what was selected (now fixed, it carries the boundary
## along). The art follows the FACE's layer, so the leftovers drew nothing but still made the shape
## hoverable/clickable/box-selectable, and their vertices lit its Layers-panel row up: the
## 2026-09-13 hidden-shape selection bug. TopologyOps.edge_visible refuses those edges now, so this
## is a data tidy-up rather than a fix in its own right -- but a shape whose outline lives on
## another layer still misreports per-layer edge counts, follows the wrong layer's opacity, and
## breaks again the moment anything reads an edge's layer directly.
##
## An edge bounding no face at all is left alone (a faceless chain answers for itself), and so is
## one already sharing a layer with any face it bounds. Otherwise it moves to the FRONTMOST owning
## face's layer (paint-order last in doc.faces.ids(), the same "topmost wins" rule split/hull use).
## Scans every asset in the single-file store plus every loose .svgart under the projects dir.
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/repair_edge_layers.gd -- --dry-run


func _initialize() -> void:
	var dry_run := "--dry-run" in OS.get_cmdline_user_args()
	var total_moved := 0
	var touched_assets := 0
	if dry_run:
		print("DRY RUN -- nothing will be written")

	var store := AssetStoreIO.open(SettingsKeys.DEFAULT_STORE_PATH)
	if store == null:
		print("store file failed to parse -- aborting store pass")
	else:
		var store_dirty := false
		for key in store.all_keys():
			var doc := store.materialize(key)
			if doc == null:
				continue
			var moved := _repair(doc, key)
			if moved > 0:
				if not dry_run:
					store.serialize(key, doc)
					store_dirty = true
				touched_assets += 1
				total_moved += moved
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
		var moved := _repair(doc, rel)
		if moved > 0:
			touched_assets += 1
			total_moved += moved
			if not dry_run:
				var err := DocumentIO.save(doc, full_path)
				if err != OK:
					print("loose: FAILED to write (%d) -> %s" % [err, full_path])

	print("done -- %d edge(s) moved back onto their face's layer across %d asset(s)" % [total_moved, touched_assets])
	quit(0)


## Moves every edge that bounds faces but shares a layer with none of them onto the frontmost such
## face's layer. Returns the count moved, and prints a per-layer breakdown for each touched asset.
func _repair(doc: AssetDocument, key: String) -> int:
	var rank: Dictionary[int, int] = {}   # face id -> paint order (higher == frontmost)
	var order := 0
	for fid in doc.faces.ids():
		rank[fid] = order
		order += 1

	var moved := 0
	var per_layer: Dictionary[int, int] = {}   # destination layer -> edges moved onto it
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		var owners := TopologyOps.faces_along_edge(doc, eid)
		if owners.is_empty():
			continue
		var best_fid := -1
		var consistent := false
		for fid in owners:
			var f := doc.faces.get_face(fid)
			if f == null:
				continue
			if f.layer == e.layer:
				consistent = true
				break
			if best_fid == -1 or int(rank[fid]) > int(rank[best_fid]):
				best_fid = fid
		if consistent or best_fid == -1:
			continue
		var target: int = doc.faces.get_face(best_fid).layer
		doc.edges.set_layer(eid, target)
		per_layer[target] = int(per_layer.get(target, 0)) + 1
		moved += 1

	if moved > 0:
		var parts: PackedStringArray = []
		for lid in per_layer:
			var l := doc.layers.get_layer(int(lid))
			parts.append("%s:%d" % [(l.name if l != null else str(lid)), int(per_layer[lid])])
		print("%s -- moved %d edge(s) -> %s" % [key, moved, ", ".join(parts)])
	return moved


## Recursively collects every .svgart file under `dir`, as its path relative to `root` with the
## extension stripped -- same walk prune_dangling_edges.gd/prune_orphan_vertices.gd use.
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
