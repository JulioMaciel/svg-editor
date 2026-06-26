class_name ThemeProvider
extends RefCounted
## Central dark palette + a minimal Theme for the app's Controls. CanvasView reads the COLOR_*
## constants directly when drawing; panels inherit the Theme from editor_shell. Dark-mode only.

const COLOR_CANVAS_BG := Color("1e1f22")
const COLOR_GRID := Color("2c2e33")
const COLOR_GRID_MAJOR := Color("3a3d44")
const COLOR_GRID_AXIS := Color("50545d")
const COLOR_VERTEX := Color("c8ccd4")
const COLOR_VERTEX_SELECTED := Color("ffb454")
const COLOR_VERTEX_HOVER := Color("8ab4f8")
const COLOR_EDGE := Color("9aa0aa")
const COLOR_EDGE_SELECTED := Color("ffb454")
const COLOR_EDGE_HOVER := Color("8ab4f8")
const COLOR_FACE_HOVER := Color(0.54, 0.71, 0.97, 0.20)
const COLOR_FACE_SELECTED_OUTLINE := Color("ffb454")
const COLOR_SELECT_BOX := Color(0.54, 0.71, 0.97, 0.18)
const COLOR_SELECT_BOX_BORDER := Color("8ab4f8")
const COLOR_PEN_PREVIEW := Color("8ab4f8")
const COLOR_PANEL_BG := Color("232428")
const COLOR_TEXT := Color("c8ccd4")
const COLOR_ACCENT := Color("8ab4f8")


static func make_theme() -> Theme:
	var theme := Theme.new()
	theme.set_color("font_color", "Label", COLOR_TEXT)
	var panel := StyleBoxFlat.new()
	panel.bg_color = COLOR_PANEL_BG
	panel.content_margin_left = 6.0
	panel.content_margin_right = 6.0
	panel.content_margin_top = 4.0
	panel.content_margin_bottom = 4.0
	theme.set_stylebox("panel", "PanelContainer", panel)
	return theme
