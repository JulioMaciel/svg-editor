extends SceneTree
## Perf check for LayerOutline.plan against every layer of every grid asset in the REAL store -- a plan is
## the cost of Add / Update / Apply and of every preview tick of the Layer Outline panel's live ghost, so
## its time against art size decides whether the panel previews live or on release
## (OutlineSession.PREVIEW_BUDGET_MS).
##
## Each layer is planned with its own recipe, then (with the flags) with a heavier one:
##   Godot_v4.7.1-stable_win64.exe --headless --path . --script res://tools/bench_layer_outline.gd
##   ... -- --rings    (also a 2-ring recipe)
##   ... -- --merge    (also a 12px merge distance)
##   ... -- --seal     (also Cracks = Auto)
##   ... -- --band     (also Band mode)
##   ... -- --min 0.5  (only layers whose default plan takes at least this many ms are listed)
##   ... -- --digest   (also an md5 of every layer's plan regions, and one over them all: run it before and
##                      after touching plan/apply -- the two totals must match, the Outline merge's proof that
##                      Layer Outline output did not move)


func _plan_ms(doc: AssetDocument, layer: int, recipe: OutlineRecipe) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var p := LayerOutline.plan(doc, layer, recipe)
	return {"ms": float(Time.get_ticks_usec() - t0) / 1000.0, "regions": (p["regions"] as Array).size(),
		"refusal": String(p["refusal"])}


## md5 of a plan's regions: ring, hole count, area, tolerance and every anchor / handle of every refit outline
## (outer, then each hole).
func _digest(p: Dictionary) -> String:
	var text := String(p["refusal"])
	for r: Dictionary in (p["regions"] as Array):
		var rings: Array[SvgSubpath] = [r["outer"]]
		rings.append_array(r["holes"] as Array[SvgSubpath])
		text += "|%d/%d/%.6f/%.6f" % [int(r["ring"]), rings.size() - 1, float(r["area"]), float(r["tol"])]
		for sp in rings:
			text += "#"
			for i in sp.anchors.size():
				text += ";%.6f,%.6f,%.6f,%.6f,%.6f,%.6f" % [sp.anchors[i].x, sp.anchors[i].y,
					sp.in_handles[i].x, sp.in_handles[i].y, sp.out_handles[i].x, sp.out_handles[i].y]
	return text.md5_text()


func _initialize() -> void:
	DebugLog.sandbox("user://bench_logs")  # never write into the live _logs/
	var args := OS.get_cmdline_user_args()
	var digest := args.has("--digest")
	var rings := args.has("--rings")
	var merge := args.has("--merge")
	var seal := args.has("--seal")
	var band := args.has("--band")
	var min_ms := 0.0
	var at := args.find("--min")
	if at != -1 and at + 1 < args.size():
		min_ms = float(args[at + 1])
	var store := AssetStoreIO.open(SettingsKeys.DEFAULT_STORE_PATH)
	if store == null:
		print("store failed to parse")
		quit(1)
		return
	print("%-34s | %8s | %7s | %7s | %8s%s%s%s%s" % ["asset / layer", "plan ms", "pieces", "regions", "points",
		" | rings ms" if rings else "", " | merge ms" if merge else "", " | seal ms" if seal else "", " | band ms" if band else ""])
	var total := 0.0
	var worst := 0.0
	var worst_name := ""
	var planned := 0
	var digests := ""
	for key in store.all_keys():
		var doc := store.materialize(key)
		if doc == null or doc.is_svg():
			continue
		for lid in doc.layers.order():
			var layer := doc.layers.get_layer(lid)
			if layer == null or layer.instance_root != -1 or LayerOutline.has_outline(doc, lid):
				continue  # an existing outline is content-excluded anyway; plan only the unoutlined layers
			var base := _plan_ms(doc, lid, null)
			if base["refusal"] != "":
				continue
			if digest:
				var d := _digest(LayerOutline.plan(doc, lid, null))
				digests += d
				print("digest %-34s %s" % ["%s / %s" % [str(key).left(18), layer.name.left(13)], d])
			planned += 1
			total += float(base["ms"])
			var name := "%s / %s" % [str(key).left(18), layer.name.left(13)]
			if float(base["ms"]) > worst:
				worst = float(base["ms"])
				worst_name = name
			if float(base["ms"]) < min_ms:
				continue
			var extra := ""
			if rings:
				var r := layer.outline.duplicate()
				r.rings.append(OutlineRecipe.Ring.new(3.0, Color.WHITE))
				extra += " | %9.1f" % float(_plan_ms(doc, lid, r)["ms"])
			if merge:
				var m := layer.outline.duplicate()
				m.merge_cells = 12.0
				extra += " | %8.1f" % float(_plan_ms(doc, lid, m)["ms"])
			if seal:
				var s := layer.outline.duplicate()
				s.cracks = OutlineRecipe.Cracks.AUTO
				extra += " | %7.1f" % float(_plan_ms(doc, lid, s)["ms"])
			if band:
				var b := layer.outline.duplicate()
				b.band = true
				extra += " | %7.1f" % float(_plan_ms(doc, lid, b)["ms"])
			var size := OutlineContent.stats(doc, lid, layer.outline, LayerOutline.content_flatness(doc, layer.outline.normalized()))
			print("%-34s | %8.1f | %7d | %7d | %8d%s" % [name, base["ms"], base["regions"], size.x, size.y, extra])
	print("planned %d layer(s), total %.0f ms, slowest %.0f ms (%s)" % [planned, total, worst, worst_name])
	if digest:
		print("digest TOTAL %s" % digests.md5_text())
	quit(0)
