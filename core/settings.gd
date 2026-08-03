extends Node
## Persisted application settings backed by a ConfigFile at user://settings.cfg.
## Sole owner of settings I/O — other systems read typed getters / call typed setters.
## Registered as the `Settings` autoload singleton.

signal settings_changed(section: StringName, key: StringName)

const DEFAULT_CONFIG_PATH := "user://settings.cfg"

var _config := ConfigFile.new()
var _config_path := DEFAULT_CONFIG_PATH

func _ready() -> void:
	var err := _config.load(_config_path)
	if err != OK and err != ERR_FILE_NOT_FOUND:
		push_warning("Settings: failed to load %s (err %d)" % [_config_path, err])

## Test-only seam: redirect persistence to `path` and reload from it (a fresh, isolated
## config), so Settings-backed code can be exercised without touching the real
## user://settings.cfg. Pass DEFAULT_CONFIG_PATH to restore the live config.
func use_config_for_test(path: String) -> void:
	_config_path = path
	_config = ConfigFile.new()
	_config.load(_config_path)

func get_int(section: StringName, key: StringName, default_value: int) -> int:
	var value: int = _config.get_value(section, key, default_value)
	return value

func get_bool(section: StringName, key: StringName, default_value: bool) -> bool:
	var value: bool = _config.get_value(section, key, default_value)
	return value

func get_string(section: StringName, key: StringName, default_value: String) -> String:
	var value: String = _config.get_value(section, key, default_value)
	return value

func get_color(section: StringName, key: StringName, default_value: Color) -> Color:
	var value: Color = _config.get_value(section, key, default_value)
	return value

func get_string_array(section: StringName, key: StringName, default_value: PackedStringArray) -> PackedStringArray:
	var value: PackedStringArray = _config.get_value(section, key, default_value)
	return value

func get_vector2i(section: StringName, key: StringName, default_value: Vector2i) -> Vector2i:
	var value: Vector2i = _config.get_value(section, key, default_value)
	return value

func get_dictionary(section: StringName, key: StringName, default_value: Dictionary) -> Dictionary:
	var value: Dictionary = _config.get_value(section, key, default_value)
	return value

func set_int(section: StringName, key: StringName, value: int) -> void:
	_store_value(section, key, value)

func set_bool(section: StringName, key: StringName, value: bool) -> void:
	_store_value(section, key, value)

func set_string(section: StringName, key: StringName, value: String) -> void:
	_store_value(section, key, value)

func set_color(section: StringName, key: StringName, value: Color) -> void:
	_store_value(section, key, value)

func set_string_array(section: StringName, key: StringName, value: PackedStringArray) -> void:
	_store_value(section, key, value)

func set_vector2i(section: StringName, key: StringName, value: Vector2i) -> void:
	_store_value(section, key, value)

func set_dictionary(section: StringName, key: StringName, value: Dictionary) -> void:
	_store_value(section, key, value)

func _store_value(section: StringName, key: StringName, value: Variant) -> void:
	_config.set_value(section, key, value)
	var err := _config.save(_config_path)
	if err != OK:
		push_warning("Settings: failed to save %s (err %d)" % [_config_path, err])
	settings_changed.emit(section, key)

func has_key(section: StringName, key: StringName) -> bool:
	return _config.has_section_key(section, key)

## Drops a single key (used to clear one override, e.g. resetting a shortcut to its default).
func erase_key(section: StringName, key: StringName) -> void:
	if not _config.has_section_key(section, key):
		return
	_config.erase_section_key(section, key)
	var err := _config.save(_config_path)
	if err != OK:
		push_warning("Settings: failed to save %s (err %d)" % [_config_path, err])
	settings_changed.emit(section, key)

## Drops an entire section (used to reset a group of related values).
func erase_section(section: StringName) -> void:
	if not _config.has_section(section):
		return
	_config.erase_section(section)
	var err := _config.save(_config_path)
	if err != OK:
		push_warning("Settings: failed to save %s (err %d)" % [_config_path, err])
	settings_changed.emit(section, &"")
