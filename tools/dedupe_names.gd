extends SceneTree
## One-time migration: applies TopologyOps' full-path name-uniqueness rule (see
## .claude/docs/NAME_UNIQUENESS.md) retroactively to every asset already in the single-file store --
## the same fix `_on_layer_rename`/`_on_shape_rename_requested`/`duplicate_layer`/`add_hole` now
## apply going forward, run once over existing data. For each asset, in order: dedupes top-level
## layers, then each layer's own sub-layers, then each layer's direct shape children (skipping
## Borders, Holes, and any shape resolving through the parent-name pattern -- see
## TopologyOps.dedupe_shape_sibling_name), then each shape's own Hole children. Non-destructive to
## anything else -- only ever renames the LATER of two colliding siblings, never touches a name that
## isn't actually ambiguous.
##
## GOTCHA (same as tools/asset_gen.gd): the editor holds the whole store in memory and rewrites the
## file wholesale on save -- close the editor before running this, or its own next save clobbers
## the fix. Run via:
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/dedupe_names.gd


func _initialize() -> void:
	var store := AssetStoreIO.open(SettingsKeys.DEFAULT_STORE_PATH)
	if store == null:
		print("store file failed to parse -- aborting")
		quit(1)
		return

	var total_changes := 0
	var touched_assets := 0
	var store_dirty := false

	for key in store.all_keys():
		var doc := store.materialize(key)
		var changes := _dedupe_document(doc, key)
		if not changes.is_empty():
			for line in changes:
				print(line)
			store.serialize(key, doc)
			store_dirty = true
			touched_assets += 1
			total_changes += changes.size()

	if store_dirty:
		var err := AssetStoreIO.save(store, SettingsKeys.DEFAULT_STORE_PATH)
		if err != OK:
			print("FAILED to write store (%d) -> %s" % [err, SettingsKeys.DEFAULT_STORE_PATH])
			quit(1)
			return

	print("done -- %d rename(s) across %d asset(s)" % [total_changes, touched_assets])
	quit(0)


## Runs the full dedupe pass over one document, mutating it in place. Returns an audit log, one
## line per rename actually applied.
func _dedupe_document(doc: AssetDocument, asset_key: String) -> PackedStringArray:
	var changes := PackedStringArray()

	var top_level := doc.layers.order().filter(func(id: int) -> bool: return not doc.layers.is_sub_layer(id))
	_dedupe_layer_group(doc, -1, top_level, asset_key, changes)
	for lid in top_level:
		_dedupe_layer_group(doc, lid, doc.layers.children_of(lid), asset_key, changes)

	for lid in doc.layers.order():
		_dedupe_shape_group(doc, lid, asset_key, changes)

	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f != null and f.border_of == -1 and f.hole_of == -1:
			_dedupe_hole_group(doc, fid, asset_key, changes)

	return changes


func _dedupe_layer_group(doc: AssetDocument, parent_id: int, ids: Array[int], asset_key: String, changes: PackedStringArray) -> void:
	for lid in ids:
		var l := doc.layers.get_layer(lid)
		if l == null:
			continue
		var fixed := TopologyOps.dedupe_layer_sibling_name(doc, parent_id, lid, l.name, l.side, l.side_v, l.side_r)
		if fixed != l.name:
			changes.append("%s: layer[%d] '%s' -> '%s'" % [asset_key, lid, l.name, fixed])
			doc.layers.rename(lid, fixed)


func _dedupe_shape_group(doc: AssetDocument, layer_id: int, asset_key: String, changes: PackedStringArray) -> void:
	for fid in doc.faces.ids_in_layer(layer_id):
		var f := doc.faces.get_face(fid)
		if f == null or f.border_of != -1 or f.hole_of != -1 or f.name == "":
			continue
		if TopologyOps.shape_uses_parent_name(doc, f):
			continue
		var fixed := TopologyOps.dedupe_shape_sibling_name(doc, layer_id, fid, f.name)
		if fixed != f.name:
			changes.append("%s: shape[%d] '%s' -> '%s'" % [asset_key, fid, f.name, fixed])
			TopologyOps.set_shape_name(doc, fid, fixed)


func _dedupe_hole_group(doc: AssetDocument, parent_face_id: int, asset_key: String, changes: PackedStringArray) -> void:
	for hid in TopologyOps.find_holes(doc, parent_face_id):
		var hf := doc.faces.get_face(hid)
		var fixed := TopologyOps.dedupe_hole_sibling_name(doc, parent_face_id, hid, hf.name)
		if fixed != hf.name:
			changes.append("%s: hole[%d] (of shape %d) '%s' -> '%s'" % [asset_key, hid, parent_face_id, hf.name, fixed])
			TopologyOps.set_shape_name(doc, hid, fixed)
