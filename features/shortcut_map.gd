class_name ShortcutMap
## Live, mutable keyboard-binding table: action id -> list of key combos (ints, see ShortcutActions).
## Pure logic (extends RefCounted, no UI); the testable core of the rebindable-shortcuts system.
## Resolve a pressed key to an action in O(1) via a cached reverse map. Persists only the actions that
## differ from ShortcutActions.defaults() (override-only), under Settings' SECTION_INPUT, value =
## PackedStringArray of OS.get_keycode_string() combos.

var _bindings: Dictionary[StringName, PackedInt32Array] = {}
var _reverse: Dictionary[int, StringName] = {}  # combo int -> action id


func _init() -> void:
	_bindings = ShortcutActions.defaults()
	_rebuild_reverse()


# --- Query ------------------------------------------------------------------

## The action bound to this combo (keycode-with-modifiers int), or &"" if unbound.
func resolve(combo: int) -> StringName:
	return _reverse.get(combo, &"")


func combos_for(action: StringName) -> PackedInt32Array:
	return _bindings.get(action, PackedInt32Array())


## Human-readable labels for each combo of an action (e.g. ["Ctrl+S"], ["G", "B"]).
func display_strings(action: StringName) -> PackedStringArray:
	var out := PackedStringArray()
	for combo in combos_for(action):
		out.append(OS.get_keycode_string(combo))
	return out


## The action already using `combo` (excluding `exclude_action`), or &"" if free.
func conflict(combo: int, exclude_action: StringName) -> StringName:
	var owner: StringName = _reverse.get(combo, &"")
	if owner == exclude_action:
		return &""
	return owner


# --- Mutate -----------------------------------------------------------------

func rebind(action: StringName, combos: PackedInt32Array) -> void:
	_bindings[action] = combos.duplicate()
	_rebuild_reverse()


func add_combo(action: StringName, combo: int) -> void:
	var combos := combos_for(action).duplicate()
	if not combos.has(combo):
		combos.append(combo)
	rebind(action, combos)


func remove_combo(action: StringName, combo: int) -> void:
	var combos := combos_for(action).duplicate()
	var i := combos.find(combo)
	if i != -1:
		combos.remove_at(i)
	rebind(action, combos)


func reset(action: StringName) -> void:
	var defs := ShortcutActions.defaults()
	rebind(action, defs.get(action, PackedInt32Array()))


func reset_all() -> void:
	_bindings = ShortcutActions.defaults()
	_rebuild_reverse()


# --- Persistence (override-only, via the Settings autoload) ------------------

func load() -> void:
	_bindings = ShortcutActions.defaults()
	for action in _bindings.keys():
		if not Settings.has_key(SettingsKeys.SECTION_INPUT, action):
			continue
		var stored := Settings.get_string_array(SettingsKeys.SECTION_INPUT, action, PackedStringArray())
		var combos := PackedInt32Array()
		for s in stored:
			combos.append(OS.find_keycode_from_string(s))
		_bindings[action] = combos
	_rebuild_reverse()


func save() -> void:
	var defs := ShortcutActions.defaults()
	for action in _bindings.keys():
		var combos := _bindings[action]
		if combos == defs.get(action, PackedInt32Array()):
			Settings.erase_key(SettingsKeys.SECTION_INPUT, action)
		else:
			var strs := PackedStringArray()
			for combo in combos:
				strs.append(OS.get_keycode_string(combo))
			Settings.set_string_array(SettingsKeys.SECTION_INPUT, action, strs)


# --- Internal ---------------------------------------------------------------

func _rebuild_reverse() -> void:
	_reverse.clear()
	for action in _bindings.keys():
		for combo in _bindings[action]:
			_reverse[combo] = action
