class_name TraceImageController
extends Node
## Trace Image (.claude/docs/RASTER_TRACE.md): a raster becomes a new grid asset. Owns the workspace that COVERS THE CANVAS
## PANEL while it is open, the image and the live trace. The shell opens it ("+ New" -> Trace Image, Ctrl+Alt+V with an image
## on the clipboard), forwards keys while it is open (`handle_key`) and lands the result (`apply_requested`); this controller
## never reaches into the document store.
##
## An image comes from the clipboard (`paste_clipboard`), a file dialog (`open_file_dialog`) or a file dropped on the window.
## One job at a time on a `WorkerThreadPool` task, polled in `_process` (RecycleBinPreview's pattern): quantize ->
## `RasterTrace.plan` -> `SvgGridPipeline.run` -> `FlatArt.from_doc`, every step pure, so a knob dragged mid-job just marks
## the result stale and the next job starts the moment this one lands. The quantizer's `Prepared` (the slow, knob-free
## part) is cached per working size for the life of the open image.

## Emitted before the workspace shows: the shell closes the dock pages and any armed canvas pick.
signal opening
signal status_message(text: String)
## A refusal or failure: same channel as status_message, drawn in the warning colour and held longer.
signal status_refusal(text: String)
## Accept: the traced tree and the px/cell it was built at; the shell stores it as the `<base>_svg` source and opens
## its grid conversion (`ShellSvgImport.land_as_grid`).
signal apply_requested(tree: SvgTree, px_per_cell: int)

const IMAGE_EXTENSIONS: PackedStringArray = ["png", "jpg", "jpeg", "webp", "bmp", "tga"]

var workspace: TraceWorkspace

var _image: Image = null
var _px_per_cell: int = SettingsKeys.DEFAULT_PX_PER_CELL
var _image_gen: int = 0  ## bumped per loaded image: a job of an earlier image never feeds `_prepared`
var _prepared: Dictionary[int, RasterQuantize.Prepared] = {}
var _result: Dictionary = {}  ## the last landed job's output (`run_job`), valid for `_result_stamp`
var _result_stamp: int = -1
var _stamp: int = 0  ## bumped by every knob change / image / close: a result is current only at the live stamp
var _task: int = -1
var _task_stamp: int = -1
var _out: Array[Dictionary] = []
var _dialog: FileDialog


func _init() -> void:
	set_process(false)


## `host` is the stack the workspace covers (the canvas panel): it fills it and hides until `open`.
func attach_ui(host: Control) -> void:
	workspace = TraceWorkspace.new()
	workspace.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	workspace.visible = false
	workspace.params_changed.connect(on_params_changed)
	workspace.accept_requested.connect(apply)
	workspace.cancel_requested.connect(cancel)
	workspace.paste_requested.connect(paste_clipboard)
	workspace.open_requested.connect(open_file_dialog)
	host.add_child(workspace)
	_dialog = FileDialog.new()
	_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_dialog.title = "Open image to trace"
	_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp, *.bmp, *.tga ; Images"])
	_dialog.use_native_dialog = false
	_dialog.size = Vector2i(900, 600)
	_dialog.file_selected.connect(load_path)
	add_child(_dialog)


func _exit_tree() -> void:
	_join()


func is_open() -> bool:
	return workspace != null and workspace.visible


func has_image() -> bool:
	return _image != null


## True while a job runs or the shown result is for older knobs -- Accept waits for it.
func is_busy() -> bool:
	return _task != -1 or _result_stamp != _stamp


# --- Open / close ---------------------------------------------------------------------------------------------

## Shows the workspace (empty until an image arrives). Already open: only the cell size is refreshed.
func open(px_per_cell: int) -> void:
	_px_per_cell = px_per_cell
	if is_open():
		return
	opening.emit()
	_seed_knobs()
	workspace.set_source(null, "")
	workspace.set_art(null)
	workspace.visible = true
	workspace.grab_focus()
	_connect_drops(true)
	DebugLog.line("[trace] open px/cell=%d" % px_per_cell)


## `open` plus the clipboard image when there is one; an empty workspace (its paste / open / drop prompt) when not.
func open_with_clipboard(px_per_cell: int) -> void:
	open(px_per_cell)
	if not paste_clipboard() and _image == null:
		status_refusal.emit("Trace Image: paste an image (Ctrl+V), drop a file or open one")


