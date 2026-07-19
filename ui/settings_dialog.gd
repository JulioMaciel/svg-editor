class_name SettingsDialog
extends PopupPanel
## Modal editor for app-wide/per-document preferences: tile period, export px-per-cell, on-screen
## canvas zoom base, atlas page size + target dir, and the debug-log toggle. A bottom button opens
## the existing ShortcutsDialog unchanged. Pure view + intent emitter — the shell seeds values via
## open() and owns persistence/side-effects; this dialog never touches Settings or the document
## directly. Atlas page size/target dir used to live only on the now-removed manual Export dialog —
## export runs autonomously now (see AtlasExportCoordinator), so this is the only place left to edit
## them.

signal tile_period_changed(v: int)
signal px_per_cell_changed(v: int)
signal canvas_px_changed(v: int)
signal page_size_changed(v: int)
signal target_dir_changed(dir: String)
signal debug_log_changed(on: bool)
signal curve_snap_changed(on: bool)
signal curved_faces_changed(on: bool)
signal shortcuts_requested

var _tile_period := SpinBox.new()
var _px_per_cell := SpinBox.new()
var _canvas_px := SpinBox.new()
var _page_size := SpinBox.new()
var _target_dir := LineEdit.new()
var _browse_dialog := FileDialog.new()
var _debug_log := CheckButton.new()
var _curve_snap := CheckButton.new()
var _curved_faces := CheckButton.new()


func _ready() -> void:
	wrap_controls = false
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override(&"separation", 6)
	add_child(root)

	var title := Label.new()
	title.text = "Settings"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	root.add_child(title)

	root.add_child(_row("Tile period (cells, 0 = freeform)", _tile_period, 0, 512))
	_tile_period.value_changed.connect(_on_tile_period)

	root.add_child(_row("Export pixels per cell", _px_per_cell, 1, 256))
	_px_per_cell.value_changed.connect(_on_px_per_cell)

	root.add_child(_row("Canvas zoom base (on-screen px/cell)", _canvas_px, 4, 128))
	_canvas_px.value_changed.connect(_on_canvas_px)

	root.add_child(_row("Atlas page size", _page_size, 256, 8192))
	_page_size.step = 256
	_page_size.value_changed.connect(_on_page_size)

	root.add_child(_target_dir_row())

	_debug_log.text = "Enable debug log"
	_debug_log.toggled.connect(_on_debug_log)
	root.add_child(_debug_log)

	_curve_snap.text = "Snap curve handles to grid"
	_curve_snap.toggled.connect(_on_curve_snap)
	root.add_child(_curve_snap)

	_curved_faces.text = "Faces follow curved edges (current doc + new docs)"
	_curved_faces.toggled.connect(_on_curved_faces)
	root.add_child(_curved_faces)

	_browse_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_browse_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	_browse_dialog.title = "Choose export target directory"
	_browse_dialog.use_native_dialog = false
	_browse_dialog.size = Vector2i(900, 600)
	_browse_dialog.dir_selected.connect(_on_dir_selected)
	add_child(_browse_dialog)

	var bottom := HBoxContainer.new()
	var shortcuts_btn := _btn("Keyboard shortcuts…")
	shortcuts_btn.pressed.connect(_on_shortcuts_pressed)
	bottom.add_child(shortcuts_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(spacer)
	var close := _btn("Close")
	close.pressed.connect(hide)
	bottom.add_child(close)
	root.add_child(bottom)


func _row(label_text: String, control: Range, min_value: float, max_value: float) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	control.min_value = min_value
	control.max_value = max_value
	row.add_child(control)
	return row


func _target_dir_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	var lbl := Label.new()
	lbl.text = "Atlas export target dir"
	row.add_child(lbl)
	_target_dir.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_target_dir.text_submitted.connect(_on_target_dir_submitted)
	row.add_child(_target_dir)
	var browse := _btn("Browse")
	browse.pressed.connect(_on_browse)
	row.add_child(browse)
	return row


func _on_tile_period(v: float) -> void:
	tile_period_changed.emit(int(v))


func _on_px_per_cell(v: float) -> void:
	px_per_cell_changed.emit(int(v))


func _on_canvas_px(v: float) -> void:
	canvas_px_changed.emit(int(v))


func _on_page_size(v: float) -> void:
	page_size_changed.emit(int(v))


func _on_debug_log(on: bool) -> void:
	debug_log_changed.emit(on)


func _on_curve_snap(on: bool) -> void:
	curve_snap_changed.emit(on)


func _on_curved_faces(on: bool) -> void:
	curved_faces_changed.emit(on)


func _on_target_dir_submitted(t: String) -> void:
	target_dir_changed.emit(t)


func _on_browse() -> void:
	_browse_dialog.current_dir = _target_dir.text
	_browse_dialog.popup_centered()


func _on_dir_selected(dir: String) -> void:
	_target_dir.text = dir
	target_dir_changed.emit(dir)


func _on_shortcuts_pressed() -> void:
	shortcuts_requested.emit()


## Seeds every control from the live values (Settings + current doc) without re-emitting, then pops
## the dialog centered (clamped to the viewport, same as ShortcutsDialog).
func open(tile_period: int, px_per_cell: int, canvas_px: int, page_size: int, target_dir: String, log_on: bool, curve_snap_on: bool, curved_faces_on: bool) -> void:
	_tile_period.set_value_no_signal(tile_period)
	_px_per_cell.set_value_no_signal(px_per_cell)
	_canvas_px.set_value_no_signal(canvas_px)
	_page_size.set_value_no_signal(page_size)
	_target_dir.text = target_dir
	_debug_log.set_pressed_no_signal(log_on)
	_curve_snap.set_pressed_no_signal(curve_snap_on)
	_curved_faces.set_pressed_no_signal(curved_faces_on)
	var want := Vector2i(480, 400)
	var room := get_tree().root.size
	popup_centered(Vector2i(mini(want.x, room.x), mini(want.y, room.y)))


func _btn(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	return b
