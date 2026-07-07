class_name TagAssignPopup
extends PopupPanel
## Tag-assignment popup: one pill-picker row per TagSchema key. Used two ways (see CLAUDE.md
## "Variant tags"): opened from a VariantsPanel row's tag glyph for that one DocumentCanvas's own
## tags (`inherited_tags` passed as the document's file-wide `AssetDocument.tags`, so an unset key
## shows its inherited value as a hollow "○ value" pill instead of nothing being selected — picking
## a different pill overrides it, clicking the same pill again or the "↺ inherit" link clears the
## override back to inherited); or opened for the file itself (`AssetDocument.tags`, no
## `inherited_tags` — nothing sits above the file level, so there's no inherit affordance). Picking
## a value commits immediately — no drag-preview/commit/cancel machinery, unlike
## ColorEditPopup/LayerOpacityPopup. Two narrow bridges keep this otherwise read-only over the
## schema (add/remove/rename key or value is TagsPanel/TagKeyEditPopup's job): a trailing "+" pill
## per key swaps to a LineEdit for a brand-new *value* on an *existing* key (`new_value_requested`);
## a "+ New tag type…" row at the bottom swaps to two LineEdits for a brand-new *key* (+ optional
## first value) (`new_key_requested`) — so a never-before-used tag type can be created without ever
## leaving this popup. Solid opaque background comes from ThemeProvider.make_theme()'s shared
## PopupPanel stylebox; content scrolls (mirrors the design's own overflow:auto) since pill rows can
## wrap to more than one line.

signal value_assigned(key: String, value: String)  # value == "" means "(none)"/"(inherit)" was picked
signal new_value_requested(key: String, value: String)
signal new_key_requested(key: String, value: String)  # value may be "" (key created with no values yet)

const ADD_VALUE_LABEL := "+"
const ADD_TYPE_LABEL := "+ New tag type…"
const OWN_MARK := "● "   # ●
const INHERITED_MARK := "○ "  # ○
const REVERT_LABEL := "↺ inherit"  # ↺ inherit

const POPUP_WIDTH := 280
const MAX_HEIGHT := 400

var _list := VBoxContainer.new()
var _schema: TagSchema
var _current_tags: Dictionary = {}
var _inherited_tags: Dictionary = {}
var _adding_type := false


func _ready() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override(&"margin", 8)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	box.add_child(scroll)
	add_child(box)


## Opens the assign popup for `current_tags` (the entity whose tags are being edited — a
## DocumentCanvas's own tags, or an AssetDocument's file-wide tags) against `schema`, anchored at
## `at` (a global screen position) and clamped to the screen; `at` left at its sentinel default
## centers the popup instead. `inherited_tags`, when non-empty, shows each unset key's inherited
## value as a hollow pill instead of nothing being selected — pass the document's file-wide tags
## when editing a canvas's own tags; leave empty when editing the file-wide tags themselves.
func edit(schema: TagSchema, current_tags: Dictionary, at: Vector2 = Vector2(-1, -1), inherited_tags: Dictionary = {}) -> void:
	_schema = schema
	_current_tags = current_tags
	_inherited_tags = inherited_tags
	_adding_type = false
	_rebuild_rows()
	_popup_sized(at, _schema.keys().size())


## Rebuilds the row list from the current schema/tags in place, without repositioning or resizing
## the popup — called after either inline bridge (new value, new key) adds to the schema, so the
## popup doesn't jump mid-assignment. `edit()` itself repositions; this doesn't.
func refresh() -> void:
	_rebuild_rows()


func _rebuild_rows() -> void:
	for c in _list.get_children():
		c.queue_free()
	var keys := _schema.keys()
	if keys.is_empty():
		var lbl := Label.new()
		lbl.text = "No tag keys defined yet."
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
		_list.add_child(lbl)
	else:
		for key in keys:
			_list.add_child(_make_row(key, _schema.values_for(key), String(_current_tags.get(key, ""))))
	_list.add_child(_make_add_type_row())


func _make_row(key: String, values: PackedStringArray, current: String) -> VBoxContainer:
	var has_inherited := _inherited_tags.has(key)
	var inherited_value := String(_inherited_tags.get(key, ""))

	var wrap := VBoxContainer.new()
	var header := HBoxContainer.new()
	var name_lbl := Label.new()
	name_lbl.text = key
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(name_lbl)
	if has_inherited and not current.is_empty():
		var revert := Button.new()
		revert.flat = true
		revert.focus_mode = Control.FOCUS_NONE
		revert.text = REVERT_LABEL
		revert.add_theme_color_override(&"font_color", ThemeProvider.COLOR_ACCENT)
		revert.pressed.connect(func() -> void: value_assigned.emit(key, ""))
		header.add_child(revert)
	wrap.add_child(header)

	var flow := HFlowContainer.new()
	for value in values:
		flow.add_child(_make_value_pill(key, value, current, has_inherited, inherited_value))
	flow.add_child(_make_add_value_pill(flow, key))
	wrap.add_child(flow)
	return wrap


