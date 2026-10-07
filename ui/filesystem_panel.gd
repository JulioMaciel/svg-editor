class_name FileSystemPanel
extends VBoxContainer
## Asset store browser dock: every asset in the AssetStore, organized into 6 fixed category
## sections (Uncategorized, Static, Shader Move, VX, Mesh Move, Terrain — _CATEGORY_ORDER),
## each an independently expandable _CategoryRow header. Inside each section, assets render as the
## same derived virtual-folder tree as before (AssetStore.list_tree_for_category), with
## expand/collapse, active-doc highlight, two-click hover-trash delete (into the Recycle Bin, which the
## footer's trash button opens -- RecycleBinPopup), double-click inline rename, a small
## per-row render-category badge (+ a facing letter for creatures), a right-click context menu
## (Open / Rename / Duplicate / Render Category… / Move to Recycle Bin), and drag-and-drop between sections (drag
## any file row, drop it on another section's header or any row already inside it, to reassign its
## render_category on the spot — see _Row/_CategoryRow's category_drop_requested). Pure view — emits
## intent signals; the
## shell mutates the store and calls refresh(). `path` throughout this file is a virtual store key
## (e.g. "props/chair"), not a real filesystem path — the panel doesn't know or care that there's no
## file behind it.

signal open_requested(path: String)
signal new_requested
signal refresh_requested
signal rename_requested(path: String, new_name: String)
signal delete_requested(path: String)
signal duplicate_requested(path: String)
## An SVG-kind asset row asked for a converted grid-kind sibling copy (see
## AssetLibraryController.on_copy_as_grid / SvgToGrid). Only ever emitted for a row whose `kind` is "svg".
signal copy_as_grid_requested(path: String)
## An SVG-kind asset row asked to be converted AGAIN into its existing grid twin (the grid asset under
## the same name), replacing it (AssetLibraryController.on_update_grid confirms first). Only offered enabled
## when that twin exists.
signal update_grid_requested(path: String)
signal render_category_requested(path: String, at: Vector2)
## A file row was dropped onto a different category section (its own header, or any row already
## inside that section) -- see _Row/_CategoryRow's shared drag/drop contract below.
signal render_category_drop_requested(path: String, category: String)
## The footer's Recycle Bin button was pressed; `anchor` is its global rect (the popup opens beside it).
signal recycle_bin_requested(anchor: Rect2)

const BIN_BTN_W := 28.0
const BIN_PULSE_SEC := 0.9

## Fixed section order: Uncategorized first (new assets always start there), then
## AssetClassNaming.RENDER_CATEGORIES' own order.
const _CATEGORY_ORDER: Array[String] = [
	"",
	AssetClassNaming.RENDER_CATEGORY_PROP,
	AssetClassNaming.RENDER_CATEGORY_WIND_PLANT,
	AssetClassNaming.RENDER_CATEGORY_FX,
	AssetClassNaming.RENDER_CATEGORY_CREATURE,
	AssetClassNaming.RENDER_CATEGORY_TERRAIN,
]

var _list := VBoxContainer.new()
var _scroll: ScrollContainer
var _popup: PopupMenu
var _expanded: Dictionary = {}  # folder key -> true (expanded)
var _category_expanded: Dictionary = {"": true, "prop": true, "wind_plant": true, "fx": true, "creature": true, "terrain": true}
var _active_path := ""
var _store: AssetStore
var _ctx_row: _Row
var _ctx_path := ""
var _ctx_pos: Vector2
var _reveal_path := ""  # consumed by the next refresh(), see reveal()
var _reveal_flash := false  # ditto
var _bin_btn: Button
var _bin_glyph: _BinGlyph

enum _MenuId { OPEN = 0, RENAME = 1, DUPLICATE = 2, RENDER_CATEGORY = 3, DELETE = 4, COPY_AS_GRID = 5, UPDATE_GRID = 6 }


