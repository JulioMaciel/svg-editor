class_name SketchStroke
extends RefCounted
## Deterministic hand-drawn perturbation of a base world-space (grid-cell) polyline. Pure; no
## UI/Settings access — the testable heart of "Handmade-like lines" (see CLAUDE.md/TODO.md). Both
## CanvasView (on-screen preview) and SvgExporter (export) call `passes()` over the SAME base
## points (straight chord, or an already-sampled curve via EdgeData.sample) so preview and export
## always render identically; the seed is derived from the edge id so a redraw never "swims".

const _MAX_SEGMENT_LEN := 0.5  # cells; longer base segments get subdivided before jittering
const _MIN_STEPS := 1
const _MAX_STEPS := 16


## Returns `passes_n` perturbed polylines (each pinned at `base`'s endpoints, so adjacent edges
## still meet at shared corners) derived from `base`. `roughness` is per-point jitter magnitude,
## `bowing` a perpendicular bow across the whole span — both in grid cells. `seed` should be stable
## per-edge (its edge id) so repeated calls with the same inputs are pixel-identical. Returns
## `[base.duplicate()]` unperturbed when both `roughness` and `bowing` are zero (the solid line
## fast path every caller should check first via `EdgeData.is_sketchy()`/`OutlineStyle.is_sketchy()`).
static func passes(base: PackedVector2Array, roughness: float, bowing: float, passes_n: int, seed: int) -> Array[PackedVector2Array]:
	if roughness <= 0.0 and bowing <= 0.0:
		var solid: Array[PackedVector2Array] = [base.duplicate()]
		return solid
	var out: Array[PackedVector2Array] = []
	for p in maxi(1, passes_n):
		out.append(_one_pass(base, roughness, bowing, seed, p))
	return out


static func _one_pass(base: PackedVector2Array, roughness: float, bowing: float, seed: int, pass_idx: int) -> PackedVector2Array:
	var dense := _densify(base)
	var n := dense.size()
	if n < 2:
		return dense
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed, pass_idx])
	var span := dense[n - 1] - dense[0]
	var normal := Vector2(-span.y, span.x).normalized() if span.length_squared() > 0.0001 else Vector2.ZERO
	# One half-sine perpendicular bend across the whole edge — a consistent lean per (edge, pass)
	# rather than a per-point wobble, so it reads as a single bowed stroke, not noise.
	var bow_sign := 1.0 if rng.randf() < 0.5 else -1.0
	var out := PackedVector2Array()
	out.resize(n)
	out[0] = dense[0]
	out[n - 1] = dense[n - 1]
	for i in range(1, n - 1):
		var t := float(i) / float(n - 1)
		var p := dense[i] + normal * (sin(t * PI) * bowing * bow_sign)
		if roughness > 0.0:
			p += Vector2(rng.randfn(0.0, roughness * 0.5), rng.randfn(0.0, roughness * 0.5))
		out[i] = p
	return out


## Subdivides each segment of `base` into sub-segments no longer than `_MAX_SEGMENT_LEN` cells (so
## jitter has room to read as "hand-drawn" rather than just bent corners at the original vertices),
## clamped to a sane per-segment step count. A no-op for already-fine input (e.g. a sampled curve).
static func _densify(base: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	if base.is_empty():
		return out
	out.append(base[0])
	for i in base.size() - 1:
		var a := base[i]
		var b := base[i + 1]
		var steps := clampi(int(a.distance_to(b) / _MAX_SEGMENT_LEN), _MIN_STEPS, _MAX_STEPS)
		for s in range(1, steps + 1):
			out.append(a.lerp(b, float(s) / float(steps)))
	return out
