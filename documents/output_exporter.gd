class_name OutputExporter
extends RefCounted
## Resolves an ExportOutput into a real, exportable AssetDocument and writes it — the orchestration
## seam between the multi-canvas model and the (unchanged) SvgExporter/SvgWriter. `resolve()`
## applies each entry's CanvasTransform, merges via CompositeBuilder when there's more than one
## entry, then wraps the result through AssetDocument.wrap_canvas so it presents exactly the
## interface SvgExporter already reads.

## Transforms + (if needed) composites `output`'s canvases into one throwaway AssetDocument ready
## for SvgExporter/SvgWriter. A dangling canvas_id (deleted canvas) is skipped rather than failing.
static func resolve(doc: AssetDocument, output: ExportOutput) -> AssetDocument:
	var transformed: Array[DocumentCanvas] = []
	for l in output.layers:
		var src := doc.get_canvas(l.canvas_id)
		if src == null:
			continue
		transformed.append(CanvasTransform.apply(src, l.transform))
	if transformed.is_empty():
		return AssetDocument.wrap_canvas(DocumentCanvas.new())
	if transformed.size() == 1:
		return AssetDocument.wrap_canvas(transformed[0])
	return AssetDocument.wrap_canvas(CompositeBuilder.build(transformed))


## Writes every configured Output as "<target_dir>/<output_name>.svg". When `doc.outputs` is
## empty, falls back to one synthesized (never persisted) Direct export of the active canvas named
## after the document — so a plain, non-variant document behaves exactly like today's single-SVG
## export with zero authoring required. Returns {output_name: Error}.
static func export_all(doc: AssetDocument, target_dir: String) -> Dictionary:
	var outputs := doc.outputs
	if outputs.is_empty():
		var implicit := ExportOutput.new()
		implicit.output_name = doc.name
		var l := ExportOutput.Layer.new()
		l.canvas_id = doc.active_canvas_id
		implicit.layers = [l]
		outputs = [implicit]
	var results: Dictionary = {}
	for output in outputs:
		var resolved := resolve(doc, output)
		var path := target_dir.path_join(output.output_name + ".svg")
		results[output.output_name] = SvgWriter.write(resolved, path)
	return results
