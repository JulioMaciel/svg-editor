extends "res://tests/framework/node_test_case.gd"
## ShellBusy: headless runs the op at once; a live editor says "working" and defers the op by one frame.

signal said(text: String)


func test_headless_runs_the_work_immediately() -> void:
	var n := Node.new()
	_mount(n)
	var ran := [false]
	var texts: Array[String] = []
	said.connect(func(t: String) -> void: texts.append(t))
	await ShellBusy.run(n, "Simplify: working...", said, func() -> void: ran[0] = true)
	assert_true(ran[0])
	assert_true(texts.is_empty(), "nothing to draw headless: no message, no cursor")


func test_live_mode_announces_then_runs_one_frame_later() -> void:
	var n := Node.new()
	_mount(n)
	ShellBusy.enabled = true
	var ran := [false]
	var texts: Array[String] = []
	said.connect(func(t: String) -> void: texts.append(t))
	ShellBusy.run(n, "Fit Canvas: working...", said, func() -> void: ran[0] = true)
	assert_eq(texts, ["Fit Canvas: working..."])
	assert_false(ran[0], "the op waits for the message to be drawn")
	await _await_frames(2)
	assert_true(ran[0])
	ShellBusy.enabled = false


func test_a_second_call_while_one_is_pending_is_dropped() -> void:
	var n := Node.new()
	_mount(n)
	ShellBusy.enabled = true
	var runs := [0]
	ShellBusy.run(n, "a", said, func() -> void: runs[0] += 1)
	ShellBusy.run(n, "b", said, func() -> void: runs[0] += 1)
	await _await_frames(2)
	assert_eq(runs[0], 1)
	ShellBusy.enabled = false


func test_a_slow_op_leaves_a_slow_line_in_the_session_log() -> void:
	const LogCapture := preload("res://tests/framework/log_capture.gd")
	LogCapture.start()
	var n := Node.new()
	_mount(n)
	ShellBusy.slow_ms = 0
	await ShellBusy.run(n, "Simplify: working...", said, func() -> void: pass)
	ShellBusy.slow_ms = 250
	var lines := LogCapture.lines("[slow]")
	LogCapture.stop()
	assert_eq(lines.size(), 1)
	assert_true(lines[0].begins_with("[slow] Simplify ms="))


func test_run_sized_runs_a_small_job_inline_without_announcing() -> void:
	var n := Node.new()
	_mount(n)
	ShellBusy.enabled = true
	var ran := [false]
	var texts: Array[String] = []
	said.connect(func(t: String) -> void: texts.append(t))
	ShellBusy.run_sized(n, "Mirror: working...", said, func() -> void: ran[0] = true, ShellBusy.MIN_ITEMS - 1)
	assert_true(ran[0], "under the threshold the work is done before run_sized returns")
	assert_true(texts.is_empty())
	ShellBusy.enabled = false


func test_run_sized_announces_a_big_job_and_shows_the_pill() -> void:
	var n := Node.new()
	_mount(n)
	ShellBusy.enabled = true
	var pill: Array[String] = []
	ShellBusy.indicator = func(t: String) -> void: pill.append(t)
	var ran := [false]
	ShellBusy.run_sized(n, "Mirror: working...", said, func() -> void: ran[0] = true, ShellBusy.MIN_ITEMS)
	assert_eq(pill, ["Mirror"])
	assert_false(ran[0])
	await _await_frames(2)
	assert_true(ran[0])
	assert_eq(pill, ["Mirror", ""], "the pill clears when the op ends")
	ShellBusy.indicator = Callable()
	ShellBusy.enabled = false


func test_a_second_call_says_it_is_still_busy() -> void:
	var n := Node.new()
	_mount(n)
	ShellBusy.enabled = true
	var texts: Array[String] = []
	said.connect(func(t: String) -> void: texts.append(t))
	ShellBusy.run(n, "Simplify: working...", said, func() -> void: pass)
	ShellBusy.run(n, "Fit Canvas: working...", said, func() -> void: pass)
	assert_eq(texts, ["Simplify: working...", "Still busy: Simplify"])
	await _await_frames(2)
	ShellBusy.enabled = false
