extends "res://tests/framework/settings_test_case.gd"
## Covers Settings.get_vector2i/set_vector2i — backs window size/position persistence.

func test_vector2i_round_trips() -> void:
	Settings.set_vector2i(&"ui", &"window_size", Vector2i(1280, 720))
	var value: Vector2i = Settings.get_vector2i(&"ui", &"window_size", Vector2i.ZERO)
	assert_eq(value, Vector2i(1280, 720))


func test_vector2i_returns_default_when_unset() -> void:
	var value: Vector2i = Settings.get_vector2i(&"ui", &"window_position", Vector2i(-1, -1))
	assert_eq(value, Vector2i(-1, -1))


func test_dictionary_round_trips() -> void:
	Settings.set_dictionary(&"ui", &"gradient_template", {"kind": 1, "stops": []})
	var value: Dictionary = Settings.get_dictionary(&"ui", &"gradient_template", {})
	assert_eq(value, {"kind": 1, "stops": []})


func test_dictionary_returns_default_when_unset() -> void:
	var value: Dictionary = Settings.get_dictionary(&"ui", &"missing_dict", {"a": 1})
	assert_eq(value, {"a": 1})
