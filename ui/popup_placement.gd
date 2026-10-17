class_name PopupPlacement
extends RefCounted
## Where a small popup opens: centred when `at` is the (-1, -1) "no anchor" sentinel, else just below-right of the
## cursor position `at`, clamped so it stays inside the window. One copy for every anchored popup.


## `want` is the popup's preferred size; it is shrunk to fit the window.
static func popup_at(popup: Popup, at: Vector2, want: Vector2i) -> void:
	var room := popup.get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup.popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup.popup(Rect2i(pos, size))
