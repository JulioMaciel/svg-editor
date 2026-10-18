extends Node
## Minimal headless test runner. Discovers res://tests/**/*_test.gd suites (each extends
## tests/framework/test_case.gd), runs every test_* method with the before/after hooks,
## prints a summary, and quits with 0 (all pass) or 1 (any failure, or nothing found).
##
## Runs as a SCENE (tests/test_main.tscn) so the project's autoloads (Settings) are live —
## unlike a `-s` script run. The framework files use no class_name (suites extend by path),
## so the runner itself never needs the global class cache; but a suite that references a
## project class_name does — and a fresh checkout must run `--editor --quit` once to build
## `.godot/global_script_class_cache.cfg` (otherwise autoload/scene init fails before _ready
## and the run hangs, per the CLAUDE.md gotcha). A single broken *test* file is handled
## gracefully (load() returns null -> reported), so it never hangs the run.

const TEST_CASE := preload("res://tests/framework/test_case.gd")
const TESTS_ROOT := "res://tests"

var _passed := 0
var _failed := 0
var _failure_details: Array[String] = []


func _ready() -> void:
	# Off by default so an ordinary suite exercising tool code via DebugLog.line() never writes
	# into the real session log (and can't evict a real session from its retention cap) --
	# debug_log_test.gd opts back in explicitly against a throwaway dir.
	DebugLog.set_enabled(false)
	DebugLog.sandbox("user://test_session_logs")  # a stray enabled line can never reach (or evict from) the live _logs/
	# Expose this node as the mount point for Node-based tests. Children must attach HERE, not to
	# the Window root (which is "busy setting up children" while this _ready runs, so add_child to
	# it fails). See node_test_case._mount.
	Engine.set_meta(&"svg_test_host", self)
	var filters := OS.get_cmdline_user_args()  # `-- foo` runs only suites whose path has "foo"
	var files := _discover(TESTS_ROOT, filters)
	files.sort()
	for path in files:
		var script: Script = load(path)
		# A script with a parse error still loads as a non-null, UN-compiled GDScript;
		# calling .new() on it aborts _ready (so the run would never quit). Guard with
		# can_instantiate() and report it as a failure instead.
		if script == null or not script.can_instantiate():
			_failed += 1
			_failure_details.append("%s - failed to load (parse error?)" % path)
			print("  FAIL  %s - failed to load" % path.get_file())
			continue
		var suite: Object = script.new()
		if is_instance_of(suite, TEST_CASE):
			await _run_suite(suite, path.get_file())
	_report()
	get_tree().quit(1 if (_failed > 0 or _passed == 0) else 0)


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func _run_suite(suite: Object, suite_name: String) -> void:
	suite.tree = get_tree()  # inject SceneTree for async tests (_await_frames/_await_until)
	suite.before()
	for method_name in _test_methods(suite):
		suite._failures.clear()
		suite._assertion_count = 0
		suite.before_test()
		# Await the test in case it's a coroutine (await inside); harmless for sync tests. This
		# is what lets a test wait out deferred/threaded work before its assertions are checked.
		@warning_ignore("redundant_await")
		await suite.call(method_name)
		suite.after_test()
		var fails: Array = suite._failures.duplicate()
		# A test that recorded zero assertions either aborted early (a runtime error inside a test
		# is NOT catchable in GDScript and would otherwise count as a pass) or asserts nothing — both
		# are bugs, so fail it.
		if fails.is_empty() and suite._assertion_count == 0:
			fails = ["no assertions ran (early abort or empty test?)"]
		if fails.is_empty():
			_passed += 1
			print("  PASS  %s > %s" % [suite_name, method_name])
		else:
			_failed += 1
			print("  FAIL  %s > %s" % [suite_name, method_name])
			for f in fails:
				_failure_details.append("%s > %s - %s" % [suite_name, method_name, f])
	suite.after()


func _test_methods(suite: Object) -> Array[String]:
	var names: Array[String] = []
	for entry in suite.get_method_list():
		var method_name: String = entry["name"]
		if method_name.begins_with("test_") and not names.has(method_name):
			names.append(method_name)
	names.sort()
	return names


func _discover(dir_path: String, filters: PackedStringArray) -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for sub in dir.get_directories():
		if sub == "framework":
			continue
		out.append_array(_discover(dir_path.path_join(sub), filters))
	for file in dir.get_files():
		if not file.ends_with("_test.gd"):
			continue
		var full := dir_path.path_join(file)
		if filters.is_empty() or _matches(full, filters):
			out.append(full)
	return out


func _matches(path: String, filters: PackedStringArray) -> bool:
	for f in filters:
		if path.contains(f):
			return true
	return false


func _report() -> void:
	print("")
	if not _failure_details.is_empty():
		print("Failures:")
		for line in _failure_details:
			print("  - " + line)
		print("")
	var total := _passed + _failed
	var status := "FAILED" if _failed > 0 else ("NO TESTS" if total == 0 else "PASSED")
	print("%s - %d passed, %d failed (%d total)" % [status, _passed, _failed, total])