## `open` + `set_image` (the headless seam: nothing reads the OS clipboard).
func open_image(img: Image, px_per_cell: int, origin: String = "clipboard") -> void:
	open(px_per_cell)
	set_image(img, origin)


## Hides the workspace and drops the image. A running job finishes unseen (its stamp is stale) and is joined on exit.
func close() -> void:
	if not is_open():
		return
	_save_knobs()
	workspace.visible = false
	_connect_drops(false)
	_image = null
	_prepared.clear()
	_result = {}
	_stamp += 1
	workspace.set_source(null, "")
	workspace.set_art(null)


func cancel() -> void:
	if not is_open():
		return
	close()
	DebugLog.line("[trace] cancel")


## Hands the finished trace upward and closes. A no-op while a job is running or the trace is empty -- the workspace keeps
## Accept disabled in both cases, so this is the headless / Enter-key guard.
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


## Every key while the workspace is open (the shell forwards them and swallows the rest). True = consumed.
func handle_key(k: InputEventKey) -> bool:
	if not is_open():
		return false
	var plain: bool = not (k.ctrl_pressed or k.alt_pressed or k.meta_pressed or k.shift_pressed)
	match k.keycode:
		KEY_ESCAPE:
			cancel()
		KEY_ENTER, KEY_KP_ENTER:
			apply()
		KEY_V:
			if k.is_command_or_control_pressed():
				paste_clipboard()
		KEY_F:
			if plain:
				workspace.fit_view()
		KEY_1, KEY_2, KEY_3, KEY_4:
			if plain:
				workspace.set_view_mode(k.keycode - KEY_1)
	return true


# --- Image sources --------------------------------------------------------------------------------------------

## The OS clipboard's image, if any. True when one was loaded.
func paste_clipboard() -> bool:
	if not is_open():
		return false
	if not DisplayServer.clipboard_has_image():
		DebugLog.line("[trace] paste: no image on the clipboard")
		status_refusal.emit("Trace Image: the clipboard holds no image")
		return false
	var img: Image = DisplayServer.clipboard_get_image()
	if img == null or img.is_empty():
		DebugLog.line("[trace] paste: clipboard image unreadable")
		status_refusal.emit("Trace Image: the clipboard image could not be read")
		return false
	set_image(img, "clipboard")
	return true


func open_file_dialog() -> void:
	if _dialog == null:
		return
	_dialog.current_dir = Settings.get_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_IMAGE_DIR, "")
	_dialog.popup_centered()


## An image file off disk. True when it loaded; a refusal reaches the status line.
func load_path(path: String) -> bool:
	if not IMAGE_EXTENSIONS.has(path.get_extension().to_lower()):
		DebugLog.line("[trace] file refused (not an image): %s" % path.get_file())
		status_refusal.emit("Trace Image: %s is not a PNG, JPG, WebP, BMP or TGA image" % path.get_file())
		return false
	var img := Image.new()
	if img.load(path) != OK or img.is_empty():
		DebugLog.line("[trace] file FAILED to load: %s" % path.get_file())
		status_refusal.emit("Trace Image: could not read %s" % path.get_file())
		return false
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_IMAGE_DIR, path.get_base_dir())
	if not is_open():
		open(_px_per_cell)
	set_image(img, path.get_file())
	return true


## Makes `img` the picture being traced (a fresh trace starts at once). `origin` labels it in the top bar.
func set_image(img: Image, origin: String) -> void:
	_image = img
	_image_gen += 1
	_prepared.clear()
	_result = {}
	_result_stamp = -1
	workspace.set_source(img, origin)
	workspace.set_art(null)
	DebugLog.line("[trace] image %dx%d from %s" % [img.get_width(), img.get_height(), origin])
	_changed()


func _connect_drops(on: bool) -> void:
	var win: Window = get_window()
	if win == null:
		return
	if on and not win.files_dropped.is_connected(_on_files_dropped):
		win.files_dropped.connect(_on_files_dropped)
	elif not on and win.files_dropped.is_connected(_on_files_dropped):
		win.files_dropped.disconnect(_on_files_dropped)


func _on_files_dropped(files: PackedStringArray) -> void:
	for f in files:
		if IMAGE_EXTENSIONS.has(f.get_extension().to_lower()):
			load_path(f)
			return
	if not files.is_empty():
		load_path(files[0])  # refused with a message naming it


func on_params_changed() -> void:
	if _image == null:
		return
	_changed()
	DebugLog.verbose_line("[trace] params colors=%d smooth=%s min=%d bg=%s side=%d" % [
		workspace.colors(), DebugLog.num(workspace.smooth()), workspace.min_area(), workspace.drop_background(),
		workspace.working_side()])


