extends "res://tests/framework/temp_dir_test_case.gd"
## CanvasExporter: writes "<canvas.name>.svg" per canvas, plus a variants.json manifest (see
## VariantManifest / CLAUDE.md "Variant tags") whenever the merge of AssetDocument.tags (file-wide
## defaults) and a canvas's own DocumentCanvas.tags (which overrides the file-wide value on a
## shared key) is non-empty for at least one canvas — entirely skipped for an untagged document, so
## an untagged project's export is unaffected by this feature.


func test_untagged_export_writes_no_manifest() -> void:
	var doc := AssetDocument.new()
	doc.name = "chair"
	var dir := ROOT + "/untagged"
	var results := CanvasExporter.export_all(doc, dir)
	assert_true(FileAccess.file_exists(dir.path_join("chair.svg")))
	assert_false(FileAccess.file_exists(dir.path_join(VariantManifest.FILENAME)))
	assert_false(results.has(VariantManifest.FILENAME))


func test_tagged_canvas_writes_variants_manifest() -> void:
	var doc := AssetDocument.new()
	doc.canvases[0].name = "north"
	doc.canvases[0].tags["facing"] = "north"
	var dir := ROOT + "/tagged"
	CanvasExporter.export_all(doc, dir)
	var manifest_path := dir.path_join(VariantManifest.FILENAME)
	assert_true(FileAccess.file_exists(manifest_path))
	var f := FileAccess.open(manifest_path, FileAccess.READ)
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	assert_eq(typeof(parsed), TYPE_DICTIONARY)
	var d: Dictionary = parsed
	assert_eq(int(d.get("version", 0)), 1)
	var variants: Dictionary = d.get("variants", {})
	assert_eq(String(variants["north.svg"]["facing"]), "north")


func test_only_tagged_canvases_appear_in_manifest() -> void:
	var doc := AssetDocument.new()
	doc.canvases[0].name = "north"
	doc.canvases[0].tags["facing"] = "north"
	var second := doc.add_canvas("south")
	second.tags.clear()
	var dir := ROOT + "/mixed"
	CanvasExporter.export_all(doc, dir)
	var f := FileAccess.open(dir.path_join(VariantManifest.FILENAME), FileAccess.READ)
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	var variants: Dictionary = parsed["variants"]
	assert_eq(variants.size(), 1)
	assert_true(variants.has("north.svg"))
	assert_false(variants.has("south.svg"))


func test_manifest_write_result_reported_via_results_dict() -> void:
	var doc := AssetDocument.new()
	doc.canvases[0].name = "north"
	doc.canvases[0].tags["facing"] = "north"
	var dir := ROOT + "/results"
	var results := CanvasExporter.export_all(doc, dir)
	assert_eq(results[VariantManifest.FILENAME], OK)


func test_file_level_tag_applies_to_every_canvas_by_default() -> void:
	var doc := AssetDocument.new()
	doc.tags["category"] = "creature"
	doc.canvases[0].name = "north"
	var second := doc.add_canvas("south")
	var dir := ROOT + "/file_level"
	CanvasExporter.export_all(doc, dir)
	var f := FileAccess.open(dir.path_join(VariantManifest.FILENAME), FileAccess.READ)
	var parsed: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	var variants: Dictionary = parsed["variants"]
	assert_eq(String(variants["north.svg"]["category"]), "creature")
	assert_eq(String(variants["%s.svg" % second.name]["category"]), "creature")


func test_canvas_tag_overrides_file_level_tag_on_same_key() -> void:
	var doc := AssetDocument.new()
	doc.tags["facing"] = "north"
	doc.canvases[0].name = "override"
	doc.canvases[0].tags["facing"] = "south"
	var dir := ROOT + "/override"
	CanvasExporter.export_all(doc, dir)
	var f := FileAccess.open(dir.path_join(VariantManifest.FILENAME), FileAccess.READ)
	var parsed: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	assert_eq(String(parsed["variants"]["override.svg"]["facing"]), "south")


func test_export_name_uses_own_name_when_set() -> void:
	var doc := AssetDocument.new()
	doc.canvases[0].name = "north"
	assert_eq(CanvasExporter.export_name(doc, doc.canvases[0]), "north")


func test_export_name_falls_back_to_document_name_for_single_unnamed_canvas() -> void:
	var doc := AssetDocument.new()
	doc.name = "chair"
	assert_eq(CanvasExporter.export_name(doc, doc.canvases[0]), "chair")


func test_export_name_falls_back_to_placeholder_for_multiple_unnamed_canvases() -> void:
	var doc := AssetDocument.new()
	doc.name = "chair"
	doc.canvases[0].name = ""
	var second := doc.add_canvas("")
	second.name = ""  # add_canvas seeds a display name by default — force truly unnamed for this test
	assert_eq(CanvasExporter.export_name(doc, doc.canvases[0]), "canvas_%d" % (doc.canvases[0].id + 1))
	assert_eq(CanvasExporter.export_name(doc, second), "canvas_%d" % (second.id + 1))
