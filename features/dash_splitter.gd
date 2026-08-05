class_name DashSplitter
extends RefCounted
## Splits a base polyline into "on" sub-polylines for a dash pattern, by walking cumulative arc
## length and alternating `dash_length`/`dash_gap` runs starting at `base[0]` (phase 0 — always
## deterministic, no seed needed unlike SketchStroke). Pure; no UI/Settings/domain-class access,
## same independence as SketchStroke. Both CanvasView (on-screen) and SvgExporter (export) call
## `split()` over the same base points so preview and export stay identical.


## Returns one polyline per "on" (dash) run. `dash_length<=0 or dash_gap<=0` (or a degenerate
## `base`) is the solid fast path: `[base.duplicate()]` unchanged — every caller should check
## `EdgeData.is_dashed()`/`OutlineStyle.is_dashed()` first, same convention as SketchStroke's own
## `roughness<=0 and bowing<=0` shortcut.
static func split(base: PackedVector2Array, dash_length: float, dash_gap: float) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if dash_length <= 0.0 or dash_gap <= 0.0 or base.size() < 2:
		out.append(base.duplicate())
		return out
	var on := true
	var remaining := dash_length
	var current := PackedVector2Array()
	current.append(base[0])
	for i in base.size() - 1:
		var seg_start := base[i]
		var seg_end := base[i + 1]
		var seg_len := seg_start.distance_to(seg_end)
		if seg_len <= 0.0:
			continue
		var covered := 0.0
		while seg_len - covered > 0.000001:
			var step := minf(remaining, seg_len - covered)
			covered += step
			remaining -= step
			var point := seg_start.lerp(seg_end, covered / seg_len)
			if on:
				current.append(point)
			if remaining <= 0.000001:
				if on:
					out.append(current)
					current = PackedVector2Array()
				else:
					current = PackedVector2Array()
					current.append(point)
				on = not on
				remaining = dash_length if on else dash_gap
	if on and current.size() >= 2:
		out.append(current)
	return out


static func arc_length(pts: PackedVector2Array) -> float:
	var total := 0.0
	for i in pts.size() - 1:
		total += pts[i].distance_to(pts[i + 1])
	return total
