class_name LayerRowPool
extends RefCounted
## Row reuse (reconcile) for the Layers panel: every row, tile and TileFlow the last refresh built, keyed by what it shows, and
## the pass bookkeeping that reuses, reorders and frees them. A friend of the panel: it syncs into the panel's list container.
## .claude/docs/LAYERS_PANEL.md "Grid view"

## Every row, tile and TileFlow the last refresh() built, keyed by what it shows -- "L:<layer>" layer
## row, "S:<seed>" shape row, "T:<seed>" shape tile, "N:<line>" Line row, "M:<line>" Line tile,
## "F:<layer>" a layer's TileFlow. A refresh REUSES the node under the same key (re-filled, moved into place) instead of
## freeing and rebuilding every row: cheaper per edit, no flicker, and a row's own transient state (a
## hover, a warning flash, a rename in progress) survives. Signals are wired ONCE, when a node is
## created, reading the node's CURRENT ids when they fire -- so a reused node that moved layers still
## routes to the right shape. Only nodes no longer shown are freed, right away, so `_list` never holds
## a stale row. See .claude/docs/LAYERS_PANEL.md "Grid view".
var nodes: Dictionary[String, Control] = {}

var pass_nodes: Dictionary[String, Control] = {}  # this pass's `_nodes`, swapped in by _commit_pass

var pass_list: Array[Control] = []  # this pass's `_list` children, in order

var _panel: LayersPanel


func _init(owner: LayersPanel) -> void:
	_panel = owner


## The node `key` showed last pass, or a new one from `factory` (which also wires it). Each key is
## taken at most once per pass -- a second take gets a fresh node under a distinct key.
func take(key: String, factory: Callable) -> Control:
	var k := key
	var n: Control = null
	if pass_nodes.has(k):
		var i := 2
		while pass_nodes.has("%s#%d" % [key, i]):
			i += 1
		k = "%s#%d" % [key, i]
	elif nodes.has(k) and is_instance_valid(nodes[k]):
		n = nodes[k]
	if n == null:
		n = factory.call()
	pass_nodes[k] = n
	return n


## Makes `parent`'s children exactly `wanted`, in order: reparents a node that moved (a tile whose
## shape changed layer), moves the rest into place. Nodes not wanted anywhere are freed by
## `_commit_pass`, not here.
func sync_children(parent: Node, wanted: Array[Control]) -> void:
	for i in wanted.size():
		var n := wanted[i]
		if n.get_parent() != parent:
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			parent.add_child(n)
		if n.get_index() != i:
			parent.move_child(n, i)


## Ends a refresh pass: `_list` gets this pass's rows, and every node not shown any more is detached
## and freed at once.
func commit_pass() -> void:
	sync_children(_panel._list, pass_list)
	var kept: Dictionary[Control, bool] = {}
	for k in pass_nodes:
		kept[pass_nodes[k]] = true
	for k in nodes:
		var n := nodes[k]
		if is_instance_valid(n) and not kept.has(n):
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			n.queue_free()
	nodes = pass_nodes
	pass_nodes = {}
	pass_list = []


## Detaches and frees every row -- the next refresh() builds all of them fresh.
func drop_all() -> void:
	for key: String in nodes:
		var c: Control = nodes[key]
		if is_instance_valid(c):
			if c.get_parent() != null:
				c.get_parent().remove_child(c)
			c.queue_free()
	nodes = {}
