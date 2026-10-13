class_name FocusSelectTab
extends FocusTab
## Focus Bench's first tab: choose WHICH shapes the step holds, move them, and clear out the specks.
##   Colours        a tolerance and one chip per colour of the asset -- a chip (or "Same colour") adds every shape of that colour
##                  to the step, so the other tabs act on them together (the Grid Filter palette + Select by Color, in one place)
##   Move           the chosen shapes onto an existing layer, a new layer or a new sub-layer
##   Small shapes   shapes under a share of the step's median area, drawn RED on both canvases; click one to unmark it, then
##                  Remove deletes the marked ones
## Move and Remove act at once (their own undo step); the After pane previews Remove.

signal move_requested
signal remove_requested
signal marks_all_requested
signal marks_none_requested
signal small_changed(pct: float)
signal color_add_requested(color: Color, tolerance: float)
signal same_color_requested(tolerance: float)

const MAX_CHIPS := 24

var _tol := HSlider.new()
var _tol_value := Label.new()
var _chips := HFlowContainer.new()
var _dest := OptionButton.new()
var _move_btn: Button
var _small := HSlider.new()
var _small_value := Label.new()
var _small_count := Label.new()
var _remove_btn: Button


func _init() -> void:
	super(FocusOps.Tab.SELECT)
	_accept_btn.visible = false
	_reset_btn.visible = false
	# Colours
	var colors := VBoxContainer.new()
	colors.add_theme_constant_override(&"separation", 3)
	colors.add_child(_range_row("Tol", _tol, _tol_value, 0.0, ColorMetric.MAX_TOLERANCE, 0.005,
		ColorMetric.DEFAULT_TOLERANCE, func(v: float) -> void: _tol_value.text = "%.3f" % v, 26.0, 90.0, 44.0))
	_tol_value.text = "%.3f" % _tol.value
	var same := _small_button("Same colour", "Add every shape painted like the ones of this step")
	same.pressed.connect(func() -> void: same_color_requested.emit(_tol.value))
	colors.add_child(same)
	_chips.add_theme_constant_override(&"h_separation", 3)
	_chips.add_theme_constant_override(&"v_separation", 3)
	_chips.custom_minimum_size.x = 170.0
	colors.add_child(_chips)
	add_section("Add by colour", colors, 190.0)
	# Move
	var move := VBoxContainer.new()
	move.add_theme_constant_override(&"separation", 3)
	_dest.add_theme_font_size_override(&"font_size", 11)
	_dest.fit_to_longest_item = false
	_dest.custom_minimum_size.x = 170.0
	move.add_child(_dest)
	_move_btn = _small_button("Move", "Move this step's chosen shapes onto that layer (one undo step)")
	_move_btn.pressed.connect(func() -> void: move_requested.emit())
	move.add_child(_move_btn)
	add_section("Move to layer", move, 180.0)
	# Small shapes
	var small := VBoxContainer.new()
	small.add_theme_constant_override(&"separation", 3)
	small.add_child(_range_row("Under", _small, _small_value, 0.0, 0.5, 0.005, FocusOrder.DEFAULT_SMALL_PCT,
		_on_small, 38.0, 90.0, 48.0))
	_small_value.text = _pct_text(_small.value)
	small.add_child(_small_count)
	var row := HBoxContainer.new()
	var all_btn := _small_button("Mark all", "Suggest every shape under the threshold")
	all_btn.pressed.connect(func() -> void: marks_all_requested.emit())
	row.add_child(all_btn)
	var none_btn := _small_button("Unmark all", "Keep every shape")
	none_btn.pressed.connect(func() -> void: marks_none_requested.emit())
	row.add_child(none_btn)
	small.add_child(row)
	_remove_btn = _small_button("Remove marked", "Delete the red shapes (one undo step)")
	_remove_btn.disabled = true
	_remove_btn.pressed.connect(func() -> void: remove_requested.emit())
	small.add_child(_remove_btn)
	add_section("Small shapes (share of the median area)", small, 220.0)
	_small_count.add_theme_font_size_override(&"font_size", 11)
	_small_count.add_theme_color_override(&"font_color", ThemeProvider.COLOR_ORPHAN)


