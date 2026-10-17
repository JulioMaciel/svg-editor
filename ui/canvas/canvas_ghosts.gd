class_name CanvasGhosts
extends RefCounted
## The shape-replacement ghost channel: the live preview of a whole-shape rewrite (Subtract, Simplify, Layer Outline,
## a selection silhouette, Mirror, Fit Canvas) the canvas draws instead of the real faces it hides. State and
## setters only; `CanvasView` draws it (`_draw_shape_ghost`, the in-place slots in `_draw_faces_and_edges`) and
## repaints on the two signals. App-only view state: no document field, no undo entry, excluded from export.

## The ghost changed what the ART layer records (rings / hidden faces / slots): full repaint.
signal art_changed
## Only the overlay changed (the Mirror axis): repaint the overlay layer alone.
signal overlay_changed

## The live whole-shape-rewrite ghost, shared by ShapeSubtract (.claude/docs/SUBTRACT.md) and
## ShapeSimplify (.claude/docs/SIMPLIFY.md): the planned result regions, drawn as ghosts while
## either panel is open, and the real target faces they replace. ONE channel rather than one per
## feature, because the op pages that arm it are mutually exclusive by construction -- only
## one ghost can ever be armed. App-only view
## state, the exact GRID_FILTER_DIM precedent above: no document field, no undo entry, excluded
## from export, cleared on every document switch. A SEPARATE channel from _face_filter_dim -- the
## same reasoning that keeps _face_filter_dim out of _face_preview_alpha: the two panels are
## mutually exclusive, but reusing one channel would let either clobber the other's state.
##
## `hidden` is a hard SKIP, not a dim: the ghost paints its replacement over the same
## pixels, so dimming the original would show both at once.
var armed := false
var ring_pts: Array[PackedVector2Array] = []
var ring_colors := PackedColorArray()
var hidden: Dictionary[int, bool] = {}
## ShapeSimplify's own IN-PLACE variant (.claude/docs/SIMPLIFY.md): the ghost draws each replaced
## face's ring at that face's own paint-order slot inside `_draw_faces_and_edges` (`by_fid`
## maps a hidden fid to its ring index into `ring_pts`/`ring_tris`/`ring_colors`, all
## reused from the shared channel above), rather than as a separate translucent overlay pass --
## true z-order for free, and opaque like the real fill it stands in for. `outline_rings` (each
## ring's UNbridged outer + holes) and the survivor dot arrays are the thin preview line + marker
## dots `_draw_shape_ghost` draws on top in this mode; Subtract's own translucent-overlay look is
## unchanged (it never sets this flag).
var in_place := false
var by_fid: Dictionary[int, int] = {}
## The Layer Outline panel's live preview (.claude/docs/LAYER_OUTLINES.md "The settings panel"): layer id ->
## indices into `ring_pts`/`ring_tris`/`ring_colors`, back to front, drawn at the BACK of that
## layer's face loop in `_draw_faces_and_edges` -- the exact z-slot `LayerOutline.apply` sends the real outline
## shapes to, so the art paints over the rim like the real thing. The layer's current outline faces are
## `hidden` while it is armed. Reset by every other ghost setter.
var layer_back: Dictionary[int, PackedInt32Array] = {}
## A selection's silhouette preview (`set_outline_selection`): the face the outline goes directly BEHIND, and the
## indices into `ring_pts` drawn there -- the slot `OutlineSilhouette.apply` mints the real shapes at. -1 = none.
var behind_fid := -1
var behind_rings := PackedInt32Array()
var outline_rings: Array[PackedVector2Array] = []
## True when `outline_rings` are OPEN polylines (Subtract Z draws only the edges a trim creates, not
## whole rings), drawn without closing back to their first point.
var open_outlines := false
var smooth_dots := PackedVector2Array()
var corner_dots := PackedVector2Array()
## The whole-ASSET variant of the ghost (Fit Canvas, .claude/docs/FIT_CANVAS.md). `exclusive`
## makes the rings the ONLY art the canvas draws -- the ghost is the finished asset at its new size,
## so the original geometry (fills, edges, handles, reference image) must not show under or over it.
## `ring_tris` are the rings' triangle lists, computed ONCE by the planner: a whole-document
## ghost is not "small" the way a Subtract/Simplify one is, so it must not pay ear clipping per redraw
## (CLAUDE.md "Face polygons are tessellated and triangulated once"). `target_frame` is the target
## export frame in cells, outlined so the new canvas is visible around the art.
var exclusive := false
var ring_tris: Array[PackedInt32Array] = []
var target_frame := Rect2i()
## Mirror Shape's axis (.claude/docs/MIRROR.md), a dashed world-space segment drawn over an in-place
## ghost; equal ends mean none. Rides on the ghost channel: `clear` drops it too.
var axis_a := Vector2.ZERO
var axis_b := Vector2.ZERO


