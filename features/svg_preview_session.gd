class_name SvgPreviewSession
extends RefCounted
## Pending, uncommitted state for the SVG toolbar's Merge/Simplify buttons -- a sibling of
## RecolorSession (features/recolor_session.gd), which is this codebase's reference for "an edit the
## user can see before deciding." Arming NEVER mutates the source tree and pushes no history; only
## `EditorShell`'s confirm handlers (SvgMerge.apply / SvgSimplify.run) do that, wrapped in their own
## begin_change()/end_change() pair exactly as before this feature existed.
##
## Two kinds, because the two buttons preview in different shapes (see .claude/docs/SVG_ASSETS.md
## "Preview state"): Merge is pixel-lossless, so there is nothing to render differently -- only
## WHICH shapes fuse is new information, so MERGE just remembers `groups`/`skipped` for the canvas
## to highlight. Simplify's anchor reduction is genuinely lossy, so SIMPLIFY carries a ready-to-draw
## simplified clone plus the count report.

enum Kind { NONE, MERGE, SIMPLIFY }

var kind: int = Kind.NONE

## MERGE
var groups: Array[PackedInt32Array] = []
var skipped: Array[String] = []

## SIMPLIFY
var tree: SvgTree = null
var report: Dictionary = {}
var opts: SvgSimplify.Options = null


func is_armed() -> bool:
	return kind != Kind.NONE


func clear() -> void:
	kind = Kind.NONE
	groups = []
	skipped = []
	tree = null
	report = {}
	opts = null


## Arms a Merge preview from `SvgMerge.plan(src, scope)`. Returns false when the plan found nothing
## to merge -- the caller's "nothing to merge" early-out -- but `skipped` is populated either way,
## since a z-order-split run is worth logging even when no OTHER group merged.
func arm_merge(src: SvgTree, scope: PackedInt32Array) -> bool:
	var planned := SvgMerge.plan(src, scope)
	var found: Array[PackedInt32Array] = planned["groups"]
	clear()
	skipped = planned["skipped"]
	if found.is_empty():
		return false
	kind = Kind.MERGE
	groups = found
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
