class_name FocusCursor
extends RefCounted
## The Focus Bench's Ctrl cursors over Before: a green "+" on a shape outside the step (Ctrl+click adds it), a red "-" on one
## inside it (Ctrl+click drops it). `kind_for` is the pure rule; `apply` swaps the crosshair Before shows in face-pick mode.

enum Kind { NONE, ADD, REMOVE }

const SIZE := 24
const HOTSPOT := Vector2(12, 12)
const COLOR_ADD := Color(0.25, 0.9, 0.35)
const COLOR_REMOVE := Color(0.95, 0.27, 0.27)
const COLOR_EDGE := Color(0.05, 0.05, 0.05, 0.95)

static var _textures: Dictionary = {}
static var _applied: int = Kind.NONE


## Which cursor a hover earns. `shape` = the hovered shape (-1 none); a pick armed or Bridge's vertex picking has no Ctrl action.
static func kind_for(ctrl: bool, shape: int, focus: Array[int], picking: bool, bridge: bool) -> int:
	if not ctrl or shape == -1 or picking or bridge:
		return Kind.NONE
	return Kind.REMOVE if focus.has(shape) else Kind.ADD


## Shows `kind` in place of the face-pick crosshair (`Kind.NONE` restores it). Idempotent.
static func apply(kind: int) -> void:
	if kind == _applied:
		return
	_applied = kind
	if kind == Kind.NONE:
		Input.set_custom_mouse_cursor(null, Input.CURSOR_CROSS)
	else:
		Input.set_custom_mouse_cursor(texture(kind), Input.CURSOR_CROSS, HOTSPOT)


static func texture(kind: int) -> ImageTexture:
	if not _textures.has(kind):
		_textures[kind] = ImageTexture.create_from_image(_draw(kind))
	return _textures[kind]


static func _draw(kind: int) -> Image:
	var img := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var bar := Rect2i(4, 10, 16, 4)
	var col: Color = COLOR_ADD if kind == Kind.ADD else COLOR_REMOVE
	var rects: Array[Rect2i] = [bar]
	if kind == Kind.ADD:
		rects.append(Rect2i(10, 4, 4, 16))
	for r in rects:
		img.fill_rect(r.grow(1), COLOR_EDGE)
	for r in rects:
		img.fill_rect(r, col)
	return img
