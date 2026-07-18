extends SceneTree
## One-shot headless migration for the two game-art assets built while multi-canvas ("Variants")
## still existed (tools/build_game_assets.gd, since removed — see DEVLOG 2026-07-18 (18)):
## terrain.svgart (canvases "grass"/"dirt") and rock.svgart (canvases "small"/"large"). AssetDocument
## .from_json now only ever keeps canvas 0 of an old-format file, silently dropping the rest on next
## open+save — so before that happens, split each file's SECOND canvas out into its own sibling
## `.svgart` (the project's own documented replacement convention: separate files sharing a filename
## prefix, e.g. `terrain_dirt.svgart`/`rock_large.svgart`), then flattens the original file to just
## its first canvas by a normal open+resave. Run once via:
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/split_multicanvas_leftovers.gd

const SPLITS := [
	{"file": "terrain.svgart", "out_name": "terrain_dirt", "out_file": "terrain_dirt.svgart"},
	{"file": "rock.svgart", "out_name": "rock_large", "out_file": "rock_large.svgart"},
]


func _initialize() -> void:
	var dir := SettingsKeys.DEFAULT_PROJECTS_DIR
	for split in SPLITS:
		_split_second_canvas(dir, split["file"], split["out_name"], split["out_file"])
	quit()


func _split_second_canvas(dir: String, filename: String, out_name: String, out_filename: String) -> void:
	var path := dir.path_join(filename)
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		print("skipped (missing) %s" % path)
		return
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		print("skipped (parse error) %s" % path)
		return
	var d: Dictionary = parsed
	if not d.has("canvases"):
		print("skipped (already flat) %s" % path)
		return
	var canvases: Array = d.get("canvases", [])
	if canvases.size() < 2:
		print("skipped (only one canvas) %s" % path)
		return

	# Second canvas -> its own sibling file. Its dict is already a flat single-drawing shape
	# (AssetDocument.from_json's own multi-canvas fallback treats canvas entries exactly this way);
	# only "name" needs injecting since that lived at the wrapper's top level, not per-canvas.
	var second: Dictionary = canvases[1].duplicate(true)
	second["name"] = out_name
	var out_doc := AssetDocument.new()
	out_doc.from_json(second)
	var out_path := dir.path_join(out_filename)
	var out_err := DocumentIO.save(out_doc, out_path)
	print("saved %s (%s)" % [out_path, error_string(out_err)])

	# Flatten the original file to just canvas 0, dropping the "canvases" wrapper on disk now
	# rather than waiting for it to happen implicitly on the next in-app edit.
	var flat_doc := DocumentIO.open(path)
	var flat_err := DocumentIO.save(flat_doc, path)
	print("flattened %s (%s)" % [path, error_string(flat_err)])
