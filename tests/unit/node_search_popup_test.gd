extends "res://tests/framework/node_test_case.gd"
## NodeSearchPopup: filters TextureNodeTypes by an optional predicate and/or search text, confirms
## the selected row (click/Enter/double-click all route through _confirm) by emitting type_selected.


func test_open_filtered_with_no_predicate_lists_every_registered_type() -> void:
	var p := NodeSearchPopup.new()
	_mount(p)
	p.open_filtered(Vector2(50, 50))
	assert_eq(p._ids.size(), TextureNodeTypes.ids().size())


func test_open_filtered_applies_predicate() -> void:
	var p := NodeSearchPopup.new()
	_mount(p)
	p.open_filtered(Vector2(50, 50), func(type_id: StringName) -> bool: return type_id == TextureNodeTypes.TYPE_UV)
	assert_eq(p._ids, [TextureNodeTypes.TYPE_UV] as Array[StringName])


func test_search_text_narrows_list_by_label() -> void:
	var p := NodeSearchPopup.new()
	_mount(p)
	p.open_filtered(Vector2(50, 50))
	p._filter_edit.text = "grad"
	p._rebuild_list("grad")
	assert_eq(p._ids, [TextureNodeTypes.TYPE_GRADIENT] as Array[StringName])


func test_item_activation_emits_type_selected() -> void:
	var p := NodeSearchPopup.new()
	_mount(p)
	p.open_filtered(Vector2(50, 50), func(type_id: StringName) -> bool: return type_id == TextureNodeTypes.TYPE_UV)
	var got: Array[StringName] = []
	p.type_selected.connect(func(t: StringName) -> void: got.append(t))
	p._on_item_activated(0)
	assert_eq(got, [TextureNodeTypes.TYPE_UV] as Array[StringName])


func test_filter_submitted_confirms_currently_selected_row() -> void:
	var p := NodeSearchPopup.new()
	_mount(p)
	p.open_filtered(Vector2(50, 50), func(type_id: StringName) -> bool: return type_id == TextureNodeTypes.TYPE_UV)
	var got: Array[StringName] = []
	p.type_selected.connect(func(t: StringName) -> void: got.append(t))
	p._on_filter_submitted("")
	assert_eq(got, [TextureNodeTypes.TYPE_UV] as Array[StringName])


func test_move_selection_clamps_within_list_bounds() -> void:
	var p := NodeSearchPopup.new()
	_mount(p)
	p.open_filtered(Vector2(50, 50))
	p._move_selection(-5)  # clamp below 0
	assert_eq(p._list.get_selected_items(), [0])
	p._move_selection(10000)  # clamp above the last row
	assert_eq(p._list.get_selected_items(), [p._list.item_count - 1])
