class_name DuplicateScaleTool
extends Tool
## Click a face/edge/vertex selection, then this tool duplicates its whole connected shape (see
## TopologyOps.connected_component) as a live preview scaled around the shape's own center —
## default 1 grid unit smaller. Scroll adjusts the shrink amount, positive shrinks / negative grows
## bigger than the original (Alt+scroll = 0.1-unit decimal steps); right-click toggles between
## Uniform (scale-from-center) and Inset (true inward/outward offset — see
## TopologyOps.preview_scaled_geometry) scale modes. Enter or a left-click anywhere on the grid
## commits the duplicate as one undo step and emits `duplicated` so the shell can select the new
## geometry and restore whatever tool/mode was active before this one was picked. Esc cancels —
## nothing is written to the document until commit, so cancelling just drops the preview state.
## Backs two toolbar buttons (Snap / Free) sharing this one instance — ctx.dup_scale_free, forced by
## ToolController.set_active, picks whether the commit/preview rounds each vertex independently to
## the grid (Snap) or leaves every vertex at its exact fractional position, genuinely off-grid
## (Free) — see TopologyOps._snap_positions for the actual math.

signal duplicated(ids: Dictionary)

const DEFAULT_SHRINK := 1.0  # grid units — matches "scale down 1 unit" by default
const SHRINK_STEP := 1.0
const SHRINK_STEP_FINE := 0.1  # Alt+scroll

var _target: Dictionary = {}  # {"vertices":Array[int], "edges":Array[int], "faces":Array[int]}
var _center := Vector2.ZERO
var _radius := 0.0
var _mode: int = TopologyOps.ScaleMode.UNIFORM
var _shrink: float = DEFAULT_SHRINK


## Resolves the target from whatever's currently selected and shows the initial preview. No-op
## (no preview) if nothing is selected — editor_shell also guards the toolbar button itself so this
## is a defensive fallback, not the primary gate.
func activate() -> void:
	_mode = TopologyOps.ScaleMode.UNIFORM
	_shrink = DEFAULT_SHRINK
	_target = _resolve_target()
	if _target.is_empty():
		return
	var cr := TopologyOps.centroid_and_radius(ctx.doc, _target["vertices"])
	_center = cr["center"]
	_radius = cr["radius"]
	_refresh_preview()


func deactivate() -> void:
	_target = {}
	if ctx.canvas != null:
		ctx.canvas.clear_dup_scale_preview()


## Esc: drop the preview. Nothing was ever written to the document, so there's nothing to roll back.
func cancel() -> bool:
	if _target.is_empty():
		return false
	_target = {}
	if ctx.canvas != null:
		ctx.canvas.clear_dup_scale_preview()
	return true


func confirm() -> void:
	_commit()


## Any left-click on the grid commits at the current preview scale — the duplicate is always
## centered on the original, so the click location itself is irrelevant, just a commit trigger.
func on_pressed(_cell: Vector2i, _additive: bool) -> void:
	_commit()


## Right-click toggles Uniform <-> Inset scale mode mid-gesture.
func on_secondary(_cell: Vector2i) -> void:
	if _target.is_empty():
		return
	_mode = TopologyOps.ScaleMode.INSET if _mode == TopologyOps.ScaleMode.UNIFORM else TopologyOps.ScaleMode.UNIFORM
	_refresh_preview()


## Wheel while previewing: adjusts the shrink amount by 1 grid unit per notch, or 0.1 while Alt is
## held (decimal precision). Negative shrink grows the duplicate bigger than the original instead —
## only the shrink side is floor-clamped (so the duplicate never shrinks past a sliver); growth is
## unbounded.
func on_scroll(delta: int) -> void:
	if _target.is_empty():
		return
	var step := SHRINK_STEP_FINE if Input.is_key_pressed(KEY_ALT) else SHRINK_STEP
	_shrink = minf(_shrink + float(delta) * step, maxf(_radius - 0.1, 0.0))
	_refresh_preview()


func _commit() -> void:
	if _target.is_empty():
		return
	ctx.begin_change()
	var new_ids := TopologyOps.commit_duplicate_scaled(ctx.doc, _target, _center, _radius, _shrink, _mode, ctx.dup_scale_free)
	ctx.end_change()
	var nv: Array = new_ids["vertices"]
	var ne: Array = new_ids["edges"]
	var nf: Array = new_ids["faces"]
	DebugLog.line("[dup-scale] +%d faces, +%d edges, +%d vertices (shrink %.1f, %s)" % [
		nf.size(), ne.size(), nv.size(), _shrink,
		"inset" if _mode == TopologyOps.ScaleMode.INSET else "uniform"])
	_target = {}
	if ctx.canvas != null:
		ctx.canvas.clear_dup_scale_preview()
	duplicated.emit(new_ids)


func _refresh_preview() -> void:
	if ctx.canvas == null or ctx.doc == null or _target.is_empty():
		return
	var geo := TopologyOps.preview_scaled_geometry(ctx.doc, _target, _center, _radius, _shrink, _mode, ctx.dup_scale_free)
	ctx.canvas.set_dup_scale_preview(geo["faces"], geo["edges"], _mode)


## Test/introspection seam: the scale mode the next commit would use.
func current_mode() -> int:
	return _mode


## Test/introspection seam: the shrink amount (grid units) the next commit would use.
func current_shrink() -> float:
	return _shrink


## Test/introspection seam: the fixed radius (grid units) this gesture is scaling around.
func current_radius() -> float:
	return _radius


## Test/introspection seam: whether the next commit places vertices Free (exact fractional
## position, no rounding) instead of Snap (rounded to the grid) — forced by ToolController
## .set_active, not tool-local state.
func current_free() -> bool:
	return ctx.dup_scale_free


## Unions the connected "shape" (TopologyOps.connected_component) reachable from every currently
## selected vertex/edge/face into one combined target, so a multi-entity selection spanning several
## shapes duplicates all of them together rather than just the first seed found. Empty Dictionary if
## nothing is selected.
func _resolve_target() -> Dictionary:
	var vset: Dictionary[int, bool] = {}
	var eset: Dictionary[int, bool] = {}
	var fset: Dictionary[int, bool] = {}
	for kind in [SelectionModel.Kind.VERTEX, SelectionModel.Kind.EDGE, SelectionModel.Kind.FACE]:
		for id in ctx.selection.of_kind(kind):
			var comp := TopologyOps.connected_component(ctx.doc, kind, id)
			for v in comp["vertices"]:
				vset[int(v)] = true
			for e in comp["edges"]:
				eset[int(e)] = true
			for f in comp["faces"]:
				fset[int(f)] = true
	if vset.is_empty():
		return {}
	var vertices: Array[int] = []
	for v in vset:
		vertices.append(int(v))
	var edges: Array[int] = []
	for e in eset:
		edges.append(int(e))
	var faces: Array[int] = []
	for f in fset:
		faces.append(int(f))
	return {"vertices": vertices, "edges": edges, "faces": faces}
