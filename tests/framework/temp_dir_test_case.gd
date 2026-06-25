extends "res://tests/framework/test_case.gd"
## Base for suites that need a throwaway directory on disk (e.g. DocumentIO save/load round-trips).
## Creates an empty ROOT under user:// before each test and recursively removes it after.
## Use `_write` / `_rmtree` (inherited) for fixture files.

const ROOT := "user://svgedit_tmp_test"


func before_test() -> void:
	_rmtree(ROOT)  # clean any leftovers from a crashed run
	DirAccess.make_dir_recursive_absolute(ROOT)


func after_test() -> void:
	_rmtree(ROOT)
