class_name AtlasManifest
extends RefCounted
## Pure JSON shape builder + thin writer for atlas_manifest.json — the game-facing manifest for
## Atlas Export, mapping every exported asset's variants to their baked atlas page + pixel region.
## Mirrors VariantManifest's {"version":1,"variants":{...}} shape, nested one level deeper since
## this spans multiple source .svgart files rather than one document's own canvases.

class Entry extends RefCounted:
	var asset_name: String
	var source_path: String
	var variant_name: String
	var tags: Dictionary
	var page: int
	var rect: Rect2i

	func _init(p_asset_name: String, p_source_path: String, p_variant_name: String,
			p_tags: Dictionary, p_page: int, p_rect: Rect2i) -> void:
		asset_name = p_asset_name
		source_path = p_source_path
		variant_name = p_variant_name
		tags = p_tags
		page = p_page
		rect = p_rect


## Builds the manifest Dictionary (no disk IO) — kept separate from `write` so the shape itself
## is directly assertable in tests without a round-trip through disk/JSON.
static func build(entries: Array[Entry], page_files: PackedStringArray, page_size: int) -> Dictionary:
	var assets: Dictionary = {}
	for e in entries:
		if not assets.has(e.asset_name):
			assets[e.asset_name] = {"source_path": e.source_path, "variants": {}}
		var variants: Dictionary = assets[e.asset_name]["variants"]
		variants[e.variant_name] = {
			"tags": e.tags.duplicate(),
			"page": e.page,
			"rect": {"x": e.rect.position.x, "y": e.rect.position.y, "w": e.rect.size.x, "h": e.rect.size.y},
		}
	var pages: Array = []
	for p in page_files:
		pages.append(p)
	return {"version": 1, "page_size": page_size, "pages": pages, "assets": assets}


static func write(entries: Array[Entry], page_files: PackedStringArray, page_size: int, path: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(build(entries, page_files, page_size), "\t"))
	f.close()
	return OK
