class_name CanvasResize
extends RefCounted
## Rescales every grid-space quantity in a document when the user changes the canvas size (the
## toolbar's resize button), so existing content still looks the same, just redrawn at a different
## grid resolution — reversed from the old SettingsDialog grid-cells control, which only changed
## the drawn grid extent and left geometry untouched. Vertices round to the nearest integer cell;
## a downscale can lose sub-cell precision (two vertices landing on the same cell, a curve looking
## very slightly off), accepted as a minor tradeoff rather than adding vertex-merge/dedup logic for
## a rare cosmetic case. Curve offsets/gradient axis points/the reference rect stay fractional, so
## they just scale cleanly with no rounding.

const SIZES: PackedInt32Array = [16, 32, 64, 128, 256]


## The size(s) selectable from `current` — its immediate neighbor(s) in SIZES (one at each end,
## both in the middle, so you step through sizes one at a time). Falls back to the full SIZES list
## if `current` isn't one of them (e.g. a document from before this feature, or a custom value from
## the free-form Settings-dialog spinbox) since "adjacent" is undefined there.
static func neighbors(current: int) -> Array[int]:
	var idx := SIZES.find(current)
	if idx == -1:
		var all: Array[int] = []
		for s in SIZES:
			all.append(s)
		return all
	var out: Array[int] = []
	if idx > 0:
		out.append(SIZES[idx - 1])
	if idx < SIZES.size() - 1:
		out.append(SIZES[idx + 1])
	return out


## Scales every vertex position, edge curve offset, face gradient axis, and the reference-image
## rect by new_cells/doc.canvas_cells, then sets doc.canvas_cells = new_cells. No-op if unchanged.
static func apply(doc: AssetDocument, new_cells: int) -> void:
	if new_cells == doc.canvas_cells or doc.canvas_cells <= 0:
		return
	var factor := float(new_cells) / float(doc.canvas_cells)
	for vid in doc.vertices.ids():
		var p := doc.vertices.get_pos(vid)
		doc.vertices.set_pos(vid, Vector2i(roundi(p.x * factor), roundi(p.y * factor)))
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		e.cp1 *= factor
		e.cp2 *= factor
	for fid in doc.faces.ids():
		var g := doc.faces.get_face(fid).gradient
		if g != null:
			g.p0 *= factor
			g.p1 *= factor
	doc.reference.rect = Rect2(doc.reference.rect.position * factor, doc.reference.rect.size * factor)
	doc.canvas_cells = new_cells
