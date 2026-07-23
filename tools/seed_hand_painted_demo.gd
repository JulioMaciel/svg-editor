extends SceneTree
## One-shot headless seeder: adds HandPaintedDemoRecipes' 5 sample recipes to the EXISTING texture
## library JSON (loads first, additive, skips any recipe whose name is already present) — unlike
## seed_demo_textures.gd's full-overwrite build, this never destroys existing library content, so
## it's safe to re-run. Run via:
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/seed_hand_painted_demo.gd


func _initialize() -> void:
	var path := SettingsKeys.DEFAULT_TEXTURE_LIBRARY_PATH
	var lib := TextureLibraryIO.open(path)
	var added := HandPaintedDemoRecipes.add_to(lib)
	if added == 0:
		print("Hand-painted demo recipes already present in %s — nothing to add" % path)
		quit()
		return
	var err := TextureLibraryIO.save(lib, path)
	if err == OK:
		print("Added %d hand-painted demo recipe(s) to %s (%d total)" % [added, path, lib.size()])
	else:
		printerr("Failed to save texture library (%s): %s" % [error_string(err), path])
	quit()
