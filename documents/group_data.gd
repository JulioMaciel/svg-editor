class_name GroupData
extends RefCounted
## One named group of shapes (FACE and/or EDGE), a Layers panel layer child sibling to a shape row.
## Holds no member list itself -- membership is `FaceData.group_id`/`EdgeData.group_id` on each
## member's own face/edges (see GroupStore, TopologyOps.create_group). No visible/order field:
## visibility is derived from (and toggling cascades to) members' own `hidden`, same as a shape
## row's eye toggle; position among sibling rows is derived positionally from member z-order, not
## stored. `locked` is a real stored field (unlike visible/order) -- mirrors LayerData.locked, gates
## Picker hit-testing the same way a locked layer does (see Picker's own doc comment), so it can't be
## derived from members the way hidden is. Plain data + JSON (de)serialization; no logic.

var id: int
var name: String
var layer_id: int
var locked: bool = false


func _init(p_id: int = 0, p_name: String = "", p_layer_id: int = 0) -> void:
	id = p_id
	name = p_name
	layer_id = p_layer_id


func to_json() -> Dictionary:
	return {"id": id, "name": name, "layer_id": layer_id, "locked": locked}


static func from_json(d: Dictionary) -> GroupData:
	var g := GroupData.new(int(d.get("id", 0)), String(d.get("name", "")), int(d.get("layer_id", 0)))
	g.locked = bool(d.get("locked", false))
	return g
