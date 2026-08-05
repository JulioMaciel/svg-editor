class_name DockSection
extends VBoxContainer
## Collapsible titled wrapper for one docked panel — divider + a ▸/▾ header button over a single
## content Control whose visibility it toggles. Lets several panels share one dock column:
## collapsed sections cost one header row. Expanded state persists per section title via Settings
## so the column reopens the way it was left. `set_subtitle` appends "— <text>" to the header
## (e.g. OutlinePanel showing its active style name) without affecting collapse state/persistence.
## `add_header_control` appends an arbitrary Control (e.g. a checkbox) to the same header row,
## right of the title button, without it triggering expand/collapse.

signal toggled(expanded: bool)

var _header := Button.new()
var _header_row := HBoxContainer.new()
var _content: Control
var _title := ""
var _subtitle := ""
var _expand_when_open := false  # section takes leftover column height while expanded (e.g. Layers)
var _key := &""
var _expanded := true


## `settings_slug` overrides the persisted-state key derived from the title — pass a distinct slug
## when the same panel/title can appear in different homes (e.g. a whole-column section) so their
## remembered states don't collide.
func _init(title: String, content: Control, default_expanded: bool, expand_when_open := false, settings_slug := "") -> void:
	_title = title
	_content = content
	_expand_when_open = expand_when_open
	var slug := settings_slug if settings_slug != "" else title.to_lower().replace(" ", "_")
	_key = StringName(SettingsKeys.UI_DOCK_EXPANDED_PREFIX + slug)
	add_child(ThemeProvider.make_divider())
	_header.flat = true
	_header.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_header.focus_mode = Control.FOCUS_NONE
	_header.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_header.add_theme_font_size_override("font_size", 19)
	_header.pressed.connect(func() -> void: set_expanded(not _expanded))
	_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_row.add_child(_header)
	add_child(_header_row)
	add_child(content)
	set_expanded(Settings.get_bool(SettingsKeys.SECTION_UI, _key, default_expanded))


func is_expanded() -> bool:
	return _expanded


func set_expanded(expanded: bool) -> void:
	_expanded = expanded
	_content.visible = expanded
	_update_header_text()
	size_flags_vertical = Control.SIZE_EXPAND_FILL if expanded and _expand_when_open else Control.SIZE_SHRINK_BEGIN
	Settings.set_bool(SettingsKeys.SECTION_UI, _key, expanded)
	toggled.emit(expanded)


## Appends " — <text>" to the header (e.g. OutlinePanel's active style name) without touching
## collapse state. Pass "" to clear it back to a bare title.
func set_subtitle(text: String) -> void:
	_subtitle = text
	_update_header_text()


## Appends `control` to the header row, right of the ▾/▸ title button — e.g. a per-section toggle
## that shouldn't itself trigger expand/collapse.
func add_header_control(control: Control) -> void:
	_header_row.add_child(control)


func _update_header_text() -> void:
	var arrow := "▾" if _expanded else "▸"
	# Subtitle equal to the title itself (e.g. the Outline dock's active style is also named
	# "Outline") would just render "Outline — Outline" -- show a bare title instead.
	if _subtitle.is_empty() or _subtitle == _title:
		_header.text = "%s %s" % [arrow, _title]
	else:
		_header.text = "%s %s — %s" % [arrow, _title, _subtitle]
