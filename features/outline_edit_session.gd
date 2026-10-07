class_name OutlineEditSession
extends RefCounted
## Live drag of the current selection's outline WIDTH or COLOUR, with commit/cancel -- the
## RecolorSession precedent (features/recolor_session.gd), extended to two independently
## previewable/committable axes instead of one, since an Outline panel's width SpinBox and colour
## swatch are two separate drag gestures. begin() snapshots each face's whole outline
## (width/color/align/join) AND each Line's own (.claude/docs/LINES.md -- width/color/join/cap, no
## align); preview_width()/preview_color() live-apply to BOTH kinds at once WITHOUT touching history
## (so dragging the spinbox or the picker doesn't spam undo); commit_width()/commit_color() land the
## whole drag (both kinds together) as ONE undo step (rewind to the snapshot, then reapply once);
## cancel() restores every original. See .claude/docs/SHAPE_OUTLINES.md.
##
## `_lines` is a SEPARATE snapshot dict from `_faces`, not a kind-tagged key in one shared dict --
## the two stores' ids are different id spaces (both start at 1), so merging them risks a same-
## numbered face and line reading as the same entry. Only width/colour are ever dragged through
## this session (align/join/cap are one-click-and-done, handled directly by editor_shell's own
## _on_outline_align_picked/_join_picked/_cap_picked), so this file's own two dirty flags/pending
## values stay shared across both kinds -- a live drag always touches whatever the CURRENT combined
## target set is, face and line alike.
##
## A face with no outline yet has no alignment, join or colour of its own: the moment its width first goes
## above 0 it takes the sticky `ctx.outline_default_align` (OUTSIDE until the user picks otherwise),
## `outline_default_join` and `outline_default_color`, so a fresh outline starts as the panel showed it would.
## A face that already has an outline keeps its own.

var _ctx: ToolContext
var _faces: Dictionary[int, Dictionary] = {}  # fid -> {"width","color","align","join"}
var _lines: Dictionary[int, Dictionary] = {}  # lid -> {"width","color","join","cap"}
var _active := false
# Two SEPARATE dirty flags + pending values, not one shared -- a caller that resyncs this session
# on every selection change (see editor_shell._resync_outline_edit) must be able to flush whichever
# ONE axis (if any) was actually mid-drag without guessing which; a single shared flag would let a
# flush consume the wrong field's dirty bit. Only one axis is ever realistically mid-drag at once
# in practice (a user can't drag two separate controls simultaneously), which is what makes flush()
# below well-defined.
var _dirty_width := false
var _dirty_color := false
var _pending_width: float = 0.0
var _pending_color: Color = Color.BLACK


func _init(ctx: ToolContext) -> void:
	_ctx = ctx


func active() -> bool:
	return _active


## Snapshots the originals of the given face AND line ids and starts a session. Returns true if
## there is anything to edit (a caller re-syncing this on every selection change should treat false
## as "nothing selected, fall back to the sticky-default picker").
func begin(faces: Array[int], lines: Array[int] = []) -> bool:
	_faces.clear()
	for fid in faces:
		var f := _ctx.doc.faces.get_face(fid)
		if f != null:
			_faces[fid] = {"width": f.outline_width, "color": f.outline_color, "align": f.outline_align, "join": f.outline_join}
	_lines.clear()
	for lid in lines:
		var l := _ctx.doc.lines.get_line(lid)
		if l != null:
			_lines[lid] = {"width": l.outline_width, "color": l.outline_color, "join": l.outline_join, "cap": l.outline_cap}
	_active = not _faces.is_empty() or not _lines.is_empty()
	_dirty_width = false
	_dirty_color = false
	return _active


## The width to seed the panel with: the first selected face's outline width -- or, for a face with no
## outline yet, the sticky default a fresh one will start at -- else the first selected line's, else 0.0.
func seed_width() -> float:
	for fid in _faces:
		var w: float = (_faces[fid] as Dictionary)["width"]
		return w if w > 0.0 else _ctx.px_to_cells(_ctx.outline_default_width_px)
	for lid in _lines:
		return (_lines[lid] as Dictionary)["width"]
	return 0.0


## The colour to seed the panel with: the first selected face's outline colour (the sticky default for a
## face with no outline yet), else the first selected line's, else the sticky default.
func seed_color() -> Color:
	for fid in _faces:
		var s: Dictionary = _faces[fid]
		return s["color"] if float(s["width"]) > 0.0 else _ctx.outline_default_color
	for lid in _lines:
		return (_lines[lid] as Dictionary)["color"]
	return _ctx.outline_default_color


