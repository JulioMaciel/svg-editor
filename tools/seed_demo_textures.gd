extends SceneTree
## One-shot headless seeder: builds the 10 demo TextureRecipes (DemoTextureRecipes) and writes
## them to the texture library JSON, replacing the placeholder stub. Run once via:
##   Godot_v4.6.1-stable_win64.exe --headless --script res://tools/seed_demo_textures.gd


func _initialize() -> void:
	var lib := DemoTextureRecipes.build()
	var path := SettingsKeys.DEFAULT_TEXTURE_LIBRARY_PATH
	var err := TextureLibraryIO.save(lib, path)
	if err == OK:
		print("Seeded %d demo textures to %s" % [lib.size(), path])
	else:
		printerr("Failed to save texture library (%s): %s" % [error_string(err), path])
	quit()
