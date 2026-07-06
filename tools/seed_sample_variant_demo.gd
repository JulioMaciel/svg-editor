extends SceneTree
## One-shot headless sample-case builder for the multi-canvas/variant-output feature (see CLAUDE.md
## "Multi-canvas assets + variant outputs"). Builds a 2-canvas "chair" asset (an asymmetric L-shaped
## base "north" canvas + a small "cushion" canvas) with 3 Outputs — Direct, Transformed (rotate 90),
## Composite (base + cushion) — saves the .svgart, and exports every Output's .svg. Run once via:
##   Godot_v4.6.1-stable_win64.exe --headless --script res://tools/seed_sample_variant_demo.gd


func _initialize() -> void:
	var doc := AssetDocument.new()
	doc.name = "sample_variant_demo"
	doc.rename_canvas(doc.active_canvas_id, "north")
	doc.canvas_cells = 16
	doc.px_per_cell = 16

	# Asymmetric L-shape so a rotated/flipped Transformed output is visibly different from Direct.
	var base_layer := doc.layers.order()[0]
	var chair_corners: Array[Vector2i] = [
		Vector2i(2, 2), Vector2i(10, 2), Vector2i(10, 6),
		Vector2i(6, 6), Vector2i(6, 10), Vector2i(2, 10),
	]
	TopologyOps.add_polygon_shape(doc, chair_corners, base_layer,
		Color(0.55, 0.35, 0.2), Color(0.25, 0.15, 0.08), 2)

	# A second, independent canvas — a small "cushion" part, baked onto the chair for the combo Output.
	var cushion := doc.add_canvas("cushion")
	doc.active_canvas_id = cushion.id
	var cushion_layer := doc.layers.order()[0]
	var cushion_corners: Array[Vector2i] = [Vector2i(4, 4), Vector2i(8, 4), Vector2i(8, 8), Vector2i(4, 8)]
	TopologyOps.add_polygon_shape(doc, cushion_corners, cushion_layer,
		Color(0.8, 0.15, 0.15), Color(0.4, 0.05, 0.05), 1)
	doc.active_canvas_id = 0  # back to "north", the default canvas for the first two Outputs

	doc.add_output("chair_north")  # Direct
	var o_rot := doc.add_output("chair_east")  # Transformed
	o_rot.layers[0].transform = CanvasTransform.Kind.ROTATE_90
	var o_combo := doc.add_output("chair_with_cushion")  # Composite: north + cushion, bottom -> top
	var cushion_ref := ExportOutput.Layer.new()
	cushion_ref.canvas_id = cushion.id
	o_combo.layers.append(cushion_ref)

	var projects_dir := SettingsKeys.DEFAULT_PROJECTS_DIR
	DirAccess.make_dir_recursive_absolute(projects_dir)
	var svgart_path := projects_dir.path_join("sample_variant_demo.svgart")
	var save_err := DocumentIO.save(doc, svgart_path)
	print("saved .svgart (%s): %s" % [error_string(save_err), svgart_path])

	var export_dir := projects_dir.path_join("sample_variant_demo_exports")
	var results := OutputExporter.export_all(doc, export_dir)
	for output_name in results:
		var err: Error = results[output_name]
		print("exported %s.svg (%s) -> %s" % [output_name, error_string(err), export_dir])

	quit()
