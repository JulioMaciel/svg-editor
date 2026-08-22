class_name RenderCategoryPopup
extends PopupPanel
## Editor for one asset's `render_category`/`creature_facing`/`color_variant_count` (AssetDocument
## fields backing Atlas Export's game-class codegen, see AssetClassNaming/AssetClassWriter and
## .claude/docs/GAME_ASSET_CLASSES.md / .claude/docs/CREATURE_COLOR_VARIANTS.md) -- opened from the
## FileSystem dock's right-click "Render Category…" item. 4 category buttons (hand-rolled
## exclusivity, not a ButtonGroup, since clicking the already-selected one must clear back to
## uncategorized -- ButtonGroup's own toggle mode doesn't allow that); fixed N/E/S/W facing buttons
## and a Color Variants spinbox, both visible only while Creature is selected. No family field -- a
## creature's grouping family is derived from its own asset name at codegen time
## (AssetClassNaming.creature_family_from_name), not edited here.
##
## Deliberately DIFFERENT from ColorEditPopup/the layers-panel opacity popup: clicking outside the
## popup CANCELS here, it does not commit. Those two popups already apply their value live to the
## canvas on every drag tick, so by the time you click away the visible result is already what you
## wanted -- there's no live preview here (this is inert metadata, not a canvas effect), so an
## accidental outside-click while just glancing away shouldn't silently mutate a possibly-not-even-
## open asset's stored data. Only the explicit Confirm button (or nothing) commits. Enter is likewise
## NOT wired to confirm (unlike ColorEditPopup).

signal committed(category: String, creature_facing: String, color_variant_count: int)
signal cancelled

enum { PENDING, CONFIRM, CANCEL }

var _box := VBoxContainer.new()
var _creature_box := VBoxContainer.new()
var _variant_spin := SpinBox.new()
var _category_buttons: Dictionary[String, Button] = {}
var _facing_buttons: Dictionary[String, Button] = {}
var _category := ""
var _facing := ""
var _variant_count := 1
var _result: int = PENDING


func _ready() -> void:
	var panel_style := ThemeProvider.make_theme().get_stylebox("panel", "PopupPanel").duplicate() as StyleBoxFlat
	panel_style.border_color = ThemeProvider.COLOR_ISLAND_BORDER
	panel_style.set_border_width_all(1)
	add_theme_stylebox_override("panel", panel_style)

	wrap_controls = false
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override(&"separation", 8)

	var title := Label.new()
	title.text = "Render Category"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_box.add_child(title)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 6)
	grid.add_theme_constant_override(&"v_separation", 6)
	_box.add_child(grid)
	_add_category_button(grid, "Static Prop", AssetClassNaming.RENDER_CATEGORY_PROP)
	_add_category_button(grid, "Wind Plant", AssetClassNaming.RENDER_CATEGORY_WIND_PLANT)
	_add_category_button(grid, "FX / Projectile", AssetClassNaming.RENDER_CATEGORY_FX)
	_add_category_button(grid, "Creature", AssetClassNaming.RENDER_CATEGORY_CREATURE)

	_creature_box.add_theme_constant_override(&"separation", 6)
	_box.add_child(_creature_box)
	var facing_label := Label.new()
	facing_label.text = "Facing"
	_creature_box.add_child(facing_label)
	var facing_row := HBoxContainer.new()
	facing_row.add_theme_constant_override(&"separation", 4)
	_creature_box.add_child(facing_row)
	_add_facing_button(facing_row, "N", AssetClassNaming.FACING_N)
	_add_facing_button(facing_row, "E", AssetClassNaming.FACING_E)
	_add_facing_button(facing_row, "S", AssetClassNaming.FACING_S)
	_add_facing_button(facing_row, "W", AssetClassNaming.FACING_W)

	var variant_label := Label.new()
	variant_label.text = "Color Variants"
	_creature_box.add_child(variant_label)
	var variant_row := HBoxContainer.new()
	variant_row.add_theme_constant_override(&"separation", 4)
	_creature_box.add_child(variant_row)
	_variant_spin.min_value = 1
	_variant_spin.max_value = 8
	_variant_spin.step = 1
	_variant_spin.value = 1
	_variant_spin.custom_minimum_size = Vector2(72.0, 0.0)
	_variant_spin.value_changed.connect(func(v: float) -> void: _variant_count = int(v))
	variant_row.add_child(_variant_spin)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override(&"separation", 8)
	_box.add_child(footer)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.focus_mode = Control.FOCUS_NONE
	cancel_btn.pressed.connect(_on_cancel_pressed)
	footer.add_child(cancel_btn)
	var confirm_btn := Button.new()
	confirm_btn.text = "Confirm"
	confirm_btn.focus_mode = Control.FOCUS_NONE
	confirm_btn.pressed.connect(_on_confirm_pressed)
	footer.add_child(confirm_btn)

	scroll.add_child(_box)
	add_child(scroll)
	popup_hide.connect(_on_hide)
	window_input.connect(_on_window_input)


