class_name FocusOps
extends RefCounted
## What each Focus Bench tab would do (`plan`) and the commit (`apply`) -- .claude/docs/FOCUS_BENCH.md. Pure: no UI, no history;
## the controller owns begin_change/end_change. The bench previews by running `plan` + `apply` on a scratch clone and commits by
## running the SAME pair on the live document, so the two cannot drift. Each tab wraps its tool's own planner (TargetOps,
## ShapeSimplify, ShapeSubtract, OutlineExpand, TopologyOps); a missing pick is GUIDANCE (`guide`), not a refusal.
##
## Shapes travel as PRIMARY face ids ("shape ids"); a tool that wants faces gets every member (`TopologyOps.shape_component`).

enum Tab { SELECT, SIMPLIFY, HULL, GROW, BRIDGE, SUBTRACT, OUTLINE }
## What the Select / Outline tabs do (the other tabs have exactly one action).
enum Action { NONE, MOVE, REMOVE, EXPAND }
## How a tab's preview is drawn: APPLY the plan to the clone, draw Simplify's plan as a ghost, or write outline fields.
enum Kind { APPLY, GHOST, FIELDS }

const TABS: Array[int] = [Tab.SELECT, Tab.SIMPLIFY, Tab.HULL, Tab.GROW, Tab.BRIDGE, Tab.SUBTRACT, Tab.OUTLINE]


static func tag(tab: int) -> String:
	match tab:
		Tab.SELECT: return "select"
		Tab.SIMPLIFY: return "simplify"
		Tab.HULL: return "hull"
		Tab.GROW: return "grow"
		Tab.BRIDGE: return "bridge"
		Tab.SUBTRACT: return "subtract"
		Tab.OUTLINE: return "outline"
	return "focus"


static func title(tab: int) -> String:
	return tag(tab).capitalize()


static func kind(tab: int, action: int = Action.NONE) -> int:
	match tab:
		Tab.SIMPLIFY: return Kind.GHOST
		Tab.OUTLINE: return Kind.APPLY if action == Action.EXPAND else Kind.FIELDS
	return Kind.APPLY


## The target-op enum behind a Hull / Grow / Bridge tab, or -1.
static func target_op(tab: int) -> int:
	match tab:
		Tab.HULL: return TargetOps.Op.HULL
		Tab.GROW: return TargetOps.Op.GROW
		Tab.BRIDGE: return TargetOps.Op.BRIDGE
	return -1


## True when the tab acts around one picked shape (the green target / the cutter).
static func needs_target(tab: int) -> bool:
	return tab == Tab.HULL or tab == Tab.GROW or tab == Tab.BRIDGE or tab == Tab.SUBTRACT


## A request with every key `plan` reads; the controller fills what a tab owns.
## operands: shape ids; target: shape id (-1 none); verts: Bridge corners; option: Grow/Hull delete flag;
## tol_px: Simplify drift in export px; min_area / z: Subtract; width_px/color/align/join: Outline;
## layer / parent: Move (`LayerMenu.NEW_LAYER` / `NEW_SUB_LAYER` + the top-level parent).
static func request() -> Dictionary:
	return {"operands": [] as Array[int], "target": -1, "verts": [] as Array[int], "option": false,
		"tol_px": 1.0, "min_area": 0.0, "z": false, "width_px": 1.0, "color": Color.BLACK,
		"align": FaceData.OutlineAlign.CENTER, "join": FaceData.OutlineJoin.ROUND,
		"layer": -1, "parent": -1, "action": Action.NONE}


static func _result(tab: int, req: Dictionary) -> Dictionary:
	var action := int(req.get("action", Action.NONE))
	return {"refusal": "", "guide": false, "info": "", "tab": tab, "action": action,
		"kind": kind(tab, action), "req": req, "raw": {}, "changed": false}


