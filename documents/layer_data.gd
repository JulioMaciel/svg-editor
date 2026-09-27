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
## down, CanvasView's paint loop, the atlas bake) already works on that flat list and needs no special-
## casing for sub-layers as a result. One level only: a sub-layer can't itself be a parent (enforced
## by LayerStore.add_sub_layer, not here).

var id: int
var name: String
var visible: bool = true
var locked: bool = false
var opacity: float = 1.0
var color_tag: Color = Color(0, 0, 0, 0)  # alpha 0 = no tag; a real tag is always alpha 1
var parent_id: int = -1  # -1 = top-level layer; otherwise the owning layer's id (one level only)
var side: String = ""  # horizontal axis: "", "left", "center", "right" -- explicit Layers-panel
	# side tag (context menu), shown as an icon instead of hand-typed name text. Read by
	# TopologyOps.duplicate_layer/ComponentOps.add_instance to auto-tag+flip the opposite side;
	# falls back to their old name-regex detection when all 3 axes are "" (untagged layers keep
	# working exactly as before).
var side_v: String = ""  # vertical axis: "", "top", "center", "bottom" -- same idiom as `side`,
	# independent field so a layer can carry both a horizontal and a vertical tag at once (e.g.
	# "top-left"). TopologyOps.duplicate_layer flips vertically when this is "top"/"bottom".
var side_r: String = ""  # radial axis: "", "inner", "outer" -- same idiom as `side`, no "center"
	# (no meaningful inner/outer midpoint). Never drives a flip, only a tag swap on duplicate.
var force_children_names: bool = false  # forces EVERY direct shape child of this layer into
	# TopologyOps.shape_uses_parent_name's pattern regardless of each shape's own FaceData
	# .use_parent_name -- see that function. Only actually renames a child that has at least one
	# side tag set; an untagged child is unaffected.
## Layer Border recipe (see .claude/docs/LAYER_BORDERS.md) -- what "Add Layer Border"/"Update
## Border" regenerate this layer's `FaceData.layer_border` band(s) from. Lives on the LAYER, not the
## band faces, so Update genuinely overwrites a hand repaint of the band too, and so the settings
## outlive the band being deleted (re-adding it comes back with them). Both sparse in to_json.
const DEFAULT_BORDER_WIDTH_PX := 5.0
const DEFAULT_BORDER_COLOR := Color("0a0906")
var border_width_px: float = DEFAULT_BORDER_WIDTH_PX  # export pixels -- divided by AssetDocument.px_per_cell for cells
var border_color: Color = DEFAULT_BORDER_COLOR

## Component/Instance (see .claude/docs/COMPONENTS.md) -- reusable layer/sub-layer trees, live-
## synced the way a Border stays synced to its parent face (ComponentOps.resync_instances, hooked
## the same way TopologyOps.resync_borders is).
var component_master: bool = false  # explicit marker: this layer is a reusable component root
var instance_of: int = -1  # ROOT-only: the master ROOT layer id this tree is a live instance of
var instance_root: int = -1  # every layer belonging to an instance tree (root points at itself,
	# a cloned sub-layer points at its tree's root) -- the one field answering "is this layer part
	# of an instance, and which tree"
var instance_offset: Vector2 = Vector2.ZERO  # root-only -- an ABSOLUTE anchor (the instance
	# tree's own target top-left-bbox-corner position), NOT a delta from the master's current
	# position -- ComponentOps._transform_point expresses each master vertex as a translation-
	# invariant LOCAL coordinate (relative to the master's own live bbox) before adding this, so
	# translating the master doesn't drag its instances along; only the master's own SHAPE
	# changing, or the user explicitly moving/nudging the instance (EditTool drag/
	# editor_shell._nudge), changes an instance's resolved position. Float (not Vector2i) so a
	# fractional/decimal-grid drag on the instance itself lands precisely, same as an ordinary
	# vertex would.
var instance_flip_h: bool = false  # root-only
var instance_unlocked: bool = false  # root-only: false = readonly (position/flip only)
var instance_layer_map: Dictionary[int, int] = {}  # root-only: master layer id -> this tree's layer id (covers root->root + every cloned sub-layer)
var instance_vertex_map: Dictionary[int, int] = {}  # root-only, global across the whole tree: master vertex id -> instance vertex id
var instance_edge_map: Dictionary[int, int] = {}  # root-only: master edge id -> instance edge id
var instance_face_map: Dictionary[int, int] = {}  # root-only: master face id -> instance face id
var instance_color_overrides: Dictionary[int, Color] = {}  # root-only, sparse: master face id -> override flat-fill color (flat-fill masters only)
var instance_vertex_color_overrides: Dictionary[int, Color] = {}  # root-only, sparse: master vertex id -> override paint color


