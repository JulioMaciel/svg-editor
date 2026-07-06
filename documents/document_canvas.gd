class_name DocumentCanvas
extends RefCounted
## One independent topology (vertices/edges/faces/layers) living inside an AssetDocument — a
## variant "part" such as a creature's north/south facing, a furniture orientation, or a
## composable equip part (character base, weapon, armor). AssetDocument owns a collection of
## these; its own vertices/edges/faces/layers/canvas_cells/etc. are computed properties forwarding
## to whichever canvas is active, so this is exactly the shape AssetDocument itself used to be
## before it grew multiple canvases — plain data + JSON (de)serialization, no logic.

var id: int = 0
var name: String = ""
var canvas_cells: int = SettingsKeys.DEFAULT_GRID_CELLS
var px_per_cell: int = SettingsKeys.DEFAULT_PX_PER_CELL
var curved_faces: bool = SettingsKeys.DEFAULT_CURVED_FACES
## Live Mirror mode: while true, this canvas is kept symmetric across a vertical axis at
## canvas_cells / 2 (TopologyOps.mirror_across_axis) — see CLAUDE.md "Mirror mode".
var mirror_on: bool = false
## One {zoom:int, rings:int} entry per open Preview-dock row — see ui/preview_dock.gd. Always at
## least one entry; from_json seeds a single legacy entry from older single-preview files.
var preview_states: Array[Dictionary] = PreviewDefaults.states_for(SettingsKeys.DEFAULT_GRID_CELLS)
## This variant's assigned tags, keyed into the game-wide TagSchema vocabulary (e.g. facing:north)
## — see CLAUDE.md "Variant tags". Keys not present in the schema are simply ignored by the UI.
var tags: Dictionary[String, String] = {}

var vertices := VertexStore.new()
var edges := EdgeStore.new()
var faces := FaceStore.new()
var layers := LayerStore.new()
var reference := ReferenceImage.new()


func _init(p_id: int = 0, p_name: String = "") -> void:
	id = p_id
	name = p_name
	if layers.count() == 0:
		layers.add()  # a canvas always has at least one layer


func to_json() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"canvas_cells": canvas_cells,
		"px_per_cell": px_per_cell,
		"curved_faces": curved_faces,
		"mirror_on": mirror_on,
		"preview_states": preview_states,
		"tags": tags,
		"vertices": vertices.to_json(),
		"edges": edges.to_json(),
		"faces": faces.to_json(),
		"layers": layers.to_json(),
		"reference": reference.to_json(),
	}


## Also doubles as the pre-FORMAT_VERSION-12 flat-document parser: a legacy `.svgart`'s top-level
## dictionary has the exact same shape (minus `id`, which defaults to 0), so migrating it is just
## `DocumentCanvas.new().from_json(legacy_dict)` — see AssetDocument.from_json.
func from_json(d: Dictionary) -> void:
	id = int(d.get("id", 0))
	name = String(d.get("name", ""))
	canvas_cells = int(d.get("canvas_cells", SettingsKeys.DEFAULT_GRID_CELLS))
	px_per_cell = int(d.get("px_per_cell", SettingsKeys.DEFAULT_PX_PER_CELL))
	curved_faces = bool(d.get("curved_faces", false))  # pre-curve files never bowed their fill
	mirror_on = bool(d.get("mirror_on", false))  # pre-mirror-persistence files always start off
	if d.has("preview_states"):
		var raw_states: Array = d.get("preview_states", [])
		var loaded_states: Array[Dictionary] = []
		for s: Dictionary in raw_states:
			loaded_states.append(s)
		preview_states = loaded_states if loaded_states.size() > 0 else PreviewDefaults.states_for(canvas_cells)
	elif d.has("preview_zoom") or d.has("preview_rings"):
		# pre-multi-preview files (FORMAT_VERSION < 7) had a single scalar zoom/rings pair
		preview_states = [{
			"zoom": int(d.get("preview_zoom", SettingsKeys.DEFAULT_PREVIEW_ZOOM)),
			"rings": int(d.get("preview_rings", SettingsKeys.DEFAULT_PREVIEW_RINGS)),
		}]
	else:
		preview_states = PreviewDefaults.states_for(canvas_cells)
	var raw_tags: Dictionary = d.get("tags", {})
	var loaded_tags: Dictionary[String, String] = {}
	for key in raw_tags:
		loaded_tags[String(key)] = String(raw_tags[key])
	tags = loaded_tags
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
