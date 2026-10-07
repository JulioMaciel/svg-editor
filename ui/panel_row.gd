class_name PanelRow
extends Control
## Shared base for the custom-drawn dock-list rows (LayersPanel, FileSystemPanel): hover tracking,
## active/hover background painting, the hover-only trash glyph + its hit-test (optionally two-click,
## see _trash_needs_confirm), name drawing, and
## the inline-rename LineEdit machinery (double-click to edit, Enter/blur commits, Esc cancels).
## Subclasses draw their own glyphs in _draw_content, grab their extra hit-rects/buttons first via
## _pre_input, and say what a plain press means via _on_row_pressed.

signal delete_pressed
signal rename_committed(new_name: String)

const ROW_H := 26.0
const TRASH_W := 20.0
const TRASH_MARGIN := 4.0
## Seconds a two-click trash stays armed (red) waiting for its confirming click.
const TRASH_ARM_SEC := 2.0
## Seconds a flash_warning / flash_highlight outline stays up.
const FLASH_SEC := 1.6
## Extra px a `set_band` fill runs past the row's bottom -- the Layers list's 1 px separation, so two rows of
## one band leave no stripe between them (the next sibling paints over it with its own band).
const BAND_BLEED := 1.0

var _name := ""
var _is_active := false
var _hovered := false
var _trash_armed := false
var _trash_timer: Timer  # built on first arm, see _arm_trash
var _renaming := false
var _rename_cancelled := false
var _edit: LineEdit
var _warning_text := ""  # see flash_warning
var _highlighted := false  # see flash_highlight
var _external_hover := false  # see set_external_hover
var _band := Color(0.0, 0.0, 0.0, 0.0)  # see set_band


func _init() -> void:
	custom_minimum_size = Vector2(0.0, ROW_H)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)


# --- Subclass hooks -----------------------------------------------------------
## Left x of the name text (and the rename LineEdit) — glyph columns live left of it.
func _name_x() -> float:
	return 24.0


## Font size for the row's name text (LayersPanel overrides this larger for readability).
func _font_size() -> int:
	return 13


## Radius of the trash glyph.
func _trash_glyph_r() -> float:
	return 6.0


## Extra width reserved right of the trash column for a subclass's own right-side glyphs/badges —
## 0.0 by default (no reservation).
func _right_reserved_w() -> float:
	return 0.0


## Width of the trash column the name must clear -- TRASH_W by default. A row that never shows the trash
## glyph and anchors its own right-side glyphs at TRASH_MARGIN (the Layers dock rows) gives it back.
func _trash_reserved_w() -> float:
	return TRASH_W


## Width left for the name between `_name_x()` and the right-side glyphs.
func _name_avail() -> float:
	return size.x - _name_x() - _trash_reserved_w() - TRASH_MARGIN - _right_reserved_w() - 4.0


## Whether double-click starts an inline rename (e.g. directories don't rename in place).
func _rename_enabled() -> bool:
	return true


## Subclass hook: tint the name text color drawn in _draw() (e.g. gray out an auto-composed
## name) -- identity by default. `base` is already the active/hover-resolved COLOR_TEXT_BRIGHT/
## COLOR_TEXT pick.
func _name_color(base: Color) -> Color:
	return base


## Subclass hook: swap the font the name text is drawn with (e.g. a fake-italic FontVariation for a
## read-only, system-owned row) -- identity by default. `base` is the row's theme default font.
func _name_font(base: Font) -> Font:
	return base


## Whether this row can be deleted at all (gates both the hover-draw of the trash glyph and its
## hit-test) — e.g. a pinned row with no underlying entity to remove.
func _show_trash() -> bool:
	return true


## Whether the trash takes two clicks: the first arms it (red) for TRASH_ARM_SEC, and only a second
## click inside that window deletes. For rows whose delete has no undo (an Assets-panel asset, a
## Recycle Bin entry's purge).
func _trash_needs_confirm() -> bool:
	return false


## Baseline y of the name text — vertically centred by default; a two-line row lifts it.
func _name_baseline(mid_y: float) -> float:
	return mid_y + 5.0


## Where the inline-rename LineEdit sits — over the name column by default; a layout with no name
## column (a Layers-panel grid tile) puts it elsewhere.
func _rename_rect() -> Rect2:
	var nx := _name_x() - 4.0
	return Rect2(nx, 1.0, size.x - nx - _trash_reserved_w() - TRASH_MARGIN - _right_reserved_w(), size.y - 2.0)


## Tooltip shown while the two-click trash is armed (e.g. "Click again to …") — "" keeps the row's
## own tooltip.
func _armed_tooltip() -> String:
	return ""


