extends "res://tests/framework/temp_dir_test_case.gd"
## SvgWriter: writes an SVG to disk, creating missing parent directories.


func test_writes_svg_creating_dirs() -> void:
	var doc := AssetDocument.new()
	doc.canvas_cells = 4
	doc.px_per_cell = 8
	var path := ROOT + "/sub/dir/asset.svg"
	assert_eq(SvgWriter.write(doc, path), OK)
	assert_true(FileAccess.file_exists(path))
	var f := FileAccess.open(path, FileAccess.READ)
	var text := f.get_as_text()
	f.close()
	assert_contains(text, "<svg")
