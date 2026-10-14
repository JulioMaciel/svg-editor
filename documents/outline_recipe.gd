class_name OutlineRecipe
extends RefCounted
## A layer's Layer Outline settings -- everything "Add Layer Outline" / "Update Outline" / the Layer Outline
## panel regenerate the outline from (see .claude/docs/LAYER_OUTLINES.md). It lives on the LAYER
## (`LayerData.outline`), not on the outline's faces, so Update genuinely overwrites a hand repaint too and
## the settings outlive the outline being deleted. Plain data + sparse JSON + value semantics; the
## geometry is `LayerOutline`'s.
##
## Rings: `rings[0]` is the rim next to the art, every further ring wraps the one before it (its own
## width, its own colour). Always at least one.
##
## Every distance is in grid cells ("units"), never export pixels, so an asset rescale (Fit Canvas scales the recipe
## with the art) or a `px_per_cell` change keeps the rim in step with it. The defaults are the plain dark round rim the
## feature shipped with (0.3 cells = 5 px at 16 px/cell), and
## `write_json` writes only what differs from them -- absent keys keep every existing document
## byte-identical, so no format bump (the outline precedent). Ring 0 keeps its original flat keys
## (`outline_width_cells`, `outline_color`); everything else is a new `outline_*` key beside them.

## What to do with an enclosed gap of the silhouette (the inside of a belt ring, a donut's hole).
## AUTO = fill one narrower than the ring's own width, the original rule.
enum GapFill { AUTO, KEEP, FILL_ALL, UP_TO }

## What to do with a CRACK of the rim: the thin V left where two shapes of the art meet on the silhouette.
## OFF = the rim traces every crease (the original). AUTO = bridge every crack whose opening is under 3x the ring's own
## width. UP_TO = bridge those under `cracks_cells`. `CrackSeal`.
enum Cracks { OFF, AUTO, UP_TO }

const MAX_RINGS := 4
const MIN_WIDTH_CELLS := 0.02
const MAX_WIDTH_CELLS := 4.0
const WIDTH_STEP_CELLS := 0.05  ## a spin arrow click
const WIDTH_PRECISION := 0.01  ## what a typed width snaps to (a stored 0.3125 must survive being seeded into a spin)
## Shown after every outline width: grid units = cells, never export pixels.
const UNIT_SUFFIX := " u"
const DEFAULT_WIDTH_CELLS := 0.3
const DEFAULT_COLOR := Color("0a0906")
## Round, not FaceData.OutlineJoin's own zero (MITER): the rim is a Minkowski sum with a disk.
const DEFAULT_JOIN := FaceData.OutlineJoin.ROUND
const DEFAULT_GAP_FILL_CELLS := 0.15
const MAX_GAP_FILL_CELLS := 4.0
const DEFAULT_CRACKS_CELLS := 1.0
const MAX_CRACKS_CELLS := 4.0
const MAX_MERGE_CELLS := 4.0
const MAX_MIN_PIECE_CELLS2 := 16.0
## 0 = trace the art as exactly as the fitter can, 1 = smoothest. The middle is the original fit.
const DEFAULT_SMOOTHNESS := 0.5

## One rim: `width_cells` of paint in `color`, wrapped around everything inside it.
class Ring extends RefCounted:
	var width_cells: float
	var color: Color

	func _init(p_width_cells: float = OutlineRecipe.DEFAULT_WIDTH_CELLS, p_color: Color = OutlineRecipe.DEFAULT_COLOR) -> void:
		width_cells = p_width_cells
		color = p_color

	func duplicate() -> Ring:
		return Ring.new(width_cells, color)

	func equals(other: Ring) -> bool:
		return is_equal_approx(width_cells, other.width_cells) and color == other.color


var rings: Array[Ring] = [Ring.new()]
var join: int = DEFAULT_JOIN  # FaceData.OutlineJoin
var gap_fill: int = GapFill.AUTO
var gap_fill_cells: float = DEFAULT_GAP_FILL_CELLS  # only read while gap_fill == UP_TO
var cracks: int = Cracks.OFF
var cracks_cells: float = DEFAULT_CRACKS_CELLS  # the widest opening bridged; only read while cracks == UP_TO
## Pieces of art closer than this fuse into one outline and concave notches narrower than it fill in
## (a morphological close of the art before the rim is grown). 0 = off.
var merge_cells: float = 0.0
## Separate pieces of art smaller than this (cells^2, after any merge) get no rim. 0 = off.
var min_piece_cells2: float = 0.0
var smoothness: float = DEFAULT_SMOOTHNESS
## Mint each ring as a BAND around what it wraps (one face whose hole rings are the art, `LayerOutline._band`) instead
## of a solid silhouette behind it, so translucent art no longer shows the outline colour through it.
var band: bool = false
var include_sublayers: bool = true
var include_outlines: bool = true
var include_lines: bool = true


