extends RefCounted
## Test fixture: shapes with holes, built straight on the stores (no TopologyOps op under test).


## A square `size` cells wide at `origin` on `layer`, with ONE square hole inset by `inset` on every side.
## Edges for both rings exist. Returns {"face": id, "outer": PackedInt32Array, "hole": PackedInt32Array}.
static func donut(doc: AssetDocument, layer: int, origin: Vector2i, size: int, inset: int, fill: Color = Color.WHITE) -> Dictionary:
	var outer := _square(doc, layer, origin, size)
	var hole := _square(doc, layer, origin + Vector2i(inset, inset), size - 2 * inset)
	var fid := doc.faces.add(outer, layer, fill)
	var holes: Array[PackedInt32Array] = [hole]
	doc.faces.set_holes(fid, holes)
	return {"face": fid, "outer": outer, "hole": hole}


## A hole-free square face (edges included).
static func square(doc: AssetDocument, layer: int, origin: Vector2i, size: int, fill: Color = Color.WHITE) -> int:
	return doc.faces.add(_square(doc, layer, origin, size), layer, fill)


static func _square(doc: AssetDocument, layer: int, o: Vector2i, s: int) -> PackedInt32Array:
	var ids := PackedInt32Array([
		doc.vertices.add(o), doc.vertices.add(o + Vector2i(s, 0)),
		doc.vertices.add(o + Vector2i(s, s)), doc.vertices.add(o + Vector2i(0, s))])
	for i in 4:
		doc.edges.add(ids[i], ids[(i + 1) % 4], layer)
	return ids
