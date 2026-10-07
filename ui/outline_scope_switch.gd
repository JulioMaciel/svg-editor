class_name OutlineScopeSwitch
extends HBoxContainer
## The Shape | Layer switch in the title bar of BOTH faces of the Outline page (the bottom ContextDock's one Outline
## identity: `ShapeOutlinePanel`, a shape's live outline, and `LayerOutlinePanel`, the active layer's generated outline). Two
## toggle buttons in one group; a press emits `scope_picked`, the shell answers by showing the other face and calls
## `set_scope` (silent) on both switches so they always agree. See .claude/docs/OUTLINE.md.
##
## Built in `_init()` (never `_ready()`), like the pages that hold it.

## What the Outline edits: a SHAPE's own live outline (a face / Line property), or -- on the LAYER scope -- the active
## layer's generated outline. The shell picks the scope (from the Edit mode, or the user's flip).
enum Scope { SHAPE, LAYER }

signal scope_picked(scope: int)  ## the user pressed a button (even the lit one: the shell treats it as idempotent)

var _scope: int = Scope.SHAPE
var _buttons: Dictionary[int, Button] = {}


func _init(initial: int = Scope.SHAPE) -> void:
	add_theme_constant_override(&"separation", 2)
	var group := ButtonGroup.new()
	for entry: Array in [[Scope.SHAPE, "Shape", "The outline of each selected shape (a live band along its boundary)"],
			[Scope.LAYER, "Layer", "The active layer's generated outline, with its settings"]]:
		var b := Button.new()
		b.text = entry[1]
		b.tooltip_text = entry[2]
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override(&"font_size", 11)
		var scope: int = entry[0]
		b.pressed.connect(func() -> void: scope_picked.emit(scope))
		_buttons[scope] = b
		add_child(b)
	set_scope(initial)


## Lights `scope` without emitting `scope_picked`.
func set_scope(scope: int) -> void:
	_scope = scope
	for s in _buttons:
		(_buttons[s] as Button).set_pressed_no_signal(s == scope)


func scope() -> int:
	return _scope


## Test seam: the button for `scope`.
func scope_button(scope: int) -> Button:
	return _buttons.get(scope, null)
