class_name OutlineStyle
extends RefCounted
## One named outline TEMPLATE: a stable int id, display name, stroke color, width (grid-cell units —
## see EdgeData.width), an optional hand-drawn "sketchy" look (roughness/bowing/passes — see
## SketchStroke), an optional dash pattern, cap/join (see StrokeRibbon), and an optional double/
## multi-line repeat. A template is a starting point, never a live link — "Set Outline" (see
## TopologyOps.apply_outline_style) one-shot-copies a template's fields onto a shape's edges;
## editing the template afterward never touches those edges, and editing an applied shape's outline
## never touches the template. A style whose `color` matches a registered TextureLibrary marker
## color renders/exports as a textured ribbon instead of a flat stroke — see CanvasView/SvgExporter,
## no separate "is textured" field needed here (mirrors how a face's fill becomes texturized purely
## by color match). Plain data + JSON.

var id: int
var name: String
var color: Color
var width: float  # grid-cell units, same convention as EdgeData.width
var roughness: float = 0.0  # 0 = solid line; >0 = hand-drawn jitter amount, in grid cells
var bowing: float = 0.0  # perpendicular bend across the whole edge, in grid cells
var sketch_passes: int = 1  # >1 redraws the stroke with a diverging seed for a doubled sketchy look
var dash_length: float = 0.0  # px, same unit as width; 0 (with dash_gap) = solid
var dash_gap: float = 0.0  # px
var cap: int = StrokeRibbon.Cap.ROUND
var join: int = StrokeRibbon.Join.ROUND
var line_count: int = 1  # >1 = double/triple parallel stroke
var line_gap: float = 0.0  # px between parallel centerlines
var gradient_stops: Array[FaceGradient.Stop] = []  # empty = flat `color` (the default); >=2 stops = a linear stroke gradient, applied per-edge with its own perpendicular axis -- see EdgeData.gradient_axis / CLAUDE.md's edge-gradient standing decision
var gradient_tip_fade: bool = false  # Butt-cap-only (ignored by apply_outline_style unless cap == StrokeRibbon.Cap.BUTT) -- see EdgeGradient.tip_fade


func _init(p_id: int = 0, p_name: String = "", p_color: Color = Color.WHITE, p_width: float = 0.1,
		p_roughness: float = 0.0, p_bowing: float = 0.0, p_sketch_passes: int = 1,
		p_dash_length: float = 0.0, p_dash_gap: float = 0.0, p_cap: int = StrokeRibbon.Cap.ROUND,
		p_join: int = StrokeRibbon.Join.ROUND, p_line_count: int = 1, p_line_gap: float = 0.0) -> void:
	id = p_id
	name = p_name
	color = p_color
	width = p_width
	roughness = p_roughness
	bowing = p_bowing
	sketch_passes = p_sketch_passes
	dash_length = p_dash_length
	dash_gap = p_dash_gap
	cap = p_cap
	join = p_join
	line_count = p_line_count
	line_gap = p_line_gap


func is_sketchy() -> bool:
	return roughness > 0.0 or bowing > 0.0


func is_dashed() -> bool:
	return dash_length > 0.0 and dash_gap > 0.0


func is_multi_line() -> bool:
	return line_count > 1


func to_json() -> Dictionary:
	var d := {"id": id, "name": name, "color": color.to_html(true), "width": width}
	if roughness != 0.0:
		d["roughness"] = roughness
	if bowing != 0.0:
		d["bowing"] = bowing
	if sketch_passes != 1:
		d["sketch_passes"] = sketch_passes
	if dash_length != 0.0 or dash_gap != 0.0:
		d["dash_length"] = dash_length
		d["dash_gap"] = dash_gap
	if cap != StrokeRibbon.Cap.ROUND:
		d["cap"] = cap
	if join != StrokeRibbon.Join.ROUND:
		d["join"] = join
	if line_count != 1:
		d["line_count"] = line_count
	if line_gap != 0.0:
		d["line_gap"] = line_gap
	if not gradient_stops.is_empty():
		d["gradient_stops"] = gradient_stops.map(func(s: FaceGradient.Stop) -> Dictionary: return s.to_json())
	if gradient_tip_fade:
		d["gradient_tip_fade"] = true
	return d


static func from_json(d: Dictionary) -> OutlineStyle:
	var s := OutlineStyle.new(
		int(d.get("id", 0)),
		String(d.get("name", "")),
		Color.html(String(d.get("color", "ffffffff"))),
		float(d.get("width", 0.1)),
		float(d.get("roughness", 0.0)),
		float(d.get("bowing", 0.0)),
		int(d.get("sketch_passes", 1)),
		float(d.get("dash_length", 0.0)),
		float(d.get("dash_gap", 0.0)),
		int(d.get("cap", StrokeRibbon.Cap.ROUND)),
		int(d.get("join", StrokeRibbon.Join.ROUND)),
		int(d.get("line_count", 1)),
		float(d.get("line_gap", 0.0)))
	var stops: Array[FaceGradient.Stop] = []
	for item: Dictionary in d.get("gradient_stops", []) as Array:
		stops.append(FaceGradient.Stop.from_json(item))
	s.gradient_stops = stops
	s.gradient_tip_fade = bool(d.get("gradient_tip_fade", false))
	return s
