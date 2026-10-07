extends "res://tests/framework/test_case.gd"
## ThemeProvider: the Layers panel's per-depth background band (`depth_band`) -- panel colour at the root,
## one step lighter per nesting level, capped, opaque, never darker than the thumbnail well.


func test_depth_zero_is_the_panel_colour() -> void:
	assert_eq(ThemeProvider.depth_band(0), ThemeProvider.COLOR_PANEL_BG)


func test_each_level_is_lighter_than_the_one_above_up_to_the_cap() -> void:
	for depth in range(1, ThemeProvider.BAND_MAX_DEPTH + 1):
		assert_gt(ThemeProvider.depth_band(depth).get_luminance(), ThemeProvider.depth_band(depth - 1).get_luminance())


func test_depth_beyond_the_cap_shares_the_last_step() -> void:
	assert_eq(ThemeProvider.depth_band(ThemeProvider.BAND_MAX_DEPTH + 3), ThemeProvider.depth_band(ThemeProvider.BAND_MAX_DEPTH))


func test_a_negative_depth_reads_as_the_root() -> void:
	assert_eq(ThemeProvider.depth_band(-2), ThemeProvider.depth_band(0))


func test_every_band_is_opaque_and_lighter_than_the_tile_well() -> void:
	for depth in range(0, ThemeProvider.BAND_MAX_DEPTH + 2):
		var c := ThemeProvider.depth_band(depth)
		assert_eq(c.a, 1.0)
		assert_gt(c.get_luminance(), ThemeProvider.COLOR_CANVAS_BG.get_luminance())
