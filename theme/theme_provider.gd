class_name ThemeProvider
extends RefCounted
## Central dark palette + a minimal Theme for the app's Controls. CanvasView reads the COLOR_*
## constants directly when drawing; panels inherit the Theme from editor_shell. Dark-mode only.

const COLOR_CANVAS_BG := Color("1e1f22")
const COLOR_GRID := Color("2c2e33")
const COLOR_GRID_MAJOR := Color("3a3d44")
const COLOR_GRID_AXIS := Color("50545d")
const COLOR_GRID_DECIMAL := Color("2c2e33", 0.55)  # dim COLOR_GRID, drawn dashed/dotted — 0.1-cell sub-grid
## Single source of truth for "selection orange" — VERTEX/EDGE/FACE_SELECTED* below all point here
## rather than each hard-coding the same literal (one hue, one meaning).
const COLOR_SELECTED := Color("ffb454")

const COLOR_VERTEX := Color("d4af37")
const COLOR_VERTEX_SELECTED := Color("8ab4f8")  # blue, distinct from orange edge/face selection
const COLOR_VERTEX_HOVER := Color("33e1ff")  # cyan — one hover meaning across the whole canvas
const COLOR_VERTEX_HOVER_GLOW := Color(0.20, 0.882, 1.0, 0.28)
const COLOR_VERTEX_DECIMAL := Color(1.0, 1.0, 1.0, 0.55)  # neutral off-grid ring -- a shape/tone
# cue, not a hue, so it reads on top of every hover/selected color without adding a new meaning to
# the hue language (cyan=hover, blue=selected, orange=selection, gold=normal, ...)
## Stray geometry no shape owns (OrphanScan) -- drawn over everything else in Vertex/Edge mode.
const COLOR_ORPHAN := Color("ff2d2d")
const COLOR_ORPHAN_GLOW := Color(1.0, 0.18, 0.18, 0.30)
const COLOR_EDGE_SELECTED := COLOR_SELECTED
## A selected CUBIC edge (the two-endpoint-handles curve approach) highlights in a deeper orange
## than the shared selection amber every other edge uses, so the two curve approaches read apart on
## canvas without opening the Curve panel. STRAIGHT and QUAD keep COLOR_EDGE_SELECTED; hover stays
## COLOR_EDGE_HOVER cyan for every kind (hover means one thing canvas-wide).
const COLOR_EDGE_SELECTED_CUBIC := Color("ff7a2f")
const COLOR_EDGE_HOVER := Color("33e1ff")  # vivid cyan — bold, distinct from strokes & orange selection
## Edge/Curve mode's wireframe of every visible edge (CanvasView.edge_wire_visible) -- a neutral
## tone, not a hue, so it adds no meaning to the hover/selection colours drawn over it.
const COLOR_EDGE_WIRE := Color(1.0, 1.0, 1.0, 0.6)
## The same wireframe's compound seams -- the cut lines a holed region's pieces share, which trace no
## outline -- while the View Options "Seams" toggle is off (CanvasView.set_pref_seams).
const COLOR_EDGE_WIRE_SEAM := Color(1.0, 1.0, 1.0, 0.15)
const COLOR_FACE_HOVER := Color(0.20, 0.882, 1.0, 0.22)        # vivid cyan, matching the edge hover language
const COLOR_FACE_HOVER_OUTLINE := Color(0.20, 0.882, 1.0, 0.90)
const COLOR_FACE_SELECTED_OUTLINE := COLOR_SELECTED
## The TARGET of an armed op (TargetPick, .claude/docs/TARGET_PICK.md): the main shape Grow / Hull /
## Bridge / Subtract act around, picked on canvas -- green, so it never reads as selection (amber) or
## hover (cyan). One hue, one meaning.
const COLOR_TARGET := Color("5eea8a")
const COLOR_TARGET_FILL := Color(0.37, 0.918, 0.54, 0.20)
const COLOR_SHAPE_PREVIEW_FILL := Color(0.54, 0.71, 0.97, 0.12)  # ghost of the square the Add tool will drop
const COLOR_SHAPE_PREVIEW_LINE := Color("8ab4f8")
const COLOR_SELECT_BOX := Color(0.54, 0.71, 0.97, 0.18)
const COLOR_SELECT_BOX_BORDER := Color("8ab4f8")
## Similar Colors' highlight over the SVG nodes a suggestion covers -- distinct from
## COLOR_FACE_SELECTED_OUTLINE, which means "selected", not "would be repainted".
const COLOR_SVG_HIGHLIGHT := Color("ff2d78")
const COLOR_DUP_SCALE_INSET := Color("9a6f92", 0.85)  # muted magenta Duplicate & Scale Inset-mode outline — desaturated so the art wins
const COLOR_TILE_GRID := Color("6f9a7e")  # muted green tile-boundary guide — desaturated so the art wins
const COLOR_ALIGN_GUIDE := Color("ff2d78")  # vivid pink/magenta smart-align guide (Figma-style) —
# distinct from every existing hue, full-ish opacity so it reads as an active/temporary signal,
# unlike the deliberately desaturated passive guides above (dup-scale-inset, tile-grid).
const COLOR_ALIGN_GUIDE_OUTSIDE := Color("8c1942")  # darker variant of COLOR_ALIGN_GUIDE — used when
# the matched candidate belongs to a DIFFERENT shape than the one being dragged (vs. the dragged
# shape's own other vertices, e.g. a rectangle's opposite corner) — same hue, lower value, so the
# two read as one guide language at a glance while still telling "self" and "other" apart.
## Single source of truth for "handle yellow" — curve and gradient handles are two independent draw
## functions, but both read this so they land on one meaning (one hue, one meaning).
const COLOR_HANDLE := Color("ffe066")
const COLOR_CURVE_HANDLE := COLOR_HANDLE          # bezier control-point handle (Edge/Curve mode)
const COLOR_CURVE_HANDLE_LINE := Color(1.0, 0.878, 0.4, 0.55)  # anchor->handle guide line
const COLOR_CURVE_HANDLE_EXTRA := Color("c792ea")  # extra "force" handle (multi-handle curves) — distinct hue from the primary handle's yellow so the two read apart at a glance
const COLOR_CURVE_HANDLE_LINE_EXTRA := Color(0.78, 0.573, 0.918, 0.55)  # anchor->handle guide line for an extra handle
const COLOR_GRADIENT_HANDLE := COLOR_HANDLE       # gradient axis endpoint handle (Paint tool)
const COLOR_GRADIENT_HANDLE_LINE := Color(1.0, 0.878, 0.4, 0.55)  # p0->p1 axis guide line
const COLOR_GRADIENT_RADIUS_GUIDE := Color(1.0, 0.878, 0.4, 0.3)  # radial-gradient radius circle
const COLOR_GRADIENT_STOP_OUTLINE := Color(0.0, 0.0, 0.0, 0.85)  # ring around a stop's color swatch
const COLOR_GRADIENT_STOP_HOVER := Color("8ab4f8")  # accent outline on the stop nearest the cursor
const COLOR_PANEL_BG := Color("26282d")
const COLOR_THUMB_WELL_LIGHT := Color("a9adb5")  # Layers-panel thumbnail well behind DARK art (ThumbnailPainter.well_color) -- mid-light, so black outlines read and white fills still show
const COLOR_PANEL_TOP_HIGHLIGHT := Color(1.0, 1.0, 1.0, 0.08)
const COLOR_TEXT := Color("c8ccd4")
const COLOR_TEXT_BRIGHT := Color("eceef2")
const COLOR_ACCENT := Color("8ab4f8")
const COLOR_ISLAND_BG := Color(0.13, 0.13, 0.16, 0.92)
const COLOR_ISLAND_BORDER := Color(0.0, 0.0, 0.0, 0.85)
const COLOR_KEYCAP_BG := Color(0.0, 0.0, 0.0, 0.38)   # small shortcut badge on tool buttons
const COLOR_KEYCAP_TEXT := Color("9aa0aa")
const COLOR_WARNING := Color(1.0, 0.4, 0.4)
const COLOR_DANGER := Color("d93f3f")  # armed two-click trash (PanelRow._trash_needs_confirm)
const COLOR_FOLDER := Color("caa06c")  # muted tan — FileSystemPanel folder glyph, distinct from a file's neutral outline
## FileSystemPanel's per-row render-category badge dot (RenderCategoryPopup) — 5 genuinely new hues,
## deliberately not reusing COLOR_FOLDER (would visually collide with the folder glyph).
const COLOR_CATEGORY_PROP := Color("7fb0d8")      # cool blue — static prop
const COLOR_CATEGORY_WIND_PLANT := Color("8fce8f") # green — wind plant
const COLOR_CATEGORY_FX := Color("e0a45c")         # warm orange — fx/projectile
const COLOR_CATEGORY_CREATURE := Color("d488c9")   # magenta — creature
const COLOR_CATEGORY_TERRAIN := Color("8a6642")    # earthy brown — seamless ground fill, distinct from COLOR_FOLDER's paler tan
## Rich hover-tooltip palette (see RichTooltip) — darker than every other panel bg in the app so a
## tooltip pops as "temporary overlay", not just another dock panel. REQ = a mode/selection
## prerequisite clause (reuses the "selection" amber, COLOR_SELECTED); KEY = a literal key/mouse
## gesture token (a fresh green, unused elsewhere, so a shortcut always reads as one language across
## every tooltip in the app).
const COLOR_TOOLTIP_BG := Color("15161a")
const COLOR_TOOLTIP_REQ := COLOR_SELECTED
const COLOR_TOOLTIP_KEY := Color("7ee787")

