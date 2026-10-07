class_name ComponentsController
extends Node
## The Layers panel's Component / Instance menu items, for layers and for shapes (.claude/docs/COMPONENTS.md): Make /
## Remove Component, Add Instance, Swap Horizontally, Allow Color Overrides / Lock Colors, Detach. Each is one undo step;
## "Make / Remove Component" can refuse (live instances, not eligible), so its snapshot is taken up front and pushed only
## once the op reports it mutated -- an unconditional push would leave a dead step behind a refusal. The delete flow
## that detaches / cascades instances lives in `LayerRowsController` (it owns the dialog).

signal dirtied

var _ctx: ToolContext
var _svc: LayersService


func attach_ui(ctx: ToolContext, svc: LayersService) -> void:
	_ctx = ctx
	_svc = svc


func connect_layers(layers: LayersPanel) -> void:
	layers.component_master_requested.connect(on_master)
	layers.add_instance_requested.connect(on_add_instance)
	layers.instance_swap_horizontal_requested.connect(on_swap)
	layers.instance_unlocked_requested.connect(on_unlocked)
	layers.detach_instance_requested.connect(on_detach)
	layers.shape_component_master_requested.connect(on_shape_master)
	layers.add_shape_instance_requested.connect(on_add_shape_instance)
	layers.shape_instance_swap_horizontal_requested.connect(on_shape_swap)
	layers.shape_instance_unlocked_requested.connect(on_shape_unlocked)
	layers.detach_shape_instance_requested.connect(on_shape_detach)


func on_master(id: int, value: bool) -> void:
	var snapshot := _ctx.make_entry()
	if not ComponentOps.set_component_master(_ctx.doc, id, value):
		return
	_ctx.history.push(snapshot)
	dirtied.emit()
	_svc.refresh()
	DebugLog.line("[components] component_master l%d -> %s" % [id, value])


func on_add_instance(id: int) -> void:
	_ctx.begin_change()
	var new_id := ComponentOps.add_instance(_ctx.doc, id)
	_ctx.end_change()
	if new_id != -1:
		_svc.set_active(new_id)
		DebugLog.line("[components] added instance l%d of master l%d" % [new_id, id])
	_svc.refresh()


## An immediate one-click toggle of `ComponentOps.set_instance_flip`; position moves through ordinary canvas drag / nudge.
func on_swap(id: int) -> void:
	var l := _ctx.doc.layers.get_layer(id)
	if l == null or l.instance_of == -1:
		return
	_ctx.begin_change()
	ComponentOps.set_instance_flip(_ctx.doc, id, not l.instance_flip_h)
	_ctx.end_change()
	_svc.refresh()


## Locking discards any colour overrides, reverting to the master's colours on the next resync.
func on_unlocked(id: int, value: bool) -> void:
	_ctx.begin_change()
	ComponentOps.set_instance_unlocked(_ctx.doc, id, value)
	_ctx.end_change()
	_svc.refresh()
	DebugLog.line("[components] instance_unlocked l%d -> %s" % [id, value])


func on_detach(id: int) -> void:
	_ctx.begin_change()
	ComponentOps.detach_instance(_ctx.doc, id)
	_ctx.end_change()
	_svc.refresh()
	DebugLog.line("[components] detached instance l%d" % id)


func on_shape_master(seed_id: int, value: bool) -> void:
	var snapshot := _ctx.make_entry()
	if not ShapeComponentOps.set_shape_component_master(_ctx.doc, seed_id, value):
		return
	_ctx.history.push(snapshot)
	dirtied.emit()
	_svc.refresh()
	DebugLog.line("[components] shape_component_master seed=%d -> %s" % [seed_id, value])


## Always lands on the master's own layer.
func on_add_shape_instance(seed_id: int) -> void:
	_ctx.begin_change()
	var new_id := ShapeComponentOps.add_shape_instance(_ctx.doc, seed_id)
	_ctx.end_change()
	if new_id != -1:
		DebugLog.line("[components] added shape instance seed=%d of master seed=%d" % [new_id, seed_id])
	_svc.refresh()


func on_shape_swap(seed_id: int) -> void:
	var f := _ctx.doc.faces.get_face(seed_id)
	if f == null or f.instance_of == -1:
		return
	_ctx.begin_change()
	ShapeComponentOps.set_shape_instance_flip(_ctx.doc, seed_id, not f.instance_flip_h)
	_ctx.end_change()
	_svc.refresh()


func on_shape_unlocked(seed_id: int, value: bool) -> void:
	_ctx.begin_change()
	ShapeComponentOps.set_shape_instance_unlocked(_ctx.doc, seed_id, value)
	_ctx.end_change()
	_svc.refresh()
	DebugLog.line("[components] shape_instance_unlocked seed=%d -> %s" % [seed_id, value])


func on_shape_detach(seed_id: int) -> void:
	_ctx.begin_change()
	ShapeComponentOps.detach_shape_instance(_ctx.doc, seed_id)
	_ctx.end_change()
	_svc.refresh()
	DebugLog.line("[components] detached shape instance seed=%d" % seed_id)
