extends SceneTree
## Perf + sanity check for Subtract Z (ShapeSubtract.plan_z) against every grid asset in the REAL
## store, with the WHOLE asset selected -- the case it exists for (a converted SVG's hidden overdraw).
## A plan runs on every debounced slider tick, so its cost decides whether the panel feels live.
## Reports what it trims, what it keeps as is (a Border, a Stroke, a ring that will not rebuild
## exactly), how many junction vertices the surviving shapes gain, and the vertex count after Apply
## on a scratch copy -- the cheapest way to see, on real art, what a trim would do without opening
## the editor. See .claude/docs/SUBTRACT.md "Subtract Z".
##   Godot_v4.7.1-stable_win64.exe --headless --path . --script res://tools/bench_subtract_z.gd
##
## `-- --audit [name...]` also checks the contract on each (named) asset after Apply: the area the
## shapes still share (sum of net areas minus their union, before -> after) and the pixels the
## game render changed (AssetPreviewRenderer at 16 px per cell, any channel off by more than 15%).
## Renders are slow on big assets -- name the ones to audit.


const AUDIT_PX_PER_CELL := 16
const AUDIT_MAX_PX := 1024
const AUDIT_CHANNEL_DIFF := 0.15


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var audit := args.has("--audit")
	var only: Array[String] = []
	for a in args:
		if a != "--audit":
			only.append(a)
	var store := AssetStoreIO.open(SettingsKeys.DEFAULT_STORE_PATH)
	if store == null:
		print("store failed to parse")
		quit(1)
		return
	print("%-24s | %7s | %6s | %7s | %5s | %11s | %s" % ["asset", "plan ms", "faces", "trimmed", "split",
		"vertices", "notes"])
	var slowest := 0.0
	for key in store.all_keys():
		if not only.is_empty() and not only.has(str(key)):
			continue
		var doc := store.materialize(key)
		if doc == null or doc.is_svg() or doc.faces.size() < 2:
			continue
		# A stored Border can be stale; the editor re-derives it on every change, so both renders must.
		TopologyOps.resync_borders(doc)
		var all := _all(doc)
		var t0 := Time.get_ticks_usec()
		var p := ShapeSubtract.plan_z(doc, all, ShapeSubtract.Z_DEFAULT_AREA)
		var ms := float(Time.get_ticks_usec() - t0) / 1000.0
		slowest = maxf(slowest, ms)
		var after := doc.vertices.size()
		var res := AssetDocument.new()
		res.restore(doc.snapshot())
		var split := 0
		if bool(p["changed"]):
			split = int(ShapeSubtract.apply(res, p)["split"])
			TopologyOps.resync_borders(res)
			after = res.vertices.size()
		var notes: Array[String] = []
		if not String(p["refusal"]).is_empty():
			notes.append(String(p["refusal"]).left(50))
		for k in ["vanished", "discarded", "kept_border", "kept_stroke", "kept_complex"]:
			if int(p.get(k, 0)) > 0:
				notes.append("%d %s" % [int(p[k]), k])
		print("%-24s | %7.1f | %6d | %7d | %5d | %5d>%-5d | %s" % [str(key).left(24), ms, doc.faces.size(),
			(p["faces"] as Array).size(), split, doc.vertices.size(), after, ", ".join(notes)])
		if audit and bool(p["changed"]):
			_audit(doc, res)
	print("slowest plan %.1f ms" % slowest)
	quit(0)


func _all(doc: AssetDocument) -> Array[int]:
	var all: Array[int] = []
	for fid in doc.faces.ids():
		all.append(fid)
	return all


func _audit(before: AssetDocument, after: AssetDocument) -> void:
	var t0 := Time.get_ticks_msec()
	var shared_before := _shared_area(before)
	var shared_after := _shared_area(after)
	# 16 px per cell, but never past AUDIT_MAX_PX across: an unfitted converted asset is hundreds of
	# cells wide, and a 10k-px composite took longer than the rest of the audit put together.
	var frame := ExportBounds.compute(before)
	var px := clampi(floori(float(AUDIT_MAX_PX) / float(maxi(frame.size.x, frame.size.y))), 1, AUDIT_PX_PER_CELL)
	var img_a := AssetPreviewRenderer.render(before, px)
	var img_b := AssetPreviewRenderer.render(after, px)
	var changed := -1
	if img_a.get_size() == img_b.get_size():
		changed = 0
		for y in img_a.get_height():
			for x in img_a.get_width():
				var ca := img_a.get_pixel(x, y)
				var cb := img_b.get_pixel(x, y)
				if maxf(maxf(absf(ca.r - cb.r), absf(ca.g - cb.g)), absf(ca.b - cb.b)) > AUDIT_CHANNEL_DIFF:
					changed += 1
	print("    audit: shared area %.3f -> %.4f cells^2, changed px %s of %dx%d at %d px/cell (%d ms)" % [
		shared_before, shared_after, str(changed) if changed >= 0 else "size differs",
		img_a.get_width(), img_a.get_height(), px, Time.get_ticks_msec() - t0])


## Summed area of every pairwise overlap between opaque, visible shapes (bbox-culled; an area three
## shapes share counts per pair) -- what the shapes cover twice or more. A whole-asset union was
## hours on a 162-shape asset.
func _shared_area(doc: AssetDocument) -> float:
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	var keys: Array[PackedVector2Array] = []
	var boxes: Array[Rect2] = []
	for fid in doc.faces.ids():
		if not ShapeSubtract._z_cutter(doc, fid, cutting):
			continue
		var r := ShapeSubtract.cutter_region(doc, fid, cutting)
		if (r["outer"] as PackedVector2Array).size() < 3:
			continue
		keys.append(RegionBool.keyhole(r))
		boxes.append(RegionBool.bbox(r["outer"]))
	var shared := 0.0
	for i in keys.size():
		for j in range(i + 1, keys.size()):
			if not boxes[i].intersects(boxes[j]):
				continue
			for region in RegionBool.classify(Geometry2D.intersect_polygons(keys[i], keys[j])):
				shared += RegionBool.net_area(region)
	return shared