func duplicate() -> OutlineRecipe:
	var r := OutlineRecipe.new()
	r.rings.clear()
	for ring in rings:
		r.rings.append(ring.duplicate())
	r.join = join
	r.gap_fill = gap_fill
	r.gap_fill_cells = gap_fill_cells
	r.cracks = cracks
	r.cracks_cells = cracks_cells
	r.merge_cells = merge_cells
	r.min_piece_cells2 = min_piece_cells2
	r.smoothness = smoothness
	r.band = band
	r.include_sublayers = include_sublayers
	r.include_outlines = include_outlines
	r.include_lines = include_lines
	return r


## Resizes every distance by `factor` (areas by factor^2) -- an asset rescale (`TopologyOps.scale_whole_document`)
## carries the recipe with the art. Unclamped; `normalized()` clamps at generation.
func scale(factor: float) -> void:
	for ring in rings:
		ring.width_cells *= factor
	gap_fill_cells *= factor
	cracks_cells *= factor
	merge_cells *= factor
	min_piece_cells2 *= factor * factor


func equals(other: OutlineRecipe) -> bool:
	return _same(other, true)


## Whether `other` generates the same GEOMETRY -- every field but the ring colours. Applying a recipe
## that only differs in colour recolours the outline instead of regenerating it, so a hand-edited
## outline survives.
func geometry_equals(other: OutlineRecipe) -> bool:
	return _same(other, false)


func _same(other: OutlineRecipe, with_colors: bool) -> bool:
	if other == null or rings.size() != other.rings.size():
		return false
	for i in rings.size():
		if not is_equal_approx(rings[i].width_cells, other.rings[i].width_cells):
			return false
		if with_colors and rings[i].color != other.rings[i].color:
			return false
	return join == other.join and gap_fill == other.gap_fill \
		and is_equal_approx(gap_fill_cells, other.gap_fill_cells) \
		and cracks == other.cracks and is_equal_approx(cracks_cells, other.cracks_cells) \
		and is_equal_approx(merge_cells, other.merge_cells) \
		and is_equal_approx(min_piece_cells2, other.min_piece_cells2) \
		and is_equal_approx(smoothness, other.smoothness) and band == other.band \
		and include_sublayers == other.include_sublayers \
		and include_outlines == other.include_outlines \
		and include_lines == other.include_lines


## What this outline IS in a few words -- "0.3 u", "0.3 + 0.1 u" for stacked rings, then the corner style when it
## is not the default round ("0.3 u, miter"): the Layers row badge's tooltip.
func summary() -> String:
	var widths := PackedStringArray()
	for ring in rings:
		widths.append(String.num(ring.width_cells, 3).trim_suffix(".0"))
	var text := "%s u" % " + ".join(widths)
	if join == FaceData.OutlineJoin.MITER:
		text += ", miter"
	elif join == FaceData.OutlineJoin.BEVEL:
		text += ", bevel"
	if cracks != Cracks.OFF:
		text += ", cracks sealed"
	if band:
		text += ", band"
	return text


## A copy with every value clamped into its legal range -- what `LayerOutline.plan` actually runs on, so
## a hand-edited document or a stray spin value can never reach the geometry.
func normalized() -> OutlineRecipe:
	var r := duplicate()
	while r.rings.size() > MAX_RINGS:
		r.rings.pop_back()
	if r.rings.is_empty():
		r.rings.append(Ring.new())
	for ring in r.rings:
		ring.width_cells = clampf(ring.width_cells, MIN_WIDTH_CELLS, MAX_WIDTH_CELLS)
	if r.join != FaceData.OutlineJoin.MITER and r.join != FaceData.OutlineJoin.ROUND \
			and r.join != FaceData.OutlineJoin.BEVEL:
		r.join = DEFAULT_JOIN
	if r.gap_fill < GapFill.AUTO or r.gap_fill > GapFill.UP_TO:
		r.gap_fill = GapFill.AUTO
	r.gap_fill_cells = clampf(r.gap_fill_cells, MIN_WIDTH_CELLS, MAX_GAP_FILL_CELLS)
	if r.cracks < Cracks.OFF or r.cracks > Cracks.UP_TO:
		r.cracks = Cracks.OFF
	r.cracks_cells = clampf(r.cracks_cells, MIN_WIDTH_CELLS, MAX_CRACKS_CELLS)
	r.merge_cells = clampf(r.merge_cells, 0.0, MAX_MERGE_CELLS)
	r.min_piece_cells2 = clampf(r.min_piece_cells2, 0.0, MAX_MIN_PIECE_CELLS2)
	r.smoothness = clampf(r.smoothness, 0.0, 1.0)
	return r


