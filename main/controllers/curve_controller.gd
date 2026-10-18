class_name CurveController
extends Node
## The handle-and-curve options strips of the Context dock (.claude/docs/CURVES.md): the Curve-mode kind picker with Match /
## Copy / Paste, the Gradient tool's Snap Handle Angle checkbox, the Dup Scale Decimal Grid checkbox and the chain-select /
## handle-angle gauges -- plus the ctx snap prefs they drive. Reads the document / selection through `ToolContext`; the shell
## calls `sync_kind_panel` on selection / model changes and `refresh_strips` from `_refresh_tool_ui`.

var tools: ToolController  ## set by the shell's `_setup_tools` (the controller is created after the UI)

var _ctx: ToolContext
var _chain_angle_panel: ChainSelectAnglePanel  # the dock's right end: chain-select gauge (Edge/Curve mode) + handle-angle gauge (Gradient tool / Curve mode)
var _dup_scale_panel: DupScalePanel
var _curve_kind_panel: CurveKindPanel
var _gradient_snap_panel: GradientSnapPanel
var _curve_clipboard := CurveClipboard.new()  # session-scoped, never persisted nor per-document (a buffered bow is frame-relative)
var _curve_match_selection: Array[int] = []  # the edge selection `_curve_match_index` counts against
var _curve_match_index: int = 0  # which CurveMatch.sources() candidate the next Match Vertices click applies


func attach_ui(dock: ContextDock, ctx: ToolContext) -> void:
	_ctx = ctx
	_ctx.gradient_angle_snap = Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_GRADIENT_ANGLE_SNAP, SettingsKeys.DEFAULT_VIEW_GRADIENT_ANGLE_SNAP)
	_ctx.curve_angle_snap = Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_CURVE_ANGLE_SNAP, SettingsKeys.DEFAULT_CURVE_ANGLE_SNAP)
	_ctx.curve_handle_decimal_grid = Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_CURVE_HANDLE_DECIMAL_GRID, SettingsKeys.DEFAULT_CURVE_HANDLE_DECIMAL_GRID)
	var handle_angle_snap_deg := Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_HANDLE_ANGLE_SNAP_DEG, SettingsKeys.DEFAULT_HANDLE_ANGLE_SNAP_DEG)
	_ctx.handle_angle_snap_deg = float(handle_angle_snap_deg)

	var chain_select_angle_deg := Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CHAIN_SELECT_ANGLE_DEG, SettingsKeys.DEFAULT_CHAIN_SELECT_ANGLE_DEG)
	_ctx.chain_select_angle_deg = float(chain_select_angle_deg)
	_chain_angle_panel = ChainSelectAnglePanel.new()
	_chain_angle_panel.set_angle(chain_select_angle_deg)
	_chain_angle_panel.set_handle_angle_snap_deg(handle_angle_snap_deg)
	_chain_angle_panel.angle_changed.connect(_on_chain_select_angle_changed)
	_chain_angle_panel.handle_angle_snap_deg_changed.connect(_on_handle_angle_snap_deg_changed)
	_chain_angle_panel.visible = false  # see `refresh_strips`

	_dup_scale_panel = DupScalePanel.new()
	_dup_scale_panel.decimal_grid_toggled.connect(_on_dup_scale_decimal_grid_toggled)
	_dup_scale_panel.visible = false
	dock.add_strip(_dup_scale_panel)

	_ctx.curve_default_kind = Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CURVE_DEFAULT_KIND, SettingsKeys.DEFAULT_CURVE_DEFAULT_KIND)
	_curve_kind_panel = CurveKindPanel.new()
	_curve_kind_panel.set_kind(_ctx.curve_default_kind)
	_curve_kind_panel.set_angle_snap(_ctx.curve_angle_snap)
	_curve_kind_panel.kind_picked.connect(_on_curve_kind_picked)
	_curve_kind_panel.mirror_ends_requested.connect(_on_curve_mirror_ends_requested)
	_curve_kind_panel.match_vertices_requested.connect(_on_curve_match_requested)
	_curve_kind_panel.copy_curve_requested.connect(_on_curve_copy_requested)
	_curve_kind_panel.paste_curve_requested.connect(_on_curve_paste_requested)
	_curve_kind_panel.angle_snap_toggled.connect(_on_curve_angle_snap_toggled)
	_curve_kind_panel.handle_grid_toggled.connect(_on_curve_handle_grid_toggled)
	_curve_kind_panel.set_handle_grid(_ctx.curve_handle_decimal_grid)
	_curve_kind_panel.visible = false
	dock.add_strip(_curve_kind_panel)

	_gradient_snap_panel = GradientSnapPanel.new()
	_gradient_snap_panel.set_angle_snap(_ctx.gradient_angle_snap)
	_gradient_snap_panel.angle_snap_toggled.connect(_on_gradient_angle_snap_toggled)
	_gradient_snap_panel.visible = false
	dock.add_strip(_gradient_snap_panel)
	# The angle pickers hug the dock's right end, so they are adopted last (strips sit in adoption order).
	dock.add_strip(_chain_angle_panel)


