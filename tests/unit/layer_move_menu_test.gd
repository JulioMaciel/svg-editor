extends "res://tests/framework/test_case.gd"
## LayerMoveMenu: the layer row's "Move" cascade -- "To Root", then the layer tree; a layer with
## sub-layers is a submenu ending in "Inside <layer>", a layer without is a plain item. Enablement is
## LayerStore.can_set_parent.


## body (bottom), head with sub-layers eye / mouth / ear, tail (top). Top-first: tail, head (ear, mouth,
## eye), body.
func _face() -> Dictionary:
	var doc := AssetDocument.new()
	var body := doc.layers.order()[0]
	doc.layers.rename(body, "body")
	var head := doc.layers.add("head")
	var eye := doc.layers.add_sub_layer(head, "eye")
	var mouth := doc.layers.add_sub_layer(head, "mouth")
	var ear := doc.layers.add_sub_layer(head, "ear")
	var tail := doc.layers.add("tail")
	return {"doc": doc, "body": body, "head": head, "eye": eye, "mouth": mouth, "ear": ear, "tail": tail}


func _labels(entries: Array[Dictionary]) -> Array[String]:
	var out: Array[String] = []
	for e in entries:
		out.append(String(e["label"]))
	return out


func _entry_for(entries: Array[Dictionary], id: int) -> Dictionary:
	for e in entries:
		if int(e["id"]) == id:
			return e
	return {}


func _ids(ids: Array) -> Array[int]:
	var out: Array[int] = []
	out.assign(ids)
	return out


# --- plan --------------------------------------------------------------------------------------

## "To Root" first (a top-level layer has nowhere to un-nest to, so it is grayed), then the other
## top-level layers top-first; the moving layer is never listed.
func test_plan_leads_with_to_root_then_lists_the_other_layers_top_first() -> void:
	var f := _face()
	var entries := LayerMoveMenu.plan(f["doc"], _ids([f["tail"]]))
	assert_eq(_labels(entries), ["To Root", "head", "body"] as Array[String])
	assert_eq(entries[0]["id"], LayerMoveMenu.ROOT)
	assert_false(entries[0]["enabled"])


## The user's example: hovering head shows eye, mouth, ear -- and "Inside head" as the LAST option.
func test_a_layer_with_sub_layers_lists_them_then_inside_itself_last() -> void:
	var f := _face()
	var head := _entry_for(LayerMoveMenu.plan(f["doc"], _ids([f["tail"]])), f["head"])
	var kids: Array[Dictionary] = head["children"]
	assert_eq(_labels(kids), ["ear", "mouth", "eye", "Inside head"] as Array[String])
	assert_eq(kids[3]["id"], f["head"])
	assert_eq(kids[3]["kind"], LayerMoveMenu.Kind.INSIDE)
	assert_true(kids[3]["enabled"])
	assert_true(head["enabled"])


## A layer without sub-layers expands nothing and needs no "Inside" entry.
func test_a_layer_without_sub_layers_is_a_plain_entry() -> void:
	var f := _face()
	var body := _entry_for(LayerMoveMenu.plan(f["doc"], _ids([f["tail"]])), f["body"])
	assert_true((body["children"] as Array).is_empty())
	assert_true(body["enabled"])


## Layers nest one level deep, so a sub-layer is listed (the hierarchy shows) but cannot be a destination.
func test_sub_layer_entries_are_listed_but_disabled_with_a_tip() -> void:
	var f := _face()
	var head := _entry_for(LayerMoveMenu.plan(f["doc"], _ids([f["tail"]])), f["head"])
	for k in (head["children"] as Array[Dictionary]).slice(0, 3):
		assert_false(k["enabled"], String(k["label"]))
		assert_ne(k["tip"], "", String(k["label"]))
		assert_eq((k["children"] as Array).size(), 0)
	assert_eq((head["children"] as Array[Dictionary])[3]["tip"], "")


## A sub-layer can go to root and to any OTHER top-level layer; its own parent is a no-op, and it is
## not listed under that parent.
func test_a_sub_layer_can_go_to_root_but_not_back_into_its_own_parent() -> void:
	var f := _face()
	var entries := LayerMoveMenu.plan(f["doc"], _ids([f["eye"]]))
	assert_true(entries[0]["enabled"])
	var head := _entry_for(entries, f["head"])
	assert_eq(_labels(head["children"]), ["ear", "mouth", "Inside head"] as Array[String])
	assert_false(head["enabled"])  # nothing inside it would move the eye
	assert_true(_entry_for(entries, f["tail"])["enabled"])
	assert_true(_entry_for(entries, f["body"])["enabled"])


