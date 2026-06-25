class_name TopologyOps
extends RefCounted
## Pure topological mutations over an AssetDocument's stores. No UI, no input handling — the
## testable heart of the editor: vertex reuse, edge/face creation (with dedup), vertex move, and
## the delete-cascade that keeps the shared-vertex graph consistent. Callers emit `changed` and
## push undo snapshots around these.

## Returns the vertex id at `cell`, creating one if none exists (so points are shared/reused).
static func vertex_at_or_create(doc: AssetDocument, cell: Vector2i) -> int:
	var existing := doc.vertices.find_at(cell)
	if existing != -1:
		return existing
	return doc.vertices.add(cell)


## Connects two vertices with an edge on `layer`. Rejects a self-edge (a == b → -1) and reuses an
## existing a–b edge instead of duplicating it. Returns the edge id.
static func connect_vertices(doc: AssetDocument, a: int, b: int, layer: int, stroke: Color, width: int) -> int:
	if a == b:
		return -1
	var existing := doc.edges.find_between(a, b)
	if existing != -1:
		return existing
	return doc.edges.add(a, b, layer, stroke, width)


## Creates a face from an ordered loop of vertex ids (>= 3) on `layer`. Returns the face id, or -1
## if the loop is too short to bound an area.
static func close_face(doc: AssetDocument, loop: PackedInt32Array, layer: int, fill: Color) -> int:
	if loop.size() < 3:
		return -1
	return doc.faces.add(loop, layer, fill)


## Moves a vertex to a new cell. Edges and faces follow automatically — they reference the id.
static func move_vertex(doc: AssetDocument, id: int, to_cell: Vector2i) -> void:
	doc.vertices.set_pos(id, to_cell)


## Deletes a vertex and cascades: removes every edge and face that referenced it.
static func delete_vertex(doc: AssetDocument, id: int) -> void:
	for eid in doc.edges.using_vertex(id):
		doc.edges.remove(eid)
	for fid in doc.faces.using_vertex(id):
		doc.faces.remove(fid)
	doc.vertices.remove(id)


## Deletes an edge only. A shared endpoint vertex may still be used elsewhere, so it stays.
static func delete_edge(doc: AssetDocument, id: int) -> void:
	doc.edges.remove(id)


static func delete_face(doc: AssetDocument, id: int) -> void:
	doc.faces.remove(id)


## Deletes a layer and all edges/faces assigned to it.
static func delete_layer(doc: AssetDocument, layer_id: int) -> void:
	for eid in doc.edges.ids_in_layer(layer_id):
		doc.edges.remove(eid)
	for fid in doc.faces.ids_in_layer(layer_id):
		doc.faces.remove(fid)
	doc.layers.remove(layer_id)