## What `tab` would do on `doc` for `req`, or why not. Never mutates `doc`. `cache` is Simplify's replay cache.
static func plan(tab: int, doc: AssetDocument, req: Dictionary, cache: ShapeSimplify.Cache = null) -> Dictionary:
	var p := _result(tab, req)
	if doc == null or doc.is_svg():
		p["refusal"] = "grid assets only"
		return p
	var ops: Array[int] = _live(doc, req["operands"])
	match tab:
		Tab.SELECT:
			_plan_select(doc, ops, req, p)
		Tab.SIMPLIFY:
			_plan_simplify(doc, ops, req, cache, p)
		Tab.HULL, Tab.GROW:
			_adopt_target_plan(TargetOps.plan(target_op(tab), doc, _others_of(doc, ops, int(req["target"])),
				[] as Array[int], int(req["target"]), bool(req["option"])), p)
		Tab.BRIDGE:
			var verts: Array[int] = []
			verts.assign(req["verts"])
			_adopt_target_plan(TargetOps.plan(TargetOps.Op.BRIDGE, doc, [] as Array[int], verts, int(req["target"]),
				false), p)
		Tab.SUBTRACT:
			_plan_subtract(doc, ops, req, p)
		Tab.OUTLINE:
			_plan_outline(doc, ops, req, p)
	return p


## Runs a legal `plan` in place and returns {"select": Array[int] shape ids to focus afterwards, "removed": Array[int] shape
## ids that no longer exist, "layer": the layer Move landed on (-1 otherwise)}. The caller owns the undo step.
static func apply(doc: AssetDocument, p: Dictionary) -> Dictionary:
	var out := {"select": [] as Array[int], "removed": [] as Array[int], "layer": -1}
	if doc == null or String(p.get("refusal", "?")) != "":
		return out
	var req: Dictionary = p["req"]
	var ops: Array[int] = _live(doc, req["operands"])
	var before: Array[int] = ops.duplicate()
	var select: Array[int] = []
	match int(p["tab"]):
		Tab.SELECT:
			select = _apply_select(doc, ops, p, out)
		Tab.SIMPLIFY:
			ShapeSimplify.apply(doc, p["raw"])
			select = ops
		Tab.HULL, Tab.GROW, Tab.BRIDGE:
			var keep := TargetOps.apply(doc, p["raw"])
			if keep != -1:
				select = [TopologyOps.compound_primary(doc, keep)] as Array[int]
		Tab.SUBTRACT:
			var r: Dictionary = ShapeSubtract.apply(doc, p["raw"])
			select = _shapes_of(doc, r["faces"])
		Tab.OUTLINE:
			select = _apply_outline(doc, ops, p)
	var removed: Array[int] = []
	for id in before:
		if not doc.faces.has(id):
			removed.append(id)
	out["removed"] = removed
	out["select"] = select
	return out


## `ids` that still name a primary face.
static func _live(doc: AssetDocument, ids: Array) -> Array[int]:
	var out: Array[int] = []
	for id in ids:
		var f := doc.faces.get_face(int(id))
		if f != null and f.part_of == -1 and not out.has(int(id)):
			out.append(int(id))
	return out


