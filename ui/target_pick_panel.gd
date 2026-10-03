class_name TargetPickPanel
extends PanelContainer
## Floating overlay for the ops that act around one picked TARGET shape -- Grow, Hull, Bridge (see
## .claude/docs/TARGET_PICK.md). Anchors TOP-LEFT and joins the mutually-exclusive top-left overlay group
## (Filter, Stroke, Subtract, Simplify, Fit); editor_shell closes the others before opening this one
## (`_close_top_left_overlays`). ONE instance serves all three ops via `configure(spec)`, the way
## ShapeSubtractPanel.set_mode serves Subtract and Subtract Z.
##
## The flow it carries: press Pick (a TargetPickRow), click the target shape on the canvas, press Apply.
## The selection is the OTHER shapes, and the panel only REPORTS what it resolved to: it holds no document
## reference at all -- the shell pushes the target's name (`set_target`), the others' count (`set_others`)
## and the plan (`set_report`, a TargetOps.plan result) in, ShapeSubtractPanel's own rule.
##
## Built entirely in _init() (no .tscn) -- the shell seeds this panel while it is still part of a
## detached, not-yet-in-tree subtree during boot, same reasoning as its siblings.

signal pick_toggled(on: bool)
signal option_toggled(on: bool)
signal apply_requested
signal cancel_requested
signal close_requested

## A wrapped label needs a width to wrap against, or it asks for one line's worth.
const TEXT_WIDTH := 220.0

var _vb: VBoxContainer
var _title := Label.new()
var _target_row: TargetPickRow
var _others_caption := Label.new()
var _others_value := Label.new()
var _hint := Label.new()
var _option := CheckBox.new()
var _info := Label.new()
var _note := Label.new()
var _apply_btn: Button
var _cancel_btn: Button
var _close_btn: Button
var _margin := 8.0
var _anchored := false


func _init() -> void:
	add_theme_stylebox_override(&"panel", ThemeProvider.make_floating_panel_style())
	_vb = VBoxContainer.new()
	_vb.add_theme_constant_override(&"separation", 6)
	add_child(_vb)

	_build_header()
	_vb.add_child(HSeparator.new())
	_build_rows()
	_vb.add_child(HSeparator.new())
	_build_report()
	_vb.add_child(HSeparator.new())
	_build_footer()


