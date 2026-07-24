class_name PreviewDock
extends VBoxContainer
## Owns however many PreviewPanel rows the user has open, stacked one below another, plus an
## "Add preview" row to open more. Pure view — the shell renders one texture per distinct
## render-resolution any row has picked (see PreviewPanel's Resolution control) and feeds each via
## set_texture_for_scale(); rows are routed by get_render_scale() and a per-scale cache lets a row
## switching back to an already-rendered scale show it instantly instead of waiting on a fresh
## render. Persists each row's zoom/rings/scale via states_changed(). No cap on any individual
## row's own size (see PreviewPanel) — auto-width to whatever the widest row needs. Rows scroll
## (vertical-only, so the widest row's width still propagates up for column sizing — same trick
## TexturePanel's own row list uses) with "Add preview…" glued as a sibling after the scroll, so it
## always sits flush with the column's bottom edge regardless of how many rows are open, matching
## FileSystemPanel/LayersPanel/TexturePanel's own scroll+footer idiom.

signal states_changed(states: Array[Dictionary])

var _rows_container := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _add_btn := Button.new()
var _rows: Array[PreviewPanel] = []
var _tex_by_scale: Dictionary[int, Dictionary] = {}  # scale -> {tex, frame_px, sdf_tex, color_tex, light_tex}
var _nearest_filter := false


func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.add_child(_rows_container)
	add_child(_scroll)
	_add_btn.text = "Add preview…"
	_add_btn.focus_mode = Control.FOCUS_NONE
	_add_btn.pressed.connect(_on_add_pressed)
	add_child(_add_btn)


## Seeds the row list from persisted per-document state (zoom/rings/scale per row); always ends up
## with at least one row. `frame_cells` only matters if `states` is empty (falls back to
## PreviewDefaults, scaled to that document's export frame size). Does not emit states_changed —
## this is boot-time seeding, not a user edit.
func set_states(states: Array[Dictionary], frame_cells: int = PreviewDefaults.DEFAULT_FRAME_CELLS) -> void:
	for row in _rows:
		row.queue_free()
	_rows.clear()
	var seed_states: Array[Dictionary] = states
	if seed_states.is_empty():
		seed_states = PreviewDefaults.states_for(frame_cells)
	for s in seed_states:
		_add_row(int(s.get("zoom", SettingsKeys.DEFAULT_PREVIEW_ZOOM)),
			int(s.get("rings", SettingsKeys.DEFAULT_PREVIEW_RINGS)),
			int(s.get("scale", SettingsKeys.DEFAULT_PREVIEW_SCALE)))
	_update_closable()


## Forwards a freshly rendered frame (rendered at `scale`) to every row currently picking that
## scale, and caches it so a row switching to `scale` later shows it without waiting on a render.
## `sdf_tex`/`color_tex`/`light_tex` are null unless the Crisp toggle is on (see
## GamePreviewRenderer.rendered).
func set_texture_for_scale(scale: int, tex: ImageTexture, frame_px: int, sdf_tex: ImageTexture = null, color_tex: ImageTexture = null, light_tex: ImageTexture = null) -> void:
	_tex_by_scale[scale] = {"tex": tex, "frame_px": frame_px, "sdf_tex": sdf_tex, "color_tex": color_tex, "light_tex": light_tex}
	for row in _rows:
		if row.get_render_scale() == scale:
			row.set_texture(tex, frame_px, sdf_tex, color_tex, light_tex)


## The distinct render-resolution scales any open row currently needs — the shell renders one
## image per entry here.
func get_render_scales() -> Array[int]:
	var scales: Array[int] = []
	for row in _rows:
		var s := row.get_render_scale()
		if s not in scales:
			scales.append(s)
	return scales


func get_states() -> Array[Dictionary]:
	var states: Array[Dictionary] = []
	for row in _rows:
		states.append({"zoom": row.get_zoom(), "rings": row.get_rings(), "scale": row.get_render_scale()})
	return states


func _add_row(zoom: int, rings: int, scale: int) -> void:
	var row := PreviewPanel.new()
	_rows_container.add_child(row)
	row.set_view(zoom, rings, scale)
	row.set_nearest_filter(_nearest_filter)
	_refresh_row_texture(row)
	row.view_changed.connect(func(_z: int, _r: int, _s: int) -> void:
		_refresh_row_texture(row)
		states_changed.emit(get_states()))
	row.close_requested.connect(_on_row_close_requested.bind(row))
	_rows.append(row)


## Nearest-neighbor sampling (crisp pixels) instead of linear (smooth), applied to every open row
## and remembered for rows added afterward — driven by a checkbox in the Preview DockSection header.
func set_nearest_filter(on: bool) -> void:
	_nearest_filter = on
	for row in _rows:
		row.set_nearest_filter(on)


func _refresh_row_texture(row: PreviewPanel) -> void:
	var cached: Dictionary = _tex_by_scale.get(row.get_render_scale(), {})
	if not cached.is_empty():
		row.set_texture(cached["tex"], cached["frame_px"], cached.get("sdf_tex"), cached.get("color_tex"), cached.get("light_tex"))


func _on_add_pressed() -> void:
	_add_row(SettingsKeys.DEFAULT_PREVIEW_ZOOM, SettingsKeys.DEFAULT_PREVIEW_RINGS, SettingsKeys.DEFAULT_PREVIEW_SCALE)
	_update_closable()
	states_changed.emit(get_states())


func _on_row_close_requested(row: PreviewPanel) -> void:
	if _rows.size() <= 1:
		return
	_rows.erase(row)
	row.queue_free()
	_update_closable()
	states_changed.emit(get_states())


func _update_closable() -> void:
	var closable := _rows.size() > 1
	for row in _rows:
		row.set_closable(closable)
