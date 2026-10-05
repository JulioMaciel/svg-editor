class_name SettingsDialog
extends PopupPanel
## The single app-settings surface, opened from the ribbon's "Settings" button. Organized into
## independently expandable DockSections (General / Atlas Export / Display / Keyboard Shortcuts) —
## the last embeds ShortcutsSection directly, so rebinding a key needs no second nested popup. Pure view + intent emitter — the shell
## seeds values via open()/setup_shortcuts() and owns persistence/side-effects; this dialog never
## touches Settings or the document directly. Atlas page size/target dir used to live only on the
## now-removed manual Export dialog — export runs autonomously now (see AtlasExportCoordinator), so
## this is the only place left to edit them.

signal tile_period_changed(v: int)
signal px_per_cell_changed(v: int)
signal canvas_px_changed(v: int)
signal page_size_changed(v: int)
signal target_dir_changed(dir: String)
signal res_path_prefix_changed(prefix: String)
signal debug_log_changed(on: bool)
signal curved_faces_changed(on: bool)
signal shortcut_rebind_requested(action: StringName, combos: PackedInt32Array)
signal shortcut_reset_requested(action: StringName)
signal shortcut_reset_all_requested

var _tile_period := SpinBox.new()
var _px_per_cell := SpinBox.new()
var _canvas_px := SpinBox.new()
var _page_size := SpinBox.new()
var _target_dir := LineEdit.new()
var _res_prefix := LineEdit.new()
var _browse_dialog := FileDialog.new()
var _debug_log := CheckButton.new()
var _curved_faces := CheckButton.new()
var _shortcuts_section := ShortcutsSection.new()
var _shortcuts_status := Label.new()
var _close_x: Button


func _ready() -> void:
	wrap_controls = false
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override(&"separation", 6)
	add_child(root)

	# Title bar: the Keyboard Shortcuts section makes this dialog ~60 rows tall, so Close at the bottom is a long
	# scroll away -- the X is always on top (a PopupPanel has no window chrome of its own).
	var title_bar := HBoxContainer.new()
	var title := Label.new()
	title.text = "Settings"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	title_bar.add_child(title)
	_close_x = _btn("X")
	_close_x.flat = true
	_close_x.tooltip_text = "Close"
	_close_x.pressed.connect(hide)
	title_bar.add_child(_close_x)
	root.add_child(title_bar)

	# Outside the ScrollContainer so it's always visible regardless of scroll position -- the
	# Keyboard Shortcuts section can be ~60 rows tall, and this line is the only feedback a
	# capture-arming click gives (see ShortcutsSection's docstring).
	_shortcuts_status.add_theme_color_override(&"font_color", ThemeProvider.COLOR_ACCENT)
	root.add_child(_shortcuts_status)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var sections := VBoxContainer.new()
	sections.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sections.add_theme_constant_override(&"separation", 4)
	scroll.add_child(sections)

	var general := VBoxContainer.new()
	general.add_theme_constant_override(&"separation", 6)
	general.add_child(_row("Tile period (cells, 0 = freeform)", _tile_period, 0, 512))
	_tile_period.value_changed.connect(_on_tile_period)
	general.add_child(_row("Export pixels per cell", _px_per_cell, 1, 256))
	_px_per_cell.value_changed.connect(_on_px_per_cell)
	general.add_child(_row("Canvas zoom base (on-screen px/cell)", _canvas_px, 4, 128))
	_canvas_px.value_changed.connect(_on_canvas_px)
	sections.add_child(DockSection.new("General", general, true))

	var atlas := VBoxContainer.new()
	atlas.add_theme_constant_override(&"separation", 6)
	atlas.add_child(_row("Atlas page size", _page_size, 256, 8192))
	_page_size.step = 256
	_page_size.value_changed.connect(_on_page_size)
	atlas.add_child(_target_dir_row())
	atlas.add_child(_res_prefix_row())
	sections.add_child(DockSection.new("Atlas Export", atlas, false))

	var display := VBoxContainer.new()
	display.add_theme_constant_override(&"separation", 6)
	_debug_log.text = "Enable debug log"
	_debug_log.toggled.connect(_on_debug_log)
	display.add_child(_debug_log)
	_curved_faces.text = "Faces follow curved edges (current doc + new docs)"
	_curved_faces.toggled.connect(_on_curved_faces)
	display.add_child(_curved_faces)
	sections.add_child(DockSection.new("Display", display, false))

	sections.add_child(DockSection.new("Keyboard Shortcuts", _shortcuts_section, false))
	_shortcuts_section.rebind_requested.connect(func(a: StringName, c: PackedInt32Array) -> void: shortcut_rebind_requested.emit(a, c))
	_shortcuts_section.reset_requested.connect(func(a: StringName) -> void: shortcut_reset_requested.emit(a))
	_shortcuts_section.reset_all_requested.connect(func() -> void: shortcut_reset_all_requested.emit())
	_shortcuts_section.status_changed.connect(func(text: String) -> void: _shortcuts_status.text = text)

	_browse_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_browse_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	_browse_dialog.title = "Choose export target directory"
	_browse_dialog.use_native_dialog = false
	_browse_dialog.size = Vector2i(900, 600)
	_browse_dialog.dir_selected.connect(_on_dir_selected)
	add_child(_browse_dialog)

	var bottom := HBoxContainer.new()
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(spacer)
	var close := _btn("Close")
	close.pressed.connect(hide)
	bottom.add_child(close)
	root.add_child(bottom)

	window_input.connect(func(event: InputEvent) -> void:
		if _shortcuts_section.handle_key_input(event):
			get_viewport().set_input_as_handled())
	popup_hide.connect(_shortcuts_section.cancel_capture)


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
	_target_dir.text_changed.connect(TextFilters.dash_to_underscore.bind(_target_dir))
	_target_dir.text_submitted.connect(_on_target_dir_submitted)
	row.add_child(_target_dir)
	var browse := _btn("Browse")
	browse.pressed.connect(_on_browse)
	row.add_child(browse)
	return row


