class_name SvgGridPipeline
extends RefCounted
## The whole SVG -> grid import pipeline, the ONE entry point behind the Assets column's "Copy as Grid
## Asset", the file bar's "Paste as Grid" and `tools/asset_gen.gd to-grid`: a lossless cleanup of the
## SVG tree, the conversion itself, then a cleanup of the grid result, all at fixed defaults with no
## dialog (see .claude/docs/SVG_ASSETS.md "Copy as Grid Asset"). Pure -- an AssetDocument in, a
## brand-new one out; `src` is never mutated, and nothing here touches UI, history or the store.
##
## SRP split: `SvgToGrid` stays the pure model-to-model converter (it lands the art inside a
## `SvgToGrid.TARGET_FRAME_CELLS` frame and refits it at a bake-texel tolerance); this file only
## sequences it between two cleanups it has no business knowing about.
##
## Every threshold below is in BAKE TEXELS of the finished sprite
## (`GamePreviewRenderer.sdf_bake_dims` on the converted frame), the unit Fit Canvas's Detail uses --
## so a threshold means the same thing on a 24-cell icon and a 1300 px illustration, and survives a
## later Fit to a smaller frame (every frame of 32+ cells bakes to the same 256 texels).

## Max drift, in bake texels, the grid-side `ShapeSimplify` pass may introduce. On top of
## `SvgToGrid.FIT_TOLERANCE_TEXELS`'s own refit, so the two together stay under one texel.
const SIMPLIFY_TEXELS := 0.35
## A shape smaller than this many square texels bakes to nothing visible -- removed.
const SPECK_MIN_TEXELS2 := 0.25


## Returns {"doc": AssetDocument (null on failure), "warnings": Array[String], "report": Dictionary}.
## `report`: {"scale": float, "frame": Vector2i, "texel": float (cells per bake texel),
## "anchors_source": int, "anchors_fit": int, "nodes_before": int, "nodes_after": int,
## "specks": int, "holes_pruned": int, "holes_split": int, "simplified": int, "simplify_before": int,
## "simplify_after": int, "vertices": int, "faces": int, "orphans": int,
## "ms": Dictionary[String, int]} -- `ms` holds per-stage wall times ("prepass", "convert", "cleanup").
static func run(src: AssetDocument) -> Dictionary:
	var warnings: Array[String] = []
	var report := _empty_report()
	if src == null or not src.is_svg():
		warnings.append("not an SVG asset -- nothing to convert")
		return {"doc": null, "warnings": warnings, "report": report}

	var ms: Dictionary[String, int] = {}
	var t0 := Time.get_ticks_msec()
	var tree := SvgTree.new()
	tree.from_json(src.svg.to_json())
	var pre := SvgSimplify.run(tree, PackedInt32Array(), src.px_per_cell, _prepass_options())
	report["nodes_before"] = int(pre["nodes"])
	report["nodes_after"] = int(pre["nodes_after"])
	warnings.append_array(pre["warnings"] as Array[String])
	ms["prepass"] = Time.get_ticks_msec() - t0

	t0 = Time.get_ticks_msec()
	var converted := SvgToGrid.convert(src, tree)
	warnings.append_array(converted["warnings"] as Array[String])
	var doc: AssetDocument = converted["doc"]
	ms["convert"] = Time.get_ticks_msec() - t0
	if doc == null:
		return {"doc": null, "warnings": warnings, "report": report}
	report["scale"] = float(converted["scale"])
	report["anchors_source"] = int(converted["anchors_before"])
	report["anchors_fit"] = int(converted["anchors_after"])
	report["holes_split"] = int(converted["holes_split"])
	report["holes_pruned"] = int(converted["holes_pruned"])

	t0 = Time.get_ticks_msec()
	var frame := ExportBounds.compute(doc)
	var texel: float = GamePreviewRenderer.sdf_bake_dims(frame.size.x, frame.size.y)["cell_size"]
	report["texel"] = texel
	report["specks"] = drop_specks(doc, SPECK_MIN_TEXELS2 * texel * texel)
	var simp := _simplify(doc, SIMPLIFY_TEXELS * texel)
	report["simplified"] = int(simp["shapes"])
	report["simplify_before"] = int(simp["before"])
	report["simplify_after"] = int(simp["after"])
	if int(simp["skipped_large"]) > 0:
		warnings.append("%d shape(s) over %d vertices were left unsimplified" % [
			int(simp["skipped_large"]), ShapeSimplify.MAX_ANCHORS])
	var orphans := OrphanScan.clear(doc)
	report["orphans"] = (orphans["edges"] as Array).size() + (orphans["vertices"] as Array).size()
	ms["cleanup"] = Time.get_ticks_msec() - t0

	var final_frame := ExportBounds.compute(doc)
	report["frame"] = final_frame.size
	report["vertices"] = doc.vertices.size()
	report["faces"] = doc.faces.ids().size()
	report["ms"] = ms
	return {"doc": doc, "warnings": warnings, "report": report}


