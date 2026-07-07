class_name AssetDocument
extends RefCounted
## The editable asset model: a collection of DocumentCanvas "parts"/variants (each its own
## vertices/edges/faces/layers topology — a complete, independently-authored drawing, e.g. a
## facing, an orientation, an equip state; never derived or merged from another) + a per-entity
## Palette (named colors + a curated texture/border-style shortlist, shared across every canvas) +
## shared metadata. Emits `changed` so the canvas and panels refresh. The JSON form here is reused
## for BOTH file IO (DocumentIO) and undo snapshots — one serialization path; assets are small so
## deep-copying via JSON is cheap.
##
## `vertices`/`edges`/`faces`/`layers`/`reference`/`canvas_cells`/`px_per_cell`/`curved_faces`/
## `mirror_on`/`preview_states` are computed properties forwarding to whichever DocumentCanvas is
## currently active (`active_canvas_id`) — every pre-existing caller of these fields keeps working
## unchanged, editing whichever canvas is active, exactly as if there were still only one.
##
## Export is a direct 1:1 mapping — each canvas becomes its own `<canvas.name>.svg` (see
## CanvasExporter) — no separate Output/Transform indirection layer; canvas name IS the export
## identity.

signal changed

const FORMAT_VERSION := 16  # 16: AssetDocument.tags (file-wide defaults a canvas's own tags override, see CLAUDE.md "Variant tags")

var name: String = "untitled"
var canvases: Array[DocumentCanvas] = [DocumentCanvas.new()]
var active_canvas_id: int = 0
var next_canvas_id: int = 1
var palette := Palette.new()
## File-wide tags (String->String) shared by every canvas — a canvas's own DocumentCanvas.tags
## overrides a key it also sets; a canvas that doesn't set a key inherits this value at export
## (see CanvasExporter.export_all's merge). See CLAUDE.md "Variant tags".
var tags: Dictionary[String, String] = {}

var canvas_cells: int:
	get:
		return _active_canvas().canvas_cells
	set(value):
		_active_canvas().canvas_cells = value

var px_per_cell: int:
	get:
		return _active_canvas().px_per_cell
	set(value):
		_active_canvas().px_per_cell = value

var curved_faces: bool:
	get:
		return _active_canvas().curved_faces
	set(value):
		_active_canvas().curved_faces = value

var mirror_on: bool:
	get:
		return _active_canvas().mirror_on
	set(value):
		_active_canvas().mirror_on = value

var preview_states: Array[Dictionary]:
	get:
		return _active_canvas().preview_states
	set(value):
		_active_canvas().preview_states = value

var vertices: VertexStore:
	get:
		return _active_canvas().vertices

var edges: EdgeStore:
	get:
		return _active_canvas().edges

var faces: FaceStore:
	get:
		return _active_canvas().faces

var layers: LayerStore:
	get:
		return _active_canvas().layers

var reference: ReferenceImage:
	get:
		return _active_canvas().reference


func emit_changed() -> void:
	changed.emit()


## Wraps a standalone DocumentCanvas in a throwaway AssetDocument so it can be fed to
## SvgExporter/SvgWriter unchanged (see CanvasExporter).
static func wrap_canvas(canvas: DocumentCanvas) -> AssetDocument:
	var doc := AssetDocument.new()
	doc.canvases = [canvas]
	doc.active_canvas_id = canvas.id
	return doc


func _active_canvas() -> DocumentCanvas:
	for c in canvases:
		if c.id == active_canvas_id:
			return c
	return canvases[0]


func get_canvas(id: int) -> DocumentCanvas:
	for c in canvases:
		if c.id == id:
			return c
	return null


func has_canvas(id: int) -> bool:
	return get_canvas(id) != null


## Adds a new canvas, seeded from the *current* active canvas's size/px-per-cell/curved-faces
## (not global Settings) so a new facing/orientation matches its siblings. Returns the new canvas.
func add_canvas(canvas_name: String = "") -> DocumentCanvas:
	var src := _active_canvas()
	var display := canvas_name if not canvas_name.is_empty() else "Canvas %d" % (next_canvas_id + 1)
	var c := DocumentCanvas.new(next_canvas_id, display)
	next_canvas_id += 1
	c.canvas_cells = src.canvas_cells
	c.px_per_cell = src.px_per_cell
	c.curved_faces = src.curved_faces
	c.preview_states = PreviewDefaults.states_for(c.canvas_cells)
	canvases.append(c)
	return c


## Removes canvas `id` — refuses if it's the last remaining one. Re-picks the active canvas
## (first remaining) if the removed one was active.
func remove_canvas(id: int) -> void:
	if canvases.size() <= 1:
		return
	var idx := -1
	for i in canvases.size():
		if canvases[i].id == id:
			idx = i
			break
	if idx == -1:
		return
	canvases.remove_at(idx)
	if active_canvas_id == id:
		active_canvas_id = canvases[0].id


