class_name CrispEdgeExport
extends RefCounted
## Writes the game-side "Crisp" edge-reconstruction contract for a document: one shared
## `crisp_edges.gdshader` (GamePreviewRenderer.CRISP_EDGE_SHADER_SRC — the exact GLSL the Preview
## dock's own live Crisp toggle already uses, see .claude/docs/PREVIEW_CRISP_EDGES.md) plus one
## `<canvas>_sdf.png`/`<canvas>_color.png` control-texture pair per canvas (PolygonSdf.bake/
## bake_color via FaceBoundarySampler, baked at GamePreviewRenderer.sdf_bake_dims's resolution — the
## same one the Preview dock bakes at, so what's shown there is exactly what ships) plus
## `crisp_edges_registry.json` documenting the per-canvas file names/dimensions. Mirrors
## TextureExport's shape (shared shader + registry, `_write_text` helper) extended with a per-canvas
## texture pair, mirrors CanvasExporter's per-canvas loop (`export_name`/`wrap_canvas`, reused
## directly rather than re-derived). Always written alongside the flat SVG export for every canvas —
## whether a given sprite actually uses the crisp shader in-game is a game-side choice, not an
## export-time gate (same stance TextureExport's registry already takes).

const SHADER_FILENAME := "crisp_edges.gdshader"
const REGISTRY_FILENAME := "crisp_edges_registry.json"


## Writes the shared shader + one control-texture pair per canvas + the registry to `dir`. Returns a
## flat `{artifact_name: Error}` dict (same convention CanvasExporter.export_all returns) for the
## caller's own reporting.
static func write_all(doc: AssetDocument, dir: String) -> Dictionary:
	var results: Dictionary = {}
	if not dir.is_empty() and not DirAccess.dir_exists_absolute(dir):
		var mk_err := DirAccess.make_dir_recursive_absolute(dir)
		if mk_err != OK:
			results[SHADER_FILENAME] = mk_err
			return results
	results[SHADER_FILENAME] = _write_text(dir.path_join(SHADER_FILENAME), GamePreviewRenderer.CRISP_EDGE_SHADER_SRC)
	var canvases: Dictionary = {}
	for c in doc.canvases:
		var name := CanvasExporter.export_name(doc, c)
		var wrapped := AssetDocument.wrap_canvas(c)
		var entry := _write_canvas(wrapped, dir, name)
		results["%s_sdf.png" % name] = entry["sdf_error"]
		results["%s_color.png" % name] = entry["color_error"]
		canvases[name] = {
			"sdf": entry["sdf"],
			"color": entry["color"],
			"canvas_cells": entry["canvas_cells"],
			"bake_cells": entry["bake_cells"],
		}
	var registry := {
		"version": 1,
		"shader": SHADER_FILENAME,
		"spread_cells": GamePreviewRenderer.SDF_SPREAD_CELLS,
		"canvases": canvases,
	}
	results[REGISTRY_FILENAME] = _write_text(dir.path_join(REGISTRY_FILENAME), JSON.stringify(registry, "\t"))
	return results


## Bakes and writes one canvas's `<name>_sdf.png`/`<name>_color.png`, at the exact same resolution
## GamePreviewRenderer's own live Crisp toggle bakes at (GamePreviewRenderer.sdf_bake_dims).
static func _write_canvas(doc: AssetDocument, dir: String, name: String) -> Dictionary:
	var polygons := FaceBoundarySampler.polygons(doc)
	var colors := FaceBoundarySampler.fill_colors(doc)
	var dims := GamePreviewRenderer.sdf_bake_dims(doc.canvas_cells)
	var bake_cells: int = dims["bake_cells"]
	var cell_size: float = dims["cell_size"]
	var sdf_img := PolygonSdf.bake(polygons, bake_cells, bake_cells, GamePreviewRenderer.SDF_SPREAD_CELLS, cell_size)
	var color_img := PolygonSdf.bake_color(polygons, colors, bake_cells, bake_cells, cell_size)
	var sdf_name := "%s_sdf.png" % name
	var color_name := "%s_color.png" % name
	return {
		"sdf": sdf_name,
		"color": color_name,
		"canvas_cells": doc.canvas_cells,
		"bake_cells": bake_cells,
		"sdf_error": sdf_img.save_png(dir.path_join(sdf_name)),
		"color_error": color_img.save_png(dir.path_join(color_name)),
	}


static func _write_text(path: String, text: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.close()
	return OK