## The res://-relative mount point of the target dir above, as seen from inside the GAME project --
## svg-editor can't derive this from an absolute filesystem path, so it's its own setting (see
## SettingsKeys.ATLAS_RES_PATH_PREFIX). Baked into generated static_assets.gd/dynamic_assets.gd's
## preload() calls.
func _res_prefix_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	var lbl := Label.new()
	lbl.text = "Generated classes' res:// atlas path"
	row.add_child(lbl)
	_res_prefix.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_res_prefix.text_submitted.connect(_on_res_prefix_submitted)
	row.add_child(_res_prefix)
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


func _on_curved_faces(on: bool) -> void:
	curved_faces_changed.emit(on)


func _on_target_dir_submitted(t: String) -> void:
	target_dir_changed.emit(t)


func _on_res_prefix_submitted(t: String) -> void:
	res_path_prefix_changed.emit(t)


func _on_browse() -> void:
	_browse_dialog.current_dir = _target_dir.text
	_browse_dialog.popup_centered()


func _on_dir_selected(dir: String) -> void:
	_target_dir.text = dir
	target_dir_changed.emit(dir)


## Bind the live ShortcutMap the embedded Keyboard Shortcuts section reads/validates against (shell
## owns it) — call once, right after construction.
func setup_shortcuts(shortcuts: ShortcutMap) -> void:
	_shortcuts_section.setup(shortcuts)


## Rebuild the Keyboard Shortcuts section's rows from the current bindings (called by the shell
## after it applies a rebind/reset).
func refresh_shortcuts() -> void:
	_shortcuts_section.refresh()


## Seeds every control from the live values (Settings + current doc) without re-emitting, refreshes
## the shortcuts list, then pops the dialog centered (clamped to the viewport).
func open(tile_period: int, px_per_cell: int, canvas_px: int, page_size: int, target_dir: String,
		res_path_prefix: String, log_on: bool, curved_faces_on: bool) -> void:
	_tile_period.set_value_no_signal(tile_period)
	_px_per_cell.set_value_no_signal(px_per_cell)
	_canvas_px.set_value_no_signal(canvas_px)
	_page_size.set_value_no_signal(page_size)
	_target_dir.text = target_dir
	_res_prefix.text = res_path_prefix
	_debug_log.set_pressed_no_signal(log_on)
	_curved_faces.set_pressed_no_signal(curved_faces_on)
	_shortcuts_section.refresh()
	var want := Vector2i(560, 640)
	var room := get_tree().root.size
	popup_centered(Vector2i(mini(want.x, room.x), mini(want.y, room.y)))
	# Rebinding a key is a "keep it open while I go check something else" kind of dialog -- clear
	# the native popup-window flag so Alt+Tabbing away (OS focus loss) doesn't auto-close it the
	# way a transient dropdown/context-menu popup normally would. Doesn't touch borderless/theming
	# (a separate flag bit) or Close-button/click-to-dismiss, only the focus-loss auto-hide.
	if get_flag(Window.FLAG_POPUP):
		set_flag(Window.FLAG_POPUP, false)


## Test seam: the title bar's X.
func close_x_button() -> Button:
	return _close_x


func _btn(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	return b
