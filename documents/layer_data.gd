class_name LayerData
extends RefCounted
## One named drawing layer. Z-order is the layer's index in LayerStore's ordered list, not a
## field here. Plain data + JSON (de)serialization; no logic.

var id: int
var name: String
var visible: bool = true
var locked: bool = false


func _init(p_id: int = 0, p_name: String = "") -> void:
	id = p_id
	name = p_name


func to_json() -> Dictionary:
	return {"id": id, "name": name, "visible": visible, "locked": locked}


static func from_json(d: Dictionary) -> LayerData:
	var l := LayerData.new(int(d.get("id", 0)), String(d.get("name", "")))
	l.visible = bool(d.get("visible", true))
	l.locked = bool(d.get("locked", false))
	return l
