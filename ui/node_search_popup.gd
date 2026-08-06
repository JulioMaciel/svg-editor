class_name NodeSearchPopup
extends PopupPanel
## Reusable searchable node-type picker (UE-Blueprint-style "drag pin to empty space" / "right-click
## canvas" node creation) for TextureGraphEditor. Stateless between opens beyond its own filter text
## — `open_filtered` fully resets it. No knowledge of TextureGraphEditor or TextureGraph; only reads
## the type registry.

signal type_selected(type_id: StringName)

var _filter_edit := LineEdit.new()
var _list := ItemList.new()
var _all_filter: Callable = Callable()
var _ids: Array[StringName] = []


func _ready() -> void:
	var vb := VBoxContainer.new()
	_filter_edit.placeholder_text = "Search node type…"
	_filter_edit.text_changed.connect(TextFilters.dash_to_underscore.bind(_filter_edit))
	_filter_edit.text_changed.connect(_on_filter_changed)
	_filter_edit.text_submitted.connect(_on_filter_submitted)
	_filter_edit.gui_input.connect(_on_filter_gui_input)
	vb.add_child(_filter_edit)
	_list.custom_minimum_size = Vector2(220, 240)
	_list.item_activated.connect(_on_item_activated)
	vb.add_child(_list)
	add_child(vb)


## `filter`, if valid, is a `Callable(type_id: StringName) -> bool` predicate; an invalid Callable
## (the default) shows every registered node type.
func open_filtered(global_pos: Vector2, filter: Callable = Callable()) -> void:
	_all_filter = filter
	_filter_edit.text = ""
	_rebuild_list("")
	popup(Rect2i(Vector2i(global_pos), Vector2i(240, 280)))
	_filter_edit.grab_focus()


func _on_filter_changed(text: String) -> void:
	_rebuild_list(text)


func _rebuild_list(search: String) -> void:
	_list.clear()
	_ids.clear()
	var s := search.to_lower()
	for type_id in TextureNodeTypes.ids():
		var def := TextureNodeTypes.get_def(type_id)
		if def == null:
			continue
		if _all_filter.is_valid() and not _all_filter.call(type_id):
			continue
		if s != "" and not def.label.to_lower().contains(s):
			continue
		_list.add_item(def.label)
		_ids.append(type_id)
	if _list.item_count > 0:
		_list.select(0)


func _on_filter_submitted(_text: String) -> void:
	_confirm_selected()


func _on_item_activated(index: int) -> void:
	_confirm(index)


func _confirm_selected() -> void:
	var selected := _list.get_selected_items()
	if not selected.is_empty():
		_confirm(selected[0])


func _confirm(index: int) -> void:
	if index < 0 or index >= _ids.size():
		return
	var type_id := _ids[index]
	hide()
	type_selected.emit(type_id)


## Lets arrow keys browse the result list while the LineEdit keeps input focus for typing.
func _on_filter_gui_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		var key_event := event as InputEventKey
		if key_event.keycode == KEY_DOWN:
			_move_selection(1)
			_filter_edit.accept_event()
		elif key_event.keycode == KEY_UP:
			_move_selection(-1)
			_filter_edit.accept_event()


func _move_selection(delta: int) -> void:
	if _list.item_count == 0:
		return
	var selected := _list.get_selected_items()
	var current := selected[0] if not selected.is_empty() else -1
	var next: int = clampi(current + delta, 0, _list.item_count - 1)
	_list.select(next)
	_list.ensure_current_is_visible()
