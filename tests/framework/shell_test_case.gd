extends "res://tests/framework/node_test_case.gd"
## Base for suites that drive a mounted EditorShell (and the controllers it builds). Points the store
## at a throwaway path -- AssetStoreIO.open() returns an empty AssetStore for a missing file and
## Autosaver never writes until something is dirty, so mounting never touches real disk -- and forces
## DebugLog off around the runner's own suite-wide setting (the shell's _ready re-enables it).

const LogCapture := preload("res://tests/framework/log_capture.gd")

## The cutter `_open_plain_subtract` picks once the panel is open -- set by `_two_subtract_doc`, -1 = none.
var _cutter_to_pick := -1


func before_test() -> void:
	super.before_test()
	_cutter_to_pick = -1
	_rmtree("user://svgedit_tmp_test")
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_STORE_PATH, "user://svgedit_tmp_test/library.svgartdb")
	Settings.set_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, false)


func after_test() -> void:
	DebugLog.set_enabled(false)
	LogCapture.stop()  # restores the live log dir -- the verbose-trail and toolbar-log tests redirect it
	super.after_test()


func _mount_shell() -> EditorShell:
	var shell: EditorShell = _mount(EditorShell.new())
	await _await_frames(3)  # settles _ready()'s post-await tail (_window_state.restore -> schedule_startup_refit)
	return shell


## A shell whose open document has been turned into an SVG one.
func _svg_shell() -> EditorShell:
	var shell: EditorShell = await _mount_shell()
	shell._doc.make_svg()
	shell._refresh_for_document()
	return shell


func _add_path(shell: EditorShell, name: String, parent: int = -1) -> int:
	var id := shell._doc.svg.add(SvgNode.Kind.PATH, parent)
	shell._doc.svg.get_node(id).name = name
	return id


## A closed square PATH with real fill geometry, for the SVG Colors shell tests -- _add_path's
## bare geometry-less nodes are enough for group/ungroup but never touch or paint anything.
func _add_square(shell: EditorShell, a: Vector2, b: Vector2, color: Color) -> int:
	var id := shell._doc.svg.add(SvgNode.Kind.PATH)
	var n := shell._doc.svg.get_node(id)
	n.fill = color
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]:
		sp.add_anchor(p)
	n.subpaths = [sp]
	return id




const _DRAWABLE_SVG := '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32"><rect width="32" height="32"/></svg>'


## Writes `contents` to a throwaway `user://` file and returns its path (for the Open SVG handler).
func _write_fixture_svg(name: String, contents: String) -> String:
	DirAccess.make_dir_recursive_absolute("user://svgedit_tmp_test")
	var path := "user://svgedit_tmp_test/%s" % name
	_write(path, contents)
	return path


## One target with a cutter overlapping it, both selected. The cutter is minted LAST on the same
## layer, so it sits in front -- the picture a front-most cutter gave, though the cutter is now PICKED:
## `_open_plain_subtract` picks it once the panel is open.
func _two_subtract_doc(shell: EditorShell) -> Dictionary:
	var layer: int = shell._doc.layers.order()[0]
	var target_fid := TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var cutter_fid := TopologyOps.add_default_shape(shell._doc, Vector2i(0, -2), 1, layer, Color.RED)
	shell._selection.select_many(SelectionModel.Kind.FACE, [target_fid, cutter_fid])
	_cutter_to_pick = cutter_fid
	return {"layer": layer, "cutter_fid": cutter_fid, "target_fid": target_fid}


## Opens plain Subtract the way its toolbar button does, then picks the fixture's cutter the way the
## panel's Pick button plus a canvas click do (when `_two_subtract_doc` named one).
func _open_plain_subtract(shell: EditorShell) -> void:
	shell._subtract.open(false)
	if _cutter_to_pick != -1:
		shell._on_canvas_face_picked(_cutter_to_pick)


## One over-anchored round shape, selected. Minted straight, which is what every grid shape is.
func _simplify_doc(shell: EditorShell, n: int = 48) -> Dictionary:
	var layer: int = shell._doc.layers.order()[0]
	var ids := PackedInt32Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		ids.append(shell._doc.vertices.add(Vector2(cos(a), sin(a)) * 10.0))
	for i in n:
		shell._doc.edges.add(ids[i], ids[(i + 1) % n], layer)
	var fid := shell._doc.faces.add(ids, layer, Color.BLUE)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	return {"layer": layer, "fid": fid}



## Enters Outline mode the way a click on the Mode bar's button does (a no-op when already in it).
func _enter_outline(shell: EditorShell) -> void:
	if not shell._outline.in_mode():
		shell._router.on_toolbar(ToolBar.Btn.OUTLINE)



## A real left click (press + release) on the canvas at `cell`, through the canvas's own input handler.
func _canvas_click(shell: Node, cell: Vector2i, button: int = MOUSE_BUTTON_LEFT) -> void:
	var at: Vector2 = shell._canvas.view_cell_to_screen(cell)
	for pressed: bool in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.button_index = button
		mb.pressed = pressed
		mb.position = at
		shell._canvas.input.button(mb)


func _shape_in(shell: EditorShell) -> int:
	var layer_id: int = shell._doc.layers.order()[0]
	return TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)


func _shell_with_line(shell: EditorShell) -> Dictionary:
	var layer_id: int = shell._doc.layers.order()[0]
	var v1 := shell._doc.vertices.add(Vector2(0, 0))
	var v2 := shell._doc.vertices.add(Vector2(4, 0))
	shell._doc.edges.add(v1, v2, layer_id)
	var lid := shell._doc.lines.add(PackedInt32Array([v1, v2]), layer_id)
	shell._doc.lines.set_outline(lid, 1.0, Color.BLUE, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT)
	return {"layer_id": layer_id, "line_id": lid, "v1": v1, "v2": v2}


## A shell with one square (face `fid`) and the log captured; `face_mode` selects it in Face mode.
func _toolbar_shell(face_mode: bool, verbose: bool = false) -> Dictionary:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	if face_mode:
		shell._router.on_toolbar(ToolBar.Btn.FACE)
		shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	await _await_frames(3)  # the deferred Layers-panel refresh + its scroll frame settle before capture
	LogCapture.start(verbose)
	return {"shell": shell, "fid": fid}


## The user's flip of the visible face's switch.
func _flip_outline(shell: EditorShell, scope: int) -> void:
	_outline_switch(shell).scope_button(scope).emit_signal("pressed")


## The Shape | Layer switch of whichever face is showing.
func _outline_switch(shell: EditorShell) -> OutlineScopeSwitch:
	return shell._outline.layer_face.panel.scope_switch() if shell._outline.layer_face.panel.visible else shell._outline.shape_face.panel.scope_switch()


## A second shape clear of `_shape_in`'s (which sits around cell 4,4), so a click can tell them apart.
func _far_shape_in(shell: EditorShell) -> int:
	var layer_id: int = shell._doc.layers.order()[0]
	return TopologyOps.add_default_shape(shell._doc, Vector2i(20, 4), 2, layer_id, Color.GREEN)