## First shot at any pressed mouse button — return true to consume it (own glyph rects,
## right-click context menus). Runs before the trash/double-click/press handling.
func _pre_input(_mb: InputEventMouseButton) -> bool:
	return false


## A plain left press that hit nothing else — the row's select/open action.
func _on_row_pressed() -> void:
	pass


## The row's own glyphs (and any overlays); background/trash/name are already handled.
func _draw_content(_mid_y: float) -> void:
	pass


# --- Hover + drawing ----------------------------------------------------------
func _on_mouse_entered() -> void:
	_hovered = true
	queue_redraw()


func _on_mouse_exited() -> void:
	_hovered = false
	queue_redraw()


## A resting background under the state wash (the Layers panel's depth band) -- transparent by default, so
## the other dock lists keep the plain panel colour.
func set_band(c: Color) -> void:
	if c == _band:
		return
	_band = c
	queue_redraw()


func band() -> Color:
	return _band


func _draw() -> void:
	tooltip_text = _name  # full (untruncated) name on hover; _draw_content may override with more detail
	if _band.a > 0.0:
		draw_rect(Rect2(0.0, 0.0, size.x, size.y + BAND_BLEED), _band)
	ThemeProvider.draw_row_state_bg(self, Rect2(Vector2.ZERO, size), _is_active, is_hover_lit())

	var mid_y := size.y * 0.5
	_draw_content(mid_y)
	if _warning_text != "":
		tooltip_text = _warning_text if tooltip_text.is_empty() else tooltip_text + " -- " + _warning_text
		draw_rect(Rect2(Vector2.ZERO, size), ThemeProvider.COLOR_WARNING, false, 1.5)
	if _show_trash() and (_hovered or _trash_armed):
		var trash_col := ThemeProvider.COLOR_TEXT
		if _trash_armed:
			draw_rect(_trash_rect().grow_individual(0.0, -3.0, 0.0, -3.0), ThemeProvider.COLOR_DANGER)
			trash_col = ThemeProvider.COLOR_TEXT_BRIGHT
		_draw_trash(Vector2(size.x - TRASH_MARGIN - TRASH_W * 0.5, mid_y), _trash_glyph_r(), trash_col)
	if not _renaming:
		var col := _name_color(ThemeProvider.COLOR_TEXT_BRIGHT if _is_active else ThemeProvider.COLOR_TEXT)
		var font := _name_font(get_theme_default_font())
		if font != null:
			var fsize := _font_size()
			var avail := _name_avail()
			draw_string(font, Vector2(_name_x(), _name_baseline(mid_y)), ellipsized(font, _name, avail, fsize),
				HORIZONTAL_ALIGNMENT_LEFT, avail, fsize, col)
	if _highlighted:
		draw_rect(Rect2(Vector2.ZERO, size), ThemeProvider.COLOR_ACCENT, false, 2.0)
	if _trash_armed and not _armed_tooltip().is_empty():
		tooltip_text = _armed_tooltip()


## Width a run of right-side badge slots takes up to its leftmost DRAWN one: `widths[i]` is slot i's width
## (slot 0 nearest the eye), `drawn[i]` whether it shows. The slots keep fixed positions, but the name
## only clears the ones in use, so a badge-less row gets its full width.
static func reach_through_drawn(widths: Array[float], drawn: Array[bool]) -> float:
	var reach := 0.0
	var run := 0.0
	for i in widths.size():
		run += widths[i]
		if drawn[i]:
			reach = run
	return reach


