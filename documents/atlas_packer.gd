class_name AtlasPacker
extends RefCounted
## Pure shelf/row bin packer for Atlas Export — no Image/RenderingServer dependency, so it's
## fully headless-unit-testable. Sorts by descending height, walks items left-to-right on a
## "shelf," wraps to a new shelf below on width overflow, and opens a new page on height overflow.
## Each item's own pixel content is inset by `padding` inside a reserved (width+2*padding) x
## (height+2*padding) footprint, so adjacent placements — and page edges — always keep a
## `padding`px gutter (texture-filter bleed safety, see CLAUDE.md "Atlas Export"). An item whose
## reserved footprint can't fit any page at all is skipped, never clipped or silently overflowed.

class Item extends RefCounted:
	var key: String
	var width: int
	var height: int

	func _init(p_key: String, p_width: int, p_height: int) -> void:
		key = p_key
		width = p_width
		height = p_height


class Placement extends RefCounted:
	var key: String
	var page: int
	var rect: Rect2i

	func _init(p_key: String, p_page: int, p_rect: Rect2i) -> void:
		key = p_key
		page = p_page
		rect = p_rect


class Result extends RefCounted:
	var placements: Array[Placement] = []
	var skipped: Array[String] = []


static func pack(items: Array[Item], page_size: int, padding: int = 0) -> Result:
	var result := Result.new()
	var sorted: Array[Item] = items.duplicate()
	sorted.sort_custom(func(a: Item, b: Item) -> bool: return a.height > b.height)
	var page := 0
	var x := 0
	var y := 0
	var shelf_height := 0
	for item in sorted:
		var reserved_w := item.width + padding * 2
		var reserved_h := item.height + padding * 2
		if reserved_w > page_size or reserved_h > page_size:
			result.skipped.append(item.key)
			continue
		if x + reserved_w > page_size:
			x = 0
			y += shelf_height
			shelf_height = 0
		if y + reserved_h > page_size:
			page += 1
			x = 0
			y = 0
			shelf_height = 0
		var rect := Rect2i(x + padding, y + padding, item.width, item.height)
		result.placements.append(Placement.new(item.key, page, rect))
		x += reserved_w
		shelf_height = maxi(shelf_height, reserved_h)
	return result
