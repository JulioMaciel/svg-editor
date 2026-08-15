extends "res://tests/framework/test_case.gd"
## EdgeGradient: no kind, no stored axis (always the owning shape's own current bbox, see
## TopologyOps.edge_shape_bbox) -- just stops (reusing FaceGradient.Stop verbatim). clone
## independence, to_gradient, next_stop_offset (delegates to FaceGradient.next_stop_offset_for),
## JSON round-trip.


func test_clone_is_independent() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.WHITE), FaceGradient.Stop.new(1.0, Color.BLACK)]
	var eg2 := eg.clone()
	eg2.stops[0].color = Color.RED
	assert_eq(eg.stops[0].color, Color.WHITE)
	assert_eq(eg2.stops[0].color, Color.RED)


func test_clone_carries_tip_fade() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.WHITE), FaceGradient.Stop.new(1.0, Color.BLACK)]
	eg.tip_fade = true
	assert_true(eg.clone().tip_fade)


func test_json_round_trip_carries_tip_fade() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	eg.tip_fade = true
	var eg2 := EdgeGradient.from_json(eg.to_json())
	assert_true(eg2.tip_fade)


func test_from_json_defaults_tip_fade_false_when_key_absent() -> void:
	var eg := EdgeGradient.from_json({"stops": [{"offset": 0.0, "color": "ffffffff"}, {"offset": 1.0, "color": "000000ff"}]})
	assert_false(eg.tip_fade)


func test_to_gradient_builds_offsets_and_colors() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var g := eg.to_gradient()
	assert_eq(g.offsets, PackedFloat32Array([0.0, 1.0]))
	assert_eq(g.colors[0], Color.RED)
	assert_eq(g.colors[1], Color.BLUE)


## Below 2 stops, to_gradient() returns a freshly-constructed Gradient untouched -- Godot's
## Gradient.new() already carries its own built-in default 2-stop black->white ramp (never
## genuinely empty), so this is "the untouched engine default," not a 0-stop gradient.
func test_to_gradient_below_two_stops_returns_untouched_default() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED)]
	var g := eg.to_gradient()
	var fresh := Gradient.new()
	assert_eq(g.offsets, fresh.offsets)
	assert_eq(g.colors, fresh.colors)


func test_next_stop_offset_matches_face_gradient_helper() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(0.2, Color.GREEN),
		FaceGradient.Stop.new(0.9, Color.BLUE), FaceGradient.Stop.new(1.0, Color.BLACK)]
	assert_eq(eg.next_stop_offset(), 0.55)  # the largest gap (0.2-0.9)'s midpoint


func test_json_round_trip() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var d := eg.to_json()
	var eg2 := EdgeGradient.from_json(d)
	assert_eq(eg2.stops.size(), 2)
	assert_eq(eg2.stops[0].color, Color.RED)
	assert_eq(eg2.stops[1].color, Color.BLUE)


func test_from_json_sorts_stops_by_offset() -> void:
	var d := {"stops": [{"offset": 1.0, "color": "0000ffff"}, {"offset": 0.0, "color": "ff0000ff"}]}
	var eg := EdgeGradient.from_json(d)
	assert_eq(eg.stops[0].offset, 0.0)
	assert_eq(eg.stops[1].offset, 1.0)
