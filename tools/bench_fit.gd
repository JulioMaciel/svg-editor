extends SceneTree
## Perf + sanity check for FitCanvas.plan against every grid asset in the REAL store. A fit plan
## restores a snapshot into a scratch document, runs a whole-document Simplify, then evaluates the
## real pipeline several times to settle the frame -- so its cost against asset size decides whether
## dragging the Target/Detail sliders is smooth or a freeze. Each asset is planned at the mildest
## step down its own ladder (the panel's default) with Detail at its default.
##
## Also the cheapest way to see, on real art, which assets a fit refuses and why (weld refusals,
## budget-exceeded, frozen Borders) without opening the editor.
##   Godot_v4.7.1-stable_win64.exe --headless --path . --script res://tools/bench_fit.gd
##   ... -- --whole-cells    (also exercises the whole-cell snap)


func _initialize() -> void:
	var whole_cells := OS.get_cmdline_user_args().has("--whole-cells")
	var store := AssetStoreIO.open(SettingsKeys.DEFAULT_STORE_PATH)
	if store == null:
		print("store failed to parse")
		quit(1)
		return
	print("%-28s | %9s | %6s | %9s | %8s | %11s | %s" % [
		"asset", "frame", "target", "after", "plan ms", "vertices", "notes"])
	var slowest := 0.0
	var planned := 0
	var refused := 0
	for key in store.all_keys():
		var doc := store.materialize(key)
		if doc == null or doc.is_svg():
			continue
		var ladder := FitCanvas.ladder(doc)
		if ladder.is_empty():
			continue
		var target := ladder[ladder.size() - 1]
		var t0 := Time.get_ticks_usec()
		var p := FitCanvas.plan(doc, target, FitCanvas.DEFAULT_STRENGTH, whole_cells)
		var ms := float(Time.get_ticks_usec() - t0) / 1000.0
		slowest = maxf(slowest, ms)
		planned += 1
		var before: Vector2i = p["before_frame"]
		var after: Vector2i = p["after_frame"]
		var notes: Array[String] = []
		if String(p["refusal"]) != "":
			refused += 1
			notes.append("REFUSED: " + String(p["refusal"]).left(60))
		if bool(p["budget_exceeded"]):
			notes.append("budget")
		if int(p["borders_frozen"]) > 0:
			notes.append("%d border(s) frozen" % int(p["borders_frozen"]))
		if int(p["borders_rebuilt"]) > 0:
			notes.append("%d layer border(s)" % int(p["borders_rebuilt"]))
		if int(p["borders_lost"]) > 0:
			notes.append("%d layer border(s) LOST" % int(p["borders_lost"]))
		if int(p["snap_reverted"]) > 0:
			notes.append("%d face(s) kept off-grid" % int(p["snap_reverted"]))
		if int(p["rescued"]) + int(p["repaired"]) > 0:
			notes.append("%d nudged" % (int(p["rescued"]) + int(p["repaired"])))
		if int(p["collapsed"]) > 0:
			notes.append("%d DROPPED" % int(p["collapsed"]))
		if int(p["degraded"]) > 0:
			notes.append("%d SELF-CROSSING" % int(p["degraded"]))
		print("%-28s | %4dx%-4d | %6d | %4dx%-4d | %8.1f | %5d>%-5d | %s" % [
			str(key).left(28), before.x, before.y, target, after.x, after.y, ms,
			int(p["before_vertices"]), int(p["after_vertices"]), ", ".join(notes)])
	print("planned %d asset(s), %d refused, slowest plan %.1f ms" % [planned, refused, slowest])
	quit(0)
