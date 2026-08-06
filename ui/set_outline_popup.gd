class_name SetOutlinePopup
extends PopupPanel
## Small floating popup listing every OutlineStyleLibrary template as a single-click-to-confirm row
## (reuses `OutlinePanel._Row` outright -- same swatch/hover/click behavior, its `edit_pressed`
## signal fires on exactly the gesture this popup wants to treat as "pick this template") -- opened
## from the Layers panel shape row's right-click "Set Outline" item, anchored at the click's screen
## point (`LayerOpacityPopup`'s point-anchored `edit(...)`/`_popup_sized(at)` idiom, not
## ShapePickerPopup/DirectionPickerPopup's anchor-rect one, since this is triggered from a
## context-menu point, not a button). Rebuilt fresh on every `open()` call (not once in `_ready()`)
## since the library's templates can change between openings (Outline dock New/Delete). Picking a
## row emits `style_chosen(id)` and closes; clicking outside closes with no signal.

signal style_chosen(id: int)

const WANT_SIZE := Vector2i(240, 320)

var _list := VBoxContainer.new()


func _ready() -> void:
	wrap_controls = false
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 1)
	scroll.add_child(_list)
	add_child(scroll)


## Opens the picker seeded with every style in `library`, anchored at `at` (a global screen
## position) and clamped to the screen.
func open(library: OutlineStyleLibrary, at: Vector2) -> void:
	for c in _list.get_children():
		c.queue_free()
	for s in library.styles():
		var row := OutlinePanel._Row.new(s)
		row.edit_pressed.connect(func(id: int) -> void:
			style_chosen.emit(id)
			hide())
		_list.add_child(row)
	_popup_sized(at)


func _popup_sized(at: Vector2) -> void:
	var room := get_tree().root.size
	var size := Vector2i(mini(WANT_SIZE.x, room.x), mini(WANT_SIZE.y, room.y))
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))