func _ready() -> void:
	add_child(ThemeProvider.make_header("Assets"))

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 1)
	_scroll.add_child(_list)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override(&"separation", 2)
	add_child(footer)

	var new_btn := Button.new()
	new_btn.text = "+  New"
	new_btn.focus_mode = Control.FOCUS_NONE
	new_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	new_btn.pressed.connect(func() -> void: new_requested.emit())
	footer.add_child(new_btn)

	var refresh_btn := Button.new()
	refresh_btn.text = "↺"
	refresh_btn.focus_mode = Control.FOCUS_NONE
	refresh_btn.tooltip_text = "Refresh"
	refresh_btn.pressed.connect(func() -> void: refresh_requested.emit())
	footer.add_child(refresh_btn)

	_bin_btn = Button.new()
	_bin_btn.custom_minimum_size = Vector2(BIN_BTN_W, 0.0)
	_bin_btn.focus_mode = Control.FOCUS_NONE
	_bin_btn.tooltip_text = "Recycle Bin"
	_bin_btn.pressed.connect(func() -> void: recycle_bin_requested.emit(_bin_btn.get_global_rect()))
	_bin_glyph = _BinGlyph.new()
	_bin_glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bin_glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bin_btn.add_child(_bin_glyph)
	footer.add_child(_bin_btn)

	_popup = PopupMenu.new()
	_popup.id_pressed.connect(_on_popup_action)
	add_child(_popup)


## The Recycle Bin button's count: a badge on the glyph (dimmed while the bin is empty) + tooltip.
func set_bin_count(n: int) -> void:
	_bin_btn.tooltip_text = "Recycle Bin (%d)" % n if n > 0 else "Recycle Bin (empty)"
	_bin_glyph.count = n
	_bin_glyph.queue_redraw()


## A short accent pulse on the Recycle Bin button -- after a delete, so the eye learns where the
## asset went.
func pulse_bin() -> void:
	_bin_glyph.pulse = 1.0
	_bin_glyph.queue_redraw()
	if _bin_glyph.is_inside_tree():
		_bin_glyph.create_tween().tween_method(_bin_glyph.set_pulse, 1.0, 0.0, BIN_PULSE_SEC)


## Makes `path`'s row visible on the next refresh(): expands its category section and every folder
## above it, then scrolls it into view. The shell calls this for a freshly created asset, which would
## otherwise land in a collapsed section or below the fold. `flash` also outlines the row briefly
## (PanelRow.flash_highlight) -- an asset restored from the Recycle Bin.
func reveal(path: String, flash: bool = false) -> void:
	_reveal_path = path
	_reveal_flash = flash


## Rebuilds the row list. Call after any store change or active-doc switch.
func refresh(store: AssetStore, active_path: String) -> void:
	_store = store
	_active_path = active_path
	var reveal_path := _reveal_path
	var reveal_flash := _reveal_flash
	_reveal_path = ""
	_reveal_flash = false
	if not reveal_path.is_empty() and _store.has(reveal_path):
		_category_expanded[_store.render_category_of(reveal_path)] = true
		var slash := reveal_path.find("/")
		while slash != -1:
			_expanded[reveal_path.substr(0, slash)] = true
			slash = reveal_path.find("/", slash + 1)
	else:
		reveal_path = ""
	for child in _list.get_children():
		child.queue_free()
	var counts := _store.category_counts()
	for cat in _CATEGORY_ORDER:
		_list.add_child(_make_category_row(cat, int(counts.get(cat, 0))))
		if _category_expanded.get(cat, true):
			for e: Dictionary in _store.list_tree_for_category(cat, _expanded):
				_list.add_child(_make_row(e, cat))
	if not reveal_path.is_empty():
		_scroll_to(reveal_path, reveal_flash)


## The live (not yet freed) file row for `path`, or null.
func _row_for(path: String) -> _Row:
	for child in _list.get_children():
		if child is _Row and not child.is_queued_for_deletion() and (child as _Row)._path == path:
			return child
	return null


## Two frames, not one: refresh() only queue_free()s the old rows, so the list's layout still counts
## them until they are deleted at the end of this frame and the list re-sorts on the next --
## ensure_control_visible reads the row's rect as laid out, and a stale one scrolls to the wrong place.
func _scroll_to(path: String, flash: bool = false) -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var row := _row_for(path)
	if row != null:
		_scroll.ensure_control_visible(row)
		if flash:
			row.flash_highlight()


func _make_category_row(cat: String, count: int) -> _CategoryRow:
	var row := _CategoryRow.new()
	row.setup(cat, count, _category_expanded.get(cat, true))
	row.pressed.connect(_on_category_row_pressed.bind(cat))
	row.category_drop_requested.connect(render_category_drop_requested.emit)
	return row


