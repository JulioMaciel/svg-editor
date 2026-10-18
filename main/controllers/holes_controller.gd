class_name HolesController
extends Node
## Make Hole / Release Hole on the selected GRID shapes (.claude/docs/HOLES.md "Make / Release"): the toolbar
## buttons, the shortcuts and the Layers-panel shape menu all land here. Each is ONE begin_change .. end_change,
## with the refusal (`FaceHoles.plan_make` / `release_refusal`, the one plan behind the gate and the commit)
## checked BEFORE it so a refused call pushes no undo step. Every outcome or refusal reaches the status line.
## The SVG kind's counterpart is `SvgTreeController.make_hole` / `release_holes`.

signal status_message(text: String)
## A refusal or failure: same channel as status_message, drawn in the warning colour and held longer.
signal status_refusal(text: String)

var _ctx: ToolContext
var _toolbar: ToolBar
var _scope: OpScope


func attach_ui(toolbar: ToolBar, ctx: ToolContext, scope: OpScope) -> void:
	_toolbar = toolbar
	_ctx = ctx
	_scope = scope
	toolbar.make_hole_requested.connect(make_hole)
	toolbar.release_hole_requested.connect(release_holes)


## The Layers panel's shape menu (single and multi-select rows alike).
func connect_layers(layers: LayersPanel) -> void:
	layers.shapes_make_hole_requested.connect(make_hole_for)
	layers.shapes_release_holes_requested.connect(release_holes_for)


## Make is gated coarsely (a Face / Shape pick); the reason a pick has no legal encloser reaches the status line
## on click. Release is gated on there being a hole under the selection (`FaceHoles.touched_holes`).
func refresh_enabled() -> void:
	var grid := _ctx.doc != null and not _ctx.doc.is_svg()
	_toolbar.set_make_hole_enabled(grid and _scope.face_shape_mode() and not _ctx.selection.of_kind(SelectionModel.Kind.FACE).is_empty())
	_toolbar.set_release_hole_enabled(grid and not FaceHoles.touched_holes(_ctx.doc, _ctx.selection).is_empty())


## Make Hole on the selected shapes.
func make_hole() -> void:
	if not _scope.face_shape_mode():
		return
	make_hole_for(_ctx.selection.of_kind(SelectionModel.Kind.FACE))


## Release Hole on whatever holes the selection touches (a Face / Shape pick: all of its holes; a Vertex / Edge
## pick: the hole ring it sits on).
func release_holes() -> void:
	if _ctx.doc == null or _ctx.doc.is_svg():
		return
	_release(FaceHoles.touched_holes(_ctx.doc, _ctx.selection))


func make_hole_for(fids: Array[int]) -> void:
	if _ctx.doc == null or _ctx.doc.is_svg():
		return
	var plan := FaceHoles.plan_make(_ctx.doc, fids)
	var why: String = plan["refusal"]
	if why != "":
		_refuse("make", why)
		return
	var pairs: Array[Dictionary] = plan["pairs"]
	var rings: Array[PackedInt32Array] = []
	for p in pairs:
		rings.append(_ctx.doc.faces.get_face(int(p["inner"])).loop.duplicate())
	_ctx.begin_change("Make Hole")
	var enclosers := FaceHoles.make(_ctx.doc, pairs)
	_ctx.end_change()
	_scope.select_shapes(enclosers)
	for i in pairs.size():
		DebugLog.line("[hole] make f%d -> f%d holes=%d" % [int(pairs[i]["inner"]), int(pairs[i]["encloser"]),
			_ctx.doc.faces.get_face(int(pairs[i]["encloser"])).holes.size()])
		DebugLog.verbose_line("[hole] make f%d ring=%s" % [int(pairs[i]["inner"]), DebugLog.ids("v", rings[i])])
	status_message.emit("Made %d %s of %s" % [pairs.size(), "hole" if pairs.size() == 1 else "holes", _names(enclosers)])


func release_holes_for(fids: Array[int]) -> void:
	if _ctx.doc == null or _ctx.doc.is_svg():
		return
	var touched: Array[Dictionary] = []
	for fid in fids:
		var f := _ctx.doc.faces.get_face(fid)
		if f == null:
			continue
		for k in f.holes.size():
			touched.append({"face": fid, "hole": k})
	_release(touched)


func _release(touched: Array[Dictionary]) -> void:
	var why := FaceHoles.release_refusal(_ctx.doc, touched)
	if why != "":
		_refuse("release", why)
		return
	var sources: Array[int] = []
	for t in touched:
		if not sources.has(int(t["face"])):
			sources.append(int(t["face"]))
	_ctx.begin_change("Release Hole")
	var made := FaceHoles.release(_ctx.doc, touched)
	_ctx.end_change()
	_scope.select_shapes(made)
	DebugLog.line("[hole] release %s -> %s" % [DebugLog.ids("f", sources), DebugLog.ids("f", made)])
	DebugLog.verbose_line("[hole] release holes=%s" % str(touched))
	status_message.emit("Released %d %s" % [made.size(), "hole" if made.size() == 1 else "holes"])


func _refuse(op: String, why: String) -> void:
	DebugLog.line("[hole] %s refused: %s" % [op, why])
	status_refusal.emit("%s Hole: %s" % [op.capitalize(), why])


func _names(fids: Array[int]) -> String:
	var out := PackedStringArray()
	for fid in fids:
		out.append(OpScope.face_label(_ctx.doc, fid))
	return ", ".join(out)
