class_name SvgGridPipeline
extends RefCounted
## The whole SVG -> grid import pipeline, the ONE entry point behind the Assets column's "Copy as Grid
## Asset", the file bar's "Paste as Grid" and `tools/asset_gen.gd to-grid`: a lossless cleanup of the
## SVG tree, the conversion itself, then an orphan sweep, all at fixed defaults with no dialog (see
## .claude/docs/SVG_ASSETS.md "Copy as Grid Asset"). Pure -- an AssetDocument in, a brand-new one out;
## `src` is never mutated, and nothing here touches UI, history or the store.
##
## SRP split: `SvgToGrid` stays the pure model-to-model converter (it lands the art inside a
## `SvgToGrid.TARGET_FRAME_CELLS` frame); this file only sequences it after a pre-pass it has no
## business knowing about.
##
## NOTHING HERE CHANGES WHAT THE ART LOOKS LIKE beyond what the bake cannot draw (SvgToGrid fills in
## an unstroked hole of which nothing shows but sub-texel specks, user decision 2026-09-27; one that
## shows a single opaque shape below is filled and repainted in its colour, 2026-09-28). Optimizing
## the result -- fewer vertices, dropping specks, a smaller frame -- is left to the grid asset's own
## tools, run by the user afterwards, each previewed live and undoable: Simplify (the vertex reduction
## this pipeline used to run at a fixed 0.35 texel), the Filter panel's area range plus Delete (the
## speck drop, 0.25 texel²) and Fit Canvas. Doing it silently here made converted shapes visibly drift
## from the source with no way to see, tune or undo it (maga5.5, 2026-09-26 -- see SvgToGrid's class
## doc). A hole is the exception because no grid tool can fill one once it is split into pieces.


## The store-key suffix a conversion is written under, beside its SVG source ("<key>_grid").
const GRID_SUFFIX := "_grid"


## Returns {"doc": AssetDocument (null on failure), "warnings": Array[String], "report": Dictionary}.
## `report`: {"scale": float, "frame": Vector2i, "anchors_source": int, "nodes_before": int,
## "nodes_after": int, "holes_split": int, "holes_filled": int, "holes_patched": int, "collapsed": int,
## "lines": int,
## "vertices": int, "faces": int, "orphans": int, "ms": Dictionary[String, int]} -- `ms` holds
## per-stage wall times ("prepass", "convert", "cleanup").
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
	report["anchors_source"] = int(converted["anchors"])
	report["holes_split"] = int(converted["holes_split"])
	report["holes_filled"] = int(converted["holes_filled"])
	report["holes_patched"] = int(converted["holes_patched"])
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
	return "scale x%s, frame %dx%d cells, nodes %d -> %d, %d anchors -> %d vertices, %d faces, %d Line(s), %d hole(s) split into pieces, %d hole(s) filled (hidden or sub-texel), %d hole(s) repainted (one colour below), %d subpath(s) too small for the grid" % [
		String.num(float(report["scale"]), 4), frame.x, frame.y,
		int(report["nodes_before"]), int(report["nodes_after"]),
		int(report["anchors_source"]), int(report["vertices"]), int(report["faces"]), int(report["lines"]),
		int(report["holes_split"]), int(report["holes_filled"]), int(report["holes_patched"]),
		int(report["collapsed"])]


## The SVG-side pre-pass: only the passes that cannot change what the art looks like. Degenerate
## geometry (anchor stacks within one export pixel, closed unstroked subpaths under one square export
## pixel) and fully-hidden shapes go. Anchor reduction is OFF -- reducing is the user's call, made on
## the grid asset with Simplify (see the class doc). Structure is OFF too: it collapses a single-child
## group into its parent, and a group is exactly what becomes a named LAYER, so the collapse would
## silently throw the authored group name away (an empty group costs nothing --
## `SvgToGrid._prune_empty_layers`).
static func _prepass_options() -> SvgSimplify.Options:
	var opts := SvgSimplify.Options.new()
	opts.structure = false
	opts.degenerate = true
	opts.reduce_anchors = false
	opts.drop_hidden = true
	return opts


static func _empty_report() -> Dictionary:
	return {"scale": 1.0, "frame": Vector2i.ZERO, "anchors_source": 0, "nodes_before": 0,
		"nodes_after": 0, "holes_split": 0, "holes_filled": 0, "holes_patched": 0, "collapsed": 0, "lines": 0, "vertices": 0, "faces": 0, "orphans": 0,
		"ms": {} as Dictionary[String, int]}
