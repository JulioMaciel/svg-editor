class_name LayerMoveMenu
extends RefCounted
## The layer row's "Move" cascade (right-click a layer, or a 2+ multi-select of them): where the picked
## layer(s) can go, laid out as the layer tree itself. "To Root" leads (un-nests a sub-layer), then
## every layer top-first. A layer with sub-layers is a submenu listing them with "Inside <layer>" as its
## LAST item (the submenu item itself only opens, so it cannot also be the pick); a layer without any is
## a plain item and expands nothing. The moving layers are never listed (nor anything inside them).
## Item id = layer id (no parallel table), except `ROOT` and a submenu's own parent item (`SUBMENU`).
##
## `plan` is pure data over the document: whether an entry is enabled is `LayerStore.can_set_parent`, the
## SAME rule `set_parent` refuses by, so an entry is enabled exactly when picking it works -- including
## the one-level nesting cap, which is why a sub-layer is listed but grayed out (it cannot hold layers).
## `populate` turns a plan into PopupMenus. Never mutates the document; the caller turns a pick into
## LayerEditOps.move_layer_to_parent, mapping `ROOT` to -1 first (`parent_for`).

## "To Root"'s item id. Real layer ids count up from 0, so a huge value can never be one; it cannot be
## negative instead (PopupMenu reports an item whose id is below 0 on `id_pressed` as its INDEX).
const ROOT := 1 << 29
## The id of an item that only opens a submenu. Never a pick: should a click on it ever reach `on_pick`,
## the move refuses it like any unknown layer.
const SUBMENU := ROOT + 1

enum Kind { ROOT, LAYER, INSIDE }

const _TIP_ONE_LEVEL := "A sub-layer cannot hold other layers (layers nest one level deep)"


## What a pick's item id means to the model: -1 (top level) for `ROOT`, else the layer id itself.
static func parent_for(id: int) -> int:
	return -1 if id == ROOT else id


## The cascade as plain data, top level first: [{"kind": Kind, "id": int, "label": String, "enabled": bool,
## "tip": String, "children": Array[Dictionary]}]. `moving` = the layers being moved; an entry is enabled
## when at least one of them could go there. A submenu entry is enabled while anything inside it is.
static func plan(doc: AssetDocument, moving: Array[int]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.append(_entry(Kind.ROOT, ROOT, "To Root", _can_move(doc, moving, -1), "", []))
	out.append_array(_layer_entries(doc, -1, moving))
	return out


## Whether any entry would move anything -- what the parent "Move" item enables on.
static func any_enabled(entries: Array[Dictionary]) -> bool:
	for e in entries:
		if bool(e["enabled"]):
			return true
	return false


## Rebuilds `menu` from `plan`'s entries: a plain item per childless layer, a submenu (a child of its
## parent menu, rebuilt every time) per layer with sub-layers. Every level routes a pick to `on_pick(id)`.
static func populate(menu: PopupMenu, entries: Array[Dictionary], on_pick: Callable) -> void:
	menu.clear(true)  # also frees the submenus a previous build hung off it
	if not menu.id_pressed.is_connected(on_pick):
		menu.id_pressed.connect(on_pick)
	var previous := -1
	for e in entries:
		var kind: int = e["kind"]
		if kind == Kind.INSIDE or previous == Kind.ROOT:
			menu.add_separator()
		previous = kind
		var label: String = e["label"]
		var children: Array[Dictionary] = e["children"]
		if children.is_empty():
			menu.add_item(label, int(e["id"]))
		else:
			var sub := PopupMenu.new()
			populate(sub, children, on_pick)
			menu.add_submenu_node_item(label, sub, SUBMENU)
		var index := menu.item_count - 1
		menu.set_item_disabled(index, not bool(e["enabled"]))
		var tip: String = e["tip"]
		if not tip.is_empty():
			menu.set_item_tooltip(index, tip)


## `parent_id`'s direct children as entries, top of the z-order first (the Layers panel's own order);
## `parent_id == -1` is the top level. Each layer carries its own sub-tree, so the cascade follows
## whatever depth the model allows.
static func _layer_entries(doc: AssetDocument, parent_id: int, moving: Array[int]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ids := doc.layers.children_of(parent_id)  # bottom -> top
	ids.reverse()
	for id in ids:
		if not moving.has(id):
			out.append(_layer_entry(doc, id, moving))
	return out


static func _layer_entry(doc: AssetDocument, id: int, moving: Array[int]) -> Dictionary:
	var layer_name := _name(doc, id)
	var here := _can_move(doc, moving, id)
	var kids := _layer_entries(doc, id, moving)
	if kids.is_empty():
		var tip := _TIP_ONE_LEVEL if not here and doc.layers.is_sub_layer(id) else ""
		return _entry(Kind.LAYER, id, layer_name, here, tip, kids)
	var any_inside := here
	for k in kids:
		any_inside = any_inside or bool(k["enabled"])
	kids.append(_entry(Kind.INSIDE, id, "Inside " + layer_name, here, "", []))
	return _entry(Kind.LAYER, id, layer_name, any_inside, "", kids)


static func _entry(kind: int, id: int, label: String, enabled: bool, tip: String, children: Array[Dictionary]) -> Dictionary:
	return {"kind": kind, "id": id, "label": label, "enabled": enabled, "tip": tip, "children": children}


## True if at least one of `moving` could be reparented to `parent_id` (-1 = root).
static func _can_move(doc: AssetDocument, moving: Array[int], parent_id: int) -> bool:
	for id in moving:
		if doc.layers.can_set_parent(id, parent_id):
			return true
	return false


## The layer's name, or the "Layer N" fallback `LayerStore.add` mints, so a blanked name still reads.
static func _name(doc: AssetDocument, id: int) -> String:
	var l := doc.layers.get_layer(id)
	return l.name if l != null and l.name != "" else "Layer %d" % (id + 1)
