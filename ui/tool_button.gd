class_name ToolButton
extends Button
## A tall vertical toggle button for the floating left tool island: a custom-drawn vector glyph on
## top with the tool name beneath, accent-highlighted when active. Standalone-app refinement of the
## polygon_2d_plus addon's icon-on-top mode buttons (we draw glyphs instead of pulling EditorIcons).
## Drawing lives in a mouse-ignoring child Control so the glyph always paints above the button bg.

enum Glyph { ADD, VERTEX, EDGE, FACE, SHAPE, CURVE, LAYER, PAINT, GRADIENT, PATTERN, REFERENCE, SETTINGS, LINE, RESIZE, TILE_GRID, CENTER_VIEW, DUP_SCALE, MIRROR_SHAPE, MAKE_SHAPE, SPLIT, HULL, BRIDGE, GROW, MIRROR_CURVE, MIRROR_SHAPE_MENU, MIRROR_CURVE_MENU, FLIP, FLIP_MENU, DECIMAL_GRID, FILTER, PALETTE, OUTLINE, SUBTRACT, SUBTRACT_Z, SELECT_BY_COLOR, MAKE_HOLE, RELEASE_HOLE, FOCUS }

const BTN_SIZE := Vector2(96, 52)

var _view: _Glyph
var _base_tip: String = ""  ## the tooltip without its shortcut line (`set_keys` appends that)
var _key_names: PackedStringArray = PackedStringArray()
var _blocked_reason: String = ""


func setup(glyph: int, label: String, keys: PackedStringArray, tip: String) -> void:
	toggle_mode = true
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = BTN_SIZE
	_base_tip = tip
	_key_names = keys
	_recompose_tip()
	add_theme_stylebox_override(&"pressed", ThemeProvider.make_tool_active_style())
	add_theme_stylebox_override(&"hover_pressed", ThemeProvider.make_tool_active_style())

	_view = _Glyph.new()
	_view.glyph = glyph
	_view.label = label
	_view.keys = keys
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_view)
	# Recolor the glyph/label when the active state flips.
	toggled.connect(func(_on: bool) -> void: _view.queue_redraw())


## Rich (multi-line, colored BBCode) hover tooltip instead of Godot's plain single-line default --
## see RichTooltip.
func _make_custom_tooltip(for_text: String) -> Object:
	return RichTooltip.for_text(for_text)


## Replace the shortcut keycap labels (after a rebind) and repaint.
func set_keys(keys: PackedStringArray) -> void:
	_key_names = keys
	_recompose_tip()
	if _view != null:
		_view.keys = keys
		_view.queue_redraw()


## Replaces the tooltip body (a button whose tip depends on state); the shortcut line follows the live binding.
func set_tip(tip: String) -> void:
	_base_tip = tip
	_recompose_tip()


## Why the button is greyed out RIGHT NOW (the gate's own refusal text), shown under the tooltip; "" = no reason shown.
func set_blocked(reason: String) -> void:
	_blocked_reason = reason
	_recompose_tip()


func _recompose_tip() -> void:
	tooltip_text = _base_tip
	if _base_tip.is_empty():
		return
	if not _key_names.is_empty():
		tooltip_text += "\n" + RichTooltip.key("Shortcut: " + " / ".join(_key_names))
	if not _blocked_reason.is_empty():
		tooltip_text += "\n" + RichTooltip.req("Unavailable now: " + _blocked_reason)


## Swaps the drawn glyph for a ShapeTypes polygon (e.g. the Add button morphing to the shape that's
## about to be dropped). Pass -1 to go back to the button's fixed Glyph icon.
func set_shape_glyph(shape_type: int) -> void:
	if _view != null:
		_view.shape_type = shape_type
		_view.queue_redraw()


## Silently resyncs pressed state (e.g. from an Alt+Wheel gesture, not a click) without emitting
## `toggled` — a caller reacting to that signal would otherwise get re-entered right back into
## itself. Repaints the glyph directly since set_pressed_no_signal skips the toggled-driven redraw.
func set_pressed_state(on: bool) -> void:
	set_pressed_no_signal(on)
	if _view != null:
		_view.queue_redraw()


## Picks which arrow direction a `Glyph.MIRROR_SHAPE`/`Glyph.MIRROR_CURVE` button draws -- one
## shared glyph reused for all 4 buttons of either family, parameterized the same way
## `set_shape_glyph` reuses ADD's glyph.
func set_mirror_dir(dir: int) -> void:
	if _view != null:
		_view.mirror_dir = dir
		_view.queue_redraw()


## A trigger button whose popup holds 4 directional actions (Mirror Shape / Copy Curve) shows one
## combined "modifier + compass" keycap instead of `set_keys`' per-combo badges -- there's no single
## shortcut to print, just the one modifier every direction in the family shares (e.g. "Alt", since
## all 4 Copy Curve directions are Alt+arrow). Pass "" to go back to the plain `keys`-driven badges.
func set_dir_mod(mod: String) -> void:
	if _view != null:
		_view.dir_mod = mod
		_view.queue_redraw()


## Draws the glyph's alternate form -- a sticky right-click mode shown on the button itself (Grow's and
## Hull's "also delete").
func set_variant(on: bool) -> void:
	if _view != null:
		_view.variant = on
		_view.queue_redraw()


func is_variant() -> bool:
	return _view != null and _view.variant


