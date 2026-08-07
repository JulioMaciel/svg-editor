class_name LayerData
extends RefCounted
## One named drawing layer. Z-order is the layer's index in LayerStore's ordered list, not a
## field here. Plain data + JSON (de)serialization; no logic.
##
## `parent_id` (-1 = top-level, the default) makes this a sub-layer of another layer, purely for
## the Layers panel's own tree DISPLAY/grouping -- see LayerStore.add_sub_layer. It does NOT affect
## z-order at all: a sub-layer is still just an ordinary entry in LayerStore's single flat `_order`
## list, painted/exported exactly like any other layer at its own position in that list (which may
## freely interleave with unrelated top-level layers) -- every existing z-order op (reorder, merge
## down, SvgExporter/CanvasView's paint loop) already works on that flat list and needs no special-
## casing for sub-layers as a result. One level only: a sub-layer can't itself be a parent (enforced
## by LayerStore.add_sub_layer, not here).

var id: int
var name: String
var visible: bool = true
var locked: bool = false
var opacity: float = 1.0
var color_tag: Color = Color(0, 0, 0, 0)  # alpha 0 = no tag; a real tag is always alpha 1
var parent_id: int = -1  # -1 = top-level layer; otherwise the owning layer's id (one level only)


func _init(p_id: int = 0, p_name: String = "") -> void:
	id = p_id
	name = p_name


func to_json() -> Dictionary:
	return {"id": id, "name": name, "visible": visible, "locked": locked,
		"opacity": opacity, "color_tag": color_tag.to_html(true), "parent_id": parent_id}


static func from_json(d: Dictionary) -> LayerData:
	var l := LayerData.new(int(d.get("id", 0)), String(d.get("name", "")))
	l.visible = bool(d.get("visible", true))
	l.locked = bool(d.get("locked", false))
	l.opacity = float(d.get("opacity", 1.0))
	l.color_tag = Color.html(String(d.get("color_tag", "00000000")))
	l.parent_id = int(d.get("parent_id", -1))
	return l