func tolerance() -> float:
	return _tol.value


func small_pct() -> float:
	return _small.value


func set_small_pct(pct: float) -> void:
	_small.value = pct


## Rebuilds the colour chips from `entries` ({color, count}, biggest first).
func set_palette(entries: Array[Dictionary]) -> void:
	for c in _chips.get_children():
		c.queue_free()
		_chips.remove_child(c)
	var n := 0
	for e: Dictionary in entries:
		if n >= MAX_CHIPS:
			break
		n += 1
		var b := Button.new()
		b.custom_minimum_size = Vector2(22, 22)
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = "%s - %d shape(s). Click to add them to this step." % [
			(e["color"] as Color).to_html(false), int(e["count"])]
		var style := StyleBoxFlat.new()
		style.bg_color = e["color"]
		style.set_border_width_all(1)
		style.border_color = ThemeProvider.COLOR_GRID_MAJOR
		for state in [&"normal", &"hover", &"pressed", &"focus"]:
			b.add_theme_stylebox_override(state, style)
		var col: Color = e["color"]
		b.pressed.connect(func() -> void: color_add_requested.emit(col, _tol.value))
		_chips.add_child(b)


## Rebuilds the destination list: New layer, a New sub-layer per top-level layer, then every layer. `current` = the
## layers the step's shapes sit on: one selects that layer; several add a leading "Mixed: A, B" entry (no layer to move to).
func set_layers(doc: AssetDocument, current: Array[int] = []) -> void:
	_dest.clear()
	if doc == null:
		return
	if current.size() > 1:
		var names: PackedStringArray = []
		for id in current:
			if doc.layers.has(id):
				names.append(doc.layers.get_layer(id).name)
		_add_dest("Mixed: %s" % ", ".join(names), {"layer": -1, "parent": -1})
	_add_dest("New layer", {"layer": LayerMenu.NEW_LAYER, "parent": -1})
	var rows := LayerMenu.rows(doc)
	for r in rows:
		if int(r["depth"]) == 0:
			_add_dest("New sub-layer in %s" % r["label"], {"layer": LayerMenu.NEW_SUB_LAYER, "parent": int(r["id"])})
	for r in rows:
		_add_dest(("      " if int(r["depth"]) > 0 else "") + String(r["label"]), {"layer": int(r["id"]), "parent": -1})
	_dest.select(0)
	if current.size() == 1:
		for i in _dest.item_count:
			var d: Dictionary = _dest.get_item_metadata(i)
			if int(d["layer"]) == current[0]:
				_dest.select(i)
				break


## {layer, parent} of the chosen destination ({} before `set_layers`).
func destination() -> Dictionary:
	if _dest.selected < 0 or _dest.selected >= _dest.item_count:
		return {}
	return _dest.get_item_metadata(_dest.selected)


func _count_text() -> String:
	return "Move acts on %d of %d shapes"


func set_small_count(marked: int, focus: int) -> void:
	_small_count.text = "Remove deletes %d of %d shapes" % [marked, focus]
	_remove_btn.disabled = marked == 0


func fill_request(req: Dictionary) -> void:
	var d := destination()
	req["layer"] = int(d.get("layer", -1))
	req["parent"] = int(d.get("parent", -1))


func reset_knobs() -> void:
	_small.value = FocusOrder.DEFAULT_SMALL_PCT


func _add_dest(text: String, meta: Dictionary) -> void:
	_dest.add_item(text)
	_dest.set_item_metadata(_dest.item_count - 1, meta)


func _on_small(v: float) -> void:
	_small_value.text = _pct_text(v)
	small_changed.emit(v)


static func _pct_text(v: float) -> String:
	return "%d%%" % int(round(v * 100.0))


# --- Test seams ---------------------------------------------------------------------------------

func chip_count() -> int:
	return _chips.get_child_count()


func remove_button() -> Button:
	return _remove_btn


func move_button() -> Button:
	return _move_btn


func dest_button() -> OptionButton:
	return _dest
