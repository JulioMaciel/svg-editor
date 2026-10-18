extends Node
## One-shot headless Atlas Export against the real asset library, into a THROWAWAY dir -- so a change
## to the bake (PolygonSdf / GamePreviewRenderer / AtlasExportCoordinator) can be exported and
## inspected without opening the editor and without overwriting the game's real asset folder. Pair
## with tools/sim_game_shader.gd, which renders the result through the shipped shader's own math.
##
## Run: Godot_v4.7.1-stable_win64.exe --headless --path <project> res://tools/export_atlas_headless.tscn
## Output: user://atlas_export_diag (printed on completion -- an absolute path, ready to hand to
## sim_game_shader.gd's DIRS).

const STORE := "res://projects/library.svgartdb"
const TARGET := "user://atlas_export_diag"


func _ready() -> void:
	DebugLog.sandbox("user://export_logs")  # never write into the live _logs/
	var store := AssetStoreIO.open(ProjectSettings.globalize_path(STORE))
	if store == null:
		print("failed to load ", STORE)
		get_tree().quit(1)
		return
	var target := ProjectSettings.globalize_path(TARGET)
	DirAccess.make_dir_recursive_absolute(target)
	# Settings is the coordinator's only source for the target dir, and every Settings setter writes
	# through to user://settings.cfg immediately -- so this MUST be put back, or a diagnostic run
	# silently repoints the user's real export (the app would then bake into user:// forever).
	var previous := Settings.get_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, SettingsKeys.DEFAULT_ATLAS_TARGET_DIR)
	Settings.set_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, target)
	var c := AtlasExportCoordinator.new()
	add_child(c)
	c.setup(TextureLibrary.new())
	c.export_item_logged.connect(func(m: String) -> void: print("  ", m))
	var t0 := Time.get_ticks_msec()
	var ok: bool = await c.run_export(store)
	Settings.set_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, previous)
	print("export ok=%s in %d ms -> %s  (target_dir restored to %s)" % [ok, Time.get_ticks_msec() - t0, target, previous])
	get_tree().quit(0 if ok else 1)
