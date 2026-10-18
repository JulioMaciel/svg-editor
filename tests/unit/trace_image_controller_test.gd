extends "res://tests/framework/node_test_case.gd"
## TraceImageController + TraceWorkspace (.claude/docs/RASTER_TRACE.md): the worker job, the stale-result rule, the image
## sources (clipboard seam, file, drop), the keys and the knobs' persistence. The pure tracer is `raster_trace_test.gd`; the
## shell landing and the canvas-panel cover are `editor_shell_test.gd`.

const _TMP_PNG := "user://svgedit_trace_test.png"


func after_test() -> void:
	if FileAccess.file_exists(_TMP_PNG):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_TMP_PNG))
	super.after_test()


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
	var host := Control.new()
	_mount(host)
	var c := TraceImageController.new()
	_mount(c)
	c.attach_ui(host)
	return c


func _key(code: Key, ctrl: bool = false) -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = true
	k.ctrl_pressed = ctrl
	return k


# --- The pure job -----------------------------------------------------------------------------------------------

func test_a_job_traces_a_flat_image_into_a_tree_and_a_preview() -> void:
	var res := TraceImageController.run_job(_job(_image()))
	var plan: Dictionary = res["plan"]
	assert_eq(plan["refusal"], "")
	assert_not_null(plan["tree"])
	assert_not_null(res["art"])
	assert_true((res["art"] as FlatArt).bounds().size.x > 0.0)
	assert_true(int(res["faces"]) >= 2, "one grid shape per colour")
	assert_eq((plan["report"] as Dictionary)["colors"], 2)


func test_a_job_reports_where_the_art_sits_over_the_source() -> void:
	var report: Dictionary = (TraceImageController.run_job(_job(_image()))["plan"] as Dictionary)["report"]
	var content: Rect2 = report["content"]
	assert_true(absf(content.position.x - 8.0) < 1.0 and absf(content.position.y - 8.0) < 1.0, str(content))
	assert_true(absf(content.size.x - 48.0) < 1.0 and absf(content.size.y - 48.0) < 1.0, str(content))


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


# --- Opening ----------------------------------------------------------------------------------------------------

func test_open_shows_an_empty_workspace_and_announces_itself() -> void:
	var c := _controller()
	var opened: Array = []
	c.opening.connect(func() -> void: opened.append(true))
	c.open(16)
	assert_true(c.is_open())
	assert_false(c.has_image())
	assert_true(c.workspace.empty_state_visible())
	assert_false(c.workspace.is_accept_enabled())
	assert_size(opened, 1)
	c.open(16)
	assert_size(opened, 1, "already open: no second announcement")


func test_an_image_replaces_the_empty_state_and_traces() -> void:
	var c := _controller()
	c.open_image(_image(), 16)
	assert_true(c.has_image())
	assert_false(c.workspace.empty_state_visible())
	assert_true(c.is_busy(), "the first trace is still running")
	assert_false(c.workspace.is_accept_enabled())
	assert_true(await _await_until(func() -> bool: return not c.is_busy()))
	assert_true(c.workspace.is_accept_enabled())
	assert_true(c.workspace.view.has_art())
	assert_eq(c.workspace.swatch_count(), 2)


func test_a_second_image_restarts_the_trace_over_the_first() -> void:
	var c := _controller()
	c.open_image(_image(), 16)
	assert_true(await _await_until(func() -> bool: return not c.is_busy()))
	c.set_image(_blank(), "test")
	assert_true(c.is_busy())
	assert_true(await _await_until(func() -> bool: return not c.is_busy()))
	assert_false(c.workspace.is_accept_enabled(), "the blank image is refused")
	assert_ne(c.workspace.refusal_text(), "")


func test_the_clipboard_without_an_image_leaves_the_empty_state_and_says_so() -> void:
	var c := _controller()
	var said: Array[String] = []
	c.status_message.connect(func(text: String) -> void: said.append(text))
	c.status_refusal.connect(func(text: String) -> void: said.append(text))
	c.open_with_clipboard(16)
	assert_true(c.is_open())
	assert_false(c.has_image())
	assert_false(said.is_empty())
	assert_false(c.paste_clipboard() and not DisplayServer.clipboard_has_image())


func test_a_file_loads_into_the_workspace_even_while_closed() -> void:
	_image().save_png(_TMP_PNG)
	var c := _controller()
	assert_true(c.load_path(_TMP_PNG))
	assert_true(c.is_open())
	assert_true(c.has_image())


func test_a_non_image_or_unreadable_file_is_refused_with_a_message() -> void:
	var c := _controller()
	var said: Array[String] = []
	c.status_message.connect(func(text: String) -> void: said.append(text))
	c.status_refusal.connect(func(text: String) -> void: said.append(text))
	assert_false(c.load_path("user://not_an_image.svg"))
	assert_false(c.load_path("user://svgedit_missing_image.png"))
	assert_size(said, 2)
	assert_false(c.is_open(), "a refused file opens nothing")


func test_a_dropped_image_file_is_taken_and_others_ignored() -> void:
	_image().save_png(_TMP_PNG)
	var c := _controller()
	c.open(16)
	c._on_files_dropped(PackedStringArray(["user://readme.txt", _TMP_PNG]))
	assert_true(c.has_image())