## Longest prefix of `text` (+ "…") that fits `avail` px at `font_size` — a plain width-clamped
## draw_string just hard-clips mid-glyph with no visual cue there's more, which is exactly what
## made a truncated file and a truncated folder name unreadable-identical in the FileSystem dock.
static func ellipsized(font: Font, text: String, avail: float, font_size: int) -> String:
	if avail <= 0.0:
		return ""
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= avail:
		return text
	const ELLIPSIS := "…"
	var lo := 0
	var hi := text.length()
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if font.get_string_size(text.substr(0, mid) + ELLIPSIS, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= avail:
			lo = mid
		else:
			hi = mid - 1
	return text.substr(0, lo) + ELLIPSIS if lo > 0 else ELLIPSIS


func _draw_trash(c: Vector2, r: float, col: Color) -> void:
	draw_trash_glyph(self, c, r, col)


## The trash-can glyph onto any CanvasItem `ci` -- shared with the Assets panel's Recycle Bin button.
static func draw_trash_glyph(ci: CanvasItem, c: Vector2, r: float, col: Color) -> void:
	var bw := r * 1.1
	var bh := r * 1.1
	var body := Rect2(c.x - bw * 0.5, c.y - bh * 0.25, bw, bh)
	ci.draw_rect(body, col, false, 1.2)
	ci.draw_line(Vector2(body.position.x - 2.0, body.position.y),
		Vector2(body.position.x + bw + 2.0, body.position.y), col, 1.2)
	ci.draw_line(Vector2(c.x - 2.0, body.position.y - 2.5),
		Vector2(c.x + 2.0, body.position.y - 2.5), col, 1.2)


## The eye glyph onto any CanvasItem `ci` -- an almond + pupil when `on`, a dash when hidden (already
## dimmed), times `alpha` (the Layers panel's app-only preview alpha; compounding with the hidden dim
## is intended -- a further-dimmed dash still reads as "off"). Shared by every Layers-dock row kind.
static func draw_eye_glyph(ci: CanvasItem, c: Vector2, r: float, on: bool, alpha: float = 1.0) -> void:
	var t := ThemeProvider.COLOR_TEXT
	var col := t if on else Color(t.r, t.g, t.b, 0.35)
	col.a *= alpha
	if on:
		var pts := PackedVector2Array()
		for i in 17:
			var ang := float(i) / 16.0 * TAU
			pts.append(c + Vector2(cos(ang) * r, sin(ang) * r * 0.55))
		ci.draw_polyline(pts, col, 1.4)
		ci.draw_circle(c, r * 0.32, col)
	else:
		ci.draw_line(c + Vector2(-r, 0.0), c + Vector2(r, 0.0), col, 1.4)


## The hover hint on a Layers-dock eye icon, one string for every row kind: Ctrl+click is the solo
## (LayersPanel.visibility_solo_requested), and a layer or shape row also answers a right-click with the
## preview-alpha popup (`preview_alpha`; a Line has none).
static func eye_hint(preview_alpha: bool) -> String:
	var solo := "Ctrl+click: show only this, hide everything else\n(a multi-selection stays shown together)"
	return (solo + "\nRight-click: set preview alpha") if preview_alpha else solo


func _trash_rect() -> Rect2:
	return Rect2(size.x - TRASH_MARGIN - TRASH_W, 0.0, TRASH_W, size.y)


## True if this row is drawn as currently selected -- used by callers that need to find the
## selected row (e.g. LayersPanel/SvgTreePanel scrolling the selection into view) without reaching
## into the underscore-prefixed `_is_active` field directly.
func is_row_active() -> bool:
	return _is_active


## Lights the row's hover look while what it shows is hovered SOMEWHERE ELSE -- the Layers panel lights
## the row or tile of the shape under the canvas cursor (LayersPanel.set_canvas_hover). Draw-only: no
## hover signals fire, so it can never feed back into the canvas hover it mirrors.
func set_external_hover(on: bool) -> void:
	if _external_hover == on:
		return
	_external_hover = on
	queue_redraw()


func is_external_hover() -> bool:
	return _external_hover


## The hover look: the mouse is on the row, or what it shows is hovered elsewhere.
func is_hover_lit() -> bool:
	return _hovered or _external_hover


## Flips the active/selected highlight on an EXISTING row without rebuilding it -- the cheap
## counterpart of freeing and recreating the row via `setup()` again. See
## LayersPanel.update_selection, which uses this to keep row highlighting in sync with a canvas
## selection change (a Filter tick, a marquee-select) without a full dock rebuild.
func set_row_active(on: bool) -> void:
	if _is_active == on:
		return
	_is_active = on
	queue_redraw()


# --- Validation-rejected warning flash -------------------------------------------
## Briefly outlines this row in ThemeProvider.COLOR_WARNING and appends `text` to its tooltip --
## used when a caller-side validation rejects an action on this specific row (e.g. a side-tag
## change that would collide with a sibling's composed name; see LayersPanel.flash_shape_warning/
## flash_layer_warning). Auto-clears after ~1.6s when mounted in a live SceneTree; if called
## outside one (e.g. a unit test that never mounted the row) it just sets the state with no
## scheduled clear.
func flash_warning(text: String) -> void:
	_warning_text = text
	queue_redraw()
	var tree := get_tree()
	if tree != null:
		tree.create_timer(FLASH_SEC).timeout.connect(_clear_warning)


func _clear_warning() -> void:
	if _warning_text == "":
		return
	_warning_text = ""
	queue_redraw()


## Briefly outlines this row in ThemeProvider.COLOR_ACCENT so the eye finds it -- e.g. an asset
## just restored from the Recycle Bin (FileSystemPanel.reveal). Same auto-clear as flash_warning.
func flash_highlight() -> void:
	_highlighted = true
	queue_redraw()
	var tree := get_tree()
	if tree != null:
		tree.create_timer(FLASH_SEC).timeout.connect(_clear_highlight)


func is_highlighted() -> bool:
	return _highlighted


func _clear_highlight() -> void:
	_highlighted = false
	queue_redraw()


# --- Input ----------------------------------------------------------------------
func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed:
		return
	var on_trash := mb.button_index == MOUSE_BUTTON_LEFT and _show_trash() and _trash_rect().has_point(mb.position)
	if not on_trash and (mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT):
		_disarm_trash()  # any other click cancels a pending delete
	if _pre_input(mb):
		accept_event()
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if on_trash:
		if _trash_needs_confirm() and not _trash_armed:
			_arm_trash()
		else:
			_disarm_trash()
			delete_pressed.emit()
		accept_event()
		return
	if mb.double_click and _rename_enabled():
		begin_rename()
		accept_event()
		return
	_on_row_pressed()
	accept_event()


func _arm_trash() -> void:
	_trash_armed = true
	if _trash_timer == null:
		_trash_timer = Timer.new()
		_trash_timer.one_shot = true
		_trash_timer.timeout.connect(_disarm_trash)
		add_child(_trash_timer)
	if _trash_timer.is_inside_tree():
		_trash_timer.start(TRASH_ARM_SEC)
	queue_redraw()


func _disarm_trash() -> void:
	if not _trash_armed:
		return
	_trash_armed = false
	_trash_timer.stop()
	queue_redraw()


# --- Inline rename --------------------------------------------------------------
func begin_rename() -> void:
	if _renaming:
		return
	_renaming = true
	_rename_cancelled = false
	if _edit == null:
		_edit = LineEdit.new()
		_edit.text_changed.connect(TextFilters.dash_to_underscore.bind(_edit))
		_edit.text_submitted.connect(_on_rename_submitted)
		_edit.focus_exited.connect(_on_rename_blur)
		_edit.gui_input.connect(_on_rename_input)
		add_child(_edit)
	var at := _rename_rect()
	if _rename_top_level():
		_place_top_level_edit(at)
	else:
		_edit.position = at.position
		_edit.size = at.size
	_edit.text = _name
	_edit.visible = true
	queue_redraw()
	_edit.grab_focus()
	_edit.select_all()


## Subclass hook: the rename field goes TOP-LEVEL -- for a row whose field is wider than itself (a
## Layers grid tile). A top-level Control is a GUI root, drawn AND picked above every sibling (a plain
## child only drew on top -- a click on its overhang went to the next tile, which selected it and
## blur-committed the half-typed name), and it escapes the dock's scroll clip.
func _rename_top_level() -> bool:
	return false


## Places the top-level rename field at `at` (local), kept inside the nearest ScrollContainer
## horizontally. A scroll commits it, as a click elsewhere would: a top-level field cannot follow
## its row.
func _place_top_level_edit(at: Rect2) -> void:
	_edit.top_level = true
	var pos := global_position + at.position
	var scroll := _scroll_ancestor()
	if scroll != null:
		var bounds := scroll.get_global_rect()
		pos.x = clampf(pos.x, bounds.position.x, maxf(bounds.position.x, bounds.end.x - at.size.x))
		var bar := scroll.get_v_scroll_bar()
		if not bar.value_changed.is_connected(_on_scrolled_while_renaming):
			bar.value_changed.connect(_on_scrolled_while_renaming)
	_edit.global_position = pos
	_edit.size = at.size


func _scroll_ancestor() -> ScrollContainer:
	var n := get_parent()
	while n != null and not (n is ScrollContainer):
		n = n.get_parent()
	return n as ScrollContainer


func _on_scrolled_while_renaming(_value: float) -> void:
	if _renaming and _edit != null:
		_edit.release_focus()


func _on_rename_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and k.keycode == KEY_ESCAPE:
			_rename_cancelled = true
			_edit.release_focus()


func _on_rename_submitted(t: String) -> void:
	_end_rename(t, false)


func _on_rename_blur() -> void:
	_end_rename(_edit.text, _rename_cancelled)


func _end_rename(t: String, cancelled: bool) -> void:
	if not _renaming:
		return
	_renaming = false
	_edit.visible = false
	if not cancelled:
		var trimmed := t.strip_edges()
		if not trimmed.is_empty() and trimmed != _name:
			_name = trimmed
			rename_committed.emit(trimmed)
	queue_redraw()