## Whether a width preview ran since `begin()` and has not been committed -- the shell only lets a width
## commit move the sticky default when the user actually edited it (a focus-out on an untouched spin
## fires the same signal).
func width_edit_pending() -> bool:
	return _active and _dirty_width


func preview_width(w: float) -> void:
	if not _active:
		return
	_dirty_width = true
	_pending_width = w
	for fid in _faces:
		_set_face_width(fid, w)
	for lid in _lines:
		_ctx.doc.lines.set_outline_width(lid, w)
	_ctx.doc.emit_changed()  # canvas redraw only; no history, no dirty flag


func preview_color(c: Color) -> void:
	if not _active:
		return
	_dirty_color = true
	_pending_color = c
	for fid in _faces:
		_ctx.doc.faces.set_outline_color(fid, c)
	for lid in _lines:
		_ctx.doc.lines.set_outline_color(lid, c)
	_ctx.doc.emit_changed()


## No-op (no restore, no history) if preview_width() never actually ran since begin() -- same
## guard RecolorSession.commit() documents: a caller that re-`begin()`s this on every selection
## change must not silently stamp the panel's current width onto a shape the user merely selected/
## deselected without ever touching the SpinBox. Ends the session (active() becomes false)
## regardless, mirroring RecolorSession's one-commit-per-session contract.
func commit_width(w: float) -> void:
	if not _active:
		return
	_active = false
	if not _dirty_width:
		return
	if _widths_all_equal(w):
		_restore()
		_ctx.doc.emit_changed()
		return
	# Rewind to the originals so begin_change snapshots the pre-drag state, then apply once -- the
	# live preview already mutated the model, so this collapses the whole drag into one undo step.
	_restore()
	_ctx.begin_change()
	for fid in _faces:
		_set_face_width(fid, w)
	for lid in _lines:
		_ctx.doc.lines.set_outline_width(lid, w)
	_ctx.end_change()


func commit_color(c: Color) -> void:
	if not _active:
		return
	_active = false
	if not _dirty_color:
		return
	if _colors_all_equal(c):
		_restore()
		_ctx.doc.emit_changed()
		return
	_restore()
	_ctx.begin_change()
	for fid in _faces:
		_ctx.doc.faces.set_outline_color(fid, c)
	for lid in _lines:
		_ctx.doc.lines.set_outline_color(lid, c)
	_ctx.end_change()


## Commits whichever axis (if any) is currently mid-drag, using its own last-previewed value --
## the resync-on-selection-change entry point (editor_shell._resync_outline_edit), for a caller that
## doesn't know (and shouldn't have to guess) which control the user was dragging. No-op, session
## just ends, if neither axis was ever touched since begin().
func flush() -> void:
	if not _active:
		return
	if _dirty_width:
		commit_width(_pending_width)
	elif _dirty_color:
		commit_color(_pending_color)
	else:
		_active = false


func cancel() -> void:
	if not _active:
		return
	_active = false
	_restore()
	_ctx.doc.emit_changed()


## Sets one face's width; a face that had no outline at begin() also takes the sticky align, join and colour
## as its width first crosses 0, so the fresh band starts as the panel's rows showed it would.
func _set_face_width(fid: int, w: float) -> void:
	_ctx.doc.faces.set_outline_width(fid, w)
	var born := w > 0.0 and float((_faces[fid] as Dictionary)["width"]) <= 0.0
	if born:
		_ctx.doc.faces.set_outline_align(fid, _ctx.outline_default_align)
		_ctx.doc.faces.set_outline_join(fid, _ctx.outline_default_join)
		_ctx.doc.faces.set_outline_color(fid, _ctx.outline_default_color)


func _restore() -> void:
	for fid in _faces:
		var s: Dictionary = _faces[fid]
		_ctx.doc.faces.set_outline(fid, s["width"], s["color"], s["align"], s["join"])
	for lid in _lines:
		var s: Dictionary = _lines[lid]
		_ctx.doc.lines.set_outline(lid, s["width"], s["color"], s["join"], s["cap"])


func _widths_all_equal(w: float) -> bool:
	for fid in _faces:
		if not is_equal_approx((_faces[fid] as Dictionary)["width"], w):
			return false
	for lid in _lines:
		if not is_equal_approx((_lines[lid] as Dictionary)["width"], w):
			return false
	return true


func _colors_all_equal(c: Color) -> bool:
	for fid in _faces:
		if (_faces[fid] as Dictionary)["color"] != c:
			return false
	for lid in _lines:
		if (_lines[lid] as Dictionary)["color"] != c:
			return false
	return true