# --- Stale results and knobs ------------------------------------------------------------------------------------

func test_a_knob_moved_mid_job_is_followed_by_a_fresh_job() -> void:
	var img := _image()
	img.fill_rect(Rect2i(10, 10, 8, 8), Color("28a028"))
	img.fill_rect(Rect2i(44, 44, 8, 8), Color("e0c020"))  # four colours: the default 12 keeps them all
	var c := _controller()
	c.open_image(img, 16)
	c.workspace._colors_slider.value = 2.0  # the first job's result (four colours) is now stale
	assert_true(await _await_until(func() -> bool: return not c.is_busy()))
	var report: Dictionary = (c._result["plan"] as Dictionary)["report"]
	assert_eq(report["colors"], 2)


func test_the_knobs_persist_between_opens() -> void:
	var c := _controller()
	c.open_image(_image(), 16)
	c.workspace._colors_slider.value = 5.0
	c.workspace._smooth_slider.value = 1.25
	c.workspace._speck_slider.value = 9.0
	c.workspace._drop_bg.button_pressed = false
	c.workspace._side.select(0)
	c.cancel()
	c.open_image(_image(), 16)
	assert_eq(c.workspace.colors(), 5)
	assert_eq(c.workspace.smooth(), 1.25)
	assert_eq(c.workspace.min_area(), 9)
	assert_false(c.workspace.drop_background())
	assert_eq(c.workspace.working_side(), 256)
	c.cancel()


func test_a_closed_workspace_ignores_a_job_that_finishes_late() -> void:
	var c := _controller()
	c.open_image(_image(), 16)
	c.cancel()
	await _await_frames(30)
	assert_false(c.is_open())
	assert_true(c._result.is_empty())


# --- Accept / cancel / keys --------------------------------------------------------------------------------------

func test_accept_hands_the_tree_up_once_and_closes() -> void:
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


func test_the_accept_button_is_the_apply() -> void:
	var c := _controller()
	var landed: Array = []
	c.apply_requested.connect(func(_t: SvgTree, _px: int) -> void: landed.append(true))
	c.open_image(_image(), 16)
	assert_true(await _await_until(func() -> bool: return not c.is_busy()))
	c.workspace.accept_button().pressed.emit()
	assert_size(landed, 1)


func test_cancel_closes_without_emitting() -> void:
	var c := _controller()
	var landed: Array = []
	c.apply_requested.connect(func(_t: SvgTree, _px: int) -> void: landed.append(true))
	c.open_image(_image(), 16)
	c.cancel()
	assert_false(c.is_open())
	assert_false(c.has_image())
	assert_empty(landed)


func test_accept_stays_off_for_a_refused_trace() -> void:
	var c := _controller()
	var said: Array[String] = []
	c.status_message.connect(func(text: String) -> void: said.append(text))
	c.status_refusal.connect(func(text: String) -> void: said.append(text))
	c.open_image(_blank(), 16)
	assert_true(await _await_until(func() -> bool: return not c.is_busy()))
	assert_false(c.workspace.is_accept_enabled())
	assert_size(said, 1)
	c.apply()
	assert_true(c.is_open(), "nothing to create: the workspace stays")


func test_accept_is_a_no_op_while_the_trace_is_stale() -> void:
	var c := _controller()
	c.open_image(_image(), 16)
	c.compute_now()
	assert_false(c.is_busy())
	c.on_params_changed()
	assert_true(c.is_busy())
	c.apply()
	assert_true(c.is_open())


func test_escape_cancels_and_enter_accepts() -> void:
	var c := _controller()
	var landed: Array = []
	c.apply_requested.connect(func(_t: SvgTree, _px: int) -> void: landed.append(true))
	c.open_image(_image(), 16)
	c.compute_now()
	assert_true(c.handle_key(_key(KEY_ENTER)))
	assert_size(landed, 1)
	c.open_image(_image(), 16)
	assert_true(c.handle_key(_key(KEY_ESCAPE)))
	assert_false(c.is_open())
	assert_size(landed, 1)


func test_the_view_keys_switch_modes_and_every_other_key_is_swallowed() -> void:
	var c := _controller()
	c.open_image(_image(), 16)
	assert_true(c.handle_key(_key(KEY_3)))
	assert_eq(c.workspace.view.mode(), TraceView.Mode.ORIGINAL)
	assert_true(c.handle_key(_key(KEY_2)))
	assert_eq(c.workspace.view.mode(), TraceView.Mode.SLIDER)
	assert_true(c.handle_key(_key(KEY_Z, true)), "undo and friends never reach the canvas behind the workspace")
	assert_true(c.is_open())
	c.cancel()
	assert_false(c.handle_key(_key(KEY_3)), "closed: not ours")


# --- Misc -------------------------------------------------------------------------------------------------------

func test_the_warning_line_caps_at_two_entries() -> void:
	assert_eq(TraceImageController._warning_line([] as Array[String]), "")
	assert_eq(TraceImageController._warning_line(["a", "b"] as Array[String]), "a; b")
	assert_eq(TraceImageController._warning_line(["a", "b", "c", "d"] as Array[String]), "a; b (+2 more)")
