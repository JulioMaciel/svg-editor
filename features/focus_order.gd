class_name FocusOrder
extends RefCounted
## Focus Bench ordering (.claude/docs/FOCUS_BENCH.md): the asset's visible shapes as rows, grouped into similarity clusters
## (fill colour + area, one weight), plus the "too small" rule. Pure -- no UI, no history, never mutates the document.
##
## A row is one SHAPE (a compound's primary stands for all its parts): {id, members, area, color, bbox, layer}. Area is in
## cells^2 summed over the members (`GridFilter.stats`); the colour is the largest member's fill (a gradient reads as the
## mean of its stops).

## Colour weight default (0..1); the rest is the area weight.
const DEFAULT_COLOR_WEIGHT := 0.7
## A face whose area is below this many cells^2 never counts as "bigger" in the log ratio (guards log(0)).
const AREA_FLOOR := 0.0001
## Leader clustering: two shapes join one cluster when `distance` is at most this.
const CLUSTER_RADIUS := 0.12
## "Too small" default: below this share of the median area of the focus set.
const DEFAULT_SMALL_PCT := 0.1
## Ratio of two areas that reads as fully different on the area axis (1.0 = 8x).
const AREA_SPAN := 8.0


## One row per visible shape, in doc order. Layer Outline shapes are skipped (the Layers panel hides them too).
static func rows(doc: AssetDocument) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if doc == null or doc.is_svg():
		return out
	var stats: Dictionary[int, Dictionary] = {}
	for r in GridFilter.stats(doc):
		stats[int(r["id"])] = r
	var parts: Dictionary = TopologyOps.parts_by_primary(doc)
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if not _is_shape(doc, fid, f):
			continue
		var members: Array[int] = [fid]
		for p in parts.get(fid, []):
			members.append(int(p))
		var area := 0.0
		var bbox := Rect2()
		var best_area := -1.0
		var color := f.fill
		var first := true
		for m in members:
			var row: Dictionary = stats.get(m, {})
			if row.is_empty():
				continue
			var a: float = row["area"]
			area += a
			var bb: Rect2 = row["bbox"]
			bbox = bb if first else bbox.merge(bb)
			first = false
			if a > best_area:
				best_area = a
				color = fill_color(doc.faces.get_face(m))
		out.append({"id": fid, "members": members, "area": area, "color": color, "bbox": bbox, "layer": f.layer})
	return out


## True when `doc` has at least one shape `rows` would list (the toolbar gate: cheaper than building the rows).
static func has_shapes(doc: AssetDocument) -> bool:
	if doc == null or doc.is_svg():
		return false
	for fid in doc.faces.ids():
		if _is_shape(doc, fid, doc.faces.get_face(fid)):
			return true
	return false


static func _is_shape(doc: AssetDocument, fid: int, f: FaceData) -> bool:
	return f.part_of == -1 and not f.layer_outline and ShapeVisibility.face_visible(doc, fid)


## The one colour a face reads as: its fill, or the mean of its gradient's stops.
static func fill_color(f: FaceData) -> Color:
	if f.gradient == null or f.gradient.stops.is_empty():
		return f.fill
	var sum := Color(0, 0, 0, 0)
	for s in f.gradient.stops:
		sum += s.color
	return sum / float(f.gradient.stops.size())


## 0 = identical .. ~1 = unrelated. `w` is the colour weight (0..1): colour distance is on ColorMetric's 0..2 scale halved;
## area is the log ratio of the two areas, 1.0 at `AREA_SPAN`x.
static func distance(a: Dictionary, b: Dictionary, w: float) -> float:
	var dc: float = clampf(ColorMetric.distance(a["color"], b["color"]) / 2.0, 0.0, 1.0)
	var aa: float = maxf(float(a["area"]), AREA_FLOOR)
	var ab: float = maxf(float(b["area"]), AREA_FLOOR)
	var da: float = clampf(absf(log(aa / ab)) / log(AREA_SPAN), 0.0, 1.0)
	return w * dc + (1.0 - w) * da


## Rows grouped into clusters of `{ids: Array[int]}` (shape ids), greedy leader clustering with the biggest shape leading,
## then chained so each cluster is the nearest unvisited one to the previous. Deterministic (ids break ties).
static func clusters(rows_in: Array[Dictionary], w: float = DEFAULT_COLOR_WEIGHT) -> Array[Dictionary]:
	var order: Array[Dictionary] = rows_in.duplicate()
	order.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if not is_equal_approx(float(x["area"]), float(y["area"])):
			return float(x["area"]) > float(y["area"])
		return int(x["id"]) < int(y["id"]))
	var leaders: Array[Dictionary] = []
	var groups: Array[Array] = []
	for r in order:
		var home := -1
		var best := CLUSTER_RADIUS
		for i in leaders.size():
			var d := distance(leaders[i], r, w)
			if d <= best:
				best = d
				home = i
		if home == -1:
			leaders.append(r)
			var g: Array = [r]
			groups.append(g)
		else:
			groups[home].append(r)
	return _chain(leaders, groups, w)


static func _chain(leaders: Array[Dictionary], groups: Array[Array], w: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var left: Array[int] = []
	for i in leaders.size():
		left.append(i)
	var cur := -1
	while not left.is_empty():
		var pick := 0
		if cur != -1:
			var best := INF
			for k in left.size():
				var d := distance(leaders[cur], leaders[left[k]], w)
				if d < best:
					best = d
					pick = k
		cur = left[pick]
		left.remove_at(pick)
		var ids: Array[int] = []
		for r in groups[cur]:
			ids.append(int((r as Dictionary)["id"]))
		out.append({"ids": ids})
	return out


## Index of the cluster holding any of `selected` (shape or face ids -- a part counts for its primary), else 0.
static func start_index(doc: AssetDocument, cl: Array[Dictionary], selected: Array[int]) -> int:
	if doc == null:
		return 0
	var want: Dictionary[int, bool] = {}
	for fid in selected:
		want[TopologyOps.compound_primary(doc, fid)] = true
	for i in cl.size():
		for id in cl[i]["ids"]:
			if want.has(int(id)):
				return i
	return 0


## Shape ids of `focus` whose area is below `pct` x the median area of `focus`. A lone shape is never small.
static func small(rows_in: Array[Dictionary], focus: Array[int], pct: float) -> Array[int]:
	var by_id: Dictionary[int, float] = {}
	for r in rows_in:
		by_id[int(r["id"])] = float(r["area"])
	var areas: Array[float] = []
	for id in focus:
		if by_id.has(id):
			areas.append(by_id[id])
	var out: Array[int] = []
	if areas.size() < 2:
		return out
	areas.sort()
	var mid := areas.size() / 2
	var median: float = areas[mid] if areas.size() % 2 == 1 else (areas[mid - 1] + areas[mid]) / 2.0
	for id in focus:
		if by_id.has(id) and by_id[id] < pct * median:
			out.append(id)
	return out


## The union of the bboxes of shape `ids` (cells), or an empty Rect2.
static func bbox(rows_in: Array[Dictionary], ids: Array[int]) -> Rect2:
	var want: Dictionary[int, bool] = {}
	for id in ids:
		want[id] = true
	var out := Rect2()
	var first := true
	for r in rows_in:
		if want.has(int(r["id"])):
			var bb: Rect2 = r["bbox"]
			out = bb if first else out.merge(bb)
			first = false
	return out


## The row for shape `id`, or {}.
static func row_of(rows_in: Array[Dictionary], id: int) -> Dictionary:
	for r in rows_in:
		if int(r["id"]) == id:
			return r
	return {}
