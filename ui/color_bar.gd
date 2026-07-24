class_name ColorBar
extends PanelContainer
## Floating overlay docked in the canvas's bottom-center: the one place paint color lives now —
## replaces the old per-toolbar-row swatches (ToolBar used to carry a ColorPickerButton beside both
## Paint and Texture, mirroring the same ctx.color, plus separate Linear/Radial gradient previews).
## Built entirely in _init() (no .tscn), same reasoning as ViewOptionsPanel: editor_shell wires
## setters into this panel while it's still part of a detached (not-yet-in-tree) subtree during
## boot, and _ready() wouldn't have fired yet at that point.
##
## Layout, left to right: the current-color swatch (editable) | a recent-colors history strip
## (click to reselect) | the Linear/Radial gradient template previews (read-only, relocated
## verbatim from ToolBar). History is pushed by the caller via push_history() — NOT wired to this
## swatch's own color_changed (that fires on every live drag tick inside the picker; the caller
## instead pushes only when a color is actually committed to the model — see PaintTool.painted and
## CLAUDE.md's color-bar entry).

signal color_changed(c: Color)  ## the current color changed (edited directly, or a history swatch was picked)

const MAX_HISTORY := 8
const SWATCH_SIZE := Vector2(28, 28)
const HISTORY_SWATCH_SIZE := Vector2(22, 22)

var _swatch := ColorPickerButton.new()
var _history_row := HBoxContainer.new()
var _history_hex: PackedStringArray = PackedStringArray()
var _linear_preview := TextureRect.new()
var _radial_preview := TextureRect.new()
var _hb: HBoxContainer


func _init() -> void:
	add_theme_stylebox_override(&"panel", ThemeProvider.make_floating_panel_style())
	_hb = HBoxContainer.new()
	_hb.add_theme_constant_override(&"separation", 6)
	add_child(_hb)

	_swatch.custom_minimum_size = SWATCH_SIZE
	_swatch.color = SettingsKeys.DEFAULT_PAINT_COLOR
	_swatch.edit_alpha = true
	_swatch.color_changed.connect(_on_swatch_color)
	_swatch.tooltip_text = "Paint color"
	_hb.add_child(_swatch)

	_hb.add_child(VSeparator.new())

	_history_row.add_theme_constant_override(&"separation", 3)
	_hb.add_child(_history_row)

	_hb.add_child(VSeparator.new())

	for preview: TextureRect in [_linear_preview, _radial_preview]:
		preview.custom_minimum_size = SWATCH_SIZE
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_SCALE
		_hb.add_child(preview)
	_linear_preview.tooltip_text = "Linear gradient (current template)"
	_radial_preview.tooltip_text = "Radial gradient (current template)"


## Anchors to the parent's bottom-center, `margin` px up from the bottom edge. Same hand-computed
## approach as ViewOptionsPanel.anchor_top_right (see that method's comment for why): `size` from
## `_hb`'s own minimum size plus the panel stylebox's minimum size, not self's combined-minimum-size
## (stale at this synchronous point), and anchors/offsets derived purely from that rather than
## set_anchors_and_offsets_preset (which reads a parent size this panel may not have yet).
func anchor_bottom_center(margin: float = 8.0) -> void:
	var panel_margin := get_theme_stylebox(&"panel").get_minimum_size()
	# Captured once into a local, then used for every offset below instead of ever reading `size`
	# again — setting the anchor_*/offset_* properties one at a time each recomputes this Control's
	# live `size`/`position` as a side effect (to preserve on-screen placement across the change),
	# so a formula that reads `size.x` a second time mid-sequence can read an already-drifted value
	# and land the two horizontal offsets asymmetric around center instead of mirrored. Using only
	# this local avoids depending on `size` staying stable across the four assignments at all.
	var target := _hb.get_combined_minimum_size() + panel_margin
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -target.x * 0.5
	offset_right = target.x * 0.5
	offset_top = -margin - target.y
	offset_bottom = -margin