## One human-readable line for the session log / CLI.
static func summary_line(report: Dictionary) -> String:
	var frame: Vector2i = report["frame"]
	return "scale x%s, frame %dx%d cells, nodes %d -> %d, anchors %d -> %d (fit) -> %d vertices, %d faces, %d hole(s) split into pieces, simplified %d shape(s) %d -> %d, dropped %d speck(s) + %d tiny hole(s)" % [
		String.num(float(report["scale"]), 4), frame.x, frame.y,
		int(report["nodes_before"]), int(report["nodes_after"]),
		int(report["anchors_source"]), int(report["anchors_fit"]), int(report["vertices"]),
		int(report["faces"]), int(report["holes_split"]), int(report["simplified"]),
		int(report["simplify_before"]), int(report["simplify_after"]),
		int(report["specks"]), int(report["holes_pruned"])]


## The SVG-side pre-pass: only the passes that cannot change what the art looks like. Degenerate
## geometry (sub-texel anchor stacks, subpaths too small to matter) and fully-hidden shapes go.
## Anchor reduction is OFF -- `SvgToGrid`'s own BezierFit refit is that job, at a bake-texel
## tolerance this pass has no notion of. Structure is OFF too: it collapses a single-child group into
## its parent, and a group is exactly what becomes a named LAYER, so the collapse would silently throw
## the authored group name away (an empty group costs nothing -- `SvgToGrid._prune_empty_layers`).
static func _prepass_options() -> SvgSimplify.Options:
	var opts := SvgSimplify.Options.new()
	opts.structure = false
	opts.degenerate = true
	opts.reduce_anchors = false
	opts.drop_hidden = true
	return opts


## Removes every shape whose outline encloses less than `min_area` square cells -- measured over the
## WHOLE compound (a primary plus its `part_of` parts, see .claude/docs/COMPOUND_SHAPES.md), so a big
## shape split around a hole is never dropped through a sliver of it; the parts go with their
## primary (`TopologyOps.delete_shape`'s cascade). Returns how many shapes were removed.
static func drop_specks(doc: AssetDocument, min_area: float) -> int:
	var doomed: Array[int] = []
	var parts := TopologyOps.parts_by_primary(doc)
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f.border_of != -1 or f.part_of != -1:
			continue
		var area := absf(TopologyOps.signed_area(FaceBoundarySampler.face_polygon(doc, f)))
		for pid in (parts.get(fid, []) as Array):
			var pf := doc.faces.get_face(int(pid))
			if pf != null:
				area += absf(TopologyOps.signed_area(FaceBoundarySampler.face_polygon(doc, pf)))
		if area < min_area:
			doomed.append(fid)
	for fid in doomed:
		if doc.faces.get_face(fid) != null:
			TopologyOps.delete_shape(doc, fid)
	return doomed.size()


## `ShapeSimplify` over every face at an absolute `tol` in cells -- the grid Simplify panel's own
## plan/apply pair, headless. Returns the plan's counters ({"shapes","before","after","skipped_large"}).
static func _simplify(doc: AssetDocument, tol: float) -> Dictionary:
	var ids: Array[int] = []
	for fid in doc.faces.ids():
		ids.append(fid)
	var plan := ShapeSimplify.plan_tol(doc, ids, tol, -1.0, null, false)
	if bool(plan["changed"]):
		ShapeSimplify.apply(doc, plan)
	return {"shapes": int(plan["shapes"]), "before": int(plan["before"]), "after": int(plan["after"]),
		"skipped_large": int(plan["skipped_large"])}


static func _empty_report() -> Dictionary:
	return {"scale": 1.0, "frame": Vector2i.ZERO, "texel": 0.0, "anchors_source": 0, "anchors_fit": 0,
		"nodes_before": 0, "nodes_after": 0, "specks": 0, "holes_pruned": 0, "holes_split": 0, "simplified": 0,
		"simplify_before": 0, "simplify_after": 0, "vertices": 0, "faces": 0,
		"orphans": 0, "ms": {} as Dictionary[String, int]}
