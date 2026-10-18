extends "res://tests/framework/node_test_case.gd"
## Autosaver: dirty tracking, debounced write-once-per-burst, forced flush, and the failed-write
## retry contract (a flush action returning false keeps the dirty flag).


var _writes := 0
var _write_ok := true


func before_test() -> void:
	_writes = 0
	_write_ok = true


func _saver(delay_sec := 0.05) -> Autosaver:
	var s := Autosaver.new(_flush_action, delay_sec)
	_mount(s)
	return s


func _flush_action() -> bool:
	_writes += 1
	return _write_ok


func test_starts_clean_and_flush_is_a_no_op() -> void:
	var s := _saver()
	assert_false(s.dirty)
	s.flush()
	assert_eq(_writes, 0)


func test_mark_dirty_sets_flag_without_writing_immediately() -> void:
	var s := _saver()
	s.mark_dirty()
	assert_true(s.dirty)
	assert_eq(_writes, 0)


func test_flush_writes_once_and_clears_dirty() -> void:
	var s := _saver()
	s.mark_dirty()
	s.flush()
	assert_eq(_writes, 1)
	assert_false(s.dirty)
	s.flush()  # already clean — no second write
	assert_eq(_writes, 1)


func test_debounce_fires_the_write_on_its_own() -> void:
	var s := _saver()
	s.mark_dirty()
	var wrote := await _await_until(func() -> bool: return _writes > 0)
	assert_true(wrote)
	assert_eq(_writes, 1)
	assert_false(s.dirty)


func test_burst_of_edits_writes_once() -> void:
	var s := _saver()
	s.mark_dirty()
	s.mark_dirty()
	s.mark_dirty()
	await _await_until(func() -> bool: return _writes > 0)
	await _await_frames(3)  # give a would-be duplicate timeout time to fire
	assert_eq(_writes, 1)


## flush_action may itself be a coroutine (the atlas export's flush action awaits GPU frames to
## bake a hand-painted-texture face — see AtlasExportCoordinator) — flush() must await it through to
## completion rather than reading a not-yet-resolved value as the write result.
var _async_writes := 0


func _async_flush_action() -> bool:
	await tree.process_frame  # a real suspension, unlike the plain _flush_action above
	_async_writes += 1
	return true


func test_flush_awaits_a_coroutine_flush_action_to_completion() -> void:
	var s := Autosaver.new(_async_flush_action, 0.05)
	_mount(s)
	s.mark_dirty()
	await s.flush()
	assert_eq(_async_writes, 1)
	assert_false(s.dirty)


func test_failed_write_keeps_dirty_for_retry() -> void:
	var s := _saver()
	_write_ok = false
	s.mark_dirty()
	s.flush()
	assert_eq(_writes, 1)
	assert_true(s.dirty)
	_write_ok = true
	s.flush()
	assert_eq(_writes, 2)
	assert_false(s.dirty)


func test_a_failed_write_retries_by_itself_when_retry_is_on() -> void:
	var s := _saver()
	s.retry_failed = true
	_write_ok = false
	s.mark_dirty()
	assert_true(await _await_until(func() -> bool: return _writes >= 2), "the failed write is retried without a new edit")
	_write_ok = true
	assert_true(await _await_until(func() -> bool: return not s.dirty))


func test_a_failed_write_waits_for_the_next_edit_by_default() -> void:
	var s := _saver()
	_write_ok = false
	s.mark_dirty()
	await _await_until(func() -> bool: return _writes > 0)
	await _await_frames(12)
	assert_eq(_writes, 1)
	assert_true(s.dirty)


func test_failed_retry_backs_off_up_to_the_cap() -> void:
	_write_ok = false
	var s := _saver(0.05)
	s.retry_failed = true
	s.mark_dirty()
	await s.flush()
	var first := s._timer.wait_time
	await s.flush()
	await s.flush()
	assert_gt(s._timer.wait_time, first, "each consecutive failure waits longer")
	for _i in 12:
		await s.flush()
	assert_eq(s._timer.wait_time, Autosaver.MAX_RETRY_DELAY_SEC)
	_write_ok = true
	await s.flush()
	assert_eq(s._timer.wait_time, 0.05, "a success restores the base delay")
