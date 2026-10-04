class_name ContextStrip
extends HFlowContainer
## One tool-scoped OPTIONS strip of the bottom ContextDock (.claude/docs/CONTEXT_DOCK.md): the controls that
## belong to the active mode or tool (Curve Kind, Dup Scale, Gradient Snap, the angle pickers) -- live while
## it is active, nothing pending, so no title bar, no Apply, no close. One flow row of icon buttons,
## checkboxes and a dim hint; it wraps onto a second row only when the canvas is narrow.
##
## Like ContextPage it holds no state of its own and the shell shows it by setting `visible`. Built in
## `_init()`. Subclasses add their controls in their own `_init()` (the base `_init()` runs first).

const H_GAP := 10
const V_GAP := 2

var _label := Label.new()


## `title` is the strip's bright lead label ("Curve", "Dup Scale"); empty adds none.
func _init(title: String = "") -> void:
	add_theme_constant_override(&"h_separation", H_GAP)
	add_theme_constant_override(&"v_separation", V_GAP)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not title.is_empty():
		_label.text = title
		_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
		_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		add_child(_label)


func title_label() -> Label:
	return _label


## A thin vertical rule between two groups of controls.
func _add_divider() -> void:
	var rule := VSeparator.new()
	rule.custom_minimum_size.y = 20.0
	add_child(rule)


## A dim one-line hint (a gesture legend); wraps with the strip.
func _add_hint(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	l.add_theme_font_size_override(&"font_size", 11)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(l)
	return l
