---
paths:
  - "tests/**/*.gd"
---
# Test framework conventions

Our own runner under `tests/framework/` (runner + base classes) (no third-party dependency — copied from the IDE).
It discovers `tests/**/*_test.gd`, runs each suite, prints a summary, and exits 0 (all pass) / 1
(any failure or none found).

- Suites live in `tests/unit/`; one per source file: `tests/unit/<source>_test.gd`, headed
  `extends "res://tests/framework/test_case.gd"` (extend **by path**, NOT a `class_name`).
- Test methods are `test_<behavior>()`; override `before()/after()/before_test()/after_test()`.
- Assertions are flat methods on the base (`assert_true/false`, `assert_eq/ne` (deep-compares
  arrays), `assert_lt/gt`, `assert_null/not_null`, `assert_contains`, `assert_has/has_all`,
  `assert_size`, `assert_empty/not_empty`, `fail`).
- **Bases** (extend the closest fit): `test_case` (plain) · `settings_test_case` (isolates the
  `Settings` autoload onto a temp config) · `node_test_case` (+ `_mount(node)` so `_ready` runs) ·
  `temp_dir_test_case` (a throwaway `user://` dir for disk round-trips).
- A test may be a coroutine — the runner `await`s it (`_await_frames`, `_await_until`).
