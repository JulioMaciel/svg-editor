class_name ExportOutput
extends RefCounted
## A named export target: an ordered stack of (canvas, transform) entries that OutputExporter
## resolves into one flattened DocumentCanvas and SvgWriter writes as "<output_name>.svg". One
## entry with transform NONE is a Direct export (verbatim canvas); one entry with any other
## transform is a Transformed export (rotated/flipped, zero extra art); more than one entry is a
## Composite/baked export (e.g. character base + weapon + armor, bottom -> top). Plain data +
## JSON (de)serialization, no logic — see CanvasTransform/CompositeBuilder/OutputExporter.

var id: int = 0
var output_name: String = ""
var layers: Array[Layer] = []


func to_json() -> Dictionary:
	var layers_json: Array = []
	for l in layers:
		layers_json.append(l.to_json())
	return {"id": id, "output_name": output_name, "layers": layers_json}


func from_json(d: Dictionary) -> void:
	id = int(d.get("id", 0))
	output_name = String(d.get("output_name", ""))
	var loaded: Array[Layer] = []
	for ld: Dictionary in d.get("layers", []):
		var l := Layer.new()
		l.from_json(ld)
		loaded.append(l)
	layers = loaded


## One (canvas, transform) entry in an Output's stack — bottom of `layers` renders first.
class Layer extends RefCounted:
	var canvas_id: int = -1
	var transform: int = CanvasTransform.Kind.NONE


	func to_json() -> Dictionary:
		return {"canvas_id": canvas_id, "transform": transform}


	func from_json(d: Dictionary) -> void:
		canvas_id = int(d.get("canvas_id", -1))
		transform = int(d.get("transform", CanvasTransform.Kind.NONE))