## Every member face of the shapes `ids` (a compound's primary brings its parts).
static func faces_of(doc: AssetDocument, ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for id in ids:
		for fid in TopologyOps.shape_component(doc, id)["faces"]:
			if not out.has(int(fid)):
				out.append(int(fid))
	return out


## Every member face of the shapes `ops` except the picked shape's own (TargetOps wants faces, never the target among them).
static func _others_of(doc: AssetDocument, ops: Array[int], target: int) -> Array[int]:
	var own: Array[int] = TopologyOps.compound_faces(doc, target) if doc.faces.has(target) else ([] as Array[int])
	var out: Array[int] = []
	for fid in faces_of(doc, ops):
		if not own.has(fid):
			out.append(fid)
	return out


## Every vertex of the shapes `ids` (all rings of every member face).
static func vertices_of(doc: AssetDocument, ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for fid in faces_of(doc, ids):
		for ring in doc.faces.get_face(fid).rings():
			for v in ring:
				if not out.has(v):
					out.append(v)
	return out


static func _shapes_of(doc: AssetDocument, fids: Array) -> Array[int]:
	var out: Array[int] = []
	for fid in fids:
		if not doc.faces.has(int(fid)):
			continue
		var p := TopologyOps.compound_primary(doc, int(fid))
		if not out.has(p):
			out.append(p)
	return out


static func _adopt_target_plan(tp: Dictionary, p: Dictionary) -> void:
	p["refusal"] = tp["refusal"]
	p["guide"] = tp["guide"]
	p["info"] = tp["info"]
	p["raw"] = tp
	p["changed"] = String(tp["refusal"]).is_empty()


# --- Select: Move / Remove ------------------------------------------------------------------------------------

static func _plan_select(doc: AssetDocument, ops: Array[int], req: Dictionary, p: Dictionary) -> void:
	if ops.is_empty():
		_guide(p, "Click shapes on the left to choose them")
		return
	var blocked := _component_refusal(doc, ops)
	if not blocked.is_empty():
		p["refusal"] = blocked
		return
	match int(req["action"]):
		Action.MOVE:
			var layer := int(req["layer"])
			var moves := ops.size()
			if layer == -1:
				_guide(p, "Pick a layer to move to")
				return
			if layer == LayerMenu.NEW_SUB_LAYER:
				var parent := int(req["parent"])
				if not doc.layers.has(parent) or doc.layers.is_sub_layer(parent):
					p["refusal"] = "a sub-layer needs a top-level layer"
					return
			elif layer != LayerMenu.NEW_LAYER:
				if not doc.layers.has(layer):
					p["refusal"] = "that layer no longer exists"
					return
				moves = 0
				for id in ops:
					if doc.faces.get_face(id).layer != layer:
						moves += 1
				if moves == 0:
					p["refusal"] = "already on that layer"
					return
			p["info"] = "moves %d shape(s)" % moves
			p["changed"] = true
		Action.REMOVE:
			p["info"] = "removes %d shape(s)" % ops.size()
			p["changed"] = true
		_:
			_guide(p, "Choose Move or Remove")


## "" when no shape of `ops` is a Shape Component master / instance (Move and Remove refuse them, as the Layers panel does).
static func _component_refusal(doc: AssetDocument, ops: Array[int]) -> String:
	for id in ops:
		var f := doc.faces.get_face(id)
		if f.component_master or f.instance_of != -1 or ComponentOps.in_component_tree(doc, f.layer):
			return "a Component shape cannot be moved or removed here"
	return ""


static func _apply_select(doc: AssetDocument, ops: Array[int], p: Dictionary, out: Dictionary) -> Array[int]:
	var req: Dictionary = p["req"]
	if int(p["action"]) == Action.MOVE:
		var layer := resolve_layer(doc, int(req["layer"]), int(req["parent"]))
		out["layer"] = layer
		for id in ops:
			TopologyOps.move_shape_to_layer(doc, id, layer)
		return ops
	for id in ops:
		if doc.faces.has(id):  # an earlier delete may have taken a part of it
			TopologyOps.delete_shape(doc, id)
	return [] as Array[int]


## The real layer id behind a Move destination: a new layer / sub-layer is minted here (inside the caller's undo step).
static func resolve_layer(doc: AssetDocument, layer: int, parent: int) -> int:
	if layer == LayerMenu.NEW_LAYER:
		return doc.layers.add()
	if layer == LayerMenu.NEW_SUB_LAYER:
		return doc.layers.add_sub_layer(parent)
	return layer


# --- Simplify -------------------------------------------------------------------------------------------------

static func _plan_simplify(doc: AssetDocument, ops: Array[int], req: Dictionary, cache: ShapeSimplify.Cache,
		p: Dictionary) -> void:
	if ops.is_empty():
		_guide(p, "Click shapes on the left to simplify")
		return
	var tol := float(req["tol_px"]) / float(maxi(doc.px_per_cell, 1))
	var raw := ShapeSimplify.plan_tol(doc, faces_of(doc, ops), tol, -1.0, cache, true)
	p["raw"] = raw
	p["refusal"] = raw["refusal"]
	if not String(raw["refusal"]).is_empty():
		return
	p["changed"] = bool(raw["changed"])
	p["info"] = "anchors %d -> %d" % [int(raw["before"]), int(raw["after"])]
	if not bool(raw["changed"]):
		p["refusal"] = "nothing to simplify at this strength"


# --- Subtract -------------------------------------------------------------------------------------------------

static func _plan_subtract(doc: AssetDocument, ops: Array[int], req: Dictionary, p: Dictionary) -> void:
	var raw: Dictionary
	if bool(req["z"]):
		raw = ShapeSubtract.plan_z(doc, faces_of(doc, ops), float(req["min_area"]))
	else:
		var cutter := int(req["target"])
		var cut_members: Array[int] = TopologyOps.compound_faces(doc, cutter) if doc.faces.has(cutter) else ([] as Array[int])
		var fids: Array[int] = []
		for fid in faces_of(doc, ops):
			if not cut_members.has(fid):
				fids.append(fid)
		raw = ShapeSubtract.plan(doc, cutter, fids, float(req["min_area"]))
	p["raw"] = raw
	p["refusal"] = raw["refusal"]
	p["guide"] = bool(raw.get("guide", false))
	if not String(raw["refusal"]).is_empty():
		return
	p["changed"] = bool(raw["changed"])
	p["info"] = "cuts %d shape(s)" % (raw["faces"] as Array).size()
	if not bool(raw["changed"]):
		p["refusal"] = "the cutter touches nothing"


# --- Outline --------------------------------------------------------------------------------------------------

static func _plan_outline(doc: AssetDocument, ops: Array[int], req: Dictionary, p: Dictionary) -> void:
	if ops.is_empty():
		_guide(p, "Click shapes on the left to outline")
		return
	var members := _outline_members(doc, ops)
	if members.is_empty():
		p["refusal"] = "none of these shapes can take an outline"
		return
	if int(req["action"]) == Action.EXPAND:
		var raw := OutlineExpand.plan(doc, members)
		p["raw"] = raw
		p["refusal"] = raw["refusal"]
		if String(raw["refusal"]).is_empty():
			p["changed"] = true
			p["info"] = "turns %d outline(s) into shapes" % (raw["jobs"] as Array).size()
		return
	if float(req["width_px"]) < 0.0:
		p["refusal"] = "width must not be negative"
		return
	var cells := float(req["width_px"]) / float(maxi(doc.px_per_cell, 1))
	var differing := 0
	for fid in members:
		if _outline_differs(doc.faces.get_face(fid), cells, req):
			differing += 1
	if differing == 0:
		p["refusal"] = "already outlined like this" if cells > 0.0 else "no outline to remove"
		return
	p["changed"] = true
	if cells > 0.0:
		p["info"] = "outlines %d shape(s)" % ops.size()
	else:
		p["info"] = "removes %d outline(s)" % ops.size()


## True when writing (`cells`, the request's colour / align / join) onto `f` would change it.
static func _outline_differs(f: FaceData, cells: float, req: Dictionary) -> bool:
	if cells <= 0.0:
		return f.outline_width > 0.0
	return not is_equal_approx(f.outline_width, cells) or f.outline_color != req["color"] 		or f.outline_align != int(req["align"]) or f.outline_join != int(req["join"])


static func _outline_members(doc: AssetDocument, ops: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for id in ops:
		for fid in TopologyOps.outline_members(doc, id):
			if not out.has(fid):
				out.append(fid)
	return out


static func _apply_outline(doc: AssetDocument, ops: Array[int], p: Dictionary) -> Array[int]:
	var req: Dictionary = p["req"]
	if int(p["action"]) == Action.EXPAND:
		var out: Array[int] = ops.duplicate()
		for m in OutlineExpand.apply(doc, p["raw"]):
			if not out.has(m):
				out.append(m)
		return out
	var cells := float(req["width_px"]) / float(maxi(doc.px_per_cell, 1))
	for fid in _outline_members(doc, ops):
		if cells <= 0.0:
			doc.faces.clear_outline(fid)
		else:
			doc.faces.set_outline(fid, cells, req["color"], int(req["align"]), int(req["join"]))
	return ops


static func _guide(p: Dictionary, text: String) -> void:
	p["refusal"] = text
	p["guide"] = true
