extends "res://tests/framework/test_case.gd"
## Base for suites exercising Settings-backed code. Each test runs against a throwaway temp
## config (the real user://settings.cfg is never touched) and starts with NO overrides, so
## results are deterministic. Restores the live config and deletes the temp file afterward.
##
## Suites that need their own per-test setup override before_test() and call super.before_test()
## first (so Settings is already isolated when they build objects that read it in _init).

const _TEST_CONFIG := "user://svgedit_settings_test.cfg"


func before_test() -> void:
	Settings.use_config_for_test(_TEST_CONFIG)


func after_test() -> void:
	Settings.use_config_for_test(Settings.DEFAULT_CONFIG_PATH)  # back to the live config (read-only)
	if FileAccess.file_exists(_TEST_CONFIG):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_TEST_CONFIG))
