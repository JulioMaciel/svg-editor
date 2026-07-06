extends SceneTree
## One-shot headless sample-case builder for the multi-canvas/variant feature (see CLAUDE.md
## "Multi-canvas assets + variant outputs" / "Per-entity Palette"). Builds a 2-canvas "chair" asset
## — "chair_north" and "chair_east", each an independently hand-drawn L-shape (never derived by
## rotating one image — every variant is its own complete drawing) — sharing a "wood" Palette
## color linked on both faces, demonstrating that editing the entity's palette updates every
## variant's export at once. A canvas's own name IS its export identity (see CanvasExporter), so
## exporting writes chair_north.svg / chair_east.svg directly, no separate Output mapping. Saves
## the .svgart and exports both canvases. Run once via:
##   Godot_v4.6.1-stable_win64.exe --headless --script res://tools/seed_sample_variant_demo.gd


func _initialize() -> void:
	var doc := AssetDocument.new()
	doc.name = "sample_variant_demo"
	doc.rename_canvas(doc.active_canvas_id, "chair_north")
	doc.canvas_cells = 16
	doc.px_per_cell = 16

	var wood := doc.palette.add_color("wood", Color(0.55, 0.35, 0.2))

	# "chair_north": an asymmetric L-shape.
	var north_layer := doc.layers.order()[0]
	var north_corners: Array[Vector2i] = [
		Vector2i(2, 2), Vector2i(10, 2), Vector2i(10, 6),
		Vector2i(6, 6), Vector2i(6, 10), Vector2i(2, 10),
	]
	var north_face := TopologyOps.add_polygon_shape(doc, north_corners, north_layer,
		wood.color, Color(0.25, 0.15, 0.08), 2)
	doc.faces.link_palette_color(north_face, wood.id, wood.color)

	# "chair_east": a second, independently hand-drawn variant (an artist would draw this fresh,
	# not derive it mechanically) — happens to be the mirror image here purely for a legible demo.
	var chair_east := doc.add_canvas("chair_east")
	doc.active_canvas_id = chair_east.id
	var east_layer := doc.layers.order()[0]
	var east_corners: Array[Vector2i] = [
		Vector2i(14, 2), Vector2i(6, 2), Vector2i(6, 6),
		Vector2i(10, 6), Vector2i(10, 10), Vector2i(14, 10),
	]
	var east_face := TopologyOps.add_polygon_shape(doc, east_corners, east_layer,
		wood.color, Color(0.25, 0.15, 0.08), 2)
	doc.faces.link_palette_color(east_face, wood.id, wood.color)
	doc.active_canvas_id = 0

	var projects_dir := SettingsKeys.DEFAULT_PROJECTS_DIR
	DirAccess.make_dir_recursive_absolute(projects_dir)
	var svgart_path := projects_dir.path_join("sample_variant_demo.svgart")
	var save_err := DocumentIO.save(doc, svgart_path)
	print("saved .svgart (%s): %s" % [error_string(save_err), svgart_path])

	var export_dir := projects_dir.path_join("sample_variant_demo_exports")
	var results := CanvasExporter.export_all(doc, export_dir)
	for canvas_name in results:
		var err: Error = results[canvas_name]
		print("exported %s.svg (%s) -> %s" % [canvas_name, error_string(err), export_dir])

	quit()
