extends "res://tests/framework/test_case.gd"
## PreviewDefaults: default preview rows adapt Zoom to canvas_cells, keeping all 3 rows at the
## same on-screen size (256px) regardless of the document's native resolution.


func test_states_for_32_cells() -> void:
	assert_eq(PreviewDefaults.states_for(32), [
		{"zoom": 8, "rings": 0, "scale": 1},
		{"zoom": 4, "rings": 0, "scale": 2},
		{"zoom": 2, "rings": 0, "scale": 4},
	])


func test_states_for_64_cells() -> void:
	assert_eq(PreviewDefaults.states_for(64), [
		{"zoom": 4, "rings": 0, "scale": 1},
		{"zoom": 2, "rings": 0, "scale": 2},
		{"zoom": 1, "rings": 0, "scale": 4},
	])


func test_zoom_clamps_at_minimum_for_large_canvas() -> void:
	var states := PreviewDefaults.states_for(256)
	for s in states:
		assert_eq(int(s["zoom"]), 1)


func test_zoom_clamps_at_maximum_for_tiny_canvas() -> void:
	var states := PreviewDefaults.states_for(1)
	assert_eq(int(states[0]["zoom"]), 16)
