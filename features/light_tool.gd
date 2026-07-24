class_name LightTool
extends Tool
## Selects/drags a document's lights on-canvas: click a light's anchor dot to select it (and, for a
## POINT light, immediately start moving it -- a SUN light has no position, only a direction, so
## selecting it starts no drag); once selected, drag its inner/outer radius rings (POINT) or
## direction arrow (SUN). Creation/deletion/rename/enabled-toggle all live in the Lights dock
## (LightsPanel) instead -- this tool's own canvas surface is deliberately just select+reposition.
## Lazy-undo-open-on-first-move, same convention as PaintTool's gradient handle drag.

## Reuses Picker.LightHandle's own values (NONE=-1, MOVE, RESIZE_INNER, RESIZE_OUTER, ROTATE)
## directly, rather than a separate local enum -- pick_light_handle_at_cursor() already returns one
## of these, and a locally-renumbered enum would silently mismatch it in the match below.
var _selected_id := -1
var _state := Picker.LightHandle.NONE
var _change_open := false


func activate() -> void:
	if ctx.canvas != null:
		ctx.canvas.set_light_edit(true)


## Switching tools mid-drag must close any open change, or it'd leave an unbalanced begin_change()
## (a pushed undo snapshot with no matching commit) -- mirrors PaintTool.deactivate()'s own guard.
func deactivate() -> void:
	if ctx.canvas != null:
		ctx.canvas.set_light_edit(false)
	if _change_open:
		ctx.end_change()
	_end_gesture()


## Esc — end an in-progress drag in place (keep whatever it produced so far), matching
## ReferenceTool/MirrorRegionTool's own drag-cancel convention. Returns true if there was one.
func cancel() -> bool:
	var had := _state != Picker.LightHandle.NONE
	if _change_open:
		ctx.end_change()
	_end_gesture()
	return had


func on_pressed(_cell: Vector2i, _additive: bool) -> void:
	if ctx.canvas == null or ctx.doc == null:
		return
	var selected := ctx.canvas.light_selected_id()
	if selected != -1 and ctx.doc.lights.has(selected):
		var handle := ctx.canvas.pick_light_handle_at_cursor(selected)
		if handle != Picker.LightHandle.NONE:
			_selected_id = selected
			_state = handle
			_change_open = false
			return
	var hit := ctx.canvas.pick_light_anchor_at_cursor()
	if hit != -1:
		ctx.canvas.set_light_selection(hit)
		_selected_id = hit
		var l := ctx.doc.lights.get_light(hit)
		_state = Picker.LightHandle.MOVE if l != null and l.kind == LightData.Kind.POINT else Picker.LightHandle.NONE
		_change_open = false
		return
	ctx.canvas.set_light_selection(-1)
	_end_gesture()


func on_dragged(_cell: Vector2i) -> void:
	if _state == Picker.LightHandle.NONE:
		return
	var l := ctx.doc.lights.get_light(_selected_id)
	if l == null:
		_end_gesture()
		return
	if not _change_open:
		ctx.begin_change()
		_change_open = true
	var anchor := Picker.light_anchor(ctx.doc, l)
	var world := ctx.canvas.cursor_world()
	match _state:
		Picker.LightHandle.MOVE:
			l.position = world
		Picker.LightHandle.RESIZE_INNER:
			l.inner_radius = clampf(anchor.distance_to(world), 0.0, maxf(l.outer_radius - 0.01, 0.0))
		Picker.LightHandle.RESIZE_OUTER:
			l.outer_radius = maxf(l.inner_radius + 0.01, anchor.distance_to(world))
		Picker.LightHandle.ROTATE:
			var delta := world - anchor
			if delta.length_squared() > 0.0001:
				l.direction = delta.angle()
	ctx.emit_live_change()
	ctx.live_preview_requested.emit()


func on_released(_cell: Vector2i) -> void:
	if _change_open:
		ctx.end_change()
	_end_gesture()


func _end_gesture() -> void:
	_state = Picker.LightHandle.NONE
	_change_open = false
