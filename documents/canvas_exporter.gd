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

static func export_all(doc: AssetDocument, target_dir: String) -> Dictionary:
	var results: Dictionary = {}
	var manifest: Dictionary = {}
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
		if not c.tags.is_empty():
			manifest[name + ".svg"] = c.tags
	if not manifest.is_empty():
		var manifest_path := target_dir.path_join(VariantManifest.FILENAME)
		results[VariantManifest.FILENAME] = VariantManifest.write(manifest, manifest_path)
	return results
