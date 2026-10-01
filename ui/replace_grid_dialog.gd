class_name ReplaceGridDialog
extends PopupPanel
## Confirms the Assets column's "Update Grid Asset": re-converting an SVG asset into its existing grid
## twin (the grid asset under the same name) REPLACES that asset, and every edit made to it since it was
## converted goes with it -- a store-level write, outside the open document's undo history, so it cannot
## be undone. Only the explicit Replace button acts; Cancel, Esc and a click outside all leave the store
## alone (the OrphanCleanupDialog idiom).

signal replace_confirmed(svg_key: String, grid_key: String)

enum { PENDING, REPLACE, CANCEL }

var _box := VBoxContainer.new()
var _label := Label.new()
var _result: int = PENDING
var _svg_key := ""
var _grid_key := ""


func _ready() -> void:
	var panel_style := ThemeProvider.make_theme().get_stylebox("panel", "PopupPanel").duplicate() as StyleBoxFlat
	panel_style.border_color = ThemeProvider.COLOR_ISLAND_BORDER
	panel_style.set_border_width_all(1)
	add_theme_stylebox_override("panel", panel_style)

	wrap_controls = false
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override(&"separation", 8)

	var title := Label.new()
	title.text = "Update Grid Asset"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_box.add_child(title)

	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.custom_minimum_size = Vector2(300.0, 0.0)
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
	var replace_btn := Button.new()
	replace_btn.text = "Replace"
	replace_btn.focus_mode = Control.FOCUS_NONE
	replace_btn.pressed.connect(_on_replace_pressed)
	footer.add_child(replace_btn)

	add_child(_box)
	popup_hide.connect(_on_hide)
	window_input.connect(_on_window_input)


## Asks whether to re-convert SVG asset `svg_key` into its grid twin `grid_key`, centered.
func open(svg_key: String, grid_key: String) -> void:
	_result = PENDING
	_svg_key = svg_key
	_grid_key = grid_key
	_label.text = message(svg_key, grid_key)
	var content_h := int(_box.get_combined_minimum_size().y) + 16  # PopupPanel content margins (8 top + 8 bottom)
	var room := get_tree().root.size
	popup_centered(Vector2i(mini(340, room.x), mini(content_h, room.y)))


## The twin shares its source's name, so the text says which is which: "the SVG asset" and "the grid
## asset", each by the name shown in the Assets panel.
static func message(svg_key: String, grid_key: String) -> String:
	return "Convert the SVG asset \"%s\" again and replace the grid asset \"%s\" with the result? Every edit made to the grid asset since it was converted is lost, and this cannot be undone. Its render category, facing, colour variants and terrain family are kept." % [
		SvgAssetKey.shown(svg_key.get_file()), grid_key.get_file()]


func _on_cancel_pressed() -> void:
	_result = CANCEL
	hide()


func _on_replace_pressed() -> void:
	_result = REPLACE
	hide()


func _on_window_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
		_result = CANCEL
		hide()


func _on_hide() -> void:
	var r := _result
	_result = PENDING
	if r == REPLACE:
		replace_confirmed.emit(_svg_key, _grid_key)