## Disarms and empties every field without telling the canvas -- for a document switch, which repaints anyway.
func reset() -> void:
	armed = false
	exclusive = false
	in_place = false
	ring_pts = []
	ring_colors = PackedColorArray()
	ring_tris = []
	target_frame = Rect2i()
	hidden.clear()
	by_fid.clear()
	clear_slots()
	outline_rings = []
	open_outlines = false
	smooth_dots = PackedVector2Array()
	corner_dots = PackedVector2Array()
	axis_a = Vector2.ZERO
	axis_b = Vector2.ZERO


## Arms the shape-replacement ghost, shared by every grid op that previews a whole-shape rewrite
## before committing it (ShapeSubtract, ShapeSimplify). `rings` is one ALREADY-BRIDGED world-space
## polygon per planned region, index-parallel
## (a plain ring, or an outline-style keyhole of its outer + holes),
## with `colors`. `outlines`, when given, are the TRUE rings (outers and holes, unbridged) the thin line
## traces instead of each keyholed ring -- which would draw its bridge slit. `hidden_fids` are the real
## target faces whose whole per-face draw is skipped for the duration. Needs its own queue_redraw() -- the canvas otherwise repaints only off
## `_doc.changed` (see set_document), which a preview never emits.
func set_shape(rings: Array[PackedVector2Array], colors: PackedColorArray, hidden_fids: PackedInt32Array,
		outlines: Array[PackedVector2Array] = []) -> void:
	armed = true
	exclusive = false  # one shared channel -- a per-shape ghost ends any whole-asset one
	in_place = false
	ring_pts = rings
	ring_colors = colors
	hidden.clear()
	for fid in hidden_fids:
		hidden[fid] = true
	by_fid.clear()
	clear_slots()
	outline_rings = outlines
	open_outlines = false
	smooth_dots = PackedVector2Array()
	corner_dots = PackedVector2Array()
	art_changed.emit()


## ShapeSimplify's own IN-PLACE variant of `set_shape` (see `in_place`'s own doc
## comment): each ring draws at its real face's own paint-order slot inside `_draw_faces_and_edges`
## instead of as a separate translucent pass, so a back shape's ghost can never paint over a front
## shape's real fill. `rings`/`colors`/`indices` are index-parallel to `ring_fids` (each ring's own
## fid, `indices` its pre-triangulated fill), `hidden_fids` the real faces to hard-skip (a ring's own
## fid), `outlines` the unbridged rings the thin
## preview line traces, and `dots_smooth`/`dots_corner` every survivor's world position for the
## preview's own marker dots. `outlines_open` draws `outlines` as open polylines rather than
## closed rings.
func set_in_place(rings: Array[PackedVector2Array], colors: PackedColorArray,
		indices: Array[PackedInt32Array], ring_fids: PackedInt32Array, hidden_fids: PackedInt32Array,
		outlines: Array[PackedVector2Array], dots_smooth: PackedVector2Array,
		dots_corner: PackedVector2Array, outlines_open: bool = false) -> void:
	armed = true
	exclusive = false
	in_place = true
	ring_pts = rings
	ring_colors = colors
	ring_tris = indices
	by_fid.clear()
	clear_slots()
	for i in ring_fids.size():
		by_fid[int(ring_fids[i])] = i
	hidden.clear()
	for fid in hidden_fids:
		hidden[fid] = true
	outline_rings = outlines
	open_outlines = outlines_open
	smooth_dots = dots_smooth
	corner_dots = dots_corner
	axis_a = Vector2.ZERO
	axis_b = Vector2.ZERO
	art_changed.emit()