## Draw-only child: paints the glyph (upper area) + the name (lower area), tinted by the parent's
## pressed state. Kept as an inner class so the whole button is one file.
class _Glyph extends Control:
	var glyph: int = ToolButton.Glyph.VERTEX
	var label: String = ""
	var keys: PackedStringArray = PackedStringArray()
	var shape_type: int = -1  ## set on the Add button to morph its glyph to the active ShapeTypes shape
	var mirror_dir: int = -1  ## set on a MIRROR_SHAPE/MIRROR_CURVE button to pick which arrow it draws
	var dir_mod: String = ""  ## trigger button's single modifier+compass badge -- see set_dir_mod
	var variant: bool = false  ## the glyph's alternate form -- see set_variant

	func _draw() -> void:
		var parent := get_parent() as Button
		var active := parent != null and parent.button_pressed
		var col := ThemeProvider.COLOR_TEXT_BRIGHT if active else ThemeProvider.COLOR_TEXT
		var c := Vector2(size.x * 0.5, size.y * 0.5 if label.is_empty() else size.y * 0.38)
		var r := 11.0
		match glyph:
			ToolButton.Glyph.ADD:
				# These buttons have no text label (the glyph IS the whole identity) -- drop the icon
				# down into the label's now-empty spot instead of sitting in the upper-middle default
				# position, so it's not crowded up against the keycap badge in the top-right corner.
				var gc := c
				if label.is_empty():
					gc.y = size.y * 0.55
				if shape_type == ShapeTypes.Type.CIRCLE:
					# Circle shares Diamond's unit corners, so the generic polyline branch below would
					# draw an indistinguishable diamond -- draw a true round arc instead.
					draw_arc(gc, r, 0.0, TAU, 24, col, 2.0)
				elif shape_type == ShapeTypes.Type.CAPSULE:
					# Stadium: two straight sides + two semicircle caps, matching
					# ShapeTypes.unit_corners(CAPSULE)'s 1:1 cap-radius:half-length proportions.
					var cap_r := r * 0.5
					var half_len := r * 0.5
					draw_line(gc + Vector2(-half_len, -cap_r), gc + Vector2(half_len, -cap_r), col, 2.0)
					draw_line(gc + Vector2(-half_len, cap_r), gc + Vector2(half_len, cap_r), col, 2.0)
					draw_arc(gc + Vector2(half_len, 0.0), cap_r, -PI * 0.5, PI * 0.5, 16, col, 2.0)
					draw_arc(gc + Vector2(-half_len, 0.0), cap_r, PI * 0.5, PI * 1.5, 16, col, 2.0)
				elif shape_type != -1:
					var pts := PackedVector2Array()
					for u in ShapeTypes.unit_corners(shape_type):
						pts.append(gc + u * r)
					pts.append(pts[0])
					draw_polyline(pts, col, 2.0)
				else:
					draw_rect(Rect2(gc - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), col, false, 2.0)
			ToolButton.Glyph.VERTEX:
				draw_circle(c, 5.0, col)
			ToolButton.Glyph.EDGE:
				var a := c + Vector2(-r, r * 0.8)
				var b := c + Vector2(r, -r * 0.8)
				draw_line(a, b, col, 2.0)
				draw_circle(a, 2.5, col)
				draw_circle(b, 2.5, col)
			ToolButton.Glyph.FACE:
				var tri := PackedVector2Array([
					c + Vector2(0.0, -r),
					c + Vector2(r, r * 0.8),
					c + Vector2(-r, r * 0.8),
				])
				draw_colored_polygon(tri, col)
			ToolButton.Glyph.SHAPE:
				var hexa := PackedVector2Array()
				for i in 6:
					var ang := -PI * 0.5 + float(i) * (PI / 3.0)
					hexa.append(c + Vector2(cos(ang), sin(ang)) * r)
				hexa.append(hexa[0])
				draw_polyline(hexa, col, 2.0)
			ToolButton.Glyph.CURVE:
				# A bowed quadratic curve with a dot at its control point — distinct from EDGE's
				# straight line + two endpoint dots.
				var p0 := c + Vector2(-r, r * 0.6)
				var p2 := c + Vector2(r, r * 0.6)
				var ctrl := c + Vector2(0.0, -r * 0.8)
				var pts := PackedVector2Array()
				var n := 16
				for i in n + 1:
					var t := float(i) / float(n)
					pts.append(p0.lerp(ctrl, t).lerp(ctrl.lerp(p2, t), t))
				draw_polyline(pts, col, 2.0)
				draw_circle(ctrl, 2.5, col)
			ToolButton.Glyph.LAYER:
				# Three stacked offset squares, the standard "layers" icon -- distinct from SHAPE's
				# single hexagon outline.
				for i in 3:
					var off := Vector2(0.0, float(i - 1) * r * 0.45)
					draw_rect(Rect2(c + off - Vector2(r * 0.75, r * 0.32), Vector2(r * 1.5, r * 0.64)), col, false, 2.0)
			ToolButton.Glyph.LINE:
				# An open 3-segment zigzag with a dot at each vertex — distinct from EDGE's single
				# straight segment (2 dots) and CURVE's bowed arc (1 control dot).
				var pts := PackedVector2Array([
					c + Vector2(-r, r * 0.7),
					c + Vector2(-r * 0.35, -r * 0.6),
					c + Vector2(r * 0.35, r * 0.3),
					c + Vector2(r, -r * 0.8),
				])
				draw_polyline(pts, col, 2.0)
				for p in pts:
					draw_circle(p, 2.0, col)
			ToolButton.Glyph.PAINT:
				draw_rect(Rect2(c - Vector2(r, r * 0.5), Vector2(r * 2.0, r)), col, true)
				draw_line(c + Vector2(r, 0.0), c + Vector2(r + 4.0, 0.0), col, 2.0)
			ToolButton.Glyph.GRADIENT:
				# A small swatch with per-vertex colors (GPU-interpolated) so it actually reads as a
				# gradient, not a flat rect like PAINT's — distinct glyph for a distinct tool. Kind
				# (Linear/Radial) is chosen in the GradientPanel now, not by which button/glyph was
				# pressed, so there's only one glyph for the one merged button.
				var rect := Rect2(c - Vector2(r, r * 0.5), Vector2(r * 2.0, r))
				var pts := PackedVector2Array([
					rect.position, Vector2(rect.end.x, rect.position.y),
					rect.end, Vector2(rect.position.x, rect.end.y),
				])
				var fade := Color(col.r, col.g, col.b, 0.15)
				draw_polygon(pts, PackedColorArray([fade, col, col, fade]))
			ToolButton.Glyph.PATTERN:
				# An outlined swatch scattered with small dots -- reads as "a textured fill", distinct
				# from PAINT's flat rect+drip and the GRADIENT glyphs' smooth fades/rings.
				var rect := Rect2(c - Vector2(r, r * 0.5), Vector2(r * 2.0, r))
				draw_rect(rect, col, false, 2.0)
				var speckles := [
					rect.position + Vector2(r * 0.4, r * 0.25), rect.position + Vector2(r * 1.1, r * 0.65),
					rect.position + Vector2(r * 1.6, r * 0.2), rect.position + Vector2(r * 0.7, r * 0.85),
				]
				for s: Vector2 in speckles:
					draw_circle(s, 1.6, col)
			ToolButton.Glyph.REFERENCE:
				draw_rect(Rect2(c - Vector2(r, r * 0.8), Vector2(r * 2.0, r * 1.6)), col, false, 2.0)
				var tri := PackedVector2Array([
					c + Vector2(-r * 0.6, r * 0.6),
					c + Vector2(0.0, -r * 0.2),
					c + Vector2(r * 0.6, r * 0.6),
				])
				draw_colored_polygon(tri, col)
			ToolButton.Glyph.SETTINGS:
				# A cog: ring of short radial teeth around a hollow hub.
				for i in 8:
					var ang := float(i) * (PI / 4.0)
					var dir := Vector2(cos(ang), sin(ang))
					draw_line(c + dir * (r * 0.6), c + dir * r, col, 2.0)
				draw_arc(c, r * 0.55, 0.0, TAU, 24, col, 2.0)
			ToolButton.Glyph.RESIZE:
				# A big frame nesting a small one, joined by a diagonal — reads as "scale the
				# document". The grid toolbar's Fit button (Fit Canvas, .claude/docs/FIT_CANVAS.md)
				# uses this.
				draw_rect(Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), col, false, 2.0)
				draw_rect(Rect2(c - Vector2(r, r), Vector2(r * 0.9, r * 0.9)), col, false, 2.0)
				draw_line(c + Vector2(r * 0.9, r * 0.9), c + Vector2(r, r), col, 2.0)
			ToolButton.Glyph.TILE_GRID:
				# An outer square subdivided into 4 quadrants -- distinct from SHAPE's hexagon
				# outline and RESIZE's nested frames.
				draw_rect(Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), col, false, 2.0)
				draw_line(c + Vector2(-r, 0.0), c + Vector2(r, 0.0), col, 2.0)
				draw_line(c + Vector2(0.0, -r), c + Vector2(0.0, r), col, 2.0)
			ToolButton.Glyph.DECIMAL_GRID:
				# Outer square like TILE_GRID's, but subdivided by two dotted lines instead of a solid
				# crosshair -- reads as "fractional/decimal sub-grid", distinct from TILE_GRID's solid
				# quadrant split.
				draw_rect(Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), col, false, 2.0)
				for t: float in [0.33, 0.66]:
					var gx := c.x - r + r * 2.0 * t
					var gy := -r
					while gy < r:
						draw_line(Vector2(gx, c.y + gy), Vector2(gx, c.y + minf(gy + 2.0, r)), col, 1.5)
						gy += 4.0
			ToolButton.Glyph.FILTER:
				# A funnel: wide open top narrowing to a short stem -- the standard "filter" icon,
				# distinct from every other glyph here (none is a closed downward-tapering shape).
				var funnel_top_l := c + Vector2(-r, -r * 0.75)
				var funnel_top_r := c + Vector2(r, -r * 0.75)
				var funnel_mid_l := c + Vector2(-r * 0.3, r * 0.15)
				var funnel_mid_r := c + Vector2(r * 0.3, r * 0.15)
				var funnel_pts := PackedVector2Array([
					funnel_top_l, funnel_top_r, funnel_mid_r, funnel_mid_l, funnel_top_l,
				])
				draw_polyline(funnel_pts, col, 2.0)
				draw_line(c + Vector2(0.0, r * 0.15), c + Vector2(0.0, r * 0.75), col, 2.0)
			ToolButton.Glyph.PALETTE:
				# A painter's palette: a lopsided blob outline (a circle with one bite taken out
				# for the thumb hole) plus three small paint-dot circles -- reads as "colour",
				# distinct from FILTER's funnel and from PAINT's own glyph (a filled droplet with
				# no dots).
				var blob_pts := PackedVector2Array()
				const BLOB_STEPS := 20
				for i in BLOB_STEPS + 1:
					var t := TAU * float(i) / float(BLOB_STEPS)
					# Pinch the arc between ~200deg-340deg inward to cut the thumb hole.
					var pinch := 1.0
					var deg := rad_to_deg(t)
					if deg > 190.0 and deg < 330.0:
						var span := (deg - 190.0) / 140.0  # 0..1 across the pinch
						pinch = 1.0 - 0.55 * sin(span * PI)
					blob_pts.append(c + Vector2(cos(t), sin(t) * 0.82) * r * pinch)
				draw_polyline(blob_pts, col, 2.0)
				for dot: Vector2 in [Vector2(-0.35, -0.25), Vector2(0.05, -0.4), Vector2(0.4, -0.05)]:
					draw_circle(c + dot * r, r * 0.16, col)
			ToolButton.Glyph.CENTER_VIEW:
				# Four inward-pointing corner brackets (viewfinder motif) + a center dot -- reads
				# as "center/focus on the artwork", distinct from TILE_GRID's closed square+
				# crosshair and RESIZE's nested rectangles (no open corners, no center dot on
				# either of those).
				var arm := r * 0.55
				var corners := [c + Vector2(-r, -r), c + Vector2(r, -r), c + Vector2(r, r), c + Vector2(-r, r)]
				var sx := [1.0, -1.0, -1.0, 1.0]
				var sy := [1.0, 1.0, -1.0, -1.0]
				for i in 4:
					var corner: Vector2 = corners[i]
					draw_line(corner, corner + Vector2(arm * sx[i], 0.0), col, 2.0)
					draw_line(corner, corner + Vector2(0.0, arm * sy[i]), col, 2.0)
				draw_circle(c, 2.0, col)
			ToolButton.Glyph.DUP_SCALE:
				# Outer solid square (the original) with a smaller dashed square sharing its center
				# (the scaled-down duplicate) -- reads as "copy, shrunk", distinct from RESIZE's
				# diagonal-joined nested frames and TILE_GRID's crosshair-subdivided square.
				draw_rect(Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), col, false, 2.0)
				var ir := r * 0.55
				var inner := [c + Vector2(-ir, -ir), c + Vector2(ir, -ir), c + Vector2(ir, ir), c + Vector2(-ir, ir)]
				for i in 4:
					var ia: Vector2 = inner[i]
					var ib: Vector2 = inner[(i + 1) % 4]
					var seg := ib - ia
					var seg_len := seg.length()
					var dir := seg / seg_len
					var t := 0.0
					while t < seg_len:
						draw_line(ia + dir * t, ia + dir * minf(t + 3.0, seg_len), col, 2.0)
						t += 5.0
			ToolButton.Glyph.MIRROR_SHAPE:
				# Dashed axis (perpendicular to the mirror direction, same idiom as MIRROR's) plus a
				# single arrow showing which side wins -- one shared glyph reused for all 4 directions,
				# distinguished only by `mirror_dir`.
				var vertical_axis := mirror_dir == TransformOps.MirrorShapeDir.LEFT_TO_RIGHT or mirror_dir == TransformOps.MirrorShapeDir.RIGHT_TO_LEFT
				if vertical_axis:
					var dash_y := -r
					while dash_y < r:
						draw_line(c + Vector2(0.0, dash_y), c + Vector2(0.0, minf(dash_y + 3.0, r)), col, 2.0)
						dash_y += 5.0
				else:
					var dash_x := -r
					while dash_x < r:
						draw_line(c + Vector2(dash_x, 0.0), c + Vector2(minf(dash_x + 3.0, r), 0.0), col, 2.0)
						dash_x += 5.0
				var arrow_dir := Vector2.RIGHT
				match mirror_dir:
					TransformOps.MirrorShapeDir.LEFT_TO_RIGHT:
						arrow_dir = Vector2.RIGHT
					TransformOps.MirrorShapeDir.RIGHT_TO_LEFT:
						arrow_dir = Vector2.LEFT
					TransformOps.MirrorShapeDir.TOP_TO_BOTTOM:
						arrow_dir = Vector2.DOWN
					TransformOps.MirrorShapeDir.BOTTOM_TO_TOP:
						arrow_dir = Vector2.UP
				var tip := c + arrow_dir * r * 0.9
				var tail := c - arrow_dir * r * 0.3
				draw_line(tail, tip, col, 2.0)
				var side := Vector2(-arrow_dir.y, arrow_dir.x)
				draw_line(tip, tip - arrow_dir * 6.0 + side * 4.0, col, 2.0)
				draw_line(tip, tip - arrow_dir * 6.0 - side * 4.0, col, 2.0)
			ToolButton.Glyph.MIRROR_CURVE:
				# Same dashed-axis idiom as MIRROR_SHAPE, but the arrow itself bows (like CURVE's glyph,
				# with a dot at its control point) instead of staying straight -- reads as "copies the
				# bend", not just "copies the side", distinguishing it from MIRROR_SHAPE's plain arrow.
				var vertical_axis2 := mirror_dir == TransformOps.MirrorShapeDir.LEFT_TO_RIGHT or mirror_dir == TransformOps.MirrorShapeDir.RIGHT_TO_LEFT
				if vertical_axis2:
					var dash_y2 := -r
					while dash_y2 < r:
						draw_line(c + Vector2(0.0, dash_y2), c + Vector2(0.0, minf(dash_y2 + 3.0, r)), col, 2.0)
						dash_y2 += 5.0
				else:
					var dash_x2 := -r
					while dash_x2 < r:
						draw_line(c + Vector2(dash_x2, 0.0), c + Vector2(minf(dash_x2 + 3.0, r), 0.0), col, 2.0)
						dash_x2 += 5.0
				var arrow_dir2 := Vector2.RIGHT
				match mirror_dir:
					TransformOps.MirrorShapeDir.LEFT_TO_RIGHT:
						arrow_dir2 = Vector2.RIGHT
					TransformOps.MirrorShapeDir.RIGHT_TO_LEFT:
						arrow_dir2 = Vector2.LEFT
					TransformOps.MirrorShapeDir.TOP_TO_BOTTOM:
						arrow_dir2 = Vector2.DOWN
					TransformOps.MirrorShapeDir.BOTTOM_TO_TOP:
						arrow_dir2 = Vector2.UP
				var side2 := Vector2(-arrow_dir2.y, arrow_dir2.x)
				var tail2 := c - arrow_dir2 * r * 0.3
				var tip2 := c + arrow_dir2 * r * 0.9
				var ctrl2 := tail2.lerp(tip2, 0.5) + side2 * r * 0.5
				var bow_pts := PackedVector2Array()
				var bn := 10
				for i in bn + 1:
					var t := float(i) / float(bn)
					bow_pts.append(tail2.lerp(ctrl2, t).lerp(ctrl2.lerp(tip2, t), t))
				draw_polyline(bow_pts, col, 2.0)
				draw_circle(ctrl2, 2.0, col)
				var arrow_end_dir := (bow_pts[bn] - bow_pts[bn - 1]).normalized()
				var arrow_side := Vector2(-arrow_end_dir.y, arrow_end_dir.x)
				draw_line(tip2, tip2 - arrow_end_dir * 6.0 + arrow_side * 4.0, col, 2.0)
				draw_line(tip2, tip2 - arrow_end_dir * 6.0 - arrow_side * 4.0, col, 2.0)
			ToolButton.Glyph.MAKE_SHAPE:
				# 3 scattered dots (loose, ungrouped vertices) joined by a dashed triangle outline --
				# reads as "connect these points into a shape", distinct from FACE's solid-filled
				# triangle and VERTEX's single dot.
				var pts3 := [c + Vector2(-r * 0.8, r * 0.6), c + Vector2(r * 0.9, r * 0.3), c + Vector2(0.0, -r)]
				for i in 3:
					var pa: Vector2 = pts3[i]
					var pb: Vector2 = pts3[(i + 1) % 3]
					var seg3 := pb - pa
					var seg3_len := seg3.length()
					var dir3 := seg3 / seg3_len
					var t3 := 0.0
					while t3 < seg3_len:
						draw_line(pa + dir3 * t3, pa + dir3 * minf(t3 + 3.0, seg3_len), col, 2.0)
						t3 += 5.0
				for p3 in pts3:
					draw_circle(p3, 2.5, col)
			ToolButton.Glyph.SELECT_BY_COLOR:
				# Two filled squares of one colour inside a dashed marquee -- "everything painted like
				# this, selected".
				var ss_w := r * 0.6
				draw_rect(Rect2(c + Vector2(-r * 0.7, -ss_w * 0.5), Vector2(ss_w, ss_w)), col)
				draw_rect(Rect2(c + Vector2(r * 0.7 - ss_w, -ss_w * 0.5), Vector2(ss_w, ss_w)), col)
				var ss_box := Rect2(c + Vector2(-r, -r * 0.7), Vector2(r * 2.0, r * 1.4))
				var ss_corners := [ss_box.position, ss_box.position + Vector2(ss_box.size.x, 0.0),
					ss_box.end, ss_box.position + Vector2(0.0, ss_box.size.y)]
				for i in 4:
					var sa: Vector2 = ss_corners[i]
					var sb: Vector2 = ss_corners[(i + 1) % 4]
					var sdir2 := (sb - sa).normalized()
					var slen2 := (sb - sa).length()
					var st2 := 0.0
					while st2 < slen2:
						draw_line(sa + sdir2 * st2, sa + sdir2 * minf(st2 + 3.0, slen2), col, 1.5)
						st2 += 5.0
			ToolButton.Glyph.FOCUS:
				# Two side-by-side frames (before | after) with a dot in each -- "this shape, compared".
				var fw := r * 0.85
				draw_rect(Rect2(c + Vector2(-r, -fw * 0.7), Vector2(fw, fw * 1.4)), col, false, 1.5)
				draw_rect(Rect2(c + Vector2(r - fw, -fw * 0.7), Vector2(fw, fw * 1.4)), col, false, 1.5)
				draw_circle(c + Vector2(-r + fw * 0.5, 0.0), 2.5, col)
				draw_circle(c + Vector2(r - fw * 0.5, 0.0), 2.5, col)
			ToolButton.Glyph.SPLIT:
				# A hollow square (the shape) cut by a dashed diagonal with a filled dot at each end --
				# reads as "these two corners divide the shape in two".
				var sq := PackedVector2Array([
					c + Vector2(-r * 0.8, -r * 0.8), c + Vector2(r * 0.8, -r * 0.8),
					c + Vector2(r * 0.8, r * 0.8), c + Vector2(-r * 0.8, r * 0.8),
				])
				sq.append(sq[0])
				draw_polyline(sq, col, 2.0)
				var sp0 := c + Vector2(-r * 0.8, -r * 0.8)
				var sp1 := c + Vector2(r * 0.8, r * 0.8)
				var sdir := (sp1 - sp0).normalized()
				var slen := (sp1 - sp0).length()
				var st := 0.0
				while st < slen:
					draw_line(sp0 + sdir * st, sp0 + sdir * minf(st + 3.0, slen), col, 2.0)
					st += 5.0
				draw_circle(sp0, 2.5, col)
				draw_circle(sp1, 2.5, col)
			ToolButton.Glyph.MAKE_HOLE:
				# A solid frame -- four bands round an EMPTY middle -- reads as "a shape with a hole in it".
				var mh_t := r * 0.55
				var mh_o := c - Vector2(r, r)
				draw_rect(Rect2(mh_o, Vector2(r * 2.0, mh_t)), col)
				draw_rect(Rect2(mh_o + Vector2(0.0, r * 2.0 - mh_t), Vector2(r * 2.0, mh_t)), col)
				draw_rect(Rect2(mh_o + Vector2(0.0, mh_t), Vector2(mh_t, r * 2.0 - mh_t * 2.0)), col)
				draw_rect(Rect2(mh_o + Vector2(r * 2.0 - mh_t, mh_t), Vector2(mh_t, r * 2.0 - mh_t * 2.0)), col)
			ToolButton.Glyph.RELEASE_HOLE:
				# The inverse: a thin empty frame with the hole's square FILLED -- the hole is a shape again.
				draw_rect(Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), col, false, 1.5)
				draw_rect(Rect2(c - Vector2(r * 0.45, r * 0.45), Vector2(r * 0.9, r * 0.9)), col)
			ToolButton.Glyph.OUTLINE:
				# A thick outer ring + a thin inner ring, sharing one center -- reads as "a shape with a
				# fat painted outline" (an annulus, the actual resolved band shape), distinct from
				# FACE's filled triangle and SHAPE's single-weight hexagon outline.
				draw_rect(Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), col, false, 3.0)
				draw_rect(Rect2(c - Vector2(r * 0.5, r * 0.5), Vector2(r, r)), col, false, 1.0)
			ToolButton.Glyph.SUBTRACT:
				# Two overlapping rounded squares, the overlap knocked OUT of the front one -- reads
				# directly as "front minus back", distinct from HULL's dashed-boundary-around-dots
				# (union) and SPLIT's single-shape-cut-in-two (division).
				var back_rect := Rect2(c + Vector2(-r * 0.85, -r * 0.15), Vector2(r * 1.1, r * 1.1))
				draw_rect(back_rect, col, false, 2.0)
				var front_rect := Rect2(c + Vector2(-r * 0.25, -r * 0.75), Vector2(r * 1.1, r * 1.1))
				var bite := front_rect.intersection(back_rect)
				var front_outer := PackedVector2Array([
					front_rect.position, Vector2(front_rect.position.x + front_rect.size.x, front_rect.position.y),
					front_rect.position + front_rect.size, Vector2(front_rect.position.x, front_rect.position.y + front_rect.size.y),
				])
				front_outer.append(front_outer[0])
				draw_polyline(front_outer, col, 2.0)
				if bite.size.x > 0.0 and bite.size.y > 0.0:
					var bite_outer := PackedVector2Array([
						bite.position, Vector2(bite.position.x + bite.size.x, bite.position.y),
						bite.position + bite.size, Vector2(bite.position.x, bite.position.y + bite.size.y),
					])
					bite_outer.append(bite_outer[0])
					draw_polyline(bite_outer, col, 2.0)
			ToolButton.Glyph.SUBTRACT_Z:
				# 3 squares receding diagonally (paint-order stack), each with its overlap with the ONE
				# in front of it knocked out -- SUBTRACT's front-minus-back bite, chained down the
				# stack -- reads as "every shape trimmed by what's in front of it", distinct from
				# SUBTRACT's single two-square bite and LAYER's plain unclipped stack.
				var zsq := r * 0.95
				var zstep := Vector2(-r * 0.5, r * 0.4)
				var zrects: Array[Rect2] = []
				for zi in 3:
					var zorigin := c + zstep * float(zi) - Vector2(zsq, zsq) * 0.5
					zrects.append(Rect2(zorigin, Vector2(zsq, zsq)))
				for zi in 3:
					var zr: Rect2 = zrects[zi]
					var zouter := PackedVector2Array([
						zr.position, Vector2(zr.position.x + zr.size.x, zr.position.y),
						zr.position + zr.size, Vector2(zr.position.x, zr.position.y + zr.size.y),
					])
					zouter.append(zouter[0])
					draw_polyline(zouter, col, 2.0)
					if zi > 0:
						var zbite: Rect2 = zr.intersection(zrects[zi - 1])
						if zbite.size.x > 0.0 and zbite.size.y > 0.0:
							var zbite_pts := PackedVector2Array([
								zbite.position, Vector2(zbite.position.x + zbite.size.x, zbite.position.y),
								zbite.position + zbite.size, Vector2(zbite.position.x, zbite.position.y + zbite.size.y),
							])
							zbite_pts.append(zbite_pts[0])
							draw_polyline(zbite_pts, col, 1.5)
			ToolButton.Glyph.HULL:
				# 3 small filled dots (separate shapes) wrapped by a dashed triangle -- one boundary
				# enclosing several, the inverse motion of SPLIT's one-shape-cut-in-two glyph right
				# above: SPLIT's dashed line runs THROUGH two points, HULL's dashed line runs AROUND
				# several.
				var dots := PackedVector2Array([
					c + Vector2(-r * 0.75, r * 0.6),
					c + Vector2(r * 0.75, r * 0.6),
					c + Vector2(0.0, -r * 0.8),
				])
				var htri := dots.duplicate()
				htri.append(htri[0])
				for k in 3:
					var hp0 := htri[k]
					var hp1 := htri[k + 1]
					var hdir := (hp1 - hp0).normalized()
					var hlen := (hp1 - hp0).length()
					var ht := 0.0
					while ht < hlen:
						draw_line(hp0 + hdir * ht, hp0 + hdir * minf(ht + 3.0, hlen), col, 2.0)
						ht += 5.0
				# The delete variant hollows the dots -- the originals go away.
				for d in dots:
					if variant:
						draw_arc(d, 2.5, 0.0, TAU, 12, col, 1.5)
					else:
						draw_circle(d, 2.5, col)
			ToolButton.Glyph.BRIDGE:
				# Two outlined blocks with the gap between them filled solid -- one shape joined to
				# another across the space between, where HULL's dashed ring wraps all of them.
				var bw := r * 0.7
				var bh := r * 1.5
				var bgap := r * 0.5
				var bl := Rect2(c + Vector2(-bgap * 0.5 - bw, -bh * 0.5), Vector2(bw, bh))
				var br := Rect2(c + Vector2(bgap * 0.5, -bh * 0.5), Vector2(bw, bh))
				for rect: Rect2 in [bl, br]:
					var bpts := PackedVector2Array([
						rect.position, Vector2(rect.end.x, rect.position.y),
						rect.end, Vector2(rect.position.x, rect.end.y),
					])
					bpts.append(bpts[0])
					draw_polyline(bpts, col, 2.0)
				draw_rect(Rect2(c + Vector2(-bgap * 0.5, -bh * 0.25), Vector2(bgap, bh * 0.5)), col)
			ToolButton.Glyph.GROW:
				# Two squares sharing a side: the left one (the first pick) filled, an arrow running
				# from it into the outlined right one it grows over. The delete variant dashes the right
				# square's outline -- it goes away.
				var gs := r * 1.0
				var gl := Rect2(c + Vector2(-gs, -gs * 0.5), Vector2(gs, gs))
				var gr := Rect2(c + Vector2(0.0, -gs * 0.5), Vector2(gs, gs))
				draw_rect(gl, col)
				var gpts := PackedVector2Array([
					gr.position, Vector2(gr.end.x, gr.position.y), gr.end, Vector2(gr.position.x, gr.end.y),
				])
				gpts.append(gpts[0])
				for k in 4:
					if not variant:
						draw_line(gpts[k], gpts[k + 1], col, 2.0)
						continue
					var gdir := (gpts[k + 1] - gpts[k]).normalized()
					var glen := (gpts[k + 1] - gpts[k]).length()
					var gt := 0.0
					while gt < glen:
						draw_line(gpts[k] + gdir * gt, gpts[k] + gdir * minf(gt + 2.5, glen), col, 2.0)
						gt += 4.5
				var gtail := c + Vector2(gs * 0.15, 0.0)
				var gtip := c + Vector2(gs * 0.75, 0.0)
				draw_line(gtail, gtip, col, 2.0)
				draw_line(gtip, gtip + Vector2(-4.0, -3.5), col, 2.0)
				draw_line(gtip, gtip + Vector2(-4.0, 3.5), col, 2.0)
			ToolButton.Glyph.MIRROR_SHAPE_MENU:
				# A 4-way compass of short arrows (N/E/S/W) -- signals "pick one of 4 directions", the icon
				# for the Mirror Shape trigger button that opens DirectionPickerPopup. Reuses MIRROR_SHAPE's
				# straight-arrow look, just radiating outward instead of a single directional one.
				for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
					var tip := c + d * r * 0.9
					var tail := c + d * r * 0.25
					draw_line(tail, tip, col, 2.0)
					var side := Vector2(-d.y, d.x)
					draw_line(tip, tip - d * 5.0 + side * 3.5, col, 2.0)
					draw_line(tip, tip - d * 5.0 - side * 3.5, col, 2.0)
			ToolButton.Glyph.MIRROR_CURVE_MENU:
				# Same 4-way compass as MIRROR_SHAPE_MENU, but each arrow bows into a pinwheel
				# instead of staying straight -- the same straight-vs-bowed distinction the
				# per-direction MIRROR_SHAPE/MIRROR_CURVE glyphs already use, so the two trigger
				# buttons read as clearly different at a glance, not just a subtle length tweak.
				for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
					var tail := c + d * r * 0.3
					var tip := c + d * r * 0.9
					var side := Vector2(-d.y, d.x)
					var ctrl := tail.lerp(tip, 0.5) + side * r * 0.3
					var bow_pts := PackedVector2Array()
					var bn := 8
					for i in bn + 1:
						var t := float(i) / float(bn)
						bow_pts.append(tail.lerp(ctrl, t).lerp(ctrl.lerp(tip, t), t))
					draw_polyline(bow_pts, col, 2.0)
					var arrow_end_dir := (bow_pts[bn] - bow_pts[bn - 1]).normalized()
					var arrow_side := Vector2(-arrow_end_dir.y, arrow_end_dir.x)
					draw_line(tip, tip - arrow_end_dir * 5.0 + arrow_side * 3.5, col, 2.0)
					draw_line(tip, tip - arrow_end_dir * 5.0 - arrow_side * 3.5, col, 2.0)
				draw_circle(c, 2.5, col)
			ToolButton.Glyph.FLIP:
				# Dashed axis (perpendicular to the flip direction, same idiom as MIRROR_SHAPE's) plus a
				# double-headed arrow spanning both sides of it -- reads as "swap the two sides"
				# (symmetric), distinct from MIRROR_SHAPE's single-headed "which side wins" arrow. One
				# shared glyph reused for both directions inside the 2-button Flip Shape popup,
				# distinguished only by `mirror_dir` (holds a TransformOps.FlipDir value here -- the same
				# plain-int field MIRROR_SHAPE/MIRROR_CURVE already reuse for their own direction enum).
				var flip_vertical_axis := mirror_dir == TransformOps.FlipDir.HORIZONTAL
				if flip_vertical_axis:
					var dash_y := -r
					while dash_y < r:
						draw_line(c + Vector2(0.0, dash_y), c + Vector2(0.0, minf(dash_y + 3.0, r)), col, 2.0)
						dash_y += 5.0
				else:
					var dash_x := -r
					while dash_x < r:
						draw_line(c + Vector2(dash_x, 0.0), c + Vector2(minf(dash_x + 3.0, r), 0.0), col, 2.0)
						dash_x += 5.0
				var flip_dir := Vector2.RIGHT if flip_vertical_axis else Vector2.DOWN
				var flip_side := Vector2(-flip_dir.y, flip_dir.x)
				draw_line(c - flip_dir * r * 0.9, c + flip_dir * r * 0.9, col, 2.0)
				for end_dir: Vector2 in [flip_dir, -flip_dir]:
					var end_tip := c + end_dir * r * 0.9
					draw_line(end_tip, end_tip - end_dir * 6.0 + flip_side * 4.0, col, 2.0)
					draw_line(end_tip, end_tip - end_dir * 6.0 - flip_side * 4.0, col, 2.0)
			ToolButton.Glyph.FLIP_MENU:
				# Two double-headed arrows (horizontal + vertical) crossing at center -- "pick a flip
				# axis" (2 options, not 4 like MIRROR_SHAPE_MENU's compass), each arrowed on BOTH ends
				# to read as "flip" (symmetric) rather than MIRROR_SHAPE_MENU's single-headed "which
				# side wins" arrows. Icon for the Flip Shape trigger button that opens
				# DirectionPickerPopup.
				for d: Vector2 in [Vector2.RIGHT, Vector2.DOWN]:
					var side := Vector2(-d.y, d.x)
					draw_line(c - d * r * 0.9, c + d * r * 0.9, col, 2.0)
					for end_dir: Vector2 in [d, -d]:
						var end_tip := c + end_dir * r * 0.9
						draw_line(end_tip, end_tip - end_dir * 5.0 + side * 3.5, col, 2.0)
						draw_line(end_tip, end_tip - end_dir * 5.0 - side * 3.5, col, 2.0)
		var font := get_theme_default_font()
		if font != null:
			var fs := 12
			draw_string(font, Vector2(0.0, size.y - 8.0), label,
				HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, col)
			_draw_keycaps(font)

	## Small shortcut badge(s) stacked in the top-right corner, so each tool's key is visible without
	## hovering for the tooltip (Paint shows both G and GG). A directional-family trigger button
	## (dir_mod set) draws one combined "modifier + compass" badge instead -- there's no single combo
	## to print, just the modifier every direction shares.
	func _draw_keycaps(font: Font) -> void:
		var fs := 9
		var y := 3.0
		if not dir_mod.is_empty():
			var tw := font.get_string_size(dir_mod, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var icon_w := 11.0
			var h := 12.0
			var w := tw + icon_w + 8.0
			var x := size.x - w - 3.0
			draw_rect(Rect2(x, y, w, h), ThemeProvider.COLOR_KEYCAP_BG, true)
			draw_string(font, Vector2(x + 3.0, y + h - 3.0), dir_mod,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ThemeProvider.COLOR_KEYCAP_TEXT)
			var icon_c := Vector2(x + 3.0 + tw + 3.0 + icon_w * 0.5, y + h * 0.5)
			_draw_mini_compass(icon_c, ThemeProvider.COLOR_KEYCAP_TEXT)
			return
		for k in keys:
			var tw := font.get_string_size(k, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var w := tw + 6.0
			var h := 12.0
			var x := size.x - w - 3.0
			draw_rect(Rect2(x, y, w, h), ThemeProvider.COLOR_KEYCAP_BG, true)
			draw_string(font, Vector2(x + 3.0, y + h - 3.0), k,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ThemeProvider.COLOR_KEYCAP_TEXT)
			y += h + 2.0

	## Tiny 4-way compass (N/E/S/W arrows) drawn inside a keycap badge -- same idiom as the
	## MIRROR_SHAPE_MENU/MIRROR_CURVE_MENU glyphs above, just small enough to sit next to the
	## modifier text.
	func _draw_mini_compass(c: Vector2, col: Color) -> void:
		var r := 4.5
		for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			var tip := c + d * r
			var tail := c + d * 1.0
			draw_line(tail, tip, col, 1.0)
			var side := Vector2(-d.y, d.x)
			draw_line(tip, tip - d * 1.8 + side * 1.3, col, 1.0)
			draw_line(tip, tip - d * 1.8 - side * 1.3, col, 1.0)