const ROW_HOVER_ALPHA := 0.05  # dock-list row background wash on hover
const ROW_ACTIVE_ALPHA := 0.16  # dock-list row background wash + left stripe when active/selected


static func make_theme() -> Theme:
	var theme := Theme.new()
	theme.set_color("font_color", "Label", COLOR_TEXT)
	var panel := StyleBoxFlat.new()
	panel.bg_color = COLOR_PANEL_BG
	panel.border_width_top = 1
	panel.border_color = COLOR_PANEL_TOP_HIGHLIGHT
	panel.content_margin_left = 6.0
	panel.content_margin_right = 6.0
	panel.content_margin_top = 4.0
	panel.content_margin_bottom = 4.0
	theme.set_stylebox("panel", "PanelContainer", panel)
	# Every PopupPanel (ColorEditPopup, SettingsDialog, TileGridScalePopup, NodeSearchPopup, DirectionPickerPopup)
	# otherwise inherits the engine's default
	# translucent panel style — unreadable over canvas art. One solid override here covers all of
	# them instead of each popup repeating its own StyleBoxFlat.
	var popup_panel := StyleBoxFlat.new()
	popup_panel.bg_color = COLOR_PANEL_BG
	popup_panel.border_color = COLOR_ISLAND_BORDER
	popup_panel.set_border_width_all(1)
	popup_panel.set_corner_radius_all(4)
	popup_panel.content_margin_left = 8.0
	popup_panel.content_margin_right = 8.0
	popup_panel.content_margin_top = 8.0
	popup_panel.content_margin_bottom = 8.0
	theme.set_stylebox("panel", "PopupPanel", popup_panel)
	return theme