func _init(p_id: int = 0, p_name: String = "") -> void:
	id = p_id
	name = p_name


func to_json() -> Dictionary:
	var d := {"id": id, "name": name, "visible": visible, "locked": locked,
		"opacity": opacity, "color_tag": color_tag.to_html(true), "parent_id": parent_id}
	if side != "":
		d["side"] = side
	if side_v != "":
		d["side_v"] = side_v
	if side_r != "":
		d["side_r"] = side_r
	if force_children_names:
		d["force_children_names"] = true
	if border_width_px != DEFAULT_BORDER_WIDTH_PX:
		d["border_width_px"] = border_width_px
	if border_color != DEFAULT_BORDER_COLOR:
		d["border_color"] = border_color.to_html(true)
	if component_master:
		d["component_master"] = true
	if instance_of != -1 or instance_root != -1:
		d["instance_of"] = instance_of
		d["instance_root"] = instance_root
		d["instance_offset"] = [instance_offset.x, instance_offset.y]
		d["instance_flip_h"] = instance_flip_h
		d["instance_unlocked"] = instance_unlocked
		d["instance_layer_map"] = _int_dict_to_json(instance_layer_map)
		d["instance_vertex_map"] = _int_dict_to_json(instance_vertex_map)
		d["instance_edge_map"] = _int_dict_to_json(instance_edge_map)
		d["instance_face_map"] = _int_dict_to_json(instance_face_map)
		if not instance_color_overrides.is_empty():
			var co: Dictionary = {}
			for fid in instance_color_overrides:
				co[str(fid)] = (instance_color_overrides[fid] as Color).to_html(true)
			d["instance_color_overrides"] = co
		if not instance_vertex_color_overrides.is_empty():
			var vo: Dictionary = {}
			for vid in instance_vertex_color_overrides:
				vo[str(vid)] = (instance_vertex_color_overrides[vid] as Color).to_html(true)
			d["instance_vertex_color_overrides"] = vo
	return d


static func from_json(d: Dictionary) -> LayerData:
	var l := LayerData.new(int(d.get("id", 0)), String(d.get("name", "")))
	l.visible = bool(d.get("visible", true))
	l.locked = bool(d.get("locked", false))
	l.opacity = float(d.get("opacity", 1.0))
	l.color_tag = Color.html(String(d.get("color_tag", "00000000")))
	l.parent_id = int(d.get("parent_id", -1))
	l.side = String(d.get("side", ""))
	l.side_v = String(d.get("side_v", ""))
	l.side_r = String(d.get("side_r", ""))
	l.force_children_names = bool(d.get("force_children_names", false))
	l.border_width_px = float(d.get("border_width_px", DEFAULT_BORDER_WIDTH_PX))
	if d.has("border_color"):
		l.border_color = Color.html(String(d["border_color"]))
	l.component_master = bool(d.get("component_master", false))
	l.instance_of = int(d.get("instance_of", -1))
	l.instance_root = int(d.get("instance_root", -1))
	if d.has("instance_offset"):
		var off: Array = d["instance_offset"]
		l.instance_offset = Vector2(float(off[0]), float(off[1]))
	l.instance_flip_h = bool(d.get("instance_flip_h", false))
	l.instance_unlocked = bool(d.get("instance_unlocked", false))
	l.instance_layer_map = _int_dict_from_json(d.get("instance_layer_map", {}))
	l.instance_vertex_map = _int_dict_from_json(d.get("instance_vertex_map", {}))
	l.instance_edge_map = _int_dict_from_json(d.get("instance_edge_map", {}))
	l.instance_face_map = _int_dict_from_json(d.get("instance_face_map", {}))
	var co: Dictionary = d.get("instance_color_overrides", {})
	for key in co:
		l.instance_color_overrides[int(key)] = Color.html(String(co[key]))
	var vo: Dictionary = d.get("instance_vertex_color_overrides", {})
	for key in vo:
		l.instance_vertex_color_overrides[int(key)] = Color.html(String(vo[key]))
	return l


static func _int_dict_to_json(m: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in m:
		out[str(key)] = int(m[key])
	return out


static func _int_dict_from_json(d: Dictionary) -> Dictionary:
	var out: Dictionary[int, int] = {}
	for key in d:
		out[int(key)] = int(d[key])
	return out
