extends "res://tests/framework/node_test_case.gd"
## Base for suites that drive a mounted EditorShell (and the controllers it builds). Points the store
## at a throwaway path -- AssetStoreIO.open() returns an empty AssetStore for a missing file and
## Autosaver never writes until something is dirty, so mounting never touches real disk -- and forces
## DebugLog off around the runner's own suite-wide setting (the shell's _ready re-enables it).

const LogCapture := preload("res://tests/framework/log_capture.gd")


func before_test() -> void:
	super.before_test()
	_rmtree("user://svgedit_tmp_test")
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_STORE_PATH, "user://svgedit_tmp_test/library.svgartdb")
	Settings.set_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, false)


func after_test() -> void:
	DebugLog.set_enabled(false)
	LogCapture.stop()  # restores the live log dir -- the verbose-trail and toolbar-log tests redirect it
	super.after_test()


func _mount_shell() -> EditorShell:
	var shell: EditorShell = _mount(EditorShell.new())
	await _await_frames(3)  # settles _ready()'s post-await tail (_restore_window_state -> _schedule_startup_refit)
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


