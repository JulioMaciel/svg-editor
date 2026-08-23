class_name ComponentDeleteDialog
extends PopupPanel
## Confirmation for deleting a layer/sub-layer that owns one or more Component masters with live
## instances (ComponentOps.masters_removed_by_layer_delete/instances_of_any) -- offers "Delete
## Instances Too" (cascade) or "Detach Instances" (each instance freezes as a plain independent
## layer, keeping its current synced shape/colors) instead of silently orphaning them. See
## .claude/docs/COMPONENTS.md.
##
## Same convention as RenderCategoryPopup: clicking outside CANCELS, it does not pick either option
## -- this dialog guards a destructive action, so an accidental outside-click while just glancing
## away must not silently destroy or detach anything.

signal cascade_delete_confirmed
signal detach_confirmed
signal cancelled

enum { PENDING, CASCADE, DETACH, CANCEL }

var _box := VBoxContainer.new()
var _label := Label.new()
var _result: int = PENDING


func _ready() -> void:
	var panel_style := ThemeProvider.make_theme().get_stylebox("panel", "PopupPanel").duplicate() as StyleBoxFlat
	panel_style.border_color = ThemeProvider.COLOR_ISLAND_BORDER
	panel_style.set_border_width_all(1)
	add_theme_stylebox_override("panel", panel_style)

	wrap_controls = false
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override(&"separation", 8)

	var title := Label.new()
	title.text = "Delete Component"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_box.add_child(title)

	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.custom_minimum_size = Vector2(260.0, 0.0)
	_box.add_child(_label)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override(&"separation", 8)
	_box.add_child(footer)
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.focus_mode = Control.FOCUS_NONE
	cancel_btn.pressed.connect(_on_cancel_pressed)
	footer.add_child(cancel_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	var detach_btn := Button.new()
	detach_btn.text = "Detach Instances"
	detach_btn.focus_mode = Control.FOCUS_NONE
	detach_btn.pressed.connect(_on_detach_pressed)
	footer.add_child(detach_btn)
	var cascade_btn := Button.new()
	cascade_btn.text = "Delete Instances Too"
	cascade_btn.focus_mode = Control.FOCUS_NONE
	cascade_btn.pressed.connect(_on_cascade_pressed)
	footer.add_child(cascade_btn)

	add_child(_box)
	popup_hide.connect(_on_hide)
	window_input.connect(_on_window_input)


## Opens the confirmation for a delete that would destroy `master_count` component master(s) with
## `instance_count` live instance(s) between them, anchored at `at` (a global screen position,
## clamped to the screen); `at` left at its sentinel default centers the popup instead.
func open(master_count: int, instance_count: int, at: Vector2 = Vector2(-1, -1)) -> void:
	_result = PENDING
	var master_word := "component" if master_count == 1 else "components"
	var instance_word := "instance" if instance_count == 1 else "instances"
	_label.text = "This also removes %d %s with %d live %s. Delete the instances too, or detach them into independent layers first?" % [master_count, master_word, instance_count, instance_word]
	_popup_sized(at)


func _popup_sized(at: Vector2) -> void:
	var content_h := int(_box.get_combined_minimum_size().y) + 16  # PopupPanel content margins (8 top + 8 bottom)
	var want := Vector2i(320, content_h)
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))


func _on_cancel_pressed() -> void:
	_result = CANCEL
	hide()


func _on_detach_pressed() -> void:
	_result = DETACH
	hide()


func _on_cascade_pressed() -> void:
	_result = CASCADE
	hide()


# Esc cancels, same as RenderCategoryPopup. Enter is deliberately NOT wired to either action --
# this is a destructive-action confirmation, it should never fire from a stray keypress.
func _on_window_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if k.keycode == KEY_ESCAPE:
		_result = CANCEL
		hide()


func _on_hide() -> void:
	var r := _result
	_result = PENDING
	match r:
		CASCADE:
			cascade_delete_confirmed.emit()
		DETACH:
			detach_confirmed.emit()
		_:
			cancelled.emit()  # CANCEL (Esc / Cancel button) *and* PENDING (clicked outside) both discard
