class_name LightEditSession
extends RefCounted
## Live editing of a single light's fields (name/color/intensity/shadow_weight/enabled/inner+outer
## radius/target_layer/direction) from LightEditPopup. begin() snapshots the light via its own
## to_json(); preview(values) live-applies WITHOUT touching history; commit(values) lands the change
## as a single undo step; cancel() restores the snapshot. Mirrors RecolorSession/GradientEditSession's
## shape. `values` is always the full field-name-keyed Dictionary LightEditPopup's signals carry —
## a field irrelevant to this light's own kind (e.g. `direction` on a POINT light) is applied
## harmlessly, same "kind-irrelevant fields always present but unused" tolerance LightData itself has.

var _ctx: ToolContext
var _light_id := -1
var _original: Dictionary = {}
var _active := false


func _init(ctx: ToolContext) -> void:
	_ctx = ctx


func active() -> bool:
	return _active


## Snapshots `light_id`'s fields and starts a session. Returns true if the light exists (otherwise
## there's nothing for the popup to show).
func begin(light_id: int) -> bool:
	var l := _ctx.doc.lights.get_light(light_id)
	if l == null:
		_active = false
		return false
	_light_id = light_id
	_original = l.to_json()
	_active = true
	return true


## The light being edited, so the popup can seed itself (fields + kind) — read-only, the popup
## itself never mutates it directly.
func seed_light() -> LightData:
	return _ctx.doc.lights.get_light(_light_id) if _active else null


func preview(values: Dictionary) -> void:
	if not _active:
		return
	_apply(values)
	_ctx.doc.emit_changed()  # canvas redraw only; no history, no dirty flag


func commit(values: Dictionary) -> void:
	if not _active:
		return
	_active = false
	# Rewind to the original so begin_change snapshots the pre-edit state, then apply once — the
	# live preview already mutated the model, so this collapses the whole session into one undo step.
	_restore()
	_ctx.begin_change()
	_apply(values)
	_ctx.end_change()


func cancel() -> void:
	if not _active:
		return
	_active = false
	_restore()
	_ctx.doc.emit_changed()


func _apply(values: Dictionary) -> void:
	var l := _ctx.doc.lights.get_light(_light_id)
	if l == null:
		return
	l.name = values["name"]
	l.color = values["color"]
	l.intensity = values["intensity"]
	l.shadow_weight = values["shadow_weight"]
	l.enabled = values["enabled"]
	l.inner_radius = values["inner_radius"]
	l.outer_radius = values["outer_radius"]
	l.target_layer = values["target_layer"]
	l.direction = values["direction"]


func _restore() -> void:
	var l := _ctx.doc.lights.get_light(_light_id)
	if l == null:
		return
	var restored := LightData.from_json(_original)
	l.name = restored.name
	l.kind = restored.kind
	l.enabled = restored.enabled
	l.color = restored.color
	l.intensity = restored.intensity
	l.shadow_weight = restored.shadow_weight
	l.position = restored.position
	l.inner_radius = restored.inner_radius
	l.outer_radius = restored.outer_radius
	l.target_layer = restored.target_layer
	l.direction = restored.direction
