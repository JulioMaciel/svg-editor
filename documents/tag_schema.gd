class_name TagSchema
extends RefCounted
## Project-wide, curated tag vocabulary: key (String) -> allowed values (PackedStringArray). The
## key itself IS the schema's identity (no numeric id, unlike TextureLibrary/BorderStyleLibrary) —
## it travels verbatim into DocumentCanvas.tags and the exported variants.json manifest. Game-wide,
## not per-document (unlike Palette) — see TagSchemaIO for its own JSON file. No default seeding
## (unlike BorderStyleLibrary.seed_default_if_empty) — there's no universal tag vocabulary to seed.
## See CLAUDE.md "Variant tags".

var _keys: Dictionary[String, PackedStringArray] = {}


func add_key(key: String) -> bool:
	if key.is_empty() or _keys.has(key):
		return false
	_keys[key] = PackedStringArray()
	return true


func remove_key(key: String) -> void:
	_keys.erase(key)


## Renames `old_key` to `new_key`, keeping its values. False (no-op) if `old_key` doesn't exist, or
## `new_key` is empty/already taken.
func rename_key(old_key: String, new_key: String) -> bool:
	if new_key.is_empty() or new_key == old_key or not _keys.has(old_key) or _keys.has(new_key):
		return false
	_keys[new_key] = _keys[old_key]
	_keys.erase(old_key)
	return true


## Renames `key`'s allowed value `old_value` to `new_value`, keeping its position. False (no-op) if
## `key`/`old_value` doesn't exist, or `new_value` is empty/already an allowed value for `key`.
func rename_value(key: String, old_value: String, new_value: String) -> bool:
	if not _keys.has(key) or new_value.is_empty() or new_value == old_value:
		return false
	var values := _keys[key]
	var idx := values.find(old_value)
	if idx == -1 or values.has(new_value):
		return false
	values[idx] = new_value
	_keys[key] = values
	return true


func has_key(key: String) -> bool:
	return _keys.has(key)


func keys() -> PackedStringArray:
	var out := PackedStringArray()
	for key in _keys:
		out.append(key)
	return out


func add_value(key: String, value: String) -> bool:
	if value.is_empty() or not _keys.has(key) or _keys[key].has(value):
		return false
	_keys[key].append(value)
	return true


func remove_value(key: String, value: String) -> void:
	if not _keys.has(key):
		return
	var idx := _keys[key].find(value)
	if idx != -1:
		_keys[key].remove_at(idx)


func values_for(key: String) -> PackedStringArray:
	return _keys.get(key, PackedStringArray())


func to_json() -> Dictionary:
	var out: Dictionary = {}
	for key in _keys:
		out[key] = Array(_keys[key])
	return {"version": 1, "keys": out}


func from_json(d: Dictionary) -> void:
	_keys.clear()
	var raw: Dictionary = d.get("keys", {})
	for key in raw:
		var values := PackedStringArray()
		for value in raw[key]:
			values.append(String(value))
		_keys[String(key)] = values