## Which strips show for the active tool / mode (from `_refresh_tool_ui`); `chain_row` is `_op_scope.edge_curve_mode()`.
func refresh_strips(chain_row: bool) -> void:
	var curve_mode_active := tools.active_id() == ToolController.Id.EDIT and tools.edit_mode() == EditTool.Mode.CURVE
	var gradient_tool_active := tools.active_id() == ToolController.Id.GRADIENT
	# The chain row means something only where a double-click chain-select exists (Edge / Curve mode); the handle row only
	# where a Snap Handle Angle checkbox exists to drive it (Gradient tool / Curve mode). The strip shows while either does.
	var handle_row := curve_mode_active or gradient_tool_active
	_chain_angle_panel.set_chain_row_visible(chain_row)
	_chain_angle_panel.set_handle_row_visible(handle_row)
	_chain_angle_panel.visible = chain_row or handle_row
	_curve_kind_panel.visible = curve_mode_active
	if _curve_kind_panel.visible:
		sync_kind_panel()
		_curve_kind_panel.set_angle_snap(_ctx.curve_angle_snap)
		_curve_kind_panel.set_handle_grid(_ctx.curve_handle_decimal_grid)
	_gradient_snap_panel.visible = gradient_tool_active
	if _gradient_snap_panel.visible:
		_gradient_snap_panel.set_angle_snap(_ctx.gradient_angle_snap)
	_dup_scale_panel.visible = tools.active_id() == ToolController.Id.DUP_SCALE
	if _dup_scale_panel.visible:
		_dup_scale_panel.set_decimal_grid(false)  # every activation resets ctx.dup_scale_free -- keep the checkbox in sync


## Keyboard counterpart of the Gradient panel's checkbox (ShortcutActions.VIEW_GRADIENT_ANGLE_SNAP): same persist + apply,
## then resyncs the checkbox (`set_angle_snap` is silent, so no loop).
func toggle_gradient_angle_snap() -> void:
	_on_gradient_angle_snap_toggled(not _ctx.gradient_angle_snap)
	_gradient_snap_panel.set_angle_snap(_ctx.gradient_angle_snap)


## Pushes the kind panel from ground truth: the kind the selected edges share (-1 when mixed: both buttons up), or the
## sticky default with nothing selected. Mirror Ends lights only for a CUBIC selection. No-ops while the panel is hidden.
func sync_kind_panel() -> void:
	if _curve_kind_panel == null or not _curve_kind_panel.visible:
		return
	var sel := _ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	var common := CurveEdgeOps.common_curve_kind(_ctx.doc, sel)
	_curve_kind_panel.set_kind(_ctx.curve_default_kind if sel.is_empty() else common)
	_curve_kind_panel.set_mirror_enabled(not sel.is_empty() and common == EdgeData.CurveKind.CUBIC)
	_curve_kind_panel.set_match_state(_curve_match_count())
	# Copy lifts ONE edge's bow; Paste stamps the buffer onto every selected edge.
	_curve_kind_panel.set_clipboard_state(sel.size() == 1, _curve_clipboard.has_curve() and not sel.is_empty())


# --- Snap prefs: persist + apply to ctx; the handle tools read them straight off ctx on their next drag ---
func _on_gradient_angle_snap_toggled(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_GRADIENT_ANGLE_SNAP, on)
	_ctx.gradient_angle_snap = on


## Opt-in (default off): curve handles have always snapped to the decimal grid, which stays unless the user turns this on.
func _on_curve_angle_snap_toggled(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_CURVE_ANGLE_SNAP, on)
	_ctx.curve_angle_snap = on


