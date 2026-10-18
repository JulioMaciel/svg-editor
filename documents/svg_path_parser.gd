class_name SvgPathParser
extends RefCounted
## Parses an SVG path `d` string into SvgSubpaths. Every curve command is reduced to CUBIC on the
## way in -- Q/T are degree-elevated, A is split into <=90-degree cubic arcs -- so the editor only
## ever has one curve kind to drag and SvgSubpath needs only one handle pair per anchor.
##
## Supports the full command set: M/L/H/V/C/S/Q/T/A/Z in both absolute (uppercase) and relative
## (lowercase) forms, implicit command repetition (a command's arguments may repeat without
## restating the letter), and the implicit-lineto rule (extra coordinate pairs after an M are L, or
## l after an m). Number scanning follows the SVG grammar rather than String.to_float: a sign or a
## second decimal point terminates the previous number, so the packed forms real exporters emit
## ("M0 0L1-2.5.5.5", "1e-3") parse correctly.
##
## Deliberately tolerant: this eats artwork pasted from arbitrary tools, so a malformed or truncated
## `d` returns everything parsed up to the bad token instead of failing the whole import.
##
## The scanners write their result into `_num`/`_pt` and return a bool rather than returning a
## nullable value, so no local here ever has to be typed Variant (see CLAUDE.md "GDScript Typing").
## Callers copy `_pt` into a local immediately, since the next read overwrites it.

## Arcs are split so no cubic spans more than this, where the 4/3*tan(dt/4) approximation stays
## within ~1e-4 of a true circular arc.
const MAX_ARC_SEGMENT_RAD := PI / 2.0

var _s: String = ""
var _i: int = 0
var _len: int = 0
var _out: Array[SvgSubpath] = []
var _cur_sp: SvgSubpath = null
var _cur := Vector2.ZERO       # current point
var _start := Vector2.ZERO     # current subpath's initial point, where Z returns to
var _last_cubic_ctrl := Vector2.ZERO  # absolute 2nd control of the previous C/S, for S reflection
var _last_quad_ctrl := Vector2.ZERO   # absolute control of the previous Q/T, for T reflection
var _last_cmd: String = ""
var _num: float = 0.0          # out-param of _read_number
var _pt := Vector2.ZERO        # out-param of _read_point


## The subpaths `d` describes, in document order. Empty for an empty or unparsable string.
static func parse(d: String) -> Array[SvgSubpath]:
	var p := SvgPathParser.new()
	return p._run(d)


func _run(d: String) -> Array[SvgSubpath]:
	_s = d
	_i = 0
	_len = d.length()
	_out = []
	_cur_sp = null
	_cur = Vector2.ZERO
	_start = Vector2.ZERO
	_last_cmd = ""
	while true:
		_skip_separators()
		if _i >= _len:
			break
		var c := _s[_i]
		if not _is_command(c):
			break  # a token with no command in front of it -- nothing sane to do with the rest
		_i += 1
		if not _run_command(c):
			break
	_finish_subpath()
	return _out


## Runs one command letter plus every implicit repetition of its argument list. Returns false when
## the arguments ran out mid-command, which aborts the whole parse.
func _run_command(c: String) -> bool:
	var upper := c.to_upper()
	if upper == "Z":
		_close_subpath()
		_last_cmd = "Z"
		return true
	var rel := c != upper
	var first := true
	while true:
		if not first and not _peek_is_number():
			return true
		if not _run_one(upper, rel):
			return false
		if first and upper == "M":
			upper = "L"  # extra coordinate pairs after an M are an implicit lineto, per the spec
		first = false
	return true  # unreachable: the loop above only exits by returning. GDScript does not treat
	# `while true:` as non-terminating, so without this the function fails to compile.


