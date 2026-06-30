class_name PreviewDock
extends VBoxContainer
## Owns however many PreviewPanel rows the user has open, stacked one below another, plus an
## "Add preview" row to open more. Pure view — the shell feeds every row the same render via
## set_texture() and persists each row's zoom/rings via states_changed(). No scroll/cap on any
## row (see PreviewPanel) — this dock, and the docked column it sits in, auto-width to whatever
## the widest row needs (CLAUDE.md: canvas shrinks to make room, the window itself doesn't resize).

signal states_changed(states: Array[Dictionary])

var _rows_container := VBoxContainer.new()
var _add_btn := Button.new()
var _rows: Array[PreviewPanel] = []
var _tex: ImageTexture
var _frame_px := 0


func _ready() -> void:
	add_child(ThemeProvider.make_divider())
	add_child(ThemeProvider.make_header("Preview"))
	add_child(_rows_container)
	_add_btn.text = "Add preview…"
	_add_btn.focus_mode = Control.FOCUS_NONE
	_add_btn.pressed.connect(_on_add_pressed)
	add_child(_add_btn)


## Seeds the row list from persisted per-document state (zoom/rings per row); always ends up with
## at least one row. Does not emit states_changed — this is boot-time seeding, not a user edit.
func set_states(states: Array[Dictionary]) -> void:
	for row in _rows:
		row.queue_free()
	_rows.clear()
	var seed_states: Array[Dictionary] = states
	if seed_states.is_empty():
		seed_states = [{"zoom": SettingsKeys.DEFAULT_PREVIEW_ZOOM, "rings": SettingsKeys.DEFAULT_PREVIEW_RINGS}]
	for s in seed_states:
		_add_row(int(s.get("zoom", SettingsKeys.DEFAULT_PREVIEW_ZOOM)), int(s.get("rings", SettingsKeys.DEFAULT_PREVIEW_RINGS)))
	_update_closable()


## Forwards the latest game-faithful render to every open row.
func set_texture(tex: ImageTexture, frame_px: int) -> void:
	_tex = tex
	_frame_px = frame_px
	for row in _rows:
		row.set_texture(tex, frame_px)


func get_states() -> Array[Dictionary]:
	var states: Array[Dictionary] = []
	for row in _rows:
		states.append({"zoom": row.get_zoom(), "rings": row.get_rings()})
	return states


func _add_row(zoom: int, rings: int) -> void:
	var row := PreviewPanel.new()
	_rows_container.add_child(row)
	row.set_view(zoom, rings)
	if _tex != null:
		row.set_texture(_tex, _frame_px)
	row.view_changed.connect(func(_z: int, _r: int) -> void: states_changed.emit(get_states()))
	row.close_requested.connect(_on_row_close_requested.bind(row))
	_rows.append(row)


func _on_add_pressed() -> void:
	_add_row(SettingsKeys.DEFAULT_PREVIEW_ZOOM, SettingsKeys.DEFAULT_PREVIEW_RINGS)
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