func _on_category_row_pressed(cat: String) -> void:
	_category_expanded[cat] = not _category_expanded.get(cat, true)
	refresh(_store, _active_path)


func _make_row(e: Dictionary, section_category: String) -> _Row:
	var row := _Row.new()
	var path: String = e["path"]
	var is_dir: bool = e["is_dir"]
	row.setup(
		path,
		e["name"] as String,
		is_dir,
		e["depth"] as int,
		e["has_children"] as bool,
		_expanded.get(path, false),
		path == _active_path,
		e.get("render_category", "") as String,
		e.get("creature_facing", "") as String,
		section_category,
		e.get("kind", "") as String,
	)
	row.pressed.connect(_on_row_pressed.bind(row))
	row.rename_committed.connect(func(new_name: String) -> void: rename_requested.emit(path, new_name))
	row.delete_pressed.connect(func() -> void: delete_requested.emit(path))
	row.context_requested.connect(func(screen_pos: Vector2) -> void: _on_context(row, screen_pos))
	row.category_drop_requested.connect(render_category_drop_requested.emit)
	return row


func _on_row_pressed(row: _Row) -> void:
	if row._is_dir:
		var path := row._path
		if _expanded.get(path, false):
			_expanded.erase(path)
		else:
			_expanded[path] = true
		refresh(_store, _active_path)
	else:
		open_requested.emit(row._path)


func _on_context(row: _Row, screen_pos: Vector2) -> void:
	_ctx_row = row
	_ctx_path = row._path
	_ctx_pos = screen_pos
	_popup.clear()
	if not row._is_dir:
		_popup.add_item("Open", _MenuId.OPEN)
	_popup.add_item("Rename", _MenuId.RENAME)
	if not row._is_dir:
		_popup.add_item("Duplicate", _MenuId.DUPLICATE)
		if row._kind == AssetDocument.KIND_SVG:
			_popup.add_item("Copy as Grid Asset", _MenuId.COPY_AS_GRID)
			_popup.add_item("Update Grid Asset", _MenuId.UPDATE_GRID)
			_popup.set_item_disabled(_popup.get_item_index(_MenuId.UPDATE_GRID), not has_grid_copy(row._path))
		_popup.add_item("Render Category…", _MenuId.RENDER_CATEGORY)
	_popup.add_item("Move to Recycle Bin", _MenuId.DELETE)
	_popup.position = Vector2i(screen_pos)
	_popup.popup()


## Whether SVG asset `path` already has the grid twin "Update Grid Asset" would replace -- the same
## `AssetStore.grid_twin_of` predicate the op itself uses.
func has_grid_copy(path: String) -> bool:
	return _store != null and not _store.grid_twin_of(path).is_empty()


func _on_popup_action(id: int) -> void:
	match id:
		_MenuId.OPEN:
			open_requested.emit(_ctx_path)
		_MenuId.RENAME:
			if _ctx_row != null and is_instance_valid(_ctx_row):
				_ctx_row.begin_rename()
		_MenuId.DUPLICATE:
			duplicate_requested.emit(_ctx_path)
		_MenuId.COPY_AS_GRID:
			copy_as_grid_requested.emit(_ctx_path)
		_MenuId.UPDATE_GRID:
			update_grid_requested.emit(_ctx_path)
		_MenuId.RENDER_CATEGORY:
			render_category_requested.emit(_ctx_path, _ctx_pos)
		_MenuId.DELETE:
			delete_requested.emit(_ctx_path)


