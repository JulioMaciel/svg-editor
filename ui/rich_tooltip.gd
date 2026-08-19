class_name RichTooltip
extends PanelContainer
## Custom hover-tooltip content Control, shared by every ToolButton (ui/tool_button.gd) and
## RichTooltipButton (ui/rich_tooltip_button.gd) via their _make_custom_tooltip() override --
## Godot calls that automatically on hover and owns everything else (show delay, positioning/
## clamping to screen, lifecycle); this only supplies the content. Lets a tooltip be multi-line,
## colored BBCode instead of Godot's plain single-line default Label.
##
## Callers hand-author BBCode directly in their tooltip_text string (one clause per line, via
## req()/key()/title() below) -- there's no generic plain-text-to-BBCode conversion here, since
## clause structure (which part is a requirement vs. a key vs. plain description) differs too much
## per tooltip to infer safely.

var _label := RichTextLabel.new()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override(&"panel", ThemeProvider.make_tooltip_style())
	_label.bbcode_enabled = true
	_label.fit_content = true
	_label.scroll_active = false
	_label.autowrap_mode = TextServer.AUTOWRAP_OFF  # no width to wrap against -- unset, it collapses to ~1 char/line, exploding height (the "thin full-height strip" bug)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override(&"normal_font_size", 12)
	_label.add_theme_color_override(&"default_color", ThemeProvider.COLOR_TEXT)
	add_child(_label)


static func for_text(bbcode: String) -> RichTooltip:
	var t := RichTooltip.new()
	t._label.text = bbcode
	return t


## A mode/selection prerequisite clause ("Shape/Face mode, needs a selection") -- amber.
static func req(text: String) -> String:
	return "[color=#%s]%s[/color]" % [ThemeProvider.COLOR_TOOLTIP_REQ.to_html(false), text]


## A literal key or mouse gesture token ("Ctrl+Wheel Up", "Right-click") -- green.
static func key(text: String) -> String:
	return "[color=#%s]%s[/color]" % [ThemeProvider.COLOR_TOOLTIP_KEY.to_html(false), text]


## The button's own name, bold + bright -- only for icon-only buttons with no visible text label of
## their own (e.g. an Add-shape grid button, a DirectionPickerPopup direction); a button that
## already draws its own label omits this, so the tooltip doesn't just repeat it.
static func title(text: String) -> String:
	return "[b][color=#%s]%s[/color][/b]" % [ThemeProvider.COLOR_TEXT_BRIGHT.to_html(false), text]