## Sparse: writes into the layer's own dictionary only what differs from the defaults.
func write_json(d: Dictionary) -> void:
	var base := rings[0]
	if not is_equal_approx(base.width_cells, DEFAULT_WIDTH_CELLS):
		d["outline_width_cells"] = base.width_cells
	if base.color != DEFAULT_COLOR:
		d["outline_color"] = base.color.to_html(true)
	if rings.size() > 1:
		var extra: Array[Dictionary] = []
		for i in range(1, rings.size()):
			extra.append({"width_cells": rings[i].width_cells, "color": rings[i].color.to_html(true)})
		d["outline_rings"] = extra
	if join != DEFAULT_JOIN:
		d["outline_join"] = join
	if gap_fill != GapFill.AUTO:
		d["outline_gap_fill"] = gap_fill
	if not is_equal_approx(gap_fill_cells, DEFAULT_GAP_FILL_CELLS):
		d["outline_gap_fill_cells"] = gap_fill_cells
	if cracks != Cracks.OFF:
		d["outline_cracks"] = cracks
	if not is_equal_approx(cracks_cells, DEFAULT_CRACKS_CELLS):
		d["outline_cracks_cells"] = cracks_cells
	if not is_zero_approx(merge_cells):
		d["outline_merge_cells"] = merge_cells
	if not is_zero_approx(min_piece_cells2):
		d["outline_min_piece_cells2"] = min_piece_cells2
	if not is_equal_approx(smoothness, DEFAULT_SMOOTHNESS):
		d["outline_smoothness"] = smoothness
	if band:
		d["outline_band"] = true
	if not include_sublayers:
		d["outline_no_sublayers"] = true
	if not include_outlines:
		d["outline_no_outlines"] = true
	if not include_lines:
		d["outline_no_lines"] = true


## The recipe stored in a layer's dictionary (absent keys = the defaults).
static func read_json(d: Dictionary) -> OutlineRecipe:
	var r := OutlineRecipe.new()
	r.rings[0].width_cells = float(d.get("outline_width_cells", DEFAULT_WIDTH_CELLS))
	if d.has("outline_color"):
		r.rings[0].color = Color.html(String(d["outline_color"]))
	var extra: Array = d.get("outline_rings", [])
	for e: Dictionary in extra:
		var ring := Ring.new(float(e.get("width_cells", DEFAULT_WIDTH_CELLS)), DEFAULT_COLOR)
		if e.has("color"):
			ring.color = Color.html(String(e["color"]))
		r.rings.append(ring)
	r.join = int(d.get("outline_join", DEFAULT_JOIN))
	r.gap_fill = int(d.get("outline_gap_fill", GapFill.AUTO))
	r.gap_fill_cells = float(d.get("outline_gap_fill_cells", DEFAULT_GAP_FILL_CELLS))
	r.cracks = int(d.get("outline_cracks", Cracks.OFF))
	r.cracks_cells = float(d.get("outline_cracks_cells", DEFAULT_CRACKS_CELLS))
	r.merge_cells = float(d.get("outline_merge_cells", 0.0))
	r.min_piece_cells2 = float(d.get("outline_min_piece_cells2", 0.0))
	r.smoothness = float(d.get("outline_smoothness", DEFAULT_SMOOTHNESS))
	r.band = bool(d.get("outline_band", false))
	r.include_sublayers = not bool(d.get("outline_no_sublayers", false))
	r.include_outlines = not bool(d.get("outline_no_outlines", false))
	r.include_lines = not bool(d.get("outline_no_lines", false))
	return r
