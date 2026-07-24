extends "res://tests/framework/test_case.gd"
## LightData: defaults, JSON round-trip, legacy-key fallbacks.


func test_defaults() -> void:
	var l := LightData.new(0, "Sun 1", LightData.Kind.SUN)
	assert_eq(l.kind, LightData.Kind.SUN)
	assert_true(l.enabled)
	assert_eq(l.color, Color.WHITE)
	assert_eq(l.intensity, 1.0)
	assert_eq(l.shadow_weight, 0.6)
	assert_eq(l.target_layer, -1)


func test_json_round_trip_point() -> void:
	var l := LightData.new(3, "Torch", LightData.Kind.POINT)
	l.enabled = false
	l.color = Color.RED
	l.intensity = 1.5
	l.shadow_weight = 0.2
	l.position = Vector2(4.5, -2.0)
	l.inner_radius = 1.0
	l.outer_radius = 5.0
	l.target_layer = 7
	var d := l.to_json()
	var l2 := LightData.from_json(d)
	assert_eq(l2.id, 3)
	assert_eq(l2.name, "Torch")
	assert_eq(l2.kind, LightData.Kind.POINT)
	assert_false(l2.enabled)
	assert_eq(l2.color, Color.RED)
	assert_eq(l2.intensity, 1.5)
	assert_eq(l2.shadow_weight, 0.2)
	assert_eq(l2.position, Vector2(4.5, -2.0))
	assert_eq(l2.inner_radius, 1.0)
	assert_eq(l2.outer_radius, 5.0)
	assert_eq(l2.target_layer, 7)


func test_json_round_trip_sun_direction() -> void:
	var l := LightData.new(1, "Sun", LightData.Kind.SUN)
	l.direction = PI * 0.5
	var l2 := LightData.from_json(l.to_json())
	assert_eq(l2.direction, PI * 0.5)


func test_from_json_defaults_when_keys_absent() -> void:
	var l := LightData.from_json({})
	assert_eq(l.kind, LightData.Kind.POINT)
	assert_true(l.enabled)
	assert_eq(l.color, Color.WHITE)
	assert_eq(l.target_layer, -1)
	assert_eq(l.position, Vector2.ZERO)
