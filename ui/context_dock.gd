class_name ContextDock
extends PanelContainer
## The ONE bottom dock under the canvas that every contextual panel lives in (.claude/docs/CONTEXT_DOCK.md),
## replacing the cards that used to float over the art in four corners. Two lanes, stacked:
##
##   Operation page   a ContextPage -- a user-held op (Filter, Subtract, Simplify, Fit, Grow/Hull/Bridge,
##                    Layer Outline, SVG Filter/Colors); fixed height, one at a time (the shell enforces it)
##   Options strip    ContextStrips -- tool-scoped options (Curve Kind, Dup Scale, Gradient Snap, angle
##                    pickers); several may be live at once, side by side
##
## Both lanes can be open together (Layer Outline open, then Curve mode), so the page sits over the strip.
##
## PURE LAYOUT: it re-parents what it is handed and shows/hides itself, nothing more. Exclusivity, teardown
## and every session stay in editor_shell (the sole coordinator): the shell keeps showing a panel by setting
## its own `visible`, and the dock FOLLOWS that flag -- derived from each child's OWN `visible`, never
## `is_visible_in_tree()` (which also flips when this dock hides, and would feed back into itself). Hidden
## whenever nothing is visible, so it costs no canvas height while idle.
##
## Built in `_init()` (never `_ready()`), like the panels it holds.

var _vb: VBoxContainer
var _page_slot: VBoxContainer
var _rule: HSeparator
var _strip_slot: HBoxContainer
var _pages: Array[Control] = []
var _strips: Array[Control] = []


func _init() -> void:
	visible = false
	_vb = VBoxContainer.new()
	_vb.add_theme_constant_override(&"separation", 4)
	add_child(_vb)
	_page_slot = VBoxContainer.new()
	_vb.add_child(_page_slot)
	_rule = HSeparator.new()
	_vb.add_child(_rule)
	_strip_slot = HBoxContainer.new()
	_strip_slot.add_theme_constant_override(&"separation", 14)
	_vb.add_child(_strip_slot)
	_sync()


## Adopts an operation page. The page keeps its own `visible` as the source of truth.
func add_page(page: ContextPage) -> void:
	_adopt(page, _page_slot, _pages)


## Adopts an options strip.
func add_strip(strip: ContextStrip) -> void:
	_adopt(strip, _strip_slot, _strips)


func _adopt(c: Control, slot: Container, list: Array[Control]) -> void:
	slot.add_child(c)
	list.append(c)
	c.visibility_changed.connect(_sync)
	_sync()


## Which lanes have something to show -- from the children's OWN flags, never their in-tree state.
func page_open() -> bool:
	return _any_visible(_pages)


## Enter on the canvas: presses the open page's primary button (Apply) when it is shown and enabled. False when no page
## is open or Apply is still disabled (a refusal is explained on the page itself, so Enter then does nothing).
func apply_open_page() -> bool:
	for page in _pages:
		var ctx_page := page as ContextPage
		if ctx_page == null or not ctx_page.visible:
			continue
		var apply := ctx_page.apply_button()
		if apply == null or not apply.is_visible_in_tree() or apply.disabled:
			continue
		apply.pressed.emit()
		return true
	return false


func strips_open() -> bool:
	return _any_visible(_strips)


func _any_visible(list: Array[Control]) -> bool:
	for c in list:
		if c.visible:
			return true
	return false


func _sync() -> void:
	var page := page_open()
	var strip := strips_open()
	_page_slot.visible = page
	_strip_slot.visible = strip
	_rule.visible = page and strip
	visible = page or strip


# --- Test seams ---------------------------------------------------------------------------------

func page_slot() -> VBoxContainer:
	return _page_slot


func strip_slot() -> HBoxContainer:
	return _strip_slot