## On by default; off is the only way to place a bend handle at a free position. Moot while Snap Handle Angle is on.
func _on_curve_handle_grid_toggled(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_CURVE_HANDLE_DECIMAL_GRID, on)
	_ctx.curve_handle_decimal_grid = on


## The increment both Snap Handle Angle checkboxes (Gradient and Curve) round to.
func _on_handle_angle_snap_deg_changed(deg: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_HANDLE_ANGLE_SNAP_DEG, deg)
	_ctx.handle_angle_snap_deg = float(deg)


func _on_chain_select_angle_changed(deg: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CHAIN_SELECT_ANGLE_DEG, deg)
	_ctx.chain_select_angle_deg = float(deg)


func _on_dup_scale_decimal_grid_toggled(on: bool) -> void:
	tools.dup_scale_tool().set_free(on)


# --- Curve kind / mirror / match / copy / paste ---
## One click retypes every selected edge (control points converted, nothing jumps) and sets the kind a freshly dragged
## bend settles into -- Straight is excluded from the latter (a new bend can't be straight).
func _on_curve_kind_picked(kind: int) -> void:
	if kind != EdgeData.CurveKind.STRAIGHT:
		_ctx.curve_default_kind = kind
		Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CURVE_DEFAULT_KIND, kind)
	var sel := _ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	# Read-only pre-check before begin_change (which snapshots unconditionally): re-picking a kind costs no undo step.
	if CurveEdgeOps.any_edge_of_other_kind(_ctx.doc, sel, kind):
		_ctx.begin_change()
		var changed := CurveEdgeOps.set_edges_curve_kind(_ctx.doc, sel, kind)
		_ctx.end_change()
		DebugLog.line("[curve] kind=%s edges=%d" % [DebugLog.enum_name(EdgeData.CurveKind.keys(), kind), changed])
	sync_kind_panel()


func _on_curve_mirror_ends_requested() -> void:
	tools.edit_tool().curve.mirror_to_other_end()


## The busiest selected edge's coincident-curve candidate count (0 greys Match out); also keeps the rotation honest --
## it counts against ONE selection (a new selection restarts it at 0) and never runs past the largest candidate list.
## Not scoped to a single edge: Shape mode selects every edge of a shape (CURVES.md).
func _curve_match_count() -> int:
	var sel := _ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	if sel != _curve_match_selection:
		_curve_match_selection = sel.duplicate()
		_curve_match_index = 0
	var most := CurveMatch.max_source_count(_ctx.doc, sel)
	_curve_match_index = 0 if most == 0 else _curve_match_index % most
	return most


## Copies the current candidate's curve onto every selected edge that has one (one undo step), then advances the rotation
## -- even when nothing changed, so a click is never a dead end.
func _on_curve_match_requested() -> void:
	var most := _curve_match_count()
	if most == 0:
		return
	var sel := _ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	# Read-only pre-check before begin_change: re-applying curves the edges already have pushes no undo step.
	if CurveMatch.would_change_any(_ctx.doc, sel, _curve_match_index):
		_ctx.begin_change()
		var changed := CurveMatch.apply_rotated(_ctx.doc, sel, _curve_match_index)
		_ctx.end_change()
		DebugLog.line("[curve] match edges=%d candidate=%d/%d" % [changed, _curve_match_index + 1, most])
	_curve_match_index = (_curve_match_index + 1) % most
	_curve_kind_panel.set_match_state(most)  # the rotation moved even when end_change() didn't re-sync the panel


## Read-only (no undo step): lifts the single selected edge's bow into the session buffer.
func _on_curve_copy_requested() -> void:
	var sel := _ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	if sel.size() != 1:
		return
	if _curve_clipboard.copy_from(_ctx.doc, sel[0]):
		DebugLog.line("[curve] copy e%d kind=%s" % [sel[0], DebugLog.enum_name(EdgeData.CurveKind.keys(), _curve_clipboard.kind())])
		sync_kind_panel()


## Stamps the buffered bow onto every selected edge in its own frame: one undo step, none when nothing would change.
func _on_curve_paste_requested() -> void:
	var sel := _ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	if sel.is_empty() or not _curve_clipboard.would_change(_ctx.doc, sel):
		return
	_ctx.begin_change()
	var changed := _curve_clipboard.paste_into(_ctx.doc, sel)
	_ctx.end_change()
	DebugLog.line("[curve] paste edges=%d" % changed)
