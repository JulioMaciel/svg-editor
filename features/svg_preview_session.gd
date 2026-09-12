class_name SvgPreviewSession
extends RefCounted
## Pending, uncommitted state for the SVG toolbar's Merge/Weld/Simplify buttons -- a sibling of
## RecolorSession (features/recolor_session.gd), which is this codebase's reference for "an edit the
## user can see before deciding." Arming NEVER mutates the source tree and pushes no history; only
## `EditorShell`'s confirm handlers (SvgMerge.apply / SvgWeld.apply / SvgSimplify.run) do that,
## wrapped in their own begin_change()/end_change() pair exactly as before this feature existed.
##
## All three kinds carry a ready-to-draw clone plus a report (see .claude/docs/SVG_ASSETS.md "Preview
## state"): Merge's colour-tolerance slider (SvgMerge.plan/apply) makes merge genuinely lossy above
## its default tolerance, same as Simplify's anchor reduction always was -- so MERGE arms
## `tree`/`report` exactly like SIMPLIFY, plus `groups`/`skipped` for the canvas's group-outline
## highlight (drawn against whichever tree is on screen, see CanvasView._draw_svg_merge_preview).
## WELD reuses that exact same `groups`/`skipped`/`max_shift` shape -- it plans with SvgMerge.plan
## (grouping is not reimplemented) and previews SvgWeld.apply's boolean-union result instead of
## SvgMerge.apply's subpath stack.

enum Kind { NONE, MERGE, WELD, SIMPLIFY }

var kind: int = Kind.NONE

## MERGE and WELD
var groups: Array[PackedInt32Array] = []
var skipped: Array[String] = []
var max_shift: float = 0.0

## SIMPLIFY
var opts: SvgSimplify.Options = null

## Shared by MERGE and SIMPLIFY -- the previewed clone and its report.
var tree: SvgTree = null
var report: Dictionary = {}


func is_armed() -> bool:
	return kind != Kind.NONE


func clear() -> void:
	kind = Kind.NONE
	groups = []
	skipped = []
	max_shift = 0.0
	tree = null
	report = {}
	opts = null


## Arms a Merge preview: plans at `color_tolerance` and, when anything would merge, applies the plan
## against a throwaway clone (the identical round-trip idiom arm_simplify/preview_tree use) so the
## canvas can show the ACTUAL recoloured result. Always arms when `src` exists -- this backs a LIVE
## dialog whose slider can turn an empty plan into a non-empty one, so "nothing to merge" is the
## dialog's readout, not a reason to refuse arming. `skipped` is populated either way, since a
## z-order-split run is worth logging even when no OTHER group merged.
func arm_merge(src: SvgTree, scope: PackedInt32Array, color_tolerance: float) -> bool:
	if src == null:
		return false
	var planned := SvgMerge.plan(src, scope, color_tolerance)
	var found: Array[PackedInt32Array] = planned["groups"]
	clear()
	kind = Kind.MERGE
	skipped = planned["skipped"]
	max_shift = float(planned["max_shift"])
	if found.is_empty():
		return false
	groups = found
	var clone := SvgTree.new()
	clone.from_json(src.to_json())
	report = SvgMerge.apply(clone, found)
	tree = clone
	return true


## Arms a Weld preview: plans with `SvgMerge.plan` (grouping is not reimplemented -- see
## features/svg_weld.gd's class doc) and, when anything would weld, applies `SvgWeld.apply` against a
## throwaway clone so the canvas can show the ACTUAL unioned-and-refit result. Same "always arms
## when `src` exists" contract as arm_merge, for the same live-dialog reason.
func arm_weld(src: SvgTree, scope: PackedInt32Array, color_tolerance: float, px_per_cell: int,
		anchor_tolerance_texels: float) -> bool:
	if src == null:
		return false
	var planned := SvgMerge.plan(src, scope, color_tolerance)
	var found: Array[PackedInt32Array] = planned["groups"]
	clear()
	kind = Kind.WELD
	skipped = planned["skipped"]
	max_shift = float(planned["max_shift"])
	if found.is_empty():
		return false
	groups = found
	var clone := SvgTree.new()
	clone.from_json(src.to_json())
	report = SvgWeld.apply(clone, found, px_per_cell, anchor_tolerance_texels)
	tree = clone
	return true


## Arms a Simplify preview from `SvgSimplify.preview_tree(src, scope, px_per_cell, o)`. Unlike
## arm_merge, this always arms (as long as `src` exists) regardless of whether the report says
## anything actually changed -- it backs a LIVE dialog that keeps calling this on every slider tick,
## and a "nothing changed" clone is simply identical to the source, harmless to preview. Returns
## false only when there is nothing to arm against.
func arm_simplify(src: SvgTree, scope: PackedInt32Array, px_per_cell: int,
		o: SvgSimplify.Options) -> bool:
	if src == null:
		return false
	var res := SvgSimplify.preview_tree(src, scope, px_per_cell, o)
	clear()
	kind = Kind.SIMPLIFY
	tree = res["tree"]
	report = res["report"]
	opts = o
	return true
