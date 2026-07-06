class_name AssetDocument
extends RefCounted
## The editable asset model: a collection of DocumentCanvas "parts"/variants (each its own
## vertices/edges/faces/layers topology) + a collection of ExportOutput definitions (which
## canvases, transformed/composited how, become which exported .svg) + shared metadata. Emits
## `changed` so the canvas and panels refresh. The JSON form here is reused for BOTH file IO
## (DocumentIO) and undo snapshots — one serialization path; assets are small so deep-copying via
## JSON is cheap.
##
## `vertices`/`edges`/`faces`/`layers`/`reference`/`canvas_cells`/`px_per_cell`/`curved_faces`/
## `mirror_on`/`preview_states` are computed properties forwarding to whichever DocumentCanvas is
## currently active (`active_canvas_id`) — every pre-existing caller of these fields keeps working
## unchanged, editing whichever canvas is active, exactly as if there were still only one.

signal changed

const FORMAT_VERSION := 12  # 12: multiple DocumentCanvas "parts"/variants + ExportOutput defs

var name: String = "untitled"
var canvases: Array[DocumentCanvas] = [DocumentCanvas.new()]
var active_canvas_id: int = 0
var next_canvas_id: int = 1
var outputs: Array[ExportOutput] = []
var next_output_id: int = 1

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


## Wraps a standalone DocumentCanvas (e.g. a CanvasTransform/CompositeBuilder result) in a
## throwaway AssetDocument so it can be fed to SvgExporter/SvgWriter unchanged.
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


func get_output(id: int) -> ExportOutput:
	for o in outputs:
		if o.id == id:
			return o
	return null


## Adds a new Output seeded with a single Direct (untransformed) layer over the current active
## canvas — the common starting point users then edit into a Transformed/Composite shape.
func add_output(output_name: String = "") -> ExportOutput:
	var o := ExportOutput.new()
	o.id = next_output_id
	next_output_id += 1
	o.output_name = output_name if not output_name.is_empty() else "output_%d" % (o.id + 1)
	var l := ExportOutput.Layer.new()
	l.canvas_id = active_canvas_id
	o.layers = [l]
	outputs.append(o)
	return o


func remove_output(id: int) -> void:
	for i in outputs.size():
		if outputs[i].id == id:
			outputs.remove_at(i)
			return


func rename_output(id: int, new_name: String) -> void:
	var o := get_output(id)
	if o != null:
		o.output_name = new_name


func to_json() -> Dictionary:
	var canvases_json: Array = []
	for c in canvases:
		canvases_json.append(c.to_json())
	var outputs_json: Array = []
	for o in outputs:
		outputs_json.append(o.to_json())
	return {
		"version": FORMAT_VERSION,
		"name": name,
		"canvases": canvases_json,
		"active_canvas_id": active_canvas_id,
		"next_canvas_id": next_canvas_id,
		"outputs": outputs_json,
		"next_output_id": next_output_id,
	}


func from_json(d: Dictionary) -> void:
	name = String(d.get("name", "untitled"))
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
	var loaded_outputs: Array[ExportOutput] = []
	for od: Dictionary in d.get("outputs", []):
		var o := ExportOutput.new()
		o.from_json(od)
		loaded_outputs.append(o)
	outputs = loaded_outputs
	next_output_id = int(d.get("next_output_id", 1))


## Deep snapshot for undo/redo (reuses the JSON form — simplest correct path for small assets).
func snapshot() -> Dictionary:
	return to_json()


func restore(snap: Dictionary) -> void:
	from_json(snap)
