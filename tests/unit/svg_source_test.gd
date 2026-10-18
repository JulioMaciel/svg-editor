extends "res://tests/framework/test_case.gd"
## SvgSource: the clipboard / file readers return a parsed tree or {} when there is nothing drawable.

const _RECT := '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect width="5" height="5" fill="#f00"/></svg>'


func test_key_base_is_the_sanitized_filename_without_extension() -> void:
	assert_eq(SvgSource.key_base("C:/art/My Tree.svg"), "My Tree")


func test_key_base_falls_back_to_untitled() -> void:
	assert_eq(SvgSource.key_base("C:/art/.svg"), "untitled")


func test_from_file_missing_returns_empty() -> void:
	assert_true(SvgSource.from_file("user://svg_source_test_missing.svg", 16).is_empty())


func test_from_file_parses_a_drawable_svg() -> void:
	var path := "user://svg_source_test.svg"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(_RECT)
	f.close()
	var parsed := SvgSource.from_file(path, 16)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	assert_false(parsed.is_empty())
	var tree: SvgTree = parsed["tree"]
	assert_false(tree.draw_list(true).is_empty())


func test_from_file_with_nothing_drawable_returns_empty() -> void:
	var path := "user://svg_source_test_empty.svg"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string('<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"></svg>')
	f.close()
	var parsed := SvgSource.from_file(path, 16)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	assert_true(parsed.is_empty())
