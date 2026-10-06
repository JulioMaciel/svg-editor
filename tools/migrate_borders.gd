extends SceneTree
## ONE-TIME migration -- delete this file once it has run (CLAUDE.md "No legacy code"). The Outline merge retired
## the per-shape Border (`FaceData.border_of`, a derived live-linked face): every stored Border becomes an ORDINARY
## shape (same fill, same loop, same z-slot: it looks exactly as before, it just stops following its parent), and
## the Border-only keys are stripped from the store.
##
##   Godot_v4.7.1-stable_win64.exe --headless --path . --script res://tools/migrate_borders.gd -- [in] [out] [--dry]
##
## `in` / `out` default to the real store (SettingsKeys.DEFAULT_STORE_PATH); run it on a COPY first. For an in-place
## run close the editor and back the store up first.
##
## Pass 1 works on the RAW stored dictionaries, so it does not depend on which FaceData fields the code still has:
## every face with `border_of` loses `border_of` / `border_offsets` / `border_width`, and every edge loses
## `border_authored` (every curve mutator used to set it on ANY edge, so far more edges carry it than Border edges do).
## Pass 2 materialises each asset that held a Border and renames its ex-Borders `<parent name> outline` / `outline`
## (deduped per layer: they get Layers-panel rows of their own now). Before saving, each such asset is rendered
## before and after at 128 px and the run ABORTS on any pixel difference. Untouched assets only get the format
## `version` stamp.

const RENDER_SIDE := 128


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var paths: Array[String] = []
	for a in args:
		if not a.begins_with("--"):
			paths.append(a)
	var dry := args.has("--dry")
	var in_path: String = paths[0] if paths.size() > 0 else String(SettingsKeys.DEFAULT_STORE_PATH)
	var out_path: String = paths[1] if paths.size() > 1 else in_path
	var store := AssetStoreIO.open(in_path)
	if store == null:
		print("store failed to parse: ", in_path)
		quit(1)
		return
	if not _bin_is_clean(store):
		print("WARNING: the recycle bin holds a Border -- not handled, aborting")
		quit(1)
		return

	var raw := store.to_json()
	var found: Dictionary[String, Array] = {}  # asset key -> [{"face", "parent_name", "instance"}]
	var stripped_edges := 0
	for key: String in raw:
		var d: Dictionary = raw[key]
		var faces: Dictionary = (d.get("faces", {}) as Dictionary).get("items", {})
		for fid_text: String in faces:
			var f: Dictionary = faces[fid_text]
			if not f.has("border_of"):
				continue
			var parent: Dictionary = faces.get(str(int(f["border_of"])), {})
			if not found.has(key):
				found[key] = []
			found[key].append({"face": int(fid_text), "parent_name": String(parent.get("name", "")),
				"instance": parent.has("instance_of")})
			f.erase("border_of")
			f.erase("border_offsets")
			f.erase("border_width")
		var edges: Dictionary = (d.get("edges", {}) as Dictionary).get("items", {})
		for eid_text: String in edges:
			if (edges[eid_text] as Dictionary).erase("border_authored"):
				stripped_edges += 1

	var migrated := AssetStore.new()
	migrated.from_json(raw)
	migrated.bin.from_json(store.bin.to_json())
	var ex_borders := 0
	for key: String in found:
		var before := store.materialize(key)
		var after := migrated.materialize(key)
		for entry: Dictionary in found[key]:
			var fid: int = entry["face"]
			var f := after.faces.get_face(fid)
			var base := "%s outline" % entry["parent_name"] if not String(entry["parent_name"]).is_empty() else "outline"
			f.name = TopologyOps.dedupe_shape_sibling_name(after, f.layer, fid, base)
			ex_borders += 1
			print("%-16s face %-5d -> '%s'%s" % [key, fid, f.name, "   (instance Border: now static)" if entry["instance"] else ""])
		var bg := AssetPreviewRenderer.DEFAULT_BG
		var img_before := AssetPreviewRenderer.render(before, before.px_per_cell, bg, RENDER_SIDE)
		var img_after := AssetPreviewRenderer.render(after, after.px_per_cell, bg, RENDER_SIDE)
		if img_before.get_size() != img_after.get_size() or img_before.get_data() != img_after.get_data():
			print("ABORT: %s renders differently after the migration" % key)
			quit(1)
			return
		print("%-16s render identical at %d px (%s)" % [key, RENDER_SIDE, img_before.get_size()])
		migrated.serialize(key, after)
	var stamped := migrated.to_json()  # untouched assets keep their raw (edge-stripped) dict, only the version moves
	for key: String in stamped:
		if not found.has(key):
			(stamped[key] as Dictionary)["version"] = AssetDocument.FORMAT_VERSION
	migrated.from_json(stamped)

	print("%d ex-Border(s) in %d asset(s); %d border_authored flag(s) stripped" % [ex_borders, found.size(), stripped_edges])
	if dry:
		print("--dry: nothing written")
		quit(0)
		return
	var err := AssetStoreIO.save(migrated, out_path)
	if err != OK:
		print("save failed: ", err)
		quit(1)
		return
	var text := FileAccess.get_file_as_string(out_path)
	print("wrote %s: border_of x%d, border_authored x%d" % [out_path, text.count("\"border_of\""), text.count("\"border_authored\"")])
	quit(0)


## The recycle bin keeps whole assets too; none held a Border when this was written (checked) -- bail out loudly
## instead of silently leaving one behind.
func _bin_is_clean(store: AssetStore) -> bool:
	return not JSON.stringify(store.bin.to_json()).contains("\"border_of\"")