func _run_one(upper: String, rel: bool) -> bool:
	match upper:
		"M":
			if not _read_point(rel):
				return false
			_finish_subpath()
			_cur = _pt
			_start = _pt
			_begin_subpath()
			_last_cmd = "M"
			return true
		"L":
			if not _read_point(rel):
				return false
			_line_to(_pt)
			_last_cmd = "L"
			return true
		"H":
			if not _read_number():
				return false
			_line_to(Vector2(_num + (_cur.x if rel else 0.0), _cur.y))
			_last_cmd = "H"
			return true
		"V":
			if not _read_number():
				return false
			_line_to(Vector2(_cur.x, _num + (_cur.y if rel else 0.0)))
			_last_cmd = "V"
			return true
		"C":
			if not _read_point(rel):
				return false
			var c0 := _pt
			if not _read_point(rel):
				return false
			var c1 := _pt
			if not _read_point(rel):
				return false
			_curve_to(c0, c1, _pt)
			_last_cubic_ctrl = c1
			_last_cmd = "C"
			return true
		"S":
			if not _read_point(rel):
				return false
			var sc1 := _pt
			if not _read_point(rel):
				return false
			# The first control mirrors the previous curve's last control about the current point --
			# but only when the previous command actually WAS a cubic; otherwise it coincides with
			# the current point (SVG 1.1 8.3.6).
			var sc0 := _cur
			if _last_cmd == "C" or _last_cmd == "S":
				sc0 = 2.0 * _cur - _last_cubic_ctrl
			_curve_to(sc0, sc1, _pt)
			_last_cubic_ctrl = sc1
			_last_cmd = "S"
			return true
		"Q":
			if not _read_point(rel):
				return false
			var qc := _pt
			if not _read_point(rel):
				return false
			_quad_to(qc, _pt)
			_last_cmd = "Q"
			return true
		"T":
			if not _read_point(rel):
				return false
			var tc := _cur
			if _last_cmd == "Q" or _last_cmd == "T":
				tc = 2.0 * _cur - _last_quad_ctrl
			_quad_to(tc, _pt)
			_last_cmd = "T"
			return true
		"A":
			if not _read_number():
				return false
			var rx := absf(_num)
			if not _read_number():
				return false
			var ry := absf(_num)
			if not _read_number():
				return false
			var rot := deg_to_rad(_num)
			var large := _read_flag()
			if large == -1:
				return false
			var sweep := _read_flag()
			if sweep == -1:
				return false
			if not _read_point(rel):
				return false
			_arc_to(rx, ry, rot, large == 1, sweep == 1, _pt)
			_last_cmd = "A"
			return true
		_:
			return false
	return false  # unreachable: every match branch returns, but GDScript does not treat a `match`
	# with a wildcard as exhaustive for return-path analysis.


# --- geometry emission ---------------------------------------------------------------------------

func _begin_subpath() -> void:
	_cur_sp = SvgSubpath.new()
	_cur_sp.add_anchor(_cur)


## Drops a subpath that never got a second anchor -- a lone "M" with nothing after it draws nothing,
## and keeping it would leave an invisible zero-area node in the tree.
func _finish_subpath() -> void:
	if _cur_sp != null and _cur_sp.size() >= 2:
		_out.append(_cur_sp)
	_cur_sp = null


func _line_to(p: Vector2) -> void:
	if _cur_sp == null:
		_start = _cur
		_begin_subpath()
	_cur_sp.add_anchor(p)
	_cur = p


## Appends one cubic. The outgoing handle belongs to the anchor we are leaving and the incoming one
## to the anchor we are landing on -- both stored relative to their own anchor, per SvgSubpath.
func _curve_to(c0: Vector2, c1: Vector2, p: Vector2) -> void:
	if _cur_sp == null:
		_start = _cur
		_begin_subpath()
	var last := _cur_sp.size() - 1
	_cur_sp.out_handles[last] = c0 - _cur_sp.anchors[last]
	_cur_sp.add_anchor(p, c1 - p)
	_cur = p


