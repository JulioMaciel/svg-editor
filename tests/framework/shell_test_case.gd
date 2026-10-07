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
