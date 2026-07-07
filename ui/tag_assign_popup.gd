class_name TagAssignPopup
extends PopupPanel
## Lightweight tag-assignment popup: one OptionButton per TagSchema key. Used two ways (see
## CLAUDE.md "Variant tags"): opened from a VariantsPanel row's tag glyph for that one
## DocumentCanvas's own tags (`inherited_tags` passed as the document's file-wide `AssetDocument
## .tags`, so a key with no explicit canvas value shows "(inherit: <file value>)" instead of a bare
## "(none)" — picking it back just clears the canvas's own override, it doesn't delete the file-wide
## default); or opened for the file itself (`AssetDocument.tags`, no `inherited_tags` — nothing sits
## above the file level, so it's always a bare "(none)"). Read-only over the schema — no add/remove
## key/value here, that's TagsPanel/TagKeyEditPopup's job — with one narrow bridge: each key's
## dropdown carries a trailing "+ New value…" sentinel item. Picking it swaps that row's dropdown
## for a LineEdit in place; submitting emits new_value_requested instead of value_assigned, so the
## shell can add the value to the schema and commit the assignment without this popup ever closing
## — this only ever adds a *value* to an *existing* key, never a new key, keeping key creation
## exclusively TagsPanel's job. Every dropdown change (bar the sentinel) commits immediately —
## picking from a fixed enumeration needs no drag-preview/commit/cancel machinery, unlike
## ColorEditPopup/LayerOpacityPopup. Solid opaque background comes from ThemeProvider
## .make_theme()'s shared PopupPanel stylebox.

signal value_assigned(key: String, value: String)  # value == "" means "(none)"/"(inherit)" was picked
signal new_value_requested(key: String, value: String)

const NONE_LABEL := "(none)"
const ADD_VALUE_LABEL := "+ New value…"

var _list := VBoxContainer.new()
var _schema: TagSchema
var _current_tags: Dictionary = {}
var _inherited_tags: Dictionary = {}


func _ready() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override(&"margin", 8)
	box.add_child(_list)
	add_child(box)


## Opens the assign popup for `current_tags` (the entity whose tags are being edited — a
## DocumentCanvas's own tags, or an AssetDocument's file-wide tags) against `schema`, anchored at
## `at` (a global screen position) and clamped to the screen; `at` left at its sentinel default
## centers the popup instead. `inherited_tags`, when non-empty, labels each unset key's "(none)"
## option as "(inherit: <value>)" instead — pass the document's file-wide tags when editing a
## canvas's own tags; leave empty when editing the file-wide tags themselves.
func edit(schema: TagSchema, current_tags: Dictionary, at: Vector2 = Vector2(-1, -1), inherited_tags: Dictionary = {}) -> void:
	_schema = schema
	_current_tags = current_tags
	_inherited_tags = inherited_tags
	_rebuild_rows()
	_popup_sized(at, _schema.keys().size())


## Rebuilds the row list from the current schema/tags in place, without repositioning or resizing
## the popup — called after the inline "+ New value…" bridge adds a value, so the popup doesn't
## jump while the user is mid-assignment. `edit()` itself repositions; this doesn't.
func refresh() -> void:
	_rebuild_rows()


func _rebuild_rows() -> void:
	for c in _list.get_children():
		c.queue_free()
	var keys := _schema.keys()
	if keys.is_empty():
		var lbl := Label.new()
		lbl.text = "No tag keys defined yet — add one in the Tags panel."
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
		_list.add_child(lbl)
	else:
		for key in keys:
			var none_label := NONE_LABEL
			if _inherited_tags.has(key):
				none_label = "(inherit: %s)" % String(_inherited_tags[key])
			_list.add_child(_make_row(key, _schema.values_for(key), String(_current_tags.get(key, "")), none_label))


func _make_row(key: String, values: PackedStringArray, current: String, none_label: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	var name_lbl := Label.new()
	name_lbl.text = key
	name_lbl.custom_minimum_size = Vector2(80.0, 0.0)
	row.add_child(name_lbl)

	var opt := OptionButton.new()
	opt.add_item(none_label)
	opt.set_item_metadata(0, "")
	var selected_idx := 0
	for value in values:
		opt.add_item(value)
		var idx := opt.item_count - 1
		opt.set_item_metadata(idx, value)
		if value == current:
			selected_idx = idx
	opt.add_item(ADD_VALUE_LABEL)
	var add_idx := opt.item_count - 1
	opt.select(selected_idx)
	opt.item_selected.connect(func(idx: int) -> void:
		if idx == add_idx:
			_begin_inline_add(row, opt, key, selected_idx)
		else:
			value_assigned.emit(key, String(opt.get_item_metadata(opt.selected))))
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(opt)
	return row


## Swaps `opt` for an inline LineEdit so a brand-new value can be added without leaving this popup
## (see class doc). Submitting emits new_value_requested; empty submit/blur/Escape restores `opt`
## to `revert_idx` (its selection before "+ New value…" was picked) — a plain cancel.
func _begin_inline_add(row: HBoxContainer, opt: OptionButton, key: String, revert_idx: int) -> void:
	opt.visible = false
	var edit := LineEdit.new()
	edit.placeholder_text = "New value…"
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cancelled := false
	var done := false
	var end_add := func(t: String) -> void:
		if done or not is_instance_valid(edit):
			return
		done = true
		var trimmed := t.strip_edges()
		if not cancelled and not trimmed.is_empty():
			new_value_requested.emit(key, trimmed)  # success rebuilds the whole list via refresh()
		else:
			edit.queue_free()
			if is_instance_valid(opt):  # sibling may already be torn down if this fires during a cascading free
				opt.select(revert_idx)
				opt.visible = true
	edit.text_submitted.connect(func(t: String) -> void: end_add.call(t))
	edit.focus_exited.connect(func() -> void: end_add.call(edit.text))
	edit.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventKey:
			var k := e as InputEventKey
			if k.pressed and k.keycode == KEY_ESCAPE:
				cancelled = true
				edit.release_focus())
	row.add_child(edit)
	edit.grab_focus()


func _popup_sized(at: Vector2, row_count: int) -> void:
	var want := Vector2i(260, 32 + maxi(1, row_count) * 32)
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))