## Rounded, shadowed dark panel for a floating overlay island (the panels floating over the canvas).
##
## Every floating panel's `anchor_*()` follows the same two sizing rules, recorded here because the
## panels are built while still detached from the tree (off-tree-timing bugs):
##   * Anchors/offsets are computed by hand from the wanted size -- never `set_anchors_and_offsets_preset(
##     ..., PRESET_MODE_KEEP_SIZE, ...)`, which reads `get_parent_area_size()` and bakes a fixed, wrong
##     position that never self-corrects once the panel is really parented.
##   * The size is the content's minimum size plus this stylebox's OWN `get_minimum_size()`, never
##     `get_combined_minimum_size()` on the panel: a PanelContainer's cached combined minimum lags the
##     `add_theme_stylebox_override` call from `_init()` (it only refreshes on a later notification), so
##     it under-reports by exactly the stylebox margins. Never assign `size` either: it clamps up to that
##     stale cache -- set `offset_*` and let Control derive `size`.
static func make_floating_panel_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = COLOR_ISLAND_BG
	sb.border_color = COLOR_ISLAND_BORDER
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.40)
	sb.shadow_size = 8
	sb.content_margin_left = 6.0
	sb.content_margin_right = 6.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	return sb


## Accent-tinted "pressed" style so an active toggle reads clearly against the dark island —
## Godot's native pressed look is too subtle here.
static func make_tool_active_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(COLOR_ACCENT.r, COLOR_ACCENT.g, COLOR_ACCENT.b, 0.30)
	sb.border_color = COLOR_ACCENT
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	return sb


## Rich hover-tooltip panel: darker bg + accent border + shadow, so it visibly pops off whatever
## panel it's hovering over -- see RichTooltip (ui/rich_tooltip.gd).
static func make_tooltip_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = COLOR_TOOLTIP_BG
	sb.border_color = COLOR_ACCENT
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(5)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	sb.shadow_size = 10
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 7.0
	sb.content_margin_bottom = 7.0
	return sb


## A bright, slightly-larger section title for a dock panel (Layers / Paint color / Reference image).
static func make_header(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_color_override("font_color", COLOR_TEXT_BRIGHT)
	lbl.add_theme_font_size_override("font_size", 19)
	return lbl


## A small muted inline label for an otherwise-unlabeled control (e.g. a header dropdown) —
## distinct from make_header's bigger section title.
static func make_field_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_color_override("font_color", COLOR_TEXT)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return lbl


## Shared dock-list row background: an accent wash + left stripe when `is_active`, else a plain
## white wash on `is_hovered`, else nothing. `node` must be mid-`_draw()` (this just factors out
## the `draw_rect` calls so every row type paints identically) and `rect` is its local draw rect.
static func draw_row_state_bg(node: CanvasItem, rect: Rect2, is_active: bool, is_hovered: bool) -> void:
	if is_active:
		var bg := COLOR_ACCENT
		node.draw_rect(rect, Color(bg.r, bg.g, bg.b, ROW_ACTIVE_ALPHA), true)
		node.draw_rect(Rect2(rect.position, Vector2(3.0, rect.size.y)), COLOR_ACCENT, true)
	elif is_hovered:
		node.draw_rect(rect, Color(1.0, 1.0, 1.0, ROW_HOVER_ALPHA), true)


## Thin horizontal rule between dock sections.
static func make_divider() -> HSeparator:
	var sep := HSeparator.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = COLOR_GRID_MAJOR
	sb.content_margin_top = 1.0
	sep.add_theme_stylebox_override("separator", sb)
	return sep
