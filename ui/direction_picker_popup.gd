class_name DirectionPickerPopup
extends PopupPanel
## Small floating panel listing a set of directions as icon buttons -- backs the Mirror Shape,
## Copy Curve, AND Flip Shape toolbar trigger buttons (ToolBar owns one button per family; this is
## where the actual direction gets picked). `setup()` configures which glyph family + tooltips +
## direction set to use, called once after `.new()`; defaults to all 4 TransformOps.MirrorShapeDir
## values (Mirror Shape/Copy Curve), but Flip Shape passes its own 2-entry TransformOps.FlipDir set.
## `open_near` (same idiom as TileGridScalePopup.open_near) can be called repeatedly. Picking a
## direction emits dir_chosen and closes; clicking outside just closes (no signal). Hovering a
## direction emits dir_hovered(dir), leaving it (or the popup closing) dir_hovered(-1) -- Mirror
## Shape's live preview hangs off that.

signal dir_chosen(dir: int)
signal dir_hovered(dir: int)  ## -1: nothing hovered any more

const BTN_SIZE := Vector2(44, 44)
const MARGIN := 8.0
const DIRS: Array[int] = [
	TransformOps.MirrorShapeDir.LEFT_TO_RIGHT, TransformOps.MirrorShapeDir.RIGHT_TO_LEFT,
	TransformOps.MirrorShapeDir.TOP_TO_BOTTOM, TransformOps.MirrorShapeDir.BOTTOM_TO_TOP,
]

var _hb := HBoxContainer.new()
var _buttons: Dictionary[int, ToolButton] = {}


func _ready() -> void:
	wrap_controls = false
	_hb.add_theme_constant_override(&"separation", 4)
	_hb.position = Vector2(MARGIN, MARGIN)
	add_child(_hb)
	popup_hide.connect(func() -> void: dir_hovered.emit(-1))


## Builds one direction button per entry in `dirs` (default: all 4 TransformOps.MirrorShapeDir
## values) -- call once, right after `.new()`. `glyph` is the per-direction ToolButton glyph to
## draw (Glyph.MIRROR_SHAPE/MIRROR_CURVE/FLIP); `tooltips` keyed by the same int space as `dirs`
## (a TransformOps.MirrorShapeDir or TransformOps.FlipDir value, both plain ints).
func setup(glyph: int, tooltips: Dictionary[int, String], dirs: Array[int] = DIRS) -> void:
	for dir in dirs:
		var b := ToolButton.new()
		b.setup(glyph, "", PackedStringArray(), tooltips.get(dir, ""))
		b.set_mirror_dir(dir)
		b.toggle_mode = false
		b.custom_minimum_size = BTN_SIZE
		b.pressed.connect(func() -> void:
			dir_hovered.emit(-1)
			dir_chosen.emit(dir)
			hide())
		b.mouse_entered.connect(func() -> void: dir_hovered.emit(dir))
		b.mouse_exited.connect(func() -> void: dir_hovered.emit(-1))
		_hb.add_child(b)
		_buttons[dir] = b


## Opens just below `anchor_global_rect` (the trigger button's global rect), clamped on-screen --
## same idiom as TileGridScalePopup.open_near.
func open_near(anchor_global_rect: Rect2) -> void:
	var want := Vector2i(_hb.get_combined_minimum_size() + Vector2(MARGIN * 2.0, MARGIN * 2.0))
	var room := get_tree().root.size
	var pos := Vector2i(anchor_global_rect.position) + Vector2i(0, int(anchor_global_rect.size.y) + 4)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - want.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - want.y))
	popup(Rect2i(pos, want))