## A parent whose ONLY other child is the mover has nothing to expand: a plain (grayed) item.
func test_a_parent_left_with_no_other_child_is_a_plain_entry() -> void:
	var doc := AssetDocument.new()
	var head := doc.layers.order()[0]
	var eye := doc.layers.add_sub_layer(head, "eye")
	var other := doc.layers.add("other")
	var entries := LayerMoveMenu.plan(doc, _ids([eye]))
	var head_entry := _entry_for(entries, head)
	assert_true((head_entry["children"] as Array).is_empty())
	assert_false(head_entry["enabled"])
	assert_true(_entry_for(entries, other)["enabled"])


## A layer with sub-layers of its own cannot nest (one level), and is already top level: nothing to do.
func test_a_layer_with_sub_layers_has_nowhere_to_go() -> void:
	var f := _face()
	var entries := LayerMoveMenu.plan(f["doc"], _ids([f["head"]]))
	assert_false(LayerMoveMenu.any_enabled(entries))


func test_any_enabled_follows_the_entries() -> void:
	var f := _face()
	assert_true(LayerMoveMenu.any_enabled(LayerMoveMenu.plan(f["doc"], _ids([f["tail"]]))))
	var lone := AssetDocument.new()
	assert_false(LayerMoveMenu.any_enabled(LayerMoveMenu.plan(lone, _ids([lone.layers.order()[0]]))))


## A multi-select: no selected layer is listed; "To Root" needs one of them to be a sub-layer.
func test_a_multi_select_lists_none_of_the_selection_and_enables_per_mover() -> void:
	var f := _face()
	var entries := LayerMoveMenu.plan(f["doc"], _ids([f["tail"], f["body"]]))
	assert_eq(_labels(entries), ["To Root", "head"] as Array[String])
	assert_false(entries[0]["enabled"])
	var mixed := LayerMoveMenu.plan(f["doc"], _ids([f["tail"], f["eye"]]))
	assert_true(mixed[0]["enabled"])
	var head := _entry_for(mixed, f["head"])
	assert_eq(_labels(head["children"]), ["ear", "mouth", "Inside head"] as Array[String])
	assert_true((head["children"] as Array[Dictionary])[2]["enabled"])  # the tail still can


## Every entry's enabled flag is the model's own verdict -- never a second rule.
func test_enabled_flags_agree_with_can_set_parent() -> void:
	var f := _face()
	var doc: AssetDocument = f["doc"]
	for mover in [f["tail"], f["eye"], f["head"], f["body"]]:
		var entries := LayerMoveMenu.plan(doc, _ids([mover]))
		assert_eq(entries[0]["enabled"], doc.layers.can_set_parent(mover, -1))
		for e in entries.slice(1):
			var kids: Array[Dictionary] = e["children"]
			var inside_ok: bool = doc.layers.can_set_parent(mover, int(e["id"]))
			if kids.is_empty():
				assert_eq(e["enabled"], inside_ok)
			else:
				assert_eq(kids[kids.size() - 1]["enabled"], inside_ok)


func test_a_blank_layer_name_falls_back_to_layer_n() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	doc.layers.rename(a, "")
	var entries := LayerMoveMenu.plan(doc, _ids([b]))
	assert_eq(entries[1]["label"], "Layer %d" % (a + 1))


func test_sentinels_are_non_negative_and_not_layer_ids() -> void:
	assert_gt(LayerMoveMenu.ROOT, 0)
	assert_gt(LayerMoveMenu.SUBMENU, 0)
	assert_ne(LayerMoveMenu.ROOT, LayerMoveMenu.SUBMENU)
	var doc := AssetDocument.new()
	for i in 50:
		doc.layers.add()
	assert_false(doc.layers.has(LayerMoveMenu.ROOT))
	assert_false(doc.layers.has(LayerMoveMenu.SUBMENU))


func test_parent_for_maps_root_to_the_models_top_level_marker() -> void:
	assert_eq(LayerMoveMenu.parent_for(LayerMoveMenu.ROOT), -1)
	assert_eq(LayerMoveMenu.parent_for(7), 7)


# --- populate ----------------------------------------------------------------------------------

func _populated(f: Dictionary, moving: Array, picks: Array) -> PopupMenu:
	var menu := PopupMenu.new()
	var entries := LayerMoveMenu.plan(f["doc"], _ids(moving))
	LayerMoveMenu.populate(menu, entries, func(id: int) -> void: picks.append(id))
	return menu


