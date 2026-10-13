class_name FocusSession
extends RefCounted
## Focus Bench state (.claude/docs/FOCUS_BENCH.md): the similarity clusters, the current step, the focus set, the per-tab
## operands / picks and the scratch clone the After pane shows. Plain data + pure bookkeeping -- no UI, no history; the
## controller reads and writes it and owns every document mutation.
##
## Ids are SHAPE ids (a compound's primary). The clusters keep their ORIGINAL membership; `sync` filters what no longer
## exists and brings back what an undo restored, so the walk never reshuffles under the user's hands.

var weight: float = FocusOrder.DEFAULT_COLOR_WEIGHT
var small_pct: float = FocusOrder.DEFAULT_SMALL_PCT
var dim_alpha: float = 0.5
var show_all: bool = false

var rows: Array[Dictionary] = []
var clusters: Array[Dictionary] = []  ## {ids: Array[int]} -- original membership
var step: int = 0
var focus: Array[int] = []
var marks: Array[int] = []  ## Select tab: the shapes suggested for removal (red)
var targets: Dictionary[int, int] = {}  ## tab -> picked target / cutter shape id
var verts: Array[int] = []  ## Bridge corners

var clone: AssetDocument = null
var base_snap: Dictionary = {}
var clone_dirty: bool = false

var _operands: Dictionary[int, Array] = {}  ## tab -> Array[int] (subset of `focus`)
var _dropped: Dictionary[int, bool] = {}  ## ids `sync` removed from the focus (an undo may bring them back)


## Builds rows + clusters from `doc` and opens the cluster holding `selected` (else the first).
func build(doc: AssetDocument, selected: Array[int]) -> void:
	rows = FocusOrder.rows(doc)
	clusters = FocusOrder.clusters(rows, weight)
	step_to(FocusOrder.start_index(doc, clusters, selected), doc)


func count() -> int:
	return clusters.size()


## Opens cluster `i` (clamped): focus = its live shapes, operands = all of them, marks recomputed, picks cleared.
func step_to(i: int, doc: AssetDocument) -> void:
	step = clampi(i, 0, maxi(clusters.size() - 1, 0))
	focus = []
	_dropped.clear()
	if not clusters.is_empty():
		for id in clusters[step]["ids"]:
			if doc != null and doc.faces.has(int(id)):
				focus.append(int(id))
	reset_operands()
	targets.clear()
	verts.clear()
	recompute_marks()


func reset_operands() -> void:
	_operands.clear()


## The shapes tab `tab` acts on: every focus shape unless the user narrowed it.
func operands_of(tab: int) -> Array[int]:
	if not _operands.has(tab):
		return focus.duplicate()
	var out: Array[int] = []
	for id in _operands[tab]:
		if focus.has(int(id)):
			out.append(int(id))
	return out


func toggle_operand(tab: int, id: int) -> void:
	if not focus.has(id):
		return
	var cur: Array[int] = operands_of(tab)
	if cur.has(id):
		cur.erase(id)
	else:
		cur.append(id)
	_operands[tab] = cur


func set_all(tab: int) -> void:
	_operands.erase(tab)


func set_none(tab: int) -> void:
	_operands[tab] = [] as Array[int]


## Ctrl+click: adds a shape outside the focus (every tab's operands then include it) or removes one from it.
func toggle_focus(id: int) -> void:
	if focus.has(id):
		focus.erase(id)
		for tab in _operands.keys():
			(_operands[tab] as Array).erase(id)
		marks.erase(id)
	else:
		for tab in _operands.keys():
			(_operands[tab] as Array).append(id)
		focus.append(id)
	recompute_marks()


## Re-derives the red removal suggestions (area < small_pct x median of the focus).
func recompute_marks() -> void:
	marks = FocusOrder.small(rows, focus, small_pct)


func toggle_mark(id: int) -> void:
	if not focus.has(id):
		return
	if marks.has(id):
		marks.erase(id)
	else:
		marks.append(id)


## Re-reads the live document after any change to it (Accept, undo, a Layers-panel edit): drops vanished ids, restores the
## ones an undo brought back, refreshes rows, and drops picks that no longer exist. `adopt` = ids minted by the change that
## join the focus.
func sync(doc: AssetDocument, adopt: Array[int] = []) -> void:
	rows = FocusOrder.rows(doc)
	var kept: Array[int] = []
	for id in focus:
		if doc.faces.has(id):
			kept.append(id)
		else:
			_dropped[id] = true
	for id in _dropped.keys():
		if doc.faces.has(id) and not kept.has(id):
			kept.append(id)
			_dropped.erase(id)
	for id in adopt:
		if doc.faces.has(id) and not kept.has(id):
			kept.append(id)
	focus = kept
	for tab in _operands.keys():
		var keep: Array[int] = []
		for id in _operands[tab]:
			if doc.faces.has(int(id)):
				keep.append(int(id))
		_operands[tab] = keep
	for tab in targets.keys():
		if not doc.faces.has(targets[tab]):
			targets.erase(tab)
	var live_verts: Array[int] = []
	for v in verts:
		if doc.vertices.has(v):
			live_verts.append(v)
	verts = live_verts
	var live_marks: Array[int] = []
	for id in marks:
		if focus.has(id):
			live_marks.append(id)
	marks = live_marks


## Every face the dim must keep fully visible: the focus shapes with their parts.
func keep_faces(doc: AssetDocument) -> PackedInt32Array:
	var out := PackedInt32Array()
	for id in focus:
		for fid in TopologyOps.shape_component(doc, id)["faces"]:
			out.append(int(fid))
	return out


func bbox() -> Rect2:
	return FocusOrder.bbox(rows, focus)


# --- The After clone --------------------------------------------------------------------------------------------

## Snapshots `live` (without its reference picture) and restores a fresh clone from it.
func reclone(live: AssetDocument) -> void:
	base_snap = live.snapshot()
	base_snap["reference"] = {}
	if clone == null:
		clone = AssetDocument.new()
	clone.restore(base_snap)
	clone_dirty = false


## The pristine clone: restored from the cached snapshot only when a preview dirtied it.
func fresh_clone() -> AssetDocument:
	if clone == null:
		clone = AssetDocument.new()
		clone_dirty = true
	if clone_dirty:
		clone.restore(base_snap)
		clone_dirty = false
	return clone
