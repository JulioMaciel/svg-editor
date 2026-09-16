class_name LayerMenu
extends RefCounted
## Static builder for a "pick a destination layer" PopupMenu -- shared by the Layers panel's
## shape-row "Move to Layer" submenu and the canvas right-click arrange menu's own copy of it, so
## both offer the identical list in the identical order.
##
## Item ids ARE layer ids (no parallel index->id table to keep in sync, unlike
## EditorShell._ARRANGE_MENU_ACTIONS), and the rows mirror the Layers panel's own tree: top of the
## z-order first, each top-level layer immediately followed by its own sub-layers, indented one
## level. Nesting is capped at one level (see LayerData.parent_id), which is why the indent is a
## plain label prefix rather than a real nested submenu.
##
## Pure view helper -- never touches the document. Callers turn the chosen id into a
## TopologyOps.move_shape_to_layer / move_selection_to_layer call themselves.

const _INDENT := "      "  # sub-layer rows only; PopupMenu has no per-item indent of its own


## The rows `populate` builds, as plain data: [{"id": int, "label": String, "depth": int}], top of
## the z-order first, each layer immediately followed by its own sub-layers. Split out of `populate`
## so a non-PopupMenu widget (e.g. LayerSubtractPanel's two OptionButtons) gets the identical order
## without poking at a PopupMenu or an OptionButton's internal popup.
static func rows(doc: AssetDocument) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var order := doc.layers.order()
	order.reverse()  # top of the z-order first, same as LayersPanel.refresh's own row order
	for layer_id in order:
		if doc.layers.is_sub_layer(layer_id):
			continue  # listed under its parent below instead, never twice
		var l := doc.layers.get_layer(layer_id)
		if l == null:
			continue
		out.append({"id": layer_id, "label": l.name, "depth": 0})
		var kids := doc.layers.children_of(layer_id)
		kids.reverse()  # children_of is bottom->top; match the top-first order above
		for sub_id in kids:
			var sl := doc.layers.get_layer(sub_id)
			if sl != null:
				out.append({"id": sub_id, "label": sl.name, "depth": 1})
	return out


## Rebuilds `menu` as one item per layer/sub-layer, returning the total item count. `disabled_ids`
## (layer id -> true) grays out rows that would be a no-op -- the caller's rule for which those are,
## typically "the one layer the moved shapes already all sit on" (with the selection already spread
## across two or more layers, every one of them is still a real destination: moving there
## consolidates the rest onto it). A caller can compare the return value against `disabled_ids.size()`
## to detect "no destination at all" and disable its own submenu item.
static func populate(menu: PopupMenu, doc: AssetDocument, disabled_ids: Dictionary[int, bool] = {}) -> int:
	menu.clear()
	for row in rows(doc):
		_add_row(menu, row["id"], row["label"], row["depth"], disabled_ids)
	return menu.item_count


static func _add_row(menu: PopupMenu, layer_id: int, layer_name: String, depth: int, disabled_ids: Dictionary[int, bool]) -> void:
	menu.add_item(_INDENT.repeat(depth) + layer_name, layer_id)
	if disabled_ids.has(layer_id):
		menu.set_item_disabled(menu.get_item_index(layer_id), true)
