class_name AtlasPacker
extends RefCounted
## Pure shelf/row bin packer for Atlas Export — no Image/RenderingServer dependency, so it's
## fully headless-unit-testable. Sorts by descending height, walks items left-to-right on a
## "shelf," wraps to a new shelf below on width overflow, and opens a new page on height overflow.
## Each item's own pixel content is inset by `padding` inside a reserved (width+2*padding) x
## (height+2*padding) footprint, so adjacent placements — and page edges — always keep a
## `padding`px gutter (texture-filter bleed safety, see CLAUDE.md "Atlas Export"). An item whose
## reserved footprint can't fit any page at all is skipped, never clipped or silently overflowed.
##
## Items sharing a non-empty `group` land on ONE page: they are shelf-packed into a block of their
## own first, and the block packs as a single unit. A creature or terrain family renders through one
## material bound to one page pair (AssetClassWriter's `_dominant_page`), so a member packed onto
## another page was simply dropped from the game -- rare while pages were huge, likely once they were
## capped to what a GPU takes (2026-09-26). A group whose block cannot fit one page falls back to
## packing its members one by one.

class Item extends RefCounted:
	var key: String
	var width: int
	var height: int
	## Items sharing a non-empty group are kept on one page -- see the class doc.
	var group: String

	func _init(p_key: String, p_width: int, p_height: int, p_group: String = "") -> void:
		key = p_key
		width = p_width
		height = p_height
		group = p_group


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


## One thing the shelf walk places: a single item, or a group's whole block. `size` is its reserved
## footprint (gutters included); `rects` are its members' content rects relative to the footprint.
class _Unit extends RefCounted:
	var size: Vector2i
	var keys: Array[String] = []
	var rects: Array[Rect2i] = []


static func pack(items: Array[Item], page_size: int, padding: int = 0) -> Result:
	var result := Result.new()
	var units: Array[_Unit] = []
	var groups: Dictionary[String, Array] = {}
	var group_order: Array[String] = []
	for item in items:
		if item.group.is_empty():
			units.append(_single(item, padding))
			continue
		if not groups.has(item.group):
			groups[item.group] = [] as Array[Item]
			group_order.append(item.group)
		(groups[item.group] as Array).append(item)
	for g in group_order:
		var members: Array[Item] = []
		members.assign(groups[g])
		var block := _block(members, page_size, padding) if members.size() > 1 else null
		if block != null:
			units.append(block)
		else:
			for item in members:
				units.append(_single(item, padding))
	units.sort_custom(func(a: _Unit, b: _Unit) -> bool: return a.size.y > b.size.y)
	var page := 0
	var x := 0
	var y := 0
	var shelf_height := 0
	for unit in units:
		if unit.size.x > page_size or unit.size.y > page_size:
			result.skipped.append_array(unit.keys)
			continue
		if x + unit.size.x > page_size:
			x = 0
			y += shelf_height
			shelf_height = 0
		if y + unit.size.y > page_size:
			page += 1
			x = 0
			y = 0
			shelf_height = 0
		for i in unit.keys.size():
			var r := unit.rects[i]
			result.placements.append(Placement.new(unit.keys[i], page, Rect2i(r.position + Vector2i(x, y), r.size)))
		x += unit.size.x
		shelf_height = maxi(shelf_height, unit.size.y)
	return result


static func _single(item: Item, padding: int) -> _Unit:
	var unit := _Unit.new()
	unit.size = Vector2i(item.width + padding * 2, item.height + padding * 2)
	unit.keys.append(item.key)
	unit.rects.append(Rect2i(padding, padding, item.width, item.height))
	return unit


## `members` shelf-packed (the same walk as `pack`, one page wide) into one block, or null when the
## block would not fit a page.
static func _block(members: Array[Item], page_size: int, padding: int) -> _Unit:
	var sorted: Array[Item] = members.duplicate()
	sorted.sort_custom(func(a: Item, b: Item) -> bool: return a.height > b.height)
	var unit := _Unit.new()
	var x := 0
	var y := 0
	var shelf_height := 0
	var extent := Vector2i.ZERO
	for item in sorted:
		var w := item.width + padding * 2
		var h := item.height + padding * 2
		if w > page_size:
			return null
		if x + w > page_size:
			x = 0
			y += shelf_height
			shelf_height = 0
		unit.keys.append(item.key)
		unit.rects.append(Rect2i(x + padding, y + padding, item.width, item.height))
		x += w
		shelf_height = maxi(shelf_height, h)
		extent = Vector2i(maxi(extent.x, x), maxi(extent.y, y + h))
	if extent.y > page_size:
		return null
	unit.size = extent
	return unit
## Returns a copy of `placements` with every rect's position+size scaled by `factor` — reuses ONE
## packing pass's layout at a different (integer-multiple) pixel resolution without re-running the
## packer, so it stays EXACTLY proportional (no risk of a second, independently-rounded pack() call
## reshelving items in a different order/page than the first — see
## GamePreviewRenderer.color_bake_dims for why this matters).
static func scale_placements(placements: Array[Placement], factor: int) -> Array[Placement]:
	var out: Array[Placement] = []
	for p in placements:
		out.append(Placement.new(p.key, p.page, Rect2i(p.rect.position * factor, p.rect.size * factor)))
	return out


## The smallest square size (px) that fits every placement's rect — the tightest page canvas
## AtlasWriter.compose_pages could safely be given for this exact placements list. Used instead of
## blindly allocating the full nominal `page_size` (a packing CAP, almost never actually filled) when
## `placements` came from scale_placements at some multiplier: naively allocating
## `page_size * factor` for a typically-sparse page would waste enormous memory (e.g. a 4096 page at
## a 4x color multiplier -> a 16384-square canvas, ~1GB, regardless of how little content is
## actually on it) — see AtlasExportCoordinator.run_export.
static func placements_extent(placements: Array[Placement]) -> int:
	var extent := 0
	for p in placements:
		extent = maxi(extent, maxi(p.rect.position.x + p.rect.size.x, p.rect.position.y + p.rect.size.y))
	return extent