## Draw-only child of the Recycle Bin button: PanelRow's trash-can glyph, button-sized -- dimmed
## while the bin is empty, else with an accent count badge top-right -- plus the fading pulse ring
## FileSystemPanel.pulse_bin animates.
class _BinGlyph extends Control:
	const BADGE_R := 6.5
	const BADGE_FONT_SIZE := 9
	const BADGE_INK := Color(0.08, 0.08, 0.1)

	var count := 0
	var pulse := 0.0


	func set_pulse(v: float) -> void:
		pulse = v
		queue_redraw()


	func badge_text() -> String:
		return "99+" if count > 99 else str(count)


	func _draw() -> void:
		var col := ThemeProvider.COLOR_TEXT if count > 0 else Color(ThemeProvider.COLOR_KEYCAP_TEXT, 0.6)
		PanelRow.draw_trash_glyph(self, size * 0.5 + Vector2(-1.0, 0.0), 8.0, col)
		if count > 0:
			var font := get_theme_default_font()
			var text := badge_text()
			var w := BADGE_R * 2.0
			if font != null:
				w = maxf(w, font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, BADGE_FONT_SIZE).x + 5.0)
			var badge := Rect2(size.x - w - 1.0, 1.0, w, BADGE_R * 2.0)
			draw_rect(badge, ThemeProvider.COLOR_ACCENT)
			if font != null:
				draw_string(font, Vector2(badge.position.x, badge.position.y + 10.0), text,
					HORIZONTAL_ALIGNMENT_CENTER, badge.size.x, BADGE_FONT_SIZE, BADGE_INK)
		if pulse > 0.0:
			draw_rect(Rect2(Vector2.ZERO, size).grow(-1.0), Color(ThemeProvider.COLOR_ACCENT, pulse), false, 2.0)