func _make_value_pill(key: String, value: String, current: String, has_inherited: bool, inherited_value: String) -> Button:
	var btn := Button.new()
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	if value == current:
		btn.text = OWN_MARK + value
		btn.add_theme_color_override(&"font_color", ThemeProvider.COLOR_ACCENT)
	elif current.is_empty() and has_inherited and value == inherited_value:
		btn.text = INHERITED_MARK + value
		btn.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	else:
		btn.text = value
		btn.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	btn.pressed.connect(func() -> void:
		value_assigned.emit(key, "" if value == current else value))
	return btn


func _make_add_value_pill(flow: HFlowContainer, key: String) -> Button:
	var add_btn := Button.new()
	add_btn.flat = true
	add_btn.focus_mode = Control.FOCUS_NONE
	add_btn.text = ADD_VALUE_LABEL
	add_btn.pressed.connect(func() -> void: _begin_inline_add_value(flow, add_btn, key))
	return add_btn


## Swaps `add_btn` for an inline LineEdit so a brand-new value can be added without leaving this
## popup (see class doc). Submitting emits new_value_requested; empty submit/blur/Escape restores
## `add_btn`, a plain cancel.
func _begin_inline_add_value(flow: HFlowContainer, add_btn: Button, key: String) -> void:
	add_btn.visible = false
	var edit := LineEdit.new()
	edit.placeholder_text = "new value…"
	edit.custom_minimum_size = Vector2(100.0, 0.0)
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
			if is_instance_valid(add_btn):  # sibling may already be torn down if this fires during a cascading free
				add_btn.visible = true
	edit.text_submitted.connect(func(t: String) -> void: end_add.call(t))
	edit.focus_exited.connect(func() -> void: end_add.call(edit.text))
	edit.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventKey:
			var k := e as InputEventKey
			if k.pressed and k.keycode == KEY_ESCAPE:
				cancelled = true
				edit.release_focus())
	flow.add_child(edit)
	edit.grab_focus()


## Bottom-of-list "+ New tag type…" bridge — idle state is a plain button; pressed swaps for two
## inline LineEdits (type name, first value). Submitting either (key required, value optional)
## emits new_key_requested and resets to idle (success rebuilds the whole list via refresh(), same
## contract as _begin_inline_add_value); Escape/blur-with-empty-key cancels back to the button.
func _make_add_type_row() -> Control:
	if not _adding_type:
		var btn := Button.new()
		btn.flat = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.text = ADD_TYPE_LABEL
		btn.add_theme_color_override(&"font_color", ThemeProvider.COLOR_ACCENT)
		btn.pressed.connect(func() -> void:
			_adding_type = true
			_rebuild_rows())
		return btn

	var row := HBoxContainer.new()
	var key_edit := LineEdit.new()
	key_edit.placeholder_text = "type name"
	key_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var value_edit := LineEdit.new()
	value_edit.placeholder_text = "first value"
	value_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(key_edit)
	row.add_child(value_edit)

	var cancelled := false
	var done := false
	var submit := func() -> void:
		if done:
			return
		var key := key_edit.text.strip_edges()
		var value := value_edit.text.strip_edges()
		if cancelled or key.is_empty():
			done = true
			_adding_type = false
			_rebuild_rows()
			return
		done = true
		new_key_requested.emit(key, value)  # success rebuilds the whole list via refresh()
	var on_key_event := func(e: InputEvent) -> void:
		if e is InputEventKey:
			var k := e as InputEventKey
			if k.pressed and k.keycode == KEY_ESCAPE:
				cancelled = true
				submit.call()
	key_edit.text_submitted.connect(func(_t: String) -> void: submit.call())
	value_edit.text_submitted.connect(func(_t: String) -> void: submit.call())
	key_edit.focus_exited.connect(func() -> void:
		if not value_edit.has_focus():
			submit.call())
	value_edit.focus_exited.connect(func() -> void:
		if not key_edit.has_focus():
			submit.call())
	key_edit.gui_input.connect(on_key_event)
	value_edit.gui_input.connect(on_key_event)
	key_edit.grab_focus.call_deferred()
	return row


func _popup_sized(at: Vector2, row_count: int) -> void:
	var want := Vector2i(POPUP_WIDTH, mini(MAX_HEIGHT, 40 + maxi(1, row_count) * 56))
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))
