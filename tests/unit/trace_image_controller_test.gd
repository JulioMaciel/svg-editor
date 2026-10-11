extends "res://tests/framework/node_test_case.gd"
## TraceImageController + TraceImagePanel (.claude/docs/RASTER_TRACE.md): the worker job, the stale-result rule, the
## knobs and their persistence. The pure tracer is `raster_trace_test.gd`; the shell landing is `editor_shell_test.gd`.


## An opaque rect with a smaller one inside, on a transparent ground: two colours.
func _image() -> Image:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	img.fill_rect(Rect2i(8, 8, 48, 48), Color("c82828"))
	img.fill_rect(Rect2i(24, 24, 16, 16), Color("2850c8"))
	return img


func _blank() -> Image:
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	return img


func _job(img: Image) -> Dictionary:
	return {"image": img, "side": 256, "prep": null, "colors": 12, "smooth": 0.75, "min_area": 6,
		"drop_bg": true, "px": 16, "gen": 1}


func _controller() -> TraceImageController:
	var dock := ContextDock.new()
	_mount(dock)
	var c := TraceImageController.new()
	_mount(c)
	c.attach_ui(dock)
	return c


func test_a_job_traces_a_flat_image_into_a_tree_and_a_preview() -> void:
	var res := TraceImageController.run_job(_job(_image()))
	var plan: Dictionary = res["plan"]
	assert_eq(plan["refusal"], "")
	assert_not_null(plan["tree"])
	assert_not_null(res["art"])
	assert_true((res["art"] as FlatArt).bounds().size.x > 0.0)
	assert_true(int(res["faces"]) >= 2, "one grid shape per colour")
	assert_eq((res["plan"]["report"] as Dictionary)["colors"], 2)


func test_a_job_reuses_a_prepared_image_it_is_handed() -> void:
	var first := TraceImageController.run_job(_job(_image()))
	var job := _job(_image())
	job["prep"] = first["prep"]
	var second := TraceImageController.run_job(job)
	assert_true(second["prep"] == first["prep"], "the quantizer's prepare step is not repeated")


func test_a_fully_transparent_image_is_refused_with_no_art() -> void:
	var res := TraceImageController.run_job(_job(_blank()))
	assert_null((res["plan"] as Dictionary)["tree"])
	assert_ne((res["plan"] as Dictionary)["refusal"], "")
	assert_null(res["art"])


func test_the_worker_lands_a_current_result_and_enables_apply() -> void:
	var c := _controller()
	c.open_image(_image(), 16)
	assert_true(c.is_busy(), "the first trace is still running")
	assert_true(c.panel.apply_button().disabled)
	assert_true(await _await_until(func() -> bool: return not c.is_busy()))
	assert_false(c.panel.apply_button().disabled)
	assert_true(c.panel.preview.has_art())


func test_a_knob_moved_mid_job_is_followed_by_a_fresh_job() -> void:
	var img := _image()
	img.fill_rect(Rect2i(10, 10, 8, 8), Color("28a028"))
	img.fill_rect(Rect2i(44, 44, 8, 8), Color("e0c020"))  # four colours: the default 12 keeps them all
	var c := _controller()
	c.open_image(img, 16)
	c.panel._colors_slider.value = 2.0  # the first job's result (four colours) is now stale
	assert_true(await _await_until(func() -> bool: return not c.is_busy()))
	var report: Dictionary = (c._result["plan"] as Dictionary)["report"]
	assert_eq(report["colors"], 2)


func test_apply_hands_the_tree_up_once_and_closes() -> void:
	var c := _controller()
	var landed: Array = []
	c.apply_requested.connect(func(tree: SvgTree, px: int) -> void: landed.append([tree, px]))
	c.open_image(_image(), 16)
	assert_true(await _await_until(func() -> bool: return not c.is_busy()))
	c.apply()
	c.apply()  # closed: a second call is a no-op
	assert_size(landed, 1)
	assert_eq(landed[0][1], 16)
	assert_false(c.is_open())


func test_cancel_closes_without_emitting() -> void:
	var c := _controller()
	var landed: Array = []
	c.apply_requested.connect(func(_t: SvgTree, _px: int) -> void: landed.append(true))
	c.open_image(_image(), 16)
	c.cancel()
	assert_false(c.is_open())
	assert_empty(landed)


func test_apply_stays_off_for_a_refused_trace() -> void:
	var c := _controller()
	var said: Array[String] = []
	c.status_message.connect(func(text: String) -> void: said.append(text))
	c.open_image(_blank(), 16)
	assert_true(await _await_until(func() -> bool: return not c.is_busy()))
	assert_true(c.panel.apply_button().disabled)
	assert_size(said, 1)
	c.apply()
	assert_true(c.is_open(), "nothing to create: the page stays")


func test_the_knobs_persist_between_opens() -> void:
	var c := _controller()
	c.open_image(_image(), 16)
	c.panel._colors_slider.value = 5.0
	c.panel._smooth_slider.value = 1.25
	c.panel._detail_slider.value = 9.0
	c.panel._drop_bg.button_pressed = false
	c.panel._side.select(0)
	c.cancel()
	c.open_image(_image(), 16)
	assert_eq(c.panel.colors(), 5)
	assert_eq(c.panel.smooth(), 1.25)
	assert_eq(c.panel.min_area(), 9)
	assert_false(c.panel.drop_background())
	assert_eq(c.panel.working_side(), 256)
	c.cancel()


func test_a_closed_page_ignores_a_job_that_finishes_late() -> void:
	var c := _controller()
	c.open_image(_image(), 16)
	c.cancel()
	await _await_frames(30)
	assert_false(c.is_open())
	assert_true(c._result.is_empty())


func test_the_warning_line_caps_at_two_entries() -> void:
	assert_eq(TraceImageController._warning_line([] as Array[String]), "")
	assert_eq(TraceImageController._warning_line(["a", "b"] as Array[String]), "a; b")
	assert_eq(TraceImageController._warning_line(["a", "b", "c", "d"] as Array[String]), "a; b (+2 more)")
