class_name LayerBorderSession
extends RefCounted
## The Layer Border panel's working state: which layer it edits, the DRAFT recipe the controls describe,
## and the plan for that draft -- cached while neither has changed, and TIMED, so the shell knows whether
## the next tick may preview unasked. Pure (no UI, no history; the document is only read), which keeps this
## logic out of editor_shell and unit-testable. See .claude/docs/LAYER_BORDERS.md "The settings panel".
##
## A plan is the cost of Add / Update and of every preview tick, and on a huge imported layer it is minutes
## (the `tools/bench_layer_border.gd` table): so a preview runs unasked only while the art is small
## (`AUTO_PREVIEW_REGIONS` / `AUTO_PREVIEW_POINTS`, judged BEFORE planning -- the first tick must not be the
## one that freezes the editor) and the last plan was fast (`PREVIEW_BUDGET_MS`); past either, the panel
## shows a Preview button and Apply -- always the real plan -- stays a deliberate one-time wait.

## A plan slower than this (ms) stops the unasked previews.
const PREVIEW_BUDGET_MS := 400.0
## Art of more regions (faces, stroke bands, Lines) than this is never previewed unasked: the library's two
## huge imported layers have 98 and 168; every layer that plans in well under a second has at most 51.
const AUTO_PREVIEW_REGIONS := 64
## ... nor art of more sampled points than this (those two have 19k and 24k; the fast ones under 4.4k).
const AUTO_PREVIEW_POINTS := 8000

var layer_id := -1
## A SELECTION's source (`OutlineSource.of_faces`, frozen when the page opened) -- null while the page edits a layer's own
## border. `layer_id` is then the host layer (where the shapes will be minted), so `is_open` still reads true.
var source: OutlineSource = null
var draft: LayerBorderRecipe = null
## The last plan's duration in ms (0 = none yet).
var last_ms := 0.0

var _plan: Dictionary = {}
var _planned_for: LayerBorderRecipe = null


func is_open() -> bool:
	return layer_id != -1


## Whether the page outlines a SELECTION (a one-shot silhouette) rather than a layer's border.
func is_selection() -> bool:
	return source != null


## Starts editing `recipe` (copied) as the outline of `p_source`'s shapes, minted on `host_layer`.
func open_selection(p_source: OutlineSource, host_layer: int, recipe: LayerBorderRecipe) -> void:
	open(host_layer, recipe)
	source = p_source


## Starts editing `recipe` (copied) on `p_layer_id`.
func open(p_layer_id: int, recipe: LayerBorderRecipe) -> void:
	layer_id = p_layer_id
	source = null
	draft = recipe.duplicate()
	last_ms = 0.0
	invalidate()


func close() -> void:
	layer_id = -1
	source = null
	draft = null
	last_ms = 0.0
	invalidate()


## The panel's controls changed: the draft becomes (a copy of) `recipe`.
func set_draft(recipe: LayerBorderRecipe) -> void:
	draft = recipe.duplicate()


## The document changed under the cached plan: the next `plan` recomputes.
func invalidate() -> void:
	_plan = {}
	_planned_for = null


## Whether the preview may run unasked for the current draft: the art is small enough and the last plan
## was fast enough. Checked before planning, never after.
func auto_ok(doc: AssetDocument) -> bool:
	if not is_open() or last_ms > PREVIEW_BUDGET_MS:
		return false
	var size := current_source().stats(doc, draft, LayerBorder.content_flatness(doc, draft.normalized()))
	return size.x <= AUTO_PREVIEW_REGIONS and size.y <= AUTO_PREVIEW_POINTS


## What the page wraps: the frozen selection, or the layer's family.
func current_source() -> OutlineSource:
	return source if source != null else OutlineSource.of_layer(layer_id)


## The plan for the current draft, timed (`last_ms`) and cached until the draft or the document changes.
func plan(doc: AssetDocument) -> Dictionary:
	if not _plan.is_empty() and _planned_for != null and _planned_for.equals(draft):
		return _plan
	var t0 := Time.get_ticks_usec()
	_plan = OutlineSilhouette.plan(doc, source, draft) if source != null else LayerBorder.plan(doc, layer_id, draft)
	last_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	_planned_for = draft.duplicate()
	return _plan


## Whether applying the draft changes only ring COLOURS of a layer that already has a border -- then Apply
## recolours (geometry, hand edits and all, untouched) instead of regenerating. A draft that is the layer's
## recipe already is not this but `unchanged`: Apply then UPDATES the border (regenerates it from the art).
func paint_only(doc: AssetDocument) -> bool:
	var l := doc.layers.get_layer(layer_id) if is_open() and source == null else null
	return l != null and LayerBorder.has_border(doc, layer_id) and draft.geometry_equals(l.border) \
		and not draft.equals(l.border)


## Whether the draft is exactly the layer's recipe already.
func unchanged(doc: AssetDocument) -> bool:
	var l := doc.layers.get_layer(layer_id) if is_open() and source == null else null
	return l != null and draft.equals(l.border)
