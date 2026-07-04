class_name TextureGraph
extends RefCounted
## Pure node graph for one texture recipe: nodes (each a TextureNodeTypes type id + param values)
## wired by named-input -> source-node-id connections. No GLSL here — ShaderCodegen turns a
## topo-sorted walk of this graph into a recipe function body. JSON (de)serializes losslessly,
## reading each param's type back from TextureNodeTypes so a Color param round-trips as hex (not
## a bare number).

class NodeEntry:
	var id: int
	var type: StringName
	var params: Dictionary = {}     # param name -> value (matches TextureNodeTypes default types)
	var inputs: Dictionary = {}     # input port name -> source node id
	var position: Vector2 = Vector2.ZERO  # editor-only layout hint; ignored by codegen

	func _init(p_id: int = 0, p_type: StringName = &"", p_params: Dictionary = {}, p_position: Vector2 = Vector2.ZERO) -> void:
		id = p_id
		type = p_type
		params = p_params
		position = p_position

	func to_json() -> Dictionary:
		var def := TextureNodeTypes.get_def(type)
		var pj: Dictionary = {}
		if def != null:
			for pd in def.params:
				if not params.has(pd.name):
					continue
				var v: Variant = params[pd.name]
				pj[String(pd.name)] = (v as Color).to_html(true) if pd.param_type == TextureNodeTypes.PortType.VEC4 else v
		var ij: Dictionary = {}
		for k in inputs:
			ij[String(k)] = inputs[k]
		return {"id": id, "type": String(type), "params": pj, "x": position.x, "y": position.y, "inputs": ij}

	static func from_json(d: Dictionary) -> NodeEntry:
		var type_id := StringName(String(d.get("type", "")))
		var def := TextureNodeTypes.get_def(type_id)
		var params: Dictionary = {}
		var pj: Dictionary = d.get("params", {})
		if def != null:
			for pd in def.params:
				var key := String(pd.name)
				if not pj.has(key):
					params[pd.name] = pd.default
					continue
				var raw: Variant = pj[key]
				params[pd.name] = Color.html(String(raw)) if pd.param_type == TextureNodeTypes.PortType.VEC4 else float(raw)
		var inputs: Dictionary = {}
		var ij: Dictionary = d.get("inputs", {})
		for k in ij:
			inputs[StringName(String(k))] = int(ij[k])
		var n := NodeEntry.new(int(d.get("id", 0)), type_id, params,
			Vector2(float(d.get("x", 0.0)), float(d.get("y", 0.0))))
		n.inputs = inputs
		return n


var nodes: Dictionary[int, NodeEntry] = {}
var _next_id: int = 1


## Adds a node of `type`, seeding any param not present in `params` from its type's default.
func add_node(type: StringName, params: Dictionary = {}, position: Vector2 = Vector2.ZERO) -> int:
	var def := TextureNodeTypes.get_def(type)
	var full_params: Dictionary = {}
	if def != null:
		for pd in def.params:
			full_params[pd.name] = params.get(pd.name, pd.default)
	var id := _next_id
	_next_id += 1
	nodes[id] = NodeEntry.new(id, type, full_params, position)
	return id


## Removes a node and any connections that referenced it as a source.
func remove_node(id: int) -> void:
	disconnect_output(id)
	nodes.erase(id)


## Clears every other node's input that points at `source_id`, without touching `source_id`'s own
## inputs or removing it (used standalone by "break all links leaving this pin/node").
func disconnect_output(source_id: int) -> void:
	for other_id in nodes:
		var n: NodeEntry = nodes[other_id]
		for port in n.inputs.keys().duplicate():
			if n.inputs[port] == source_id:
				n.inputs.erase(port)


func connect_input(target_id: int, port: StringName, source_id: int) -> void:
	var n: NodeEntry = nodes.get(target_id)
	if n != null:
		n.inputs[port] = source_id


func disconnect_input(target_id: int, port: StringName) -> void:
	var n: NodeEntry = nodes.get(target_id)
	if n != null:
		n.inputs.erase(port)


func get_node(id: int) -> NodeEntry:
	return nodes.get(id)


## First node of `type` found, or -1 (used to locate the lone Output node).
func find_by_type(type: StringName) -> int:
	for id in nodes:
		if nodes[id].type == type:
			return id
	return -1


## Topo-sorted node ids (dependencies before dependents) reachable from `root_id`. Empty array on
## a cycle or a missing node — callers (ShaderCodegen) treat that as an invalid graph.
func topo_sort_from(root_id: int) -> Array[int]:
	var visited: Dictionary = {}
	var visiting: Dictionary = {}
	var out: Array[int] = []
	if not _visit(root_id, visited, visiting, out):
		return []
	return out


func _visit(id: int, visited: Dictionary, visiting: Dictionary, out: Array[int]) -> bool:
	if visited.has(id):
		return true
	if visiting.has(id):
		return false  # cycle
	var n: NodeEntry = nodes.get(id)
	if n == null:
		return false
	visiting[id] = true
	for port in n.inputs:
		var src: int = n.inputs[port]
		if not _visit(src, visited, visiting, out):
			return false
	visiting.erase(id)
	visited[id] = true
	out.append(id)
	return true


func to_json() -> Dictionary:
	var items: Array = []
	for id in nodes:
		items.append(nodes[id].to_json())
	return {"next_id": _next_id, "nodes": items}


func from_json(d: Dictionary) -> void:
	nodes.clear()
	_next_id = int(d.get("next_id", 1))
	var items: Array = d.get("nodes", [])
	for item in items:
		var n := NodeEntry.from_json(item)
		nodes[n.id] = n
