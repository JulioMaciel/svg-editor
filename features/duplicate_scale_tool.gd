class_name DuplicateScaleTool
extends Tool
## Click a face/edge/vertex selection, then this tool duplicates its whole connected shape (see
## TopologyQueries.connected_component) as a live preview scaled around the shape's own center —
## default 1 grid unit smaller. Scroll adjusts the shrink amount, positive shrinks / negative grows
## bigger than the original (Alt+scroll = 0.1-unit decimal steps); right-click toggles between
## Uniform (scale-from-center) and Inset (true inward/outward offset — see
## ScaleOps.preview_scaled_geometry) scale modes. Enter or a left-click anywhere on the grid
## commits the duplicate as one undo step and emits `duplicated` so the shell can select the new
## geometry and restore whatever tool/mode was active before this one was picked. Esc cancels —
## nothing is written to the document until commit, so cancelling just drops the preview state.
## Backs the single Dup Scale toolbar button — ctx.dup_scale_free defaults false (Snap: every vertex
## rounded to the grid) on each activate(), and DupScalePanel's "Decimal Grid" checkbox flips it live
## via set_free() (Free: every vertex left at its exact fractional position, genuinely off-grid) —
## see ScaleOps._snap_positions for the actual math.

signal duplicated(ids: Dictionary)

const DEFAULT_SHRINK := 1.0  # grid units — matches "scale down 1 unit" by default
const SHRINK_STEP := 1.0
const SHRINK_STEP_FINE := 0.1  # Alt+scroll

var _target: Dictionary = {}  # {"vertices":Array[int], "edges":Array[int], "faces":Array[int]}
var _center := Vector2.ZERO
var _radius := 0.0
var _mode: int = ScaleOps.ScaleMode.UNIFORM
var _shrink: float = DEFAULT_SHRINK


## Resolves the target from whatever's currently selected and shows the initial preview. No-op
## (no preview) if nothing is selected — editor_shell also guards the toolbar button itself so this
## is a defensive fallback, not the primary gate.
func activate() -> void:
	_mode = ScaleOps.ScaleMode.UNIFORM
	_shrink = DEFAULT_SHRINK
	_target = _resolve_target()
	if _target.is_empty():
		return
	var cr := ScaleOps.centroid_and_radius(ctx.doc, _target["vertices"])
	_center = cr["center"]
	_radius = cr["radius"]
	_refresh_preview()


func deactivate() -> void:
	_target = {}
	if ctx.canvas != null:
		ctx.canvas.previews.clear_dup_scale()


## Esc: drop the preview. Nothing was ever written to the document, so there's nothing to roll back.
func cancel() -> bool:
	if _target.is_empty():
		return false
	_target = {}
	if ctx.canvas != null:
		ctx.canvas.previews.clear_dup_scale()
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
	_mode = ScaleOps.ScaleMode.INSET if _mode == ScaleOps.ScaleMode.UNIFORM else ScaleOps.ScaleMode.UNIFORM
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
	ctx.begin_change("Duplicate begin_change() scale")
	var new_ids := ScaleOps.commit_duplicate_scaled(ctx.doc, _target, _center, _radius, _shrink, _mode, ctx.dup_scale_free)
	ctx.end_change()
	var nv: Array = new_ids["vertices"]
	var ne: Array = new_ids["edges"]
	var nf: Array = new_ids["faces"]
	DebugLog.line("[dup-scale] +f=%d +e=%d +v=%d shrink=%s mode=%s free=%s" % [
		nf.size(), ne.size(), nv.size(), DebugLog.num(_shrink),
		DebugLog.enum_name(ScaleOps.ScaleMode.keys(), _mode), ctx.dup_scale_free])
	DebugLog.verbose_line("[dup-scale] in=%s out=%s" % [DebugLog.ids("f", _target.get("faces", []) as Array), DebugLog.ids("f", nf)])
	_target = {}
	if ctx.canvas != null:
		ctx.canvas.previews.clear_dup_scale()
	duplicated.emit(new_ids)


func _refresh_preview() -> void:
	if ctx.canvas == null or ctx.doc == null or _target.is_empty():
		return
	var geo := ScaleOps.preview_scaled_geometry(ctx.doc, _target, _center, _radius, _shrink, _mode, ctx.dup_scale_free)
	ctx.canvas.previews.set_dup_scale(geo["faces"], geo["edges"], _mode)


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
## position, no rounding) instead of Snap (rounded to the grid) — driven by DupScalePanel's
## checkbox via set_free(), not tool-local state.
func current_free() -> bool:
	return ctx.dup_scale_free


## DupScalePanel's "Decimal Grid" checkbox — live-toggles Snap/Free and refreshes the preview so the
## canvas reflects the new placement immediately, same "no undo until commit" preview as scroll/
## right-click.
func set_free(v: bool) -> void:
	ctx.dup_scale_free = v
	_refresh_preview()


## Unions the connected "shape" (TopologyQueries.connected_component) reachable from every currently
## selected vertex/edge/face into one combined target, so a multi-entity selection spanning several
## shapes duplicates all of them together rather than just the first seed found. Empty Dictionary if
## nothing is selected.
func _resolve_target() -> Dictionary:
	return TopologyQueries.selection_target(ctx.doc, ctx.selection)