## Degree-elevates a quadratic to the cubic the model stores: each cubic control sits two thirds of
## the way from its own endpoint towards the quadratic's single control.
func _quad_to(c: Vector2, p: Vector2) -> void:
	var c0 := _cur + (2.0 / 3.0) * (c - _cur)
	var c1 := p + (2.0 / 3.0) * (c - p)
	_last_quad_ctrl = c
	_curve_to(c0, c1, p)
	_last_cubic_ctrl = c1


func _close_subpath() -> void:
	if _cur_sp == null:
		return
	_cur_sp.closed = true
	# "M0 0 L4 0 L4 4 L0 4 L0 0 Z" ends on its own start point; without this the closed subpath would
	# carry a duplicate anchor and a zero-length wrap segment. Carry the duplicate's incoming handle
	# onto the anchor it duplicates, so a curve landing back on the start keeps its bow.
	var n := _cur_sp.size()
	if n > 2 and _cur_sp.anchors[n - 1].is_equal_approx(_cur_sp.anchors[0]):
		_cur_sp.in_handles[0] = _cur_sp.in_handles[n - 1]
		_cur_sp.remove_anchor(n - 1)
	_finish_subpath()
	# A command following Z starts a fresh subpath at the closed one's start point.
	_cur = _start


# --- arc conversion ------------------------------------------------------------------------------

