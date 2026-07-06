class_name CanvasExporter
extends RefCounted
## Writes every DocumentCanvas in a document as "<target_dir>/<canvas.name>.svg". Each canvas is a
## complete, independently-authored drawing (a facing, an orientation, an equip state) — never
## derived or merged — so export is a direct 1:1 mapping, canvas name = export name, no separate
## Output/Transform indirection layer. Reuses the unchanged SvgExporter/SvgWriter via
## AssetDocument.wrap_canvas.

static func export_all(doc: AssetDocument, target_dir: String) -> Dictionary:
	var results: Dictionary = {}
	var single := doc.canvases.size() == 1
	for c in doc.canvases:
		var name := c.name
		if name.is_empty():
			# A single unnamed canvas is the common non-variant case — keep the old single-asset
			# behavior of exporting as the document's own name, not a generic placeholder.
			name = doc.name if single else ("canvas_%d" % (c.id + 1))
		var wrapped := AssetDocument.wrap_canvas(c)
		var path := target_dir.path_join(name + ".svg")
		results[name] = SvgWriter.write(wrapped, path)
	return results