func _build_header() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	_title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	row.add_child(_title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_close_btn = Button.new()
	_close_btn.text = "X"
	_close_btn.flat = true
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.tooltip_text = "Close"
	_close_btn.pressed.connect(func() -> void: close_requested.emit())
	row.add_child(_close_btn)
	_vb.add_child(row)


func _build_rows() -> void:
	_target_row = TargetPickRow.new()
	_target_row.pick_toggled.connect(func(on: bool) -> void: pick_toggled.emit(on))
	_vb.add_child(_target_row)

	var others := HBoxContainer.new()
	others.add_theme_constant_override(&"separation", 6)
	_others_caption.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_others_caption.add_theme_font_size_override(&"font_size", 11)
	_others_caption.custom_minimum_size.x = TargetPickRow.CAPTION_WIDTH
	others.add_child(_others_caption)
	_others_value.text = "--"
	_others_value.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_others_value.add_theme_font_size_override(&"font_size", 11)
	_others_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	others.add_child(_others_value)
	_vb.add_child(others)

	_hint.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_hint.add_theme_font_size_override(&"font_size", 10)
	_wrap(_hint)
	_vb.add_child(_hint)

	_option.focus_mode = Control.FOCUS_NONE
	_option.add_theme_font_size_override(&"font_size", 11)
	_option.toggled.connect(func(on: bool) -> void: option_toggled.emit(on))
	_vb.add_child(_option)


func _build_report() -> void:
	_info.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_info.add_theme_font_size_override(&"font_size", 11)
	_info.visible = false
	_wrap(_info)
	_vb.add_child(_info)
	_note.add_theme_font_size_override(&"font_size", 11)
	_note.visible = false
	_wrap(_note)
	_vb.add_child(_note)


func _build_footer() -> void:
	var row := HBoxContainer.new()
	_cancel_btn = _small_button("Cancel", "Close without changing anything")
	_cancel_btn.pressed.connect(func() -> void: cancel_requested.emit())
	row.add_child(_cancel_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_apply_btn = _small_button("Apply", "Commit with the picked target")
	_apply_btn.disabled = true
	_apply_btn.pressed.connect(func() -> void: apply_requested.emit())
	row.add_child(_apply_btn)
	_vb.add_child(row)


func _small_button(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.add_theme_font_size_override(&"font_size", 11)
	return b


func _wrap(label: Label) -> void:
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = TEXT_WIDTH


# --- Public API ----------------------------------------------------------------------------------

## Retitles and relabels the panel for one op (a TargetOps.spec). The option checkbox is hidden for an
## op with no option. Clears the previous op's report so a stale line never reads as the new op's.
func configure(spec: Dictionary) -> void:
	_title.text = String(spec.get("title", ""))
	_target_row.set_caption(String(spec.get("target", "Target")))
	_others_caption.text = String(spec.get("others", "Others"))
	_hint.text = String(spec.get("hint", ""))
	_hint.visible = not _hint.text.is_empty()
	var option := String(spec.get("option", ""))
	_option.visible = not option.is_empty()
	_option.text = option
	_option.tooltip_text = String(spec.get("option_tip", ""))
	set_target("")
	set_others("")
	set_picking(false)
	set_report({})
	_refit()


## The target's display name; empty shows a dash.
func set_target(text: String) -> void:
	_target_row.set_value(text)


## What the selection resolved to ("3 shape(s)"); empty shows a dash.
func set_others(text: String) -> void:
	_others_value.text = text if not text.is_empty() else "--"


## The armed look of the Pick button, silent (the shell drives it from TargetPick).
func set_picking(on: bool) -> void:
	_target_row.set_picking(on)


## The option checkbox's state, silent (the shell owns the mode and its Settings key).
func set_option(on: bool) -> void:
	_option.set_pressed_no_signal(on)


func set_pick_enabled(on: bool) -> void:
	_target_row.set_enabled(on)


## Pushes a TargetOps.plan result into the report: the info line when legal, else the refusal -- dim when
## it is only a missing step (`guide`), red when it is a real reason. Apply is on only for a legal plan.
func set_report(p: Dictionary) -> void:
	var refusal := String(p.get("refusal", ""))
	_note.text = refusal
	_note.visible = not refusal.is_empty()
	_note.add_theme_color_override(&"font_color",
		ThemeProvider.COLOR_TEXT if bool(p.get("guide", false)) else ThemeProvider.COLOR_WARNING)
	_info.text = String(p.get("info", "")) if refusal.is_empty() else ""
	_info.visible = not _info.text.is_empty()
	_apply_btn.disabled = not refusal.is_empty() or p.is_empty()
	_refit()


## Anchors to the parent's TOP-left corner -- ShapeSubtractPanel.anchor_top_left's exact sizing math (size
## from `_vb`'s combined minimum size plus the panel stylebox's OWN get_minimum_size(), never
## get_combined_minimum_size() on self).
func anchor_top_left(margin: float = 8.0) -> void:
	_margin = margin
	_anchored = true
	var panel_margin := get_theme_stylebox(&"panel").get_minimum_size()
	var target_size := _vb.get_combined_minimum_size() + panel_margin
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 0.0
	anchor_bottom = 0.0
	offset_left = margin
	offset_right = margin + target_size.x
	offset_top = margin
	offset_bottom = margin + target_size.y


## The anchored size is measured once, so a different op's rows or a wrapped line coming and going would
## leave it too big (a size never shrinks below its minimum, but nothing shrinks it either): re-measure
## once the new minimum size has settled.
func _refit() -> void:
	if _anchored:
		call_deferred(&"anchor_top_left", _margin)


# --- Test seams ------------------------------------------------------------------------------------

func title_label() -> Label:
	return _title


func target_row() -> TargetPickRow:
	return _target_row


func others_label() -> Label:
	return _others_value


func others_caption_label() -> Label:
	return _others_caption


func hint_label() -> Label:
	return _hint


func option_check() -> CheckBox:
	return _option


func info_label() -> Label:
	return _info


func note_label() -> Label:
	return _note


func apply_button() -> Button:
	return _apply_btn


func cancel_button() -> Button:
	return _cancel_btn


func close_button() -> Button:
	return _close_btn