func rename_canvas(id: int, new_name: String) -> void:
	var c := get_canvas(id)
	if c != null:
		c.name = new_name


## Updates palette entry `id`'s color, then re-resolves it onto every face — across every
## canvas, not just the active one — currently linked to it (FaceData.palette_color_id == id).
## This cross-canvas propagation is the whole point of a per-entity palette: editing it updates
## every variant that uses it at once.
func set_palette_color(id: int, color: Color) -> void:
	palette.set_color(id, color)
	for c in canvases:
		for fid in c.faces.ids():
			var f := c.faces.get_face(fid)
			if f.palette_color_id == id:
				c.faces.link_palette_color(fid, id, color)


## Removes palette entry `id`, first unlinking (not deleting) every face across every canvas that
## referenced it — mirrors BorderStylesController's detach-then-remove order for a deleted style.
func remove_palette_color(id: int) -> void:
	for c in canvases:
		for fid in c.faces.ids():
			var f := c.faces.get_face(fid)
			if f.palette_color_id == id:
				c.faces.unlink_palette_color(fid)
	palette.remove_color(id)


## Removes `key` from the file-wide tags AND every canvas's own tags — called when a TagSchema key
## is deleted, since the schema (not the document) owns tag-key identity. Mirrors
## set_palette_color/remove_palette_color's cross-canvas walk.
func strip_tag_key(key: String) -> void:
	tags.erase(key)
	for c in canvases:
		c.tags.erase(key)


## Removes `key` from the file-wide tags and any canvas whose tags value for it currently equals
## `value` — called when a TagSchema value is deleted (a different value for the same key,
## file-wide or on another canvas, is untouched).
func strip_tag_value(key: String, value: String) -> void:
	if tags.get(key, "") == value:
		tags.erase(key)
	for c in canvases:
		if c.tags.get(key, "") == value:
			c.tags.erase(key)


## Migrates `old_key` to `new_key` across the file-wide tags and every canvas's tags — called when
## a TagSchema key is renamed, so existing assignments follow the rename instead of orphaning.
func rename_tag_key(old_key: String, new_key: String) -> void:
	if tags.has(old_key):
		tags[new_key] = tags[old_key]
		tags.erase(old_key)
	for c in canvases:
		if c.tags.has(old_key):
			c.tags[new_key] = c.tags[old_key]
			c.tags.erase(old_key)


## Migrates `old_value` to `new_value` for `key` across the file-wide tags and every canvas's own
## tags whose current value for `key` equals `old_value` — called when a TagSchema value is
## renamed, so existing assignments follow the rename instead of being silently stripped (unlike
## strip_tag_value, the previous only path for a value change, which deletes the assignment).
func rename_tag_value(key: String, old_value: String, new_value: String) -> void:
	if tags.get(key, "") == old_value:
		tags[key] = new_value
	for c in canvases:
		if c.tags.get(key, "") == old_value:
			c.tags[key] = new_value


func to_json() -> Dictionary:
	var canvases_json: Array = []
	for c in canvases:
		canvases_json.append(c.to_json())
	return {
		"version": FORMAT_VERSION,
		"name": name,
		"tags": tags,
		"canvases": canvases_json,
		"active_canvas_id": active_canvas_id,
		"next_canvas_id": next_canvas_id,
		"palette": palette.to_json(),
	}


func from_json(d: Dictionary) -> void:
	name = String(d.get("name", "untitled"))
	var raw_tags: Dictionary = d.get("tags", {})
	var loaded_tags: Dictionary[String, String] = {}
	for key in raw_tags:
		loaded_tags[String(key)] = String(raw_tags[key])
	tags = loaded_tags
	if d.has("canvases"):
		var raw: Array = d.get("canvases", [])
		var loaded: Array[DocumentCanvas] = []
		for cd: Dictionary in raw:
			var c := DocumentCanvas.new()
			c.from_json(cd)
			loaded.append(c)
		canvases = loaded if loaded.size() > 0 else [DocumentCanvas.new()]
		active_canvas_id = int(d.get("active_canvas_id", canvases[0].id))
		next_canvas_id = int(d.get("next_canvas_id", 1))
	else:
		# Pre-FORMAT_VERSION-12 flat file: the whole top-level dict IS one canvas's shape.
		var legacy := DocumentCanvas.new()
		legacy.from_json(d)
		canvases = [legacy]
		active_canvas_id = legacy.id
		next_canvas_id = legacy.id + 1
	# "outputs"/"next_output_id" (FORMAT_VERSION 12-13) are silently ignored if present — the
	# Output/Transform layer they described is gone; canvas name is the export identity now.
	var new_palette := Palette.new()
	new_palette.from_json(d.get("palette", {}))
	palette = new_palette


## Deep snapshot for undo/redo (reuses the JSON form — simplest correct path for small assets).
func snapshot() -> Dictionary:
	return to_json()


func restore(snap: Dictionary) -> void:
	from_json(snap)
