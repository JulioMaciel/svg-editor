class_name CanvasExporter
extends RefCounted
## `export_name` — the one thing left here — is a canvas's export/asset identity: its own name if
## set, else (a single unnamed canvas being the common non-variant case) the document's own name,
## else a generic "canvas_N" placeholder. Shared by AtlasExportDialog (file-list labeling) and
## AtlasExportCoordinator (variant keying) so naming can never drift between the picker UI and the
## actual export. The old `export_all` (writing flat "<canvas.name>.svg" + a variants.json manifest
## directly to disk) is gone — Atlas Export (AtlasExportCoordinator, backed by
## FaceBoundarySampler/PolygonSdf's analytic SDF technique) is the one export path now; its manifest
## carries the same per-variant tag data variants.json used to, see .claude/docs/
## PREVIEW_CRISP_EDGES.md and CLAUDE.md "Preview dock Crisp edges".

static func export_name(doc: AssetDocument, canvas: DocumentCanvas) -> String:
	if not canvas.name.is_empty():
		return canvas.name
	var single := doc.canvases.size() == 1
	return doc.name if single else ("canvas_%d" % (canvas.id + 1))
