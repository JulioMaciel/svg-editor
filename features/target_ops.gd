class_name TargetOps
extends RefCounted
## The ops that act around one picked TARGET shape (.claude/docs/TARGET_PICK.md): what each says in the
## panel (`spec`), what it would do (`plan`) and the commit (`apply`). Pure -- no UI, no history; the
## shell owns begin_change/end_change.
##
## ONE `plan` drives the panel's report AND the commit, so the two cannot drift. It wraps each op's own
## planner (ShapeGrow.plan, TopologyOps.hull_refusal, ...), passing the target where that planner reads its
## main shape. A missing target or missing others is GUIDANCE ("guide": true), not a refusal: the panel
## shows it dim, and Apply stays off all the same.

enum Op { GROW, HULL }

## `plan` result keys, for the panel and the shell: `refusal` (non-empty keeps Apply off), `guide` (the
## refusal is a missing step, not an error), `info` (the one-line report when legal), `op`, `target`,
## `others` (the selection minus the target) and `raw` (the op's own plan).


## The panel's text for `op`: {title, target (row caption), others (row caption), option (checkbox text,
## "" = none), option_tip, hint}.
static func spec(op: int) -> Dictionary:
	match op:
		Op.GROW:
			return {
				"title": "Grow",
				"target": "Grows",
				"others": "Over",
				"option": "Also delete the others",
				"option_tip": "Off: the shapes it grows over stay exactly as they were\nOn: they are deleted, and the outline moves onto the target's layer",
				"hint": "Select the shapes it grows over, then pick the shape that grows",
			}
		Op.HULL:
			return {
				"title": "Hull",
				"target": "Paint from",
				"others": "Wraps",
				"option": "Delete the originals",
				"option_tip": "On: the hull replaces the shapes, in the target's place\nOff: the shapes stay and the hull sits behind them, filling only the gaps",
				"hint": "Select the shapes to wrap, then pick the shape the hull takes its paint from (it is wrapped too)",
			}
	return {}


## What `op` would do with `target` over the selected faces `faces`, or why not. `option` is the op's
## delete flag (Grow: also delete the shapes it grows over; Hull: delete the originals).
static func plan(op: int, doc: AssetDocument, faces: Array[int], target: int, option: bool) -> Dictionary:
	var out := {"refusal": "", "guide": false, "info": "", "op": op, "target": target,
		"others": [] as Array[int], "raw": {}}
	if doc == null or doc.is_svg():
		out["refusal"] = "grid assets only"
		return out
	var others: Array[int] = []
	for fid in faces:
		if fid != target:
			others.append(fid)
	out["others"] = others
	match op:
		Op.GROW:
			_plan_grow(doc, target, others, option, out)
		Op.HULL:
			_plan_hull(doc, target, others, option, out)
	return out


## Runs a legal `plan` in place (the caller owns begin_change/end_change) and returns the face id to
## select afterwards, or -1 when the plan was refused or has gone stale.
static func apply(doc: AssetDocument, p: Dictionary) -> int:
	if doc == null or String(p.get("refusal", "?")) != "":
		return -1
	match int(p["op"]):
		Op.GROW:
			return ShapeGrow.apply(doc, p["raw"])
		Op.HULL:
			var others: Array[int] = []
			others.assign(p["others"])
			return TopologyOps.hull_faces(doc, int(p["target"]), others, bool(p["raw"]["delete"]))
	return -1


static func _plan_grow(doc: AssetDocument, target: int, others: Array[int], delete_others: bool,
		out: Dictionary) -> void:
	if target == -1 or not doc.faces.has(target):
		_guide(out, "Pick the shape that grows")
		return
	if others.is_empty():
		_guide(out, "Select the shapes it grows over")
		return
	var fids: Array[int] = [target]
	fids.append_array(others)
	var raw := ShapeGrow.plan(doc, fids, delete_others)
	out["raw"] = raw
	var why := String(raw["refusal"])
	if why != "":
		out["refusal"] = named(doc, why)
		return
	out["info"] = "grows over %d shape(s), %d seam(s)" % [others.size(), int(raw["seams"])]


static func _plan_hull(doc: AssetDocument, target: int, others: Array[int], delete_originals: bool,
		out: Dictionary) -> void:
	if target == -1 or not doc.faces.has(target):
		_guide(out, "Pick the shape the hull takes its paint from")
		return
	if others.is_empty():
		_guide(out, "Select the shapes to wrap")
		return
	var why := TopologyOps.hull_refusal(doc, target, others)
	if why != "":
		out["refusal"] = named(doc, why)
		return
	var members: Array[int] = [target]
	members.append_array(others)
	var wrapped := TopologyOps.hull_candidate_faces(doc, members)
	out["raw"] = {"delete": delete_originals, "wrapped": wrapped}
	var info := "wraps %d shape(s) in all; %s" % [wrapped.size(),
		"they are replaced" if delete_originals else "they stay in front of it"]
	var skipped := members.size() - wrapped.size()
	if skipped > 0:
		info += "; %d skipped (a Border or a Component)" % skipped
	out["info"] = info


static func _guide(out: Dictionary, text: String) -> void:
	out["refusal"] = text
	out["guide"] = true


## `text` with each `f<id>` the face's own name where it has one ("f12 shares no vertex..." ->
## "'Body' shares no vertex..."); an unnamed face keeps its id.
static func named(doc: AssetDocument, text: String) -> String:
	var re := RegEx.new()
	re.compile("\\bf(\\d+)\\b")
	var out := ""
	var at := 0
	for m: RegExMatch in re.search_all(text):
		out += text.substr(at, m.get_start() - at)
		at = m.get_end()
		var face := doc.faces.get_face(int(m.get_string(1)))
		out += "'%s'" % face.name if face != null and not face.name.is_empty() else m.get_string()
	return out + text.substr(at)
