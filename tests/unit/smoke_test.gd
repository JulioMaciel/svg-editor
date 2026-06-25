extends "res://tests/framework/test_case.gd"
## Smoke test: proves the in-repo test harness is wired and runnable headlessly.
## If this fails, the framework/runner setup is broken — fix that before trusting
## any other suite.


func test_framework_runs() -> void:
	assert_true(true)
	assert_eq(2 + 2, 4)
	assert_contains("svg-editor", "svg")
