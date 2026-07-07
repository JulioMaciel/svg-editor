class_name CanvasExporter
extends RefCounted
## Writes every DocumentCanvas in a document as "<target_dir>/<canvas.name>.svg". Each canvas is a
## complete, independently-authored drawing (a facing, an orientation, an equip state) — never
## derived or merged — so export is a direct 1:1 mapping, canvas name = export name, no separate
## Output/Transform indirection layer. Reuses the unchanged SvgExporter/SvgWriter via
## AssetDocument.wrap_canvas. Also writes a variants.json manifest (VariantManifest) mapping each
## tagged canvas's exported filename to its DocumentCanvas.tags — see CLAUDE.md "Variant tags" —
## skipped entirely if no canvas in the document has any tags, so an untagged project exports
## identically to before this feature existed.

## A canvas's export name: its own name if set, else — a single unnamed canvas being the common
## non-variant case — the document's own name, else a generic "canvas_N" placeholder. Shared with
## Atlas Export (AtlasExportCoordinator) so both export paths can never drift apart on naming.
static func export_name(doc: AssetDocument, canvas: DocumentCanvas) -> String:
	if not canvas.name.is_empty():
		return canvas.name
	var single := doc.canvases.size() == 1
	return doc.name if single else ("canvas_%d" % (canvas.id + 1))


static func export_all(doc: AssetDocument, target_dir: String) -> Dictionary:
	var results: Dictionary = {}
	var manifest: Dictionary = {}
	for c in doc.canvases:
		var name := export_name(doc, c)
		var wrapped := AssetDocument.wrap_canvas(c)
		var path := target_dir.path_join(name + ".svg")
		results[name] = SvgWriter.write(wrapped, path)
		if not c.tags.is_empty():
			manifest[name + ".svg"] = c.tags
	if not manifest.is_empty():
		var manifest_path := target_dir.path_join(VariantManifest.FILENAME)
		results[VariantManifest.FILENAME] = VariantManifest.write(manifest, manifest_path)
	return results
