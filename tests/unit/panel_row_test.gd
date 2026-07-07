extends "res://tests/framework/node_test_case.gd"
## PanelRow: `_ellipsized` — the shared dock-row name-truncation helper. A plain width-clamped
## draw_string hard-clips mid-glyph with no visual cue there's more (exactly what made a truncated
## file and a truncated folder name in the FileSystem dock read identically) — this fits the
## longest text prefix + "…" that fits the available width instead.


func test_ellipsized_returns_full_text_when_it_fits() -> void:
	var row := PanelRow.new()
	_mount(row)
	var font := row.get_theme_default_font()
	assert_eq(row._ellipsized(font, "short", 500.0, 13), "short")


func test_ellipsized_truncates_with_ellipsis_when_too_narrow() -> void:
	var row := PanelRow.new()
	_mount(row)
	var font := row.get_theme_default_font()
	var long_name := "a_very_long_row_name_that_does_not_fit_in_the_column"
	var out: String = row._ellipsized(font, long_name, 20.0, 13)
	assert_true(out.ends_with("…"))
	assert_lt(out.length(), long_name.length())


func test_ellipsized_zero_avail_returns_empty() -> void:
	var row := PanelRow.new()
	_mount(row)
	var font := row.get_theme_default_font()
	assert_eq(row._ellipsized(font, "anything", 0.0, 13), "")


func test_right_reserved_w_defaults_to_zero() -> void:
	var row := PanelRow.new()
	_mount(row)
	assert_eq(row._right_reserved_w(), 0.0)