## One file/folder row: custom-drawn glyph + expand/collapse chevron + right-click context on top
## of the shared PanelRow idiom (hover/active painting, hover-only trash, inline rename).
class _Row extends PanelRow:
	signal pressed
	signal context_requested(screen_pos: Vector2)
	## A different file row was dropped onto this one -- reassign it to this row's OWN section
	## (`_section_category`), same target category a drop onto the section's own _CategoryRow
	## header would use. Folder rows accept drops too (a bigger, more forgiving target than the
	## thin header alone) -- dropping never moves anything INTO a folder, only changes category.
	signal category_drop_requested(path: String, category: String)

	const INDENT := 14.0
	const GLYPH_W := 16.0
	const GLYPH_PAD := 4.0
	const BADGE_GAP := 4.0
	const BADGE_R := 6.0
	const BADGE_INK := Color(0.08, 0.08, 0.1, 0.85)  # fixed dark glyph ink, contrasts against every pastel badge color
	const FACING_LABEL_W := 11.0
	const FACING_FONT_SIZE := 9
	const SVG_LABEL_W := 24.0
	const SVG_LABEL_GAP := 3.0

	var _path := ""
	var _is_dir := false
	var _depth := 0
	var _has_children := false
	var _expanded := false
	var _render_category := ""
	var _creature_facing := ""
	var _section_category := ""
	## AssetDocument.kind, peeked off the raw stored entry by AssetStore._walk: "" for the grid model,
	## "svg" for an SVG asset (which draws an extra "SVG" chip and gets an extra context-menu item).
	var _kind := ""
	## Accent-outlines the row while a category drag hovers over it.
	var _drop_hover := false


	func setup(path: String, name: String, is_dir: bool, depth: int, has_children: bool, expanded: bool, active: bool,
			render_category: String = "", creature_facing: String = "", section_category: String = "",
			kind: String = "") -> void:
		_path = path
		_name = name
		_is_dir = is_dir
		_depth = depth
		_has_children = has_children
		_expanded = expanded
		_is_active = active
		_render_category = render_category
		_creature_facing = creature_facing
		_section_category = section_category
		_kind = kind


	## Creature-only: does this row have a facing letter to draw next to its badge?
	func _has_facing_label() -> bool:
		return _render_category == AssetClassNaming.RENDER_CATEGORY_CREATURE and not _creature_facing.is_empty()


	## Does this row draw the "SVG" kind chip? Files only — a folder has no kind of its own.
	func _has_svg_label() -> bool:
		return not _is_dir and _kind == AssetDocument.KIND_SVG


	## Space reserved right of the trash column for the render-category badge (+ a creature's facing
	## letter, when set, + the SVG kind chip) — files only, a folder is never itself a tagged asset.
	## PanelRow consumes this for BOTH the name-text budget and the inline-rename LineEdit width, so
	## anything drawn in this strip has to be counted here or it lands on top of the name.
	func _right_reserved_w() -> float:
		if _is_dir:
			return 0.0
		var w := BADGE_GAP + BADGE_R * 2.0
		if _has_facing_label():
			w += FACING_LABEL_W
		if _has_svg_label():
			w += SVG_LABEL_W + SVG_LABEL_GAP
		return w


	func _badge_cx() -> float:
		return size.x - TRASH_MARGIN - TRASH_W - BADGE_GAP - BADGE_R


	## Left of the badge, in the extra width _right_reserved_w() reserves when _has_facing_label().
	func _facing_label_left_x() -> float:
		return _badge_cx() - BADGE_R - FACING_LABEL_W


	## Left of whatever the facing letter / badge already occupies — the same "measure inward from the
	## row's right edge" idiom as _badge_cx/_facing_label_left_x, just one slot further left.
	func _svg_label_left_x() -> float:
		var right := _facing_label_left_x() if _has_facing_label() else _badge_cx() - BADGE_R
		return right - SVG_LABEL_GAP - SVG_LABEL_W


	static func _badge_color(cat: String) -> Color:
		match cat:
			AssetClassNaming.RENDER_CATEGORY_PROP:
				return ThemeProvider.COLOR_CATEGORY_PROP
			AssetClassNaming.RENDER_CATEGORY_WIND_PLANT:
				return ThemeProvider.COLOR_CATEGORY_WIND_PLANT
			AssetClassNaming.RENDER_CATEGORY_FX:
				return ThemeProvider.COLOR_CATEGORY_FX
			AssetClassNaming.RENDER_CATEGORY_CREATURE:
				return ThemeProvider.COLOR_CATEGORY_CREATURE
			AssetClassNaming.RENDER_CATEGORY_TERRAIN:
				return ThemeProvider.COLOR_CATEGORY_TERRAIN
			_:
				return Color(0, 0, 0, 0)


	static func _badge_label(cat: String) -> String:
		match cat:
			AssetClassNaming.RENDER_CATEGORY_PROP:
				return "Static"
			AssetClassNaming.RENDER_CATEGORY_WIND_PLANT:
				return "Shader Move"
			AssetClassNaming.RENDER_CATEGORY_FX:
				return "VX"
			AssetClassNaming.RENDER_CATEGORY_CREATURE:
				return "Mesh Move"
			AssetClassNaming.RENDER_CATEGORY_TERRAIN:
				return "Terrain"
			_:
				return ""


	## The hover-tooltip's second line -- for Creature, also names the facing (if set, drawn as its
	## own letter label on the row already, but spelled out here too) so hovering the badge reads as
	## a complete description, not just the bare category. No family here -- a creature's grouping
	## family is derived from its own asset name (already shown as the row's own label), not stored.
	static func _badge_tooltip(cat: String, facing: String) -> String:
		var label := _badge_label(cat)
		if cat != AssetClassNaming.RENDER_CATEGORY_CREATURE:
			return label
		if facing.is_empty():
			return label + " (no facing set)"
		return "%s (%s)" % [label, facing.to_upper()]


	func _glyph_x() -> float:
		return _depth * INDENT + GLYPH_PAD


	func _name_x() -> float:
		return _glyph_x() + GLYPH_W + GLYPH_PAD


	## Directories rename via the context menu only — double-click toggles expand instead.
	func _rename_enabled() -> bool:
		return not _is_dir


	## A delete has no undo (only the Recycle Bin gets an asset back), so the hover trash takes a
	## second click to confirm.
	func _trash_needs_confirm() -> bool:
		return true


	func _armed_tooltip() -> String:
		if _is_dir:
			return "Click again to move every asset in %s/ to the Recycle Bin" % _name
		return "Click again to move %s to the Recycle Bin" % _name


	func _draw_content(mid_y: float) -> void:
		if _is_dir:
			tooltip_text = _name + "/"  # trailing slash cues "this is a folder" even before hovering the glyph
		var gc := Vector2(_glyph_x() + GLYPH_W * 0.5, mid_y)
		if _is_dir:
			_draw_folder(gc, 6.0)
			if _has_children:
				_draw_chevron(Vector2(_glyph_x() + 1.0, mid_y), 3.0, _expanded)
		else:
			_draw_doc(gc, 6.0)
			# Drawn OUTSIDE the badge branch below: an SVG asset is very often still uncategorized
			# (every fresh paste is), and the kind chip has to show on those rows too.
			if _has_svg_label():
				var kind_font := get_theme_default_font()
				if kind_font != null:
					draw_string(kind_font, Vector2(_svg_label_left_x(), mid_y + 4.0), "SVG",
						HORIZONTAL_ALIGNMENT_CENTER, SVG_LABEL_W, FACING_FONT_SIZE, ThemeProvider.COLOR_ACCENT)
				tooltip_text = "%s\nSVG asset" % _name
			var badge_color := _badge_color(_render_category)
			if badge_color.a > 0.001:
				var bc := Vector2(_badge_cx(), mid_y)
				draw_circle(bc, BADGE_R, badge_color)
				draw_arc(bc, BADGE_R, 0.0, TAU, 16, Color(0.0, 0.0, 0.0, 0.55), 1.2)
				_draw_category_glyph(self, _render_category, bc, BADGE_R)
				if _has_facing_label():
					var font := get_theme_default_font()
					if font != null:
						draw_string(font, Vector2(_facing_label_left_x(), mid_y + 4.0), _creature_facing.to_upper(),
							HORIZONTAL_ALIGNMENT_CENTER, FACING_LABEL_W, FACING_FONT_SIZE, ThemeProvider.COLOR_TEXT_BRIGHT)
				# Appended, not replaced: the SVG chip's own line above must survive a categorized row.
				tooltip_text = "%s\n%s" % [tooltip_text if _has_svg_label() else _name,
					_badge_tooltip(_render_category, _creature_facing)]
		if _drop_hover:
			draw_rect(Rect2(Vector2.ZERO, size), ThemeProvider.COLOR_ACCENT, false, 2.0)


	## Dispatches to a small per-category glyph, drawn in a fixed dark ink so it stays legible
	## regardless of the badge's own (pastel) background color -- the badge color alone isn't
	## enough for someone who can't distinguish hues, and a shape reads faster than the tooltip text.
	## Static + an explicit CanvasItem target (rather than implicit self) so both this row's own file
	## badge AND _CategoryRow's section-header dot can share one glyph definition per category —
	## Godot's draw_* calls always paint onto whichever object they're called ON, so a shared drawer
	## must take that object as a parameter instead of assuming self.
	static func _draw_category_glyph(ci: CanvasItem, cat: String, c: Vector2, r: float) -> void:
		match cat:
			AssetClassNaming.RENDER_CATEGORY_PROP:
				_draw_glyph_prop(ci, c, r)
			AssetClassNaming.RENDER_CATEGORY_WIND_PLANT:
				_draw_glyph_wind_plant(ci, c, r)
			AssetClassNaming.RENDER_CATEGORY_FX:
				_draw_glyph_fx(ci, c, r)
			AssetClassNaming.RENDER_CATEGORY_CREATURE:
				_draw_glyph_creature(ci, c, r)
			AssetClassNaming.RENDER_CATEGORY_TERRAIN:
				_draw_glyph_terrain(ci, c, r)


	## Small hexagon outline — reads as "object/crate".
	static func _draw_glyph_prop(ci: CanvasItem, c: Vector2, r: float) -> void:
		var pts := PackedVector2Array()
		for i in 6:
			var a := TAU * float(i) / 6.0 - PI * 0.5
			pts.append(c + Vector2(cos(a), sin(a)) * r * 0.72)
		pts.append(pts[0])
		ci.draw_polyline(pts, BADGE_INK, 1.2)


	## Three angled blades fanning from one base point — a small tuft of grass.
	static func _draw_glyph_wind_plant(ci: CanvasItem, c: Vector2, r: float) -> void:
		var base := c + Vector2(0.0, r * 0.6)
		ci.draw_line(base, base + Vector2(-r * 0.5, -r * 1.2), BADGE_INK, 1.2)
		ci.draw_line(base, base + Vector2(0.0, -r * 1.3), BADGE_INK, 1.2)
		ci.draw_line(base, base + Vector2(r * 0.5, -r * 1.2), BADGE_INK, 1.2)


	## 4-point spark/asterisk — fx/projectile.
	static func _draw_glyph_fx(ci: CanvasItem, c: Vector2, r: float) -> void:
		ci.draw_line(c + Vector2(-r * 0.75, 0.0), c + Vector2(r * 0.75, 0.0), BADGE_INK, 1.2)
		ci.draw_line(c + Vector2(0.0, -r * 0.75), c + Vector2(0.0, r * 0.75), BADGE_INK, 1.2)
		ci.draw_line(c + Vector2(-r * 0.52, -r * 0.52), c + Vector2(r * 0.52, r * 0.52), BADGE_INK, 1.2)
		ci.draw_line(c + Vector2(-r * 0.52, r * 0.52), c + Vector2(r * 0.52, -r * 0.52), BADGE_INK, 1.2)


	## A tiny paw print — one pad + 3 toes.
	static func _draw_glyph_creature(ci: CanvasItem, c: Vector2, r: float) -> void:
		ci.draw_circle(c + Vector2(0.0, r * 0.28), r * 0.4, BADGE_INK)
		ci.draw_circle(c + Vector2(-r * 0.48, -r * 0.28), r * 0.2, BADGE_INK)
		ci.draw_circle(c + Vector2(0.0, -r * 0.52), r * 0.2, BADGE_INK)
		ci.draw_circle(c + Vector2(r * 0.48, -r * 0.28), r * 0.2, BADGE_INK)


	## A 2x2 checkerboard outline — reads as "tiled ground".
	static func _draw_glyph_terrain(ci: CanvasItem, c: Vector2, r: float) -> void:
		var w := r * 0.72
		var square := Rect2(c - Vector2(w, w), Vector2(w, w) * 2.0)
		ci.draw_rect(square, BADGE_INK, false, 1.2)
		ci.draw_line(c - Vector2(w, 0.0), c + Vector2(w, 0.0), BADGE_INK, 1.2)
		ci.draw_line(c - Vector2(0.0, w), c + Vector2(0.0, w), BADGE_INK, 1.2)


	## Filled (not just outlined) and tinted a distinct warm tan — a folder needs to read as a
	## solid shape at a glance, not just a thin-line silhouette easily confused with a document's own
	## thin-line dog-ear outline (`_draw_doc`) at this size.
	func _draw_folder(c: Vector2, r: float) -> void:
		var col := ThemeProvider.COLOR_FOLDER
		var w := r * 1.7
		var h := r * 1.3
		var body := Rect2(c.x - w * 0.5, c.y - h * 0.5, w, h)
		# tab nub top-left
		draw_rect(Rect2(body.position.x, body.position.y - 2.5, w * 0.45, 2.5), col, true)
		draw_rect(body, Color(col.r, col.g, col.b, 0.35), true)
		draw_rect(body, col, false, 1.3)


	func _draw_chevron(origin: Vector2, r: float, is_expanded: bool) -> void:
		var col := ThemeProvider.COLOR_TEXT
		var pts := PackedVector2Array()
		if is_expanded:
			pts.append(origin + Vector2(0.0, r * 0.5))
			pts.append(origin + Vector2(r * 1.6, r * 0.5))
			pts.append(origin + Vector2(r * 0.8, r * 1.8))
		else:
			pts.append(origin + Vector2(r * 0.4, 0.0))
			pts.append(origin + Vector2(r * 0.4, r * 2.0))
			pts.append(origin + Vector2(r * 1.8, r * 1.0))
		draw_colored_polygon(pts, col)


	func _draw_doc(c: Vector2, r: float) -> void:
		var col := ThemeProvider.COLOR_TEXT
		var w := r * 1.1
		var h := r * 1.4
		var ear := r * 0.38
		var l := c.x - w * 0.5
		var t := c.y - h * 0.5
		var ri := l + w
		var bo := t + h
		# outline with dog-ear: close the shape by repeating first point
		var pts := PackedVector2Array([
			Vector2(l, t), Vector2(ri - ear, t), Vector2(ri, t + ear),
			Vector2(ri, bo), Vector2(l, bo), Vector2(l, t),
		])
		draw_polyline(pts, col, 1.2)
		draw_line(Vector2(ri - ear, t), Vector2(ri - ear, t + ear), col, 1.2)
		draw_line(Vector2(ri - ear, t + ear), Vector2(ri, t + ear), col, 1.2)


	## Right-click opens the context menu wherever it lands on the row.
	func _pre_input(mb: InputEventMouseButton) -> bool:
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			context_requested.emit(get_screen_position() + mb.position)
			return true
		return false


	func _on_mouse_exited() -> void:
		_drop_hover = false
		super()


	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAG_END and _drop_hover:
			_drop_hover = false
			queue_redraw()


	## Only a file grabs a category drag -- a folder isn't itself a tagged asset, same restriction as
	## the right-click "Render Category…" item. Starting from the hover-trash glyph stays a delete
	## click, not a drag, same guard LayersPanel's own row drag uses.
	func _get_drag_data(at_position: Vector2) -> Variant:
		if _is_dir or _trash_rect().has_point(at_position):
			return null
		var preview := Label.new()
		preview.text = _name
		preview.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
		set_drag_preview(preview)
		return {"asset_row_path": _path}


	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		_drop_hover = false
		if not (data is Dictionary) or not (data as Dictionary).has("asset_row_path"):
			return false
		if String((data as Dictionary)["asset_row_path"]) == _path:
			return false  # dropping a row onto itself is a no-op, not worth an accept-highlight
		_drop_hover = true
		queue_redraw()
		return true


	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		_drop_hover = false
		queue_redraw()
		category_drop_requested.emit(String((data as Dictionary)["asset_row_path"]), _section_category)


	func _on_row_pressed() -> void:
		pressed.emit()


