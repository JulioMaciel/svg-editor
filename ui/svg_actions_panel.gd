class_name SvgActionsPanel
extends VBoxContainer
## The SVG kind's contextual action strip -- Paste SVG / Copy SVG -- pulled off the main ribbon and
## into a DockSection at the bottom of the Assets column, shown only while an SVG document is open
## (see EditorShell._apply_document_kind). Pure view, same contract every panel here follows: emits
## intent, never touches the document.
##
## Both buttons stay unconditionally enabled while the section is visible at all -- unlike
## ReferencePanel's own greyed-until-loaded buttons, there is no "wrong state" here: Paste always
## grafts into whichever SVG tree is open, Copy always has a tree to read from.

signal paste_requested
signal copy_requested


func _ready() -> void:
	add_theme_constant_override(&"separation", 4)

	var paste_btn := Button.new()
	paste_btn.text = "Paste SVG"
	paste_btn.focus_mode = Control.FOCUS_NONE
	paste_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	paste_btn.pressed.connect(func() -> void: paste_requested.emit())
	add_child(paste_btn)

	var copy_btn := Button.new()
	copy_btn.text = "Copy SVG"
	copy_btn.focus_mode = Control.FOCUS_NONE
	copy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy_btn.pressed.connect(func() -> void: copy_requested.emit())
	add_child(copy_btn)
