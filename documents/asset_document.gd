class_name AssetDocument
extends RefCounted
## The editable asset model: the four SRP-split stores (vertices/edges/faces/layers) + metadata.
## Coordinator only — mutation logic lives in TopologyOps (pure). Emits `changed` so the canvas
## and panels refresh. The JSON form here is reused for BOTH file IO (DocumentIO) and undo
## snapshots — one serialization path; assets are small so deep-copying via JSON is cheap.

signal changed

const FORMAT_VERSION := 8  # 8: FaceData nullable gradient field

var name: String = "untitled"
var canvas_cells: int = SettingsKeys.DEFAULT_GRID_CELLS
var px_per_cell: int = SettingsKeys.DEFAULT_PX_PER_CELL
var curved_faces: bool = SettingsKeys.DEFAULT_CURVED_FACES
## One {zoom:int, rings:int} entry per open Preview-dock row — see ui/preview_dock.gd. Always at
## least one entry; from_json seeds a single legacy entry from older single-preview files.
var preview_states: Array[Dictionary] = [{"zoom": SettingsKeys.DEFAULT_PREVIEW_ZOOM, "rings": SettingsKeys.DEFAULT_PREVIEW_RINGS}]

var vertices := VertexStore.new()
var edges := EdgeStore.new()
var faces := FaceStore.new()
var layers := LayerStore.new()
var reference := ReferenceImage.new()


func _init() -> void:
	if layers.count() == 0:
		layers.add()  # a document always has at least one layer


func emit_changed() -> void:
	changed.emit()


func to_json() -> Dictionary:
	return {
		"version": FORMAT_VERSION,
		"name": name,
		"canvas_cells": canvas_cells,
		"px_per_cell": px_per_cell,
		"curved_faces": curved_faces,
		"preview_states": preview_states,
		"vertices": vertices.to_json(),
		"edges": edges.to_json(),
		"faces": faces.to_json(),
		"layers": layers.to_json(),
		"reference": reference.to_json(),
	}


func from_json(d: Dictionary) -> void:
	name = String(d.get("name", "untitled"))
	canvas_cells = int(d.get("canvas_cells", SettingsKeys.DEFAULT_GRID_CELLS))
	px_per_cell = int(d.get("px_per_cell", SettingsKeys.DEFAULT_PX_PER_CELL))
	curved_faces = bool(d.get("curved_faces", false))  # pre-curve files never bowed their fill
	if d.has("preview_states"):
		var raw_states: Array = d.get("preview_states", [])
		var loaded_states: Array[Dictionary] = []
		for s: Dictionary in raw_states:
			loaded_states.append(s)
		preview_states = loaded_states if loaded_states.size() > 0 else [{"zoom": SettingsKeys.DEFAULT_PREVIEW_ZOOM, "rings": SettingsKeys.DEFAULT_PREVIEW_RINGS}]
	elif d.has("preview_zoom") or d.has("preview_rings"):
		# pre-multi-preview files (FORMAT_VERSION < 7) had a single scalar zoom/rings pair
		preview_states = [{
			"zoom": int(d.get("preview_zoom", SettingsKeys.DEFAULT_PREVIEW_ZOOM)),
			"rings": int(d.get("preview_rings", SettingsKeys.DEFAULT_PREVIEW_RINGS)),
		}]
	else:
		preview_states = [{"zoom": SettingsKeys.DEFAULT_PREVIEW_ZOOM, "rings": SettingsKeys.DEFAULT_PREVIEW_RINGS}]
	var vj: Dictionary = d.get("vertices", {})
	var ej: Dictionary = d.get("edges", {})
	var fj: Dictionary = d.get("faces", {})
	var lj: Dictionary = d.get("layers", {})
	vertices.from_json(vj)
	edges.from_json(ej)
	faces.from_json(fj)
	layers.from_json(lj)
	if layers.count() == 0:
		layers.add()
	reference = ReferenceImage.new()
	reference.from_json(d.get("reference", {}))


## Deep snapshot for undo/redo (reuses the JSON form — simplest correct path for small assets).
func snapshot() -> Dictionary:
	return to_json()


func restore(snap: Dictionary) -> void:
	from_json(snap)
