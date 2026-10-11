class_name TraceImageController
extends Node
## Trace Image (.claude/docs/RASTER_TRACE.md): a raster off the OS clipboard becomes a new grid asset. Owns the dock
## page, the pasted image and the live trace. The shell hands the image in (`open_image`) and lands the result
## (`apply_requested`); this controller never reaches into the document store.
##
## One job at a time on a `WorkerThreadPool` task, polled in `_process` (RecycleBinPreview's pattern): quantize ->
## `RasterTrace.plan` -> `SvgGridPipeline.run` -> `FlatArt.from_doc`, every step pure, so a knob dragged mid-job just marks
## the result stale and the next job starts the moment this one lands. The quantizer's `Prepared` (the slow, knob-free
## part) is cached per working size for the life of the open image.

signal page_opening(panel: Control)  ## the dock holds one page: the shell closes the sibling op pages
signal status_message(text: String)
## Apply: the traced tree and the px/cell it was built at; the shell stores it as the `<base>_svg` source and opens
## its grid conversion (`editor_shell._land_svg_as_grid`).
signal apply_requested(tree: SvgTree, px_per_cell: int)

var panel: TraceImagePanel

var _image: Image = null
var _px_per_cell: int = SettingsKeys.DEFAULT_PX_PER_CELL
var _image_gen: int = 0  ## bumped per opened image: a job of an earlier image never feeds `_prepared`
var _prepared: Dictionary[int, RasterQuantize.Prepared] = {}
var _result: Dictionary = {}  ## the last landed job's output (`run_job`), valid for `_result_stamp`
var _result_stamp: int = -1
var _stamp: int = 0  ## bumped by every knob change / open / close: a result is current only at the live stamp
var _task: int = -1
var _task_stamp: int = -1
var _out: Array[Dictionary] = []


func _init() -> void:
	set_process(false)


func attach_ui(dock: ContextDock) -> void:
	panel = TraceImagePanel.new()
	panel.params_changed.connect(on_params_changed)
	panel.apply_requested.connect(apply)
	panel.cancel_requested.connect(cancel)
	panel.close_requested.connect(cancel)
	panel.visible = false
	dock.add_page(panel)


func _exit_tree() -> void:
	_join()


func is_open() -> bool:
	return panel != null and panel.visible


## True while a job runs or the shown result is for older knobs -- Apply waits for it.
func is_busy() -> bool:
	return _task != -1 or _result_stamp != _stamp


## Opens the page on `img` (a pasted clipboard image) and starts the first trace.
func open_image(img: Image, px_per_cell: int) -> void:
	_image = img
	_image_gen += 1
	_px_per_cell = px_per_cell
	_prepared.clear()
	_result = {}
	_result_stamp = -1
	page_opening.emit(panel)
	panel.visible = true
	_seed_knobs()
	panel.set_source_size(img.get_width(), img.get_height())
	panel.preview.set_source(img)
	panel.preview.set_art(null)
	panel.set_report({})
	_changed()
	DebugLog.line("[trace] open %dx%d px/cell=%d" % [img.get_width(), img.get_height(), px_per_cell])


## Hides the page and drops the image. A running job finishes unseen (its stamp is stale) and is joined on exit.
func close() -> void:
	if panel == null or not panel.visible:
		return
	_save_knobs()
	panel.visible = false
	_image = null
	_prepared.clear()
	_result = {}
	_stamp += 1


func cancel() -> void:
	if not is_open():
		return
	close()
	DebugLog.line("[trace] cancel")


func on_params_changed() -> void:
	_changed()
	DebugLog.verbose_line("[trace] params colors=%d smooth=%s min=%d bg=%s side=%d" % [
		panel.colors(), DebugLog.num(panel.smooth()), panel.min_area(), panel.drop_background(), panel.working_side()])


## Hands the finished trace upward and closes. A no-op while a job is running or the trace is empty -- the page keeps
## Apply disabled in both cases, so this is the headless guard.
func apply() -> void:
	if not is_open() or is_busy():
		return
	var plan: Dictionary = _result.get("plan", {})
	var tree: SvgTree = plan.get("tree")
	if tree == null:
		return
	var report: Dictionary = plan["report"]
	var px: int = _px_per_cell
	DebugLog.line("[trace] apply colors=%d shapes=%d rings=%d anchors=%d faces=%d" % [
		int(report["colors"]), int(report["shapes"]), int(report["rings"]), int(report["anchors"]),
		int(_result.get("faces", 0))])
	close()
	apply_requested.emit(tree, px)


# --- Jobs -----------------------------------------------------------------------------------------------------

func _changed() -> void:
	_stamp += 1
	panel.preview.set_busy(true)
	panel.set_apply_enabled(false)
	_start_job()


func _start_job() -> void:
	if _task != -1 or _image == null or not is_open():
		return  # one at a time: `_process` starts the next once the running one lands
	var job := _job()
	_task_stamp = _stamp
	var out: Array[Dictionary] = []
	_out = out
	_task = WorkerThreadPool.add_task(func() -> void: out.append(run_job(job)))
	set_process(true)


func _job() -> Dictionary:
	return {
		"image": _image, "side": panel.working_side(), "prep": _prepared.get(panel.working_side()),
		"colors": panel.colors(), "smooth": panel.smooth(), "min_area": panel.min_area(),
		"drop_bg": panel.drop_background(), "px": _px_per_cell, "gen": _image_gen,
	}


