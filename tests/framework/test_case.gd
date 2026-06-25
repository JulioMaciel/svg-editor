extends RefCounted
## Base class for every test suite. Suites `extends "res://tests/framework/test_case.gd"`
## (by path, NOT a class_name) so a fresh checkout runs with no editor pass — nothing here
## needs the global script class cache. Test methods are named `test_*`; the runner calls
## them with the lifecycle hooks below and reads `_failures` after each.
##
## Assertions record into `_failures` instead of aborting (GDScript has no try/catch), so one
## bad assert doesn't hide the rest of a test. Generic value params are intentionally untyped
## — a generic assertion lib can't pin a concrete type (the one deliberate exception to the
## project's no-Variant rule).

var _failures: Array[String] = []
var _assertion_count := 0  # the runner flags a test that ran 0 (early abort / empty test)
var tree: SceneTree        # injected by the runner; lets async tests await idle frames

# --- Async helpers (for deferred/threaded work; the runner awaits each test) -
## Awaits `count` idle frames so deferred (call_deferred) or threaded work can flush.
func _await_frames(count := 1) -> void:
	for _i in count:
		await tree.process_frame

## Pumps idle frames until `predicate` returns true or `timeout_ms` elapses (wall-clock, so it
## works for a subprocess/thread). Returns the final predicate value.
func _await_until(predicate: Callable, timeout_ms := 8000) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while not bool(predicate.call()) and Time.get_ticks_msec() < deadline:
		await tree.process_frame
	return bool(predicate.call())

# --- Lifecycle (override as needed) -----------------------------------------
func before() -> void: pass        # once, before the suite's tests
func after() -> void: pass         # once, after the suite's tests
func before_test() -> void: pass   # before each test_* method
func after_test() -> void: pass    # after each test_* method

# --- Assertions -------------------------------------------------------------
## Records one assertion outcome (every assert funnels through here so the runner can count them).
func _record(ok: bool, fail_message: String) -> void:
	_assertion_count += 1
	if not ok:
		_failures.append(fail_message)

func fail(message: String) -> void:
	_record(false, message)

func assert_true(value, message := "") -> void:
	_record(value == true, _msg(message, "expected true, got %s" % [_s(value)]))

func assert_false(value, message := "") -> void:
	_record(value == false, _msg(message, "expected false, got %s" % [_s(value)]))

func assert_eq(actual, expected, message := "") -> void:
	_record(_eq(actual, expected), _msg(message, "expected %s, got %s" % [_s(expected), _s(actual)]))

func assert_ne(actual, unexpected, message := "") -> void:
	_record(not _eq(actual, unexpected), _msg(message, "expected value != %s" % [_s(unexpected)]))

func assert_null(value, message := "") -> void:
	_record(value == null, _msg(message, "expected null, got %s" % [_s(value)]))

func assert_not_null(value, message := "") -> void:
	_record(value != null, _msg(message, "expected non-null"))

func assert_lt(a, b, message := "") -> void:
	_record(a < b, _msg(message, "expected %s < %s" % [_s(a), _s(b)]))

func assert_gt(a, b, message := "") -> void:
	_record(a > b, _msg(message, "expected %s > %s" % [_s(a), _s(b)]))

## String contains substring.
func assert_contains(text: String, sub: String, message := "") -> void:
	_record(text.contains(sub), _msg(message, "expected %s to contain %s" % [_s(text), _s(sub)]))

## Container (array/dict/packed) holds `element`.
func assert_has(container, element, message := "") -> void:
	_record(container.has(element), _msg(message, "expected %s to contain %s" % [_s(container), _s(element)]))

## Container holds every element of `elements`.
func assert_has_all(container, elements, message := "") -> void:
	for e in elements:
		if not container.has(e):
			_record(false, _msg(message, "expected %s to contain %s" % [_s(container), _s(e)]))
			return
	_record(true, "")

func assert_size(container, expected_size: int, message := "") -> void:
	var actual: int = container.size()
	_record(actual == expected_size, _msg(message, "expected size %d, got %d" % [expected_size, actual]))

func assert_empty(container, message := "") -> void:
	_record(container.is_empty(), _msg(message, "expected empty, got %s" % [_s(container)]))

func assert_not_empty(container, message := "") -> void:
	_record(not container.is_empty(), _msg(message, "expected non-empty"))

# --- Internals --------------------------------------------------------------
const _ARRAY_TYPES: Array[int] = [
	TYPE_ARRAY, TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY,
	TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY,
	TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY]

## Deep-equals that normalizes Packed/typed arrays to a plain Array first, so a
## `PackedStringArray`/`Array[Vector2i]` compares equal to a matching literal.
func _eq(a, b) -> bool:
	if typeof(a) in _ARRAY_TYPES and typeof(b) in _ARRAY_TYPES:
		return _plain(a) == _plain(b)
	return a == b

func _plain(arr) -> Array:
	var out: Array = []
	for e in arr:
		out.append(e)
	return out

func _msg(custom: String, fallback: String) -> String:
	return fallback if custom.is_empty() else "%s (%s)" % [custom, fallback]

func _s(value) -> String:
	return var_to_str(value)

# --- Filesystem helpers (shared by temp-dir / subprocess suites) -------------
func _write(path: String, content: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(content)
		file.close()

## Recursively deletes a directory (and its hidden entries). Safe to call on a missing dir.
func _rmtree(dir_path: String) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.include_hidden = true
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var full := dir_path.path_join(entry)
			if dir.current_is_dir():
				_rmtree(full)
			else:
				DirAccess.remove_absolute(full)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(dir_path)
