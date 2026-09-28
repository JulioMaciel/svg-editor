class_name ColorMetric
extends RefCounted
## The editor's one colour distance: Grid Filter's and SVG Filter's colour chips, Similar Colors'
## suggestions (`GridFilter`, `SvgFilter`, `SvgColorSuggest`) and TextureLibrary's marker-colour
## matching all measure with it. Pure static, no state.
##
## Plain Euclidean RGBA distance, 0 .. 2.0 across the full range. Euclidean on purpose: a ball is
## convex, so any weighted average of colours within `tol` of an anchor is itself within `tol` of it
## (`SvgColorSuggest._weighted_average` relies on that).

## Absorbs import colour drift and nothing more (ShaderCodegen.EPSILON's value): two fills this close
## read as the same colour.
const DEFAULT_TOLERANCE := 0.02
const MIN_TOLERANCE := 0.0
const MAX_TOLERANCE := 0.35


static func distance(a: Color, b: Color) -> float:
	return sqrt(pow(a.r - b.r, 2) + pow(a.g - b.g, 2) + pow(a.b - b.b, 2) + pow(a.a - b.a, 2))
