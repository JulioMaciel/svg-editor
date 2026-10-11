class_name SvgGridPipeline
extends RefCounted
## The whole SVG -> grid import pipeline, the ONE entry point behind the Assets column's "Copy as Grid
## Asset", the file bar's "Paste as Grid" and `tools/asset_gen.gd to-grid`: the conversion itself, then an
## orphan sweep, all at fixed defaults with no dialog (see .claude/docs/SVG_ASSETS.md "Copy as Grid
## Asset"). Pure -- an AssetDocument in, a brand-new one out; `src` is never mutated, and nothing here
## touches UI, history or the store.
##
## SRP split: `SvgToGrid` stays the pure model-to-model converter (it lands the art inside a
## `SvgToGrid.TARGET_FRAME_CELLS` frame); this file only sequences it with the sweep.
##
## NOTHING RUNS BEFORE THE CONVERSION (2026-10-11): the `SvgPrepass` that deleted fully-hidden shapes and dropped
## sub-pixel subpaths is gone. It decided silently, by node count and by whether the file held a
## `needs_raster` node, what the grid asset would contain, and it dropped holes before the grid's own rule
## (`SvgToGrid._hole_collapses`) could keep them as rings.
##
## NOTHING HERE CHANGES WHAT THE ART LOOKS LIKE beyond what the grid cannot hold (SvgToGrid drops a
## subpath or hole that snaps to fewer than 3 corners or flat; every other hole stays a ring, 2026-10-10). Optimizing
## the result -- fewer vertices, dropping specks, hidden shapes, a smaller frame -- is left to the grid asset's own
## tools, run by the user afterwards, each previewed live and undoable: Simplify, the Filter panel's area
## range plus Delete, Subtract Z and Fit Canvas. Doing it silently here made converted shapes visibly drift
## from the source with no way to see, tune or undo it (maga5.5, 2026-09-26 -- see SvgToGrid's class
## doc).
##
## Where a conversion lands (the grid twin of its SVG source, `SvgAssetKey.grid_twin`) is the shell's
## business, not this file's: nothing here touches the store.


## Returns {"doc": AssetDocument (null on failure), "warnings": Array[String], "report": Dictionary}. `scale` above 0
## converts at that scale instead of fitting the frame (`SvgToGrid.convert`'s `scale_override`).
## `report`: {"scale": float, "frame": Vector2i, "anchors_source": int, "holes": int, "collapsed": int,
## "lines": int, "vertices": int, "faces": int, "orphans": int, "ms": Dictionary[String, int]} -- `ms` holds
## per-stage wall times ("convert", "cleanup").
static func run(src: AssetDocument, scale: float = 0.0) -> Dictionary:
	var warnings: Array[String] = []
	var report := _empty_report()
	if src == null or not src.is_svg():
		warnings.append("not an SVG asset -- nothing to convert")
		return {"doc": null, "warnings": warnings, "report": report}

	var ms: Dictionary[String, int] = {}
	var t0 := Time.get_ticks_msec()
	var converted := SvgToGrid.convert(src, null, scale)
	warnings.append_array(converted["warnings"] as Array[String])
	var doc: AssetDocument = converted["doc"]
	ms["convert"] = Time.get_ticks_msec() - t0
	if doc == null:
		return {"doc": null, "warnings": warnings, "report": report}
	report["scale"] = float(converted["scale"])
	report["anchors_source"] = int(converted["anchors"])
	report["holes"] = int(converted["holes"])
	report["collapsed"] = int(converted["collapsed"])
	report["lines"] = int(converted["lines"])

	# A safety net only: the conversion mints every vertex and edge for a face or ribbon it keeps.
	t0 = Time.get_ticks_msec()
	var orphans := OrphanScan.clear(doc)
	report["orphans"] = (orphans["edges"] as Array).size() + (orphans["vertices"] as Array).size()
	ms["cleanup"] = Time.get_ticks_msec() - t0

	report["frame"] = ExportBounds.compute(doc).size
	report["vertices"] = doc.vertices.size()
	report["faces"] = doc.faces.ids().size()
	report["ms"] = ms
	return {"doc": doc, "warnings": warnings, "report": report}


## "Update Grid Asset" (a re-conversion REPLACING an existing grid copy): the game metadata the user
## set on that copy survives the replacement -- `old`'s render category, facing, colour-variant count
## and terrain family win over what `fresh` carried over from its SVG source, wherever `old` set one.
## Geometry-bound metadata (`px_per_cell`, `tile_period`, the reference rect) follows the new
## conversion's scale and is not touched.
static func keep_game_metadata(old: AssetDocument, fresh: AssetDocument) -> void:
	if old == null or fresh == null:
		return
	if not old.render_category.is_empty():
		fresh.render_category = old.render_category
	if not old.creature_facing.is_empty():
		fresh.creature_facing = old.creature_facing
	if old.color_variant_count > 0:
		fresh.color_variant_count = old.color_variant_count
	if not old.terrain_family.is_empty():
		fresh.terrain_family = old.terrain_family


## One human-readable line for the session log / CLI.
static func summary_line(report: Dictionary) -> String:
	var frame: Vector2i = report["frame"]
	return "scale x%s, frame %dx%d cells, %d anchors -> %d vertices, %d faces, %d Line(s), %d hole(s), %d subpath(s) too small for the grid" % [
		String.num(float(report["scale"]), 4), frame.x, frame.y,
		int(report["anchors_source"]), int(report["vertices"]), int(report["faces"]), int(report["lines"]),
		int(report["holes"]), int(report["collapsed"])]


static func _empty_report() -> Dictionary:
	return {"scale": 1.0, "frame": Vector2i.ZERO, "anchors_source": 0,
		"holes": 0, "collapsed": 0, "lines": 0, "vertices": 0, "faces": 0, "orphans": 0,
		"ms": {} as Dictionary[String, int]}