func _process(_delta: float) -> void:
	if _task == -1 or not WorkerThreadPool.is_task_completed(_task):
		return
	_join()
	_land()
	if not is_open():
		set_process(false)
		return
	if _result_stamp != _stamp:
		_start_job()  # a knob moved while it ran
	else:
		set_process(false)


func _join() -> void:
	if _task == -1:
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1


func _land() -> void:
	if _out.is_empty() or _task_stamp < 0:
		return
	var res: Dictionary = _out[0]
	_out = []
	var prep: RasterQuantize.Prepared = res["prep"]
	if prep != null and int(res["gen"]) == _image_gen and not _prepared.has(int(res["side"])):
		_prepared[int(res["side"])] = prep
	if _task_stamp != _stamp or not is_open():
		return  # stale: the knobs moved on (or the page closed); `_process` starts the current job
	_result = res
	_result_stamp = _task_stamp
	_show(res)


func _show(res: Dictionary) -> void:
	var plan: Dictionary = res["plan"]
	var warnings: Array[String] = res["warnings"]
	panel.preview.set_art(res["art"])
	panel.preview.set_busy(false)
	panel.set_report(plan, _warning_line(warnings))
	var report: Dictionary = plan["report"]
	var refusal: String = plan["refusal"]
	if refusal.is_empty():
		DebugLog.line("[trace] plan colors=%d shapes=%d rings=%d anchors=%d faces=%d ms=%d" % [
			int(report["colors"]), int(report["shapes"]), int(report["rings"]), int(report["anchors"]),
			int(res["faces"]), int(res["ms"])])
	else:
		DebugLog.line("[trace] refused %s" % refusal)
		status_message.emit("Trace Image: " + refusal)


## The pure job a worker (or a test, via `compute_now`) runs. Touches no node and no autoload.
## {"prep", "side", "plan" (RasterTrace.plan, `tree` nulled and `refusal` set when the grid cannot hold it),
##  "art" (FlatArt or null), "warnings", "faces", "ms"}.
static func run_job(job: Dictionary) -> Dictionary:
	var t0: int = Time.get_ticks_msec()
	var side: int = job["side"]
	var prep: RasterQuantize.Prepared = job["prep"]
	if prep == null:
		prep = RasterQuantize.prepare(job["image"], side)
	var opts := RasterTrace.Options.new()
	opts.colors = job["colors"]
	opts.smooth = job["smooth"]
	opts.min_area = job["min_area"]
	opts.drop_background = job["drop_bg"]
	var px: int = job["px"]
	var plan: Dictionary = RasterTrace.plan(prep, opts, px)
	var art: FlatArt = null
	var warnings: Array[String] = []
	var faces: int = 0
	var tree: SvgTree = plan["tree"]
	if tree != null:
		var piped: Dictionary = SvgGridPipeline.run(RasterTrace.as_svg_asset(tree, px))
		var grid: AssetDocument = piped["doc"]
		warnings = piped["warnings"]
		if grid == null or grid.faces.ids().is_empty():
			plan["tree"] = null
			plan["refusal"] = "the grid cannot hold this trace"
		else:
			art = FlatArt.from_doc(grid)
			faces = grid.faces.ids().size()
	return {"prep": prep, "side": side, "gen": int(job.get("gen", 0)), "plan": plan, "art": art, "warnings": warnings, "faces": faces,
		"ms": Time.get_ticks_msec() - t0}


## Test seam: runs the current knobs' job on the calling thread and lands it, as the worker would have.
func compute_now() -> void:
	_join()
	_task_stamp = _stamp
	_out = [run_job(_job())]
	_land()


# --- Settings -------------------------------------------------------------------------------------------------

func _seed_knobs() -> void:
	var s := SettingsKeys.SECTION_UI
	panel.seed_knobs(
		Settings.get_int(s, SettingsKeys.UI_TRACE_COLORS, SettingsKeys.DEFAULT_TRACE_COLORS),
		float(Settings.get_int(s, SettingsKeys.UI_TRACE_SMOOTH_MILLI, SettingsKeys.DEFAULT_TRACE_SMOOTH_MILLI)) / 1000.0,
		Settings.get_int(s, SettingsKeys.UI_TRACE_MIN_AREA, SettingsKeys.DEFAULT_TRACE_MIN_AREA),
		Settings.get_bool(s, SettingsKeys.UI_TRACE_DROP_BG, true),
		Settings.get_int(s, SettingsKeys.UI_TRACE_SIDE, SettingsKeys.DEFAULT_TRACE_SIDE))


func _save_knobs() -> void:
	var s := SettingsKeys.SECTION_UI
	Settings.set_int(s, SettingsKeys.UI_TRACE_COLORS, panel.colors())
	Settings.set_int(s, SettingsKeys.UI_TRACE_SMOOTH_MILLI, roundi(panel.smooth() * 1000.0))
	Settings.set_int(s, SettingsKeys.UI_TRACE_MIN_AREA, panel.min_area())
	Settings.set_bool(s, SettingsKeys.UI_TRACE_DROP_BG, panel.drop_background())
	Settings.set_int(s, SettingsKeys.UI_TRACE_SIDE, panel.working_side())


## What the grid conversion dropped, as one short line for the page ("" = nothing).
static func _warning_line(warnings: Array[String]) -> String:
	if warnings.is_empty():
		return ""
	var shown: Array[String] = warnings.slice(0, 2)
	var extra: int = warnings.size() - shown.size()
	return "; ".join(shown) + ("" if extra <= 0 else " (+%d more)" % extra)