func _add_category_button(parent: Control, label: String, cat: String) -> void:
	var b := Button.new()
	b.text = label
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(_on_category_pressed.bind(cat))
	parent.add_child(b)
	_category_buttons[cat] = b


func _add_facing_button(parent: Control, label: String, facing: String) -> void:
	var b := Button.new()
	b.text = label
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(36.0, 0.0)
	b.pressed.connect(_on_facing_pressed.bind(facing))
	parent.add_child(b)
	_facing_buttons[facing] = b


## Opens the editor seeded with the asset's current fields, anchored at `at` (a global screen
## position -- the right-click that triggered this) and clamped to the screen; `at` left at its
## sentinel default centers the popup instead.
func edit(category: String, creature_facing: String, color_variant_count: int = 1, at: Vector2 = Vector2(-1, -1)) -> void:
	_result = PENDING
	_category = category
	_facing = creature_facing
	_variant_count = maxi(1, color_variant_count)
	_variant_spin.value = _variant_count
	_sync_visuals()
	_popup_sized(at)


func _popup_sized(at: Vector2) -> void:
	var content_h := int(_box.get_combined_minimum_size().y) + 16  # PopupPanel content margins (8 top + 8 bottom)
	var want := Vector2i(300, content_h)
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))


## Clicking the already-selected category clears back to uncategorized -- the only way to un-tag an
## asset, no separate "Clear" action needed.
func _on_category_pressed(cat: String) -> void:
	_category = "" if _category == cat else cat
	if _category == AssetClassNaming.RENDER_CATEGORY_CREATURE and _facing.is_empty():
		_facing = AssetClassNaming.FACING_N  # pre-select a default the instant Creature is chosen,
		                                       # so Confirm never silently invents a facing the user
		                                       # never saw highlighted
	_sync_visuals()


func _on_facing_pressed(facing: String) -> void:
	_facing = "" if _facing == facing else facing
	_sync_visuals()


func _sync_visuals() -> void:
	for cat: String in _category_buttons:
		(_category_buttons[cat] as Button).set_pressed_no_signal(cat == _category)
	for facing: String in _facing_buttons:
		(_facing_buttons[facing] as Button).set_pressed_no_signal(facing == _facing)
	_creature_box.visible = _category == AssetClassNaming.RENDER_CATEGORY_CREATURE


func _on_cancel_pressed() -> void:
	_result = CANCEL
	hide()


func _on_confirm_pressed() -> void:
	_result = CONFIRM
	hide()


# Esc cancels. Enter is deliberately NOT wired to confirm here -- see this file's own class doc.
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
	if r == CONFIRM:
		var is_creature := _category == AssetClassNaming.RENDER_CATEGORY_CREATURE
		var facing := _facing if is_creature else ""
		var variant_count := _variant_count if is_creature else 0
		committed.emit(_category, facing, variant_count)
	else:
		cancelled.emit()  # CANCEL (Esc / Cancel button) *and* PENDING (clicked outside) both discard