## Drops the layer-back and the behind-a-face ghost slots (every ghost setter resets both).
func clear_slots() -> void:
	layer_back.clear()
	behind_fid = -1
	behind_rings = PackedInt32Array()


## The Layer Outline preview (see `layer_back`): `rings`/`colors`/`indices` are index-parallel and
## already back to front (outermost ring first, `OutlineGhost.build`'s order), world-space outlines with
## their own pre-triangulated fills; `hidden_fids` are the layer's current outline faces, skipped while the
## ghost stands in for them. An in-place ghost, so `_draw_shape_ghost` only adds its (empty) outlines.
func set_layer_outline(layer_id: int, rings: Array[PackedVector2Array], colors: PackedColorArray,
		indices: Array[PackedInt32Array], hidden_fids: PackedInt32Array) -> void:
	armed = true
	exclusive = false
	in_place = true
	ring_pts = rings
	ring_colors = colors
	ring_tris = indices
	by_fid.clear()
	hidden.clear()
	for fid in hidden_fids:
		hidden[fid] = true
	outline_rings = []
	open_outlines = false
	smooth_dots = PackedVector2Array()
	corner_dots = PackedVector2Array()
	axis_a = Vector2.ZERO
	axis_b = Vector2.ZERO
	var back := PackedInt32Array()
	for i in rings.size():
		back.append(i)
	clear_slots()
	layer_back = {layer_id: back}
	art_changed.emit()


## A selection's silhouette preview: `rings`/`colors`/`indices` as `set_layer_outline` takes them (back to front, the
## outermost ring first), drawn directly BEHIND the face `anchor_fid` -- exactly where `OutlineSilhouette.apply` places the
## real shapes -- or, with no anchor (-1: a Lines-only selection), at the back of `host_layer`. Nothing is hidden: a
## selection's silhouette replaces no existing shape.
func set_outline_selection(anchor_fid: int, host_layer: int, rings: Array[PackedVector2Array],
		colors: PackedColorArray, indices: Array[PackedInt32Array]) -> void:
	set_layer_outline(host_layer, rings, colors, indices, PackedInt32Array())
	if anchor_fid == -1:
		return
	behind_rings = layer_back.get(host_layer, PackedInt32Array())
	behind_fid = anchor_fid
	layer_back.clear()


## Adds Mirror Shape's axis (world space, `a` to `b`) to the armed in-place ghost -- set it AFTER
## `set_in_place`, which resets it.
func set_axis(a: Vector2, b: Vector2) -> void:
	axis_a = a
	axis_b = b
	overlay_changed.emit()


## Test seam: the armed ghost axis as [a, b].
func axis() -> PackedVector2Array:
	return PackedVector2Array([axis_a, axis_b])


## Arms the whole-asset ghost (see `exclusive`): `rings` are flat world-space polygons in TRUE
## paint order with their own alpha baked into `colors`, `indices` their precomputed triangle lists,
## `frame` the target export frame in cells. Shares the one ghost channel, so `clear`
## disarms it and `is_armed` sees it.
func set_asset(rings: Array[PackedVector2Array], colors: PackedColorArray,
		indices: Array[PackedInt32Array], frame: Rect2i) -> void:
	armed = true
	exclusive = true
	in_place = false
	ring_pts = rings
	ring_colors = colors
	ring_tris = indices
	target_frame = frame
	hidden.clear()
	clear_slots()
	art_changed.emit()


func clear() -> void:
	if not armed:
		return
	reset()
	art_changed.emit()


## Test seam, previews.has_dup_scale()'s own convention.
func is_armed() -> bool:
	return armed

