class_name GroupData
extends RefCounted
## One named group of standalone lines, a Layers panel layer child sibling to a shape row. Holds no
## member list itself -- membership is `EdgeData.group_id` on each member line's edges (see
## GroupStore, TopologyOps.create_group). No visible/order field: visibility is derived from (and
## toggling cascades to) member edges' own `hidden`, same as a shape row's eye toggle; position
## among sibling rows is derived positionally from member z-order, not stored. Plain data + JSON
## (de)serialization; no logic.

var id: int
var name: String
var layer_id: int


func _init(p_id: int = 0, p_name: String = "", p_layer_id: int = 0) -> void:
	id = p_id
	name = p_name
	layer_id = p_layer_id


func to_json() -> Dictionary:
	return {"id": id, "name": name, "layer_id": layer_id}


static func from_json(d: Dictionary) -> GroupData:
	return GroupData.new(int(d.get("id", 0)), String(d.get("name", "")), int(d.get("layer_id", 0)))
