class_name VariantManifest
extends RefCounted
## Tiny pure-JSON writer for variants.json — the game-facing manifest mapping each exported
## variant's SVG filename to its DocumentCanvas.tags. Written directly by CanvasExporter.export_all
## (which already computes each canvas's filename) — never called standalone, and never emitted
## when no canvas in the document has any tags. See CLAUDE.md "Variant tags".

const FILENAME := "variants.json"


static func write(manifest: Dictionary, path: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify({"version": 1, "variants": manifest}, "\t"))
	f.close()
	return OK
