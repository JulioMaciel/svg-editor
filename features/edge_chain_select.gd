class_name EdgeChainSelect
extends RefCounted
## Double-click in Edge / Curve mode: the chain of edges a clicked edge continues into. Walks outward across each endpoint
## while the corner turn stays under a threshold and the vertex touches exactly one other in-scope edge. Pure statics
## over a document. .claude/docs/CURVES.md


## Every edge of the chain through `start_id`, as an id set. `scope` is the edges of its own shape (the walk never
## leaves it); `max_turn_deg` is the sharpest corner it still walks through.
static func chain(doc: AssetDocument, start_id: int, scope: Dictionary[int, bool], max_turn_deg: float) -> Dictionary[int, bool]:
	var selected: Dictionary[int, bool] = {start_id: true}
	var start_edge := doc.edges.get_edge(start_id)
	_walk(doc, start_id, start_edge.a, scope, selected, max_turn_deg)
	_walk(doc, start_id, start_edge.b, scope, selected, max_turn_deg)
	return selected


## Walks outward from `cur_id` across shared vertex `v`, adding each next edge to `selected` as
## long as its corner turn at the shared vertex stays under the threshold -- stops at a sharp
## corner, a branch (the vertex touches anything other than exactly one other in-scope edge), or
## a next edge already selected (closed loop wrapped all the way around).
static func _walk(doc: AssetDocument, cur_id: int, v: int, scope: Dictionary[int, bool], selected: Dictionary[int, bool],
		max_turn_deg: float) -> void:
	while true:
		var candidates: Array[int] = []
		for eid in doc.edges.using_vertex(v):
			if eid != cur_id and scope.has(eid):
				candidates.append(eid)
		if candidates.size() != 1:
			return
		var next_id: int = candidates[0]
		if selected.has(next_id):
			return
		if corner_angle_deg(doc, cur_id, next_id, v) >= max_turn_deg:
			return
		selected[next_id] = true
		var next_edge := doc.edges.get_edge(next_id)
		cur_id = next_id
		v = next_edge.a if next_edge.b == v else next_edge.b


## The turn angle (degrees, 0..180) between edges `id_a` and `id_b` at their shared vertex `v`:
## how far the path bends there, not the raw angle between the two rays -- 0 means the two edges
## continue in a straight line through `v`.
static func corner_angle_deg(doc: AssetDocument, id_a: int, id_b: int, v: int) -> float:
	var dir_a := edge_tangent_away(doc, id_a, v)
	var dir_b := edge_tangent_away(doc, id_b, v)
	if dir_a == Vector2.ZERO or dir_b == Vector2.ZERO:
		return 0.0
	return rad_to_deg(PI - absf(dir_a.angle_to(dir_b)))


## Unit direction this edge heads at endpoint `v`, pointing away from `v` into the edge -- read
## from `sample()` (the one place all curve math lives, see EdgeData's header) so a curved edge's
## true tangent is used, not its straight chord.
static func edge_tangent_away(doc: AssetDocument, edge_id: int, v: int) -> Vector2:
	var e := doc.edges.get_edge(edge_id)
	var pa := Vector2(doc.vertices.get_pos(e.a))
	var pb := Vector2(doc.vertices.get_pos(e.b))
	var pts := e.sample(pa, pb, 8)
	if v == e.a:
		return (pts[1] - pts[0]).normalized()
	return (pts[pts.size() - 2] - pts[pts.size() - 1]).normalized()
