class_name SkinTonePalette
extends RefCounted
## Pure, deterministic sampling of a plausible human skin-tone color across a light->dark range --
## backs Atlas Export's per-creature color-variant baking (AtlasExportCoordinator, see
## .claude/docs/CREATURE_COLOR_VARIANTS.md). No Node/UI/RNG-state dependency: same (t, jitter_seed)
## always yields the same Color, so re-exporting an unchanged asset bakes byte-identical pixels.
##
## Anchor-interpolation, not a naive random RGB/HSV box: skin occupies a narrow band of color
## space, so a straight random sample escapes it easily (grays/greens/purples). Anchors are a
## curated set of real light->dark skin-tone reference swatches; base_color(t) lerps across
## adjacent anchors. Placeholder swatches -- tune freely, this is content, not architecture.

const _ANCHORS: PackedColorArray = [
	Color("ffe0bd"), Color("ffcd94"), Color("eac086"),
	Color("c68642"), Color("8d5524"), Color("5c3317"),
]

const _HUE_JITTER := 0.02  # +/- fraction of the full hue circle (~7 degrees)
const _SAT_JITTER := 0.05
const _VAL_JITTER := 0.04


## Pure base interpolation, no jitter -- exposed separately so it's exactly testable at t=0/0.5/1.
static func base_color(t: float) -> Color:
	var ct: float = clampf(t, 0.0, 1.0)
	var segments: int = _ANCHORS.size() - 1
	var scaled: float = ct * float(segments)
	var i: int = clampi(int(scaled), 0, segments - 1)
	var local_t: float = scaled - float(i)
	return _ANCHORS[i].lerp(_ANCHORS[i + 1], local_t)


## Stratified-sample entry point: base_color(t) plus a small deterministic HSV jitter seeded by
## `jitter_seed`, so distinct variants at the same `t` never land on an identical color while every
## call with the same (t, jitter_seed) pair stays pixel-identical (Atlas Export re-bake determinism).
static func sample(t: float, jitter_seed: int) -> Color:
	var base: Color = base_color(t)
	var rng := RandomNumberGenerator.new()
	rng.seed = jitter_seed
	var h: float = fmod(base.h + rng.randf_range(-_HUE_JITTER, _HUE_JITTER) + 1.0, 1.0)
	var s: float = clampf(base.s + rng.randf_range(-_SAT_JITTER, _SAT_JITTER), 0.0, 1.0)
	var v: float = clampf(base.v + rng.randf_range(-_VAL_JITTER, _VAL_JITTER), 0.0, 1.0)
	return Color.from_hsv(h, s, v, base.a)
