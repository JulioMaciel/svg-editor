extends SceneTree
## One-shot headless builder for a handful of refined stylized game-art assets (terrain, grass,
## trees, rocks), so the stronghold MultiMesh2D demo scene (see tools/export_game_assets.gd) has
## real content to render instead of just the placeholder chair. Authored programmatically via
## TopologyOps.add_polygon_shape (same approach tools/seed_sample_variant_demo.gd already proved
## out) — no interactive canvas access here. Kept simple/stylized: a few layered flat-colored
## polygons per prop, not painterly detail — realistic given the authoring method, and matches what
## the shipped atlas pipeline actually preserves anyway (PolygonSdf.bake_color only ever stores one
## flat color per face, see .claude/docs/PREVIEW_CRISP_EDGES.md "Fill fidelity tradeoff").
##
## `_blob()` generates natural-looking irregular polygons (rock facets, canopy lobes, terrain
## texture patches) instead of hand-picked vertices: `sides` points sampled at even angles around a
## center, each at a randomized (seeded, reproducible) radius. Perturbing only the radius per point
## (never the angle) guarantees the result never self-intersects, regardless of jitter — every
## point keeps its original angular position around the center, so the polar-angle sequence stays
## monotonic. Run once via:
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/build_game_assets.gd

func _initialize() -> void:
	var out_dir := SettingsKeys.DEFAULT_PROJECTS_DIR
	DirAccess.make_dir_recursive_absolute(out_dir)
	_build_terrain(out_dir)
	_build_grass(out_dir)
	_build_tree(out_dir)
	_build_rock(out_dir)
	quit()


func _build_terrain(out_dir: String) -> void:
	var doc := AssetDocument.new()
	doc.name = "terrain"
	doc.canvas_cells = 32
	doc.px_per_cell = 8
	var layer := doc.layers.order()[0]
	doc.rename_canvas(doc.active_canvas_id, "grass")

	_add_square(doc, layer, Vector2i(0, 0), 32, Color(0.32, 0.52, 0.22))
	var grass_patches := [
		{"c": Vector2(8, 10), "r": 6.0, "seed": 1, "color": Color(0.24, 0.42, 0.16)},
		{"c": Vector2(23, 9), "r": 5.0, "seed": 2, "color": Color(0.24, 0.42, 0.16)},
		{"c": Vector2(11, 24), "r": 6.0, "seed": 3, "color": Color(0.42, 0.62, 0.3)},
		{"c": Vector2(24, 23), "r": 5.0, "seed": 4, "color": Color(0.42, 0.62, 0.3)},
	]
	for patch in grass_patches:
		_add_blob(doc, layer, patch["c"], patch["r"], 7, 0.25, patch["seed"], patch["color"])

	var dirt := doc.add_canvas("dirt")
	doc.active_canvas_id = dirt.id
	var dirt_layer := doc.layers.order()[0]
	_add_square(doc, dirt_layer, Vector2i(0, 0), 32, Color(0.45, 0.32, 0.18))
	var dirt_patches := [
		{"c": Vector2(9, 9), "r": 6.0, "seed": 5, "color": Color(0.35, 0.24, 0.12)},
		{"c": Vector2(22, 10), "r": 5.0, "seed": 6, "color": Color(0.35, 0.24, 0.12)},
		{"c": Vector2(10, 23), "r": 5.0, "seed": 7, "color": Color(0.58, 0.46, 0.3)},
		{"c": Vector2(24, 22), "r": 6.0, "seed": 8, "color": Color(0.58, 0.46, 0.3)},
	]
	for patch in dirt_patches:
		_add_blob(doc, dirt_layer, patch["c"], patch["r"], 7, 0.25, patch["seed"], patch["color"])

	doc.active_canvas_id = 0
	_save(doc, out_dir, "terrain.svgart")


func _build_grass(out_dir: String) -> void:
	var doc := AssetDocument.new()
	doc.name = "grass"
	doc.canvas_cells = 16
	doc.px_per_cell = 8
	var layer := doc.layers.order()[0]
	doc.rename_canvas(doc.active_canvas_id, "tuft")

	var base := Vector2i(8, 14)
	var blades := [
		{"tip": Vector2i(4, 3), "color": Color(0.3, 0.55, 0.18)},
		{"tip": Vector2i(6, 1), "color": Color(0.4, 0.64, 0.24)},
		{"tip": Vector2i(8, 0), "color": Color(0.3, 0.55, 0.18)},
		{"tip": Vector2i(10, 1), "color": Color(0.4, 0.64, 0.24)},
		{"tip": Vector2i(12, 3), "color": Color(0.3, 0.55, 0.18)},
	]
	for blade in blades:
		_add_blade(doc, layer, base, blade["tip"], 2, blade["color"])

	_save(doc, out_dir, "grass.svgart")