func test_populate_builds_to_root_a_separator_then_the_layers() -> void:
	var f := _face()
	var menu := _populated(f, [f["tail"]], [])
	assert_eq(menu.get_item_text(0), "To Root")
	assert_eq(menu.get_item_id(0), LayerMoveMenu.ROOT)
	assert_true(menu.is_item_separator(1))
	assert_eq(menu.get_item_text(2), "head")
	assert_eq(menu.get_item_text(3), "body")
	assert_eq(menu.item_count, 4)
	menu.free()


## head opens a submenu; body does not.
func test_only_a_layer_with_sub_layers_opens_a_submenu() -> void:
	var f := _face()
	var menu := _populated(f, [f["tail"]], [])
	assert_not_null(menu.get_item_submenu_node(2))
	assert_null(menu.get_item_submenu_node(3))
	menu.free()


func test_the_submenu_lists_the_sub_layers_then_a_separator_and_inside_last() -> void:
	var f := _face()
	var menu := _populated(f, [f["tail"]], [])
	var sub: PopupMenu = menu.get_item_submenu_node(2)
	assert_eq(sub.item_count, 5)
	assert_eq([sub.get_item_text(0), sub.get_item_text(1), sub.get_item_text(2)], ["ear", "mouth", "eye"])
	assert_eq(sub.get_item_id(0), f["ear"])
	assert_true(sub.is_item_separator(3))
	assert_eq(sub.get_item_text(4), "Inside head")
	assert_eq(sub.get_item_id(4), f["head"])
	# The sub-layers cannot hold layers; "Inside head" can.
	for i in 3:
		assert_true(sub.is_item_disabled(i))
		assert_ne(sub.get_item_tooltip(i), "")
	assert_false(sub.is_item_disabled(4))
	menu.free()


## Moving the eye: [To Root, separator, tail, head >, body]. head's submenu holds nothing the eye can
## still go to (it is already inside), so the item that opens it is grayed rather than a dead end.
func test_disabled_flags_follow_the_plan() -> void:
	var f := _face()
	var menu := _populated(f, [f["eye"]], [])
	assert_eq(menu.item_count, 5)
	assert_false(menu.is_item_disabled(0))  # To Root: the eye is a sub-layer
	assert_false(menu.is_item_disabled(2))  # tail
	assert_true(menu.is_item_disabled(3))   # head
	assert_false(menu.is_item_disabled(4))  # body
	var sub: PopupMenu = menu.get_item_submenu_node(3)
	assert_eq([sub.get_item_text(0), sub.get_item_text(1), sub.get_item_text(3)], ["ear", "mouth", "Inside head"])
	assert_true(sub.is_item_disabled(3))    # already inside head
	menu.free()


## The submenu item itself only opens (SUBMENU id), so it can never double as a pick of the layer.
func test_a_submenu_parent_item_carries_the_submenu_id_not_the_layer_id() -> void:
	var f := _face()
	var menu := _populated(f, [f["tail"]], [])
	assert_eq(menu.get_item_id(2), LayerMoveMenu.SUBMENU)
	menu.free()


## A pick on ANY level reaches the callback with the item's id.
func test_a_pick_on_any_level_reaches_the_callback() -> void:
	var f := _face()
	var picks: Array = []
	var menu := _populated(f, [f["tail"]], picks)
	var sub: PopupMenu = menu.get_item_submenu_node(2)
	menu.id_pressed.emit(LayerMoveMenu.ROOT)
	menu.id_pressed.emit(f["body"])
	sub.id_pressed.emit(f["head"])
	assert_eq(picks, [LayerMoveMenu.ROOT, f["body"], f["head"]])
	menu.free()


## Rebuilding hands back a fresh tree: the previous submenus are freed, and a pick fires once.
func test_populate_again_replaces_the_previous_cascade() -> void:
	var f := _face()
	var picks: Array = []
	var menu := PopupMenu.new()
	var on_pick := func(id: int) -> void: picks.append(id)
	LayerMoveMenu.populate(menu, LayerMoveMenu.plan(f["doc"], _ids([f["tail"]])), on_pick)
	LayerMoveMenu.populate(menu, LayerMoveMenu.plan(f["doc"], _ids([f["tail"]])), on_pick)
	assert_eq(menu.get_child_count(), 1)  # head's submenu only -- the first build's was freed
	assert_eq(menu.item_count, 4)
	menu.id_pressed.emit(f["body"])
	assert_eq(picks, [f["body"]])  # wired once, not once per build
	menu.free()
