extends Node
## Frame-level perf bench against the REAL mounted EditorShell -- the whole-app companion to
## tools/bench_draw.gd (face tessellation only) and tools/bench_drag.gd (model half of a drag). Where
## those time one function, this times what a user actually waits for: a wheel notch, a pan step, a
## Shape-mode Shift+click, a Layers-panel Ctrl+click, a whole-asset box select -- every handler,
## deferred Layers panel refresh and canvas redraw each one triggers, measured as the extra wall time
## of the frames it takes over an idle frame. Headless, so GPU cost is not in it.
##
## Runs on a COPY of the real store (user://bench_ui/) under a throwaway Settings config, so the
## real library and user://settings.cfg are never touched.
##   tools\bench_ui.ps1                       # default assets
##   tools\bench_ui.ps1 maga4_copy_grid human # these assets

const DIR := "user://bench_ui"
const STORE_COPY := DIR + "/library.svgartdb"
const CONFIG := DIR + "/settings.cfg"
const DEFAULT_KEYS: Array[String] = ["maga4_copy_grid", "maga_cc", "human"]
const REPS := 30

var _shell: EditorShell


func _ready() -> void:
	# Headless can't draw, so every frame otherwise sleeps out the low-processor budget (6.9 ms),
	# which silently absorbs any cost under it.
	DebugLog.sandbox("user://bench_logs")
	OS.low_processor_usage_mode_sleep_usec = 0
	get_window().size = Vector2i(2560, 1440)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Mean usec of `op` plus the `settle` frames it needs to land, minus an idle frame's cost.
func _time(op: Callable, settle: int = 2, reps: int = REPS) -> Dictionary:
	var worst := 0
	var total := 0
	for i in reps:
		var t0 := Time.get_ticks_usec()
		op.call(i)
		await _frames(settle)
		var dt := Time.get_ticks_usec() - t0
		total += dt
		worst = maxi(worst, dt)
	return {"mean": float(total) / reps, "worst": float(worst)}


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	DirAccess.copy_absolute(ProjectSettings.globalize_path(SettingsKeys.DEFAULT_STORE_PATH),
		ProjectSettings.globalize_path(STORE_COPY))
	Settings.use_config_for_test(CONFIG)
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_STORE_PATH, STORE_COPY)
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, "")
	Settings.set_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, false)
	_shell = EditorShell.new()
	add_child(_shell)
	await _frames(5)
	DebugLog.set_enabled(false)
	var keys: Array[String] = []
	for a in OS.get_cmdline_user_args():
		keys.append(a)
	if keys.is_empty():
		keys = DEFAULT_KEYS
	for key in keys:
		await _bench_asset(key)
	get_tree().quit(0)


func _bench_asset(key: String) -> void:
	_shell._do_open(key)
	await _frames(4)
	var doc := _shell._doc
	if doc == null or _shell._current_key != key:
		print("%s: failed to open" % key)
		return
	var canvas := _shell._canvas
	var center := canvas.size * 0.5
	var idle := await _time(func(_i: int) -> void: pass)
	var base: float = idle["mean"]
	print("\n%s  (%d faces, %d edges, %d vertices, canvas %s, idle frame pair %.0f us)" % [
		key, doc.faces.size(), doc.edges.size(), doc.vertices.size(), canvas.size, base])

	var still := await _time(func(_i: int) -> void: canvas.queue_redraw())
	# One notch in/out alternating: re-projection only (the quantized sample unit rarely changes).
	var notch := await _time(func(i: int) -> void: canvas.zoom_at(center, 1.1 if i % 2 == 0 else 1.0 / 1.1))
	# A sweep in and back out: crosses power-of-two sample units, which re-tessellates.
	var sweep := await _time(func(i: int) -> void: canvas.zoom_at(center, 1.1 if i < REPS / 2 else 1.0 / 1.1))
	# A middle-drag step, through the same motion handler a real drag uses.
	canvas.input.panning = true
	var pan := await _time(func(i: int) -> void:
		var ev := InputEventMouseMotion.new()
		ev.position = center
		ev.relative = Vector2(7.0, 3.0) * (1.0 if i % 2 == 0 else -1.0)
		canvas.input.motion(ev))
	canvas.input.panning = false
	_row("redraw (still)", still, base)
	_row("zoom notch", notch, base)
	_row("zoom sweep", sweep, base)
	_row("pan step", pan, base)

	# Shape mode, Shift+click one more shape per rep (EditTool's own press path, minus the pick).
	_shell._router.on_toolbar(ToolBar.Btn.SHAPE)
	_shell._selection.clear()
	await _frames(3)
	var seeds := _shape_seeds(doc)
	var tool := _shell._tools.edit_tool()
	var n := mini(REPS, seeds.size())
	var click := await _time(func(i: int) -> void:
		tool._select_target(SelectionModel.Kind.FACE, seeds[i], true)
		tool._begin_move_from_selection()
		tool.on_released(Vector2i.ZERO), 2, n)
	_row("shape shift+click (%d)" % n, click, base)
	if OS.get_environment("BENCH_UI_BREAKDOWN") != "":
		await _breakdown(seeds, tool)
	var sel_count := _shell._selection.count()
	var zoom_sel := await _time(func(i: int) -> void: canvas.zoom_at(center, 1.1 if i % 2 == 0 else 1.0 / 1.1))
	_row("zoom notch, %d sel" % sel_count, zoom_sel, base)
	var hover_sel := await _time(func(i: int) -> void: canvas.highlights.set_hover(SelectionModel.Kind.FACE, seeds[i % seeds.size()]))
	_row("hover change, %d sel" % sel_count, hover_sel, base)

	# Vertex mode: every vertex handle is overlay, so hover and zoom repaint all of them.
	_shell._selection.clear()
	_shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	canvas.set_pref_vertices(true)
	await _frames(3)
	var vhover := await _time(func(i: int) -> void: canvas.highlights.set_hover(SelectionModel.Kind.FACE, seeds[i % seeds.size()]))
	_row("vertex mode hover", vhover, base)
	var vzoom := await _time(func(i: int) -> void: canvas.zoom_at(center, 1.1 if i % 2 == 0 else 1.0 / 1.1))
	_row("vertex mode zoom notch", vzoom, base)
	_shell._router.on_toolbar(ToolBar.Btn.SHAPE)

	# Layers panel Ctrl+click, one more shape row per rep.
	_shell._selection.clear()
	await _frames(3)
	var layer_seeds := _layer_seed_pairs(doc)
	var m := mini(REPS, layer_seeds.size())
	var ctrl := await _time(func(i: int) -> void:
		var pair: Vector2i = layer_seeds[i]
		_shell._layers.sel.on_shape_toggle(pair.x, pair.y), 2, m)
	_row("panel ctrl+click (%d)" % m, ctrl, base)

	# Box-select every shape at once (with no Layers-panel focus narrowing what the box reaches).
	_shell._layers.sel.clear_selection()
	_shell._canvas.scope.clear_edit_focus()
	_shell._selection.clear()
	await _frames(3)
	var bounds := ExportBounds.compute(doc)
	var box := await _time(func(_i: int) -> void:
		_shell._selection.clear()
		EditMarquee.apply(tool.ctx, EditTool.Mode.SHAPE, Vector2(bounds.position) - Vector2(2, 2), Vector2(bounds.end) + Vector2(2, 2)), 2, 5)
	_row("box select all (%d)" % _shell._selection.count(), box, base)
	_shell._selection.clear()
	await _frames(3)