## One category section header — a synthetic bucket row, not a real store entry: groups every asset
## sharing one render_category value (or "" for Uncategorized). Expand/collapse only; no
## rename/delete/context menu — a category isn't a real path to rename or an entity to delete,
## tagging stays per-file via each _Row's own "Render Category…" menu item.
class _CategoryRow extends PanelRow:
	signal pressed
	## A file row was dropped directly on this section's own header -- same contract/target category
	## as a drop onto any row already inside the section, see _Row.category_drop_requested.
	signal category_drop_requested(path: String, category: String)

	const CHEVRON_R := 3.0
	const DOT_R := 5.0
	const DOT_GAP := 6.0

	var _category := ""
	var _count := 0
	var _row_expanded := true
	var _drop_hover := false


	func setup(category: String, count: int, expanded: bool) -> void:
		_category = category
		_count = count
		_row_expanded = expanded
		var label := "Uncategorized" if category.is_empty() else _Row._badge_label(category)
		_name = "%s (%d)" % [label, count]


	func _show_trash() -> bool:
		return false


	func _rename_enabled() -> bool:
		return false


	func _name_x() -> float:
		return CHEVRON_R * 2.0 + DOT_GAP + DOT_R * 2.0 + DOT_GAP


	func _on_mouse_exited() -> void:
		_drop_hover = false
		super()


	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAG_END and _drop_hover:
			_drop_hover = false
			queue_redraw()


	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		_drop_hover = data is Dictionary and (data as Dictionary).has("asset_row_path")
		queue_redraw()
		return _drop_hover


	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		_drop_hover = false
		queue_redraw()
		category_drop_requested.emit(String((data as Dictionary)["asset_row_path"]), _category)


	func _draw_content(mid_y: float) -> void:
		_draw_chevron(Vector2(1.0, mid_y), CHEVRON_R, _row_expanded)
		var dc := Vector2(CHEVRON_R * 2.0 + DOT_GAP + DOT_R, mid_y)
		var color := _Row._badge_color(_category)
		if color.a > 0.001:
			draw_circle(dc, DOT_R, color)
			draw_arc(dc, DOT_R, 0.0, TAU, 16, Color(0.0, 0.0, 0.0, 0.55), 1.0)
			_Row._draw_category_glyph(self, _category, dc, DOT_R)
		else:
			draw_arc(dc, DOT_R, 0.0, TAU, 16, ThemeProvider.COLOR_TEXT, 1.0)
		if _drop_hover:
			draw_rect(Rect2(Vector2.ZERO, size), ThemeProvider.COLOR_ACCENT, false, 2.0)


	## Same 3-point-triangle chevron as _Row's own (copied, not shared, to keep this a same-file
	## change small — same idiom LayersPanel's own chevron copy uses relative to this file).
	func _draw_chevron(origin: Vector2, r: float, is_expanded: bool) -> void:
		var col := ThemeProvider.COLOR_TEXT
		var pts := PackedVector2Array()
		if is_expanded:
			pts.append(origin + Vector2(0.0, r * 0.5))
			pts.append(origin + Vector2(r * 1.6, r * 0.5))
			pts.append(origin + Vector2(r * 0.8, r * 1.8))
		else:
			pts.append(origin + Vector2(r * 0.4, 0.0))
			pts.append(origin + Vector2(r * 0.4, r * 2.0))
			pts.append(origin + Vector2(r * 1.8, r * 1.0))
		draw_colored_polygon(pts, col)


	func _on_row_pressed() -> void:
		pressed.emit()
