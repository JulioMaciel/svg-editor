class_name LayerMenu
extends RefCounted
## Static builder for a "pick a destination layer" PopupMenu -- shared by the Layers panel's
## shape-row "Move to Layer" submenu and the canvas right-click arrange menu's own copy of it, so
## both offer the identical list in the identical order.
##
## Item ids ARE layer ids (no parallel index->id table to keep in sync, unlike
## CanvasMenusController.ARRANGE_ACTIONS), and the rows mirror the Layers panel's own tree: top of the
## z-order first, each top-level layer immediately followed by its own sub-layers, indented one
## level. Nesting is capped at one level (see LayerData.parent_id), which is why the indent is a
## plain label prefix rather than a real nested submenu. The one non-layer item is the leading
## "New Layer" entry, whose id is `LayerTargets.NEW_LAYER`.
##
## Pure view helper -- never touches the document. Callers turn the chosen id into a
## LayerEditOps.move_shape_to_layer / move_selection_to_layer call themselves, resolving `NEW_LAYER`
## into a freshly minted layer first (LayersService.move_target).

const _INDENT := "      "  # sub-layer rows only; PopupMenu has no per-item indent of its own


## Rebuilds `menu` as a leading "New Layer" item (`NEW_LAYER`), a separator, then one item per
## layer/sub-layer. `disabled_ids` (layer id -> true) grays out rows that would be a no-op -- the
## caller's rule for which those are, typically "the one layer the moved shapes already all sit on"
## (with the selection already spread across two or more layers, every one of them is still a real
## destination: moving there consolidates the rest onto it). "New Layer" is never one of them: a
## layer that does not exist yet holds none of the moved shapes, so a destination always exists, a
## one-layer document included -- which is why a caller never needs to disable its own submenu item.
static func populate(menu: PopupMenu, doc: AssetDocument, disabled_ids: Dictionary[int, bool] = {}) -> void:
	menu.clear()
	menu.add_item("New Layer", LayerTargets.NEW_LAYER)
	menu.add_separator()
	for row in LayerTargets.rows(doc):
		_add_row(menu, row["id"], row["label"], row["depth"], disabled_ids)


static func _add_row(menu: PopupMenu, layer_id: int, layer_name: String, depth: int, disabled_ids: Dictionary[int, bool]) -> void:
	menu.add_item(_INDENT.repeat(depth) + layer_name, layer_id)
	if disabled_ids.has(layer_id):
		menu.set_item_disabled(menu.get_item_index(layer_id), true)
