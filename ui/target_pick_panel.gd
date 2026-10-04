class_name TargetPickPanel
extends ContextPage
## Operation page for the ops that act around one picked TARGET shape -- Grow, Hull, Bridge (see
## .claude/docs/TARGET_PICK.md). One of the user-held pages of the bottom ContextDock; editor_shell closes
## the other op pages before opening this one (`_close_op_pages`). ONE instance serves all three ops via
## `configure(spec)`, the way ShapeSubtractPanel.set_mode serves Subtract and Subtract Z.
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

## A wrapped label needs a width to wrap against, or it asks for one line's worth.
const TEXT_WIDTH := 220.0

var _target_row: TargetPickRow
var _others_caption := Label.new()
var _others_value := Label.new()
var _hint := Label.new()
var _option := CheckBox.new()
var _info: Label
var _note: Label


func _init() -> void:
	super()
	_build_rows()
	_build_report()
	_add_apply_cancel("Apply", "Commit with the picked target", "Close without changing anything")


func _build_rows() -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 4)
	_target_row = TargetPickRow.new()
	_target_row.pick_toggled.connect(func(on: bool) -> void: pick_toggled.emit(on))
	col.add_child(_target_row)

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
	col.add_child(others)

	_option.focus_mode = Control.FOCUS_NONE
	_option.add_theme_font_size_override(&"font_size", 11)
	_option.toggled.connect(func(on: bool) -> void: option_toggled.emit(on))
	col.add_child(_option)
	add_section("", col, 300.0)

	_hint.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_hint.add_theme_font_size_override(&"font_size", 10)
	_wrap(_hint)
	add_section("", _hint, TEXT_WIDTH)


func _build_report() -> void:
	_info = _readout_label()
	_info.visible = false
	_note = _readout_label()
	_note.visible = false


func _wrap(label: Label) -> void:
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = TEXT_WIDTH


# --- Public API ----------------------------------------------------------------------------------

## Retitles and relabels the panel for one op (a TargetOps.spec). The option checkbox is hidden for an
## op with no option. Clears the previous op's report so a stale line never reads as the new op's.
func configure(spec: Dictionary) -> void:
	set_title(String(spec.get("title", "")))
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


# --- Test seams ------------------------------------------------------------------------------------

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
