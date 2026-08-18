class_name RichTooltipButton
extends Button
## A plain Button with a rich (multi-line, colored BBCode) hover tooltip -- see RichTooltip.
## For icon-only buttons that aren't a ToolButton (which already gets this via its own override) --
## currently just ui/reference_panel.gd's scale/move/crop/origin/activate row.


func _make_custom_tooltip(for_text: String) -> Object:
	return RichTooltip.for_text(for_text)
