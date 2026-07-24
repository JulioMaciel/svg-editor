extends "res://tests/framework/test_case.gd"
## LightData: defaults, JSON round-trip, legacy-key fallbacks.


func test_defaults() -> void:
	var l := LightData.new(0, "Sun 1")
	assert_true(l.enabled)
	assert_eq(l.color, Color.WHITE)
	assert_eq(l.intensity, 1.0)
	assert_eq(l.shadow_weight, 0.6)
	assert_eq(l.target_layer, -1)


func test_json_round_trip() -> void:
	var l := LightData.new(3, "Torch")
	l.enabled = false
	l.color = Color.RED
	l.intensity = 1.5
	l.shadow_weight = 0.2
	l.direction = PI * 0.5
	l.target_layer = 7
	var d := l.to_json()
	var l2 := LightData.from_json(d)
	assert_eq(l2.id, 3)
	assert_eq(l2.name, "Torch")
	assert_false(l2.enabled)
	assert_eq(l2.color, Color.RED)
	assert_eq(l2.intensity, 1.5)
	assert_eq(l2.shadow_weight, 0.2)
	assert_eq(l2.direction, PI * 0.5)
	assert_eq(l2.target_layer, 7)


func test_from_json_defaults_when_keys_absent() -> void:
	var l := LightData.from_json({})
	assert_true(l.enabled)
	assert_eq(l.color, Color.WHITE)
	assert_eq(l.target_layer, -1)
	assert_eq(l.direction, -PI * 0.75)
