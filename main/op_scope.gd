class_name OpScope
extends RefCounted
## What the grid op pages (Subtract, Simplify, Target ops) share about "what am I acting on": the mode
## gates, the whole-asset fallback, a face's display name, a plan's one-word outcome and the "select the
## result" union. `tools` and `layers` are filled in by the shell once they exist.

var ctx: ToolContext
var tools: ToolController
var layers: LayersPanel


func _init(tool_context: ToolContext) -> void:
	ctx = tool_context


## Face or Shape mode of the Edit tool -- Subtract's and Hull's gate.
func face_shape_mode() -> bool:
	if ctx.doc == null or ctx.doc.is_svg():
		return false
	if tools.active_id() != ToolController.Id.EDIT:
		return false
	var m := tools.edit_mode()
	return m == EditTool.Mode.FACE or m == EditTool.Mode.SHAPE


## Vertex mode of the Edit tool -- the gate of Split and Bridge.
func vertex_mode() -> bool:
	return tools.active_id() == ToolController.Id.EDIT and tools.edit_mode() == EditTool.Mode.VERTEX


## Edge or Curve mode -- where the keyboard-only Mirror Edge Curves acts and the chain-select angle picker shows.
func edge_curve_mode() -> bool:
	if tools.active_id() != ToolController.Id.EDIT:
		return false
	var m := tools.edit_mode()
	return m == EditTool.Mode.EDGE or m == EditTool.Mode.CURVE


## Face, Shape or Layer mode -- Simplify's gate.
func face_shape_layer_mode() -> bool:
	if face_shape_mode():
		return true
	return ctx.doc != null and not ctx.doc.is_svg() and tools.active_id() == ToolController.Id.EDIT \
		and tools.edit_mode() == EditTool.Mode.LAYER


## True when Simplify and Subtract Z cover the WHOLE asset: nothing at all is selected (no vertex, edge,
## face or line) and, in Layer mode, no Layers-panel layer row is picked either -- a picked but empty
## layer stays an empty scope rather than widening to everything.
func whole_asset_fallback() -> bool:
	if ctx.doc == null or ctx.doc.is_svg() or not ctx.selection.is_empty():
		return false
	if tools.edit_mode() != EditTool.Mode.LAYER:
		return true
	for lid in layers.selected_layer_ids():
		if ctx.doc.layers.has(lid):
			return false
	return true


## A face's display text for a panel / status line: its own name, else the "Shape N" fallback the Layers
## panel shows for an unnamed one (by id here -- the panel's own index is per-layer).
static func face_label(doc: AssetDocument, fid: int) -> String:
	if doc == null or fid == -1:
		return ""
	var f := doc.faces.get_face(fid)
	if f == null:
		return ""
	return f.name if not f.name.is_empty() else "Shape %d" % fid


## A plan dictionary's outcome for a verbose log line: `ok`, `refused:<why>`, or `none` (no plan ran).
static func plan_outcome(p: Dictionary) -> String:
	if p.is_empty():
		return "none"
	if bool(p.get("changed", false)):
		return "ok"
	var why: String = p.get("refusal", "")
	return "refused:" + (why if not why.is_empty() else "no-op")


## Unions shape_component over every face in `fids` and selects the result. A compound's parts ride
## along with their primary (shape_component jumps `part_of`).
func select_shapes(fids: Array) -> void:
	var ids: Dictionary = {"vertices": [], "edges": [], "faces": []}
	for fid in fids:
		var comp := TopologyQueries.shape_component(ctx.doc, int(fid))
		for v in comp["vertices"]:
			(ids["vertices"] as Array).append(v)
		for e in comp["edges"]:
			(ids["edges"] as Array).append(e)
		for f in comp["faces"]:
			(ids["faces"] as Array).append(f)
	ctx.select_result(ids)
