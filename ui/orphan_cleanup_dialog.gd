class_name OrphanCleanupDialog
extends PopupPanel
## Offered when an asset is opened and OrphanScan finds stray geometry -- edges no shape uses and the
## vertices they leave dangling (see OrphanScan for what counts). "Clear Up" removes it as ONE undo
## step (the shell wraps it in begin_change/end_change), so the user can Ctrl+Z it back and clean up by
## hand instead; whatever stays is drawn red in Vertex/Edge mode (CanvasView.set_orphans).
##
## Only the explicit Clear Up button removes anything. Keep, Esc AND clicking outside all leave the
## asset untouched -- the dialog is advisory, and an accidental dismissal must not edit the document.

signal cleanup_confirmed
signal kept

enum { PENDING, CLEAR, KEEP }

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
	title.text = "Stray Geometry"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_box.add_child(title)

	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.custom_minimum_size = Vector2(300.0, 0.0)
	_box.add_child(_label)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override(&"separation", 8)
	_box.add_child(footer)
	var keep_btn := Button.new()
	keep_btn.text = "Keep"
	keep_btn.focus_mode = Control.FOCUS_NONE
	keep_btn.pressed.connect(_on_keep_pressed)
	footer.add_child(keep_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	var clear_btn := Button.new()
	clear_btn.text = "Clear Up"
	clear_btn.focus_mode = Control.FOCUS_NONE
	clear_btn.pressed.connect(_on_clear_pressed)
	footer.add_child(clear_btn)

	add_child(_box)
	popup_hide.connect(_on_hide)
	window_input.connect(_on_window_input)


## Opens the prompt for `edge_count` stray edge(s) and `vertex_count` stray vertex(es), centered.
func open(edge_count: int, vertex_count: int) -> void:
	_result = PENDING
	_label.text = "This asset has %s that no shape uses, usually left behind by a deleted border or hole. Clear them up? Ctrl+Z brings them back, and Vertex/Edge mode marks anything left in red." % _describe(edge_count, vertex_count)
	var content_h := int(_box.get_combined_minimum_size().y) + 16  # PopupPanel content margins (8 top + 8 bottom)
	var room := get_tree().root.size
	popup_centered(Vector2i(mini(340, room.x), mini(content_h, room.y)))


## "3 stray edges and 3 stray vertices" -- either half omitted when zero.
static func _describe(edge_count: int, vertex_count: int) -> String:
	var parts: PackedStringArray = []
	if edge_count > 0:
		parts.append("%d stray %s" % [edge_count, "edge" if edge_count == 1 else "edges"])
	if vertex_count > 0:
		parts.append("%d stray %s" % [vertex_count, "vertex" if vertex_count == 1 else "vertices"])
	return " and ".join(parts)


func _on_keep_pressed() -> void:
	_result = KEEP
	hide()


func _on_clear_pressed() -> void:
	_result = CLEAR
	hide()


func _on_window_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
		_result = KEEP
		hide()


func _on_hide() -> void:
	var r := _result
	_result = PENDING
	if r == CLEAR:
		cleanup_confirmed.emit()
	else:
		kept.emit()  # Keep, Esc and a click outside (PENDING) all leave the document alone
