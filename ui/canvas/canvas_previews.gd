class_name CanvasPreviews
extends RefCounted
## The tool-preview ghosts the canvas draws over the art, one `*_on` flag plus payload each: the insert point,
## the Add-tool shape, the fill loop, the Line tool's open path, the reference crop and the Duplicate & Scale
## polygons. State and setters only; `CanvasView` draws them (`_draw_*_preview`) and repaints on `changed`.

## Any preview appeared, moved or went away: the canvas repaints its hover layers.
signal changed

## Insert-point preview: a ghost of the vertex a press would add (Vertex mode hovering an edge).
## Normally an integer grid point; a 0.1-aligned fractional one in decimal-grid mode.
var insert_on := false
var insert_pos := Vector2.ZERO

## Shape preview: a ghost of the square the Add tool would drop at the cursor (corner cells).
var shape_on := false
var shape_corners: Array[Vector2i] = []
var shape_sampled_pts: PackedVector2Array = PackedVector2Array()

## Fill preview: a ghost of the enclosed loop a click would fill (Face mode over empty enclosed space).
var fill_on := false
var fill_loop: Array[Vector2] = []

## Line preview: the Line tool's in-progress open-path ghost (chain points, grid-space, plus the outline
## fields that resolve them to a band via FaceOutline.resolve_open), drawn before the Line is committed.
## See .claude/docs/LINES.md.
var line_on := false
var line_pts: PackedVector2Array = PackedVector2Array()
var line_width := 1.0
var line_join := FaceData.OutlineJoin.MITER
var line_cap := LineData.LineCap.BUTT

## Crop preview: ReferenceTool's pending crop selection (cell-space sub-rect of the reference's current
## placement), drawn while cropping is in progress.
var crop_on := false
var crop_rect := Rect2()

## Duplicate & Scale preview: the scaled/inset ghost of the selection's connected shape, fed by
## DuplicateScaleTool as the gesture's shrink amount/mode change. Fractional grid-space (generally
## non-integer once scaled), unlike the Add tool's integer-cell shape preview above.
var dup_on := false
var dup_faces: Array[PackedVector2Array] = []
var dup_edges: Array[PackedVector2Array] = []
var dup_mode := 0


## Ghost marker at `pos` previewing the vertex a press would insert (Vertex mode over an edge) -- an integer
## grid point normally, or a 0.1-aligned fractional one in decimal-grid mode.
func set_insert(pos: Vector2) -> void:
	if insert_on and pos == insert_pos:
		return
	insert_on = true
	insert_pos = pos
	changed.emit()


func clear_insert() -> void:
	if not insert_on:
		return
	insert_on = false
	changed.emit()


func has_insert() -> bool:
	return insert_on


## Ghost of the shape the Add tool would create (corner cells); the tool feeds these as the cursor moves so
## placement is previewed before the click. `sampled_pts`, if non-empty, is a closed fractional grid-space
## polyline (e.g. Circle's sampled bezier arcs, ShapeTypes.circle_preview_points) drawn instead of the
## straight `corners` polygon -- corner dots still mark `corners` either way, so a curved shape's real future
## vertices stay visible even while its outline previews round.
func set_shape(corners: Array[Vector2i], sampled_pts: PackedVector2Array = PackedVector2Array()) -> void:
	if shape_on and corners == shape_corners and sampled_pts == shape_sampled_pts:
		return
	shape_on = true
	shape_corners = corners
	shape_sampled_pts = sampled_pts
	changed.emit()


func clear_shape() -> void:
	if not shape_on:
		return
	shape_on = false
	shape_corners = []
	shape_sampled_pts = PackedVector2Array()
	changed.emit()


func has_shape() -> bool:
	return shape_on


## Ghost of DuplicateScaleTool's scaled/inset duplicate -- fractional grid-space polygons (one per target face
## loop) and polylines (one per target edge not already drawn as part of a face outline) -- see
## ScaleOps.preview_scaled_geometry. `mode` (ScaleOps.ScaleMode) picks the outline color so Uniform vs. Inset
## is visible without extra UI.
func set_dup_scale(faces: Array[PackedVector2Array], edges: Array[PackedVector2Array], mode: int) -> void:
	dup_on = true
	dup_faces = faces
	dup_edges = edges
	dup_mode = mode
	changed.emit()


func clear_dup_scale() -> void:
	if not dup_on:
		return
	dup_on = false
	dup_faces = []
	dup_edges = []
	changed.emit()


## Also gates wheel routing (see CanvasView._handle_button), same convention as has_shape().
func has_dup_scale() -> bool:
	return dup_on


## Ghost fill of the enclosed loop a click would fill (Face mode hovering empty enclosed space); the tool feeds
## the loop's corner cells as the cursor moves so the fill region is previewed.
func set_fill(loop: Array[Vector2]) -> void:
	if fill_on and loop == fill_loop:
		return
	fill_on = true
	fill_loop = loop
	changed.emit()


func clear_fill() -> void:
	if not fill_on:
		return
	fill_on = false
	fill_loop = []
	changed.emit()


func has_fill() -> bool:
	return fill_on


## The Line tool's in-progress open-path ghost: `chain_pts` is the chain (grid-space) for the points placed so
## far plus the current hover cell as a provisional last point -- resolved through the SAME
## FaceOutline.resolve_open a committed Line draws/bakes with, so the preview always matches exactly what
## `TopologyOps.add_line` would commit.
func set_line(chain_pts: PackedVector2Array, width: float, join: int, cap: int) -> void:
	line_on = true
	line_pts = chain_pts
	line_width = width
	line_join = join
	line_cap = cap
	changed.emit()


func clear_line() -> void:
	if not line_on:
		return
	line_on = false
	line_pts = PackedVector2Array()
	changed.emit()


func has_line() -> bool:
	return line_on


## ReferenceTool's crop-selection overlay (cell-space sub-rect of the reference's current placement): dims the
## rest of the image and outlines the portion that would be kept.
func set_crop(rect: Rect2) -> void:
	crop_on = true
	crop_rect = rect
	changed.emit()


func clear_crop() -> void:
	if not crop_on:
		return
	crop_on = false
	changed.emit()


func has_crop() -> bool:
	return crop_on