func _build_tree(out_dir: String) -> void:
	var doc := AssetDocument.new()
	doc.name = "tree"
	doc.canvas_cells = 24
	doc.px_per_cell = 8
	var layer := doc.layers.order()[0]
	doc.rename_canvas(doc.active_canvas_id, "tree")

	var trunk_corners: Array[Vector2i] = [Vector2i(10, 16), Vector2i(14, 16), Vector2i(14, 22), Vector2i(10, 22)]
	TopologyOps.add_polygon_shape(doc, trunk_corners, layer, Color(0.35, 0.24, 0.12), Color(0.25, 0.16, 0.08), 1)

	_add_blob(doc, layer, Vector2(12, 10), 8.0, 8, 0.2, 10, Color(0.18, 0.38, 0.16))
	_add_blob(doc, layer, Vector2(10, 8), 6.0, 7, 0.2, 11, Color(0.28, 0.52, 0.22))
	_add_blob(doc, layer, Vector2(14, 7), 4.0, 6, 0.2, 12, Color(0.38, 0.62, 0.3))

	_save(doc, out_dir, "tree.svgart")


func _build_rock(out_dir: String) -> void:
	var doc := AssetDocument.new()
	doc.name = "rock"
	doc.canvas_cells = 16
	doc.px_per_cell = 8
	var layer := doc.layers.order()[0]
	doc.rename_canvas(doc.active_canvas_id, "small")

	_add_blob(doc, layer, Vector2(8, 9), 5.0, 6, 0.25, 20, Color(0.5, 0.5, 0.52))
	_add_blob(doc, layer, Vector2(6, 11), 3.0, 6, 0.25, 21, Color(0.36, 0.36, 0.38))
	_add_blob(doc, layer, Vector2(10, 6), 2.0, 5, 0.2, 22, Color(0.65, 0.65, 0.68))

	var large := doc.add_canvas("large")
	doc.active_canvas_id = large.id
	var large_layer := doc.layers.order()[0]
	_add_blob(doc, large_layer, Vector2(8, 8), 7.0, 7, 0.25, 23, Color(0.52, 0.52, 0.55))
	_add_blob(doc, large_layer, Vector2(5, 11), 4.0, 6, 0.25, 24, Color(0.35, 0.35, 0.38))
	_add_blob(doc, large_layer, Vector2(11, 5), 3.0, 6, 0.2, 25, Color(0.68, 0.68, 0.7))

	doc.active_canvas_id = 0
	_save(doc, out_dir, "rock.svgart")


## A `side`x`side` square with its bottom-left corner at `origin`, same fill/stroke color (no
## visible outline seam).
func _add_square(doc: AssetDocument, layer: int, origin: Vector2i, side: int, color: Color) -> void:
	var corners: Array[Vector2i] = [
		origin, origin + Vector2i(side, 0), origin + Vector2i(side, side), origin + Vector2i(0, side),
	]
	TopologyOps.add_polygon_shape(doc, corners, layer, color, color, 1)


## An irregular `sides`-gon around `center`, base radius `radius`, each point's own radius jittered
## by up to +/-`jitter` fraction (seeded, reproducible) -- see class doc for why this never
## self-intersects.
func _add_blob(doc: AssetDocument, layer: int, center: Vector2, radius: float, sides: int, jitter: float, seed_value: int, color: Color) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var corners: Array[Vector2i] = []
	for i in sides:
		var angle := TAU * float(i) / float(sides)
		var r := radius * (1.0 + rng.randf_range(-jitter, jitter))
		var p := center + Vector2(cos(angle), sin(angle)) * r
		corners.append(Vector2i(roundi(p.x), roundi(p.y)))
	TopologyOps.add_polygon_shape(doc, corners, layer, color, color, 1)


## A thin triangular blade from `base` to `tip`, `width` cells wide at the base.
func _add_blade(doc: AssetDocument, layer: int, base: Vector2i, tip: Vector2i, width: float, color: Color) -> void:
	var dir := Vector2(tip - base).normalized()
	var perp := Vector2(-dir.y, dir.x) * width * 0.5
	var b1 := Vector2(base) + perp
	var b2 := Vector2(base) - perp
	var corners: Array[Vector2i] = [
		Vector2i(roundi(b1.x), roundi(b1.y)), Vector2i(roundi(b2.x), roundi(b2.y)), tip,
	]
	TopologyOps.add_polygon_shape(doc, corners, layer, color, color, 1)


func _save(doc: AssetDocument, out_dir: String, filename: String) -> void:
	var path := out_dir.path_join(filename)
	var err := DocumentIO.save(doc, path)
	print("saved %s (%s)" % [path, error_string(err)])