## Seeds the swatch without emitting (shell calls this once at startup, from Settings, and to seed
## the swatch after a history-swatch pick already updated it internally).
func set_paint_color(c: Color) -> void:
	_swatch.color_changed.disconnect(_on_swatch_color)
	_swatch.color = c
	_swatch.color_changed.connect(_on_swatch_color)


func get_paint_color() -> Color:
	return _swatch.color


## Pops the swatch's built-in color picker (used by the GG shortcut / empty-space middle-click).
func open_color_picker() -> void:
	var popup := _swatch.get_popup()
	if popup != null:
		popup.popup_centered()


## Shows/hides a warning outline + tooltip on the current-color swatch (e.g. the current color
## collides with a registered texture marker, so painting with it would render textured instead of
## flat). Empty text clears the warning.
func set_color_warning(text: String) -> void:
	if text == "":
		_swatch.tooltip_text = "Paint color"
		_swatch.remove_theme_stylebox_override(&"normal")
		return
	_swatch.tooltip_text = text
	var style := StyleBoxFlat.new()
	style.draw_center = false
	style.border_color = ThemeProvider.COLOR_WARNING
	style.set_border_width_all(2)
	_swatch.add_theme_stylebox_override(&"normal", style)


## Pushes freshly-baked gradient preview textures onto the Linear/Radial swatches. Read-only — no
## click interaction, unlike the flat-color swatch (a gradient has multiple stops, so a single
## click-to-edit gesture doesn't fit the way it does for one color).
func set_gradient_preview(linear_tex: Texture2D, radial_tex: Texture2D) -> void:
	_linear_preview.texture = linear_tex
	_radial_preview.texture = radial_tex


## The current recent-colors history, most-recent-first, as 8-char rgba hex strings — for Settings
## persistence.
func history() -> PackedStringArray:
	return _history_hex


## Seeds the history strip from Settings without emitting anything.
func set_history(hex: PackedStringArray) -> void:
	_history_hex = hex.slice(0, MAX_HISTORY)
	_rebuild_history_row()


## Records `c` as just-used: moves it to the front if already present, otherwise inserts at the
## front, then truncates to MAX_HISTORY. Called by the shell when a color is actually committed to
## the model (PaintTool.painted) — not on every picker drag tick.
func push_history(c: Color) -> void:
	var hex := c.to_html(true)
	var idx := _history_hex.find(hex)
	if idx != -1:
		_history_hex.remove_at(idx)
	_history_hex.insert(0, hex)
	if _history_hex.size() > MAX_HISTORY:
		_history_hex = _history_hex.slice(0, MAX_HISTORY)
	_rebuild_history_row()


func _rebuild_history_row() -> void:
	for child in _history_row.get_children():
		child.queue_free()
	for hex in _history_hex:
		var c := Color.html(hex)
		var b := Button.new()
		b.custom_minimum_size = HISTORY_SWATCH_SIZE
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = "#%s" % hex.substr(0, 6)
		var style := StyleBoxFlat.new()
		style.bg_color = c
		style.corner_radius_top_left = 3
		style.corner_radius_top_right = 3
		style.corner_radius_bottom_left = 3
		style.corner_radius_bottom_right = 3
		var hover_style := style.duplicate() as StyleBoxFlat
		hover_style.border_color = ThemeProvider.COLOR_TEXT_BRIGHT
		hover_style.set_border_width_all(2)
		b.add_theme_stylebox_override(&"normal", style)
		b.add_theme_stylebox_override(&"hover", hover_style)
		b.add_theme_stylebox_override(&"pressed", hover_style)
		b.pressed.connect(func() -> void: _pick_history_color(c))
		_history_row.add_child(b)


func _pick_history_color(c: Color) -> void:
	set_paint_color(c)
	color_changed.emit(c)


func _on_swatch_color(c: Color) -> void:
	color_changed.emit(c)