# --- Jobs -----------------------------------------------------------------------------------------------------

func _changed() -> void:
	_stamp += 1
	workspace.set_busy(true)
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
		"image": _image, "side": workspace.working_side(), "prep": _prepared.get(workspace.working_side()),
		"colors": workspace.colors(), "smooth": workspace.smooth(), "min_area": workspace.min_area(),
		"drop_bg": workspace.drop_background(), "px": _px_per_cell, "gen": _image_gen,
	}


func _process(_delta: float) -> void:
	if _task == -1 or not WorkerThreadPool.is_task_completed(_task):
		return
	_join()
	_land()
	if not is_open() or _image == null:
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
	if _task_stamp != _stamp or not is_open() or _image == null:
		return  # stale: the knobs moved on (or the workspace closed); `_process` starts the current job
	_result = res
	_result_stamp = _task_stamp
	_show(res)


func _show(res: Dictionary) -> void:
	var plan: Dictionary = res["plan"]
	var warnings: Array[String] = res["warnings"]
	var report: Dictionary = plan["report"]
	var refusal: String = plan["refusal"]
	workspace.set_art(res["art"], report.get("content", Rect2()))
	workspace.set_busy(false)
	workspace.set_report(plan, _warning_line(warnings))
	if refusal.is_empty():
		DebugLog.line("[trace] plan colors=%d shapes=%d rings=%d anchors=%d faces=%d ms=%d" % [
			int(report["colors"]), int(report["shapes"]), int(report["rings"]), int(report["anchors"]),
			int(res["faces"]), int(res["ms"])])
	else:
		DebugLog.line("[trace] refused %s" % refusal)
		status_refusal.emit("Trace Image: " + refusal)


## The pure job a worker (or a test, via `compute_now`) runs. Touches no node and no autoload.
## {"prep", "side", "gen", "plan" (RasterTrace.plan, `tree` nulled and `refusal` set when the grid cannot hold it),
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
	return {"prep": prep, "side": side, "gen": int(job.get("gen", 0)), "plan": plan, "art": art,
		"warnings": warnings, "faces": faces, "ms": Time.get_ticks_msec() - t0}


## Test seam: runs the current knobs' job on the calling thread and lands it, as the worker would have.
func compute_now() -> void:
	_join()
	_task_stamp = _stamp
	_out = [run_job(_job())]
	_land()


# --- Settings -------------------------------------------------------------------------------------------------

func _seed_knobs() -> void:
	var s := SettingsKeys.SECTION_UI
	workspace.seed_knobs(
		Settings.get_int(s, SettingsKeys.UI_TRACE_COLORS, SettingsKeys.DEFAULT_TRACE_COLORS),
		float(Settings.get_int(s, SettingsKeys.UI_TRACE_SMOOTH_MILLI, SettingsKeys.DEFAULT_TRACE_SMOOTH_MILLI)) / 1000.0,
		Settings.get_int(s, SettingsKeys.UI_TRACE_MIN_AREA, SettingsKeys.DEFAULT_TRACE_MIN_AREA),
		Settings.get_bool(s, SettingsKeys.UI_TRACE_DROP_BG, true),
		Settings.get_int(s, SettingsKeys.UI_TRACE_SIDE, SettingsKeys.DEFAULT_TRACE_SIDE))


func _save_knobs() -> void:
	var s := SettingsKeys.SECTION_UI
	Settings.set_int(s, SettingsKeys.UI_TRACE_COLORS, workspace.colors())
	Settings.set_int(s, SettingsKeys.UI_TRACE_SMOOTH_MILLI, roundi(workspace.smooth() * 1000.0))
	Settings.set_int(s, SettingsKeys.UI_TRACE_MIN_AREA, workspace.min_area())
	Settings.set_bool(s, SettingsKeys.UI_TRACE_DROP_BG, workspace.drop_background())
	Settings.set_int(s, SettingsKeys.UI_TRACE_SIDE, workspace.working_side())


## What the grid conversion dropped, as one short line for the workspace ("" = nothing).
static func _warning_line(warnings: Array[String]) -> String:
	if warnings.is_empty():
		return ""
	var shown: Array[String] = warnings.slice(0, 2)
	var extra: int = warnings.size() - shown.size()
	return "; ".join(shown) + ("" if extra <= 0 else " (+%d more)" % extra)