## Where a Shift+click's time goes, with the selection held at its current size: the click's own
## synchronous handlers, the move-arming scan, the shell's selection cascade, a Layers panel rebuild.
func _breakdown(seeds: Array[int], tool: EditTool) -> void:
	var fid := seeds[seeds.size() - 1]
	var t := {}
	var reps := 10
	for i in reps:
		var t0 := Time.get_ticks_usec()
		tool._select_target(SelectionModel.Kind.FACE, fid, true)
		var t1 := Time.get_ticks_usec()
		tool._begin_move_from_selection()
		var t2 := Time.get_ticks_usec()
		tool.on_released(Vector2i.ZERO)
		_shell._on_selection_changed()
		var t3 := Time.get_ticks_usec()
		_shell._layers_svc.refresh()
		var t4 := Time.get_ticks_usec()
		for k: String in ["select+handlers", "arm move", "shell cascade", "layers rebuild"]:
			t[k] = int(t.get(k, 0))
		t["select+handlers"] += t1 - t0
		t["arm move"] += t2 - t1
		t["shell cascade"] += t3 - t2
		t["layers rebuild"] += t4 - t3
		await _frames(2)
	var vset: Dictionary[int, bool] = {}
	for v in tool._move_vertices:
		vset[v] = true
	var parts := {
		"  gradient_faces_fully_in": func() -> void: TransformOps.gradient_faces_fully_in(_shell._doc, vset),
		"  shape instances": func() -> void: ShapeComponentOps.instances_intersecting_vertex_set(_shell._doc, tool._move_vertices),
		"  layer instances": func() -> void: ComponentOps.instances_intersecting_vertex_set(_shell._doc, tool._move_vertices),
		"  snapshot box": func() -> void: tool._align.snapshot_box(),
		"  align candidates": func() -> void: tool._align.gather(),
		"canvas highlight": func() -> void:
			_shell._canvas.highlights.key = Vector4i(-1, -1, -1, -1)
			_shell._canvas.highlights.ensure_selection(),
		"layers data only": func() -> void:
			for lid in _shell._doc.layers.order():
				TopologyQueries.layer_shapes(_shell._doc, lid),
		"layers update_selection": func() -> void:
			_shell._layers.update_selection(_shell._selection.of_kind(SelectionModel.Kind.FACE), [], [], []),
	}
	for k: String in parts:
		var t0 := Time.get_ticks_usec()
		(parts[k] as Callable).call()
		t[k] = (Time.get_ticks_usec() - t0) * reps
	for k: String in t:
		print("    %-24s %7.2f ms" % [k, float(t[k]) / reps / 1000.0])


func _row(label: String, r: Dictionary, base: float) -> void:
	print("  %-26s %9.2f ms mean  %9.2f ms worst" % [label, (r["mean"] - base) / 1000.0, (r["worst"] - base) / 1000.0])


## One visible, top-level shape seed per shape (a compound's primary), in paint order.
func _shape_seeds(doc: AssetDocument) -> Array[int]:
	var out: Array[int] = []
	for pair in _layer_seed_pairs(doc):
		out.append(pair.y)
	return out


func _layer_seed_pairs(doc: AssetDocument) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for lid in doc.layers.order():
		if not doc.layers.is_visible(lid):
			continue
		for shape in TopologyQueries.layer_shapes(doc, lid):
			var fid: int = shape["seed_id"]
			var f := doc.faces.get_face(fid)
			if f != null and not f.hidden:
				out.append(Vector2i(lid, fid))
	return out