## Endpoint-parameterized elliptical arc (SVG 1.1 F.6.5) split into cubics. Degenerate cases fall
## back to the spec's own rules: coincident endpoints omit the segment entirely, a zero radius
## draws a straight line.
func _arc_to(rx: float, ry: float, phi: float, large: bool, sweep: bool, p1: Vector2) -> void:
	var p0 := _cur
	if p0.is_equal_approx(p1):
		return
	if is_zero_approx(rx) or is_zero_approx(ry):
		_line_to(p1)
		return

	var cos_phi := cos(phi)
	var sin_phi := sin(phi)
	var dx := (p0.x - p1.x) * 0.5
	var dy := (p0.y - p1.y) * 0.5
	var x1 := cos_phi * dx + sin_phi * dy
	var y1 := -sin_phi * dx + cos_phi * dy

	# F.6.6: scale up radii too small to span the endpoints.
	var lambda := (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
	if lambda > 1.0:
		var s := sqrt(lambda)
		rx *= s
		ry *= s

	var denom := rx * rx * y1 * y1 + ry * ry * x1 * x1
	var factor := 0.0
	if denom > 0.0:
		factor = sqrt(maxf((rx * rx * ry * ry - denom) / denom, 0.0))
	if large == sweep:
		factor = -factor
	var cx1 := factor * rx * y1 / ry
	var cy1 := -factor * ry * x1 / rx
	var center := Vector2(
		cos_phi * cx1 - sin_phi * cy1 + (p0.x + p1.x) * 0.5,
		sin_phi * cx1 + cos_phi * cy1 + (p0.y + p1.y) * 0.5)

	var theta0 := atan2((y1 - cy1) / ry, (x1 - cx1) / rx)
	var theta1 := atan2((-y1 - cy1) / ry, (-x1 - cx1) / rx)
	var sweep_angle := theta1 - theta0
	if sweep and sweep_angle < 0.0:
		sweep_angle += TAU
	elif not sweep and sweep_angle > 0.0:
		sweep_angle -= TAU

	var segments := maxi(1, int(ceil(absf(sweep_angle) / MAX_ARC_SEGMENT_RAD)))
	var delta := sweep_angle / float(segments)
	# 4/3 * tan(dt/4) is the control-point distance that makes a cubic match a circular arc at its
	# endpoints and midpoint -- the standard approximation, exact enough below 90 degrees.
	var k := 4.0 / 3.0 * tan(delta * 0.25)
	var t := theta0
	for i in segments:
		var t_next := t + delta
		var pa := _ellipse_point(center, rx, ry, cos_phi, sin_phi, t)
		var pb := _ellipse_point(center, rx, ry, cos_phi, sin_phi, t_next)
		var da := _ellipse_derivative(rx, ry, cos_phi, sin_phi, t)
		var db := _ellipse_derivative(rx, ry, cos_phi, sin_phi, t_next)
		# The final segment must land exactly on the commanded endpoint rather than on the
		# reconstructed ellipse point -- rounding in the centre parameterization would otherwise
		# leave a sub-pixel gap, which shows up as a subpath that will not close.
		var landing := p1 if i == segments - 1 else pb
		_curve_to(pa + k * da, landing - k * db, landing)
		t = t_next
	_last_cubic_ctrl = _cur


static func _ellipse_point(c: Vector2, rx: float, ry: float, cos_phi: float, sin_phi: float,
		t: float) -> Vector2:
	var ct := cos(t)
	var st := sin(t)
	return Vector2(c.x + rx * ct * cos_phi - ry * st * sin_phi,
		c.y + rx * ct * sin_phi + ry * st * cos_phi)


static func _ellipse_derivative(rx: float, ry: float, cos_phi: float, sin_phi: float,
		t: float) -> Vector2:
	var ct := cos(t)
	var st := sin(t)
	return Vector2(-rx * st * cos_phi - ry * ct * sin_phi,
		-rx * st * sin_phi + ry * ct * cos_phi)


# --- scanning ------------------------------------------------------------------------------------

static func _is_command(c: String) -> bool:
	return "MmLlHhVvCcSsQqTtAaZz".contains(c)


static func _is_digit(c: String) -> bool:
	return c >= "0" and c <= "9"


func _skip_separators() -> void:
	while _i < _len:
		var c := _s[_i]
		if c == " " or c == "," or c == "\t" or c == "\n" or c == "\r" or c == "\f":
			_i += 1
		else:
			return


## True when the next non-separator character could begin a number -- how implicit repetition is
## detected (an argument list repeats until something that is not a number turns up).
func _peek_is_number() -> bool:
	_skip_separators()
	if _i >= _len:
		return false
	var c := _s[_i]
	return _is_digit(c) or c == "-" or c == "+" or c == "."


## Reads the next number into `_num`. Returns false (leaving `_i` where it was) when there is not
## one, which is what ends an implicit repetition and what aborts a truncated command.
func _read_number() -> bool:
	_skip_separators()
	var start := _i
	if _i < _len and (_s[_i] == "-" or _s[_i] == "+"):
		_i += 1
	var digits := false
	while _i < _len and _is_digit(_s[_i]):
		_i += 1
		digits = true
	if _i < _len and _s[_i] == ".":
		_i += 1
		while _i < _len and _is_digit(_s[_i]):
			_i += 1
			digits = true
	if not digits:
		_i = start
		return false
	# An exponent counts only when digits actually follow it; otherwise the "e" belongs to whatever
	# comes next and consuming it would corrupt the rest of the string.
	if _i < _len and (_s[_i] == "e" or _s[_i] == "E"):
		var save := _i
		_i += 1
		if _i < _len and (_s[_i] == "-" or _s[_i] == "+"):
			_i += 1
		if _i < _len and _is_digit(_s[_i]):
			while _i < _len and _is_digit(_s[_i]):
				_i += 1
		else:
			_i = save
	_num = _s.substr(start, _i - start).to_float()
	return is_finite(_num)  # "1e999" is INF: a failed number ends the path rather than feeding INF to the geometry


## Reads a coordinate pair into `_pt`, resolving a relative one against the current point.
func _read_point(rel: bool) -> bool:
	var save := _i
	if not _read_number():
		return false
	var x := _num
	if not _read_number():
		_i = save
		return false
	_pt = Vector2(x, _num)
	if rel:
		_pt += _cur
	return true


## An arc flag is a single "0" or "1" and may be packed straight against the next number
## ("a1 1 0 011 1" is valid), so it must NOT go through _read_number. Returns 0/1, or -1 for absent.
func _read_flag() -> int:
	_skip_separators()
	if _i >= _len:
		return -1
	var c := _s[_i]
	if c == "0":
		_i += 1
		return 0
	if c == "1":
		_i += 1
		return 1
	return -1
