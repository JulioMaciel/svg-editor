class_name LineToolController
extends Node
## Owns the middle-click single-segment / shift+click whole-line raw-stroke editors for standalone
## lines, AND (since the outline redesign) the whole-shape outline editor for a FACE's boundary
## edges -- its OWN ColorEditPopup instance, opened only in edit_segment mode, so the shell's shared
## popup doesn't demux this alongside recolor/gradient-stop edits. No library involved -- editing
## here never touches a named OutlineStyle template, only the target edges' own literal fields. See
## CLAUDE.md "Line groups" and "Outline styles". This is also the ONLY place a stroke gradient gets
## authored for an already-placed line/shape (via the popup's own embedded Gradient section, see
## CLAUDE.md's edge-gradient standing decision) -- there is no separate gradient tool or Paint-column
## path for edges.

var _ctx: ToolContext
var _popup: ColorEditPopup
var _session: RawStrokeEditSession
var _live: Dictionary = {}  # the field values the popup's granular preview signals accumulate into


## Wires the controller's own popup (parented under `popup_host`). Call once ctx carries the doc.
func setup(ctx: ToolContext, popup_host: Node) -> void:
	_ctx = ctx
	_session = RawStrokeEditSession.new(ctx)
	_popup = ColorEditPopup.new()
	popup_host.add_child(_popup)
	_popup.color_previewed.connect(_on_color_preview)
	_popup.width_previewed.connect(_on_width_preview)
	_popup.sketch_previewed.connect(_on_sketch_preview)
	_popup.cap_previewed.connect(_on_cap_preview)
	_popup.join_previewed.connect(_on_join_preview)
	_popup.dash_previewed.connect(_on_dash_preview)
	_popup.lines_previewed.connect(_on_lines_preview)
	_popup.gradient_previewed.connect(_on_gradient_preview)
	_popup.gradient_tip_fade_previewed.connect(_on_gradient_tip_fade_preview)
	_popup.segment_committed.connect(_on_committed)
	_popup.segment_cancelled.connect(_on_cancelled)


## Middle-click on one standalone-line edge, no linked outline style -- edits just that segment.
func open_segment_editor(edge_id: int, at: Vector2) -> void:
	_open([edge_id], at)


## Shift+click on a standalone line -- edits every segment in its whole connected chain at once.
func open_whole_line_editor(edge_ids: Array[int], at: Vector2) -> void:
	_open(edge_ids, at)


func _open(edge_ids: Array[int], at: Vector2) -> void:
	if not _session.begin(edge_ids):
		return
	_live = _session.seed_values()
	_popup.edit_segment(_live["stroke"], float(_live["width"]), _live["roughness"], _live["bowing"],
		int(_live["sketch_passes"]), _live["dash_length"], _live["dash_gap"], int(_live["cap"]),
		int(_live["join"]), int(_live["line_count"]), _live["line_gap"], _live["gradient_stops"],
		bool(_live["gradient_tip_fade"]), at)


func _on_color_preview(c: Color) -> void:
	_live["stroke"] = c
	_session.preview(_live)


func _on_width_preview(w: float) -> void:
	_live["width"] = w
	_session.preview(_live)


func _on_sketch_preview(roughness: float, bowing: float, passes: int) -> void:
	_live["roughness"] = roughness
	_live["bowing"] = bowing
	_live["sketch_passes"] = passes
	_session.preview(_live)


func _on_cap_preview(cap: int) -> void:
	_live["cap"] = cap
	_session.preview(_live)


func _on_join_preview(join: int) -> void:
	_live["join"] = join
	_session.preview(_live)


func _on_dash_preview(dash_length: float, dash_gap: float) -> void:
	_live["dash_length"] = dash_length
	_live["dash_gap"] = dash_gap
	_session.preview(_live)


func _on_lines_preview(line_count: int, line_gap: float) -> void:
	_live["line_count"] = line_count
	_live["line_gap"] = line_gap
	_session.preview(_live)


func _on_gradient_preview(stops: Array[FaceGradient.Stop]) -> void:
	_live["gradient_stops"] = stops
	_session.preview(_live)


func _on_gradient_tip_fade_preview(on: bool) -> void:
	_live["gradient_tip_fade"] = on
	_session.preview(_live)


func _on_committed(c: Color, w: float, roughness: float, bowing: float, passes: int, dash_length: float,
		dash_gap: float, cap: int, join: int, line_count: int, line_gap: float,
		gradient_stops: Array[FaceGradient.Stop], gradient_tip_fade: bool) -> void:
	_session.commit({"stroke": c, "width": w, "roughness": roughness, "bowing": bowing,
		"sketch_passes": passes, "dash_length": dash_length, "dash_gap": dash_gap, "cap": cap,
		"join": join, "line_count": line_count, "line_gap": line_gap, "gradient_stops": gradient_stops,
		"gradient_tip_fade": gradient_tip_fade})


func _on_cancelled() -> void:
	_session.cancel()
