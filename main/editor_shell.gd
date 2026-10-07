class_name EditorShell
extends Control
## Top-level coordinator — the only place that wires the file bar, toolbar, panels, tools, document,
## and canvas together (SRP: everything else stays decoupled, talking through signals and
## ToolContext). Owns the active AssetDocument, SelectionModel, and History; handles file actions,
## session restore, and app-level keyboard commands (tools/modes, undo/redo, delete, nudge).

const DOUBLE_PRESS_MS := 350  # window for a quick double-tap (GG) to register
const AUTOSAVE_DELAY_SEC := 1.0  # idle time after the last edit before the debounced write fires
## Fit size for a pasted reference image on a freeform (tile_period<=0) doc — usually a brand-new
## document with no geometry yet (paste-then-trace workflow), so there's no content bbox to center
## against; a bounded doc uses its own tile_period instead (see _paste_reference).
const REFERENCE_DEFAULT_FIT_CELLS := 32
const REFERENCE_SCALE_STEP := 1.1  # per-click grow/shrink factor for the Reference panel's scale buttons

# Ribbon workspace-switch target.
enum View { DRAW, TEXTURES }

# Toolbar button -> what it activates, one table per kind (a standalone tool vs an Edit-tool mode).
# _on_toolbar walks them forward; _current_btn inverts them via find_key.
const _BTN_TO_TOOL: Dictionary[int, int] = {
	ToolBar.Btn.ADD_SQUARE: ToolController.Id.ADD,
	ToolBar.Btn.ADD_TRIANGLE: ToolController.Id.ADD,
	ToolBar.Btn.ADD_DIAMOND: ToolController.Id.ADD,
	ToolBar.Btn.ADD_HEXAGON: ToolController.Id.ADD,
	ToolBar.Btn.ADD_OCTAGON: ToolController.Id.ADD,
	ToolBar.Btn.ADD_CIRCLE: ToolController.Id.ADD,
	ToolBar.Btn.ADD_CAPSULE: ToolController.Id.ADD,
	ToolBar.Btn.REFERENCE: ToolController.Id.REFERENCE,
	ToolBar.Btn.LINE: ToolController.Id.LINE,
	ToolBar.Btn.DUP_SCALE: ToolController.Id.DUP_SCALE,
	ToolBar.Btn.SVG_SELECT: ToolController.Id.SVG_SELECT,
	ToolBar.Btn.SVG_NODE: ToolController.Id.SVG_NODE,
	ToolBar.Btn.SVG_PEN: ToolController.Id.SVG_PEN,
}
const _BTN_TO_MODE: Dictionary[int, int] = {
	ToolBar.Btn.VERTEX: EditTool.Mode.VERTEX,
	ToolBar.Btn.EDGE: EditTool.Mode.EDGE,
	ToolBar.Btn.FACE: EditTool.Mode.FACE,
	ToolBar.Btn.SHAPE: EditTool.Mode.SHAPE,
	ToolBar.Btn.CURVE: EditTool.Mode.CURVE,
	ToolBar.Btn.LAYER: EditTool.Mode.LAYER,
}
## Which ShapeTypes.Type each Add-shape toolbar button drops -- all 7 buttons share Id.ADD
## (_BTN_TO_TOOL above), so _on_toolbar/_current_btn disambiguate via this table.
const _BTN_TO_SHAPE: Dictionary[int, int] = {
	ToolBar.Btn.ADD_SQUARE: ShapeTypes.Type.SQUARE,
	ToolBar.Btn.ADD_TRIANGLE: ShapeTypes.Type.TRIANGLE,
	ToolBar.Btn.ADD_DIAMOND: ShapeTypes.Type.DIAMOND,
	ToolBar.Btn.ADD_HEXAGON: ShapeTypes.Type.HEXAGON,
	ToolBar.Btn.ADD_OCTAGON: ShapeTypes.Type.OCTAGON,
	ToolBar.Btn.ADD_CIRCLE: ShapeTypes.Type.CIRCLE,
	ToolBar.Btn.ADD_CAPSULE: ShapeTypes.Type.CAPSULE,
}
## Compact tool/mode labels for DebugLog.set_context's session-log context line -- see
## _tool_context_label() and .claude/docs/SESSION_LOG.md.
const _TOOL_ID_LABEL: Dictionary[int, String] = {
	ToolController.Id.EDIT: "EDIT", ToolController.Id.ADD: "ADD",
	ToolController.Id.GRADIENT: "GRADIENT",
	ToolController.Id.REFERENCE: "REFERENCE", ToolController.Id.LINE: "LINE",
	ToolController.Id.DUP_SCALE: "DUP_SCALE",
}
const _EDIT_MODE_LABEL: Dictionary[int, String] = {
	EditTool.Mode.VERTEX: "VERTEX", EditTool.Mode.EDGE: "EDGE", EditTool.Mode.FACE: "FACE",
	EditTool.Mode.SHAPE: "SHAPE", EditTool.Mode.CURVE: "CURVE", EditTool.Mode.LAYER: "LAYER",
}
## Right-click arrange menu item order (index = PopupMenu item id) -> ShortcutActions id, so the
## same _dispatch table built for the keyboard drives the menu too.
const _ARRANGE_MENU_ACTIONS: Array[StringName] = [
	ShortcutActions.SEL_COPY,
	ShortcutActions.SEL_BRING_TO_FRONT, ShortcutActions.SEL_BRING_FORWARD,
	ShortcutActions.SEL_SEND_BACKWARD, ShortcutActions.SEL_SEND_TO_BACK,
]

## The arrange menu's "Move to Layer" submenu parent item -- deliberately outside
## _ARRANGE_MENU_ACTIONS' index range (ids there ARE array indices), since the chosen layer reports
## through _canvas_move_menu's own id_pressed instead. See _on_canvas_arrange_menu.
const _ARRANGE_MOVE_TO_LAYER := 1000

## Layer-mode right-click menu item order (index = PopupMenu item id) -> the TopologyOps layer
## z-order op it runs, see _on_layer_arrange_menu_action. Deliberately NOT ShortcutActions entries
## like _ARRANGE_MENU_ACTIONS above: these 4 are menu-only, with no keyboard binding to share.
const _LAYER_ARRANGE_LABELS: Array[String] = [
	"Bring Layer to Front", "Bring Layer Forward", "Send Layer Backward", "Send Layer to Back",
]

## "New" (ribbon button, Assets-column footer, and Ctrl+N all route through _new()) opens this
## instead of creating a document directly, so which kind to create is one decision made in one
## place regardless of which entry point asked.
enum NewKind { GRID = 0, SVG = 1 }
const _NEW_KIND_LABELS: Array[String] = ["New Grid Asset", "New SVG Asset"]

var _doc: AssetDocument
var _store: AssetStore  # every asset, resident in memory — see AssetStore/AssetStoreIO
var _selection := SelectionModel.new()
var _history := History.new()
var _ctx := ToolContext.new()
var _tools: ToolController
var _active_layer: int = 0
var _dup_scale_return_btn := -1  # toolbar button active right before Dup+Scale was picked, restored on commit
var _grow_delete := false  # Grow's sticky right-click mode (Settings UI_GROW_DELETES): also delete the others
var _hull_delete := true  # Hull's sticky right-click mode (Settings UI_HULL_DELETES): replace the originals
var _current_key := ""  # virtual key of the active asset in _store, e.g. "props/chair" (no extension)
var _clipboard: Dictionary = {}  # last Ctrl+C payload (a ClipboardOps blob) — never touched by
# _adopt_document, so it survives an asset switch
var _last_g_ms := -100000
var _layers_refresh_queued := false  # coalesces bursts of _selection.changed, see _queue_layers_refresh
var _layers_gen_at_change := -1  # LayersPanel.refresh_gen() at the latest selection change, see _flush_layers_refresh
var _sel_trail := ""  # last Verbose-log `[sel]` line written -- repeats are skipped, see _log_selection_trail
var _sel_trail_queued := false  # coalesces a burst of selection changes (a per-id remove loop) into one `[sel]` line

var _flat_recolor_session: RecolorSession  # live-sync recolor of the current SelectionModel selection while the Flat accordion section is open, see _resync_flat_recolor
var _gradient_edit: GradientEditSession
var _gradient_baker: GradientBaker
var _gradient_panel: GradientPanel  # embedded in the Paint column's Gradient section: type/reverse/bar/stop-list editing
var _gradient_panel_face_id := -1  # which face the panel is currently showing/editing, -1: hidden
## Layers panel "Copy Painting"/"Paste Painting" -- {"fill": Color, "gradient": FaceGradient/null,
## "pattern_recipe": int}, session-only (never persisted, never part of the document), cleared on
## every document switch (see _refresh_for_document). Empty Dictionary = nothing copied yet.
var _painting_clipboard: Dictionary = {}
var _gradient_panel_change_open := false  # true mid-gesture (bar drag or swatch drag) after
# _gradient_edit.begin() but before commit() -- mirrors GradientHandleTool._change_open's lazy-begin idiom;
# one flag covers both gesture sources since Godot's exclusive mouse capture means they can't interleave
var _editing_layer_tag_ids: Array[int] = []  # empty: no popup-driven layer-color-tag edit in progress

var _opacity_popup: LayerOpacityPopup
## The layers the open opacity popup edits (the right-clicked one first; empty = disarmed) and each
## one's opacity when it opened -- the rewind point of _on_layer_opacity_committed.
var _editing_opacity_layer_ids: Array[int] = []
var _opacity_origs: Dictionary[int, float] = {}
## Layer Border (.claude/docs/LAYER_BORDERS.md) -- the border shape row's "Border Color…" popup, armed by
## its target LAYER id (-1 = disarmed), cleared BEFORE a hide in _cancel_live_sessions since the popup
## commits on a PENDING hide.
var _border_color_popup: ColorEditPopup  # a dedicated instance, the _stroke_color_popup precedent
var _border_color_layer_id := -1
var _border_color_ring := 0  ## which ring of that layer's border the colour popup is editing
## Border-shape fid (primary and every part) -> {"fill": Color, "gradient": FaceGradient} as it stood
## when the colour popup opened -- the live preview overwrites their paint, and cancel/commit rewind
## to exactly this.
var _border_color_orig: Dictionary[int, Dictionary] = {}
## The Layer Border settings panel (.claude/docs/LAYER_BORDERS.md "The settings panel"), a page of the bottom ContextDock:
## `_lb_session` holds the draft recipe and its cached, timed plan, `_lb_color_popup` edits one ring's colour of
## the DRAFT (never the document; `_lb_color_ring` -1 = disarmed, cleared BEFORE a hide as the popup commits on
## a PENDING one), `_border_style_clip` is the session-only "Copy Border Style" clipboard.
var _lb_panel: LayerBorderPanel
var _lb_session := LayerBorderSession.new()
var _lb_color_popup: ColorEditPopup
var _lb_color_ring := -1
var _lb_color_orig := Color.WHITE
var _lb_replan_queued := false
var _border_style_clip: LayerBorderRecipe = null
var _ref_opacity_orig := -1.0  # <0: no reference-opacity gesture in flight (see _on_ref_opacity)
## Arrow-key nudge coalescing -- see _nudge. `_until_msec` is the idle deadline for the current run,
## `_version` the History.version() the run last agreed with (a mismatch means something else edited
## or undid in between, so the next nudge starts a fresh step).
const NUDGE_COALESCE_MSEC := 600
var _nudge_run_until_msec: int = 0
var _nudge_run_version: int = -1
var _preview_alpha_popup: PreviewAlphaPopup
var _preview_alpha_target_kind := ""  # "layer" or "shape" -- which _layers/_canvas setter pair to call
var _preview_alpha_target_ids: Array[int] = []  # the right-clicked row first, then its multi-select
var _orphan_dialog: OrphanCleanupDialog
var _replace_grid_dialog: ReplaceGridDialog
var _orphans: Dictionary = {"edges": [], "vertices": []}  # latest OrphanScan of _doc -- also pushed to the canvas for the red Vertex/Edge-mode marks
var _component_delete_dialog: ComponentDeleteDialog
var _pending_delete_layer_ids: Array[int] = []  # empty: no ComponentDeleteDialog-gated layer delete in progress
var _pending_delete_masters: Array[int] = []

var _shortcuts := ShortcutMap.new()
var _dispatch: Dictionary[StringName, Callable] = {}

var _canvas: CanvasView
var _canvas_host: Control  # expand-fill host around _canvas, same as any other dock
var _view_options: ViewOptionsPanel  # the toolbar's bottom grid (owned by ToolBar): grid/edges/vertices/curve toggles
var _chain_angle_panel: ChainSelectAnglePanel  # options strip (the dock's right end): Edge/Curve-mode-only double-click chain-select angle gauge, plus a second Gradient-tool-or-Curve-mode-only handle-angle-snap increment gauge
var _dup_scale_panel: DupScalePanel  # options strip: Dup Scale-tool-only Decimal Grid (Snap/Free) checkbox
var _curve_kind_panel: CurveKindPanel  # options strip: Curve-mode-only Center/Ends kind picker + Snap Handle Angle checkbox
var _gradient_snap_panel: GradientSnapPanel  # options strip: Gradient-tool-only Snap Handle Angle checkbox
var _curve_clipboard := CurveClipboard.new()  # session-scoped Copy/Paste curve buffer behind CurveKindPanel's clipboard row -- never persisted, never per-document (a buffered bow is stored frame-relative, so it's portable across assets)
var _curve_match_selection: Array[int] = []  # the edge selection _curve_match_index counts against; selecting anything else restarts the rotation at 0 (see _curve_match_count)
var _curve_match_index: int = 0  # which CurveMatch.sources() candidate the next Match Vertices click applies -- advanced per click so repeated clicks rotate through every coincident curve
var _color_bar: ColorBar  # embedded in the Paint column: paint color + recent-colors history
var _paint_panel: PaintPanel  # dock column right after the canvas: every painting tool grouped in one place
var _canvas_cell_px: int = 0  # tracks current base_cell_px for the zoom-fit math
var _root_ui: VBoxContainer  # whole-UI container; its combined min size floors window-fit
var _status: StatusBar
var _toolbar: ToolBar
var _mode_bar: ModeBar  # docked strip above the canvas holding the six edit-mode buttons (grid docs only)
var _context_dock: ContextDock  # the bottom dock under the canvas: operation pages over tool options strips
var _filesystem: FileSystemPanel
var _layers: LayersPanel
## The SVG kind's counterpart to _layers, sharing the right dock. Exactly one of the two DockSections
## below is visible at a time -- see _apply_document_kind.
var _svg_tree_panel: SvgTreePanel
var _svg_layers_section: DockSection
var _grid_layers_section: DockSection
## Paste SVG / Copy SVG, pulled off the ribbon into the bottom of the Assets column -- visible only
## on an SVG document, same one-of-two-per-kind idiom as the Layers/SVG-Nodes pair above.
var _svg_actions: SvgActionsPanel
var _svg_actions_section: DockSection
## Which SvgNodes are selected in an SVG document. A sibling of _selection rather than a fourth kind
## inside it -- see SvgSelection's own doc comment.
var _svg_selection := SvgSelection.new()
var _svg_filter_panel: SvgFilterPanel  # page of the bottom ContextDock (SVG kind only): SVG toolbar's Filter button
## The scope SvgFilter.stats() was snapshotted against -- pinned while the panel is open (captured at
## open, and again on Re-scope/Reset), never re-derived from the live selection (the filter's own
## select_many would otherwise collapse its own scope on the very first criteria tick). See
## .claude/docs/SVG_ASSETS.md "Filter".
var _svg_filter_scope_ids := PackedInt32Array()
var _svg_filter_scope_label := ""
## The scope at OPEN time specifically, untouched by Re-scope -- what Reset restores.
var _svg_filter_open_scope_ids := PackedInt32Array()
var _svg_filter_open_scope_label := ""
var _svg_filter_rows: Array[Dictionary] = []
var _svg_filter_isolate := false
var _grid_filter_panel: GridFilterPanel  # page of the bottom ContextDock, user-HELD like the SVG Filter/Colors pair rather than tool-scoped (see .claude/docs/FILTER.md): grid toolbar's Filter button
## The scope GridFilter.stats() was snapshotted against -- pinned while the panel is open (captured
## at open, and again on Re-scope/Reset), never re-derived from the live selection (the filter's own
## select_many would otherwise collapse its own scope on the very first criteria tick). Same
## contract as _svg_filter_scope_ids -- see .claude/docs/FILTER.md.
var _grid_filter_scope_ids := PackedInt32Array()
var _grid_filter_scope_label := ""
## The scope at OPEN time specifically, untouched by Re-scope -- what Reset restores.
var _grid_filter_open_scope_ids := PackedInt32Array()
var _grid_filter_open_scope_label := ""
var _grid_filter_rows: Array[Dictionary] = []
var _grid_filter_isolate := false
var _outline_panel: OutlinePanel  # the Paint column's Outline section (a shape's live outline | the active layer's Layer Border), parented into _paint_panel.outline_slot() -- grid toolbar's Outline toggle, see .claude/docs/OUTLINE.md
var _outline_scope: int = OutlinePanel.Scope.SHAPE  # which block the section shows; follows the Edit mode (`_outline_scope_for_mode`) unless the user asked for one
var _outline_scope_held := false  # the scope was ASKED for (a flip, the layer badge / menu, key 0): an Edit-mode change that has no opinion leaves it, a mode that has one (or closing the section) releases it
var _outline_mode_seen := -2  # the Edit mode the scope rule last looked at (-2 = never): the rule re-runs only when it changes
var _outline_layer_sync_queued := false  # a coalesced `_sync_outline_layer_block` is pending (an active-layer change arrives mid-press on a row)
var _outline_wrap: int = OutlinePanel.Wrap.LAYER  # the Layer block wraps the whole layer, or the current selection as one silhouette
var _selection_recipe: LayerBorderRecipe = null  # the sticky recipe of the selection silhouette (session only, never stored on a layer); seeded from the sticky outline width / colour / join
var _stroke_edit: StrokeEditSession  # live width/colour drag on the current selection's stroke
var _subtract_panel: ShapeSubtractPanel  # page of the bottom ContextDock, mutually exclusive with the other op pages (`_close_op_pages`) -- grid toolbar's Subtract button, see .claude/docs/SUBTRACT.md
## The pending ShapeSubtract.plan() result. No session object: the plan dict IS the pending state --
## pure, cheap, and re-derived on every tick, so there is no clone to own.
var _subtract_plan: Dictionary = {}
## One deferred re-plan pending -- see _queue_subtract_replan: a Shape-mode click emits
## SelectionModel.changed once per id, and each plan is a Clipper run per target face.
var _subtract_replan_queued := false
## Which Subtract op the open panel is driving: false = ShapeSubtract.plan (front-most cuts the
## rest), true = ShapeSubtract.plan_z (every shape trimmed by the ones in front of it). One flag
## rather than a second panel, since the two plans are the same dictionary -- see SUBTRACT.md.
var _subtract_z := false
## The cutter id the open Subtract panel last planned with -- `_on_target_pick_changed` re-plans (a Clipper
## run per target) only when the cutter really changed, not when the pick merely armed or disarmed.
var _subtract_pick_seen := -1
## Floating TOP-left overlay, the THIRD member of the mutually-exclusive set with
## _grid_filter_panel/_subtract_panel (and Fit and the target-op panel) -- grid toolbar's Simplify button, see
## .claude/docs/SIMPLIFY.md.
var _simplify_panel: ShapeSimplifyPanel
## The pending ShapeSimplify.plan() result -- the plan dict IS the pending state, _subtract_plan's
## own reasoning (pure, cheap, re-derived every tick, no clone to own).
var _simplify_plan: Dictionary = {}
## One deferred re-plan pending -- see _queue_simplify_replan.
var _simplify_replan_queued := false
## Memoizes CurveReduce.build() per face across the panel's own debounced ticks (see
## ShapeSimplify.Cache) -- created on open, discarded on close, so a fresh session never reads a
## stale build from a previous one.
var _simplify_cache: ShapeSimplify.Cache
## The live-preview anchor budget `_refresh_simplify_preview` checks. A var only so a test can lower
## it instead of building thousands of anchors to cross the real one.
var _simplify_live_budget: int = ShapeSimplify.LIVE_PREVIEW_ANCHOR_BUDGET
## Fit Canvas -- a page of the bottom ContextDock, opened by the toolbar's Fit button (the successor of the
## wheel-driven Scale, see .claude/docs/FIT_CANVAS.md). Not selection-scoped: it resizes the whole
## asset, so it is enabled by the document alone (`_refresh_fit_enabled`).
var _fit_panel: FitCanvasPanel
## The pending FitCanvas.plan() result. Heavier than the other panels' plans -- it carries the whole
## finished document's snapshot -- but still pure derived data: re-planned on every tick, never
## authoritative.
var _fit_plan: Dictionary = {}
## One deferred re-plan pending -- see _queue_fit_replan.
var _fit_replan_queued := false
## The ops that act around one picked TARGET shape (Grow now; Hull and Bridge follow) share ONE
## page of the bottom ContextDock, a member of the exclusive op-page group -- see .claude/docs/TARGET_PICK.md.
## `_target_pick` is the session (the target, whether the canvas is armed), `_target_op` the TargetOps.Op
## the open panel is driving (-1 = closed), `_target_plan` the pending TargetOps.plan -- derived data,
## re-planned on every change and never authoritative.
var _target_panel: TargetPickPanel
var _target_pick := TargetPick.new()
var _target_op := -1
var _target_plan: Dictionary = {}
## One deferred re-plan pending -- see _queue_target_replan.
var _target_replan_queued := false
var _stroke_color_popup: ColorEditPopup  # opened by OutlinePanel's colour swatch -- a dedicated instance, NOT _color_popup (that one is wired to the layer color-tag editor)
var _svg_colors_panel: SvgColorsPanel  # page of the bottom ContextDock, never open together with _svg_filter_panel, see _open_svg_colors/_open_svg_filter: SVG toolbar's Colors button
## The scope SvgColorSuggest.suggest() runs against -- pinned while the panel is open (captured at
## open), the SAME "selection if any, else everything" convention _svg_filter_panel's scope uses.
## See .claude/docs/SVG_ASSETS.md "Similar Colors".
var _svg_colors_scope_ids := PackedInt32Array()
var _svg_colors_scope_label := ""
var _svg_colors_rows: Array[Dictionary] = []
var _svg_colors_isolate := false
var _textures: TexturePanel
var _texture_apply_bar: TextureApplyBar  # "Paint as Texture" trigger, top of the Textures column
var _reference: ReferencePanel
# Whole-column ribbon hide/show (distinct from each DockSection's own header collapse — see
# _wire_dock_column_toggles).
var _layers_col: PanelContainer
var _textures_col: PanelContainer
var _layers_col_btn: Button
var _textures_col_btn: Button
var _tex_ws: TextureWorkspace  # owns the texture library/baker/graph-editing + both recipe docks
var _atlas_export: AtlasExportCoordinator  # owns the Atlas Export batch pipeline, run autonomously
var _export_progress_dialog: AtlasExportProgressDialog  # opened around every _run_export() call
var _color_popup: ColorEditPopup
var _render_category_popup: RenderCategoryPopup
var _editing_render_category_key := ""
var _tile_grid_popup: TileGridScalePopup
var _recycle_bin_popup: RecycleBinPopup  # opened by the Assets panel footer's trash button
var _mirror_shape_popup: DirectionPickerPopup  # opened by the toolbar's single Mirror Shape trigger button
var _mirror_ghost_armed := false  # the canvas ghost is Mirror Shape's hover preview (not another panel's)
var _mirror_preview_cache: Dictionary[int, Dictionary] = {}  # dir -> ShapeMirror.preview, for one popup session
var _flip_shape_popup: DirectionPickerPopup  # opened by the toolbar's single Flip Shape trigger button
var _shape_picker_popup: ShapePickerPopup  # opened by right-clicking the toolbar's Add Square button
var _canvas_move_menu: PopupMenu  # the arrange menu's "Move to Layer" submenu -- item id = layer id, see LayerMenu
var _arrange_menu: PopupMenu  # right-click Bring to Front/Forward/Send Backward/to Back on a Face/Shape-mode hit
var _layer_arrange_menu: PopupMenu  # the Layer-mode counterpart: same 4 ops on the whole layer's z-order
var _new_kind_menu: PopupMenu  # opened by "New" -- which kind (grid/SVG) to create, see NewKind
var _settings_dialog: SettingsDialog
var _name_label := Label.new()
var _size_label := Label.new()
var _save_dialog: FileDialog
var _open_dialog: FileDialog
var _svg_open_dialog: FileDialog  # "Open SVG" file-bar button -- picks an .svg file off disk (see _on_open_svg_path)

# Debounced dirty-tracking writer (see Autosaver) for the document — the game-wide libraries'
# equivalent lives inside TextureWorkspace.
var _doc_saver: Autosaver
# Second, independently-debounced Autosaver that re-bakes + writes the atlas export (see
# AtlasExportCoordinator) on every doc edit — replaces the old manual "Export ->" dialog.
var _export_saver: Autosaver

# Ribbon-toggled workspaces — see CLAUDE.md "Texturized colors" / the Draw <-> Textures switch.
var _draw_view: Control
var _draw_btn: Button
var _textures_view: Control
var _tex_btn: Button
var _texture_graph: TextureGraphEditor
var _textures_dock: TexturePanel


func _ready() -> void:
	DebugLog.set_enabled(Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, true))
	DebugLog.set_verbose(Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_VERBOSE_LOG_ENABLED, false))
	DebugLog.line("[boot] svg-editor shell ready")
	theme = ThemeProvider.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shortcuts.load()
	_dispatch = _build_dispatch()
	_load_store()
	_setup_autosave()
	_setup_textures()
	_setup_atlas_export()
	_gradient_baker = GradientBaker.new()
	_build_ui()
	_setup_tools()
	_open_initial_document()
	await _restore_window_state()
	get_tree().set_auto_accept_quit(false)
	_schedule_startup_refit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_save_window_state()
		_doc_saver.flush()
		_tex_ws.flush()
		# _export_saver is deliberately NOT flushed here -- export is manual-only (status bar click /
		# Ctrl+E); quitting with a pending export just leaves the atlas stale until next launch's edit
		# + explicit export. Source data above is already safe on disk either way.
		get_tree().quit()


## Reapplies the previous session's window size/position (windowed mode) or maximized state.
## Awaited from _ready (see there) so _schedule_startup_refit's own settle-wait starts only AFTER
## any auto-grow resize below has actually happened -- it used to fire this off unawaited, racing
## _ensure_window_fits_ui's own deferred resize: if the window grew (or the maximized state applied)
## after frame_default_view's freeform zoom fit had already run against the still-small pre-resize
## _canvas_host.size, the doc opened over-zoomed (fit to a viewport smaller than the real one),
## reported as e.g. 57% zoom on a 70x87 asset instead of the ~29% that actually fits it.
func _restore_window_state() -> void:
	var win := get_window()
	var maximized := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_MAXIMIZED, false)
	if maximized:
		win.mode = Window.MODE_MAXIMIZED
		await get_tree().process_frame  # let the maximize actually land before callers trust window/canvas size
		return
	var size := Settings.get_vector2i(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_SIZE, Vector2i.ZERO)
	if size.x > 0 and size.y > 0:
		win.size = size
	var position := Settings.get_vector2i(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_POSITION, Vector2i(-1, -1))
	if position.x >= 0 and position.y >= 0:
		win.position = position
	await _ensure_window_fits_ui()


## Persists current window geometry so the next session reopens at the same size/position.
## Maximized windows only persist the maximized flag — their reported size/position are the
## maximized geometry, not the windowed one to restore to.
func _save_window_state() -> void:
	var win := get_window()
	var maximized := win.mode == Window.MODE_MAXIMIZED or win.mode == Window.MODE_FULLSCREEN
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_MAXIMIZED, maximized)
	if not maximized:
		Settings.set_vector2i(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_SIZE, win.size)
		Settings.set_vector2i(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_POSITION, win.position)


## Fits CanvasView's zoom so a bounded (tile_period>0) document's whole grid — however many cells
## it has, at whatever on-screen px-per-cell the user has set — exactly fills the canvas host's
## current on-screen size (the square-est it can be: the smaller of the host's width/height), and
## centers it. No-ops for a freeform (infinite) document — see CanvasView.fit_to_available. Called
## whenever tile_period or the px-per-cell setting changes (neither resizes _canvas_host, so
## CanvasView's own self-healing NOTIFICATION_RESIZED — see canvas_view.gd — never fires for these).
## The host's own resize is instead handled by CanvasView itself now: it used to be wired here via
## _canvas_host.resized, but that signal could fire mid-settle (a DockSection resolving its
## persisted collapse state, a multi-step OS window resize) before _canvas's own anchor-propagated
## resize had landed — reading a stale _canvas_host.size at that instant desynced pan from zoom
## badly enough to park the grid off-screen. CanvasView reacting to its own NOTIFICATION_RESIZED
## has no such race (see fit_to_available/_notification there).
func _fit_zoom_to_canvas() -> void:
	_canvas.fit_to_available(_canvas_host.size)


## Belt-and-braces: forces one more authoritative fit a couple of idle frames after _ready(),
## once startup's window-restore/layout dust has fully settled — regardless of whether
## CanvasView's own self-healing NOTIFICATION_RESIZED already caught up. Cheap and idempotent, and
## covers cases that skip normal resize handling entirely (e.g. a maximized-window restore returns
## early out of _restore_window_state before even calling _ensure_window_fits_ui).
## Also re-runs frame_default_view for a freeform doc: _refresh_for_document's own call to it (at
## boot, before this function's two-frame wait) ran against a still-stale/zero _canvas_host.size,
## so a freeform doc's content-fit zoom came out wrong (parked near the origin instead of framing
## the actual artwork) — _fit_zoom_to_canvas alone can't fix that since it's fit_to_available, which
## deliberately no-ops for freeform docs.
func _schedule_startup_refit() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_fit_zoom_to_canvas()
	if _doc != null and _doc.is_freeform():
		_canvas.frame_default_view(_canvas_host.size)


## Grows the window (never shrinks it) so it's at least big enough for the whole UI's own combined
## minimum size (toolbar/docks/etc) — NEVER based on the document's tile_period, which only ever
## changes CanvasView's zoom (_fit_zoom_to_canvas), not any panel/window size. No-ops when
## maximized or fullscreen, since those already give the UI all the screen has to offer. Deferred
## one frame so layout has settled before sampling the minimum size.
##
## Clamped to the current screen's usable area (excludes the taskbar): the Textures dock has no
## ScrollContainer, so its natural minimum height grows unbounded with content (many texture
## recipes) — confirmed via a real rendered screenshot
## (get_viewport().get_texture().get_image().save_png(...), see CLAUDE.md gotchas) that a library
## built up over normal use had driven the combined UI minimum to 1923x3457, well past any real
## monitor. Uncapped, the OS still only gives the window the screen's actual size, so the canvas —
## sized off the *requested* height, not what was actually granted — ended up a tall sliver mostly
## off-screen, reported as "grid appears way down" / a blank canvas. Clamping here means a window
## that's still too small for the full UI just clips/overflows visibly (same as any other
## undersized-window layout), which is a far smaller problem than the window silently growing off
## the desktop.
func _ensure_window_fits_ui() -> void:
	var win := get_window()
	if win.mode == Window.MODE_MAXIMIZED or win.mode == Window.MODE_FULLSCREEN:
		return
	await get_tree().process_frame
	var min_ui := _root_ui.get_combined_minimum_size()
	var screen_size := DisplayServer.screen_get_usable_rect(win.current_screen).size
	win.size.x = clampi(maxi(win.size.x, roundi(min_ui.x)), 400, maxi(400, screen_size.x))
	win.size.y = clampi(maxi(win.size.y, roundi(min_ui.y)), 400, maxi(400, screen_size.y))


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override(&"separation", 0)
	add_child(root)
	_root_ui = root

	root.add_child(_build_file_bar())

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override(&"separation", 0)
	root.add_child(body)

	_draw_view = _build_draw_view()
	body.add_child(_draw_view)
	_wire_dock_column_toggles()

	_textures_view = _build_textures_view()
	_textures_view.visible = false
	body.add_child(_textures_view)

	_status = StatusBar.new()
	root.add_child(_status)
	_status.export_requested.connect(_on_export_requested)
	_status.verbose_log_toggled.connect(_on_verbose_log_toggled)
	_status.log_to_clipboard_requested.connect(_on_log_to_clipboard)
	_status.set_verbose_log(Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_VERBOSE_LOG_ENABLED, false))

	_export_progress_dialog = AtlasExportProgressDialog.new()
	add_child(_export_progress_dialog)
	_atlas_export.export_progress.connect(_status.set_export_progress)
	_atlas_export.export_progress.connect(_export_progress_dialog.set_overall_progress)
	_atlas_export.export_phase_progress.connect(_export_progress_dialog.set_phase_progress)
	_atlas_export.export_item_logged.connect(_export_progress_dialog.log_line)

	_build_dialogs()

	# Layer color-tag popup — its only remaining caller (plain face/edge recolor moved to the
	# Alt+middle-click eyedrop + Paint Selection arm, see CLAUDE.md's Paint column standing decision).
	# Gradient stop colors are edited directly in GradientPanel (ColorPickerButton per row), not
	# through this popup.
	_color_popup = ColorEditPopup.new()
	add_child(_color_popup)
	_color_popup.color_previewed.connect(_on_popup_color_preview)
	_color_popup.color_committed.connect(_on_recolor_commit)
	_color_popup.edit_cancelled.connect(_on_recolor_cancel)

	# Stroke's own colour popup -- a dedicated instance rather than reusing _color_popup, which is
	# wired one-purpose to the layer color-tag editor (_editing_layer_tag_id). See .claude/docs/STROKES.md.
	_stroke_color_popup = ColorEditPopup.new()
	add_child(_stroke_color_popup)
	_stroke_color_popup.color_previewed.connect(_on_stroke_color_previewed)
	_stroke_color_popup.color_committed.connect(_on_stroke_color_committed)
	_stroke_color_popup.edit_cancelled.connect(_on_stroke_color_edit_cancelled)

	_render_category_popup = RenderCategoryPopup.new()
	add_child(_render_category_popup)
	_render_category_popup.committed.connect(_on_render_category_committed)
	_render_category_popup.cancelled.connect(_on_render_category_cancelled)

	_opacity_popup = LayerOpacityPopup.new()
	add_child(_opacity_popup)
	_opacity_popup.opacity_previewed.connect(_on_layer_opacity_previewed)
	_opacity_popup.opacity_committed.connect(_on_layer_opacity_committed)
	_opacity_popup.opacity_cancelled.connect(_on_layer_opacity_cancelled)

	_lb_color_popup = ColorEditPopup.new()
	add_child(_lb_color_popup)
	_lb_color_popup.color_previewed.connect(_on_lb_ring_color_previewed)
	_lb_color_popup.color_committed.connect(_on_lb_ring_color_committed)
	_lb_color_popup.edit_cancelled.connect(_on_lb_ring_color_cancelled)

	_border_color_popup = ColorEditPopup.new()
	add_child(_border_color_popup)
	_border_color_popup.color_previewed.connect(_on_layer_border_color_previewed)
	_border_color_popup.color_committed.connect(_on_layer_border_color_committed)
	_border_color_popup.edit_cancelled.connect(_on_layer_border_color_cancelled)

	_preview_alpha_popup = PreviewAlphaPopup.new()
	add_child(_preview_alpha_popup)
	_preview_alpha_popup.alpha_changed.connect(_on_preview_alpha_changed)

	_component_delete_dialog = ComponentDeleteDialog.new()
	add_child(_component_delete_dialog)
	_component_delete_dialog.cascade_delete_confirmed.connect(_on_component_delete_cascade)
	_component_delete_dialog.detach_confirmed.connect(_on_component_delete_detach)
	_component_delete_dialog.cancelled.connect(_on_component_delete_cancelled)

	_orphan_dialog = OrphanCleanupDialog.new()
	add_child(_orphan_dialog)
	_orphan_dialog.cleanup_confirmed.connect(_on_orphan_cleanup_confirmed)

	_replace_grid_dialog = ReplaceGridDialog.new()
	add_child(_replace_grid_dialog)
	_replace_grid_dialog.replace_confirmed.connect(_replace_grid_asset)

	_tile_grid_popup = TileGridScalePopup.new()
	add_child(_tile_grid_popup)
	_tile_grid_popup.scale_chosen.connect(_on_tile_grid_scale_chosen)

	_recycle_bin_popup = RecycleBinPopup.new()
	add_child(_recycle_bin_popup)
	_recycle_bin_popup.restore_requested.connect(_on_bin_restore)
	_recycle_bin_popup.purge_requested.connect(_on_bin_purge)
	_recycle_bin_popup.empty_requested.connect(_on_bin_empty)

	_mirror_shape_popup = DirectionPickerPopup.new()
	add_child(_mirror_shape_popup)
	var mirror_shape_tips: Dictionary[int, String] = {
		TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT: RichTooltip.title("Mirror Left to Right") + "\nReplaces the right side with the mirrored left side\nAxis found from the shape -- hover to preview",
		TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT: RichTooltip.title("Mirror Right to Left") + "\nReplaces the left side with the mirrored right side\nAxis found from the shape -- hover to preview",
		TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM: RichTooltip.title("Mirror Top to Bottom") + "\nReplaces the bottom side with the mirrored top side\nAxis found from the shape -- hover to preview",
		TopologyOps.MirrorShapeDir.BOTTOM_TO_TOP: RichTooltip.title("Mirror Bottom to Top") + "\nReplaces the top side with the mirrored bottom side\nAxis found from the shape -- hover to preview",
	}
	_mirror_shape_popup.setup(ToolButton.Glyph.MIRROR_SHAPE, mirror_shape_tips)
	_mirror_shape_popup.dir_chosen.connect(_on_mirror_shape_requested)
	_mirror_shape_popup.dir_hovered.connect(_on_mirror_shape_hovered)

	_flip_shape_popup = DirectionPickerPopup.new()
	add_child(_flip_shape_popup)
	var flip_shape_tips: Dictionary[int, String] = {
		TopologyOps.FlipDir.HORIZONTAL: RichTooltip.title("Flip Horizontal") + "\nMirrors in place, left-right about center",
		TopologyOps.FlipDir.VERTICAL: RichTooltip.title("Flip Vertical") + "\nMirrors in place, top-bottom about center",
	}
	_flip_shape_popup.setup(ToolButton.Glyph.FLIP, flip_shape_tips, [TopologyOps.FlipDir.HORIZONTAL, TopologyOps.FlipDir.VERTICAL])
	_flip_shape_popup.dir_chosen.connect(_on_flip_shape_requested)

	_shape_picker_popup = ShapePickerPopup.new()
	add_child(_shape_picker_popup)
	_shape_picker_popup.shape_chosen.connect(_on_shape_picked)

	_arrange_menu = PopupMenu.new()
	add_child(_arrange_menu)
	_arrange_menu.id_pressed.connect(_on_arrange_menu_action)

	_canvas_move_menu = PopupMenu.new()
	_canvas_move_menu.id_pressed.connect(_on_canvas_move_menu_action)
	_arrange_menu.add_child(_canvas_move_menu)

	_layer_arrange_menu = PopupMenu.new()
	add_child(_layer_arrange_menu)
	for i in _LAYER_ARRANGE_LABELS.size():
		_layer_arrange_menu.add_item(_LAYER_ARRANGE_LABELS[i], i)
	_layer_arrange_menu.id_pressed.connect(_on_layer_arrange_menu_action)

	_new_kind_menu = PopupMenu.new()
	add_child(_new_kind_menu)
	for i in _NEW_KIND_LABELS.size():
		_new_kind_menu.add_item(_NEW_KIND_LABELS[i], i)
	_new_kind_menu.id_pressed.connect(_on_new_kind_chosen)

	_settings_dialog = SettingsDialog.new()
	add_child(_settings_dialog)
	_settings_dialog.setup_shortcuts(_shortcuts)
	_settings_dialog.tile_period_changed.connect(_on_tile_period_changed)
	_settings_dialog.px_per_cell_changed.connect(_on_px_per_cell_changed)
	_settings_dialog.canvas_px_changed.connect(_on_canvas_px_changed)
	_settings_dialog.page_size_changed.connect(_on_page_size_changed)
	_settings_dialog.target_dir_changed.connect(_on_target_dir_changed)
	_settings_dialog.res_path_prefix_changed.connect(_on_res_path_prefix_changed)
	_settings_dialog.debug_log_changed.connect(_on_debug_log_changed)
	_settings_dialog.curved_faces_changed.connect(_on_curved_faces_changed)
	_settings_dialog.shortcut_rebind_requested.connect(_on_rebind)
	_settings_dialog.shortcut_reset_requested.connect(_on_reset_shortcut)
	_settings_dialog.shortcut_reset_all_requested.connect(_on_reset_shortcuts)

	_atlas_export.setup(_tex_ws.library)

	_canvas.set_selection(_selection)
	_canvas.cursor_moved.connect(_on_cursor_moved)
	_canvas.view_changed.connect(_on_view_changed)
	_canvas.middle_clicked.connect(_on_canvas_middle_clicked)
	_canvas.pointer_pressed.connect(_on_canvas_pointer_pressed_no_tool)
	_canvas.secondary_pressed.connect(_on_canvas_arrange_menu)
	_canvas.face_picked.connect(_on_canvas_face_picked)
	_canvas.face_pick_cancelled.connect(_on_canvas_face_pick_cancelled)
	_target_pick.changed.connect(_on_target_pick_changed)
	_selection.changed.connect(_on_selection_changed)
	_svg_selection.changed.connect(_queue_selection_trail)

	_toolbar.action_selected.connect(_on_toolbar)
	_toolbar.center_view_pressed.connect(_on_center_view_pressed)
	_toolbar.fit_toggled.connect(_on_fit_toggled)
	_toolbar.mirror_shape_menu_requested.connect(_open_mirror_shape_popup)
	_toolbar.flip_shape_menu_requested.connect(_open_flip_shape_popup)
	_toolbar.add_shape_menu_requested.connect(_open_shape_picker_popup)
	_toolbar.add_capsule_vertical_requested.connect(_on_add_capsule_vertical_requested)
	_toolbar.make_shape_requested.connect(_on_make_shape_requested)
	_toolbar.merge_vertices_requested.connect(_on_merge_vertices_requested)
	_toolbar.split_requested.connect(_on_split_requested)
	_toolbar.hull_toggled.connect(func(on: bool, _at: Rect2) -> void: _on_target_op_toggled(TargetOps.Op.HULL, on))
	_toolbar.hull_mode_toggled.connect(_on_hull_mode_toggled)
	_hull_delete = Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_HULL_DELETES, true)
	_toolbar.set_hull_delete(_hull_delete)
	_toolbar.bridge_toggled.connect(func(on: bool, _at: Rect2) -> void: _on_target_op_toggled(TargetOps.Op.BRIDGE, on))
	_toolbar.grow_toggled.connect(func(on: bool, _at: Rect2) -> void: _on_target_op_toggled(TargetOps.Op.GROW, on))
	_toolbar.grow_mode_toggled.connect(_on_grow_mode_toggled)
	_grow_delete = Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GROW_DELETES, false)
	_toolbar.set_grow_delete(_grow_delete)
	_toolbar.svg_filter_toggled.connect(_on_svg_filter_toggled)
	_toolbar.svg_colors_toggled.connect(_on_svg_colors_toggled)
	_toolbar.grid_filter_toggled.connect(_on_grid_filter_toggled)
	_toolbar.outline_toggled.connect(_on_outline_toggled)
	_toolbar.subtract_toggled.connect(_on_subtract_toggled)
	_toolbar.subtract_z_toggled.connect(_on_subtract_z_toggled)
	_toolbar.simplify_toggled.connect(_on_simplify_toggled)
	_toolbar.refresh_keycaps(_shortcuts)
	_mode_bar.action_selected.connect(_on_toolbar)

	_mode_bar.refresh_keycaps(_shortcuts)
	_paint_panel.refresh_keycaps(_shortcuts)
	_texture_apply_bar.refresh_keycaps(_shortcuts)
	_color_bar.set_paint_color(
		Settings.get_color(SettingsKeys.SECTION_UI, SettingsKeys.UI_PAINT_COLOR, SettingsKeys.DEFAULT_PAINT_COLOR))
	_refresh_color_warning(_color_bar.get_paint_color())
	_color_bar.color_changed.connect(_on_color_changed)
	_color_bar.color_committed.connect(_on_paint_color_committed)
	_tex_ws.attach_ui(_textures, _textures_dock, _texture_graph)
	_textures.recipe_selected.connect(_on_texture_recipe_armed)
	if _ctx.pattern_recipe != -1:
		_on_texture_recipe_armed(_ctx.pattern_recipe)
	_reference.opacity_changed.connect(_on_ref_opacity)
	_reference.opacity_committed.connect(_on_ref_opacity_committed)
	_reference.scale_requested.connect(_on_ref_scale)
	_reference.move_toggled.connect(_on_ref_move_toggled)
	_reference.crop_toggled.connect(_on_ref_crop_toggled)
	_reference.move_to_origin_requested.connect(_on_ref_move_to_origin)
	_reference.clear_requested.connect(_on_ref_clear)
	_reference.activate_requested.connect(func() -> void: _on_toolbar(ToolBar.Btn.REFERENCE))
	_layers.add_requested.connect(_on_layer_add)
	_layers.add_sub_layer_requested.connect(_on_layer_add_sub)
	_layers.layer_move_to_parent_requested.connect(_on_layer_move_to_parent)
	_layers.delete_requested.connect(_on_layer_delete)
	_layers.select_requested.connect(_on_layer_select)
	_layers.visibility_set.connect(_on_layer_visibility)
	_layers.visibility_batch_set.connect(_on_layer_visibility_batch)
	_layers.visibility_solo_requested.connect(_on_visibility_solo)
	_layers.lock_set.connect(_on_layer_lock)
	_layers.rename_requested.connect(_on_layer_rename)
	_layers.reorder_requested.connect(_on_layer_reorder)
	_layers.layer_z_requested.connect(_on_layer_stack_z)
	_layers.select_all_requested.connect(_on_layer_select_all)
	_layers.duplicate_requested.connect(_on_layer_duplicate)
	_layers.copy_requested.connect(_on_layer_copy)
	_layers.merge_down_requested.connect(_on_layer_merge_down)
	_layers.move_selection_requested.connect(_on_layer_move_selection)
	_layers.opacity_requested.connect(_on_layer_opacity_requested)
	_layers.layer_preview_alpha_requested.connect(_on_layer_preview_alpha_requested)
	_layers.color_tag_requested.connect(_on_layer_color_tag_requested)
	_layers.color_tag_cleared.connect(_on_layer_color_tag_cleared)
	_layers.side_requested.connect(_on_layer_side_requested)
	_layers.force_children_names_requested.connect(_on_force_children_names_requested)
	_layers.shape_select_requested.connect(_on_layer_shape_select)
	_layers.panel_selection_changed.connect(_on_panel_selection_changed)
	_layers.shape_select_kind_requested.connect(_on_layer_shape_select_kind)
	_layers.shape_duplicate_requested.connect(_on_layer_shape_duplicate)
	_layers.shape_delete_requested.connect(_on_layer_shape_delete)
	_layers.shape_hover_requested.connect(_on_layer_shape_hover)
	_canvas.hover_changed.connect(_on_canvas_hover_changed)
	_layers.shape_hover_cleared.connect(_on_layer_shape_hover_cleared)
	_layers.layer_hover_requested.connect(_on_layer_hover)
	_layers.shape_visibility_set.connect(_on_shape_visibility_set)
	_layers.shape_visibility_batch_set.connect(_on_shape_visibility_batch_set)
	_layers.shape_preview_alpha_requested.connect(_on_shape_preview_alpha_requested)
	_layers.shape_rename_requested.connect(_on_shape_rename_requested)
	_layers.shape_reorder_requested.connect(_on_shape_reorder_requested)
	_layers.shape_move_to_layer_requested.connect(_on_shape_move_to_layer_requested)
	_layers.shapes_move_to_layer_requested.connect(_on_shapes_move_to_layer_requested)
	_layers.line_select_requested.connect(_on_layer_line_select)
	_layers.line_visibility_set.connect(_on_line_visibility_set)
	_layers.line_visibility_batch_set.connect(_on_line_visibility_batch_set)
	_layers.line_rename_requested.connect(_on_line_rename_requested)
	_layers.line_delete_requested.connect(_on_line_delete_requested)
	_layers.line_move_to_layer_requested.connect(_on_line_move_to_layer_requested)
	_layers.line_close_requested.connect(_on_line_close_requested)
	_layers.shape_open_path_requested.connect(_on_shape_open_path_requested)
	_layers.shape_outline_requested.connect(_on_shape_outline_requested)
	_layers.layer_border_update_requested.connect(_on_layer_border_update_requested)
	_layers.layer_border_simplify_requested.connect(_on_layer_border_simplify_requested)
	_layers.layer_border_color_requested.connect(_on_layer_border_color_requested)
	_layers.layer_border_settings_requested.connect(_show_outline_on_layer)
	_layers.layer_border_remove_requested.connect(_on_layer_border_remove_requested)
	_layers.layers_border_paste_requested.connect(_on_layers_border_paste_requested)
	_layers.shape_layer_border_excluded_requested.connect(_on_shape_layer_border_excluded_requested)
	_layers.shapes_layer_border_excluded_requested.connect(_on_shapes_layer_border_excluded)
	_layers.shape_tint_target_requested.connect(_on_shape_tint_target_requested)
	_layers.shape_side_requested.connect(_on_shape_side_requested)
	_layers.shape_use_parent_name_requested.connect(_on_shape_use_parent_name_requested)
	_layers.shape_copy_painting_requested.connect(_on_shape_copy_painting_requested)
	_layers.shape_paste_painting_requested.connect(_on_shape_paste_painting_requested)
	_layers.component_master_requested.connect(_on_component_master_requested)
	_layers.add_instance_requested.connect(_on_add_instance_requested)
	_layers.instance_swap_horizontal_requested.connect(_on_instance_swap_horizontal_requested)
	_layers.instance_unlocked_requested.connect(_on_instance_unlocked_requested)
	_layers.detach_instance_requested.connect(_on_detach_instance_requested)
	_layers.shape_component_master_requested.connect(_on_shape_component_master_requested)
	_layers.add_shape_instance_requested.connect(_on_add_shape_instance_requested)
	_layers.shape_instance_swap_horizontal_requested.connect(_on_shape_instance_swap_horizontal_requested)
	_layers.shape_instance_unlocked_requested.connect(_on_shape_instance_unlocked_requested)
	_layers.detach_shape_instance_requested.connect(_on_detach_shape_instance_requested)
	_layers.group_requested.connect(_on_group_requested)
	_layers.shapes_duplicate_requested.connect(_on_shapes_duplicate)
	_layers.shapes_delete_requested.connect(_on_shapes_delete)
	_layers.shapes_select_kind_requested.connect(_on_shapes_select_kind)
	_layers.shapes_outline_requested.connect(_on_shapes_outline)
	_layers.shapes_tint_target_requested.connect(_on_shapes_tint_target)
	_layers.shapes_paste_painting_requested.connect(_on_shapes_paste_painting)
	_layers.layers_select_all_requested.connect(_on_layers_select_all)
	_layers.layers_duplicate_requested.connect(_on_layers_duplicate)
	_layers.layers_delete_requested.connect(_on_layers_delete)
	_layers.layers_move_to_parent_requested.connect(_on_layers_move_to_parent)
	_layers.layers_border_add_requested.connect(_on_layers_border_add_requested)
	_layers.layers_opacity_requested.connect(_on_layers_opacity_requested)
	_layers.layers_color_tag_requested.connect(_on_layers_color_tag_requested)
	_layers.layers_color_tag_cleared.connect(_on_layers_color_tag_cleared)
	_layers.lines_delete_requested.connect(_on_lines_delete)
	_layers.lines_move_to_layer_requested.connect(_on_lines_move_to_layer)
	_filesystem.open_requested.connect(_do_open)
	_svg_tree_panel.selection_changed.connect(_on_svg_selection_changed)
	_svg_tree_panel.visibility_toggled.connect(_on_svg_visibility_toggled)
	_svg_tree_panel.lock_toggled.connect(_on_svg_lock_toggled)
	_svg_tree_panel.node_renamed.connect(_on_svg_renamed)
	_svg_tree_panel.delete_requested.connect(_on_svg_delete_requested)
	_svg_tree_panel.raise_requested.connect(_on_svg_raise_requested)
	_svg_tree_panel.lower_requested.connect(_on_svg_lower_requested)
	_svg_tree_panel.group_requested.connect(_on_svg_group_requested)
	_svg_tree_panel.ungroup_requested.connect(_on_svg_ungroup_requested)
	_svg_tree_panel.ungroup_all_requested.connect(_on_svg_ungroup_all_requested)
	_svg_tree_panel.node_hover_requested.connect(_on_svg_node_hover)
	_svg_tree_panel.node_hover_cleared.connect(_on_svg_node_hover_cleared)
	_svg_actions.paste_requested.connect(_paste_svg)
	_svg_actions.copy_requested.connect(_copy_as_svg)

	_filesystem.new_requested.connect(_new)
	_filesystem.refresh_requested.connect(_refresh_filesystem)
	_filesystem.rename_requested.connect(_on_fs_rename)
	_filesystem.delete_requested.connect(_on_fs_delete)
	_filesystem.duplicate_requested.connect(_on_fs_duplicate)
	_filesystem.copy_as_grid_requested.connect(_on_fs_copy_as_grid)
	_filesystem.update_grid_requested.connect(_on_fs_update_grid)
	_filesystem.render_category_requested.connect(_on_fs_render_category_requested)
	_filesystem.render_category_drop_requested.connect(_on_fs_category_drop)
	_filesystem.recycle_bin_requested.connect(_on_recycle_bin_requested)


## The SVG drawing workspace: Assets browser | tool column (Add/Line + arrange/grid actions, see
## ToolBar) | canvas column (the ModeBar of Vertex/Edge/Face/Shape/Curve/Layer modes docked on top of
## the canvas host; the bottom ContextDock under it holds every contextual panel) | Paint column (every painting tool grouped in one
## place — color swatch/history, Gradient/Pattern/Paint buttons, gradient stop editor, Paint
## Selection toggle — see PaintPanel) | right dock of collapsible sections (Layers — see
## DockSection) | Textures column (Textures panel + Reference image, stacked). The Paint column is
## plain and always-visible (like ToolBar itself), not a collapsible DockSection. Textures keeps its
## own dedicated column for width, but is itself a DockSection so a click minimizes the whole column
## to its header strip.
func _build_draw_view() -> HBoxContainer:
	var view := HBoxContainer.new()
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_theme_constant_override(&"separation", 0)

	var files_dock := _build_dock_column(200)
	var files_vb := VBoxContainer.new()
	files_vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	files_dock.add_child(files_vb)
	_filesystem = FileSystemPanel.new()
	_filesystem.size_flags_vertical = Control.SIZE_EXPAND_FILL
	files_vb.add_child(_filesystem)
	# SVG-only actions, pinned under the asset list -- hidden on a grid document (see
	# _apply_document_kind), and shrink-to-content so expanding it grows the column upward from the
	# bottom rather than stealing a fixed slice of the asset list.
	_svg_actions = SvgActionsPanel.new()
	_svg_actions_section = DockSection.new("SVG", _svg_actions, true, false)
	_svg_actions_section.visible = false
	files_vb.add_child(_svg_actions_section)
	view.add_child(files_dock)

	_toolbar = ToolBar.new()
	_toolbar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_child(_toolbar)

	# The canvas panel fills whatever leftover space sits between the left and right docks — it
	# grows/shrinks with the window and with docked columns collapsing/expanding. CanvasView paints
	# its own full-rect background (COLOR_CANVAS_BG), so no themed wrapper Control is needed.
	# CanvasView re-fits+centers itself on its own resize (see canvas_view.gd) — the grid panel is
	# always as big as the window has room for, never a hard-coded pixel size.
	# The canvas column: the six edit-mode buttons docked on top, then the host. It holds no minimum
	# height of its own (the host's is 0), so it never changes how tall the window must be.
	var canvas_col := VBoxContainer.new()
	canvas_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas_col.add_theme_constant_override(&"separation", 0)
	view.add_child(canvas_col)

	# Joins the toolbar's own exclusive ButtonGroup (as PaintPanel does) so one tool stays active app-wide.
	_mode_bar = ModeBar.new(_toolbar.button_group())
	canvas_col.add_child(_mode_bar)

	_canvas_host = Control.new()
	_canvas_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas_host.clip_contents = true
	canvas_col.add_child(_canvas_host)

	# Every contextual panel lives in this ONE dock under the canvas (CONTEXT_DOCK.md): operation pages
	# over tool-scoped options strips. It follows each adopted panel's own `visible` and hides itself while
	# none is showing, so it costs no canvas height when idle.
	_context_dock = ContextDock.new()
	canvas_col.add_child(_context_dock)

	_canvas = CanvasView.new()
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas_host.add_child(_canvas)
	# No _canvas_host.resized wiring needed — CanvasView re-fits itself on its own resize (see
	# canvas_view.gd's _notification/fit_to_available), which happens automatically whenever the
	# host resizes it via its full-rect anchors.
	var saved_cell_px := Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CANVAS_CELL_PX, SettingsKeys.DEFAULT_CANVAS_CELL_PX)
	_canvas_cell_px = saved_cell_px if saved_cell_px > 0 else SettingsKeys.DEFAULT_CANVAS_CELL_PX
	_canvas.set_base_cell_px(float(_canvas_cell_px))
	_canvas.set_texture_resolver(_tex_ws.library, _tex_ws.baker)
	_canvas.set_gradient_baker(_gradient_baker)
	var tile_grid_on := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_ENABLED, SettingsKeys.DEFAULT_TILE_GRID_ENABLED)
	var tile_grid_scale := Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_SCALE, SettingsKeys.DEFAULT_TILE_GRID_SCALE)
	_canvas.set_tile_grid(tile_grid_on, tile_grid_scale)

	var view_show_grid := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_GRID, SettingsKeys.DEFAULT_VIEW_SHOW_GRID)
	var view_show_edges := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_EDGES, SettingsKeys.DEFAULT_VIEW_SHOW_EDGES)
	var view_show_vertices := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_VERTICES, SettingsKeys.DEFAULT_VIEW_SHOW_VERTICES)
	var view_show_curve_handles := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_CURVE_HANDLES, SettingsKeys.DEFAULT_VIEW_SHOW_CURVE_HANDLES)
	var view_show_decimal_grid := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_DECIMAL_GRID, SettingsKeys.DEFAULT_VIEW_SHOW_DECIMAL_GRID)
	var view_show_seams := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_SEAMS, SettingsKeys.DEFAULT_VIEW_SHOW_SEAMS)
	_canvas.set_pref_grid(view_show_grid)
	_canvas.set_pref_edges(view_show_edges)
	_canvas.set_pref_vertices(view_show_vertices)
	_canvas.set_pref_curve_handles(view_show_curve_handles)
	_canvas.set_pref_decimal_grid(view_show_decimal_grid)
	_canvas.set_pref_seams(view_show_seams)

	_view_options = _toolbar.view_options()
	_view_options.set_state(view_show_grid, view_show_edges, view_show_vertices, view_show_curve_handles, tile_grid_on, view_show_decimal_grid, view_show_seams)
	_view_options.option_toggled.connect(_on_view_option_toggled)
	_view_options.tile_grid_scale_requested.connect(_open_tile_grid_popup)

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
	_chain_angle_panel.visible = false  # only shown in Edge/Curve mode, or the Gradient tool -- see _refresh_tool_ui

	_dup_scale_panel = DupScalePanel.new()
	_dup_scale_panel.decimal_grid_toggled.connect(_on_dup_scale_decimal_grid_toggled)
	_dup_scale_panel.visible = false  # only shown while Dup Scale is the active tool -- see _refresh_tool_ui
	_context_dock.add_strip(_dup_scale_panel)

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
	_curve_kind_panel.visible = false  # only shown in Curve mode -- see _refresh_tool_ui
	_context_dock.add_strip(_curve_kind_panel)

	_gradient_snap_panel = GradientSnapPanel.new()
	_gradient_snap_panel.set_angle_snap(_ctx.gradient_angle_snap)
	_gradient_snap_panel.angle_snap_toggled.connect(_on_gradient_angle_snap_toggled)
	_gradient_snap_panel.visible = false  # only shown while the Gradient tool is active -- see _refresh_tool_ui
	_context_dock.add_strip(_gradient_snap_panel)
	# The angle pickers hug the dock's right end, so they are adopted last (strips sit in adoption order).
	_context_dock.add_strip(_chain_angle_panel)

	_svg_filter_panel = SvgFilterPanel.new()
	_svg_filter_panel.criteria_changed.connect(_apply_svg_filter_criteria)
	_svg_filter_panel.rescope_requested.connect(_on_svg_filter_rescope_requested)
	_svg_filter_panel.reset_requested.connect(_on_svg_filter_reset_requested)
	_svg_filter_panel.isolate_toggled.connect(_on_svg_filter_isolate_toggled)
	_svg_filter_panel.close_requested.connect(_on_svg_filter_close_requested)
	_svg_filter_panel.visible = false  # only shown while the SVG toolbar's Filter button is pressed -- see _on_svg_filter_toggled
	_context_dock.add_page(_svg_filter_panel)

	_grid_filter_panel = GridFilterPanel.new()
	_grid_filter_panel.criteria_changed.connect(_apply_grid_filter_criteria)
	_grid_filter_panel.rescope_requested.connect(_on_grid_filter_rescope_requested)
	_grid_filter_panel.reset_requested.connect(_on_grid_filter_reset_requested)
	_grid_filter_panel.isolate_toggled.connect(_on_grid_filter_isolate_toggled)
	_grid_filter_panel.close_requested.connect(_on_grid_filter_close_requested)
	_grid_filter_panel.visible = false  # only shown while the grid toolbar's Filter button is pressed -- see _on_grid_filter_toggled
	_context_dock.add_page(_grid_filter_panel)

	_simplify_panel = ShapeSimplifyPanel.new()
	_simplify_panel.strength_changed.connect(_on_simplify_strength_changed)
	_simplify_panel.apply_requested.connect(_on_simplify_apply_requested)
	_simplify_panel.cancel_requested.connect(_on_simplify_cancelled)
	_simplify_panel.close_requested.connect(_on_simplify_cancelled)
	_simplify_panel.visible = false  # only shown while the grid toolbar's Simplify button is pressed -- see _on_simplify_toggled
	_context_dock.add_page(_simplify_panel)

	_fit_panel = FitCanvasPanel.new()
	_fit_panel.params_changed.connect(_on_fit_params_changed)
	_fit_panel.apply_requested.connect(_on_fit_apply_requested)
	_fit_panel.cancel_requested.connect(_on_fit_cancelled)
	_fit_panel.close_requested.connect(_on_fit_cancelled)
	_fit_panel.visible = false  # only shown while the grid toolbar's Fit button is pressed -- see _on_fit_toggled
	_context_dock.add_page(_fit_panel)

	_lb_panel = LayerBorderPanel.new()
	_lb_panel.changed.connect(_on_lb_panel_changed)
	_lb_panel.preview_requested.connect(_on_lb_preview_requested)
	_lb_panel.ring_color_pressed.connect(_on_lb_ring_color_pressed)
	_lb_panel.clear_exclusions_requested.connect(_on_lb_clear_exclusions)
	_lb_panel.apply_requested.connect(_on_lb_apply)
	_lb_panel.copy_style_requested.connect(_on_lb_copy_style)
	_lb_panel.paste_style_requested.connect(_on_lb_paste_style)
	_lb_panel.remove_requested.connect(_on_lb_remove)
	_lb_panel.cancel_requested.connect(_on_lb_cancel)
	_lb_panel.close_requested.connect(_on_lb_cancel)
	_lb_panel.visible = false  # only shown while a layer's border settings are open -- see _open_layer_border_panel
	_context_dock.add_page(_lb_panel)

	_ctx.stroke_default_width_px = float(Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_STROKE_DEFAULT_WIDTH_PX_MILLI, SettingsKeys.DEFAULT_STROKE_DEFAULT_WIDTH_PX_MILLI)) / 1000.0
	_ctx.stroke_default_align = Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_STROKE_DEFAULT_ALIGN, SettingsKeys.DEFAULT_STROKE_DEFAULT_ALIGN)
	_ctx.stroke_default_join = Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_STROKE_DEFAULT_JOIN, SettingsKeys.DEFAULT_STROKE_DEFAULT_JOIN)
	_ctx.stroke_default_color = Settings.get_color(SettingsKeys.SECTION_UI, SettingsKeys.UI_STROKE_DEFAULT_COLOR, SettingsKeys.DEFAULT_STROKE_DEFAULT_COLOR)
	_ctx.line_default_width_px = float(Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LINE_DEFAULT_WIDTH_PX_MILLI, SettingsKeys.DEFAULT_LINE_DEFAULT_WIDTH_PX_MILLI)) / 1000.0
	_ctx.line_default_join = Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LINE_DEFAULT_JOIN, SettingsKeys.DEFAULT_LINE_DEFAULT_JOIN)
	_ctx.line_default_cap = Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LINE_DEFAULT_CAP, SettingsKeys.DEFAULT_LINE_DEFAULT_CAP)
	_ctx.line_default_color = Settings.get_color(SettingsKeys.SECTION_UI, SettingsKeys.UI_LINE_DEFAULT_COLOR, SettingsKeys.DEFAULT_LINE_DEFAULT_COLOR)
	_stroke_edit = StrokeEditSession.new(_ctx)
	_outline_panel = OutlinePanel.new()
	_push_outline_scale()
	_outline_panel.set_width(_ctx.px_to_cells(_ctx.stroke_default_width_px))
	_outline_panel.set_align(_ctx.stroke_default_align)
	_outline_panel.set_join(_ctx.stroke_default_join)
	_outline_panel.set_cap(_ctx.line_default_cap)
	_outline_panel.set_color(_ctx.stroke_default_color)
	_outline_panel.width_previewed.connect(_on_stroke_width_previewed)
	_outline_panel.width_committed.connect(_on_stroke_width_committed)
	_outline_panel.align_picked.connect(_on_stroke_align_picked)
	_outline_panel.join_picked.connect(_on_stroke_join_picked)
	_outline_panel.cap_picked.connect(_on_stroke_cap_picked)
	_outline_panel.color_swatch_pressed.connect(_on_stroke_color_swatch_pressed)
	_outline_panel.add_requested.connect(_on_outline_add_requested)
	_outline_panel.remove_requested.connect(_on_stroke_remove_requested)
	_outline_panel.expand_requested.connect(_on_outline_expand_requested)
	_outline_panel.scope_picked.connect(_on_outline_scope_picked)
	_outline_panel.layer_apply_requested.connect(_on_outline_layer_apply)
	_outline_panel.layer_settings_requested.connect(_on_outline_layer_settings)
	_outline_panel.layer_remove_requested.connect(_on_outline_layer_remove)
	_outline_panel.wrap_picked.connect(_on_outline_wrap_picked)
	_outline_panel.close_requested.connect(_on_outline_close_requested)
	_outline_panel.visible = false  # only shown while the grid toolbar's Outline button is pressed -- see _on_outline_toggled
	# Parented into _paint_panel.outline_slot() once the Paint column is built below.

	_subtract_panel = ShapeSubtractPanel.new()
	_subtract_panel.min_area_changed.connect(_on_subtract_min_area_changed)
	_subtract_panel.pick_toggled.connect(_on_subtract_pick_toggled)
	_subtract_panel.apply_requested.connect(_on_subtract_apply_requested)
	_subtract_panel.cancel_requested.connect(_on_subtract_cancelled)
	_subtract_panel.close_requested.connect(_on_subtract_cancelled)
	_subtract_panel.visible = false  # only shown while the grid toolbar's Subtract button is pressed -- see _on_subtract_toggled
	_context_dock.add_page(_subtract_panel)

	_target_panel = TargetPickPanel.new()
	_target_panel.pick_toggled.connect(_on_target_pick_toggled)
	_target_panel.option_toggled.connect(_on_target_option_toggled)
	_target_panel.apply_requested.connect(_on_target_apply_requested)
	_target_panel.cancel_requested.connect(_on_target_cancelled)
	_target_panel.close_requested.connect(_on_target_cancelled)
	_target_panel.visible = false  # only shown while a target-op toolbar button is pressed -- see _open_target_op
	_context_dock.add_page(_target_panel)

	_svg_colors_panel = SvgColorsPanel.new()
	_svg_colors_panel.repaint_requested.connect(_on_svg_colors_repaint_requested)
	_svg_colors_panel.isolate_toggled.connect(_on_svg_colors_isolate_toggled)
	_svg_colors_panel.close_requested.connect(_on_svg_colors_close_requested)
	_svg_colors_panel.highlight_requested.connect(_on_svg_colors_highlight_requested)
	_svg_colors_panel.visible = false  # only shown while the SVG toolbar's Colors button is pressed -- see _on_svg_colors_toggled
	_context_dock.add_page(_svg_colors_panel)

	_color_bar = ColorBar.new()

	_gradient_panel = GradientPanel.new()
	_gradient_panel.set_baker(_gradient_baker)
	_gradient_panel.kind_changed.connect(_on_gradient_panel_kind_changed)
	_gradient_panel.reverse_requested.connect(_on_gradient_panel_reverse_requested)
	_gradient_panel.stop_add_requested.connect(_on_gradient_panel_stop_add_requested)
	_gradient_panel.stop_remove_requested.connect(_on_gradient_panel_stop_remove_requested)
	_gradient_panel.stop_move_requested.connect(_on_gradient_panel_stop_move_requested)
	_gradient_panel.stop_offset_previewed.connect(_on_gradient_panel_offset_previewed)
	_gradient_panel.stop_offset_committed.connect(_on_gradient_panel_offset_committed)
	_gradient_panel.stop_color_previewed.connect(_on_gradient_panel_color_previewed)
	_gradient_panel.stop_color_committed.connect(_on_gradient_panel_color_committed)
	_gradient_panel.handles_transparent_toggled.connect(_on_gradient_handles_transparent_toggled)
	_gradient_panel.handles_transparent_on_approach_toggled.connect(_on_gradient_handles_transparent_on_approach_toggled)
	var gradient_handles_transparent_on := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_HANDLES_TRANSPARENT, SettingsKeys.DEFAULT_GRADIENT_HANDLES_TRANSPARENT)
	var gradient_handles_transparent_on_approach_on := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_HANDLES_TRANSPARENT_ON_APPROACH, SettingsKeys.DEFAULT_GRADIENT_HANDLES_TRANSPARENT_ON_APPROACH)
	_gradient_panel.set_handle_transparency_state(gradient_handles_transparent_on, gradient_handles_transparent_on_approach_on)
	_canvas.set_gradient_handles_fully_transparent(gradient_handles_transparent_on)
	_canvas.set_gradient_handles_transparent_on_approach(gradient_handles_transparent_on_approach_on)
	_gradient_panel.set_editing_enabled(false)  # nothing selected yet -- see _refresh_use_gradient_checkbox

	# Paint column: every painting tool grouped in one place, right after the canvas. Doesn't own
	# ColorBar/GradientPanel -- they're parented into its slots here, keeping every existing setter/
	# signal wire above untouched.
	_paint_panel = PaintPanel.new()
	_paint_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_paint_panel.color_slot().add_child(_color_bar)
	_paint_panel.gradient_slot().add_child(_gradient_panel)
	_paint_panel.outline_slot().add_child(_outline_panel)
	_paint_panel.action_selected.connect(_on_toolbar)
	_paint_panel.vertex_paint_requested.connect(_apply_vertex_color_to_selection)
	_paint_panel.vertex_clear_requested.connect(_clear_vertex_color_selection)
	_paint_panel.use_gradient_toggled.connect(_on_use_gradient_toggled)
	var use_gradient_default := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_USE_GRADIENT, SettingsKeys.DEFAULT_GRADIENT_USE_GRADIENT)
	_paint_panel.set_use_gradient_state(false, use_gradient_default)  # false: nothing selected yet
	view.add_child(_paint_panel)

	# Right dock: collapsible DockSections, each remembering its state via Settings.
	_layers_col = _build_dock_column(250)
	view.add_child(_layers_col)
	# The grip lives inside the column (hidden with it by the ribbon toggle); dragging it sets the
	# column's width floor, which the Layers grid view reflows to (.claude/docs/LAYERS_PANEL.md).
	var right_hb := HBoxContainer.new()
	right_hb.add_theme_constant_override(&"separation", 0)
	_layers_col.add_child(right_hb)
	right_hb.add_child(DockResizeHandle.new(_layers_col, 250.0, "layers"))
	var right_vb := VBoxContainer.new()
	right_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_hb.add_child(right_vb)
	_layers = LayersPanel.new()
	_layers.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_grid_layers_section = DockSection.new("Layers", _layers, true, true)
	right_vb.add_child(_grid_layers_section)
	# The SVG kind's node tree shares this column, one section swapped for the other by
	# _apply_document_kind -- the two models have nothing in common to merge into one panel.
	_svg_tree_panel = SvgTreePanel.new()
	_svg_tree_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_svg_layers_section = DockSection.new("SVG Nodes", _svg_tree_panel, true, true)
	_svg_layers_section.visible = false
	right_vb.add_child(_svg_layers_section)

	# Textures keeps its own dock column (it wants the width for thumbnails), but is a DockSection
	# so the whole column minimizes to its header strip when collapsed. Reference image lives at the
	# bottom of this same column now (swapped with Outline, moved off the right dock).
	_textures_col = _build_dock_column(160)  # floor only — width otherwise auto-fits content
	view.add_child(_textures_col)
	var textures_vb := VBoxContainer.new()
	_textures_col.add_child(textures_vb)
	# "Paint as Texture" trigger sits above the recipe list -- see ui/texture_apply_bar.gd. Texture
	# is a fully independent overlay now (2026-08-18), not a third Paint-column accordion section.
	_texture_apply_bar = TextureApplyBar.new()
	textures_vb.add_child(_texture_apply_bar)
	_texture_apply_bar.apply_pressed.connect(_apply_texture_to_selection)
	_textures = TexturePanel.new()
	_textures.embedded = true
	textures_vb.add_child(DockSection.new("Textures", _textures, true, true, "textures_column"))
	_reference = ReferencePanel.new()
	textures_vb.add_child(DockSection.new("Reference image", _reference, false))

	return view


## One dock column's outer panel: a width floor (columns auto-fit content beyond it) and
## full-row-height stretch, shared by Files/right/Textures (and the Textures workspace's own
## right dock) so every column follows the same construction instead of ad hoc literals per site.
func _build_dock_column(min_width: float) -> PanelContainer:
	var col := PanelContainer.new()
	col.custom_minimum_size = Vector2(min_width, 0)
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return col


## Applies each column's persisted visibility to itself and its ribbon button. Called once, after
## _build_draw_view has constructed _layers_col/_textures_col (the ribbon buttons
## themselves are built earlier, in _build_file_bar, before those columns exist).
func _wire_dock_column_toggles() -> void:
	var layers_shown := Settings.get_bool(SettingsKeys.SECTION_UI, StringName(SettingsKeys.UI_DOCK_COLUMN_VISIBLE_PREFIX + "layers"), true)
	_layers_col.visible = layers_shown
	_layers_col_btn.button_pressed = layers_shown
	# Textures defaults OFF (Layers stays on) — new-install starting state; any prior choice
	# a user already made is still respected via Settings.
	var textures_shown := Settings.get_bool(SettingsKeys.SECTION_UI, StringName(SettingsKeys.UI_DOCK_COLUMN_VISIBLE_PREFIX + "textures"), false)
	_textures_col.visible = textures_shown
	_textures_col_btn.button_pressed = textures_shown


func _set_dock_column_visible(col: PanelContainer, shown: bool, slug: String) -> void:
	col.visible = shown
	Settings.set_bool(SettingsKeys.SECTION_UI, StringName(SettingsKeys.UI_DOCK_COLUMN_VISIBLE_PREFIX + slug), shown)


func _on_layers_col_toggled() -> void:
	_set_dock_column_visible(_layers_col, _layers_col_btn.button_pressed, "layers")


func _on_textures_col_toggled() -> void:
	_set_dock_column_visible(_textures_col, _textures_col_btn.button_pressed, "textures")


## The Textures workspace (ribbon-toggled): a node-graph editor for the active recipe, plus its
## own recipe-list dock (the same TexturePanel component the draw view uses for paint-picking) —
## click a row or its ✎ to load that recipe into the graph editor, "New texture…" creates+loads a
## blank one. Edits autosave straight into the (game-wide) TextureLibrary — see TextureGraphEditor.
func _build_textures_view() -> HBoxContainer:
	var view := HBoxContainer.new()
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_theme_constant_override(&"separation", 0)

	_texture_graph = TextureGraphEditor.new()
	view.add_child(_texture_graph)

	var right := _build_dock_column(250)
	view.add_child(right)
	var right_vb := VBoxContainer.new()
	right.add_child(right_vb)
	_textures_dock = TexturePanel.new()
	_textures_dock.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vb.add_child(_textures_dock)

	# Live preview of the recipe being edited, pinned below the recipe list — moved out of the graph
	# editor's header bar (see TextureGraphEditor.get_preview_control) so the toolbar stays compact.
	right_vb.add_child(ThemeProvider.make_divider())
	right_vb.add_child(ThemeProvider.make_header("Preview"))
	var preview_host := CenterContainer.new()
	preview_host.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	preview_host.add_child(_texture_graph.get_preview_control())
	right_vb.add_child(preview_host)

	return view


func _build_file_bar() -> PanelContainer:
	var bar := PanelContainer.new()
	var hb := HBoxContainer.new()
	bar.add_child(hb)

	var view_group := ButtonGroup.new()
	_draw_btn = _view_button("Draw", view_group, func() -> void: _set_view(View.DRAW))
	_draw_btn.button_pressed = true
	hb.add_child(_draw_btn)
	_tex_btn = _view_button("Textures", view_group, func() -> void: _set_view(View.TEXTURES))
	hb.add_child(_tex_btn)
	hb.add_child(VSeparator.new())

	hb.add_child(_file_button("New", _new))
	hb.add_child(_file_button("Import", _open))
	hb.add_child(_file_button("Open SVG", _open_svg))
	hb.add_child(_file_button("Paste as Grid", _paste_svg_as_grid))
	hb.add_child(_file_button("Save Copy", _save_as))

	# Splitter separates the file actions above from Settings -- opens the single Settings popup
	# (General/Atlas Export/Display/Keyboard Shortcuts, each an expandable DockSection).
	hb.add_child(VSeparator.new())
	hb.add_child(_file_button("Settings", _open_settings))

	# Whole-column show/hide for the Draw workspace's docks — coarser than each column's own
	# DockSection collapse (which only shrinks to a header strip, not zero width). An expand-fill
	# spacer either side of the group (this one, plus name_box's own below) roughly centers it in
	# the bar. Wired up in _wire_dock_column_toggles once _build_draw_view has built the columns.
	hb.add_child(VSeparator.new())
	var col_spacer := Control.new()
	col_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(col_spacer)
	# Explicit width floor: the pressed/hover_pressed accent stylebox (_view_button) pads more than
	# the engine's default normal-state Button stylebox, so a button whose minimum size gets computed
	# while unpressed (e.g. Textures, which defaults to hidden — see _wire_dock_column_toggles) can
	# end up a few px too narrow once it switches to the accent style, clipping the label
	# ("Textures" -> "Textur"). A shared floor wide enough for the longest label ("Textures")
	# sidesteps the mismatch regardless of which state sized it first.
	_layers_col_btn = _view_button("Layers", null, _on_layers_col_toggled)
	_layers_col_btn.custom_minimum_size.x = 92.0
	hb.add_child(_layers_col_btn)
	_textures_col_btn = _view_button("Textures", null, _on_textures_col_toggled)
	_textures_col_btn.custom_minimum_size.x = 92.0
	hb.add_child(_textures_col_btn)

	# Name + size sit together at the far right — the size chip reads the document's actual
	# computed export bounds (see _update_title), never the filename, so the two can't silently
	# disagree (F3).
	var name_box := HBoxContainer.new()
	name_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_box.alignment = BoxContainer.ALIGNMENT_END
	name_box.add_theme_constant_override(&"separation", 8)
	_size_label.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	name_box.add_child(_size_label)
	name_box.add_child(_name_label)
	hb.add_child(name_box)
	return bar


## A ribbon workspace-switch toggle — accent-highlighted when active, like ToolBar's tool buttons.
func _view_button(text: String, group: ButtonGroup, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_group = group
	b.focus_mode = Control.FOCUS_NONE
	# Pad the accent style to match a normal button's text inset, so the active toggle's label keeps
	# the same width/position as the inactive one (no jump, no clipped "Draw" -> "Dra").
	var active := ThemeProvider.make_tool_active_style()
	active.content_margin_left = 10.0
	active.content_margin_right = 10.0
	active.content_margin_top = 4.0
	active.content_margin_bottom = 4.0
	b.add_theme_stylebox_override(&"pressed", active)
	b.add_theme_stylebox_override(&"hover_pressed", active)
	b.pressed.connect(cb)
	return b


## Switches the central+docked area between the Draw workspace (canvas + tool column + Layers/
## Color/Texture-pick/Reference dock) and the Textures workspace (node-graph editor + recipe-list
## dock). Entering Textures with nothing loaded yet auto-loads the first library entry, if any.
func _set_view(view: int) -> void:
	_draw_view.visible = view == View.DRAW
	_textures_view.visible = view == View.TEXTURES
	_draw_btn.button_pressed = view == View.DRAW
	_tex_btn.button_pressed = view == View.TEXTURES
	if view == View.TEXTURES and not _tex_ws.has_open_recipe() and _tex_ws.library.size() > 0:
		_tex_ws.edit_recipe(_tex_ws.library.ids()[0])


func _build_dialogs() -> void:
	var proj_filter := PackedStringArray(["*.svgart ; SVG Editor project"])
	_save_dialog = _make_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, "Save a copy", proj_filter)
	_save_dialog.file_selected.connect(_on_save_path)
	_open_dialog = _make_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, "Import .svgart file", proj_filter)
	_open_dialog.file_selected.connect(_on_open_path)
	var svg_filter := PackedStringArray(["*.svg ; Scalable Vector Graphics"])
	_svg_open_dialog = _make_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, "Open SVG file", svg_filter)
	_svg_open_dialog.file_selected.connect(_on_open_svg_path)


func _make_file_dialog(mode: FileDialog.FileMode, title: String, filters: PackedStringArray) -> FileDialog:
	var fd := FileDialog.new()
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.file_mode = mode
	fd.title = title
	fd.filters = filters
	fd.use_native_dialog = false
	fd.size = Vector2i(900, 600)
	add_child(fd)
	return fd


func _setup_tools() -> void:
	_ctx.selection = _selection
	_ctx.svg_selection = _svg_selection
	_canvas.set_svg_selection(_svg_selection)
	_ctx.canvas = _canvas
	_ctx.history = _history
	_ctx.color = _color_bar.get_paint_color()
	_ctx.gradient_kind = Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_KIND, FaceGradient.Kind.LINEAR)
	_ctx.model_changed.connect(_after_model_change)
	_ctx.ui_state_provider = _capture_ui_state  # rides along in every undo entry -- see _apply_ui_state
	_ctx.deselected_empty_click.connect(_layers.clear_selection)
	_flat_recolor_session = RecolorSession.new(_ctx)
	_gradient_edit = GradientEditSession.new(_ctx)
	_tools = ToolController.new(_ctx)
	_tools.connect_canvas(_canvas)
	_tools.deactivate_all()  # no mode/tool active at boot -- canvas is pan/zoom-only until picked
	_tools.changed.connect(_refresh_tool_ui)
	_tools.add_tool().shape_type_changed.connect(_on_add_shape_type_changed)
	_tools.add_tool().shape_added.connect(_on_shape_created)
	_tools.add_tool().set_shape_type(Settings.get_int(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_ADD_SHAPE, ShapeTypes.Type.SQUARE))
	_tools.gradient_handle_tool().gradient_target_changed.connect(_on_gradient_target_changed)
	_tools.dup_scale_tool().duplicated.connect(_on_dup_scale_duplicated)
	_refresh_tool_ui()


## Creates the TextureWorkspace coordinator — it loads the (game-wide, not per-document) texture
## library, starts the offscreen baker, and later (attach_ui) wires both recipe docks + the graph
## editor. See CLAUDE.md "Texturized colors".
func _setup_textures() -> void:
	_tex_ws = TextureWorkspace.new(AUTOSAVE_DELAY_SEC)
	add_child(_tex_ws)
	_tex_ws.repaint_needed.connect(_on_texture_repaint)
	_tex_ws.open_requested.connect(func() -> void: _set_view(View.TEXTURES))
	_tex_ws.recipe_deleted.connect(_on_pattern_recipe_deleted)
	_tex_ws.set_context(_ctx)


## A recipe's pixels or the marker registry changed — repaint canvas faces using it.
func _on_texture_repaint() -> void:
	_canvas.queue_redraw()


## TextureWorkspace.recipe_deleted — unlinks any face in the *currently open* document from the
## deleted recipe; a document that isn't open right now just degrades gracefully to flat fill next
## time it's opened/exported, same as a dangling/missing link already does.
## The snapshot is taken up front but pushed only if a face was actually unlinked -- deleting a
## recipe nothing in this document uses must not leave a dead undo step. Undoing restores links to a
## recipe the (game-wide) library no longer holds, which is fine: a dangling link already degrades to
## flat fill, per this function's own contract above.
func _on_pattern_recipe_deleted(id: int) -> void:
	if _doc == null:
		return
	var snapshot := _ctx.make_entry()
	var touched := false
	for fid in _doc.faces.ids():
		var f := _doc.faces.get_face(fid)
		if f != null and f.pattern_recipe == id:
			_doc.faces.clear_pattern(fid)
			touched = true
	if _ctx.pattern_recipe == id:
		_ctx.pattern_recipe = -1
	if touched:
		_history.push(snapshot)
		_doc.emit_changed()
		_mark_dirty()


## Creates the AtlasExportCoordinator — full wiring (the dialog, built by _build_ui) happens later
## via setup(). See CLAUDE.md "Atlas Export".
func _setup_atlas_export() -> void:
	_atlas_export = AtlasExportCoordinator.new()
	add_child(_atlas_export)


## Loads the single asset store once at boot — every asset lives resident in memory from here on
## (see AssetStore/AssetStoreIO). A missing file (first run) is a valid empty store; a genuine
## parse error just logs and starts empty too — there's nothing else to do this early at boot.
func _load_store() -> void:
	var loaded := AssetStoreIO.open(_store_path())
	if loaded == null:
		DebugLog.line("[io] asset store FAILED to parse %s -- starting empty" % _store_path())
		loaded = AssetStore.new()
	_store = loaded


func _setup_autosave() -> void:
	_doc_saver = Autosaver.new(_write_current, AUTOSAVE_DELAY_SEC)
	add_child(_doc_saver)
	_export_saver = Autosaver.new(_run_export, 1.0)  # delay unused -- flush() only ever called
	add_child(_export_saver)  # explicitly (status bar click / Ctrl+E), never on a timer -- Timer
	# rejects a wait_time of 0 (ERROR: "Time should be greater than zero"), so this must stay > 0
	# even though _export_saver's timer itself never starts (see the two flush() call sites)


## Marks the document dirty (fast, ~1s debounced disk save) and flags the atlas export as pending --
## export itself no longer auto-fires; it only runs when the user forces a flush (status bar click
## or Ctrl+E), so the game-facing atlas can lag the doc until they ask for it.
func _mark_dirty() -> void:
	_doc_saver.mark_dirty()
	_export_saver.dirty = true
	_status.set_export_pending(true)


func _new_document() -> void:
	_save()  # flush first — the outgoing doc may itself be an unwritten untitled that _mint_key must see
	var doc := AssetDocument.new()  # tile_period defaults to 0 (freeform/infinite) — no Settings seed
	doc.px_per_cell = Settings.get_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_PX_PER_CELL, SettingsKeys.DEFAULT_PX_PER_CELL)
	doc.curved_faces = Settings.get_bool(SettingsKeys.SECTION_EXPORT, SettingsKeys.EXPORT_CURVED_FACES, SettingsKeys.DEFAULT_CURVED_FACES)
	var key := _mint_key(doc, "untitled")
	_adopt_new_asset(doc, key)
	DebugLog.line("[doc] new (tile_period=%d, %d px/cell)" % [_doc.tile_period, _doc.px_per_cell])


## A new asset's store key, free of any asset or folder, with `doc.name` set to follow it: `base`, or
## "base-2", "base-3"... on a collision. An SVG doc's key ends with its hidden suffix AFTER the number
## ("vic-2_svg") while its name stays the shown "vic-2" (SvgAssetKey). Nothing is inserted yet -- autosave
## needs a key to write to, but nothing persists until the first edit or import. The one place a new
## asset gets its key.
func _mint_key(doc: AssetDocument, base: String) -> String:
	var svg := doc.is_svg()
	var key := _store.unique_key(base, SvgAssetKey.SUFFIX if svg else "")
	doc.name = SvgAssetKey.doc_name(key, svg)
	return key


## Seeds a freshly minted asset into the store and switches to it, with its Assets-panel row revealed
## (section and folders expanded, scrolled into view, highlighted as active). Without the seed a New
## asset had no row at all until its first edit landed an autosave.
func _adopt_new_asset(doc: AssetDocument, key: String) -> void:
	_store.serialize(key, doc)
	if _filesystem != null:
		_filesystem.reveal(key)
	_adopt_document(doc, key)
	_mark_dirty()  # the seeded entry still needs to land in the store file for real


## Swaps the incoming document in as the active one — the shared reset used by _new_document and
## _do_open: flushes the outgoing doc's pending autosave first, then rebinds ctx/canvas and re-syncs
## history/selection and every panel.
func _adopt_document(doc: AssetDocument, key: String) -> void:
	_save()  # flush any pending autosave for the outgoing doc before it's replaced
	_doc = doc
	_ctx.doc = doc
	_history.clear()
	_selection.clear()
	_current_key = key
	_doc_saver.dirty = false
	_layers.set_asset_key(key)
	_refresh_for_document()
	_refresh_filesystem()
	# Deferred: the very first adopt runs while the window is still being laid out at boot, and a
	# popup opened that early has nothing to center on.
	_prompt_orphan_cleanup.call_deferred()


## Re-scans the open document for stray geometry (OrphanScan) and pushes the result to the canvas's
## red Vertex/Edge-mode marks. Cheap and linear, so it runs after EVERY model change -- undo/redo
## included, which is what brings the marks back when the user undoes a Clear Up.
func _refresh_orphans() -> void:
	_orphans = OrphanScan.scan(_doc)
	_canvas.set_orphans(_orphans)


## Offered once per adopted asset when it carries stray geometry. Advisory only: dismissing it changes
## nothing, and the red marks stay for the user to clean up by hand.
func _prompt_orphan_cleanup() -> void:
	if _doc == null or OrphanScan.is_clean(_orphans):
		return
	DebugLog.line("[orphans] found %d edge(s), %d vertex(es) in %s" % [(_orphans["edges"] as Array).size(), (_orphans["vertices"] as Array).size(), _current_key])
	_orphan_dialog.open((_orphans["edges"] as Array).size(), (_orphans["vertices"] as Array).size())


## "Clear Up": one undo step, so Ctrl+Z restores the stray geometry (and, via _after_model_change, its
## red marks) for a manual cleanup. Precondition-checked BEFORE begin_change so a no-op pushes no dead
## step.
func _on_orphan_cleanup_confirmed() -> void:
	if _doc == null or OrphanScan.is_clean(OrphanScan.scan(_doc)):
		return
	_ctx.begin_change()
	var removed := OrphanScan.clear(_doc)
	_ctx.end_change()
	for eid in (removed["edges"] as Array):
		_selection.remove(SelectionModel.Kind.EDGE, int(eid))
	for vid in (removed["vertices"] as Array):
		_selection.remove(SelectionModel.Kind.VERTEX, int(vid))
	DebugLog.line("[orphans] cleared %d edge(s), %d vertex(es)" % [(removed["edges"] as Array).size(), (removed["vertices"] as Array).size()])


## The whole-document UI refresh — run whenever a new document is adopted (see _adopt_document).
func _refresh_for_document() -> void:
	# A stale Gradient-tool target (or GradientPanel seed) from the PREVIOUS document would otherwise
	# point at a face id that means nothing in the new one -- more likely to bite now that selection
	# changes auto-activate the Gradient tool (see _sync_paint_target_from_selection). Same reasoning
	# for the Layers panel's own preview-alpha maps: layer/face ids restart from 0/1 in every new
	# AssetDocument, so a stale entry would otherwise silently re-apply to an unrelated element.
	_close_layer_border_panel()  # FIRST: _set_active_layer below must not retarget it across a document swap
	_tools.deactivate_all()
	_gradient_panel_face_id = -1
	_canvas.clear_preview_alpha()
	_layers.clear_preview_alpha()
	_painting_clipboard = {}
	_layers.has_painting_clipboard = false
	_set_active_layer(_top_layer())
	_canvas.set_document(_doc)
	_refresh_orphans()
	_canvas.frame_default_view(_canvas_host.size)
	_refresh_layers()
	_refresh_status()
	_refresh_reference()
	_update_title()
	_apply_document_kind()
	_refresh_mirror_shape_enabled()
	_refresh_flip_shape_enabled()
	_refresh_make_shape_enabled()
	_refresh_merge_vertices_enabled()
	_refresh_split_enabled()
	_refresh_hull_enabled()
	_refresh_bridge_enabled()
	_refresh_grow_enabled()
	_refresh_subtract_enabled()
	_refresh_simplify_enabled()
	_refresh_fit_enabled()
	_sync_paint_target_from_selection()  # new doc/switch always starts with an empty selection -- collapses+disables the Paint column


## Adapts the UI to the open document's KIND -- the single branch point for "which model is this?",
## deliberately placed inside _refresh_for_document because _adopt_document funnels every new / open
## / import / switch through it. See .claude/docs/SVG_ASSETS.md.
##
## The toolbar swaps whole tool columns: every grid tool speaks points/edges/faces and is inert
## against a node tree, and the SVG kind has one selection tool rather than six modes.
## _tools.deactivate_all() has already run by this point, which also collapses the tool-scoped
## options strips (Curve, Dup Scale, Gradient Snap) for free -- their visibility is driven by the
## active tool, and there is none. An SVG document then arms its own tool, since with a single tool
## there is nothing for the user to choose between and no reason to make them pick it first.
func _apply_document_kind() -> void:
	var is_svg := _doc != null and _doc.is_svg()
	_close_svg_filter()  # a pinned scope from the old document makes no sense here
	_close_svg_colors()  # same reason
	# Unlike the tool-scoped Curve/Dup Scale/Gradient panels (already collapsed for free by
	# deactivate_all() above), the grid Filter panel is a PERSISTENT overlay with no tool driving its
	# visibility, so it needs its own explicit close here -- same reason as the SVG pair above.
	_close_grid_filter()
	# cancel() (not the panel-close path's own flush()) BEFORE closing -- a live width/colour drag
	# must be abandoned, not committed, once the document underneath it is about to be swapped
	# (same reasoning _cancel_live_sessions applies before undo/redo replaces the document).
	_stroke_edit.cancel()
	_close_outline()  # the Paint column's Outline section: persistent like the Filter, acts on grid faces
	_outline_scope = OutlinePanel.Scope.SHAPE  # a new document starts the scope rule afresh
	_outline_scope_held = false
	_outline_mode_seen = -2
	_outline_panel.set_scope(OutlinePanel.Scope.SHAPE)
	# The grid op pages of the dock act on grid geometry, so every one of them is meaningless on an SVG
	# doc and each holds a now-stale plan/scope. (_close_grid_filter above already ran; this closes
	# the rest.)
	_close_op_pages()
	_toolbar.set_kind(is_svg)
	var strip_flipped := _mode_bar.visible == is_svg
	_mode_bar.visible = not is_svg  # an SVG document has no edit modes -- see ToolBar's own short SVG column
	if strip_flipped:
		_reframe_after_layout()
	if is_svg:
		_tools.set_active(ToolController.Id.SVG_SELECT)
	if _grid_layers_section != null:
		_grid_layers_section.visible = not is_svg
	if _svg_layers_section != null:
		_svg_layers_section.visible = is_svg
	if _svg_actions_section != null:
		_svg_actions_section.visible = is_svg
	_svg_selection.clear()
	_refresh_svg_tree()


## Showing or hiding the Mode bar (a grid <-> SVG switch) changes the canvas host's height, but the
## framing _refresh_for_document just did read the OLD height -- containers lay out a frame later.
## Frames the document again once the new height has landed.
func _reframe_after_layout() -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if _doc != null:
		_canvas.frame_default_view(_canvas_host.size)


## Repaints the SVG node dock from the live tree. The counterpart of _refresh_layers, and a no-op
## for a grid document (whose panel is hidden anyway).
func _refresh_svg_tree() -> void:
	if _svg_tree_panel == null:
		return
	if _doc != null and _doc.is_svg():
		_svg_selection.retain_existing(_doc.svg)
		_svg_tree_panel.refresh(_doc.svg, _svg_selection.ids())
	else:
		_svg_tree_panel.refresh(null)


# --- SVG node dock handlers -------------------------------------------------
## All of these follow the same contract the Layers panel's own handlers do: the panel emits intent,
## the shell mutates the document inside an undo pair, then refreshes. `record_change` (not the
## begin/end pair) is used for the metadata-only ones for the same reason LayersPanel's are -- they
## cannot alter derived geometry, and several fire mid-press on a row glyph that end_change()'s
## synchronous refresh would free out from under the in-flight press. See .claude/docs/UNDO.md.
func _on_svg_selection_changed(ids: PackedInt32Array) -> void:
	_svg_selection.select_many(ids)
	_canvas.queue_redraw()
	_refresh_status()


## Hovering an SVG-Nodes panel row: preview that node (or, for a group, its whole subtree -- see
## CanvasView._draw_svg_tree) on canvas, the SVG-kind twin of _on_layer_shape_hover/_on_layer_hover.
func _on_svg_node_hover(id: int) -> void:
	_canvas.set_svg_hover(id)


func _on_svg_node_hover_cleared() -> void:
	_canvas.clear_svg_hover()


func _on_svg_visibility_toggled(id: int) -> void:
	var n := _svg_node(id)
	if n == null:
		return
	_ctx.record_change()
	n.visible = not n.visible
	_after_svg_change()


func _on_svg_lock_toggled(id: int) -> void:
	var n := _svg_node(id)
	if n == null:
		return
	_ctx.record_change()
	n.locked = not n.locked
	_after_svg_change()


func _on_svg_renamed(id: int, new_name: String) -> void:
	var n := _svg_node(id)
	if n == null or n.name == new_name:
		return
	_ctx.record_change()
	n.name = new_name
	_after_svg_change()


func _on_svg_delete_requested(id: int) -> void:
	if _svg_node(id) == null:
		return
	_ctx.begin_change()
	_doc.svg.remove(id)
	_ctx.end_change()
	_after_svg_change()


## Raise/Lower move a node one slot among its own siblings. The panel lists top-of-picture first,
## so "Raise" means later in paint order, i.e. a HIGHER index.
func _on_svg_raise_requested(id: int) -> void:
	_reorder_svg_node(id, 1)


func _on_svg_lower_requested(id: int) -> void:
	_reorder_svg_node(id, -1)


func _reorder_svg_node(id: int, delta: int) -> void:
	var n := _svg_node(id)
	if n == null:
		return
	var siblings := _doc.svg.children_of(n.parent_id) if n.parent_id != -1 else _doc.svg.roots()
	var at := siblings.find(id)
	var to := at + delta
	if at == -1 or to < 0 or to >= siblings.size():
		return
	_ctx.begin_change()
	_doc.svg.move_to_index(id, to)
	_ctx.end_change()
	_after_svg_change()


## Wraps the selected nodes in a new group, inserted where the topmost of them sat so the picture
## does not reorder. Refuses a selection spanning more than one parent -- there is no single correct
## place to put the result, and silently picking one would move artwork.
func _on_svg_group_requested(ids: PackedInt32Array) -> void:
	if _doc == null or not _doc.is_svg() or ids.size() < 2:
		return
	var parent := -2
	var top := -1
	for id in ids:
		var n := _svg_node(id)
		if n == null:
			return
		if parent == -2:
			parent = n.parent_id
		elif parent != n.parent_id:
			DebugLog.line("[svg] group refused: selection spans more than one parent")
			return
	var siblings := _doc.svg.children_of(parent) if parent != -1 else _doc.svg.roots()
	for id in ids:
		top = maxi(top, siblings.find(id))
	_ctx.begin_change()
	var gid := _doc.svg.add(SvgNode.Kind.GROUP, parent, top)
	_doc.svg.get_node(gid).name = "Group"
	# Re-read the sibling order per move: each reparent shifts the ones after it.
	for id in _ordered_by_paint(ids, parent):
		_doc.svg.reparent(id, gid)
	_ctx.end_change()
	_svg_selection.select_only(gid)
	_after_svg_change()


## Dissolves a group, leaving its children where they sat in paint order. Composes the group's own
## transform AND opacity into each child before reparenting -- otherwise a transformed or
## semi-transparent group would silently drop that state, moving or fading its children on ungroup
## rather than leaving the picture unchanged. Exact, not approximate: draw_list composes both down
## the tree the same way.
func _on_svg_ungroup_requested(id: int) -> void:
	var n := _svg_node(id)
	if n == null or not n.is_group():
		return
	var parent := n.parent_id
	var siblings := _doc.svg.children_of(parent) if parent != -1 else _doc.svg.roots()
	var at := siblings.find(id)
	_ctx.begin_change()
	var kids := n.children.duplicate()
	var freed := PackedInt32Array()
	for i in kids.size():
		var child := _doc.svg.get_node(kids[i])
		if child != null:
			child.transform = n.transform * child.transform
			child.opacity = n.opacity * child.opacity
		_doc.svg.reparent(kids[i], parent, at + i)
		freed.append(kids[i])
	_doc.svg.remove(id)
	_ctx.end_change()
	_svg_selection.select_many(freed)
	_after_svg_change()


## Flattens a group: every descendant PATH becomes a direct child of the clicked group, in paint
## order, and every group INSIDE it is removed. The clicked group itself survives -- that is the
## whole difference from Ungroup, which dissolves the clicked group and leaves inner ones nested.
## Each moved node composes every dissolved ancestor's transform AND opacity, for the same reason
## Ungroup does (see _on_svg_ungroup_requested); the clicked group's own transform/opacity are NOT
## composed in, since it stays the parent.
##
## An inner group that cannot be dissolved without changing the picture is instead kept WHOLE and
## moved up as a unit: one with a clip of its own (the clip lives in that group's space, with
## nowhere to put it on a child), a `needs_raster` one (a raster unit draw_list never descends
## into), or a HIDDEN one (dissolving it would make its children appear). See
## .claude/docs/SVG_ASSETS.md "UI".
func _on_svg_ungroup_all_requested(id: int) -> void:
	var n := _svg_node(id)
	if n == null or not n.is_group():
		return
	var moved: Array[Dictionary] = []
	var dissolved := PackedInt32Array()
	for child in n.children:
		_collect_flattened(child, Transform2D.IDENTITY, 1.0, moved, dissolved)
	if dissolved.is_empty():
		return  # nothing nested to remove: a no-op edit pushes no undo step
	_ctx.begin_change()
	var kept := PackedInt32Array()
	for i in moved.size():
		var entry: Dictionary = moved[i]
		var node := _doc.svg.get_node(int(entry["id"]))
		if node == null:
			continue
		node.transform = (entry["xform"] as Transform2D) * node.transform
		node.opacity = float(entry["opacity"]) * node.opacity
		# Index i keeps the walk's own order: the ones already moved occupy 0..i-1, so this lands
		# right after them and the groups still to be removed trail behind.
		_doc.svg.reparent(node.id, id, i)
		kept.append(node.id)
	# Outer-first, so removing an outer group takes its nested ones with it -- hence the has() guard.
	for gid in dissolved:
		if _doc.svg.has(gid):
			_doc.svg.remove(gid)
	_ctx.end_change()
	_svg_selection.select_many(kept)
	_after_svg_change()


## Depth-first over `id` and its subtree, in paint order: appends every node that must move up to
## `out` (each with the composed transform/opacity of the groups being dissolved above it), and
## every group being dissolved to `dissolved`. Recursion is bounded by the tree's own depth, which
## SvgTree keeps acyclic by construction (see SvgTree._rebuild_links).
func _collect_flattened(id: int, xform: Transform2D, opacity: float,
		out: Array[Dictionary], dissolved: PackedInt32Array) -> void:
	var n := _doc.svg.get_node(id)
	if n == null:
		return
	if n.is_group() and not n.has_clip() and not n.needs_raster and n.visible:
		dissolved.append(id)
		for child in n.children:
			_collect_flattened(child, xform * n.transform, opacity * n.opacity, out, dissolved)
		return
	out.append({"id": id, "xform": xform, "opacity": opacity})


## `ids` sorted by their current paint order under `parent`, so a batch reparent preserves the
## relative stacking the user was looking at.
func _ordered_by_paint(ids: PackedInt32Array, parent: int) -> PackedInt32Array:
	var siblings := _doc.svg.children_of(parent) if parent != -1 else _doc.svg.roots()
	var out := PackedInt32Array()
	for sib in siblings:
		if ids.has(sib):
			out.append(sib)
	return out


func _svg_node(id: int) -> SvgNode:
	if _doc == null or not _doc.is_svg():
		return null
	return _doc.svg.get_node(id)


func _after_svg_change() -> void:
	_refresh_svg_tree()
	_canvas.queue_redraw()
	_mark_dirty()
	_refresh_status()


# --- SVG Filter --------------------------------------------------------------
## The SVG toolbar's Filter button/panel. Narrows _svg_selection live from SvgFilterPanel's
## criteria; pushes no history (a selection change never has, and Isolate is app-only view state --
## see CanvasView.SVG_FILTER_DIM's doc comment). See .claude/docs/SVG_ASSETS.md "Filter".

func _on_svg_filter_toggled(on: bool, _at: Rect2) -> void:
	if _doc == null or not _doc.is_svg():
		_toolbar.set_svg_filter_pressed(false)
		return
	if on:
		_open_svg_filter()
	else:
		if _svg_filter_panel.visible:
			DebugLog.line("[svg-filter] close")
		_close_svg_filter()


func _open_svg_filter() -> void:
	_close_svg_colors()  # the two SVG pages share the dock's page slot -- never both open at once
	var ids := _svg_selection.ids()
	var label := "selection" if not ids.is_empty() else "all"
	_svg_filter_open_scope_ids = ids
	_svg_filter_open_scope_label = label
	_svg_filter_isolate = false
	_capture_svg_filter_scope(ids, label)
	_svg_filter_panel.visible = true
	DebugLog.line("[svg-filter] open scope=%s paths=%d" % [label, _svg_filter_rows.size()])


func _close_svg_filter() -> void:
	_svg_filter_panel.visible = false
	_toolbar.set_svg_filter_pressed(false)
	_canvas.clear_svg_filter_dim()
	_svg_filter_isolate = false
	_svg_filter_scope_ids = PackedInt32Array()
	_svg_filter_rows = []


func _on_svg_filter_close_requested() -> void:
	DebugLog.line("[svg-filter] close")
	_close_svg_filter()


## Narrows the pinned scope to the current matches (label becomes "selection", since that IS what a
## re-scoped set now is) -- progressive drill-down, e.g. filter by colour first, then by area within
## just that colour.
func _on_svg_filter_rescope_requested() -> void:
	if _doc == null or not _doc.is_svg():
		return
	_capture_svg_filter_scope(_svg_selection.ids(), "selection")
	DebugLog.line("[svg-filter] rescope paths=%d" % _svg_filter_rows.size())


## Restores the scope captured when the panel was opened (untouched by any Re-scope since).
func _on_svg_filter_reset_requested() -> void:
	if _doc == null or not _doc.is_svg():
		return
	_capture_svg_filter_scope(_svg_filter_open_scope_ids, _svg_filter_open_scope_label)
	DebugLog.line("[svg-filter] reset scope=%s paths=%d" % [_svg_filter_open_scope_label, _svg_filter_rows.size()])


## Pins a new scope, re-stats it, and hands the panel a full reset (SvgFilterPanel.set_scope clears
## every control back to "no constraint") -- the shared body behind open/Re-scope/Reset.
func _capture_svg_filter_scope(ids: PackedInt32Array, label: String) -> void:
	_svg_filter_scope_ids = ids
	_svg_filter_scope_label = label
	_restat_svg_filter()
	_svg_filter_panel.set_scope(_svg_filter_rows, label)
	_apply_svg_filter_criteria(_svg_filter_panel.criteria())


## Re-stats the PINNED scope (ids only -- a deleted id simply stops matching SvgTree.has, dropped
## silently) without touching the panel's own controls, then re-applies whatever criteria they
## currently hold. Called while the panel is open after a real SVG model change (_after_svg_change)
## -- the model moved under the filter, but the user's already-picked criteria should not reset.
func _refresh_svg_filter_stats() -> void:
	_restat_svg_filter()
	_apply_svg_filter_criteria(_svg_filter_panel.criteria())


func _restat_svg_filter() -> void:
	_svg_filter_rows = SvgFilter.stats(_doc.svg, _svg_filter_scope_ids) if (_doc != null and _doc.is_svg()) else []


## Re-runs match_ids against the pinned scope's live snapshot and narrows _svg_selection to the
## result -- the SAME "narrow the selection" seam every other SVG dock/tool handler writes through,
## so Delete/Group/Colors already act on a filtered set for free.
func _apply_svg_filter_criteria(c: SvgFilter.Criteria) -> void:
	if _doc == null or not _doc.is_svg():
		return
	var matched := SvgFilter.match_ids(_svg_filter_rows, c)
	_svg_selection.select_many(matched)
	_refresh_svg_tree()
	_canvas.queue_redraw()
	_refresh_status()
	_svg_filter_panel.set_match_count(matched.size(), _svg_filter_rows.size())
	_apply_svg_filter_isolate(matched)
	DebugLog.verbose_line("[svg-filter] %s -> %d/%d" % [c.describe(), matched.size(), _svg_filter_rows.size()])


func _on_svg_filter_isolate_toggled(on: bool) -> void:
	DebugLog.line("[svg-filter] isolate=%s" % on)
	_svg_filter_isolate = on
	_apply_svg_filter_isolate(_svg_selection.ids())  # _svg_selection already IS the current match set


## Dims every row of the pinned scope that is NOT in `matched` -- app-only canvas view state, no
## document field, no undo entry (see CanvasView.SVG_FILTER_DIM's doc comment).
func _apply_svg_filter_isolate(matched: PackedInt32Array) -> void:
	if not _svg_filter_isolate:
		_canvas.clear_svg_filter_dim()
		return
	var matched_set: Dictionary[int, bool] = {}
	for id in matched:
		matched_set[id] = true
	var dim := PackedInt32Array()
	for row in _svg_filter_rows:
		var id := int(row["id"])
		if not matched_set.has(id):
			dim.append(id)
	_canvas.set_svg_filter_dim(dim)


# --- Grid Filter ---------------------------------------------------------------
## The grid toolbar's Filter button/panel. Narrows _selection's FACE bucket live from
## GridFilterPanel's criteria; pushes no history (a selection change never has, and Isolate is
## app-only view state -- see CanvasView.GRID_FILTER_DIM's doc comment). See .claude/docs/FILTER.md.

func _on_grid_filter_toggled(on: bool, _at: Rect2) -> void:
	if _doc == null or _doc.is_svg():
		_toolbar.set_grid_filter_pressed(false)
		return
	if on:
		_open_grid_filter()
	else:
		if _grid_filter_panel.visible:
			DebugLog.line("[filter] close")
		_close_grid_filter()


## Closes every grid operation page of the bottom ContextDock except `keep` (pass null to close all six).
## Filter, Subtract, Simplify, Fit Canvas, the shared target-op page (Grow, ...) and the Layer Border
## settings are user-HELD pages sharing the dock's one page slot, so exactly one may be open; each opener
## funnels through here rather than listing its siblings by hand, which is what stopped the cross-close
## mesh from growing quadratically. Also the one place a document switch tears all six down. The dock
## itself does not arbitrate: it follows each page's own `visible`, the shell stays the only coordinator.
## (Outline is NOT one of them: it lives in the Paint column, and is closed by `_apply_document_kind` on its
## own. The SVG pair, Filter and Colors, are opened and closed by their own toggles.)
func _close_op_pages(keep: Control = null) -> void:
	if _grid_filter_panel != null and keep != _grid_filter_panel:
		_close_grid_filter()
	if _subtract_panel != null and keep != _subtract_panel:
		_close_subtract()
	if _simplify_panel != null and keep != _simplify_panel:
		_close_simplify()
	if _fit_panel != null and keep != _fit_panel:
		_close_fit()
	if _target_panel != null and keep != _target_panel:
		_close_target_op()
	if _lb_panel != null and keep != _lb_panel:
		_close_layer_border_panel()


func _open_grid_filter() -> void:
	_close_op_pages(_grid_filter_panel)
	var ids := PackedInt32Array(_selection.of_kind(SelectionModel.Kind.FACE))
	var label := "selection" if not ids.is_empty() else "all"
	_grid_filter_open_scope_ids = ids
	_grid_filter_open_scope_label = label
	_grid_filter_isolate = false
	# Matches write FACE ids into _selection -- Face mode is what makes the result immediately
	# paintable/nudgeable. Set once here, not re-applied on every criteria tick: a selected face
	# draws its outline in every mode regardless (CanvasView._draw_faces_and_edges), so a later mode
	# change made while the panel stays open is left alone rather than fought.
	_tools.set_edit_mode(EditTool.Mode.FACE)
	_capture_grid_filter_scope(ids, label)
	_grid_filter_panel.visible = true
	DebugLog.line("[filter] open scope=%s faces=%d" % [label, _grid_filter_rows.size()])


func _close_grid_filter() -> void:
	_grid_filter_panel.visible = false
	_toolbar.set_grid_filter_pressed(false)
	_canvas.clear_face_filter_dim()
	_grid_filter_isolate = false
	_grid_filter_scope_ids = PackedInt32Array()
	_grid_filter_rows = []


func _on_grid_filter_close_requested() -> void:
	DebugLog.line("[filter] close")
	_close_grid_filter()


## Narrows the pinned scope to the current matches (label becomes "selection", since that IS what a
## re-scoped set now is) -- progressive drill-down, e.g. filter by colour first, then by area within
## just that colour.
func _on_grid_filter_rescope_requested() -> void:
	if _doc == null or _doc.is_svg():
		return
	_capture_grid_filter_scope(PackedInt32Array(_selection.of_kind(SelectionModel.Kind.FACE)), "selection")
	DebugLog.line("[filter] rescope faces=%d" % _grid_filter_rows.size())


## Restores the scope captured when the panel was opened (untouched by any Re-scope since).
func _on_grid_filter_reset_requested() -> void:
	if _doc == null or _doc.is_svg():
		return
	_capture_grid_filter_scope(_grid_filter_open_scope_ids, _grid_filter_open_scope_label)
	DebugLog.line("[filter] reset scope=%s faces=%d" % [_grid_filter_open_scope_label, _grid_filter_rows.size()])


## Pins a new scope, re-stats it, and hands the panel a full reset (GridFilterPanel.set_scope clears
## every control back to "no constraint") -- the shared body behind open/Re-scope/Reset.
func _capture_grid_filter_scope(ids: PackedInt32Array, label: String) -> void:
	_grid_filter_scope_ids = ids
	_grid_filter_scope_label = label
	_restat_grid_filter()
	_grid_filter_panel.set_scope(_grid_filter_rows, label)
	_apply_grid_filter_criteria(_grid_filter_panel.criteria())


## Re-stats the PINNED scope (ids only -- a deleted id simply stops matching FaceStore.get_face,
## dropped silently by GridFilter.stats) without touching the panel's own controls, then re-applies
## whatever criteria they currently hold. Called while the panel is open after a real model change
## (_after_model_change) -- the model moved under the filter, but the user's already-picked criteria
## should not reset.
func _refresh_grid_filter_stats() -> void:
	_restat_grid_filter()
	_apply_grid_filter_criteria(_grid_filter_panel.criteria())


func _restat_grid_filter() -> void:
	_grid_filter_rows = GridFilter.stats(_doc, _grid_filter_scope_ids) if (_doc != null and not _doc.is_svg()) else []


## Re-runs match_ids against the pinned scope's live snapshot and narrows _selection's FACE bucket to
## the result via the single-emit select_many, so canvas outlines/dims the live match on every chip/
## slider tick and the match set is immediately actionable (paint/nudge read _selection directly).
## Deliberately does NOT also rebuild the Layers panel here -- a full _refresh_layers() is the same
## cost as any other big-document rebuild (CLAUDE.md "whole-document sweeps get a batched form"), and
## forcing one on every live tick (a debounced slider still fires several times while dragging) is
## both wasteful and, on a large asset, visibly janky while the user is just probing criteria. The
## Layers panel instead jumps to the current match set only at the three discrete "commit" moments --
## Open/Re-scope/Reset, all via _capture_grid_filter_scope's own explicit _refresh_layers() call.
func _apply_grid_filter_criteria(c: GridFilter.Criteria) -> void:
	if _doc == null or _doc.is_svg():
		return
	var matched := GridFilter.match_ids(_grid_filter_rows, c)
	_selection.select_many(SelectionModel.Kind.FACE, matched)
	# Explicit, cheap sync straight to the Layers panel -- select_many alone already reaches it via
	# _on_selection_changed's own _queue_layers_refresh(), but that path defers behind a "mouse
	# button still down" check meant for a Layers-panel row's own press/drag gesture, which a filter
	# chip/slider click can itself still be holding when criteria_changed fires -- the highlight
	# would only catch up once the mouse came up some other way. update_selection() frees no
	# Controls, so it can run unconditionally here with no such gate; it silently no-ops (leaving the
	# deferred full refresh above as the fallback) for the cases it can't handle cheaply -- see its
	# own doc comment. Safe to call here specifically (and NOT from every _selection.changed the way
	# an earlier version of this fix tried): a Filter tick's select_many is one atomic mutation, not
	# a multi-step "clear now, mirror back later" dance the way a Layers-panel row click is -- see
	# _on_layer_shape_select's own _selection.clear(), which briefly empties _selection mid-click and
	# would have made a blindly-reactive version of this reconcile clobber that click's own direct
	# _selected_shape_keys write before it ever reached SelectionModel (real bug, caught in testing).
	var matched_faces: Array[int] = []
	for id in matched:
		matched_faces.append(id)
	if not _layers.update_selection(matched_faces, [], [], []):
		# A match on a collapsed layer is beyond update_selection()'s cheap path. The selection-changed
		# queue only rebuilds at the END of the frame now (see _queue_layers_refresh), so rebuild here
		# -- which expands the matched layers -- and reconcile again, the order the old inline refresh
		# used to give this for free. One call per filter tick, never a burst.
		_refresh_layers()
		_layers.update_selection(matched_faces, [], [], [])
	_canvas.queue_redraw()
	_grid_filter_panel.set_match_count(matched.size(), _grid_filter_rows.size())
	_apply_grid_filter_isolate(matched)
	# The matched ids reach the log through the `[sel]` trail; this line says WHY they matched.
	DebugLog.verbose_line("[filter] %s -> %d/%d" % [c.describe(), matched.size(), _grid_filter_rows.size()])


func _on_grid_filter_isolate_toggled(on: bool) -> void:
	DebugLog.line("[filter] isolate=%s" % on)
	_grid_filter_isolate = on
	# _selection's FACE bucket already IS the current match set.
	_apply_grid_filter_isolate(PackedInt32Array(_selection.of_kind(SelectionModel.Kind.FACE)))


## Dims every row of the pinned scope that is NOT in `matched` -- app-only canvas view state, no
## document field, no undo entry (see CanvasView.GRID_FILTER_DIM's doc comment).
func _apply_grid_filter_isolate(matched: PackedInt32Array) -> void:
	if not _grid_filter_isolate:
		_canvas.clear_face_filter_dim()
		return
	var matched_set: Dictionary[int, bool] = {}
	for id in matched:
		matched_set[id] = true
	var dim := PackedInt32Array()
	for row in _grid_filter_rows:
		var id := int(row["id"])
		if not matched_set.has(id):
			dim.append(id)
	_canvas.set_face_filter_dim(dim)


# --- Outline (a shape's live stroke | the active layer's Layer Border) ----------------------------------------
## The grid toolbar's Outline toggle / the Paint column's Outline section. SHAPE scope: a real painted band
## along a face's own boundary, resolved at draw/bake time (features/face_stroke.gd). LAYER scope: the active layer's
## generated Layer Border (Add / Update / Settings... / Remove; "Settings..." opens the Layer Border page of the bottom
## dock). The scope follows the Edit mode (Face / Shape -> Shape, Layer -> Layer; every other mode has no opinion and
## leaves it) unless the user flipped it or asked for the Layer scope (badge, menu, key 0): `_outline_scope_held`.
## The section overlaps nothing (it is a dock column block, not a page of the bottom dock), so opening it closes no sibling
## panel. It is live on every grid document (the per-action buttons carry the real predicates). See .claude/docs/OUTLINE.md.

func _on_outline_toggled(on: bool, _at: Rect2) -> void:
	if _doc == null or _doc.is_svg():
		_toolbar.set_outline_pressed(false)
		return
	if on:
		_open_outline()
	else:
		if _outline_panel.visible:
			DebugLog.line("[stroke] close")
		_close_outline()


func _open_outline() -> void:
	_toolbar.set_outline_pressed(true)
	_outline_panel.visible = true
	_outline_mode_seen = _outline_edit_mode()
	if not _outline_scope_held:
		_apply_outline_scope_rule()
	_outline_panel.set_scope(_outline_scope)
	if _outline_scope == OutlinePanel.Scope.LAYER:
		_reset_outline_wrap()
	_resync_stroke_edit()
	_sync_outline_panel()
	_log_stroke("open")


## The Edit mode the scope rule reads: the Edit tool's, or -1 while another tool is active.
func _outline_edit_mode() -> int:
	return _tools.edit_mode() if _tools.active_id() == ToolController.Id.EDIT else -1


## The scope an Edit mode implies: Face / Shape -> a shape's own outline, Layer -> the layer's border. Vertex, Edge,
## Curve and "no Edit tool" have no opinion (-1): they leave whatever scope is showing.
func _outline_scope_for_mode(mode: int) -> int:
	match mode:
		EditTool.Mode.FACE, EditTool.Mode.SHAPE:
			return OutlinePanel.Scope.SHAPE
		EditTool.Mode.LAYER:
			return OutlinePanel.Scope.LAYER
	return -1


func _apply_outline_scope_rule() -> void:
	var want := _outline_scope_for_mode(_outline_edit_mode())
	if want != -1:
		_set_outline_scope(want, "auto")


## Shows `scope`'s block. Leaving the Layer scope cancels the Layer Border page (its draft belongs to a block that is no
## longer showing). `how` ("auto" the Edit-mode rule, "manual" the user's flip, "request" a badge / menu / key 0) is the
## log line's.
func _set_outline_scope(scope: int, how: String) -> void:
	var changed := scope != _outline_scope
	var left_layer := _outline_scope == OutlinePanel.Scope.LAYER and scope != OutlinePanel.Scope.LAYER
	_outline_scope = scope
	_outline_panel.set_scope(scope)
	if changed:
		DebugLog.line("[outline] scope=%s %s" % ["layer" if scope == OutlinePanel.Scope.LAYER else "shape", how])
		if scope == OutlinePanel.Scope.LAYER:
			_reset_outline_wrap()
	if left_layer:
		_close_layer_border_panel()
	_sync_outline_panel()


## The Shape | Layer switch was flipped by the user: hold that choice until the Edit mode changes to one with an opinion.
func _on_outline_scope_picked(scope: int) -> void:
	_outline_scope_held = true
	_set_outline_scope(scope, "manual")


## Opens the Outline section on the Layer scope for `layer_id`: the layer row's badge, its menu's "Layer Border...", a
## border row's menu or width number, and key 0 all land here. The layer becomes the active one first (the block, the
## status bar and the Layers highlight always agree on one layer) and the scope is HELD, so the Edit mode does not flip
## it back. The settings page itself is the block's "Settings...".
func _show_outline_on_layer(layer_id: int) -> void:
	if _doc == null or _doc.is_svg() or _doc.layers.get_layer(layer_id) == null:
		return
	if _active_layer != layer_id:
		_set_active_layer(layer_id)
		_deferred_refresh_layers()  # a badge click arrives mid-press on a row: never free the rows under it
	_outline_scope_held = true
	_outline_wrap = OutlinePanel.Wrap.LAYER  # a layer was asked for: wrap that layer, never the selection
	_outline_panel.set_wrap(_outline_wrap)
	if _outline_panel.visible:
		_set_outline_scope(OutlinePanel.Scope.LAYER, "request")
		_sync_outline_layer_block()
		return
	_outline_scope = OutlinePanel.Scope.LAYER
	DebugLog.line("[outline] scope=layer request")
	_open_outline()
	_outline_wrap = OutlinePanel.Wrap.LAYER  # `_open_outline` seeded the auto default
	_outline_panel.set_wrap(_outline_wrap)
	_sync_outline_layer_block()


## One Stroke-panel log line: `[stroke] <what> faces=N lines=M`, plus -- Verbose log -- the target
## ids (the baseline carries counts, the verbose line the id lists; SESSION_LOG.md "Line style").
func _log_stroke(what: String) -> void:
	var faces := _stroke_targets()
	var lines := _stroke_line_targets()
	DebugLog.line("[stroke] %s faces=%d lines=%d" % [what, faces.size(), lines.size()])
	DebugLog.verbose_line("[stroke] f=%s ln=%s" % [DebugLog.ids("f", faces), DebugLog.ids("ln", lines)])


func _close_outline() -> void:
	_stroke_edit.flush()
	_outline_panel.visible = false
	_outline_scope_held = false
	_toolbar.set_outline_pressed(false)
	_close_layer_border_panel()  # the page is the Layer block's: it goes with the section


func _on_outline_close_requested() -> void:
	DebugLog.line("[stroke] close")
	_close_outline()


## Keyboard/dispatch-table entry point (ShortcutActions.SEL_STROKE) -- flips the toolbar button and
## runs the SAME toggle handler a real click would, so button state and panel state can never
## diverge (never call _open_outline/_close_outline directly from here).
func _on_outline_toggle_requested() -> void:
	var on := not _outline_panel.visible
	_toolbar.set_outline_pressed(on)
	_on_outline_toggled(on, Rect2())


## The candidate face ids the current selection would stroke -- shared by every apply handler and the
## panel's button state below so the button/panel can never act on a face the op would refuse
## (a Shape Component instance). See TopologyOps.stroke_candidate_faces.
func _stroke_targets() -> Array[int]:
	return TopologyOps.stroke_candidate_faces(_doc, _selection.of_kind(SelectionModel.Kind.FACE))


## `_stroke_targets`' Line twin. See TopologyOps.stroke_candidate_lines.
func _stroke_line_targets() -> Array[int]:
	return TopologyOps.stroke_candidate_lines(_doc, _selection.of_kind(SelectionModel.Kind.LINE))



## Commits whatever was live-previewed on the OLD selection (finalizing any in-flight width/colour
## drag so nothing is silently dropped), then begins a fresh session over the NEW selection's
## eligible faces AND lines -- same "commit old, begin new" idiom _resync_flat_recolor uses for
## RecolorSession.
func _resync_stroke_edit() -> void:
	_stroke_edit.flush()
	_stroke_edit.begin(_stroke_targets(), _stroke_line_targets())


func _on_stroke_width_previewed(w: float) -> void:
	_stroke_edit.preview_width(w)


## `w` is the width in grid CELLS (the panel shows pixels; see OutlinePanel.set_px_per_cell). The sticky default
## is kept in export pixels, so it means the same size in every asset.
func _on_stroke_width_committed(w: float) -> void:
	# The sticky width moves only for a real edit: a focus-out on an untouched spin emits this too, and a 0
	# (an outline being switched off) must never become the width the next fresh outline starts at.
	if w > 0.0 and (not _stroke_edit.active() or _stroke_edit.width_edit_pending()):
		var px := w * float(_doc.px_per_cell)
		_ctx.stroke_default_width_px = px
		_ctx.line_default_width_px = px
		Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_STROKE_DEFAULT_WIDTH_PX_MILLI, roundi(px * 1000.0))
		Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LINE_DEFAULT_WIDTH_PX_MILLI, roundi(px * 1000.0))
	_stroke_edit.commit_width(w)
	_log_stroke("width=%s" % DebugLog.num(w))
	_resync_stroke_edit()
	_sync_outline_panel()


func _on_stroke_color_swatch_pressed(at: Vector2) -> void:
	_stroke_color_popup.edit(_stroke_edit.seed_color(), at)


func _on_stroke_color_previewed(c: Color) -> void:
	_stroke_edit.preview_color(c)


func _on_stroke_color_committed(c: Color) -> void:
	_ctx.stroke_default_color = c
	_ctx.line_default_color = c
	Settings.set_color(SettingsKeys.SECTION_UI, SettingsKeys.UI_STROKE_DEFAULT_COLOR, c)
	Settings.set_color(SettingsKeys.SECTION_UI, SettingsKeys.UI_LINE_DEFAULT_COLOR, c)
	_stroke_edit.commit_color(c)
	_log_stroke("color=#%s" % c.to_html(true))
	_resync_stroke_edit()
	_sync_outline_panel()


func _on_stroke_color_edit_cancelled() -> void:
	_stroke_edit.cancel()
	DebugLog.line("[stroke] color cancel")
	_resync_stroke_edit()
	_sync_outline_panel()


## One click does two things (see OutlinePanel's own class doc): applies to every eligible face in
## the current selection AND becomes ctx.stroke_default_align -- the CurveKindPanel idiom. A
## read-only pre-check runs before begin_change() (which snapshots unconditionally) so re-clicking
## the align a selection already shares, or clicking with nothing selected, pushes no undo step. A
## face with no stroke yet has no alignment to change -- its first band takes the sticky default
## (StrokeEditSession) -- so a selection of only those moves just the default, no undo step either.
func _on_stroke_align_picked(align: int) -> void:
	_ctx.stroke_default_align = align
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_STROKE_DEFAULT_ALIGN, align)
	var targets := _stroke_targets()
	if TopologyOps.any_face_of_other_stroke_align(_doc, targets, align):
		_ctx.begin_change()
		for fid in targets:
			_doc.faces.set_stroke_align(fid, align)
		_ctx.end_change()
		_log_stroke("align=%s" % DebugLog.enum_name(FaceData.StrokeAlign.keys(), align))
	_sync_outline_panel()


## Join is shared between the two kinds (both a face's closed stroke and a Line's open one use
## FaceData.StrokeJoin -- see LineData's own class doc on why it was never given a second enum), so
## one click applies to whichever targets are currently eligible, face and line alike.
func _on_stroke_join_picked(join: int) -> void:
	_ctx.stroke_default_join = join
	_ctx.line_default_join = join
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_STROKE_DEFAULT_JOIN, join)
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LINE_DEFAULT_JOIN, join)
	var targets := _stroke_targets()
	var line_targets := _stroke_line_targets()
	if TopologyOps.any_face_of_other_stroke_join(_doc, targets, join) or TopologyOps.any_line_of_other_stroke_join(_doc, line_targets, join):
		_ctx.begin_change()
		for fid in targets:
			_doc.faces.set_stroke_join(fid, join)
		for lid in line_targets:
			_doc.lines.set_stroke_join(lid, join)
		_ctx.end_change()
		_log_stroke("join=%s" % DebugLog.enum_name(FaceData.StrokeJoin.keys(), join))
	_sync_outline_panel()


## Cap is Line-only (a face's closed stroke never has one) -- the CAP row's own click handler,
## OutlinePanel's align-picked/join-picked idiom.
func _on_stroke_cap_picked(cap: int) -> void:
	_ctx.line_default_cap = cap
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LINE_DEFAULT_CAP, cap)
	var line_targets := _stroke_line_targets()
	if TopologyOps.any_line_of_other_stroke_cap(_doc, line_targets, cap):
		_ctx.begin_change()
		for lid in line_targets:
			_doc.lines.set_stroke_cap(lid, cap)
		_ctx.end_change()
		_log_stroke("cap=%s" % DebugLog.enum_name(LineData.LineCap.keys(), cap))
	_sync_outline_panel()


## Read-only pre-check first (TopologyOps.any_face_has_stroke), same reason every other Stroke
## handler here has one -- a click on an already-strokeless selection must push no undo step. Face
## targets only -- a strokeless Line is invisible everywhere (canvas, bake, picking, see LineData's
## own class doc), so _sync_outline_panel keeps this button disabled outright whenever any Line is
## among the current targets; deleting a Line is the actual "remove" action for one.
func _on_stroke_remove_requested() -> void:
	var targets := _stroke_targets()
	if not TopologyOps.any_face_has_stroke(_doc, targets):
		return
	_ctx.begin_change()
	for fid in targets:
		_doc.faces.clear_stroke(fid)
	_ctx.end_change()
	_resync_stroke_edit()
	_sync_outline_panel()
	_log_stroke("remove")


## The width (cells) a freshly added outline starts at: the sticky default in export pixels, or the factory one when a
## stored 0 (the old focus-out bug) would give an invisible outline.
func _outline_stamp_width() -> float:
	if _ctx.stroke_default_width_px > 0.0:
		return _ctx.px_to_cells(_ctx.stroke_default_width_px)
	return _ctx.px_to_cells(float(SettingsKeys.DEFAULT_STROKE_DEFAULT_WIDTH_PX_MILLI) / 1000.0)


## One face's fresh outline: the sticky width / colour / align / join (what StrokeEditSession stamps on a face whose
## width first rises above 0).
func _stamp_outline(fid: int) -> void:
	_doc.faces.set_stroke(fid, _outline_stamp_width(), _ctx.stroke_default_color, _ctx.stroke_default_align,
		_ctx.stroke_default_join)


## The Outline section's Add Outline: every eligible selected face that has no stroke yet gets the sticky outline.
## Refuses BEFORE begin_change() (a no-op pushes no dead undo step); one undo step for the whole selection.
func _on_outline_add_requested() -> void:
	var targets := _stroke_targets()
	var bare: Array[int] = []
	for fid in targets:
		if not _doc.faces.get_face(fid).has_stroke():
			bare.append(fid)
	if bare.is_empty():
		return
	_stroke_edit.flush()
	_ctx.begin_change()
	for fid in bare:
		_stamp_outline(fid)
	_ctx.end_change()
	_resync_stroke_edit()
	_sync_outline_panel()
	_log_stroke("add")


## The Outline section's Expand to Shapes: every selected OUTSIDE outline becomes an ordinary solid shape directly
## behind its parent (`OutlineExpand`) and the stroke is cleared -- the retired per-shape Border's role, now one click
## from a live outline. Planned BEFORE begin_change() (a refusal pushes no dead undo step; a job that cannot run is skipped
## and named in the status line, the rest apply as ONE undo step), and the new shapes come up selected.
func _on_outline_expand_requested() -> void:
	var targets := _stroke_targets()
	var p := OutlineExpand.plan(_doc, targets)
	var why: String = p["refusal"]
	if not why.is_empty():
		_status.set_action_result("Expand to Shapes: " + why)
		DebugLog.line("[stroke] expand refused: %s" % why)
		return
	_stroke_edit.flush()
	_ctx.begin_change()
	var made := OutlineExpand.apply(_doc, p)
	_ctx.end_change()
	var sets := OutlineSilhouette.result_sets(_doc, made)
	_selection.select_sets(sets["vertices"], sets["edges"], sets["faces"], PackedInt32Array())
	_resync_stroke_edit()
	_sync_outline_panel()
	_refresh_layers()
	DebugLog.line("[stroke] expand shapes=%d out=%d" % [(p["jobs"] as Array).size(), made.size()])
	DebugLog.verbose_line("[stroke] in=%s out=%s" % [DebugLog.ids("f", targets), DebugLog.ids("f", made)])
	var done := "Expand to Shapes: %d outline%s expanded" % [made.size(), "" if made.size() == 1 else "s"]
	var notes: Array[String] = []
	for reason: String in p["skipped"]:
		notes.append("skipped (%s)" % reason)
	if bool(p["translucent"]):
		notes.append("a see-through shape or outline now shows the outline behind it")
	_status.set_action_result(done if notes.is_empty() else "%s; %s" % [done, "; ".join(notes)])


## The Layer block's Wrap default when the Layer scope shows: the SELECTION in Face / Shape mode with something selected
## (the user is working on shapes and wants a rim round them), the whole layer otherwise.
func _reset_outline_wrap() -> void:
	var mode := _outline_edit_mode()
	var selected := not _selection.of_kind(SelectionModel.Kind.FACE).is_empty() \
		or not _selection.of_kind(SelectionModel.Kind.LINE).is_empty()
	_outline_wrap = OutlinePanel.Wrap.SELECTION if selected and (mode == EditTool.Mode.FACE or mode == EditTool.Mode.SHAPE) \
		else OutlinePanel.Wrap.LAYER
	_outline_panel.set_wrap(_outline_wrap)


## The selection as an outline source: every selected shape whole (a part widens to its compound), and the selected Lines.
func _outline_selection_source() -> OutlineSource:
	return OutlineSource.of_faces(_doc, _selection.of_kind(SelectionModel.Kind.FACE),
		_selection.of_kind(SelectionModel.Kind.LINE), true)


## How many shapes the selection holds (a compound counts once, a Line is one) -- cheap, no source built.
func _outline_selection_count() -> int:
	var primaries: Dictionary[int, bool] = {}
	for fid in _selection.of_kind(SelectionModel.Kind.FACE):
		if _doc.faces.has(fid):
			primaries[TopologyOps.compound_primary(_doc, fid)] = true
	return primaries.size() + _selection.of_kind(SelectionModel.Kind.LINE).size()


## The selection silhouette's recipe: sticky for the session (what the last Create used), first seeded from the sticky
## outline width / colour / join so a fresh one looks like the user's outlines. Never stored on a layer.
func _selection_recipe_seed() -> LayerBorderRecipe:
	if _selection_recipe == null:
		var r := LayerBorderRecipe.new()
		r.rings[0].width_px = clampf(_ctx.stroke_default_width_px, LayerBorderRecipe.MIN_WIDTH_PX, LayerBorderRecipe.MAX_WIDTH_PX)
		r.rings[0].color = _ctx.stroke_default_color
		r.join = _ctx.stroke_default_join
		_selection_recipe = r
	return _selection_recipe.duplicate()


func _on_outline_wrap_picked(wrap: int) -> void:
	if wrap == _outline_wrap:
		return
	_outline_wrap = wrap
	_outline_panel.set_wrap(wrap)
	if _lb_session.is_selection() or (wrap == OutlinePanel.Wrap.SELECTION and _lb_panel.visible):
		_close_layer_border_panel()  # the page edits the OTHER wrap's target
	_sync_outline_layer_block()


## The Layer block's state from ground truth: the active layer, whether it has a border, whether it can take one (the very
## refusal `LayerBorder.plan` would give) and what its art is -- or why there is none. With Wrap = Selection it describes
## the current selection's silhouette instead.
func _sync_outline_layer_block() -> void:
	if _outline_panel == null or not _outline_panel.visible or _outline_scope != OutlinePanel.Scope.LAYER or _doc == null:
		return
	var count := _outline_selection_count()
	_outline_panel.set_wrap_selection(count)
	if _outline_wrap == OutlinePanel.Wrap.SELECTION and count == 0:
		_outline_wrap = OutlinePanel.Wrap.LAYER  # the selection emptied: back to the layer, silently
		_outline_panel.set_wrap(_outline_wrap)
	if _outline_wrap == OutlinePanel.Wrap.SELECTION:
		_sync_outline_selection_block(_outline_selection_source())
		return
	var l := _doc.layers.get_layer(_active_layer)
	if l == null:
		_outline_panel.set_layer_target("No layer", "")
		_outline_panel.set_layer_apply("Add Border", "Pick a layer in the Layers panel", false)
		_outline_panel.set_layer_settings_enabled(false)
		_outline_panel.set_layer_remove_visible(false)
		_outline_panel.set_layer_hint("", false)
		return
	var why := LayerBorder.refusal(_doc, l.id)
	var bordered := LayerBorder.has_border(_doc, l.id)
	_outline_panel.set_layer_target("Layer '%s'" % l.name, l.border.summary() if bordered else "")
	var tip := "Regenerates the border from the layer's recipe (hand edits to it are discarded)" if bordered \
		else "Wraps the layer's art in a Layer Border made from its recipe"
	_outline_panel.set_layer_apply("Update Border" if bordered else "Add Border", tip if why.is_empty() else why, why.is_empty())
	_outline_panel.set_layer_settings_enabled(l.instance_root == -1,
		"Opens the Layer Border settings: rings, gaps, merge, smoothness, sources, exclusions" if l.instance_root == -1
		else "Instance layers are read-only")
	_outline_panel.set_layer_remove_visible(bordered)
	if why.is_empty():
		_outline_panel.set_layer_hint(LayerBorderText.scope_line(LayerBorderContent.scope(_doc, l.id, l.border)), false)
	else:
		var guidance := "" if l.instance_root != -1 else LayerBorderText.empty_hint(_doc, l.id, l.border)
		_outline_panel.set_layer_hint(guidance if not guidance.is_empty() else why, l.instance_root != -1)


## The Layer block's Wrap = Selection state: what the selection is, whether it can be outlined, and what it wraps.
func _sync_outline_selection_block(source: OutlineSource) -> void:
	var rcp := _selection_recipe_seed()
	var why := source.refusal(_doc, rcp)
	var shapes := int(source.scope(_doc, rcp)["shapes"])
	_outline_panel.set_layer_target("%d shape%s selected" % [shapes, "" if shapes == 1 else "s"], rcp.summary())
	_outline_panel.set_layer_apply("Outline Selection",
		"Mints one silhouette round the selection, as ordinary shapes directly behind it" if why.is_empty() else why,
		why.is_empty())
	_outline_panel.set_layer_settings_enabled(true, "Opens the outline settings for the selection: rings, gaps, merge, smoothness")
	_outline_panel.set_layer_remove_visible(false)
	_outline_panel.set_layer_hint(LayerBorderText.scope_line(source.scope(_doc, rcp)) if why.is_empty() else why,
		not why.is_empty())


## `_sync_outline_layer_block`, coalesced: an active-layer change arrives mid-press on a Layers row and must not rebuild
## anything under it.
func _queue_outline_layer_sync() -> void:
	if _outline_panel == null or not _outline_panel.visible or _outline_scope != OutlinePanel.Scope.LAYER \
			or _outline_layer_sync_queued:
		return
	_outline_layer_sync_queued = true
	call_deferred("_flush_outline_layer_sync")


func _flush_outline_layer_sync() -> void:
	_outline_layer_sync_queued = false
	_sync_outline_layer_block()


## The Layer block's main button: Add / Update the active layer's border. While the settings page is open on that layer it
## applies the page's DRAFT (what the user is looking at); otherwise it regenerates from the layer's own recipe. A refusal
## reaches the status line and flashes the row, pushing no undo step.
func _on_outline_layer_apply() -> void:
	if _doc != null and _outline_wrap == OutlinePanel.Wrap.SELECTION:
		_outline_selection_apply()
		return
	var l := _doc.layers.get_layer(_active_layer) if _doc != null else null
	if l == null:
		return
	if _lb_panel.visible and _lb_session.layer_id == l.id:
		_on_lb_apply()
		return
	_rebuild_layer_border(l.id, null, -1)


func _on_outline_layer_settings() -> void:
	if _outline_wrap == OutlinePanel.Wrap.SELECTION:
		_open_selection_outline_page()
		return
	_open_layer_border_panel(_active_layer)


## The Layer block's main button with Wrap = Selection: one silhouette round the selection, minted at once from the sticky
## recipe -- planned BEFORE begin_change() like every op.
func _outline_selection_apply() -> void:
	var rcp := _selection_recipe_seed()
	_apply_selection_outline(OutlineSilhouette.plan(_doc, _outline_selection_source(), rcp), rcp)


## Commits a selection silhouette plan (`OutlineSilhouette.plan`): ONE undo step, the new shapes selected, the recipe
## remembered for the next one (this session only). A refusal reaches the status line and pushes nothing.
func _apply_selection_outline(p: Dictionary, recipe: LayerBorderRecipe) -> void:
	var why: String = p["refusal"]
	if not why.is_empty():
		_status.set_action_result("Outline Selection: " + why)
		DebugLog.line("[lborder] silhouette refused: %s" % why)
		return
	_ctx.begin_change()
	var made := OutlineSilhouette.apply(_doc, p)
	_ctx.end_change()
	_selection_recipe = recipe.duplicate()
	var sets := OutlineSilhouette.result_sets(_doc, made)
	_selection.select_sets(sets["vertices"], sets["edges"], sets["faces"], PackedInt32Array())
	_refresh_layers()
	DebugLog.line("[lborder] silhouette shapes=%d out=%d rings=%d" % [made.size(), (p["regions"] as Array).size(), recipe.rings.size()])
	DebugLog.verbose_line("[lborder] silhouette out=%s" % DebugLog.ids("f", made))
	_status.set_action_result("Outline Selection: %d shape%s behind the selection (%s)" % [made.size(),
		"" if made.size() == 1 else "s", recipe.summary()])


## Opens the Layer Border page as the outline of the CURRENT selection: the shapes are FROZEN at open (the page does not
## follow the active layer or the selection), the title reads "Outline Selection" and the main button "Create Outline".
func _open_selection_outline_page() -> void:
	var source := _outline_selection_source()
	var why := source.refusal(_doc)
	if not why.is_empty():
		_status.set_action_result("Outline Selection: " + why)
		return
	_close_op_pages(_lb_panel)
	_close_layer_border_panel()  # a layer's page first: its draft, colour popup and ghost are not this one's
	var rcp := _selection_recipe_seed()
	var shapes := int(source.scope(_doc, rcp)["shapes"])
	_lb_session.open_selection(source, source.host_layer(_doc), rcp)
	_lb_panel.visible = true
	_lb_panel.open_selection("%d shape%s" % [shapes, "" if shapes == 1 else "s"], rcp, _border_style_clip != null)
	DebugLog.line("[lborder] open selection shapes=%d rings=%d" % [shapes, rcp.rings.size()])
	_refresh_lb_preview(false)


func _on_outline_layer_remove() -> void:
	if _outline_wrap == OutlinePanel.Wrap.SELECTION:
		return
	_on_layer_border_remove_requested(_active_layer)


## Layers shape-row menu "Add Outline" / "Remove Outline" (one seed).
func _on_shape_outline_requested(seed_id: int, on: bool) -> void:
	_on_shapes_outline([seed_id], on)


## Add / Remove Outline on whole SHAPES (every member of a compound, so CompoundStroke groups them), one undo
## step, re-filtered through the shared TopologyOps.outline_*_targets predicates and refused before begin_change().
func _on_shapes_outline(seed_ids: Array[int], on: bool) -> void:
	var targets := TopologyOps.outline_add_targets(_doc, seed_ids) if on else TopologyOps.outline_remove_targets(_doc, seed_ids)
	if targets.is_empty():
		return
	var faces: Array[int] = []
	for seed_id in targets:
		faces.append_array(TopologyOps.outline_members(_doc, seed_id))
	_stroke_edit.flush()
	_ctx.begin_change()
	for fid in faces:
		if on:
			_stamp_outline(fid)
		else:
			_doc.faces.clear_stroke(fid)
	_ctx.end_change()
	_resync_stroke_edit()
	_sync_outline_panel()
	_refresh_layers()
	DebugLog.line("[stroke] %s shapes=%d" % ["add" if on else "remove", targets.size()])
	DebugLog.verbose_line("[stroke] in=%s" % DebugLog.ids("f", targets))


## Tells the Outline section how many export pixels one grid cell is in the open document: its width spin shows
## pixels while a face stores cells. Cheap (a no-op rescale when nothing changed), so every sync pushes it.
func _push_outline_scale() -> void:
	if _outline_panel != null and _doc != null:
		_outline_panel.set_px_per_cell(float(_doc.px_per_cell))


## Pushes OutlinePanel's width/align/join/colour/Remove state from ground truth: the value(s) the
## selected eligible faces share (mixed leaves align/join both un-pressed -- TopologyOps
## .common_stroke_align/_join's own "nothing definite to show" contract, CurveKindPanel's
## precedent), or -- with nothing selected -- the sticky defaults, so the panel always shows either
## what IS or what's about to be. Width/colour show the first selected face's own value (no
## separate mixed-state indicator exists anywhere else in this codebase either, see
## RecolorSession.seed_color).
func _sync_outline_panel() -> void:
	if _outline_panel == null:
		return
	_push_outline_scale()
	if not _outline_panel.visible:
		return
	if _outline_scope == OutlinePanel.Scope.LAYER:
		_sync_outline_layer_block()
		return
	var targets := _stroke_targets()
	var line_targets := _stroke_line_targets()
	if targets.is_empty() and line_targets.is_empty():
		_outline_panel.set_width(_ctx.px_to_cells(_ctx.stroke_default_width_px))
		_outline_panel.set_align(_ctx.stroke_default_align)
		_outline_panel.set_join(_ctx.stroke_default_join)
		_outline_panel.set_cap(_ctx.line_default_cap)
		_outline_panel.set_color(_ctx.stroke_default_color)
		# Nothing selected -- both rows are pure default-pickers, nothing to gate against.
		_outline_panel.set_align_enabled(true)
		_outline_panel.set_cap_enabled(true)
	else:
		_outline_panel.set_width(_stroke_edit.seed_width())
		_outline_panel.set_align(TopologyOps.common_stroke_align(_doc, targets, _ctx.stroke_default_align) if not targets.is_empty() else _ctx.stroke_default_align)
		_outline_panel.set_join(_common_stroke_join_across(targets, line_targets))
		_outline_panel.set_cap(TopologyOps.common_line_stroke_cap(_doc, line_targets) if not line_targets.is_empty() else _ctx.line_default_cap)
		_outline_panel.set_color(_stroke_edit.seed_color())
		# ALIGN means nothing for an open path, CAP means nothing for a closed one -- a mixed
		# face+line selection disables both (see OutlinePanel's own class doc).
		_outline_panel.set_align_enabled(line_targets.is_empty())
		_outline_panel.set_cap_enabled(targets.is_empty())
	# A strokeless Line is invisible everywhere, so Remove Stroke stays face-only -- see
	# _on_stroke_remove_requested's own doc comment.
	_outline_panel.set_remove_enabled(line_targets.is_empty() and TopologyOps.any_face_has_stroke(_doc, targets))
	_outline_panel.set_add_enabled(TopologyOps.any_face_without_stroke(_doc, targets))
	var expand_why := OutlineExpand.refusal(_doc, targets)
	_outline_panel.set_expand_state(expand_why.is_empty(),
		"Turns each selected Outside outline into an ordinary shape behind its parent" if expand_why.is_empty() else expand_why)


## FaceData.StrokeJoin is shared between a face's closed stroke and a Line's open one -- the
## JOIN row's own "what does the whole current target set agree on" reading, combining
## TopologyOps.common_stroke_join/common_line_stroke_join across both kinds at once (each already
## answers -1 for "mixed or empty" on its own kind; this treats a face/line DISAGREEMENT the same
## way).
func _common_stroke_join_across(targets: Array[int], line_targets: Array[int]) -> int:
	if targets.is_empty():
		return TopologyOps.common_line_stroke_join(_doc, line_targets)
	if line_targets.is_empty():
		return TopologyOps.common_stroke_join(_doc, targets)
	var face_join := TopologyOps.common_stroke_join(_doc, targets)
	var line_join := TopologyOps.common_line_stroke_join(_doc, line_targets)
	return face_join if face_join != -1 and face_join == line_join else -1


# --- Shape Subtract -------------------------------------------------------------
## The grid toolbar's two Subtract buttons, sharing ONE panel and one preview (see
## .claude/docs/SUBTRACT.md). "Subtract": the FRONT-most selected shape's area is boolean-subtracted
## out of every other selected shape. "Subtract Z": every selected shape instead loses what the
## selected shapes IN FRONT of it cover, so the art renders identically and only hidden overdraw is
## removed. Both preview live on canvas before Apply, with each result region refit back to curves;
## `_subtract_z` says which planner is driving, and is the ONLY difference downstream.

func _on_subtract_toggled(on: bool, _at: Rect2) -> void:
	if _doc == null or _doc.is_svg():
		_toolbar.set_subtract_pressed(false)
		return
	if on:
		_open_subtract(false)
	elif not _subtract_z:
		# Pressing the OTHER button while this one is open unpresses this one (set_subtract_pressed),
		# which lands here -- closing then would tear down the panel the other button just opened.
		if _subtract_panel.visible:
			DebugLog.line("[subtract] close")
		_close_subtract()


## The Z button's twin handler -- same panel, same preview, same Apply, different planner. Toggling
## one while the other is open is a MODE SWITCH rather than a close: _open_subtract re-points the
## panel and re-plans, and set_subtract_pressed unpresses whichever button is no longer the mode.
func _on_subtract_z_toggled(on: bool, _at: Rect2) -> void:
	if _doc == null or _doc.is_svg():
		_toolbar.set_subtract_pressed(false)
		return
	if on:
		_open_subtract(true)
	elif _subtract_z:
		if _subtract_panel.visible:
			DebugLog.line("[subtract-z] close")
		_close_subtract()


## Deliberate deviation from _open_grid_filter/_open_outline: no _tools.set_edit_mode(...)
## call. The button's own gate already requires Face or Shape mode, and forcing one over the other
## would fight the user -- Face mode is how a single face of a multi-face shape gets cut, Shape mode
## is how a whole shape does. A selection that is not cuttable yet is not blocked either: the panel
## opens and its refusal line explains what is missing.
func _open_subtract(z: bool) -> void:
	_close_op_pages(_subtract_panel)
	_target_pick.clear()  # the cutter starts EMPTY on every open, a mode switch included (TARGET_PICK.md)
	_subtract_pick_seen = -1
	_subtract_z = z
	_subtract_panel.set_mode(z)
	_subtract_panel.visible = true
	_toolbar.set_subtract_pressed(true, z)  # unpresses the other of the pair -- one panel, one mode
	_refresh_subtract_preview()
	var scope := _subtract_scope(z)
	DebugLog.line("[%s] open scope=%s faces=%d min_area=%s -> %s" % ["subtract-z" if z else "subtract",
		"all" if z and _whole_asset_fallback() else "selection", scope.size(),
		DebugLog.num(_subtract_panel.min_area()), _plan_outcome(_subtract_plan)])
	DebugLog.verbose_line("[%s] scope=%s" % ["subtract-z" if z else "subtract", DebugLog.ids("f", scope)])


func _close_subtract() -> void:
	if _subtract_panel == null:
		return
	# Only disarm a ghost this panel actually owns: _close_op_pages calls every closer, and
	# the ghost channel is SHARED with Simplify (CanvasView._ghost_armed), so an unconditional clear
	# here would wipe the ghost the sibling panel just armed.
	if _subtract_panel.visible:
		_canvas.clear_shape_ghost()
		_target_pick.clear()
		_canvas.clear_target_faces()
	_subtract_panel.visible = false
	_toolbar.set_subtract_pressed(false)
	_subtract_plan = {}
	_subtract_replan_queued = false
	_subtract_z = false


func _on_subtract_cancelled() -> void:
	var tag := "subtract-z" if _subtract_z else "subtract"
	_close_subtract()
	DebugLog.line("[%s] cancel" % tag)


func _on_subtract_min_area_changed(area: float) -> void:
	_refresh_subtract_preview()
	DebugLog.verbose_line("[%s] params min_area=%s -> %s" % ["subtract-z" if _subtract_z else "subtract",
		DebugLog.num(area), _plan_outcome(_subtract_plan)])


## Collapses a burst of SelectionModel.changed emissions into ONE re-plan. Shape-mode click-select
## adds every vertex/edge/face of the shape individually (EditTool._select_target), so a single click
## on a big shape emits `changed` hundreds of times -- and a plan is a Clipper run per target face.
## call_deferred lands once per frame, which is the same "batch the sweep" rule CLAUDE.md states for
## the draw path.
func _queue_subtract_replan() -> void:
	if _subtract_panel == null or not _subtract_panel.visible or _subtract_replan_queued:
		return
	_subtract_replan_queued = true
	call_deferred("_flush_subtract_replan")


func _flush_subtract_replan() -> void:
	_subtract_replan_queued = false
	_refresh_subtract_preview()


## Re-plans and re-arms the ghost. ShapeSubtract.plan is PURE -- no document mutation, no history
## entry (see .claude/docs/SUBTRACT.md for why an additive ghost was chosen over a document-clone
## preview for this op). Scope is
## `_subtract_scope`: the picked cutter cuts the selected shapes.
func _refresh_subtract_preview() -> void:
	if _doc == null or _doc.is_svg() or _subtract_panel == null or not _subtract_panel.visible:
		return
	var picked := _subtract_scope(_subtract_z)
	_subtract_plan = _subtract_plan_for(picked)
	if _subtract_z:
		# No single cutter in Z mode -- the panel hides that row, so only the replaced count is named.
		var cz := ShapeSubtract.candidates_z(_doc, picked)
		_subtract_panel.set_picks("", (cz["targets"] as Array).size(), _whole_asset_fallback())
	else:
		var c := ShapeSubtract.candidates(_doc, _target_pick.target(), picked)
		_subtract_panel.set_picks(_face_label(int(c["cutter"])), (c["targets"] as Array).size())
		_subtract_panel.set_picking(_target_pick.is_picking())
		_subtract_panel.set_pick_enabled(_subtract_mode_active())
		var shown: Array[int] = []
		shown.assign(c["cutters"])
		_canvas.set_target_faces(shown)  # the cutter's whole shape, green
	_subtract_panel.set_report(_subtract_plan)
	_arm_subtract_preview()


## The planner for the open mode -- the ONE place the two ops are chosen between, shared by the
## preview and Apply so the ghost and the commit can never come from different planners.
func _subtract_plan_for(picked: Array[int]) -> Dictionary:
	if _subtract_z:
		return ShapeSubtract.plan_z(_doc, picked, _subtract_panel.min_area())
	return ShapeSubtract.plan(_doc, _target_pick.target(), picked, _subtract_panel.min_area())


## A face's display text for the panel/status line: its own name, else the "Shape N" fallback the
## Layers panel shows for an unnamed one (by id here -- the panel's own index is per-layer and needs
## its whole row build to derive).
func _face_label(fid: int) -> String:
	if _doc == null or fid == -1:
		return ""
	var f := _doc.faces.get_face(fid)
	if f == null:
		return ""
	return f.name if not f.name.is_empty() else "Shape %d" % fid


## Builds one already-bridged (SvgFlatten.bridged_polygon) ghost ring per planned region, tinted by
## its source face's own fill, plus the hidden-fid list (every touched face, vanished ones
## included -- a vanishing face must disappear from the preview too). The rings come from the plan's
## *_rings entries, which are sampled from the very subpaths Apply will mint, so the ghost shows the
## refit CURVE rather than the flat boolean output.
func _arm_subtract_preview() -> void:
	var faces: Array = _subtract_plan.get("faces", [])
	if faces.is_empty():
		_canvas.clear_shape_ghost()
		return
	if _subtract_z:
		_arm_subtract_z_preview(faces)
		return
	var rings: Array[PackedVector2Array] = []
	var colors := PackedColorArray()
	var hidden := PackedInt32Array()
	for entry in faces:
		var fid: int = entry["fid"]
		hidden.append(fid)
		var f := _doc.faces.get_face(fid)
		if f == null:
			continue
		var outer_rings: Array[PackedVector2Array] = entry["outer_rings"]
		for i in outer_rings.size():
			rings.append(outer_rings[i])
			colors.append(f.fill)
	_canvas.set_shape_ghost(rings, colors, hidden)


## Subtract Z's preview: each trimmed shape drawn OPAQUE at its own paint-order slot
## (`set_shape_ghost_in_place`, Simplify's channel) plus the edges the trim creates traced on top. Z
## promises the art renders identically, so the translucent overlay plain Subtract uses -- drawn above
## everything, the shapes behind showing through -- showed a picture the result would never have; this
## shows the result, and the outline shows what was trimmed. One mesh per face, its regions
## triangulated through FillTriangulator, the canvas's own fill chain, so nothing the canvas fills can
## drop out of the preview.
##
## The outline is the plan's `cut_runs` only, open: tracing each result piece's whole ring drew every
## kept side of a barely-nicked shape and every seam between pieces of one shape (a converted SVG's
## hole-split cut lines) as blue lines across the art -- read as a conversion bug on maga56_grid
## (2026-09-27), and an untouched piece next to a trimmed one looked "ignored".
func _arm_subtract_z_preview(faces: Array) -> void:
	var meshes: Array[PackedVector2Array] = []
	var colors := PackedColorArray()
	var indices: Array[PackedInt32Array] = []
	var ring_fids := PackedInt32Array()
	var hidden := PackedInt32Array()
	var outlines: Array[PackedVector2Array] = []
	for entry in faces:
		var fid: int = entry["fid"]
		hidden.append(fid)
		var f := _doc.faces.get_face(fid)
		if f == null:
			continue
		var world := PackedVector2Array()
		var idx := PackedInt32Array()
		outlines.append_array(entry["cut_runs"] as Array[PackedVector2Array])
		var outer_rings: Array[PackedVector2Array] = entry["outer_rings"]
		for i in outer_rings.size():
			var filled := FillTriangulator.ring(outer_rings[i])
			var offset := world.size()
			world.append_array(filled["world"])
			for k in (filled["idx"] as PackedInt32Array):
				idx.append(k + offset)
		if world.is_empty():
			continue  # vanished: hidden, nothing drawn in its place
		meshes.append(world)
		indices.append(idx)
		colors.append(f.gradient.to_gradient().sample(0.5) if f.gradient != null else f.fill)
		ring_fids.append(fid)
	_canvas.set_shape_ghost_in_place(meshes, colors, indices, ring_fids, hidden, outlines,
		PackedVector2Array(), PackedVector2Array(), true)


## Enabled in Face or Shape mode with 1+ selected face that could take part (plain Subtract: the cutter is
## picked in the panel, so one shape to cut is enough; Subtract Z still wants 2) -- Hull's own gate
## (_hull_mode_active + a candidate list), since this op is scoped by the SELECTION too. The cheap
## count is deliberate: this runs on EVERY SelectionModel.changed emission, and Shape-mode select
## emits once per id, so the precise `candidates()` (a paint-order scan) would be quadratic here.
## The finer legality stays in the PANEL's refusal line, which can say WHY an otherwise-plausible
## selection is not cuttable. Subtract Z is also live with nothing selected, in any mode (the
## whole-asset fallback); plain Subtract needs a cutter and something selected to cut, so it never is.
func _refresh_subtract_enabled() -> void:
	var active := _subtract_mode_active()
	_toolbar.set_subtract_enabled(
		active and ShapeSubtract.eligible_count(_doc, _subtract_scope(false)) >= 1,
		(active or _whole_asset_fallback()) and ShapeSubtract.eligible_count(_doc, _subtract_scope(true)) >= 2)


## The faces Subtract plans over: the raw FACE selection -- or, for Subtract Z (`z`) with nothing
## selected at all, every face of the asset (`_whole_asset_fallback`).
func _subtract_scope(z: bool) -> Array[int]:
	if z and _whole_asset_fallback():
		return _doc.faces.ids()
	return _selection.of_kind(SelectionModel.Kind.FACE)


func _subtract_mode_active() -> bool:
	if _doc == null or _doc.is_svg():
		return false
	if _tools.active_id() != ToolController.Id.EDIT:
		return false
	var m := _tools.edit_mode()
	return m == EditTool.Mode.FACE or m == EditTool.Mode.SHAPE


## One undo step. Re-runs plan() itself rather than trusting `_subtract_plan` -- a slider drag can
## beat the panel's debounce -- and the precondition check runs BEFORE begin_change(), which
## snapshots unconditionally, so a no-op Apply leaves no dead undo step (CLAUDE.md "Every persisted
## document mutation is an undo step"). _on_simplify_apply_requested follows both rules too.
func _on_subtract_apply_requested() -> void:
	if _doc == null or _doc.is_svg():
		return
	var z := _subtract_z
	var picked := _subtract_scope(z)
	var whole := z and _whole_asset_fallback()
	var p := _subtract_plan_for(picked)
	if not bool(p.get("changed", false)):
		var why: String = p.get("refusal", "")
		_status.set_action_result("Subtract: " + (why if not why.is_empty() else "nothing to subtract"))
		DebugLog.line("[%s] refused: %s" % ["subtract-z" if z else "subtract",
			why if not why.is_empty() else "nothing to subtract"])
		_close_subtract()
		return
	var cutter: int = p["cutter"]
	var cutter_name := _face_label(cutter)
	var faces_touched := (p["faces"] as Array).size()
	# Z mode leaves the front-most picks standing -- keep them selected alongside the new regions,
	# since they are as much part of the result as the shapes that were replaced.
	var survivors: Array[int] = []
	if z and not whole:
		for fid in picked:
			if not _subtract_plan_touches(p, fid):
				survivors.append(fid)
	# Close + disarm BEFORE the mutation: end_change() fires _after_model_change SYNCHRONOUSLY, and
	# its own re-plan hook would otherwise rebuild a ghost over the geometry just committed.
	_close_subtract()
	_ctx.begin_change()
	var res := ShapeSubtract.apply(_doc, p)
	_ctx.end_change()
	var new_fids: Array = res["faces"]
	var vanished := int(res["vanished"])
	if new_fids.is_empty() and vanished == 0:
		return  # apply() rejected a stale plan -- end_change() already resynced, nothing to select
	if not whole:  # a whole-asset trim leaves the selection empty, so a re-run covers the asset again
		var to_select := new_fids.duplicate()
		for fid in survivors:
			if _doc.faces.has(fid):
				to_select.append(fid)
		_select_subtract_result(to_select)
	var touched_fids: Array[int] = []
	for entry in (p["faces"] as Array):
		touched_fids.append(int(entry["fid"]))
	if z:
		DebugLog.line("[subtract-z] apply trimmed=%d regions=%d parts=%d merged=%d dropped=%d removed=%d kept_whole=%d junctions=%d min_area=%s scope=%s" % [
			faces_touched, new_fids.size(), int(p["parts"]), int(res.get("merged", 0)), int(p["discarded"]), vanished,
			int(p["kept_stroke"]) + int(p["kept_complex"]), int(res.get("split", 0)),
			DebugLog.num(_subtract_panel.min_area()), "all" if whole else "selection"])
		DebugLog.verbose_line("[subtract-z] in=%s out=%s" % [DebugLog.ids("f", touched_fids), DebugLog.ids("f", new_fids)])
		_status.set_action_result("Trimmed %d shape(s): %d region(s)" % [faces_touched, new_fids.size()])
		return
	DebugLog.line("[subtract] apply cutter=f%d targets=%d regions=%d parts=%d merged=%d dropped=%d removed=%d exact=%d flattened=%d junctions=%d min_area=%s" % [
		cutter, faces_touched, new_fids.size(), int(p["parts"]), int(res.get("merged", 0)),
		int(p["discarded"]), vanished, int(p["exact"]), int(p["flattened"]), int(res.get("split", 0)),
		DebugLog.num(_subtract_panel.min_area())])
	DebugLog.verbose_line("[subtract] in=%s out=%s" % [DebugLog.ids("f", touched_fids), DebugLog.ids("f", new_fids)])
	_status.set_action_result("Subtracted '%s' from %d shape(s): %d region(s)" % [
		cutter_name, faces_touched, new_fids.size()])


## True when `fid` is one of the faces `p` replaces -- i.e. it will not survive Apply. Z mode uses it
## to keep the untouched (front-most) picks in the post-Apply selection.
func _subtract_plan_touches(p: Dictionary, fid: int) -> bool:
	for entry in (p.get("faces", []) as Array):
		if int(entry["fid"]) == fid:
			return true
	return false


## Unions shape_component over every new face and selects the result -- the "select the
## result" pattern _on_target_apply_requested/_on_split_requested use. A compound's parts ride along with
## their primary (shape_component jumps `part_of`); a Border is not selected, the same as
## _on_target_apply_requested.
func _select_subtract_result(new_fids: Array) -> void:
	var ids: Dictionary = {"vertices": [], "edges": [], "faces": []}
	for fid in new_fids:
		var comp := TopologyOps.shape_component(_doc, int(fid))
		for v in comp["vertices"]:
			(ids["vertices"] as Array).append(v)
		for e in comp["edges"]:
			(ids["edges"] as Array).append(e)
		for f in comp["faces"]:
			(ids["faces"] as Array).append(f)
	_select_pasted(ids)


# --- Shape Simplify -------------------------------------------------------------
## The grid toolbar's Simplify button and its panel (see .claude/docs/SIMPLIFY.md): every selected
## shape loses the vertices whose detail a curved edge can carry instead, previewed live on canvas
## before Apply. Structurally Subtract's twin -- a pure plan() driving both the ghost and the
## commit, a debounced re-plan, another mutually-exclusive op page -- but the commit
## rewrites each face's loop IN PLACE rather than minting a replacement, so a shape keeps its id,
## name, tags, paint and z-order.

func _on_simplify_toggled(on: bool, _at: Rect2) -> void:
	if _doc == null or _doc.is_svg():
		_toolbar.set_simplify_pressed(false)
		return
	if on:
		_open_simplify()
	else:
		if _simplify_panel.visible:
			DebugLog.line("[simplify] close")
		_close_simplify()


## No _tools.set_edit_mode(...) call, _open_subtract's own deliberate deviation from
## _open_grid_filter: the button's gate already requires Face, Shape or Layer mode, and forcing one
## over another would fight the user.
##
## Re-entrant: a Layer Border row's "Simplify" calls this with the panel already open, and must keep
## the slider the user is still dragging -- only a fresh open seeds the sticky strength.
func _open_simplify() -> void:
	var already_open := _simplify_panel.visible
	_close_op_pages(_simplify_panel)
	_simplify_panel.visible = true
	_toolbar.set_simplify_pressed(true)
	_simplify_cache = ShapeSimplify.Cache.new()
	_canvas.set_selection_outline_hidden(true)  # let the ghost's own preview line/dots read clearly
	if not already_open:
		# The last APPLIED strength, so a re-run (after Update Grid Asset replaced the copy) is Apply.
		_simplify_panel.set_strength(float(Settings.get_int(SettingsKeys.SECTION_UI,
			SettingsKeys.UI_SIMPLIFY_STRENGTH, roundi(ShapeSimplify.DEFAULT_STRENGTH))))
	_refresh_simplify_preview()
	var scope := _simplify_scope()
	DebugLog.line("[simplify] open scope=%s faces=%d strength=%s -> %s" % ["all" if _whole_asset_fallback() else "selection",
		scope.size(), DebugLog.num(_simplify_panel.strength()), _plan_outcome(_simplify_plan)])
	DebugLog.verbose_line("[simplify] scope=%s" % DebugLog.ids("f", scope))


func _close_simplify() -> void:
	if _simplify_panel == null:
		return
	if _simplify_panel.visible:
		_canvas.clear_shape_ghost()
		_canvas.set_selection_outline_hidden(false)
	_simplify_panel.visible = false
	_toolbar.set_simplify_pressed(false)
	_simplify_plan = {}
	_simplify_replan_queued = false
	_simplify_cache = null


func _on_simplify_cancelled() -> void:
	_close_simplify()
	DebugLog.line("[simplify] cancel")


func _on_simplify_strength_changed(strength: float) -> void:
	_refresh_simplify_preview()
	DebugLog.verbose_line("[simplify] params strength=%s -> %s" % [DebugLog.num(strength), _plan_outcome(_simplify_plan)])


## _queue_subtract_replan's twin, for the same reason: Shape-mode click-select emits
## SelectionModel.changed once PER id, and a plan runs the reducer over every selected face.
func _queue_simplify_replan() -> void:
	if _simplify_panel == null or not _simplify_panel.visible or _simplify_replan_queued:
		return
	_simplify_replan_queued = true
	call_deferred("_flush_simplify_replan")


func _flush_simplify_replan() -> void:
	_simplify_replan_queued = false
	_refresh_simplify_preview()


## Re-plans and re-arms the ghost. ShapeSimplify.plan is PURE -- no document mutation, no history
## entry. Scope is `_simplify_scope()`. Passes `_simplify_cache` so every tick after the first
## geometry-changing one is a cheap CurveReduce.at() replay rather than a fresh reduction.
##
## Skips the plan entirely -- no ghost, no readout beyond the shape count -- once the selection is
## over `_simplify_live_budget` (ShapeSimplify.LIVE_PREVIEW_ANCHOR_BUDGET, see its doc comment for
## the measured cost it bounds). Apply is unaffected -- `_on_simplify_apply_requested` always runs
## the real plan()/apply(), a deliberate one-time wait rather than a live freeze.
func _refresh_simplify_preview() -> void:
	if _doc == null or _doc.is_svg() or _simplify_panel == null or not _simplify_panel.visible:
		return
	var picked := _simplify_scope()
	_simplify_panel.set_picks(ShapeSimplify.eligible_count(_doc, picked), _whole_asset_fallback())
	var anchor_total := ShapeSimplify.eligible_anchor_total(_doc, picked)
	if anchor_total > _simplify_live_budget:
		_simplify_plan = {}
		_canvas.clear_shape_ghost()
		_simplify_panel.set_preview_skipped(anchor_total)
		return
	_simplify_plan = ShapeSimplify.plan(_doc, picked, _simplify_panel.strength(), _simplify_cache)
	_simplify_panel.set_report(_simplify_plan)
	_arm_simplify_ghost()


## The plan already carries its own IN-PLACE ghost arrays (rings, pre-triangulated indices, ring
## fids, fids to hard-skip, unbridged outlines, and survivor dots), so this only forwards them --
## unlike Subtract's own _arm_subtract_preview, which rebuilds them from per-region entries.
func _arm_simplify_ghost() -> void:
	var rings: Array[PackedVector2Array] = _simplify_plan.get("rings", [] as Array[PackedVector2Array])
	if rings.is_empty():
		_canvas.clear_shape_ghost()
		return
	_canvas.set_shape_ghost_in_place(rings, _simplify_plan["colors"], _simplify_plan["indices"],
		_simplify_plan["ring_fids"], _simplify_plan["hidden"], _simplify_plan["outlines"],
		_simplify_plan["dots_smooth"], _simplify_plan["dots_corner"])


## Enabled in Face, Shape or Layer mode -- or in any mode with nothing selected, the whole-asset
## fallback -- with 1+ face in `_simplify_scope()` that could be simplified, through the CHEAP
## eligible_count (this runs on every SelectionModel.changed emission). The finer legality stays in
## the panel's refusal line.
func _refresh_simplify_enabled() -> void:
	_toolbar.set_simplify_enabled((_simplify_mode_active() or _whole_asset_fallback())
		and ShapeSimplify.eligible_count(_doc, _simplify_scope()) >= 1)


func _simplify_mode_active() -> bool:
	if _subtract_mode_active():
		return true
	return _doc != null and not _doc.is_svg() and _tools.active_id() == ToolController.Id.EDIT \
		and _tools.edit_mode() == EditTool.Mode.LAYER


## The faces Simplify plans over: the raw FACE selection -- which already holds a whole layer after a
## canvas Layer-mode click, a Layer-mode layer row click or a layer row's "Select All" -- except in
## Layer mode with no face selected (the row's selection cleared since), where the Layers panel's
## own layer-row picks stand in: every face on
## each picked layer and its sub-layers, deduped since a layer and its own sub-layer can both be
## picked. Outside Layer mode those picks are ignored, so a stale layer row can never widen a Face/
## Shape-mode pick. With nothing selected at all, every face of the asset (`_whole_asset_fallback`).
func _simplify_scope() -> Array[int]:
	var picked := _selection.of_kind(SelectionModel.Kind.FACE)
	if not picked.is_empty():
		return picked
	if _whole_asset_fallback():
		return _doc.faces.ids()
	if _tools.edit_mode() != EditTool.Mode.LAYER:
		return picked
	var seen: Dictionary[int, bool] = {}
	for lid in _layers.selected_layer_ids():
		if not _doc.layers.has(lid):
			continue
		for fid in TopologyOps.layer_faces(_doc, lid):
			if not seen.has(fid):
				seen[fid] = true
				picked.append(fid)
	return picked


## True when Simplify and Subtract Z cover the WHOLE asset: nothing at all is selected (no vertex,
## edge, face or line) and, in Layer mode, no Layers-panel layer row is picked either -- a picked
## but empty layer stays an empty scope rather than widening to everything.
func _whole_asset_fallback() -> bool:
	if _doc == null or _doc.is_svg() or not _selection.is_empty():
		return false
	if _tools.edit_mode() != EditTool.Mode.LAYER:
		return true
	for lid in _layers.selected_layer_ids():
		if _doc.layers.has(lid):
			return false
	return true


## One undo step for the whole batch. Re-runs plan() rather than trusting `_simplify_plan` (a slider
## drag can beat the panel's debounce), checks the precondition BEFORE begin_change() so a no-op
## Apply leaves no dead undo step, and closes the panel before mutating because end_change() fires
## _after_model_change synchronously -- _on_subtract_apply_requested's discipline verbatim.
func _on_simplify_apply_requested() -> void:
	if _doc == null or _doc.is_svg():
		return
	var picked := _simplify_scope()
	var whole := _whole_asset_fallback()
	var p := ShapeSimplify.plan(_doc, picked, _simplify_panel.strength(), _simplify_cache,
		false)  # Apply never draws the ghost -- skip building it
	if not bool(p.get("changed", false)):
		var why: String = p.get("refusal", "")
		_status.set_action_result("Simplify: " + (why if not why.is_empty() else "nothing to simplify"))
		DebugLog.line("[simplify] refused: %s" % (why if not why.is_empty() else "nothing to simplify"))
		_close_simplify()
		return
	var before := int(p["before"])
	var after := int(p["after"])
	_close_simplify()
	_ctx.begin_change()
	var res := ShapeSimplify.apply(_doc, p)
	_ctx.end_change()
	var touched: Array = res["faces"]
	if touched.is_empty():
		return  # apply() rejected a stale plan -- end_change() already resynced, nothing to select
	# Only a strength that really simplified something becomes the sticky default.
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_SIMPLIFY_STRENGTH,
		roundi(_simplify_panel.strength()))
	if not whole:  # a whole-asset run leaves the selection empty, so a re-run covers the asset again
		_select_subtract_result(touched)  # the shared "select the result" union, not Subtract-specific
	DebugLog.line("[simplify] apply faces=%d v=%d->%d dropped=%d curved=%d refused=%d strength=%s scope=%s" % [
		touched.size(), before, after, int(res["dropped"]), int(p["curved"]), int(p["refused"]),
		DebugLog.num(_simplify_panel.strength()), "all" if whole else "selection"])
	DebugLog.verbose_line("[simplify] in=%s out=%s" % [DebugLog.ids("f", picked), DebugLog.ids("f", touched)])
	_status.set_action_result("Simplified %d shape(s): %d -> %d vertices" % [
		touched.size(), before, after])


# --- Fit Canvas -----------------------------------------------------------------
## The toolbar's Fit button and its panel (see .claude/docs/FIT_CANVAS.md): the WHOLE asset is resized
## onto a smaller power-of-two cell frame, simplified first so its shapes survive the shrink,
## previewed live on canvas before Apply. The successor of the wheel-driven Scale button.
## Structurally Simplify's twin -- a pure plan() driving both the ghost and the commit, a debounced
## re-plan, another mutually-exclusive op page -- but scoped by the DOCUMENT rather than the
## selection, and its ghost is the exclusive whole-asset one (CanvasView.set_asset_ghost).

func _on_fit_toggled(on: bool, _at: Rect2) -> void:
	if _doc == null or _doc.is_svg():
		_toolbar.set_fit_pressed(false)
		return
	if on:
		_open_fit()
	else:
		if _fit_panel.visible:
			DebugLog.line("[fit] close")
		_close_fit()


func _open_fit() -> void:
	_close_op_pages(_fit_panel)
	_fit_panel.visible = true
	_toolbar.set_fit_pressed(true)
	_refresh_fit_preview()
	var frame := ExportBounds.compute(_doc).size
	DebugLog.line("[fit] open frame=%dx%d -> %s" % [frame.x, frame.y, _plan_outcome(_fit_plan)])


func _close_fit() -> void:
	if _fit_panel == null:
		return
	if _fit_panel.visible:
		# Only disarm a ghost this panel actually owns -- _close_op_pages calls every closer
		# and the ghost channel is shared, so an unconditional clear would wipe a sibling's ghost.
		_canvas.clear_shape_ghost()
	_fit_panel.visible = false
	_toolbar.set_fit_pressed(false)
	_fit_plan = {}
	_fit_replan_queued = false


func _on_fit_cancelled() -> void:
	_close_fit()
	DebugLog.line("[fit] cancel")


func _on_fit_params_changed() -> void:
	_refresh_fit_preview()
	DebugLog.verbose_line("[fit] params target=%d strength=%s whole=%s -> %s" % [
		_fit_panel.target_cells(), DebugLog.num(_fit_panel.strength()), _fit_panel.whole_cells(),
		_plan_outcome(_fit_plan)])


## A plan dictionary's outcome for a verbose params line: `ok`, `refused:<why>`, or `none` (no plan
## ran -- e.g. Simplify's live preview skipped over its anchor budget).
func _plan_outcome(p: Dictionary) -> String:
	if p.is_empty():
		return "none"
	if bool(p.get("changed", false)):
		return "ok"
	var why: String = p.get("refusal", "")
	return "refused:" + (why if not why.is_empty() else "no-op")


## _queue_simplify_replan's twin: a fit plan (a snapshot restore, a whole-document simplify and a
## frame search) is the heaviest plan of the five panels, so a burst of model changes (a multi-step
## edit, undo/redo) coalesces into one deferred re-plan instead of one per emission.
func _queue_fit_replan() -> void:
	if _fit_panel == null or not _fit_panel.visible or _fit_replan_queued:
		return
	_fit_replan_queued = true
	call_deferred("_flush_fit_replan")


func _flush_fit_replan() -> void:
	_fit_replan_queued = false
	_refresh_fit_preview()


## Re-reads the asset's ladder, re-plans and re-arms the ghost. FitCanvas.plan is PURE -- no
## document mutation, no history entry. An asset with no smaller frame left (it shrank under the
## panel, e.g. an undo) shows that as the refusal line and drops the ghost.
func _refresh_fit_preview() -> void:
	if _doc == null or _doc.is_svg() or _fit_panel == null or not _fit_panel.visible:
		return
	var ladder := FitCanvas.ladder(_doc)
	_fit_panel.set_ladder(ladder, ExportBounds.compute(_doc).size, FitCanvas.fitting_frame(_doc))
	if ladder.is_empty():
		_fit_plan = {}
		_fit_panel.set_report({"refusal": "Nothing smaller to fit -- the asset is already at the minimum frame"})
		_canvas.clear_shape_ghost()
		return
	_fit_plan = FitCanvas.plan(_doc, _fit_panel.target_cells(), _fit_panel.strength(), _fit_panel.whole_cells())
	_fit_panel.set_report(_fit_plan)
	_arm_fit_ghost()


## The plan carries the finished asset's own rings, colours and triangle lists, so this only forwards
## them. A refused plan has none: the canvas then shows the real art instead of a stale preview.
func _arm_fit_ghost() -> void:
	var rings: Array[PackedVector2Array] = _fit_plan.get("rings", [] as Array[PackedVector2Array])
	if rings.is_empty():
		_canvas.clear_shape_ghost()
		return
	_canvas.set_asset_ghost(rings, _fit_plan["colors"], _fit_plan["indices"], _fit_plan["frame"])


## One undo step for the whole fit. Re-runs plan() rather than trusting `_fit_plan` (a slider drag can
## beat the panel's debounce), checks the precondition BEFORE begin_change() so a no-op Apply leaves
## no dead undo step, and closes the panel before mutating because end_change() fires
## _after_model_change synchronously -- _on_simplify_apply_requested's discipline verbatim.
##
## FitCanvas.apply restores the plan's own snapshot, so like an undo it can leave selection, edit focus
## and Layers-panel highlights pointing at vertices/faces the fit removed (Simplify's dropped
## vertices, a rebuilt Layer Border's faces): _apply_ui_state, the undo path's own filter, drops them
## BEFORE end_change() so _after_model_change already sees the cleaned state.
func _on_fit_apply_requested() -> void:
	if _doc == null or _doc.is_svg():
		return
	var p := FitCanvas.plan(_doc, _fit_panel.target_cells(), _fit_panel.strength(), _fit_panel.whole_cells())
	if not bool(p.get("changed", false)):
		var why: String = p.get("refusal", "")
		_status.set_action_result("Fit Canvas: " + (why if not why.is_empty() else "already fits at this size"))
		DebugLog.line("[fit] refused: %s" % (why if not why.is_empty() else "already fits"))
		_close_fit()
		return
	var before_frame: Vector2i = p["before_frame"]
	var after_frame: Vector2i = p["after_frame"]
	var before_v := int(p["before_vertices"])
	var after_v := int(p["after_vertices"])
	_close_fit()
	var ui := _capture_ui_state()
	_ctx.begin_change()
	var res := FitCanvas.apply(_doc, p)
	if bool(res["applied"]):
		_apply_ui_state(ui)
	_ctx.end_change()
	if not bool(res["applied"]):
		return  # apply() rejected a stale plan -- end_change() already resynced
	DebugLog.line("[fit] apply frame=%dx%d->%dx%d x%s v=%d->%d dropped=%d borders_rebuilt=%d strength=%s" % [
		before_frame.x, before_frame.y, after_frame.x, after_frame.y, DebugLog.num(float(p["factor"])),
		before_v, after_v, int(p["dropped"]), int(p["borders_rebuilt"]), DebugLog.num(_fit_panel.strength())])
	_status.set_action_result("Fit to %d x %d cells: %d -> %d vertices" % [
		after_frame.x, after_frame.y, before_v, after_v])


## The Fit button is live whenever the asset offers a smaller power-of-two frame -- no selection or
## mode gate, unlike its sibling op pages (a fit resizes the whole asset). FitCanvas.ladder is
## one ExportBounds pass, the same cost the status bar already pays on every model change.
func _refresh_fit_enabled() -> void:
	_toolbar.set_fit_enabled(_doc != null and not _doc.is_svg() and not FitCanvas.ladder(_doc).is_empty())


# --- SVG Colors ----------------------------------------------------------------
## The SVG toolbar's Colors button/panel -- suggests groups of shapes with near-identical FILL
## colours (SvgColorSuggest), lets the user check some groups and pick a target colour per group,
## then repaints every checked group at once. Pushes exactly one undo step per Repaint (or none for
## a no-op run); the hover/checked-set canvas outline and Isolate are app-only view state, the same
## CanvasView.SVG_FILTER_DIM precedent Filter's own Isolate uses. See .claude/docs/SVG_ASSETS.md
## "Similar Colors".

func _on_svg_colors_toggled(on: bool, _at: Rect2) -> void:
	if _doc == null or not _doc.is_svg():
		_toolbar.set_svg_colors_pressed(false)
		return
	if on:
		_open_svg_colors()
	else:
		if _svg_colors_panel.visible:
			DebugLog.line("[svg-colors] close")
		_close_svg_colors()


func _open_svg_colors() -> void:
	_close_svg_filter()  # the two SVG pages share the dock's page slot -- never both open at once
	var ids := _svg_selection.ids()
	var label := "selection" if not ids.is_empty() else "all"
	_svg_colors_scope_ids = ids
	_svg_colors_scope_label = label
	_svg_colors_isolate = false
	_restat_svg_colors()
	_svg_colors_panel.set_scope(_svg_colors_rows, label)
	_svg_colors_panel.visible = true
	DebugLog.line("[svg-colors] open scope=%s paths=%d" % [label, _svg_colors_rows.size()])


func _close_svg_colors() -> void:
	_svg_colors_panel.visible = false
	_toolbar.set_svg_colors_pressed(false)
	_canvas.clear_svg_filter_dim()
	_canvas.clear_svg_color_highlight()
	_svg_colors_isolate = false
	_svg_colors_scope_ids = PackedInt32Array()
	_svg_colors_rows = []


func _on_svg_colors_close_requested() -> void:
	DebugLog.line("[svg-colors] close")
	_close_svg_colors()


func _restat_svg_colors() -> void:
	_svg_colors_rows = SvgFilter.stats(_doc.svg, _svg_colors_scope_ids) if (_doc != null and _doc.is_svg()) else []


## Re-stats the pinned scope after a real SVG model change while the panel is open (a repaint that
## just emptied some groups, a tool-driven edit, or undo/redo) while KEEPING the user's tolerance --
## SvgColorsPanel.set_rows re-clusters and rebuilds rows on its own, same _refresh_svg_filter_stats
## contract.
func _refresh_svg_colors_stats() -> void:
	_restat_svg_colors()
	_svg_colors_panel.set_rows(_svg_colors_rows)


func _on_svg_colors_highlight_requested(ids: PackedInt32Array) -> void:
	_canvas.set_svg_color_highlight(ids)


func _on_svg_colors_isolate_toggled(on: bool) -> void:
	DebugLog.line("[svg-colors] isolate=%s" % on)
	_svg_colors_isolate = on
	_apply_svg_colors_isolate()


## Dims every row of the pinned scope that isn't part of ANY suggested group -- app-only canvas view
## state, no document field, no undo entry (see CanvasView.SVG_FILTER_DIM's doc comment). Reuses
## set_svg_filter_dim/clear_svg_filter_dim -- Filter and Colors are never open at the same time (see
## _open_svg_colors/_open_svg_filter), so there is exactly one owner of that dim state at a time.
func _apply_svg_colors_isolate() -> void:
	if not _svg_colors_isolate:
		_canvas.clear_svg_filter_dim()
		return
	var suggested_set: Dictionary[int, bool] = {}
	for id in _svg_colors_panel.all_suggested_ids():
		suggested_set[id] = true
	var dim := PackedInt32Array()
	for row in _svg_colors_rows:
		var id := int(row["id"])
		if not suggested_set.has(id):
			dim.append(id)
	_canvas.set_svg_filter_dim(dim)


## Repaints every checked group. `count_changes` runs BEFORE begin_change() -- a no-op run would
## otherwise leave a dead undo step (see CLAUDE.md "Every persisted document mutation is an undo
## step"), the same precondition-first guard _on_simplify_apply_requested uses.
func _on_svg_colors_repaint_requested(assignments: Array[SvgColorSuggest.Assignment]) -> void:
	if _doc == null or not _doc.is_svg():
		return
	var n := SvgColorSuggest.count_changes(_doc.svg, assignments)
	if n == 0:
		_status.set_action_result("Repaint: nothing to change")
		DebugLog.line("[svg-colors] refused: nothing to change")
		return
	_ctx.begin_change()
	SvgColorSuggest.repaint(_doc.svg, assignments)
	_ctx.end_change()
	_after_svg_change()
	_status.set_action_result("Repainted %d shape(s) in %d group(s)" % [n, assignments.size()])
	DebugLog.line("[svg-colors] repaint paths=%d groups=%d" % [n, assignments.size()])
	for a in assignments:
		DebugLog.verbose_line("[svg-colors] #%s <- %s" % [a.color.to_html(true), DebugLog.ids("n", Array(a.ids))])


# --- File actions -----------------------------------------------------------
## Opens the kind chooser rather than creating anything directly -- ribbon "New", the Assets
## column footer's "+ New", and Ctrl+N (ShortcutActions.FILE_NEW) all route through here, so which
## kind gets made is one decision in one place regardless of entry point.
func _new() -> void:
	_new_kind_menu.popup(Rect2i(Vector2i(get_global_mouse_position()), Vector2i.ZERO))


func _on_new_kind_chosen(id: int) -> void:
	if id == NewKind.SVG:
		_new_svg_document()
	else:
		_new_document()
		_ensure_window_fits_ui()


## Ctrl+O: imports an arbitrary standalone .svgart file (e.g. one produced by "Save a copy", or sent
## by someone else) as a new entry in the store — the store itself has nothing left to "browse to,"
## since every resident asset already shows in the FileSystem dock.
func _open() -> void:
	_open_dialog.current_dir = _projects_dir()
	_open_dialog.popup_centered()


## The "Open SVG" file-bar button: picks a real .svg file off disk and mints it as a brand-new
## SVG-kind asset (see _on_open_svg_path) — unlike Ctrl+Shift+V's Paste SVG, this never grafts into
## whatever document happens to be open, since "open a file" reads as bringing in new artwork, not
## adding to what's already being drawn.
func _open_svg() -> void:
	_svg_open_dialog.current_dir = Settings.get_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_SVG_DIR, _projects_dir())
	_svg_open_dialog.popup_centered()


## Ctrl+S: not exposed as a button (the app autosaves), but forces the pending debounced write to
## happen right now instead of waiting out AUTOSAVE_DELAY_SEC.
func _save() -> void:
	_doc_saver.flush()


## Ctrl+Shift+S: exports a standalone copy of the active asset to an arbitrary external .svgart file
## — a one-way disk export (e.g. for backup/sharing), not a rename. Renaming the active asset itself
## is the FileSystem dock's job now (inline rename on its row), same as any other entry.
func _save_as() -> void:
	_ensure_dir(_projects_dir())
	_save_dialog.current_dir = _projects_dir()
	# An SVG asset is saved under its stored name ("x_svg.svgart"): its grid twin is "x.svgart".
	var file_name := SvgAssetKey.stored(_doc.name) if _doc.is_svg() else _doc.name
	_save_dialog.current_file = file_name + "." + DocumentIO.EXTENSION
	_save_dialog.popup_centered()


func _on_save_path(path: String) -> void:
	var err := DocumentIO.save(_doc, path)
	if err == OK:
		DebugLog.line("[io] saved copy -> %s" % path)
	else:
		DebugLog.line("[io] save copy FAILED (%d) %s" % [err, path])


## Imports `path` as a brand-new store entry (never overwrites an existing one) and switches to it.
func _on_open_path(path: String) -> void:
	var loaded := DocumentIO.open(path)
	if loaded == null:
		DebugLog.line("[io] import FAILED %s" % path)
		return
	var key := _mint_key(loaded, loaded.name if not loaded.name.is_empty() else "untitled")
	_adopt_new_asset(loaded, key)
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, key)
	_ensure_window_fits_ui()
	DebugLog.line("[io] imported %s -> %s" % [path, key])


## _doc_saver's flush action — serializes the active doc into the store and writes the whole store.
func _write_current() -> bool:
	_store.serialize(_current_key, _doc)
	_ensure_dir(_store_path().get_base_dir())
	var err := AssetStoreIO.save(_store, _store_path())
	if err == OK:
		Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, _current_key)
		_update_title()
		DebugLog.line("[io] saved %s" % _current_key)
	else:
		DebugLog.line("[io] save FAILED (%d) %s" % [err, _current_key])
	return err == OK


## _export_saver's flush action — re-bakes + writes the atlas export for every asset in the store,
## and reflects success/failure on the status bar + the AtlasExportProgressDialog popup. Manual-only:
## this runs exclusively when the user forces a flush (status bar click / Ctrl+E), never on a timer.
## A coroutine — run_export yields to the main loop between assets and parallelizes its own CPU bake
## across worker threads (see AtlasExportCoordinator), reporting live progress via `export_progress`/
## `export_phase_progress`/`export_item_logged` (wired to both StatusBar and the dialog in _build_ui)
## instead of running as one uninterrupted blocking call — Autosaver.flush() awaits its flush_action
## either way, so this stays correct either way.
func _run_export() -> bool:
	_status.set_export_running(true)
	_export_progress_dialog.open()
	var ok: bool = await _atlas_export.run_export(_store)
	_status.set_export_status(ok)
	_export_progress_dialog.finish()
	return ok


## StatusBar's pending-export pill was clicked — runs the atlas export now. The only two triggers
## for an export are this and Ctrl+E (_export_now) -- there is no automatic background export.
func _on_export_requested() -> void:
	await _export_saver.flush()


func _do_open(key: String) -> void:
	_save()  # flush first — in case the outgoing doc has an edit still in its own debounce window
	var loaded := _store.materialize(key)
	if loaded == null:
		DebugLog.line("[io] open FAILED %s" % key)
		return
	_adopt_document(loaded, key)
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, key)
	_ensure_window_fits_ui()
	DebugLog.line("[io] opened %s" % key)


## Boot: reopens the last session's asset, else its neighbour, else a blank one for an empty store.
## Never mints the blank first and opens over it -- that left one stray "untitled-N" per launch.
func _open_initial_document() -> void:
	var last := Settings.get_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, "")
	if _store.has(last):
		_do_open(last)
	else:
		_open_neighbor(last, "")


# --- Keyboard ---------------------------------------------------------------
## App shortcuts are fully data-driven: the pressed key is resolved to an action id via the
## (rebindable, persisted) ShortcutMap, then dispatched to its handler. See ShortcutActions for the
## id registry and _build_dispatch for the id -> handler wiring.
func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if k.keycode == KEY_F2 and _layers.try_rename_selected():
		get_viewport().set_input_as_handled()
		return
	# Arrows over the Layers panel move its selection; anywhere else they stay the canvas nudge.
	if k.keycode in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT] and _layers.try_navigate(k):
		get_viewport().set_input_as_handled()
		return
	var action := _shortcuts.resolve(k.get_keycode_with_modifiers())
	if action != &"" and _dispatch.has(action):
		_dispatch[action].call()
		get_viewport().set_input_as_handled()


## Maps every ShortcutActions id to the shell method that performs it. The single source the keyboard
## dispatch and the dispatch-coverage test rely on (every id in ShortcutActions.order() must appear).
func _build_dispatch() -> Dictionary[StringName, Callable]:
	var d: Dictionary[StringName, Callable] = {}
	d[ShortcutActions.FILE_NEW] = _new
	d[ShortcutActions.FILE_OPEN] = _open
	d[ShortcutActions.FILE_SAVE] = _save
	d[ShortcutActions.FILE_SAVE_AS] = _save_as
	d[ShortcutActions.FILE_EXPORT] = _export_now
	d[ShortcutActions.SVG_PASTE] = _paste_svg
	d[ShortcutActions.SVG_PASTE_AS_GRID] = _paste_svg_as_grid
	d[ShortcutActions.SVG_OPEN_FILE] = _open_svg
	d[ShortcutActions.EDIT_UNDO] = _undo
	d[ShortcutActions.EDIT_REDO] = _redo
	d[ShortcutActions.REF_PASTE] = _paste
	d[ShortcutActions.SEL_COPY] = _copy_selection
	d[ShortcutActions.SEL_DUPLICATE] = _duplicate_selection
	d[ShortcutActions.SEL_MAKE_SHAPE] = _on_make_shape_requested
	d[ShortcutActions.SEL_MERGE_VERTICES] = _on_merge_vertices_requested
	d[ShortcutActions.SEL_SPLIT_FACE] = _on_split_requested
	d[ShortcutActions.SEL_HULL_SHAPES] = func() -> void: _on_target_op_shortcut(TargetOps.Op.HULL)
	d[ShortcutActions.SEL_BRIDGE_SHAPES] = func() -> void: _on_target_op_shortcut(TargetOps.Op.BRIDGE)
	d[ShortcutActions.SEL_GROW_SHAPES] = func() -> void: _on_target_op_shortcut(TargetOps.Op.GROW)
	d[ShortcutActions.SEL_STROKE] = _on_outline_toggle_requested
	d[ShortcutActions.SEL_DELETE] = _delete_selected
	d[ShortcutActions.SEL_BRING_TO_FRONT] = func() -> void: _apply_order_op(TopologyOps.bring_selection_to_front)
	d[ShortcutActions.SEL_BRING_FORWARD] = func() -> void: _apply_order_op(TopologyOps.bring_selection_forward)
	d[ShortcutActions.SEL_SEND_BACKWARD] = func() -> void: _apply_order_op(TopologyOps.send_selection_backward)
	d[ShortcutActions.SEL_SEND_TO_BACK] = func() -> void: _apply_order_op(TopologyOps.send_selection_to_back)
	d[ShortcutActions.TOOL_ADD_SQUARE] = func() -> void: _on_toolbar(ToolBar.Btn.ADD_SQUARE)
	d[ShortcutActions.TOOL_ADD_TRIANGLE] = func() -> void: _on_toolbar(ToolBar.Btn.ADD_TRIANGLE)
	d[ShortcutActions.TOOL_ADD_DIAMOND] = func() -> void: _on_toolbar(ToolBar.Btn.ADD_DIAMOND)
	d[ShortcutActions.TOOL_ADD_HEXAGON] = func() -> void: _on_toolbar(ToolBar.Btn.ADD_HEXAGON)
	d[ShortcutActions.TOOL_ADD_OCTAGON] = func() -> void: _on_toolbar(ToolBar.Btn.ADD_OCTAGON)
	d[ShortcutActions.TOOL_ADD_CIRCLE] = func() -> void: _on_toolbar(ToolBar.Btn.ADD_CIRCLE)
	d[ShortcutActions.TOOL_ADD_CAPSULE] = func() -> void: _on_toolbar(ToolBar.Btn.ADD_CAPSULE)
	d[ShortcutActions.MODE_VERTEX] = func() -> void: _on_toolbar(ToolBar.Btn.VERTEX)
	d[ShortcutActions.MODE_EDGE] = func() -> void: _on_toolbar(ToolBar.Btn.EDGE)
	d[ShortcutActions.MODE_FACE] = func() -> void: _on_toolbar(ToolBar.Btn.FACE)
	d[ShortcutActions.MODE_SHAPE] = func() -> void: _on_toolbar(ToolBar.Btn.SHAPE)
	d[ShortcutActions.MODE_CURVE] = func() -> void: _on_toolbar(ToolBar.Btn.CURVE)
	d[ShortcutActions.MODE_LAYER] = func() -> void: _on_toolbar(ToolBar.Btn.LAYER)
	d[ShortcutActions.CURVE_CYCLE_KIND] = func() -> void: _tools.edit_tool().cycle_curve_kind()
	d[ShortcutActions.LAYER_BORDER] = _on_layer_border_shortcut
	d[ShortcutActions.TOOL_PAINT] = func() -> void: _paint_key(true)  # double-tap opens the picker
	d[ShortcutActions.TOOL_GRADIENT] = func() -> void: _on_toolbar(ToolBar.Btn.GRADIENT)
	d[ShortcutActions.TOOL_PATTERN] = func() -> void: _on_toolbar(ToolBar.Btn.PATTERN)
	d[ShortcutActions.TOOL_REFERENCE] = func() -> void: _on_toolbar(ToolBar.Btn.REFERENCE)
	d[ShortcutActions.TOOL_LINE] = func() -> void: _on_toolbar(ToolBar.Btn.LINE)
	d[ShortcutActions.MIRROR_SHAPE_LEFT_TO_RIGHT] = func() -> void: _on_mirror_shape_requested(TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	d[ShortcutActions.MIRROR_SHAPE_RIGHT_TO_LEFT] = func() -> void: _on_mirror_shape_requested(TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT)
	d[ShortcutActions.MIRROR_SHAPE_TOP_TO_BOTTOM] = func() -> void: _on_mirror_shape_requested(TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM)
	d[ShortcutActions.MIRROR_SHAPE_BOTTOM_TO_TOP] = func() -> void: _on_mirror_shape_requested(TopologyOps.MirrorShapeDir.BOTTOM_TO_TOP)
	d[ShortcutActions.FLIP_SHAPE_HORIZONTAL] = func() -> void: _on_flip_shape_requested(TopologyOps.FlipDir.HORIZONTAL)
	d[ShortcutActions.FLIP_SHAPE_VERTICAL] = func() -> void: _on_flip_shape_requested(TopologyOps.FlipDir.VERTICAL)
	d[ShortcutActions.MIRROR_CURVE_LEFT_TO_RIGHT] = func() -> void: _on_mirror_edge_curves_requested(TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	d[ShortcutActions.MIRROR_CURVE_RIGHT_TO_LEFT] = func() -> void: _on_mirror_edge_curves_requested(TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT)
	d[ShortcutActions.MIRROR_CURVE_TOP_TO_BOTTOM] = func() -> void: _on_mirror_edge_curves_requested(TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM)
	d[ShortcutActions.MIRROR_CURVE_BOTTOM_TO_TOP] = func() -> void: _on_mirror_edge_curves_requested(TopologyOps.MirrorShapeDir.BOTTOM_TO_TOP)
	d[ShortcutActions.TOOL_DUP_SCALE] = func() -> void: _on_toolbar(ToolBar.Btn.DUP_SCALE)
	# ColorBar's picker is permanently embedded/visible in the Paint column now (2026-08-10) -- there's
	# nothing left to "open", so this action (still real/rebindable, see ShortcutActions) is inert.
	d[ShortcutActions.TOOL_CHANGE_COLOR] = func() -> void: pass
	d[ShortcutActions.VIEW_TILING] = _toggle_tiling
	d[ShortcutActions.VIEW_SHOW_VERTICES] = func() -> void: _toggle_view_pref(ViewOptionsPanel.Option.VERTICES)
	d[ShortcutActions.VIEW_SHOW_EDGES] = func() -> void: _toggle_view_pref(ViewOptionsPanel.Option.EDGES)
	d[ShortcutActions.VIEW_SHOW_CURVE_HANDLES] = func() -> void: _toggle_view_pref(ViewOptionsPanel.Option.CURVE_HANDLES)
	d[ShortcutActions.VIEW_SHOW_TILE_GRID] = func() -> void: _toggle_view_pref(ViewOptionsPanel.Option.TILE_GRID)
	d[ShortcutActions.VIEW_GRADIENT_ANGLE_SNAP] = _toggle_gradient_angle_snap
	d[ShortcutActions.VIEW_SHOW_DECIMAL_GRID] = func() -> void: _toggle_view_pref(ViewOptionsPanel.Option.DECIMAL_GRID)
	d[ShortcutActions.VIEW_CENTER] = _on_center_view_pressed
	d[ShortcutActions.GESTURE_CANCEL] = _on_escape
	d[ShortcutActions.GESTURE_CONFIRM] = func() -> void:
		_tools.confirm_active()
		_sync_reference_toggles()
	d[ShortcutActions.NUDGE_LEFT] = func() -> void: _nudge(Vector2i(-1, 0))
	d[ShortcutActions.NUDGE_RIGHT] = func() -> void: _nudge(Vector2i(1, 0))
	d[ShortcutActions.NUDGE_UP] = func() -> void: _nudge(Vector2i(0, -1))
	d[ShortcutActions.NUDGE_DOWN] = func() -> void: _nudge(Vector2i(0, 1))
	return d


# --- Escape cascade ----------------------------------------------------------
## ESC priority: (1) cancel in-progress gesture, (2) clear selection, (3) return to Edit tool --
## EXCEPT when the active tool IS the Edit tool (Vertex/Edge/Face/Shape/Curve mode selection), which
## Esc leaves alone (narrowed 2026-08-07, reversing the earlier same-day "Esc never deactivates
## anything" cut -- that went too far). The distinction: a directly-mouse-click-dependent tool (Add,
## Line, Paint, Gradient, Reference, Texture, Dup Scale, ...) still backs out on Esc, same as
## before this feature ever touched Esc at all -- only the Edit tool's 5 mode buttons are a
## "selection mode" group where Esc backing out doesn't make sense (there's no tool-less state to
## fall back to that isn't also just "no mode selected", and re-clicking the active mode/switching to
## another already covers turning it off). Those 5 buttons instead only turn off via re-clicking the
## active one, its own shortcut, or switching to a different mode (see ToolBar/ToolController).
func _on_escape() -> void:
	# An armed canvas pick comes first, whichever panel armed it: Esc backs out of the pick alone, a
	# second Esc then closes the panel (the next arms). Nothing was mutated either way.
	if _target_pick.is_picking():
		_target_pick.set_picking(false)
		return
	# An armed Subtract preview is the most "in-progress gesture"-like state the shell has, and
	# _tools.cancel_active() below cannot see it because Subtract is not a tool -- first in the
	# cascade so Esc is unambiguous while the panel is up. Pushes nothing: nothing was ever mutated.
	if _subtract_panel != null and _subtract_panel.visible:
		_on_subtract_cancelled()
		return
	if _simplify_panel != null and _simplify_panel.visible:
		_on_simplify_cancelled()  # the same reasoning, one panel over -- Simplify is not a tool either
		return
	if _fit_panel != null and _fit_panel.visible:
		_on_fit_cancelled()  # the same reasoning, one panel over -- Fit Canvas is not a tool either
		return
	if _target_panel != null and _target_panel.visible:
		_on_target_cancelled()  # and the target-op panel (Grow, ...)
		return
	if _lb_panel != null and _lb_panel.visible:
		_on_lb_cancel()  # and the Layer Border settings
		return
	if _tools.cancel_active():
		_sync_reference_toggles()
		return
	if not _selection.is_empty():
		_selection.clear()
		return
	if _tools.active_id() != -1 and _tools.active_id() != ToolController.Id.EDIT:
		_tools.deactivate_all()


# --- Settings dialog ---------------------------------------------------------
func _open_settings() -> void:
	_settings_dialog.open(
		_doc.tile_period,
		_doc.px_per_cell,
		Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CANVAS_CELL_PX, SettingsKeys.DEFAULT_CANVAS_CELL_PX),
		Settings.get_int(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_PAGE_SIZE, SettingsKeys.DEFAULT_ATLAS_PAGE_SIZE),
		_target_dir(),
		Settings.get_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_RES_PATH_PREFIX, SettingsKeys.DEFAULT_ATLAS_RES_PATH_PREFIX),
		Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, true),
		_doc.curved_faces)


## Ctrl+E: runs the atlas export now. Export is manual-only (see _mark_dirty/_run_export) -- this and
## the status bar's pending-export pill are the only two ways it ever runs.
func _export_now() -> void:
	_save()  # flush the doc first, in case the active document has an edit still in its own debounce
	_export_saver.flush()


## tile_period is a per-document, non-destructive export/tiling-preview policy flag (0 = freeform) —
## changing it never rescales any geometry and never persists a global default (new docs always
## start freeform).
func _on_tile_period_changed(v: int) -> void:
	if _doc.tile_period == v:
		return  # a no-op costs no undo step
	_ctx.record_change()
	_doc.tile_period = v
	_mark_dirty()
	_fit_zoom_to_canvas()  # refits when switching TO bounded; no-ops when switching to freeform
	_refresh_status()


## Only the per-document field is undoable: the Settings write is the app-wide default for FUTURE
## new docs, app config rather than document state, so Ctrl+Z restores this doc's px_per_cell and
## deliberately leaves the default where the user put it. Same split in _on_curved_faces_changed.
func _on_px_per_cell_changed(v: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_PX_PER_CELL, v)
	if _doc.px_per_cell == v:
		return  # a no-op costs no undo step
	_ctx.record_change()
	_doc.px_per_cell = v
	_mark_dirty()
	_refresh_status()
	_sync_outline_panel()  # the width spin shows pixels


func _on_canvas_px_changed(v: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CANVAS_CELL_PX, v)
	_canvas_cell_px = v
	_canvas.set_base_cell_px(float(v))
	_fit_zoom_to_canvas()


func _on_target_dir_changed(dir: String) -> void:
	Settings.set_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, dir)
	_mark_dirty()  # target dir moved — re-export into the new location right away


func _on_page_size_changed(v: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_PAGE_SIZE, v)
	_mark_dirty()


func _on_res_path_prefix_changed(prefix: String) -> void:
	Settings.set_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_RES_PATH_PREFIX, prefix)
	_mark_dirty()  # generated classes' preload() paths depend on this -- re-export to regenerate them


func _on_debug_log_changed(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, on)
	DebugLog.set_enabled(on)


## StatusBar's "Verbose log" checkbox — logs the toggle itself via the existing [boot] tag so the
## session log shows exactly when a verbose window started/ended.
func _on_verbose_log_toggled(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_VERBOSE_LOG_ENABLED, on)
	DebugLog.set_verbose(on)
	DebugLog.line("[boot] verbose log %s" % ("ON" if on else "OFF"))
	_sel_trail = ""  # a fresh verbose window starts from the current selection, even an unchanged one
	_log_selection_trail()


## The EditTool.Mode the selection report/trail reads the selection in; -1 outside the Edit tool.
func _report_edit_mode() -> int:
	if _tools == null or _tools.active_id() != ToolController.Id.EDIT:
		return -1
	return _tools.edit_mode()


## Selection changes arrive in bursts (the delete paths remove one id at a time, each emitting
## `changed`), so they log once, deferred -- the _queue_layers_refresh idiom. Free while verbose is off.
func _queue_selection_trail() -> void:
	if not DebugLog.is_verbose() or _sel_trail_queued:
		return
	_sel_trail_queued = true
	_flush_selection_trail.call_deferred()


func _flush_selection_trail() -> void:
	_sel_trail_queued = false
	_log_selection_trail()


## Verbose log's selection trail (.claude/docs/SESSION_LOG.md): one compact `[sel]` line per actual
## change of what is selected (SelectionReport.trail's id notation), so an agent reading the session
## log knows what every following action applied to. Runs deferred after a selection or tool/mode
## change (_queue_selection_trail), immediately on Verbose-ON.
func _log_selection_trail() -> void:
	if not DebugLog.is_verbose() or _doc == null:
		return
	var t: String
	if _doc.is_svg():
		t = SelectionReport.svg_trail(_svg_selection)
	else:
		var panel: Array[int] = []
		if _layers != null:
			panel = _layers.selected_layer_ids()
		t = SelectionReport.trail(_doc, _selection, _report_edit_mode(), panel)
	var key := "%s|%s" % [_current_key, t]  # ids are per asset: the same ids in another asset must re-log
	if key == _sel_trail:
		return
	_sel_trail = key
	DebugLog.verbose_line("[sel] " + t)


## StatusBar's "Log to Clipboard" button: puts a SelectionReport of the current selection on the OS
## clipboard for the user to paste to an AI agent. Flushes the pending save first, so the agent
## reading the store by id sees what the editor shows. Logs `[clipboard] report <time>` (the time the
## report header names): with the selection trail appended, or -- Verbose log on -- followed by the
## report's own rows, indented, so the session log alone carries it. No undo step.
func _on_log_to_clipboard() -> void:
	if _doc == null:
		return
	_doc_saver.flush()
	var info := SelectionReport.Info.new()
	info.time = Time.get_time_string_from_system()
	info.asset_key = _current_key
	info.store_path = _store_path()
	info.unsaved = _doc_saver.dirty
	info.tool_label = _tool_context_label()
	info.edit_mode = _report_edit_mode()
	info.active_layer = _active_layer
	info.session_log = DebugLog.session_path()
	info.verbose = DebugLog.is_verbose()
	var text: String
	var summary: String
	var trail: String
	if _doc.is_svg():
		text = SelectionReport.build_svg(_doc, _svg_selection, info)
		summary = SelectionReport.svg_summary(_svg_selection)
		trail = SelectionReport.svg_trail(_svg_selection)
	else:
		info.panel_layer_ids = _layers.selected_layer_ids()
		info.orphan_vertices.assign(_orphans.get("vertices", []) as Array)
		info.orphan_edges.assign(_orphans.get("edges", []) as Array)
		text = SelectionReport.build(_doc, _selection, info)
		summary = SelectionReport.summary(_doc, _selection, info.panel_layer_ids)
		trail = SelectionReport.trail(_doc, _selection, info.edit_mode, info.panel_layer_ids)
	DisplayServer.clipboard_set(text)
	_status.set_action_result("Selection log copied: %s" % summary)
	if not info.verbose:
		DebugLog.line("[clipboard] report %s %s" % [info.time, trail])
		return
	# The header line is dropped: asset/tool already sit on the log's own `>> ctx` line.
	DebugLog.line("[clipboard] report %s" % info.time)
	var rows := text.split("\n", false)
	for i in range(1, rows.size()):
		DebugLog.verbose_line("  " + rows[i])


## Called for whichever direction the user picks in the Mirror Shape popup (DirectionPickerPopup,
## opened by the toolbar's single trigger button) or via its 4 individual keyboard shortcuts --
## only meaningful in Shape, Face or Layer mode with something selected (the trigger button is
## greyed out otherwise, see _refresh_mirror_shape_enabled, but a click/shortcut can still race a
## mode/selection change, so re-check here too). Face mode's selection is just the bare face id, so
## TopologyOps.selection_target resolves it out to the whole shape the same way Duplicate & Scale
## does; in Layer mode it is every shape on the layer. ShapeMirror picks the axis itself (see
## .claude/docs/MIRROR.md). The refusal is checked BEFORE begin_change(), so a selection with nothing
## to mirror pushes no undo step.
func _on_mirror_shape_requested(dir: int) -> void:
	_clear_mirror_preview()
	if not _mirror_shape_mode_active():
		return
	var target := TopologyOps.selection_target(_doc, _selection)
	if target.is_empty():
		return
	var dir_name := DebugLog.enum_name(TopologyOps.MirrorShapeDir.keys(), dir)
	var why := ShapeMirror.refusal(_doc, target, dir)
	if not why.is_empty():
		_status.set_action_result("Mirror: " + why)
		DebugLog.line("[mirror] refused dir=%s: %s" % [dir_name, why])
		return
	_ctx.begin_change()
	var res := ShapeMirror.mirror(_doc, target, dir)
	_ctx.end_change()
	_select_pasted(res)
	_status.set_action_result(_mirror_summary(res))
	var counts := PackedStringArray()
	for key: String in ["spliced", "paired", "copied", "removed", "skipped_complex", "skipped_ineligible", "self_crossing"]:
		if int(res[key]) > 0:
			counts.append("%s=%d" % [key, int(res[key])])
	DebugLog.line("[mirror] dir=%s shapes=%d axis=%s@%s mode=%s %s" % [dir_name,
		(target.get("faces", []) as Array).size(), "x" if bool(res["vertical"]) else "y",
		DebugLog.num(float(res["coord"])), DebugLog.enum_name(ShapeMirror.AxisMode.keys(), int(res["mode"])),
		" ".join(counts)])
	DebugLog.verbose_line("[mirror] in=%s out=%s" % [DebugLog.ids("f", target.get("faces", []) as Array),
		DebugLog.ids("f", res.get("faces", []) as Array)])


## One status line for a finished mirror: where the axis went and why, what happened to the parts,
## and anything left alone.
func _mirror_summary(res: Dictionary) -> String:
	var mode_word: String = {ShapeMirror.AxisMode.APEX: "apex", ShapeMirror.AxisMode.CUT: "cut edge",
		ShapeMirror.AxisMode.BEST_FIT: "best fit"}.get(int(res["mode"]), "")
	var text := "Mirrored about %s = %s (%s)" % ["x" if bool(res["vertical"]) else "y",
		String.num(float(res["coord"]), 3), mode_word]
	var parts := PackedStringArray()
	for key: String in ["spliced", "paired", "copied", "removed"]:
		if int(res[key]) > 0:
			parts.append("%d %s" % [int(res[key]), key])
	if int(res["skipped_complex"]) > 0:
		parts.append("%d skipped (crosses the axis more than twice)" % int(res["skipped_complex"]))
	if int(res["skipped_ineligible"]) > 0:
		parts.append("%d left alone (locked, Border or Component)" % int(res["skipped_ineligible"]))
	if int(res["self_crossing"]) > 0:
		parts.append("%d now self-crossing -- undo to revert" % int(res["self_crossing"]))
	if not parts.is_empty():
		text += ": " + ", ".join(parts)
	return text


## Hovering a direction in the Mirror Shape popup previews that mirror as an in-place ghost (with
## the axis dashed through it); leaving it (dir -1) or closing the popup clears it. Never steals a
## ghost another panel (Subtract, Simplify, Fit) already armed. Each direction's plan runs once per
## popup session (`_mirror_preview_cache`, cleared when the popup opens).
func _on_mirror_shape_hovered(dir: int) -> void:
	if dir < 0:
		_clear_mirror_preview()
		return
	if not _mirror_shape_mode_active() or (_canvas.has_shape_ghost() and not _mirror_ghost_armed):
		return
	var target := TopologyOps.selection_target(_doc, _selection)
	if target.is_empty():
		return
	if not _mirror_preview_cache.has(dir):
		_mirror_preview_cache[dir] = ShapeMirror.preview(_doc, target, dir)
	var p: Dictionary = _mirror_preview_cache[dir]
	if not String(p["refusal"]).is_empty():
		_clear_mirror_preview()
		_status.set_action_result("Mirror: " + String(p["refusal"]))
		return
	_canvas.set_shape_ghost_in_place(p["meshes"], p["colors"], p["indices"], p["ring_fids"],
		p["hidden"], p["outlines"], PackedVector2Array(), PackedVector2Array())
	_canvas.set_ghost_axis(p["axis_a"], p["axis_b"])
	_canvas.set_selection_outline_hidden(true)
	_mirror_ghost_armed = true


func _clear_mirror_preview() -> void:
	if not _mirror_ghost_armed:
		return
	_mirror_ghost_armed = false
	_canvas.clear_shape_ghost()
	_canvas.set_selection_outline_hidden(false)


## Shape, Face or Layer mode + a non-empty selection is the only state the Mirror Shape trigger
## button does anything in -- called after every mode switch (_refresh_tool_ui), selection change
## (_on_selection_changed), and model change/doc switch so the greyed-out state never goes stale.
func _refresh_mirror_shape_enabled() -> void:
	_toolbar.set_mirror_shape_enabled(_mirror_shape_mode_active() and not _selection.is_empty())


## Shape, Face or Layer mode -- Mirror Shape's own gate, the same one Flip Shape uses. Layer mode
## is safe because ShapeMirror pairs whole parts across the axis (a left eye's image replaces the
## right eye) instead of splicing one bbox half onto every shape. (Copy Curve's gate differs:
## Edge/Curve mode + 2+ edges.)
func _mirror_shape_mode_active() -> bool:
	return _flip_shape_mode_active()


## Shape, Face or Layer mode + a non-empty selection -- Flip Shape's own gate. In Layer mode the
## selection is a whole layer, so TopologyOps.selection_target hands flip_shape every shape on it at
## once and the layer flips about its own combined bbox.
func _flip_shape_mode_active() -> bool:
	if _tools.active_id() != ToolController.Id.EDIT:
		return false
	var mode := _tools.edit_mode()
	return mode == EditTool.Mode.SHAPE or mode == EditTool.Mode.FACE or mode == EditTool.Mode.LAYER


## Called for whichever direction the user picks in the Flip Shape popup (DirectionPickerPopup,
## opened by the toolbar's single trigger button) or via its 2 individual keyboard shortcuts --
## only meaningful in Shape, Face or Layer mode with something selected (see
## _flip_shape_mode_active). Unlike _on_mirror_shape_requested, flip_shape never
## creates or destroys an id (every touched vertex/edge/face just moves/updates in place), so
## there's no result selection to reconcile afterward -- _selection already still points at the
## same ids.
func _on_flip_shape_requested(axis: int) -> void:
	if not _flip_shape_mode_active():
		return
	var target := TopologyOps.selection_target(_doc, _selection)
	if target.is_empty():
		return
	_ctx.begin_change()
	TopologyOps.flip_shape(_doc, target, axis)
	_ctx.end_change()
	var faces: Array = target.get("faces", [])
	DebugLog.line("[flip] axis=%s faces=%d v=%d" % [DebugLog.enum_name(TopologyOps.FlipDir.keys(), axis),
		faces.size(), (target.get("vertices", []) as Array).size()])
	DebugLog.verbose_line("[flip] f=%s" % DebugLog.ids("f", faces))


## Shape, Face or Layer mode + a non-empty selection is the only state the Flip Shape trigger button
## does anything in -- same call-site list as Mirror Shape's own _refresh_mirror_shape_enabled, one
## predicate wider (_flip_shape_mode_active).
func _refresh_flip_shape_enabled() -> void:
	_toolbar.set_flip_shape_enabled(_flip_shape_mode_active() and not _selection.is_empty())


## The 4 MIRROR_CURVE_* keyboard actions ("copy each keep-side edge's curve onto its mirrored
## counterpart"), which are now the only way in: the toolbar's Copy Curve trigger button and its
## direction popup were removed when CurveKindPanel gained its own Copy/Paste pair (a different,
## selection-driven idea of copying a curve -- see CurveClipboard). Unbound by default, so this is
## keyboard-only and opt-in. Only meaningful in Edge or Curve mode with 2+ edges selected, hence
## the re-check here. Unlike Mirror Shape above, this never creates/moves geometry -- it only
## overwrites curve fields on edges that already exist, so there's no result selection to
## reconcile afterward.
func _on_mirror_edge_curves_requested(dir: int) -> void:
	if not _mirror_curve_mode_active():
		return
	var ids := _selection.of_kind(SelectionModel.Kind.EDGE)
	if ids.size() < 2:
		return
	_ctx.begin_change()
	var touched := TopologyOps.mirror_edge_curves(_doc, ids, dir)
	_ctx.end_change()
	DebugLog.line("[mirror-curve] dir=%s edges=%d" % [DebugLog.enum_name(TopologyOps.MirrorShapeDir.keys(), dir), touched.size()])
	DebugLog.verbose_line("[mirror-curve] in=%s out=%s" % [DebugLog.ids("e", ids), DebugLog.ids("e", touched)])


## Edge or Curve mode -- the modes the 4 MIRROR_CURVE_* shortcut actions act in, and the same
## predicate the chain-select angle picker shows itself for.
func _mirror_curve_mode_active() -> bool:
	if _tools.active_id() != ToolController.Id.EDIT:
		return false
	var mode := _tools.edit_mode()
	return mode == EditTool.Mode.EDGE or mode == EditTool.Mode.CURVE


## Make Shape toolbar button/shortcut -- copies the selected vertices (3+) into a brand-new shape
## on the active layer, using the current paint color, same as AddShapeTool. Selects the new shape
## afterward (same pattern as _duplicate_selection).
func _on_make_shape_requested() -> void:
	var ids := _selection.of_kind(SelectionModel.Kind.VERTEX)
	if ids.size() < 3:
		return
	_ctx.begin_change()
	var fid := TopologyOps.make_shape_from_vertices(_doc, ids, _active_layer, _ctx.color)
	_ctx.end_change()
	_select_pasted(TopologyOps.connected_component(_doc, SelectionModel.Kind.FACE, fid))
	DebugLog.line("[make-shape] f%d L%d from=%d" % [fid, _active_layer, ids.size()])
	DebugLog.verbose_line("[make-shape] from=%s" % DebugLog.ids("v", ids))


## Make Shape is only meaningful with 3+ vertices selected -- called after every selection change
## (_on_selection_changed) and model change/doc switch so the greyed-out state never goes stale.
func _refresh_make_shape_enabled() -> void:
	_toolbar.set_make_shape_enabled(_selection.of_kind(SelectionModel.Kind.VERTEX).size() >= 3)


## Merge Vertices toolbar button/shortcut -- averages 2+ selected vertices into one without
## breaking the shape (see TopologyOps.merge_vertices). Selects the survivor afterward, same
## "select the result" pattern _on_make_shape_requested uses.
func _on_merge_vertices_requested() -> void:
	var ids := _selection.of_kind(SelectionModel.Kind.VERTEX)
	if ids.size() < 2:
		return
	_ctx.begin_change()
	var survivor := TopologyOps.merge_vertices(_doc, ids)
	_ctx.end_change()
	_selection.clear()
	if survivor != -1:
		_selection.select_only(SelectionModel.Kind.VERTEX, survivor)
	DebugLog.line("[merge-vertices] %d -> v%d %s" % [ids.size(), survivor,
		DebugLog.vec(_doc.vertices.get_pos(survivor)) if survivor != -1 else ""])
	DebugLog.verbose_line("[merge-vertices] from=%s" % DebugLog.ids("v", ids))


## Merge Vertices is only meaningful with 2+ vertices selected -- called after every selection
## change (_on_selection_changed) and model change/doc switch so the greyed-out state never goes
## stale, same pattern as _refresh_make_shape_enabled.
func _refresh_merge_vertices_enabled() -> void:
	_toolbar.set_merge_vertices_enabled(_selection.of_kind(SelectionModel.Kind.VERTEX).size() >= 2)


## Split is Vertex-mode only -- unlike Mirror/Flip Shape it operates on the two literally-clicked
## vertices, not a whole shape/face/layer selection.
func _split_mode_active() -> bool:
	return _tools.active_id() == ToolController.Id.EDIT and _tools.edit_mode() == EditTool.Mode.VERTEX


## The face exactly 2 selected vertices should split, or -1 if there's no legal cut -- shared by
## _refresh_split_enabled and _on_split_requested so the button is never enabled on a cut the op
## then refuses. Reads the raw VERTEX selection bucket (SelectionModel.of_kind), not
## _selected_vertex_set's flood-through-edges/faces union -- Split wants the two vertices the user
## actually clicked.
func _split_target() -> int:
	var ids := _selection.of_kind(SelectionModel.Kind.VERTEX)
	if ids.size() != 2:
		return -1
	return TopologyOps.split_candidate_face(_doc, ids[0], ids[1])


## Split toolbar button/shortcut -- cuts the shape between exactly 2 selected non-adjacent vertices
## into two faces along a new straight edge (see TopologyOps.split_face). Selects BOTH resulting
## shapes afterward, same "select the result" pattern _on_make_shape_requested uses -- the two
## halves share no vertex/edge any more (split_face mints the new half its own coincident pair), so
## _select_pasted's union of each half's own shape_component is exactly the two of them, nothing
## more; leaving the original 2 vertices selected instead would strand the selection on a shape that
## no longer exists in that shape (one of the two vertices only survives on ONE of the halves).
func _on_split_requested() -> void:
	if not _split_mode_active():
		return
	var ids := _selection.of_kind(SelectionModel.Kind.VERTEX)
	var fid := _split_target()
	if fid == -1:
		return
	_ctx.begin_change()
	var nfid := TopologyOps.split_face(_doc, fid, ids[0], ids[1])
	_ctx.end_change()
	var kept := TopologyOps.shape_component(_doc, fid)
	var added := TopologyOps.shape_component(_doc, nfid)
	_select_pasted({
		"vertices": (kept["vertices"] as Array) + (added["vertices"] as Array),
		"edges": (kept["edges"] as Array) + (added["edges"] as Array),
		"faces": (kept["faces"] as Array) + (added["faces"] as Array),
	})
	DebugLog.line("[split] f%d at v%d,v%d -> f%d,f%d" % [fid, ids[0], ids[1], fid, nfid])


## Split is only meaningful in Vertex mode with exactly 2 non-adjacent vertices of one shape
## selected -- called after every selection change (_on_selection_changed) and mode/model change so
## the greyed-out state never goes stale, same pattern as _refresh_merge_vertices_enabled.
func _refresh_split_enabled() -> void:
	_toolbar.set_split_enabled(_split_mode_active() and _split_target() != -1)


## Bridge's toolbar gate -- coarse like every target op's: Vertex mode with the gap's 2 corners picked on
## each of 2 shapes (the cheap ShapeBridge.pair). The geometry's legality is the panel's report.
func _refresh_bridge_enabled() -> void:
	_toolbar.set_bridge_enabled(_target_op_gate(TargetOps.Op.BRIDGE))

# --- Target ops (Grow, Hull, Bridge, ...) ---------------------------------------
## The ops that act around one picked TARGET shape share ONE panel (TargetPickPanel) and one pick
## session (`_target_pick`) -- see .claude/docs/TARGET_PICK.md. The selection is the OTHER shapes; the
## target is picked on the canvas, never implied by selection order. Each op's own planner is wrapped by
## TargetOps.plan, which drives the panel's report AND Apply.

## Grow works in Face and Shape mode, Hull's own gate.
func _grow_mode_active() -> bool:
	return _hull_mode_active()


func _target_op_mode_active(op: int) -> bool:
	match op:
		TargetOps.Op.GROW:
			return _grow_mode_active()
		TargetOps.Op.HULL:
			return _hull_mode_active()
		TargetOps.Op.BRIDGE:
			return _split_mode_active()  # Vertex mode: Bridge reads the four corners the user clicked
	return false


## An op's toolbar gate, coarse on purpose (the panel's report carries the fine reason -- Subtract's
## idiom, and a plan needs a target, which only exists once the panel is open): its mode, and a shape
## selected to act on.
func _target_op_gate(op: int) -> bool:
	if not _target_op_mode_active(op):
		return false
	if op == TargetOps.Op.BRIDGE:
		return String(ShapeBridge.pair(_doc, _selection.of_kind(SelectionModel.Kind.VERTEX))["refusal"]) == ""
	return not _selection.of_kind(SelectionModel.Kind.FACE).is_empty()


## The op's DebugLog tag (also its SESSION_LOG.md row).
func _target_tag(op: int) -> String:
	match op:
		TargetOps.Op.GROW:
			return "grow"
		TargetOps.Op.HULL:
			return "hull"
		TargetOps.Op.BRIDGE:
			return "bridge"
	return "target"


## The op's delete flag as the panel's checkbox shows it (Grow: also delete the others; Hull: delete the
## originals).
func _target_op_option(op: int) -> bool:
	match op:
		TargetOps.Op.GROW:
			return _grow_delete
		TargetOps.Op.HULL:
			return _hull_delete
	return false


func _refresh_grow_enabled() -> void:
	_toolbar.set_grow_enabled(_target_op_gate(TargetOps.Op.GROW))


## The toolbar button's toggle -- opens the panel for `op`, or closes it. Pressing another op's button
## while one is open is a mode switch, not a close: `_open_target_op` re-configures the panel.
func _on_target_op_toggled(op: int, on: bool) -> void:
	if _doc == null or _doc.is_svg() or (on and not _target_op_gate(op)):
		_toolbar.set_target_op_pressed(_target_op)
		return
	if on:
		_open_target_op(op)
	elif _target_op == op:
		DebugLog.line("[%s] close" % _target_tag(op))
		_close_target_op()


## Keyboard/dispatch-table entry point -- flips the toolbar button and runs the SAME toggle handler a
## real click would (`_on_outline_toggle_requested`'s rule), under the button's own gate.
func _on_target_op_shortcut(op: int) -> void:
	var on := not (_target_panel.visible and _target_op == op)
	if on and not _target_op_gate(op):
		return
	_toolbar.set_target_op_pressed(op if on else -1)
	_on_target_op_toggled(op, on)


## The target starts EMPTY on every open (user decision, 2026-10-03): nothing is the main shape until the
## user picks it. No `_tools.set_edit_mode(...)` call, Subtract's deviation for the same reason.
func _open_target_op(op: int) -> void:
	_close_op_pages(_target_panel)
	_target_pick.clear()
	_target_op = op
	_target_panel.configure(TargetOps.spec(op))
	_target_panel.set_option(_target_op_option(op))
	_target_panel.visible = true
	_toolbar.set_target_op_pressed(op)
	_refresh_target_op()
	var picked := _selection.of_kind(SelectionModel.Kind.VERTEX if op == TargetOps.Op.BRIDGE else SelectionModel.Kind.FACE)
	DebugLog.line("[%s] open sel=%d" % [_target_tag(op), picked.size()])


## Closes the panel, disarms the pick and clears the target highlight. Only tears down state THIS panel
## owns: `_close_op_pages` calls every closer, and the pick session is shared with a sibling
## panel that may have just opened.
func _close_target_op() -> void:
	if _target_panel == null or _target_op == -1:
		return
	_target_op = -1
	_target_plan = {}
	_target_replan_queued = false
	_target_panel.visible = false
	_toolbar.set_target_op_pressed(-1)
	_target_pick.clear()
	_canvas.clear_target_faces()


func _on_target_cancelled() -> void:
	var tag := _target_tag(_target_op)
	_close_target_op()
	DebugLog.line("[%s] cancel" % tag)


## TargetPick changed (a target set, the pick armed or ended): mirror it to the canvas and the panel.
func _on_target_pick_changed() -> void:
	_canvas.set_face_pick_mode(_target_pick.is_picking())
	if _target_op != -1:
		_refresh_target_op()
	elif _subtract_pick_open():
		_subtract_panel.set_picking(_target_pick.is_picking())
		if _target_pick.target() != _subtract_pick_seen:
			_subtract_pick_seen = _target_pick.target()
			_refresh_subtract_preview()


## The panel's Pick button. Arms only inside the op's mode gate; the panel is resynced either way.
func _on_target_pick_toggled(on: bool) -> void:
	_target_pick.set_picking(on and _target_op != -1 and _target_op_mode_active(_target_op))
	_target_panel.set_picking(_target_pick.is_picking())


## A click on a shape while the canvas is armed: that shape is the target (the pick is one-shot).
func _on_canvas_face_picked(fid: int) -> void:
	var tag := _target_tag(_target_op) if _target_op != -1 else "subtract"
	if _target_op == -1 and not _subtract_pick_open():
		return
	_target_pick.set_target(fid)
	DebugLog.line("[%s] target f%d" % [tag, fid])


## Whether the open Subtract panel is the one owning the pick: plain Subtract only -- Subtract Z has no
## single cutter, so its cutter row is hidden and never arms.
func _subtract_pick_open() -> bool:
	return _subtract_panel != null and _subtract_panel.visible and not _subtract_z


## The Subtract panel's cutter row Pick button. Arms only inside Face or Shape mode.
func _on_subtract_pick_toggled(on: bool) -> void:
	_target_pick.set_picking(on and _subtract_pick_open() and _subtract_mode_active())
	_subtract_panel.set_picking(_target_pick.is_picking())


## A right-click while armed backs out of the pick alone, Esc's first arm.
func _on_canvas_face_pick_cancelled() -> void:
	_target_pick.set_picking(false)


## The panel's checkbox -- the same state the toolbar button's right-click flips.
func _on_target_option_toggled(on: bool) -> void:
	match _target_op:
		TargetOps.Op.GROW:
			_set_grow_delete(on)
		TargetOps.Op.HULL:
			_set_hull_delete(on)


## What `op` would do now: TargetOps.plan over the selected faces and the picked target. Outside the op's
## mode there is nothing to plan, so the panel says what is missing instead.
func _target_op_plan(op: int) -> Dictionary:
	if not _target_op_mode_active(op):
		var mode := "Vertex mode" if op == TargetOps.Op.BRIDGE else "Face or Shape mode"
		return {"refusal": "Switch to %s" % mode, "guide": true, "info": "", "op": op,
			"target": _target_pick.target(), "others": [] as Array[int], "raw": {}}
	return TargetOps.plan(op, _doc, _selection.of_kind(SelectionModel.Kind.FACE),
		_selection.of_kind(SelectionModel.Kind.VERTEX), _target_pick.target(), _target_op_option(op))


## Re-plans and pushes everything the open panel shows: the target's name, how many shapes it acts on, the
## report, and the target's highlight on the canvas. Pure: no document mutation, no history.
func _refresh_target_op() -> void:
	if _doc == null or _doc.is_svg() or _target_panel == null or not _target_panel.visible or _target_op == -1:
		return
	_target_plan = _target_op_plan(_target_op)
	var tid := _target_pick.target()
	var others: Array = _target_plan["others"]
	_target_panel.set_target(_face_label(tid) if tid != -1 else "")
	_target_panel.set_others("%d shape(s)" % others.size() if not others.is_empty() else "")
	_target_panel.set_picking(_target_pick.is_picking())
	_target_panel.set_pick_enabled(_target_op_mode_active(_target_op))
	_target_panel.set_report(_target_plan)
	var shown: Array[int] = []
	if tid != -1:
		shown.append(tid)
	_canvas.set_target_faces(shown)


## Collapses a burst of SelectionModel.changed emissions into ONE re-plan -- _queue_subtract_replan's
## reasoning: a Shape-mode click emits once per id.
func _queue_target_replan() -> void:
	if _target_panel == null or not _target_panel.visible or _target_replan_queued:
		return
	_target_replan_queued = true
	call_deferred("_flush_target_replan")


func _flush_target_replan() -> void:
	_target_replan_queued = false
	_refresh_target_op()


## Apply: re-plans itself rather than trusting `_target_plan`, checks the refusal BEFORE begin_change (so a
## refused Apply leaves no dead undo step) and keeps the panel open on one. The panel closes and the pick
## disarms BEFORE the mutation: end_change() fires _after_model_change synchronously. One undo step; selects
## the result.
func _on_target_apply_requested() -> void:
	if _doc == null or _doc.is_svg() or _target_op == -1:
		return
	var op := _target_op
	var tag := _target_tag(op)
	var p := _target_op_plan(op)
	var refusal := String(p["refusal"])
	if refusal != "":
		_status.set_action_result("%s: %s" % [String(TargetOps.spec(op)["title"]), refusal])
		DebugLog.line("[%s] refused: %s" % [tag, refusal])
		return
	var verts_before := _selection.of_kind(SelectionModel.Kind.VERTEX)  # for the log: the result replaces the selection
	_close_target_op()
	_ctx.begin_change()
	var keep := TargetOps.apply(_doc, p)
	_ctx.end_change()
	if keep == -1:
		return  # a stale plan: end_change() already resynced, nothing to select
	_select_pasted(TopologyOps.shape_component(_doc, keep))
	var others: Array[int] = []
	others.assign(p["others"])
	var raw: Dictionary = p["raw"]
	match op:
		TargetOps.Op.GROW:
			DebugLog.line("[grow] f%d <- %d faces mode=%s seams=%d" % [keep, others.size(),
				"delete" if _grow_delete else "keep", int(raw["seams"])])
			DebugLog.verbose_line("[grow] in=%s minted=%d" % [DebugLog.ids("f", others), (raw["mint"] as Array).size()])
			_status.set_action_result("Grew '%s' over %d shape(s)" % [_face_label(keep), others.size()])
		TargetOps.Op.HULL:
			var wrapped: Array[int] = []
			wrapped.assign(raw["wrapped"])
			DebugLog.line("[hull] %d faces -> f%d mode=%s" % [wrapped.size(), keep, "delete" if _hull_delete else "keep"])
			DebugLog.verbose_line("[hull] in=%s paint=f%d" % [DebugLog.ids("f", wrapped), int(p["target"])])
			_status.set_action_result("Hulled %d shape(s)" % wrapped.size())
		TargetOps.Op.BRIDGE:
			DebugLog.line("[bridge] f%d+f%d -> f%d gap=%.3f" % [keep, int(raw["gone"]), keep, float(raw["gap_area"])])
			DebugLog.verbose_line("[bridge] v=%s" % DebugLog.ids("v", verts_before))
			_status.set_action_result("Bridged into '%s'" % _face_label(keep))


## Grow's sticky mode (also delete the shapes it grows over): flipped by the toolbar button's right-click
## and by the panel's checkbox, one state and one Settings key. App-only, never an undo step.
func _set_grow_delete(on: bool) -> void:
	if on == _grow_delete:
		return
	_grow_delete = on
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GROW_DELETES, _grow_delete)
	_toolbar.set_grow_delete(_grow_delete)
	if _target_op == TargetOps.Op.GROW:
		_target_panel.set_option(_grow_delete)
		_refresh_target_op()  # the two modes refuse different selections (layers, a Line on a seam)
	DebugLog.line("[grow] mode=%s" % ("delete" if _grow_delete else "keep"))


## Right-click on Grow flips its sticky mode.
func _on_grow_mode_toggled() -> void:
	_set_grow_delete(not _grow_delete)


## Hull is Face/Shape-mode only -- unlike Split it acts on the current FACE selection (or the
## whole shapes it expands to in Shape mode via connected_component's own flood into _selection),
## not a literal 2-vertex click.
func _hull_mode_active() -> bool:
	if _tools.active_id() != ToolController.Id.EDIT:
		return false
	var mode := _tools.edit_mode()
	return mode == EditTool.Mode.FACE or mode == EditTool.Mode.SHAPE


## Hull's sticky mode (replace the originals, or keep them over a backdrop hull): flipped by the toolbar
## button's right-click and by the panel's checkbox, one state and one Settings key. App-only, never an
## undo step. Hull's legality is the same in both modes.
func _set_hull_delete(on: bool) -> void:
	if on == _hull_delete:
		return
	_hull_delete = on
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_HULL_DELETES, _hull_delete)
	_toolbar.set_hull_delete(_hull_delete)
	if _target_op == TargetOps.Op.HULL:
		_target_panel.set_option(_hull_delete)
		_refresh_target_op()
	DebugLog.line("[hull] mode=%s" % ("delete" if _hull_delete else "keep"))


## Right-click on Hull flips its sticky mode.
func _on_hull_mode_toggled() -> void:
	_set_hull_delete(not _hull_delete)


## Hull's toolbar gate -- called after every selection change (_on_selection_changed) and mode/model change
## so the greyed-out state never goes stale. Coarse like every target op's: the panel carries the reason.
func _refresh_hull_enabled() -> void:
	_toolbar.set_hull_enabled(_target_op_gate(TargetOps.Op.HULL))

## Like grid-cell/px-per-cell edits, this applies to the currently open document too, not just
## future new docs.
func _on_curved_faces_changed(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_EXPORT, SettingsKeys.EXPORT_CURVED_FACES, on)
	if _doc.curved_faces == on:
		return  # a no-op costs no undo step
	_ctx.record_change()  # the doc field is undoable; the Settings default above is not
	_doc.curved_faces = on
	_mark_dirty()
	_canvas.queue_redraw()


# --- Shortcuts editor -------------------------------------------------------
func _on_rebind(action: StringName, combos: PackedInt32Array) -> void:
	_shortcuts.rebind(action, combos)
	_apply_shortcut_change()


func _on_reset_shortcut(action: StringName) -> void:
	_shortcuts.reset(action)
	_apply_shortcut_change()


func _on_reset_shortcuts() -> void:
	_shortcuts.reset_all()
	_apply_shortcut_change()


func _apply_shortcut_change() -> void:
	_shortcuts.save()
	_toolbar.refresh_keycaps(_shortcuts)
	_mode_bar.refresh_keycaps(_shortcuts)
	_paint_panel.refresh_keycaps(_shortcuts)
	_texture_apply_bar.refresh_keycaps(_shortcuts)
	_settings_dialog.refresh_shortcuts()


## T toggles the seamless-tiling preview (8 faint wrapped copies of the art around the tile).
func _toggle_tiling() -> void:
	var on := _canvas.toggle_tiling_preview()
	_status.set_tiling(on)
	DebugLog.line("[view] tiling preview %s" % ("on" if on else "off"))


func _undo() -> void:
	if not _history.can_undo():
		return
	_cancel_live_sessions()  # BEFORE make_entry() -- see the function's own comment
	var entry := _history.undo(_ctx.make_entry())
	if entry.is_empty():
		return
	_restore_entry(entry)
	DebugLog.line("[undo]")


func _redo() -> void:
	if not _history.can_redo():
		return
	_cancel_live_sessions()
	var entry := _history.redo(_ctx.make_entry())
	if entry.is_empty():
		return
	_restore_entry(entry)
	DebugLog.line("[redo]")


## Abandons anything that has live-previewed onto the CURRENT document, before undo/redo replaces it
## wholesale. Without this, RecolorSession's deferred commit (fired later off the selection change
## the restore causes -- see _resync_flat_recolor) would rewind + begin_change() + re-apply pre-undo
## colors ON TOP of the just-restored document, both pushing a bogus history entry and stamping the
## old fills onto restored geometry. cancel() is a safe no-op on a session that never previewed.
##
## The two popups are disarmed by clearing their target id BEFORE hiding: LayerOpacityPopup emits
## opacity_committed on any PENDING hide, and both commit handlers early-return on a -1 id.
func _cancel_live_sessions() -> void:
	_flat_recolor_session.cancel()
	_gradient_edit.cancel()
	_stroke_edit.cancel()
	_canvas.clear_shape_ghost()  # every fid in a pending Subtract/Simplify plan is now stale
	if not _editing_opacity_layer_ids.is_empty():
		_restore_opacity_origs()
		_editing_opacity_layer_ids = []
		_opacity_popup.hide()
	if not _editing_layer_tag_ids.is_empty():
		_editing_layer_tag_ids = []
		_color_popup.hide()
	if _border_color_layer_id != -1:
		_restore_layer_border_paint()
		_border_color_layer_id = -1
		_border_color_popup.hide()
	if _lb_panel != null and _lb_panel.visible:
		_close_layer_border_panel()  # the draft, its plan and the ghost all describe a document that just changed
	_ref_opacity_orig = -1.0


## Restores one history entry: the document, then the UI state that went with it.
##
## `_doc.name` is deliberately pinned across a restore -- it is the asset store's business, not the
## undo stack's. Only _on_fs_rename/_mint_key ever set it and neither is an undo step, so letting
## a snapshot carry an old name back would leave the live doc renamed while _current_key stayed put,
## and the next autosave would write the stale name under the new key.
##
## Finishing through _ctx.end_change() rather than a bare emit_changed()/_after_model_change() pair
## is what re-derives Shape Instance/Instance geometry after the restore. UI state is applied FIRST so
## _after_model_change's own _refresh_layers() already sees the restored selection, and so its
## "active layer vanished" fallback still guards a restored-but-now-dead _active_layer.
func _restore_entry(entry: Dictionary) -> void:
	var keep_name := _doc.name
	_doc.from_json(entry.get("doc", {}))
	_doc.name = keep_name
	_apply_ui_state(entry.get("ui", {}))
	_ctx.end_change()


## Installed on ToolContext as `ui_state_provider`, so EVERY history entry carries it -- including
## the ones pushed from tools that can't reach the shell. Runs before the mutation (begin_change is
## a pre-change hook), so what it captures is the pre-edit state: undoing a delete puts back the
## selection that existed the instant before it, not an empty one.
func _capture_ui_state() -> Dictionary:
	return {
		"faces": _selection.of_kind(SelectionModel.Kind.FACE),
		"edges": _selection.of_kind(SelectionModel.Kind.EDGE),
		"vertices": _selection.of_kind(SelectionModel.Kind.VERTEX),
		"focus": _canvas.edit_focus_ids(),
		"active_layer": _active_layer,
		"panel": _layers.selection_state(),
	}


## Puts back what _capture_ui_state stored, dropping every id the restored document no longer has --
## redoing a delete (or undoing an add) leaves captured ids pointing at nothing, and a dead id in the
## selection or the edit focus would scope tools onto geometry that isn't there. An empty/absent dict
## (an entry pushed with no provider installed, e.g. in tests) clears the selection, matching the old
## unconditional behavior.
func _apply_ui_state(ui: Dictionary) -> void:
	# ONE select_sets() -- undoing a big Simplify/Subtract restores thousands of ids, and a per-id
	# add() re-ran the whole _on_selection_changed cascade for each (see SelectionModel.add_sets).
	var faces := PackedInt32Array()
	for fid in ui.get("faces", [] as Array[int]):
		if _doc.faces.has(int(fid)):
			faces.append(int(fid))
	var edges := PackedInt32Array()
	for eid in ui.get("edges", [] as Array[int]):
		if _doc.edges.has(int(eid)):
			edges.append(int(eid))
	var verts := PackedInt32Array()
	for vid in ui.get("vertices", [] as Array[int]):
		if _doc.vertices.has(int(vid)):
			verts.append(int(vid))
	_selection.select_sets(verts, edges, faces, PackedInt32Array())
	var focus: Array[int] = []
	for vid in ui.get("focus", [] as Array[int]):
		if _doc.vertices.has(int(vid)):
			focus.append(int(vid))
	_canvas.set_edit_focus(focus)
	var active: int = int(ui.get("active_layer", _active_layer))
	_set_active_layer(active if _doc.layers.has(active) else _top_layer())
	_layers.set_selection_state(_surviving_panel_selection(ui.get("panel", {})))


## The captured Layers-panel multi-select, minus rows whose layer or shape the restore removed.
func _surviving_panel_selection(panel: Dictionary) -> Dictionary:
	var shapes: Dictionary = {}
	for key in (panel.get("selected_shape_keys", {}) as Dictionary):
		var entry: Dictionary = panel["selected_shape_keys"][key]
		if _doc.faces.has(int(entry.get("seed_id", -1))) and _doc.layers.has(int(entry.get("layer_id", -1))):
			shapes[key] = entry
	var layers: Dictionary = {}
	for lid in (panel.get("selected_layer_ids", {}) as Dictionary):
		if _doc.layers.has(int(lid)):
			layers[lid] = true
	return {"selected_shape_keys": shapes, "selected_layer_ids": layers}


## Face/edge deletion is a hard cascade (see TopologyOps); vertex deletion always goes through
## `dissolve_vertex` regardless of active tool mode, since vertices stay pickable/selectable in
## every mode -- a degree-2 vertex reconnects its neighbours, matching Figma-style node delete.
## Falls back to the old cascading delete on its own when the vertex isn't degree-2 (dead end,
## junction, or already stripped bare by the face/edge deletes above).
func _delete_selected() -> void:
	if _doc.is_svg():
		if _svg_selection.is_empty():
			return
		_ctx.begin_change()
		for id in _svg_selection.ids():
			_doc.svg.remove(id)
		_svg_selection.clear()
		_ctx.end_change()
		_after_svg_change()
		DebugLog.line("[delete] svg")
		return
	if _selection.is_empty():
		return
	_ctx.begin_change()
	for fid in _selection.of_kind(SelectionModel.Kind.FACE):
		TopologyOps.delete_face(_doc, fid)
	for eid in _selection.of_kind(SelectionModel.Kind.EDGE):
		TopologyOps.delete_edge_or_straighten(_doc, eid)
	for vid in _selection.of_kind(SelectionModel.Kind.VERTEX):
		TopologyOps.dissolve_vertex(_doc, vid)
	_selection.clear()
	_ctx.end_change()
	DebugLog.line("[delete]")


## Shared by the keyboard shortcuts and the right-click arrange menu -- `op` is one of
## TopologyOps' bring/send-selection functions (doc, face_ids, edge_ids). No-ops when nothing
## orderable (face/edge) is selected.
func _apply_order_op(op: Callable) -> void:
	var face_ids := _selection.of_kind(SelectionModel.Kind.FACE)
	var edge_ids := _selection.of_kind(SelectionModel.Kind.EDGE)
	if face_ids.is_empty() and edge_ids.is_empty():
		return
	_ctx.begin_change()
	op.call(_doc, face_ids, edge_ids)
	_ctx.end_change()


## Default = decimal-grid nudge (0.1 cell/press). Shift held = integer-grid nudge (1 cell/press).
## Ctrl/Alt can't drive nudge's grid mode the way they do EditTool's drag gesture: Ctrl+arrow-
## adjacent combos collide with existing shortcuts (Ctrl+D Duplicate, Ctrl+S Save), so Shift alone
## does the switch here.
## A run of quick repeated taps collapses into ONE undo entry, so walking a shape 20 cells across
## doesn't eat 20 of History's 100 slots -- the first nudge of a run snapshots the pre-run state and
## the rest just mutate. _unhandled_key_input drops auto-repeat echoes, so a "run" is consecutive
## taps, not a held key: hence an idle window rather than a key-release edge. The run also breaks the
## moment anything else touches history (another edit, an undo, a redo -- _history.version() moves)
## or the selection changes (_on_selection_changed), so a coalesced step never spans two gestures.
func _nudge(dir: Vector2i) -> void:
	var vset := _selected_vertex_set()
	if vset.is_empty():
		return
	# Same rule as EditTool's drag: a selected vertex or edge end on a compound's cut line takes its
	# twin on the neighbouring piece along (SeamTwins); a selected face's loop does not.
	var picked: Array[int] = []
	for vid in _selection.of_kind(SelectionModel.Kind.VERTEX):
		picked.append(vid)
	for eid in _selection.of_kind(SelectionModel.Kind.EDGE):
		var e := _doc.edges.get_edge(eid)
		if e != null:
			picked.append(e.a)
			picked.append(e.b)
	for twin in SeamTwins.of(_doc, picked):
		vset[twin] = true
	var delta := Vector2(dir)
	if not Input.is_key_pressed(KEY_SHIFT):
		delta *= 0.1
	var vertex_ids: Array[int] = []
	var starts: Array[Vector2] = []
	for vid in vset:
		vertex_ids.append(int(vid))
		starts.append(_doc.vertices.get_pos(int(vid)))
	# A lone vertex (plus stacked seam twins) lands ON the 0.1 grid, so a nudge repairs an off-grid one
	# instead of carrying its offset along; a multi-vertex nudge stays rigid (MoveLanding).
	if MoveLanding.is_one_point(starts):
		delta = MoveLanding.landing_delta(starts[0], delta)
	var shape_insts := ShapeComponentOps.instances_intersecting_vertex_set(_doc, vertex_ids)
	var layer_insts := ComponentOps.instances_intersecting_vertex_set(_doc, vertex_ids)
	var now := Time.get_ticks_msec()
	if now >= _nudge_run_until_msec or _history.version() != _nudge_run_version:
		_ctx.begin_change()
		# One baseline line per coalesced run (= one undo step); each keypress is verbose-only.
		DebugLog.line("[nudge] v=%d" % vertex_ids.size())
		DebugLog.verbose_line("[nudge] v=%s" % DebugLog.ids("v", vertex_ids))
	DebugLog.verbose_line("[nudge] d=%s" % DebugLog.vec(delta))
	_nudge_run_until_msec = now + NUDGE_COALESCE_MSEC
	_nudge_run_version = _history.version()
	for fid in shape_insts:
		var f := _doc.faces.get_face(fid)
		ShapeComponentOps.set_shape_instance_offset(_doc, fid, f.instance_offset + delta)
	for lid in layer_insts:
		var l := _doc.layers.get_layer(lid)
		ComponentOps.set_instance_offset(_doc, lid, l.instance_offset + delta)
	for vid in vset:
		var id := int(vid)
		_doc.vertices.set_pos(id, _doc.vertices.get_pos(id) + delta)
	for fid in TopologyOps.gradient_faces_fully_in(_doc, vset):
		var f2 := _doc.faces.get_face(fid)
		f2.gradient.p0 += delta
		f2.gradient.p1 += delta
	_ctx.end_change()


# --- Signal handlers --------------------------------------------------------
func _on_cursor_moved(cell: Vector2i) -> void:
	_status.set_cursor_cell(cell)


func _on_view_changed() -> void:
	_status.set_zoom(_canvas.get_zoom())


func _on_selection_changed() -> void:
	_nudge_run_until_msec = 0  # a new selection starts a new nudge undo step -- see _nudge
	_queue_outline_layer_sync()  # the Layer block's Wrap = Selection reads the selection
	_status.set_selection_count(_selection.count())
	_refresh_mirror_shape_enabled()
	_refresh_flip_shape_enabled()
	_refresh_make_shape_enabled()
	_refresh_merge_vertices_enabled()
	_refresh_split_enabled()
	_refresh_hull_enabled()
	_refresh_bridge_enabled()
	_refresh_grow_enabled()
	_refresh_subtract_enabled()
	_refresh_simplify_enabled()
	_queue_subtract_replan()  # deferred: this handler fires once PER id in Shape mode
	_queue_simplify_replan()  # same, and a plan runs the reducer over every selected face
	_queue_target_replan()  # same, and a Grow plan walks every selected shape's outline
	_sync_paint_target_from_selection()
	_sync_curve_kind_panel()
	_resync_stroke_edit()
	_sync_outline_panel()
	_resync_flat_recolor()
	# A selected edge keeps its bend handles pinned on canvas (see EditTool._curve_handle_pins);
	# only on_hover pushes them, so a selection made without moving the mouse (Layers panel row,
	# Select All, Esc) needs this to refresh the pins.
	if _tools != null and _tools.active_id() == ToolController.Id.EDIT:
		_tools.edit_tool().refresh_curve_handles()
	_queue_layers_refresh()
	_queue_selection_trail()


## The current selection drives the Paint/Texture columns' button labels + enabled state (both
## columns' "Paint as X" buttons show a "(N)" suffix once more than one face is selected). The sole
## selected face's TINT (only — texture is independent, see CLAUDE.md "Hand-painted texture fill")
## also auto-switches the active tool so on-canvas gradient axis handles appear without an extra
## click when it's gradient-tinted. Multi-select or an empty/edge-only selection leaves the active
## tool wherever it already was — mirrors the sole-selected-face-wins precedent
## GradientHandleTool._gradient_handle_target already uses, no ambiguous "which one wins" for a
## mixed-kind multi-select. The switch is skipped while `_ctx.selecting_for_move` is true —
## EditTool.on_pressed sets it for the instant any canvas click selects a gradient-tinted shape
## right before arming a drag, since stealing the active tool would either hand the rest of a drag
## to GradientHandleTool (silently cancelling the move) or yank the user out of Shape/Vertex/etc.
## mode the moment they drop a gradient-tinted shape. A canvas click/drag selection never gets this
## auto-switch as a result — only a selection made some other way (e.g. a Layers panel row's
## right-click "Select Shape") still auto-shows gradient handles.
func _sync_paint_target_from_selection() -> void:
	var faces := _selection.of_kind(SelectionModel.Kind.FACE)
	_refresh_texture_target_label()
	_paint_panel.set_selection_count(faces.size())
	_texture_apply_bar.set_selection_count(faces.size())
	_paint_panel.set_vertex_selection_count(_vertex_color_target_ids().size())
	_refresh_use_gradient_checkbox()
	if faces.size() != 1:
		return
	var f := _doc.faces.get_face(faces[0])
	if f == null:
		return
	if f.tint_kind() == FaceData.PaintKind.GRADIENT:
		if not _ctx.selecting_for_move and _tools.active_id() != ToolController.Id.GRADIENT:
			_tools.set_active(ToolController.Id.GRADIENT)
	elif _tools.active_id() == ToolController.Id.GRADIENT:
		_tools.deactivate_all()
	_sync_gradient_panel_target_from_selection()


## Points the embedded GradientPanel at the sole selected gradient face. Selection is the PRIMARY
## source for that target; GradientHandleTool.gradient_target_changed (the only source before) still
## covers previewing an unselected hovered face, but on its own it missed two routine cases and left
## the panel blank/stale while the same selection had already ticked "Use Gradient" on:
##   1. A canvas click that selects a gradient face arms a move (_ctx.selecting_for_move), which
##      deliberately suppresses the auto-switch right above -- so the tool never activated, never
##      emitted, and the panel showed an empty stop list over a gradient-tinted shape.
##   2. With the tool already active, selecting a DIFFERENT gradient face changed nothing: the
##      auto-switch is guarded on the tool not already being GRADIENT, and GradientHandleTool
##      .on_hover early-returns once the canvas holds a target (its target is locked on purpose,
##      see its own doc) -- so the panel kept editing the previously targeted face.
## Re-points the canvas axis-handle overlay too, but ONLY while the Gradient tool is actually active
## -- those handles are that tool's own overlay, and showing them in Shape/Vertex/etc. would be new
## canvas clutter rather than a fix. Never clears the target: a multi-select or an edge-only
## selection leaves whatever the tool last set, mirroring GradientHandleTool._gradient_handle_target's
## own "sole selected face wins, otherwise keep what's there" rule.
func _sync_gradient_panel_target_from_selection() -> void:
	var faces := _selection.of_kind(SelectionModel.Kind.FACE)
	if faces.size() != 1:
		return
	var f := _doc.faces.get_face(faces[0])
	if f == null or f.gradient == null:
		return
	if _tools.active_id() == ToolController.Id.GRADIENT and _canvas != null:
		_canvas.set_gradient_handles(faces[0])
	if _gradient_panel_face_id == faces[0]:
		return
	_gradient_panel_face_id = faces[0]
	_gradient_panel.set_gradient(f.gradient.kind, f.gradient.stops)


## Selection changed — commits whatever was live-previewed on the OLD selection (finalizing any
## in-flight drag so nothing is silently dropped), then begins a fresh session over the flat-tinted
## faces of the NEW selection only (a gradient-tinted face's color is edited via GradientPanel's own
## stop pickers instead, not this picker's live drag).
func _resync_flat_recolor() -> void:
	_flat_recolor_session.commit(_color_bar.get_paint_color())
	_flat_recolor_session.begin(_flat_faces_in_selection())


## The currently-selected faces that are flat-tinted (gradient == null) — a gradient-tinted face's
## color is edited via GradientPanel's own stop pickers instead, never this picker's live drag.
func _flat_faces_in_selection() -> Array[int]:
	var out: Array[int] = []
	for fid in _selection.of_kind(SelectionModel.Kind.FACE):
		var f := _doc.faces.get_face(fid)
		if f != null and f.gradient == null:
			out.append(fid)
	return out


## Texture section's linked-recipe read-out — reflects the sole selected face's pattern_recipe, or
## hides (empty string) for a multi/empty selection.
func _refresh_texture_target_label() -> void:
	var faces := _selection.of_kind(SelectionModel.Kind.FACE)
	if faces.size() != 1:
		_texture_apply_bar.set_linked_label("")
		return
	var f := _doc.faces.get_face(faces[0])
	if f == null or f.pattern_recipe == -1:
		_texture_apply_bar.set_linked_label("No texture linked")
		return
	var r := _tex_ws.library.get_recipe(f.pattern_recipe)
	_texture_apply_bar.set_linked_label("Linked: %s" % (r.name if r != null else "?"))


## The Textures column's row-click arms ctx.pattern_recipe (main/texture_workspace.gd
## ._on_recipe_selected) -- this just keeps the "Using: <recipe>" read-out in sync, connected
## straight to the Draw-dock TexturePanel's own recipe_selected signal alongside TextureWorkspace's
## internal listener.
func _on_texture_recipe_armed(id: int) -> void:
	var r := _tex_ws.library.get_recipe(id)
	_texture_apply_bar.set_armed_recipe_label(r.name if r != null else "")


## Coalesces bursts of `_selection.changed` (e.g. box-select emits once per added id) into a single
## Layers panel rebuild, so canvas selection/deselection mirrors into the dock (see
## LayersPanel.refresh's canvas_selected highlighting) without rebuilding the whole row list N times.
##
## A Layers panel row's own press handler synchronously calls `_selection.clear()` (see
## `_on_layer_shape_select`) mid-press, which emits `changed` and lands here -- a plain one-shot
## `call_deferred` (the original version of this method) rebuilds on the very next frame regardless
## of whether the mouse button is still held, freeing the just-pressed row mid-hold and killing
## Godot's automatic drag-and-drop before it starts. This is a second, independent path to the exact
## same "row freed mid-gesture" bug `_deferred_refresh_layers` already guards against -- routing
## through it here too instead of a bare `call_deferred` closes it (see that method's own doc comment
## for why a self-requeuing `call_deferred` isn't safe either).
##
## The flush is DEFERRED to the end of the frame, not called inline: `_flush_layers_refresh` only
## awaits while the mouse button is held, so an inline call ran `_refresh_layers()` SYNCHRONOUSLY on
## every emission whenever the button was up, and `_layers_refresh_queued` was already false again
## by the time the next emission arrived -- nothing was coalesced at all. A burst of per-id
## selection changes then rebuilt the whole panel once per id; on a 298-shape converted SVG asset
## that queued enough deferred UI work to overflow Godot's 32 MB message queue and crash the app
## (2026-09-22). The deferred flush still waits out a held button, so the row-freed-mid-press guard
## described above is unchanged.
func _queue_layers_refresh() -> void:
	_layers.note_selection(_selection.of_kind(SelectionModel.Kind.FACE), _selection.of_kind(SelectionModel.Kind.EDGE),
		_selection.of_kind(SelectionModel.Kind.VERTEX), _selection.of_kind(SelectionModel.Kind.LINE))
	_layers_gen_at_change = _layers.refresh_gen()
	if _layers_refresh_queued:
		return
	_layers_refresh_queued = true
	_flush_layers_refresh.call_deferred()


func _flush_layers_refresh() -> void:
	while Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		await get_tree().process_frame
	_layers_refresh_queued = false
	# A row click refreshes the panel itself once the button is up, and by then note_selection() has
	# already handed it the new selection: rebuilding every row a second time for the same state is
	# pure waste (it was half of a Ctrl+click's cost).
	if _layers.refresh_gen() != _layers_gen_at_change and _layers.active_id() == _active_layer:
		return
	_refresh_layers()


## Right-click on the View Options panel's Tile Grid button: pop the fixed-scale picker next to it.
func _open_tile_grid_popup(global_rect: Rect2) -> void:
	_tile_grid_popup.open_near(global_rect)


## Click on the toolbar's single Mirror Shape trigger button: pop the 4-direction picker below it --
## picking a direction there calls _on_mirror_shape_requested via the popup's dir_chosen connection.
func _open_mirror_shape_popup(global_rect: Rect2) -> void:
	_mirror_preview_cache.clear()  # a preview is only good for the document it was planned against
	_mirror_shape_popup.open_near(global_rect)


## Click on the toolbar's single Flip Shape trigger button: pop the 2-direction picker below it --
## picking a direction there calls _on_flip_shape_requested via the popup's dir_chosen connection.
func _open_flip_shape_popup(global_rect: Rect2) -> void:
	_flip_shape_popup.open_near(global_rect)


## Right-click on the toolbar's Add Square button (the only one of the 4 grid buttons this opens
## for): pop the Diamond/Hexagon/Octagon picker below it -- picking one there calls _on_shape_picked
## via the popup's shape_chosen connection.
func _open_shape_picker_popup(global_rect: Rect2) -> void:
	_shape_picker_popup.open_near(global_rect)


## A pick from the shape picker reuses _on_toolbar's existing Btn.ADD_* handling (set the shape,
## activate Id.ADD) via _BTN_TO_SHAPE's reverse lookup -- same disambiguation _add_btn_for_shape()
## already does for _current_btn().
func _on_shape_picked(shape_type: int) -> void:
	_on_toolbar(_BTN_TO_SHAPE.find_key(shape_type))


## Right-click on the toolbar's Add Capsule button: activates Add Capsule (same as a plain left
## click) but places the alternate (vertical) orientation instead of the default horizontal one --
## unlike Square's right-click, this is a direct alternate placement, not a picker popup, since
## there's only ever the one alternative. _on_toolbar's own Btn.ADD_* handling always resets
## capsule_vertical to false, so this must set it back to true right after.
func _on_add_capsule_vertical_requested() -> void:
	_on_toolbar(ToolBar.Btn.ADD_CAPSULE)
	_tools.add_tool().set_capsule_vertical(true)


## A pick from the tile-grid scale picker sets the highlighted size and turns the overlay on.
func _on_tile_grid_scale_chosen(cells: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_SCALE, cells)
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_ENABLED, true)
	_view_options.set_tile_grid_active(true)
	_canvas.set_tile_grid(true, cells)


## Recenter the camera on the artwork's content bounding box, keeping the current zoom.
func _on_center_view_pressed() -> void:
	_canvas.center_on_content(_canvas_host.size)
	DebugLog.line("[view] center zoom=%s" % DebugLog.num(_canvas.get_zoom()))


## View Options panel toggle — persists the pref and applies it to the canvas immediately.
func _on_view_option_toggled(option: int, on: bool) -> void:
	match option:
		ViewOptionsPanel.Option.GRID:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_GRID, on)
			_canvas.set_pref_grid(on)
		ViewOptionsPanel.Option.EDGES:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_EDGES, on)
			_canvas.set_pref_edges(on)
		ViewOptionsPanel.Option.VERTICES:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_VERTICES, on)
			_canvas.set_pref_vertices(on)
		ViewOptionsPanel.Option.CURVE_HANDLES:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_CURVE_HANDLES, on)
			_canvas.set_pref_curve_handles(on)
		ViewOptionsPanel.Option.TILE_GRID:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_ENABLED, on)
			_canvas.set_tile_grid(on, _canvas.tile_grid_scale())
			DebugLog.line("[view] tile grid %s" % ("on" if on else "off"))
		ViewOptionsPanel.Option.DECIMAL_GRID:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_DECIMAL_GRID, on)
			_canvas.set_pref_decimal_grid(on)
		ViewOptionsPanel.Option.SEAMS:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_SEAMS, on)
			_canvas.set_pref_seams(on)
			DebugLog.line("[view] seams %s" % ("on" if on else "dim"))


## Keyboard-driven counterpart to clicking a View Options button (ALT+1/2/3/5 -- see ShortcutActions
## VIEW_SHOW_*): flips the pref via the same persist+apply path as a click, then resyncs the panel's
## own button state (set_state is silent, so this doesn't re-emit option_toggled and loop back here).
func _toggle_view_pref(option: int) -> void:
	_on_view_option_toggled(option, not _current_view_pref(option))
	_view_options.set_state(_canvas.is_pref_grid(), _canvas.is_pref_edges(),
		_canvas.is_pref_vertices(), _canvas.is_pref_curve_handles(), _canvas.is_tile_grid(),
		_canvas.is_pref_decimal_grid(), _canvas.is_pref_seams())


func _current_view_pref(option: int) -> bool:
	match option:
		ViewOptionsPanel.Option.GRID: return _canvas.is_pref_grid()
		ViewOptionsPanel.Option.EDGES: return _canvas.is_pref_edges()
		ViewOptionsPanel.Option.VERTICES: return _canvas.is_pref_vertices()
		ViewOptionsPanel.Option.CURVE_HANDLES: return _canvas.is_pref_curve_handles()
		ViewOptionsPanel.Option.TILE_GRID: return _canvas.is_tile_grid()
		ViewOptionsPanel.Option.DECIMAL_GRID: return _canvas.is_pref_decimal_grid()
		ViewOptionsPanel.Option.SEAMS: return _canvas.is_pref_seams()
	return false


## GradientSnapPanel's Snap Handle Angle checkbox (moved here from the top-right View Options panel,
## which had no obvious connection to the Gradient tool it actually affects) -- persists the pref
## and applies it immediately; GradientHandleTool reads ctx.gradient_angle_snap straight off ctx on
## the next handle drag, no re-derive needed.
func _on_gradient_angle_snap_toggled(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_GRADIENT_ANGLE_SNAP, on)
	_ctx.gradient_angle_snap = on


## Keyboard-driven counterpart to clicking GradientSnapPanel's checkbox (see ShortcutActions
## .VIEW_GRADIENT_ANGLE_SNAP) -- same persist+apply path as a click, then resyncs the panel's own
## checkbox (set_angle_snap is silent, so this doesn't loop back through the toggled signal).
func _toggle_gradient_angle_snap() -> void:
	_on_gradient_angle_snap_toggled(not _ctx.gradient_angle_snap)
	_gradient_snap_panel.set_angle_snap(_ctx.gradient_angle_snap)


## CurveKindPanel's identically-named Snap Handle Angle checkbox, for curve bend handles instead of
## the gradient direction handle -- see EditTool._drag_handle. Opt-in (default off): curve handles
## have always snapped unconditionally to the decimal grid, a deliberate standing decision this
## doesn't change unless the user turns it on.
func _on_curve_angle_snap_toggled(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_CURVE_ANGLE_SNAP, on)
	_ctx.curve_angle_snap = on


## CurveKindPanel's "Snap Handle Grid" checkbox -- whether a bend-handle drag rounds to the nearest
## 0.1 cell (EditTool._drag_handle). On by default: that rounding was unconditional before this
## checkbox existed, and turning it off is the only way to place a handle at a genuinely free
## position. Moot while Snap Handle Angle is on, which replaces grid rounding entirely.
func _on_curve_handle_grid_toggled(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_CURVE_HANDLE_DECIMAL_GRID, on)
	_ctx.curve_handle_decimal_grid = on


## ChainSelectAnglePanel's second gauge -- the shared increment both Snap Handle Angle checkboxes
## (Gradient and Curve) round to. Applies immediately; both tools read ctx.handle_angle_snap_deg
## straight off ctx on their next handle drag.
func _on_handle_angle_snap_deg_changed(deg: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_HANDLE_ANGLE_SNAP_DEG, deg)
	_ctx.handle_angle_snap_deg = float(deg)


## ChainSelectAnglePanel gauge — persists the double-click chain-select corner-turn threshold and
## applies it immediately (EditTool reads it straight off ctx.chain_select_angle_deg on the next
## double-click, no re-derive needed).
func _on_chain_select_angle_changed(deg: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CHAIN_SELECT_ANGLE_DEG, deg)
	_ctx.chain_select_angle_deg = float(deg)


## DupScalePanel's Decimal Grid checkbox -- live-toggles Snap/Free placement and refreshes the
## already-visible Dup Scale preview, same idea as the chain-select gauge above.
func _on_dup_scale_decimal_grid_toggled(on: bool) -> void:
	_tools.dup_scale_tool().set_free(on)


## CurveKindPanel button — one click does both halves of "which curve approach do I want":
## it retypes every selected edge (converting control points, so nothing jumps), and it becomes the
## kind a freshly dragged bend settles into. Straight is deliberately excluded from that second
## half: it's a perfectly good thing to convert an edge *to*, but not a thing a new *bend* can be.
func _on_curve_kind_picked(kind: int) -> void:
	if kind != EdgeData.CurveKind.STRAIGHT:
		_ctx.curve_default_kind = kind
		Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CURVE_DEFAULT_KIND, kind)
	var sel := _selection.of_kind(SelectionModel.Kind.EDGE)
	# Read-only pre-check before begin_change, which snapshots unconditionally -- re-clicking the
	# kind a selection already is (or clicking with nothing selected) must not push an undo step.
	if TopologyOps.any_edge_of_other_kind(_doc, sel, kind):
		_ctx.begin_change()
		var changed := TopologyOps.set_edges_curve_kind(_doc, sel, kind)
		_ctx.end_change()
		DebugLog.line("[curve] kind=%s edges=%d" % [DebugLog.enum_name(EdgeData.CurveKind.keys(), kind), changed])
	_sync_curve_kind_panel()


## CurveKindPanel's Mirror Ends button -- delegates to the Curve mode action that makes each
## selected CUBIC edge symmetric by copying its last-dragged handle onto the opposite endpoint.
func _on_curve_mirror_ends_requested() -> void:
	_tools.edit_tool().mirror_curve_to_other_end()


## Pushes the pressed button in CurveKindPanel from ground truth: the kind the selected edges share
## (-1 when they're mixed, which leaves both buttons up rather than lying), or -- with no edges
## selected -- the sticky default, so the panel always shows either what IS or what's about to be.
## Mirror Ends only lights up for a selection that's actually CUBIC (never for the mere default:
## with nothing selected there is no edge to mirror).
func _sync_curve_kind_panel() -> void:
	if _curve_kind_panel == null or not _curve_kind_panel.visible:
		return
	var sel := _selection.of_kind(SelectionModel.Kind.EDGE)
	var common := TopologyOps.common_curve_kind(_doc, sel)
	_curve_kind_panel.set_kind(_ctx.curve_default_kind if sel.is_empty() else common)
	_curve_kind_panel.set_mirror_enabled(not sel.is_empty() and common == EdgeData.CurveKind.CUBIC)
	_curve_kind_panel.set_match_state(_curve_match_count())
	# Copy lifts ONE edge's bow (a multi-edge selection has no single curve to lift); Paste stamps
	# the buffer onto every selected edge, so any non-empty edge selection will do.
	_curve_kind_panel.set_clipboard_state(sel.size() == 1, _curve_clipboard.has_curve() and not sel.is_empty())


## How many coincident-curve candidates the busiest selected edge has (0 = nothing to match, which
## greys the action out), and the place the rotation index is kept honest: it counts against ONE
## selection, so changing what's selected restarts it at 0, and it never runs past the largest
## candidate list.
##
## Deliberately NOT scoped to a single selected edge. Picking a shape in Shape mode selects every
## edge of it, and Curve mode's click-to-select is a no-op on an already-selected edge
## (EditTool._select_target) -- so a one-edge-only rule left the button greyed out for the entire
## most-ordinary workflow, whatever the user clicked. Each edge resolves its own candidates in
## `CurveMatch.apply_rotated`, and edges with no coincident partner just sit the click out.
func _curve_match_count() -> int:
	var sel := _selection.of_kind(SelectionModel.Kind.EDGE)
	if sel != _curve_match_selection:
		_curve_match_selection = sel.duplicate()
		_curve_match_index = 0
	var most := CurveMatch.max_source_count(_doc, sel)
	_curve_match_index = 0 if most == 0 else _curve_match_index % most
	return most


## CurveKindPanel's Match Vertices button -- copies the current candidate's curve onto every
## selected edge that has one (one undo step), then advances the rotation so the next click lands on
## the following candidate of each (and wraps). The index advances even when the copy changed
## nothing (the edges already carried those curves), so a click is never a dead end.
func _on_curve_match_requested() -> void:
	var most := _curve_match_count()
	if most == 0:
		return
	var sel := _selection.of_kind(SelectionModel.Kind.EDGE)
	# Read-only pre-check before begin_change, which snapshots unconditionally -- re-applying curves
	# the edges already have must not push an undo step.
	if CurveMatch.would_change_any(_doc, sel, _curve_match_index):
		_ctx.begin_change()
		var changed := CurveMatch.apply_rotated(_doc, sel, _curve_match_index)
		_ctx.end_change()
		DebugLog.line("[curve] match edges=%d candidate=%d/%d" % [changed, _curve_match_index + 1, most])
	_curve_match_index = (_curve_match_index + 1) % most
	# end_change() already re-synced the panel via _on_model_changed; a no-op copy didn't, and
	# either way the rotation just moved -- keep the badge/state truthful.
	_curve_kind_panel.set_match_state(most)


## CurveKindPanel's Copy button -- lifts the single selected edge's bow into the session curve
## buffer. Read-only (no undo step): nothing in the document changes, only what a later Paste will
## stamp. Re-syncs so Paste lights up the moment the buffer is filled.
func _on_curve_copy_requested() -> void:
	var sel := _selection.of_kind(SelectionModel.Kind.EDGE)
	if sel.size() != 1:
		return
	if _curve_clipboard.copy_from(_doc, sel[0]):
		DebugLog.line("[curve] copy e%d kind=%s" % [sel[0], DebugLog.enum_name(EdgeData.CurveKind.keys(), _curve_clipboard.kind())])
		_sync_curve_kind_panel()


## CurveKindPanel's Paste button -- stamps the buffered bow onto every selected edge, rebuilt in
## each target's own frame (CurveClipboard). One undo step for the whole selection, skipped entirely
## when nothing would change (begin_change snapshots unconditionally).
func _on_curve_paste_requested() -> void:
	var sel := _selection.of_kind(SelectionModel.Kind.EDGE)
	if sel.is_empty() or not _curve_clipboard.would_change(_doc, sel):
		return
	_ctx.begin_change()
	var changed := _curve_clipboard.paste_into(_doc, sel)
	_ctx.end_change()
	DebugLog.line("[curve] paste edges=%d" % changed)


## AddShapeTool changed shape (one of the 5 dedicated buttons was picked) — persist it, so the next
## boot resumes with the same shape ready to drop.
func _on_add_shape_type_changed(t: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_ADD_SHAPE, t)


## AddShapeTool dropped a shape -- select its row in the Layers panel, which scopes CanvasView's edit
## focus onto the new shape, so the hand-off to Vertex mode (ToolController._on_shape_added,
## connected first) lands on a shape that's already selected and focused instead of on whatever was
## selected before -- minus its vertices, see _pick_panel_row_whole. Nothing else in the
## panel-click path runs: the shape's layer is by construction the active layer already.
func _on_shape_created(face_id: int, layer_id: int) -> void:
	_pick_panel_row_whole(layer_id, {"seed_id": face_id}, false)


## DuplicateScaleTool committed a duplicate -- select the new geometry and hand back to whatever
## tool/mode (e.g. Shape or Face) was active before Dup+Scale was picked, so the user lands back
## where they were rather than always being dropped into Vertex mode.
func _on_dup_scale_duplicated(ids: Dictionary) -> void:
	_select_pasted(ids)
	var return_btn := _dup_scale_return_btn
	if return_btn == -1 or _is_dup_scale_btn(return_btn):
		return_btn = ToolBar.Btn.VERTEX
	_on_toolbar(return_btn)


func _is_dup_scale_btn(btn: int) -> bool:
	return btn == ToolBar.Btn.DUP_SCALE


func _on_toolbar(btn: int) -> void:
	if _is_dup_scale_btn(btn):
		if _selection.is_empty():
			DebugLog.line("[dup-scale] refused: nothing selected")
			return  # nothing selected to duplicate -- ignore the click rather than activate an inert tool
		var cur := _current_btn()
		if not _is_dup_scale_btn(cur):
			_dup_scale_return_btn = cur  # remember what was active so commit can hand back to it
	if _BTN_TO_SHAPE.has(btn):
		_tools.add_tool().set_shape_type(_BTN_TO_SHAPE[btn])
		_tools.add_tool().set_capsule_vertical(false)  # a plain left click always places the default (horizontal) orientation
	match btn:
		ToolBar.Btn.PAINT:
			_apply_flat_to_selection()
			return
		ToolBar.Btn.GRADIENT:
			_apply_gradient_to_selection()
			return
		ToolBar.Btn.PATTERN:
			_apply_texture_to_selection()
			return
	if _BTN_TO_TOOL.has(btn):
		_tools.set_active(_BTN_TO_TOOL[btn])
	elif _BTN_TO_MODE.has(btn):
		var mode: int = _BTN_TO_MODE[btn]
		if _tools.active_id() == ToolController.Id.EDIT and _tools.edit_mode() == mode:
			_tools.deactivate_all()  # re-clicking the active mode turns editing off, not a no-op
		else:
			# Vertex/Edge/Curve mode edit their own fine-grained elements -- a whole-shape
			# selection left over from Shape/Face/Layer mode (or a Layers panel row click, see
			# _on_layer_shape_select) would otherwise keep drawing that shape's golden
			# face-selection outline and amber-selected edges on top of the handles. Face/Shape/
			# Layer mode keep whatever's selected, since those operate at shape granularity.
			if mode == EditTool.Mode.VERTEX or mode == EditTool.Mode.EDGE or mode == EditTool.Mode.CURVE:
				# A single whole shape selected (Face/Shape mode click, or a Layers panel row) goes
				# through LayersPanel.select_shape instead of a bare clear -- same panel-row-click
				# path _on_shape_created uses, so the row STAYS highlighted and CanvasView's edit
				# focus scopes down to just that shape's own vertices/edges (see "Edit focus !=
				# selection" in CLAUDE.md), rather than losing the panel selection and showing every
				# shape's handles. Ambiguous selections (none, or spanning more than one connected
				# shape -- e.g. a whole Layer-mode selection) fall back to the old plain clear.
				var shape := _single_selected_shape()
				if shape[0] != -1:
					_pick_panel_row_whole(shape[0], {"seed_id": shape[1]}, mode != EditTool.Mode.VERTEX)
				else:
					_selection.clear()
			_tools.set_edit_mode(mode)


## Picks one Layers-panel row -- `{"seed_id"}` or `{"line_id"}` on `layer_id` (row highlight + canvas
## edit focus) -- and selects the WHOLE row regardless of the live Edit mode: the programmatic twin of
## a row click for a mode switch or a freshly made shape/Line, unlike a real click, which selects only
## the live mode's handles (PanelSelection). `with_vertices` false for Vertex mode, which never starts
## with vertices already selected: a press on a selected handle drags the whole selection, so the
## first vertex grabbed after a Shape -> Vertex switch dragged the whole shape. Faces/edges stay (the
## Paint panel still targets the shape).
func _pick_panel_row_whole(layer_id: int, row: Dictionary, with_vertices: bool) -> void:
	if row.has("line_id"):
		_layers.select_line(layer_id, int(row["line_id"]))
	else:
		_layers.select_shape(layer_id, int(row["seed_id"]))
	var r := PanelSelection.resolve(_doc, [row], EditTool.Mode.SHAPE)
	_selection.select_sets(r["vertices"] if with_vertices else PackedInt32Array(), r["edges"], r["faces"],
		r["lines"])


## Whether the current selection is exactly one connected shape's own faces (Face/Shape mode's
## granularity) -- see _on_toolbar's Vertex/Edge/Curve branch above. Returns [layer_id, seed_id], or
## [-1, -1] if no face is selected, or the selected faces span more than one
## TopologyOps.connected_component (an unambiguous single shape to scope onto no longer exists). The seed is
## the face the selection grew from (SelectionModel.face_anchor -- the shape a Shape-mode click named, which
## also flooded its linked shapes in), else the first face: the edit focus is that shape ALONE, so it must
## be the one that was clicked, not the cluster's lowest id.
func _single_selected_shape() -> Array[int]:
	var faces := _selection.of_kind(SelectionModel.Kind.FACE)
	if faces.is_empty():
		return [-1, -1]
	var anchor := _selection.face_anchor()
	var seed_id: int = anchor if anchor != -1 else faces[0]
	var comp := TopologyOps.connected_component(_doc, SelectionModel.Kind.FACE, seed_id)
	var comp_faces: Dictionary[int, bool] = {}
	for f in (comp["faces"] as Array[int]):
		comp_faces[int(f)] = true
	for f in faces:
		if not comp_faces.has(int(f)):
			return [-1, -1]
	var face := _doc.faces.get_face(seed_id)
	return [face.layer, seed_id]


## Which Add-shape toolbar button matches AddShapeTool's current shape_type -- since all 5 Add
## buttons share Id.ADD, _current_btn() can't disambiguate via a blind find_key.
func _add_btn_for_shape() -> int:
	return _BTN_TO_SHAPE.find_key(_tools.add_tool().shape_type)


## "Paint as Flat" -- PaintApply.apply_flat over the current selection's faces, one undo step.
## No-op if nothing applicable is selected. Deactivates the Gradient tool first if it was active
## (its target is about to stop being a gradient). Leaves any linked texture untouched -- flat is
## just the tint, painted over whatever's linked (see CLAUDE.md "Hand-painted texture fill").
func _apply_flat_to_selection() -> void:
	var faces := _selection.of_kind(SelectionModel.Kind.FACE)
	if faces.is_empty():
		DebugLog.line("[paint] refused flat: no face selected")
		return
	PaintApply.apply_flat(_ctx, faces)
	DebugLog.line("[paint] flat=#%s faces=%d" % [_ctx.color.to_html(true), faces.size()])
	DebugLog.verbose_line("[paint] f=%s" % DebugLog.ids("f", faces))
	_push_color_history(_ctx.color)
	if _tools.active_id() == ToolController.Id.GRADIENT:
		_tools.deactivate_all()


## "Paint as Gradient" -- PaintApply.apply_gradient over the current selection's faces, one undo
## step, then switches the active tool so axis handles show immediately. No-op if no face is
## selected. Leaves any linked texture untouched, same as Flat above.
func _apply_gradient_to_selection() -> void:
	var faces := _selection.of_kind(SelectionModel.Kind.FACE)
	if faces.is_empty():
		DebugLog.line("[paint] refused gradient: no face selected")
		return
	PaintApply.apply_gradient(_ctx, faces)
	DebugLog.line("[paint] gradient faces=%d" % faces.size())
	DebugLog.verbose_line("[paint] f=%s" % DebugLog.ids("f", faces))
	_tools.set_active(ToolController.Id.GRADIENT)


## "Paint as Texture" (Textures column's own top trigger, ui/texture_apply_bar.gd) --
## PaintApply.apply_texture over the current selection's faces, one undo step. No-op if no face is
## selected or no recipe is armed (ctx.pattern_recipe, set by clicking a row in the Textures column
## below). Independent of tint -- leaves fill/gradient untouched, see CLAUDE.md "Hand-painted
## texture fill".
func _apply_texture_to_selection() -> void:
	var faces := _selection.of_kind(SelectionModel.Kind.FACE)
	if not PaintApply.apply_texture(_ctx, faces):
		DebugLog.line("[paint] refused texture: no face selected or no recipe armed")
		return
	DebugLog.line("[paint] texture=r%d faces=%d" % [_ctx.pattern_recipe, faces.size()])
	DebugLog.verbose_line("[paint] f=%s" % DebugLog.ids("f", faces))
	_refresh_texture_target_label()


## The current selection's vertex ids for vertex-color paint/clear -- every directly selected VERTEX
## plus both endpoints of every selected EDGE (so selecting an edge is shorthand for "both its
## corners"), deduped. See CLAUDE.md "Vertex/edge color paint".
func _vertex_color_target_ids() -> Array[int]:
	var out: Dictionary[int, bool] = {}
	for vid in _selection.of_kind(SelectionModel.Kind.VERTEX):
		out[vid] = true
	for eid in _selection.of_kind(SelectionModel.Kind.EDGE):
		var e := _doc.edges.get_edge(eid)
		if e != null:
			out[e.a] = true
			out[e.b] = true
	var ids: Array[int] = []
	for vid in out:
		ids.append(vid)
	return ids


## "Paint Selected Vertices" -- PaintApply.apply_vertex_color over the current vertex/edge
## selection, one undo step. No-op if nothing applicable is selected.
func _apply_vertex_color_to_selection() -> void:
	var ids := _vertex_color_target_ids()
	if ids.is_empty():
		DebugLog.line("[paint] Paint Vertices: nothing selected, ignoring")
		return
	PaintApply.apply_vertex_color(_ctx, ids)
	_push_color_history(_ctx.color)


## "Clear Vertex Color" -- PaintApply.clear_vertex_color over the current vertex/edge selection,
## one undo step. No-op if nothing applicable is selected.
func _clear_vertex_color_selection() -> void:
	var ids := _vertex_color_target_ids()
	if ids.is_empty():
		DebugLog.line("[paint] Clear Vertex Color: nothing selected, ignoring")
		return
	PaintApply.clear_vertex_color(_ctx, ids)


## Any Paint binding (default G or B) applies Flat to the current selection; pressing it twice
## within DOUBLE_PRESS_MS applies Gradient instead, landing on whichever kind (Linear/Radial) was
## last used -- the first press already applied Flat, so a double-tap reads as "Flat, then Gradient".
## Opening the color popup is an Alt+middle-click gesture (see _on_canvas_middle_clicked), not a keyboard one.
func _paint_key(allow_double: bool) -> void:
	if allow_double:
		var now := Time.get_ticks_msec()
		if now - _last_g_ms <= DOUBLE_PRESS_MS:
			_last_g_ms = -100000  # consume, so a third G doesn't immediately re-trigger
			_on_toolbar(ToolBar.Btn.GRADIENT)
			return
		_last_g_ms = now
	_on_toolbar(ToolBar.Btn.PAINT)


## Left-click empty canvas while NO tool is active (the app's default boot state, see Standing
## decisions "No tool active is a real, first-class state") -- ToolController._on_pressed no-ops
## entirely in that state (`_active` is null), so a plain click there never reached EditTool's own
## empty-click deselect (ctx.deselected_empty_click) at all. This is a second, independent listener
## on the same `pointer_pressed` signal, scoped to exactly the case EditTool can't handle (a real
## tool being active means EditTool is already covering this click, so bail immediately).
func _on_canvas_pointer_pressed_no_tool(_cell: Vector2i, additive: bool) -> void:
	if _tools.active_id() != -1 or additive:
		return
	if _canvas.pick_at_cursor()["kind"] == Picker.NONE:
		_selection.clear()
		_layers.clear_selection()


## Middle-click on the canvas (a drag still pans). Plain: hides the shape/Line under the cursor and
## every other selected one, exactly as a Layers-panel eye click would (see CanvasHide). Alt held: the
## select + eyedropper (_eyedrop_at_cursor), the old plain-click gesture.
func _on_canvas_middle_clicked(_at: Vector2, alt: bool) -> void:
	if alt:
		_eyedrop_at_cursor()
		return
	# Curve mode first: middle-click on an edge cycles THAT edge's curve kind (see
	# EditTool.cycle_curve_kind_at_cursor / .claude/docs/CURVES.md), not the selection's. Scoped to
	# Curve mode so every other tool/mode hides -- an edge is always near a face, and a stray bend
	# would be a surprising answer to a hide click.
	if _tools.active_id() == ToolController.Id.EDIT and _tools.edit_mode() == EditTool.Mode.CURVE \
			and _tools.edit_tool().cycle_curve_kind_at_cursor():
		return
	_hide_at_cursor()


## The shape or Line the cursor is on, for a hide click. Same pick as the eyedrop, plus: a vertex or a
## plain edge within pick tolerance (an outline click) resolves to the face under the cursor instead of
## silently doing nothing -- a Line's own chain edge stays the Line (CanvasHide.targets resolves it).
func _hide_pick() -> Dictionary:
	var hit := _canvas.pick_at_cursor()
	var on_line_edge: bool = hit["kind"] == SelectionModel.Kind.EDGE \
			and TopologyOps.line_owning_edge(_doc, hit["id"]) != -1
	if (hit["kind"] == SelectionModel.Kind.VERTEX or hit["kind"] == SelectionModel.Kind.EDGE) and not on_line_edge:
		hit = _canvas.pick_at_cursor_mode(EditTool.Mode.FACE)
	if hit["kind"] == Picker.NONE:
		hit = _canvas.pick_at_cursor_sole_shape()
	return hit


## One undo step, the batch twin of the Layers panel's eye toggles (_on_shape_visibility_batch_set,
## _on_line_visibility_batch_set): record_change + emit_changed, never begin/end_change. Nothing to hide
## (empty canvas, or everything already hidden) costs no undo step.
func _hide_at_cursor() -> void:
	if _doc.is_svg():
		return
	var plan := CanvasHide.targets(_doc, _selection, _hide_pick())
	var shapes: Array[int] = plan["shapes"]
	var lines: Array[int] = plan["lines"]
	if shapes.is_empty() and lines.is_empty():
		return
	_ctx.record_change()
	CanvasHide.apply(_doc, plan)
	_doc.emit_changed()
	_mark_dirty()
	_refresh_layers()  # every hidden row's eye icon has to catch up
	DebugLog.line("[hide] middle-click shapes=%d lines=%d" % [shapes.size(), lines.size()])
	DebugLog.verbose_line("[hide] f=%s ln=%s" % [DebugLog.ids("f", shapes), DebugLog.ids("ln", lines)])


## Alt+middle-click: A gradient face's body/axis is left alone entirely — a flat recolor would clobber
## the gradient via FaceStore.set_fill, and there's nothing else to open here anymore (stops/kind are
## the embedded GradientPanel's job now, see ui/gradient_panel.gd). A plain face is a select +
## eyedropper, not a popup (reversed as part of the painting-tools reorg — see CLAUDE.md's Paint
## column standing decision): selects the face and seeds the Paint column's swatch from its resolved
## fill; selecting it already expands the Flat section and arms its live-recolor (see
## _sync_paint_target_from_selection/_resync_flat_recolor), so the very next color change repaints it
## (and anything else selected) in place. A normal pick() miss (e.g. a locked layer/group, or a hidden
## face) falls back to Picker.pick_sole_shape -- if exactly one shape unambiguously occupies that
## point, it's the obvious target regardless of what's selected in the Layers panel. Nothing under the
## cursor is a no-op now — the picker is already always visible in the Paint column, so there's nothing
## left to open (was `ColorBar.open_color_picker()` before).
func _eyedrop_at_cursor() -> void:
	var hit := _canvas.pick_at_cursor()
	if hit["kind"] == Picker.NONE:
		hit = _canvas.pick_at_cursor_sole_shape()
	if hit["kind"] == SelectionModel.Kind.FACE:
		var fid: int = hit["id"]
		var f := _doc.faces.get_face(fid)
		if f == null:
			return
		if f.gradient != null:
			DebugLog.line("[gradient] alt+middle-click no-op on gradient face f%d -- edit in the panel" % fid)
			return
		_selection.select_only(SelectionModel.Kind.FACE, fid)
		_color_bar.set_paint_color(f.fill)
		_ctx.color = f.fill
		DebugLog.line("[paint] select + eyedrop face f%d (alt+middle-click)" % fid)
		return
	# Nothing under the cursor (or an edge, which has no stroke of its own to sample, see CLAUDE.md)
	# -- ColorBar's picker is already permanently visible in the Paint
	# column (2026-08-10), so there's nothing left to open.


## Right-click arrange menu (Bring to Front/Forward/Send Backward/to Back) -- only in Face/Shape
## mode, where EditTool.on_secondary is otherwise a no-op (Vertex/Edge/Curve modes already give
## right-click a different meaning there -- dissolve/insert/straighten -- left untouched). Hitting
## something not already selected selects it first (Shape mode still expands to the whole
## connected component via EditTool.ensure_selected), then opens the menu for the resulting
## face/edge selection. The menu also carries a "Move to Layer" submenu, see
## _add_canvas_move_to_layer_submenu.
func _on_canvas_arrange_menu(_cell: Vector2i) -> void:
	if _tools.active_id() != ToolController.Id.EDIT:
		return
	var mode := _tools.edit_mode()
	if mode == EditTool.Mode.LAYER:
		_open_layer_arrange_menu()
		return
	if mode != EditTool.Mode.FACE and mode != EditTool.Mode.SHAPE:
		return
	var hit := _canvas.pick_at_cursor_mode(mode)
	if hit["kind"] == Picker.NONE:
		return
	if not _selection.has(hit["kind"], hit["id"]):
		_tools.edit_tool().ensure_selected(hit["kind"], hit["id"])
	if _selection.of_kind(SelectionModel.Kind.FACE).is_empty() and _selection.of_kind(SelectionModel.Kind.EDGE).is_empty():
		return
	_arrange_menu.clear()
	for i in _ARRANGE_MENU_ACTIONS.size():
		var action := _ARRANGE_MENU_ACTIONS[i]
		var combos := _shortcuts.display_strings(action)
		var hint := " (%s)" % combos[0] if not combos.is_empty() else ""
		_arrange_menu.add_item(ShortcutActions.label(action) + hint, i)
	_arrange_menu.add_separator()
	_add_canvas_move_to_layer_submenu()
	_arrange_menu.popup(Rect2i(Vector2i(get_global_mouse_position()), Vector2i.ZERO))


## The canvas arrange menu's own "Move to Layer" submenu -- same destination list the Layers panel's
## shape rows offer (LayerMenu.populate), so right-clicking shapes on the canvas can reassign them
## without going through the dock. The selection's single owning layer is grayed out as a no-op;
## a selection already spread across two or more layers grays out nothing, since moving onto any one
## of them consolidates the rest there. The parent item is never disabled: "New Layer" is always a
## destination. Rebuilt on every open: `_arrange_menu.clear()` above drops the submenu item (the
## `_canvas_move_menu` node stays a child), and both the layer tree and the grayed-out set depend on
## the current document and selection.
func _add_canvas_move_to_layer_submenu() -> void:
	var disabled: Dictionary[int, bool] = {}
	var owners := _selected_layer_ids()
	if owners.size() == 1:
		disabled[owners[0]] = true
	LayerMenu.populate(_canvas_move_menu, _doc, disabled)
	_arrange_menu.add_submenu_node_item("Move to Layer", _canvas_move_menu, _ARRANGE_MOVE_TO_LAYER)


## A destination was picked from the arrange menu's "Move to Layer" submenu (`id` IS the layer id, or
## `LayerMenu.NEW_LAYER`, see _move_target) -- moves the raw canvas selection there, the same op the
## Layers panel's own "Move Selection Here" runs (see _on_layer_move_selection), so a Shape-mode
## right-click moves whole shapes (its selection already holds every face AND edge of the component)
## while Face mode moves just the picked faces.
func _on_canvas_move_menu_action(id: int) -> void:
	if _selection.is_empty():
		return
	_ctx.begin_change()
	var target := _move_target(id)
	TopologyOps.move_selection_to_layer(_doc, _selection, target)
	_ctx.end_change()
	DebugLog.line("[layers] moved canvas selection to L%d" % target)
	_refresh_layers()
	_canvas.queue_redraw()


func _on_arrange_menu_action(id: int) -> void:
	if id < 0 or id >= _ARRANGE_MENU_ACTIONS.size():
		return  # the "Move to Layer" submenu parent -- its own id_pressed carries the real action
	var action := _ARRANGE_MENU_ACTIONS[id]
	if _dispatch.has(action):
		_dispatch[action].call()


## Layer mode's own right-click menu -- the whole LAYER's z-order, not the individual faces' (a
## Layer-mode selection holds every face on the layer, so the Face/Shape menu's within-layer
## reordering would move them all together and change nothing visible). Hitting a layer that isn't
## selected yet selects it first, same as the Face/Shape menu does.
func _open_layer_arrange_menu() -> void:
	var hit := _canvas.pick_at_cursor_mode(EditTool.Mode.LAYER)
	if hit["kind"] == Picker.NONE:
		return
	if not _selection.has(hit["kind"], hit["id"]):
		_tools.edit_tool().ensure_selected(hit["kind"], hit["id"])
	if _selected_layer_ids().is_empty():
		return
	_layer_arrange_menu.popup(Rect2i(Vector2i(get_global_mouse_position()), Vector2i.ZERO))


## Every layer/sub-layer owning something in the current selection, bottom -> top in the document's
## own z-order -- so a multi-layer selection reorders predictably instead of in id order.
func _selected_layer_ids() -> Array[int]:
	var owned: Dictionary[int, bool] = {}
	for eid in _selection.of_kind(SelectionModel.Kind.EDGE):
		var lid := TopologyOps.layer_of(_doc, SelectionModel.Kind.EDGE, eid)
		if lid != -1:
			owned[lid] = true
	for fid in _selection.of_kind(SelectionModel.Kind.FACE):
		var lid := TopologyOps.layer_of(_doc, SelectionModel.Kind.FACE, fid)
		if lid != -1:
			owned[lid] = true
	var out: Array[int] = []
	for lid in _doc.layers.order():
		if owned.has(lid):
			out.append(lid)
	return out


## One undo step for the whole menu action, however many layers the selection spans. "Forward" walks
## the top layer first and "backward" the bottom one first, so two selected layers can't swap past
## each other mid-loop; front/back are order-insensitive but follow the same convention.
##
## The pre-state snapshot is taken up front but only pushed once something actually moved (each op
## reports that) -- a layer already at that end mutates nothing, and _ctx.begin_change()'s
## unconditional push would leave a dead undo step behind it, the same "a no-op costs no undo step"
## rule EditTool's lazy _change_open follows.
func _on_layer_arrange_menu_action(id: int) -> void:
	var ids := _selected_layer_ids()
	if ids.is_empty():
		return
	var op: Callable = [
		TopologyOps.bring_layer_to_front, TopologyOps.bring_layer_forward,
		TopologyOps.send_layer_backward, TopologyOps.send_layer_to_back,
	][id]
	if id <= 1:
		ids.reverse()  # top-most first
	var snapshot := _doc.snapshot()
	var moved := false
	for lid in ids:
		moved = op.call(_doc, lid) or moved
	if not moved:
		return
	_history.push(snapshot)
	_ctx.end_change()
	_refresh_layers()
	DebugLog.line("[layer-order] %s on %d layer(s)" % [_LAYER_ARRANGE_LABELS[id], ids.size()])


## _color_popup's only remaining caller is the layer color-tag editor (_on_layer_color_tag_requested)
## -- the plain face/edge recolor it used to also serve is gone, replaced by the Alt+middle-click
## eyedrop + Paint Selection arm (see _eyedrop_at_cursor and CLAUDE.md's Paint column standing
## decision), so these 3 handlers no longer need to branch on _editing_layer_tag_ids.
func _on_popup_color_preview(_c: Color) -> void:
	pass  # a color tag has no live canvas effect — nothing to preview


## One undo step per popup session. No rewind idiom needed (unlike the opacity popup): the preview
## handler above is deliberately inert, so nothing has been mutated by the time we get here. Tags
## every layer the popup was opened for (a Layers-panel multi-select) in that one step.
func _on_recolor_commit(c: Color) -> void:
	var ids := _editing_layer_tag_ids
	_editing_layer_tag_ids = []
	var tag := Color(c.r, c.g, c.b, 1.0)
	var changing: Array[int] = []
	for id in ids:  # empty when disarmed out from under us -- see _cancel_live_sessions
		if _doc.layers.has(id) and _doc.layers.get_color_tag(id) != tag:
			changing.append(id)
	if changing.is_empty():
		return  # a no-op costs no undo step
	_ctx.record_change()
	for id in changing:
		_doc.layers.set_color_tag(id, tag)
	_mark_dirty()
	_refresh_layers()
	if ids.size() > 1:
		DebugLog.line("[layers] color tag x%d -> #%s" % [changing.size(), tag.to_html(false)])


func _on_recolor_cancel() -> void:
	_editing_layer_tag_ids = []


func _clone_gradient_stops(stops: Array[FaceGradient.Stop]) -> Array[FaceGradient.Stop]:
	var out: Array[FaceGradient.Stop] = []
	for s in stops:
		out.append(s.clone())
	return out


## GradientHandleTool.gradient_target_changed — which face (if any) the embedded GradientPanel
## should show right now. Its own DockSection wrapper (see ui/paint_panel.gd) controls actual
## visibility now — this only tracks which face's stops to seed. Guarded on actual change:
## GradientHandleTool.on_hover fires on every mouse-motion tick, and a naive unconditional reseed
## would rebuild the stop rows (and steal focus from an in-progress hex field edit) every time the
## mouse merely jiggles over an already-targeted face.
func _on_gradient_target_changed(face_id: int) -> void:
	if face_id == _gradient_panel_face_id:
		return
	if face_id == -1:
		_gradient_panel_face_id = -1
		return
	var f := _doc.faces.get_face(face_id)
	if f == null or f.gradient == null:
		_gradient_panel_face_id = -1
		return
	_gradient_panel_face_id = face_id
	_gradient_panel.set_gradient(f.gradient.kind, f.gradient.stops)


## Re-seeds the panel from the model whenever it's tracking a target — called from
## _after_model_change, so it fires on every GradientEditSession commit AND on Undo/Redo, without
## repeating a reseed call in every one of the panel-signal handlers below.
func _refresh_gradient_panel() -> void:
	if _gradient_panel_face_id == -1:
		return
	var f := _doc.faces.get_face(_gradient_panel_face_id)
	if f == null or f.gradient == null:
		_gradient_panel_face_id = -1
		return
	_gradient_panel.set_gradient(f.gradient.kind, f.gradient.stops)


## "Use Gradient" header checkbox (ui/paint_panel.gd) -- checking converts the current selection to
## a gradient (same op the old "Fill Shape (Gradient)" button ran), unchecking reverts it to flat
## (same op "Fill Shape (Flat)" runs). Persists to Settings purely as the boot-time default for
## before anything's selected -- _refresh_use_gradient_checkbox always overrides it from the actual
## selection afterward.
func _on_use_gradient_toggled(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_USE_GRADIENT, on)
	if on:
		_apply_gradient_to_selection()
	else:
		_apply_flat_to_selection()


## Seeds the "Use Gradient" checkbox (and the embedded GradientPanel's editing-enabled gate) from
## the ACTUAL selection's paint kind -- called on every selection change and every model change (the
## latter covers this checkbox's own apply_gradient/apply_flat calls above, plus Undo/Redo, plus any
## other edit that changes a selected face's paint kind). Checked only once every selected face is
## already a gradient; disabled entirely with no face selected.
func _refresh_use_gradient_checkbox() -> void:
	var faces := _selection.of_kind(SelectionModel.Kind.FACE)
	if faces.is_empty():
		_paint_panel.set_use_gradient_state(false, false)
		_gradient_panel.set_editing_enabled(false)
		return
	var all_gradient := true
	for fid in faces:
		var f := _doc.faces.get_face(fid)
		if f == null or f.tint_kind() != FaceData.PaintKind.GRADIENT:
			all_gradient = false
			break
	_paint_panel.set_use_gradient_state(true, all_gradient)
	_gradient_panel.set_editing_enabled(all_gradient)


func _on_gradient_handles_transparent_toggled(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_HANDLES_TRANSPARENT, on)
	_canvas.set_gradient_handles_fully_transparent(on)


func _on_gradient_handles_transparent_on_approach_toggled(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_HANDLES_TRANSPARENT_ON_APPROACH, on)
	_canvas.set_gradient_handles_transparent_on_approach(on)


func _on_gradient_panel_kind_changed(kind: int) -> void:
	if _gradient_panel_face_id == -1 or not _gradient_edit.begin(_gradient_panel_face_id):
		return
	_gradient_edit.commit(kind, _clone_gradient_stops(_gradient_edit.seed_stops()))
	_ctx.gradient_kind = kind
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_KIND, kind)


func _on_gradient_panel_reverse_requested() -> void:
	if _gradient_panel_face_id == -1 or not _gradient_edit.begin(_gradient_panel_face_id):
		return
	var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
	for s in stops:
		s.offset = 1.0 - s.offset
	_sort_gradient_stops(stops)  # flipping every offset also flips ascending order -- see helper doc
	_gradient_edit.commit(_gradient_edit.seed_kind(), stops)


func _on_gradient_panel_stop_add_requested(at_t: float) -> void:
	if _gradient_panel_face_id == -1 or not _gradient_edit.begin(_gradient_panel_face_id):
		return
	var f := _doc.faces.get_face(_gradient_panel_face_id)
	var t := f.gradient.next_stop_offset() if at_t < 0.0 else at_t
	var color: Color = f.gradient.to_gradient().sample(t)
	var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
	stops.append(FaceGradient.Stop.new(t, color))
	_sort_gradient_stops(stops)  # a mid-bar click lands `t` between two existing stops -- see helper doc
	_gradient_edit.commit(_gradient_edit.seed_kind(), stops)


func _on_gradient_panel_stop_remove_requested(idx: int) -> void:
	if _gradient_panel_face_id == -1 or not _gradient_edit.begin(_gradient_panel_face_id):
		return
	var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
	if stops.size() <= 2 or idx < 0 or idx >= stops.size():
		_gradient_edit.cancel()
		return
	stops.remove_at(idx)
	_gradient_edit.commit(_gradient_edit.seed_kind(), stops)


## Swaps stop `idx`'s color with its neighbor at `idx + delta` (-1: the row above, +1: below) —
## offsets are left untouched, so the two rows simply exchange which color/hex shows at that list
## position (see gradient_panel.gd's stop_move_requested doc). The panel already disables the
## up/down button at whichever end has no such neighbor, but guard here too since the signal isn't
## otherwise validated.
func _on_gradient_panel_stop_move_requested(idx: int, delta: int) -> void:
	if _gradient_panel_face_id == -1 or not _gradient_edit.begin(_gradient_panel_face_id):
		return
	var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
	var other := idx + delta
	if idx < 0 or idx >= stops.size() or other < 0 or other >= stops.size():
		_gradient_edit.cancel()
		return
	var tmp := stops[idx].color
	stops[idx].color = stops[other].color
	stops[other].color = tmp
	_gradient_edit.commit(_gradient_edit.seed_kind(), stops)


## GradientEditSession.preview() replaces f.gradient.stops with a brand-new array of cloned Stop
## objects on every call (see gradient_edit_session.gd), orphaning whatever `stops` array the panel's
## bar was drawing from — without the explicit refresh_bar() call below, the bar's marker (position
## AND color) would sit frozen at its pre-drag state for the whole gesture, only catching up once
## _refresh_gradient_panel() ran on commit. The on-canvas shape itself has no such bug (CanvasView
## reads f.gradient fresh every redraw), which is why only the panel's own bar visibly lagged.
func _on_gradient_panel_offset_previewed(idx: int, t: float) -> void:
	if _gradient_panel_face_id == -1:
		return
	if not _gradient_panel_change_open:
		if not _gradient_edit.begin(_gradient_panel_face_id):
			return
		_gradient_panel_change_open = true
	var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
	if idx < 0 or idx >= stops.size():
		return
	stops[idx].offset = t
	_gradient_edit.preview(_gradient_edit.seed_kind(), stops)
	_gradient_panel.refresh_bar(stops)


## Re-sorts before landing the commit -- dragging a stop's marker past a neighbor's on the bar
## must not leave the Stops list's row order (still the pre-drag array order) out of sync with the
## bar's actual left-to-right marker order (the bug this fixes: the list kept showing the dragged
## stop at its old row position even though its marker had visibly moved past another one). Tracks
## the dragged Stop object through the sort and re-selects its new index BEFORE commit() triggers
## the reseed chain (set_gradient -> _rebuild_stops_list, synchronous), so the right row still shows
## highlighted afterward instead of whichever stop happens to now sit at the old numeric index.
func _on_gradient_panel_offset_committed(idx: int, t: float) -> void:
	if _gradient_panel_face_id == -1 or not _gradient_panel_change_open:
		return
	var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
	var dragged: FaceGradient.Stop = null
	if idx >= 0 and idx < stops.size():
		stops[idx].offset = t
		dragged = stops[idx]
	_sort_gradient_stops(stops)
	if dragged != null:
		_gradient_panel.select_stop(stops.find(dragged))
	_gradient_edit.commit(_gradient_edit.seed_kind(), stops)
	_gradient_panel_change_open = false


## Keeps `stops` in the same offset-ascending order FaceGradient.add_stop already enforces
## as its own class invariant (_sort_stops) -- GradientEditSession._apply() writes whatever it's
## given verbatim, with no sort of its own, so any handler whose edit can change stops' relative
## offset order (drag, add-mid-bar, reverse) must re-sort here before commit, or the Stops list's
## row order (array order) silently falls out of sync with the bar's actual left-to-right marker
## order (offset order) -- see DEVLOG 2026-08-06.
func _sort_gradient_stops(stops: Array[FaceGradient.Stop]) -> void:
	stops.sort_custom(func(a: FaceGradient.Stop, b: FaceGradient.Stop) -> bool: return a.offset < b.offset)


func _on_gradient_panel_color_previewed(idx: int, c: Color) -> void:
	if _gradient_panel_face_id == -1:
		return
	if not _gradient_panel_change_open:
		if not _gradient_edit.begin(_gradient_panel_face_id):
			return
		_gradient_panel_change_open = true
	var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
	if idx < 0 or idx >= stops.size():
		return
	stops[idx].color = c
	_gradient_edit.preview(_gradient_edit.seed_kind(), stops)
	_gradient_panel.refresh_bar(stops)


func _on_gradient_panel_color_committed(idx: int, c: Color) -> void:
	if _gradient_panel_face_id == -1:
		return
	if not _gradient_panel_change_open and not _gradient_edit.begin(_gradient_panel_face_id):
		return
	var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
	if idx >= 0 and idx < stops.size():
		stops[idx].color = c
	_gradient_edit.commit(_gradient_edit.seed_kind(), stops)
	_gradient_panel_change_open = false


## Ctrl+V: adopts the clipboard image as the tracing reference (replaces any existing one). A no-op
## if the clipboard holds no image. One undo step. Only reached by _paste() when the internal
## shape/layer clipboard is empty — see _paste()'s own doc comment.
func _paste_reference() -> void:
	if not DisplayServer.clipboard_has_image():
		return
	var img := DisplayServer.clipboard_get_image()
	if img == null or img.is_empty():
		return
	_ctx.begin_change()
	var fit_cells := _doc.tile_period if _doc.tile_period > 0 else REFERENCE_DEFAULT_FIT_CELLS
	_doc.reference.set_from_image(img, fit_cells)
	_ctx.end_change()
	DebugLog.line("[reference] pasted %dx%d image" % [img.get_width(), img.get_height()])


## Ctrl+Shift+V / the "Paste SVG" ribbon button: parses SVG markup off the OS clipboard (what Figma,
## Illustrator, Inkscape and a browser's "copy as SVG" all put there) into the SVG asset kind -- see
## .claude/docs/SVG_ASSETS.md.
##
## Two landing places, chosen by what is already open: an SVG document takes the paste as new nodes
## in its own tree (one undo step, via the ordinary begin/end pair); anything else gets a brand-new
## asset, following _on_open_path's own mint-key/serialize/adopt sequence rather than overwriting the
## grid document the user is working on.
##
## Deliberately NOT folded into _paste: that one already arbitrates three in-process clipboards
## before it reaches the OS image clipboard, and an SVG paste has nothing to do with any of them.
func _paste_svg() -> void:
	var px_per_cell := _doc.px_per_cell if _doc != null else SettingsKeys.DEFAULT_PX_PER_CELL
	var parsed := _parse_clipboard_svg(px_per_cell)
	if parsed.is_empty():
		return
	var tree: SvgTree = parsed["tree"]
	var warnings: PackedStringArray = parsed["warnings"]

	if _doc != null and _doc.is_svg():
		_ctx.begin_change()
		_svg_selection.select_many(_doc.svg.graft(tree))
		_ctx.end_change()
		_after_svg_change()
	else:
		var doc := AssetDocument.new()
		doc.make_svg()
		doc.px_per_cell = px_per_cell
		doc.svg = tree
		var key := _mint_key(doc, "pasted")
		_adopt_new_asset(doc, key)
	DebugLog.line("[svg] pasted %d node(s)%s" % [
		tree.size(), "" if warnings.is_empty() else " -- " + ", ".join(warnings)])


## Ctrl+Alt+V / the "Paste as Grid" file-bar button: _paste_svg straight through to a grid asset. The
## pasted SVG is stored as its own asset (the lossless source, so it can be re-converted later) but
## never ADOPTED -- the SVG canvas never has to draw it, which on a big hole-heavy import is seconds of
## bridging per zoom step -- and the `SvgGridPipeline` conversion written next to it under the same
## name (the grid twin, `AssetStore.unique_pair_base`) is what opens. Always mints new assets, never
## grafts into an open SVG doc: the point is to land on the grid.
func _paste_svg_as_grid() -> void:
	var px_per_cell := _doc.px_per_cell if _doc != null else SettingsKeys.DEFAULT_PX_PER_CELL
	var parsed := _parse_clipboard_svg(px_per_cell)
	if parsed.is_empty():
		return
	_land_svg_as_grid(parsed["tree"], px_per_cell)


## _paste_svg_as_grid's body past the clipboard read -- stores `tree` as a new SVG asset, converts it
## beside itself and opens the conversion. Split out because the headless test runner has no OS
## clipboard to paste from.
func _land_svg_as_grid(tree: SvgTree, px_per_cell: int) -> void:
	_save()  # flush first -- the outgoing doc may be an unwritten untitled that unique_pair_base must see
	var src := AssetDocument.new()
	src.make_svg()
	src.px_per_cell = px_per_cell
	src.svg = tree
	# The pair shares one name: the source's key is "<base>_svg", its conversion lands on "<base>".
	var key := SvgAssetKey.stored(_store.unique_pair_base("pasted"))
	src.name = SvgAssetKey.doc_name(key, true)
	_store.serialize(key, src)
	_mark_dirty()
	DebugLog.line("[svg] pasted %d node(s) as grid source %s" % [tree.size(), key])
	var grid_key := _convert_svg_asset(src, key)
	if grid_key.is_empty():
		_refresh_filesystem()  # the SVG source still landed
		return
	_adopt_document(_store.materialize(grid_key), grid_key)


## SVG markup off the OS clipboard, parsed at `px_per_cell` -- {"tree": SvgTree, "warnings":
## PackedStringArray}, or {} (already logged) when the clipboard is empty or draws nothing.
func _parse_clipboard_svg(px_per_cell: int) -> Dictionary:
	var text := DisplayServer.clipboard_get()
	if text.strip_edges().is_empty():
		DebugLog.line("[svg] paste: clipboard empty")
		return {}
	var result := SvgImport.parse(text, px_per_cell)
	var tree: SvgTree = result["tree"]
	var warnings: PackedStringArray = result["warnings"]
	if tree.draw_list(true).is_empty():
		DebugLog.line("[svg] paste: nothing drawable (%s)" % ", ".join(warnings))
		return {}
	return {"tree": tree, "warnings": warnings}


## The "Open SVG" file-bar button's file_selected handler: reads an .svg file straight off disk and
## always mints it as a brand-new asset, named after the file -- deliberately NOT _paste_svg's
## graft-into-the-open-SVG-doc branch, since opening a file is bringing in new artwork, not adding to
## whatever is currently being drawn. Follows _on_open_path's own mint-key/serialize/adopt sequence
## rather than DocumentIO's (that one round-trips this app's own .svgart format, not raw SVG markup).
func _on_open_svg_path(path: String) -> void:
	if not FileAccess.file_exists(path):
		DebugLog.line("[svg] open FAILED (not found) %s" % path)
		return
	var text := FileAccess.get_file_as_string(path)
	if text.strip_edges().is_empty():
		DebugLog.line("[svg] open FAILED (empty/unreadable) %s" % path)
		return
	var px_per_cell := Settings.get_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_PX_PER_CELL, SettingsKeys.DEFAULT_PX_PER_CELL)
	var result := SvgImport.parse(text, px_per_cell)
	var tree: SvgTree = result["tree"]
	var warnings: PackedStringArray = result["warnings"]
	if tree.draw_list(true).is_empty():
		DebugLog.line("[svg] open: nothing drawable in %s (%s)" % [path, ", ".join(warnings)])
		return

	_save()  # flush first -- the outgoing doc may be an unwritten untitled that _mint_key must see
	var doc := AssetDocument.new()
	doc.make_svg()
	doc.px_per_cell = px_per_cell
	doc.svg = tree
	var key := _mint_key(doc, _svg_key_base(path))
	_adopt_new_asset(doc, key)
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, key)
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_SVG_DIR, path.get_base_dir())
	_ensure_window_fits_ui()
	DebugLog.line("[svg] opened %s -> %s (%d node(s))%s" % [
		path, key, tree.size(), "" if warnings.is_empty() else " -- " + ", ".join(warnings)])


## The name base for a file opened via _on_open_svg_path -- the filename without extension, sanitized;
## _mint_key appends "-2"/"-3"/... on a collision (before the key's hidden "_svg"). Falls back to
## "untitled" for a file whose name sanitizes away to nothing (e.g. one that's all punctuation).
func _svg_key_base(path: String) -> String:
	var base := path.get_file().get_basename().validate_filename()
	return base if not base.is_empty() else "untitled"


## Creates an empty SVG-kind asset -- the "author one from scratch" path, alongside _paste_svg's
## "bring one in". Mirrors _new_document exactly other than the kind.
func _new_svg_document() -> void:
	_save()  # flush first -- the outgoing doc may be an unwritten untitled that _mint_key must see
	var doc := AssetDocument.new()
	doc.make_svg()
	doc.px_per_cell = Settings.get_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_PX_PER_CELL, SettingsKeys.DEFAULT_PX_PER_CELL)
	var key := _mint_key(doc, "untitled")
	_adopt_new_asset(doc, key)
	_ensure_window_fits_ui()
	DebugLog.line("[svg] new SVG asset %s" % key)


## Puts the open SVG document on the OS clipboard as real SVG markup, so it can go straight back
## into whichever tool it came from. The other half of _paste_svg, and what keeps the model's claim
## honest: an SVG asset round-trips out to SVG, not only to this app's own JSON.
func _copy_as_svg() -> void:
	if _doc == null or not _doc.is_svg():
		DebugLog.line("[svg] copy: the open asset is not the SVG kind")
		return
	var text := SvgExporter.tree_to_svg(_doc.svg, _doc.px_per_cell)
	DisplayServer.clipboard_set(text)
	DebugLog.line("[svg] copied %d nodes as SVG (%d chars)" % [_doc.svg.size(), text.length()])


func _copy_selection() -> void:
	if _selection.is_empty():
		return
	var blob := ClipboardOps.copy_selection(_doc, _selection)
	if blob.is_empty():
		return
	_clipboard = blob
	DebugLog.line("[clipboard] copied selection (%d edges, %d faces)" % [
		(blob["edges"] as Array).size(), (blob["faces"] as Array).size()])


## Internal shape/layer clipboard always wins over the OS image clipboard. Pastes back into the
## same open document (offset, so it's visibly distinct from the original) or, after switching
## assets via the FileSystem dock, into a different one — _clipboard is fully self-contained (see
## its own field comment). Falls back to the pre-existing OS-image reference paste only when the
## internal clipboard is empty.
func _paste() -> void:
	match _clipboard.get("kind", ""):
		"selection":
			_ctx.begin_change()
			var new_ids := ClipboardOps.paste_selection(_doc, _clipboard, _active_layer)
			_ctx.end_change()
			_select_pasted(new_ids)
			DebugLog.line("[clipboard] pasted selection onto layer %d" % _active_layer)
		"layer":
			_ctx.begin_change()
			var new_id := ClipboardOps.paste_layer(_doc, _clipboard)
			_ctx.end_change()
			if new_id != -1:
				_set_active_layer(new_id)
			_refresh_layers()
			DebugLog.line("[clipboard] pasted layer -> L%d" % new_id)
		_:
			_paste_reference()


## Same {"vertices","edges","faces"} shape ClipboardOps.paste_selection, TopologyOps
## .commit_duplicate_scaled, and ShapeMirror.mirror all return. Also extends
## the Layers panel's edit-focus scope (CanvasView.add_edit_focus_vertex) with every new vertex --
## a stale focus snapshot from before the op has no way to know about ids that didn't exist yet, so
## without this the new geometry's handles vanish/become unpickable the instant the transient
## selection set here stops covering them (see DEVLOG 2026-08-03, the edge-insert regression this
## same bug class was first caught on).
##
## ONE select_sets() rather than a per-id add() loop: Simplify/Subtract select their whole result
## through here, and on a 243-shape Simplify the per-id loop ran ~6k full _on_selection_changed
## cascades (each a synchronous Layers panel rebuild), overflowing Godot's message queue and
## crashing the app on Apply (2026-09-22). See SelectionModel.add_sets.
func _select_pasted(ids: Dictionary) -> void:
	for v in ids.get("vertices", []):
		_canvas.add_edit_focus_vertex(int(v))
	_selection.select_sets(PackedInt32Array(ids.get("vertices", [])),
		PackedInt32Array(ids.get("edges", [])), PackedInt32Array(ids.get("faces", [])),
		PackedInt32Array())


func _on_layer_copy(id: int) -> void:
	var blob := ClipboardOps.copy_layer(_doc, id)
	if blob.is_empty():
		return
	_clipboard = blob
	DebugLog.line("[clipboard] copied layer %d" % id)


## Ctrl+D on canvas: copy + paste the current selection in one undo step, onto the same
## (active) layer, offset by ClipboardOps.PASTE_OFFSET -- same mechanics as _copy_selection +
## _paste's "selection" branch, just fused into one step and without touching _clipboard (a
## duplicate isn't a copy the user asked to keep around for a later, unrelated paste).
func _duplicate_selection() -> void:
	if _selection.is_empty():
		return
	var blob := ClipboardOps.copy_selection(_doc, _selection)
	if blob.is_empty():
		return
	_ctx.begin_change()
	var new_ids := ClipboardOps.paste_selection(_doc, blob, _active_layer)
	_ctx.end_change()
	_select_pasted(new_ids)
	DebugLog.line("[duplicate] duplicated selection (%d edges, %d faces)" % [
		(blob["edges"] as Array).size(), (blob["faces"] as Array).size()])


## Layers panel per-shape "Duplicate" (right-click a single shape row): duplicates just that row's
## own shape (TopologyOps.shape_component -- same unit z-order/hide/rename already treat as "the
## shape") PLUS its own Border, if any (so a shape never ends up
## orphaned from its border after a duplicate), regardless of what's currently selected on
## canvas, onto the shape's own layer. See "Directional duplicate naming" (CLAUDE.md): if the source
## shape's own name carries a lone left/right cue, the copy is flipped horizontally in place and
## named with the opposite term instead of keeping the default auto "Shape N" label.
func _on_layer_shape_duplicate(seed_id: int) -> void:
	_on_shapes_duplicate([seed_id])


## The Layers-panel multi-select twin: every unit duplicated as above, ONE undo step, every copy selected.
func _on_shapes_duplicate(seed_ids: Array[int]) -> void:
	# The whole unit: every outline of a compound shape, seed first
	# (mapped_new_seed below relies on that order) -- see TopologyOps.shape_component.
	var units: Dictionary[int, Dictionary] = {}
	for seed_id in seed_ids:
		if _doc.faces.get_face(seed_id) == null:
			continue
		var comp := TopologyOps.shape_component(_doc, seed_id)
		var blob := ClipboardOps.copy_component(_doc, comp)
		if not blob.is_empty():
			units[seed_id] = {"comp": comp, "blob": blob}
	if units.is_empty():
		return
	_ctx.begin_change()
	var pasted: Dictionary = {"vertices": [], "edges": [], "faces": []}
	for seed_id in units:
		var f := _doc.faces.get_face(seed_id)
		var comp: Dictionary = units[seed_id]["comp"]
		var new_ids := ClipboardOps.paste_selection(_doc, units[seed_id]["blob"], f.layer)
		var swapped_name := TopologyOps.opposite_directional_name(f.name)
		if swapped_name != "":
			TopologyOps.flip_shape(_doc, new_ids, TopologyOps.FlipDir.HORIZONTAL)
			var new_seed_id := TopologyOps.mapped_new_seed(seed_id, comp, new_ids)
			if new_seed_id != -1:
				TopologyOps.set_shape_name(_doc, new_seed_id, swapped_name)
		for kind: String in pasted:
			(pasted[kind] as Array).append_array(new_ids.get(kind, []))
		DebugLog.line("[layers] duplicated shape seed=%d -> layer %d" % [seed_id, f.layer])
	_ctx.end_change()
	_select_pasted(pasted)
	_refresh_layers()


## Layers panel per-shape "Delete" (right-click a single shape row): deletes just that row's own
## shape (TopologyOps.delete_shape -- same shape_component unit "Duplicate" above uses, cascading
## into its own Border if any), regardless of what's currently selected on canvas. NOT
## connected_component -- a touching-but-separate shape (sharing just a vertex, or even a whole
## boundary edge with a neighboring face) must not get swept in or corrupted.
func _on_layer_shape_delete(seed_id: int) -> void:
	_on_shapes_delete([seed_id])


## The Layers-panel multi-select twin: a Shape Component with live instances is refused (row flash)
## and the rest deleted as ONE undo step.
func _on_shapes_delete(seed_ids: Array[int]) -> void:
	var doomed: Array[int] = []
	for seed_id in seed_ids:
		if not ShapeComponentOps.find_shape_instances(_doc, seed_id).is_empty():
			_layers.flash_shape_warning(seed_id, "Delete or detach its instances first")
			continue
		var comp := TopologyOps.shape_component(_doc, seed_id)
		if not ((comp["edges"] as Array).is_empty() and (comp["faces"] as Array).is_empty()):
			doomed.append(seed_id)
	if doomed.is_empty():
		return
	_ctx.begin_change()
	var gone: Array[Dictionary] = []
	for seed_id in doomed:
		if _doc.faces.has(seed_id):  # not already taken by an earlier unit's cascade
			gone.append(TopologyOps.delete_shape(_doc, seed_id))
	_ctx.end_change()
	for result in gone:
		for fid in (result["faces"] as Array):
			_selection.remove(SelectionModel.Kind.FACE, int(fid))
		for eid in (result["edges"] as Array):
			_selection.remove(SelectionModel.Kind.EDGE, int(eid))
		for vid in (result["vertices"] as Array):
			if not _doc.vertices.has(int(vid)):
				_selection.remove(SelectionModel.Kind.VERTEX, int(vid))
	_refresh_layers()
	for seed_id in doomed:
		DebugLog.line("[layers] deleted shape seed=%d" % seed_id)


func _on_line_delete_requested(line_id: int) -> void:
	_on_lines_delete([line_id])


## One undo step for every Line of `line_ids` (the Layers panel's Line multi-select menu).
func _on_lines_delete(line_ids: Array[int]) -> void:
	var doomed: Array[Dictionary] = []
	for line_id in line_ids:
		var l := _doc.lines.get_line(line_id)
		if l != null:
			doomed.append({"id": line_id, "chain": l.chain.duplicate(), "edges": TopologyOps.line_edge_ids(_doc, line_id)})
	if doomed.is_empty():
		return
	_ctx.begin_change()
	for d in doomed:
		TopologyOps.delete_line(_doc, int(d["id"]))
	_ctx.end_change()
	for d in doomed:
		_selection.remove(SelectionModel.Kind.LINE, int(d["id"]))
		for eid in (d["edges"] as Array):
			_selection.remove(SelectionModel.Kind.EDGE, int(eid))
		for vid in (d["chain"] as PackedInt32Array):
			if not _doc.vertices.has(int(vid)):
				_selection.remove(SelectionModel.Kind.VERTEX, int(vid))
		DebugLog.line("[layers] deleted line=%d" % int(d["id"]))
	_refresh_layers()


## Close Path (.claude/docs/LINES.md) -- selects the resulting face afterward, same "select the
## result" pattern _on_shape_created uses. TopologyOps.close_line's own candidate check already
## guards the menu item's enabled state; re-checked here since a menu can go stale between opening
## and clicking (e.g. an undo in between).
func _on_line_close_requested(line_id: int) -> void:
	var l := _doc.lines.get_line(line_id)
	if l == null or not TopologyOps.close_line_candidate(_doc, line_id):
		return
	var layer_id := l.layer
	_ctx.begin_change()
	var fid := TopologyOps.close_line(_doc, line_id)
	_ctx.end_change()
	if fid != -1:
		_pick_panel_row_whole(layer_id, {"seed_id": fid}, true)
	_canvas.queue_redraw()
	DebugLog.line("[line] closed line=%d -> face=%d" % [line_id, fid])


## The Layers-panel multi-select Add: every layer from its own recipe, ONE undo step.
func _on_layers_border_add_requested(ids: Array[int]) -> void:
	_apply_layer_borders(ids, null, "layer border")


## "Paste Border Style" in a multi-layer menu -- the clipboard's recipe becomes each layer's and its border is
## generated (added, or regenerated: a hand-edited border is replaced, as by Update), ONE undo step.
func _on_layers_border_paste_requested(ids: Array[int]) -> void:
	if _border_style_clip == null:
		return
	_apply_layer_borders(ids, _border_style_clip, "layer border style")


## Plans every layer of `ids` with `recipe` (null = each layer's own) first, then applies the plannable ones as
## ONE undo step and selects every new border shape. A refused layer is skipped and named in the status line --
## the app's one transient-message channel; the row flash alone went unseen -- as well as flashed and logged.
func _apply_layer_borders(ids: Array[int], recipe: LayerBorderRecipe, what: String) -> void:
	if _lb_session.is_open() and ids.has(_lb_session.layer_id):
		_close_layer_border_panel()  # its draft is about to be replaced under it
	var plans: Dictionary[int, Dictionary] = {}
	var refusals: Array[String] = []
	for layer_id in ids:
		var p := LayerBorder.plan(_doc, layer_id, recipe)
		var why: String = p["refusal"]
		if why.is_empty():
			plans[layer_id] = p
		else:
			refusals.append(why)
			_layers.flash_layer_warning(layer_id, why)
			DebugLog.line("[layers] layer border L%d refused: %s" % [layer_id, why])
	var skipped := "; ".join(refusals)
	if plans.is_empty():
		_status.set_action_result("Layer Border: " + skipped if not skipped.is_empty() else "Layer Border: nothing to do")
		return
	_ctx.begin_change()
	for layer_id in plans:
		LayerBorder.apply(_doc, layer_id, plans[layer_id])
	_ctx.end_change()
	var vs := PackedInt32Array()
	var es := PackedInt32Array()
	var fs := PackedInt32Array()
	for layer_id in plans:
		for primary in LayerBorder.primaries_of(_doc, layer_id):
			var comp := TopologyOps.shape_component(_doc, primary)
			vs.append_array(PackedInt32Array(comp["vertices"]))
			es.append_array(PackedInt32Array(comp["edges"]))
			fs.append_array(PackedInt32Array(comp["faces"]))
	_selection.select_sets(vs, es, fs, PackedInt32Array())
	_refresh_layers()
	DebugLog.line("[layers] %s x%d: L%s" % [what, plans.size(), str(plans.keys())])
	var where := "'%s'" % _layer_name(plans.keys()[0]) if plans.size() == 1 else "%d layers" % plans.size()
	var done := "Layer Border: %s %s" % ["style pasted onto" if recipe != null else "added to", where]
	_status.set_action_result(done if skipped.is_empty() else "%s; %s" % [done, skipped])


func _layer_name(layer_id: int) -> String:
	var l := _doc.layers.get_layer(layer_id)
	return l.name if l != null else "layer %d" % layer_id


## Layers panel "Update Border" (right-click the border shape's own row) -- regenerates the layer's
## border from its recipe, discarding whatever the user hand-edited on it.
func _on_layer_border_update_requested(seed_id: int) -> void:
	var f := _doc.faces.get_face(seed_id)
	if f == null:
		return
	_rebuild_layer_border(f.layer, null, seed_id)


## Layers panel "Simplify" (right-click the border shape's own row) -- selects the whole border
## compound in Shape mode (the row's "Select Shape") and opens the toolbar's Simplify panel on it, so
## the strength slider previews live before Apply. A Layer Border is an ordinary shape, hence
## eligible -- see .claude/docs/SIMPLIFY.md.
func _on_layer_border_simplify_requested(seed_id: int) -> void:
	if _doc == null or _doc.is_svg() or _doc.faces.get_face(seed_id) == null:
		return
	_on_layer_shape_select_kind(seed_id, LayersPanel.SELECT_ALL)
	_open_simplify()


## The one mint path behind Add/Update/Apply. Plans BEFORE begin_change(), which snapshots
## unconditionally -- a refused or empty plan flashes its reason on the row and pushes no dead undo
## step (Subtract's Apply discipline, CLAUDE.md "Every persisted document mutation is an undo step").
## `recipe` null regenerates from the layer's own recipe, otherwise from that draft (and records it on
## the layer); `ready_plan` is that plan already made (the settings panel's cached one), which spares a
## second plan of a big layer; `flash_seed` != -1 flashes that shape row instead of the layer row. The new
## border shapes -- one per separate piece of each ring's silhouette -- come up selected, the Hull's
## "select the result" pattern (a lone one through its row, as a click would).
func _rebuild_layer_border(layer_id: int, recipe: LayerBorderRecipe, flash_seed: int, ready_plan: Dictionary = {}) -> void:
	var p := ready_plan if not ready_plan.is_empty() else LayerBorder.plan(_doc, layer_id, recipe)
	var why: String = p["refusal"]
	if not why.is_empty():
		if flash_seed != -1:
			_layers.flash_shape_warning(flash_seed, why)
		else:
			_layers.flash_layer_warning(layer_id, why)
		_status.set_action_result("Layer Border: " + why)
		DebugLog.line("[layers] layer border L%d refused: %s" % [layer_id, why])
		return
	var had := LayerBorder.has_border(_doc, layer_id)
	_ctx.begin_change()
	LayerBorder.apply(_doc, layer_id, p)
	_ctx.end_change()
	var primaries := LayerBorder.primaries_of(_doc, layer_id)
	var rcp: LayerBorderRecipe = p["recipe"]
	var widths: Array[String] = []
	for ring in rcp.rings:
		widths.append(DebugLog.num(ring.width_px))
	DebugLog.line("[layers] layer border L%d: %d shape(s), %d outline(s), rings=%spx" % [layer_id, primaries.size(),
		(p["regions"] as Array).size(), "+".join(widths)])
	_status.set_action_result("Layer Border: %s '%s' (%s, %d shape%s)" % ["updated" if had else "added to",
		_layer_name(layer_id), rcp.summary(), primaries.size(), "" if primaries.size() == 1 else "s"])
	if primaries.size() == 1:
		_pick_panel_row_whole(layer_id, {"seed_id": primaries[0]}, true)
	elif primaries.size() > 1:
		var vs := PackedInt32Array()
		var es := PackedInt32Array()
		var fs := PackedInt32Array()
		for primary in primaries:
			var comp := TopologyOps.shape_component(_doc, primary)
			vs.append_array(PackedInt32Array(comp["vertices"]))
			es.append_array(PackedInt32Array(comp["edges"]))
			fs.append_array(PackedInt32Array(comp["faces"]))
		_selection.select_sets(vs, es, fs, PackedInt32Array())
	_refresh_layers()


## "Remove Layer Border" -- deletes every ring's shapes of the layer in ONE undo step; the recipe stays on the
## layer (adding the border again comes back with it). Nothing to remove costs no undo step.
func _on_layer_border_remove_requested(layer_id: int) -> void:
	if _doc == null or _doc.is_svg() or not LayerBorder.has_border(_doc, layer_id):
		return
	if _lb_session.is_open() and _lb_session.layer_id == layer_id:
		_close_layer_border_panel()
	_ctx.begin_change()
	var removed := LayerBorder.remove(_doc, layer_id)
	_ctx.end_change()
	for fid in _selection.of_kind(SelectionModel.Kind.FACE):
		if not _doc.faces.has(fid):
			_selection.remove(SelectionModel.Kind.FACE, fid)
	for eid in _selection.of_kind(SelectionModel.Kind.EDGE):
		if _doc.edges.get_edge(eid) == null:
			_selection.remove(SelectionModel.Kind.EDGE, eid)
	for vid in _selection.of_kind(SelectionModel.Kind.VERTEX):
		if not _doc.vertices.has(vid):
			_selection.remove(SelectionModel.Kind.VERTEX, vid)
	DebugLog.line("[layers] layer border L%d removed: %d shape(s)" % [layer_id, removed])
	_status.set_action_result("Layer Border: removed from '%s'" % _layer_name(layer_id))
	_refresh_layers()


## The panel's "Remove" button: the open layer's border goes (and the panel with it).
func _on_lb_remove() -> void:
	if _lb_session.is_open() and not _lb_session.is_selection():
		_on_layer_border_remove_requested(_lb_session.layer_id)


## The panel's "Copy style": the DRAFT the controls show (not the layer's saved recipe) into the session-only
## clipboard -- never the document, so no undo step and nothing persisted.
func _on_lb_copy_style() -> void:
	if not _lb_session.is_open() or _doc == null:
		return
	_border_style_clip = _lb_panel.recipe()
	_layers.has_border_style_clipboard = true
	if _lb_session.is_selection():
		_lb_panel.set_style_state(false, true)
		DebugLog.line("[lborder] style copied from the selection: %d ring(s)" % _border_style_clip.rings.size())
		_status.set_action_result("Layer Border: style copied from the selection")
		return
	_lb_panel.set_style_state(LayerBorder.has_border(_doc, _lb_session.layer_id), true)
	DebugLog.line("[lborder] style copied L%d: %d ring(s)" % [_lb_session.layer_id, _border_style_clip.rings.size()])
	_status.set_action_result("Layer Border: style copied from '%s'" % _layer_name(_lb_session.layer_id))


## The panel's "Paste style": the clipboard's recipe loaded into the DRAFT -- an edit like any other, so the
## ghost previews it and the main button commits it (a multi-layer menu's paste commits at once instead).
func _on_lb_paste_style() -> void:
	if not _lb_session.is_open() or _border_style_clip == null:
		return
	_lb_panel.load_recipe(_border_style_clip)
	DebugLog.line("[lborder] style pasted into %s" % ("the selection" if _lb_session.is_selection() else "L%d" % _lb_session.layer_id))


## "Exclude from Layer Border" / "Include in Layer Border" on a plain shape row -- a persisted per-shape flag
## the NEXT Update/Apply honours (the border is generated, never live), so its own undo step but no redraw.
func _on_shape_layer_border_excluded_requested(seed_id: int, value: bool) -> void:
	_on_shapes_layer_border_excluded([seed_id], value)


func _on_shapes_layer_border_excluded(seed_ids: Array[int], value: bool) -> void:
	var changing: Array[int] = []
	for seed_id in seed_ids:
		var f := _doc.faces.get_face(seed_id)
		if f != null and not f.layer_border and f.layer_border_excluded != value:
			changing.append(seed_id)
	if changing.is_empty():
		return  # a no-op costs no undo step
	_ctx.record_change()
	for seed_id in changing:
		_doc.faces.set_layer_border_excluded(seed_id, value)
		DebugLog.line("[layers] layer_border_excluded seed=%d -> %s" % [seed_id, value])
	_mark_dirty()
	_refresh_layers()
	if _lb_panel != null and _lb_panel.visible:
		_queue_lb_replan()


# --- Layer Border settings panel (.claude/docs/LAYER_BORDERS.md "The settings panel") ----------------------

## The Layer Border key (`ShortcutActions.LAYER_BORDER`, default 0): opens the Outline section on the Layer scope for the
## active layer; with the section open on another scope it flips to this one; with it open on this one it closes the
## section (and the page with it).
func _on_layer_border_shortcut() -> void:
	if _doc == null or _doc.is_svg():
		return
	if _outline_panel.visible and _outline_scope == OutlinePanel.Scope.LAYER:
		_on_outline_close_requested()
		return
	_show_outline_on_layer(_active_layer)


## Opens the settings panel on `layer_id`'s recipe: from the Outline section's Layer block ("Settings..."). The panel
## edits a DRAFT; nothing touches the
## document until Apply. `layer_id` becomes the active layer first, so the panel, the status bar and the Layers
## highlight always agree on one layer (an already-open panel follows it, see
## `_follow_active_layer_in_border_panel`). An instance layer or an empty one still opens it: the panel says
## why there is nothing to wrap.
func _open_layer_border_panel(layer_id: int) -> void:
	if _doc == null or _doc.is_svg() or _doc.layers.get_layer(layer_id) == null:
		return
	if _active_layer != layer_id:
		_set_active_layer(layer_id)
		_deferred_refresh_layers()  # a badge click arrives mid-press on a row: never free the rows under it
	if _lb_panel.visible and _lb_session.layer_id == layer_id and not _lb_session.is_selection():
		return  # already showing it (the follow hook just retargeted, or it never moved)
	_close_op_pages(_lb_panel)
	_show_layer_border_panel(layer_id, "open")


## `_set_active_layer`'s tail: an open panel is an inspector of "the layer I am working on", so it follows the
## active layer to another one. An unapplied draft is dropped, like Cancel.
func _follow_active_layer_in_border_panel() -> void:
	if _lb_panel == null or not _lb_panel.visible or not _lb_session.is_open() or _doc == null:
		return
	if _lb_session.is_selection():
		return  # a selection's page is frozen on its shapes
	if _lb_session.layer_id != _active_layer and _doc.layers.has(_active_layer):
		_show_layer_border_panel(_active_layer, "retarget")


## Seeds the panel and the session from `layer_id`'s recipe and plans the draft -- a fresh open and a retarget
## share it. `verb` ("open" / "retarget") is the log line's.
func _show_layer_border_panel(layer_id: int, verb: String) -> void:
	var l := _doc.layers.get_layer(layer_id)
	var previous := _lb_session.layer_id
	_lb_color_ring = -1  # BEFORE the hide: a ring-colour popup still open belongs to the layer being left
	if _lb_color_popup != null:
		_lb_color_popup.hide()
	_lb_session.open(layer_id, l.border)
	_lb_panel.visible = true
	var bordered := LayerBorder.has_border(_doc, layer_id)
	_lb_panel.open(l.name, l.border, not bordered, LayerBorderContent.excluded_shapes(_doc, layer_id, l.border).size(),
		_border_style_clip != null)
	if verb == "retarget":
		DebugLog.line("[lborder] retarget L%d -> L%d" % [previous, layer_id])
	else:
		DebugLog.line("[lborder] open L%d rings=%d border=%s" % [layer_id, l.border.rings.size(), bordered])
	_refresh_lb_preview(false)


func _close_layer_border_panel() -> void:
	if _lb_panel == null:
		return
	if _lb_panel.visible:
		_canvas.clear_shape_ghost()
	_lb_color_ring = -1  # BEFORE the hide: the popup commits on a PENDING one
	if _lb_color_popup != null:
		_lb_color_popup.hide()
	_lb_panel.visible = false
	_lb_session.close()
	_lb_replan_queued = false
	_queue_outline_layer_sync()  # the block's Add / Update tooltip and hint read the document, not the page


func _on_lb_cancel() -> void:
	_close_layer_border_panel()
	DebugLog.line("[lborder] cancel")


func _on_lb_panel_changed() -> void:
	_refresh_lb_preview(false)


func _on_lb_preview_requested() -> void:
	_refresh_lb_preview(true)


## Coalesced re-plan after a document change under the open panel (a burst of edits is one plan), the
## `_queue_fit_replan` idiom. Also drops the panel when its layer is gone.
func _queue_lb_replan() -> void:
	if _lb_panel == null or not _lb_panel.visible or _lb_replan_queued:
		return
	_lb_replan_queued = true
	call_deferred("_flush_lb_replan")


func _flush_lb_replan() -> void:
	_lb_replan_queued = false
	if _lb_panel == null or not _lb_panel.visible or _doc == null:
		return
	if _lb_session.is_selection():
		if not _prune_selection_source():
			_close_layer_border_panel()
			return
		_lb_session.invalidate()
		_refresh_lb_preview(false)
		return
	var l := _doc.layers.get_layer(_lb_session.layer_id)
	if l == null:
		_close_layer_border_panel()
		return
	_lb_session.invalidate()
	_lb_panel.set_excluded_count(LayerBorderContent.excluded_shapes(_doc, l.id, _lb_session.draft).size())
	_refresh_lb_preview(false)


## Drops what no longer exists from the frozen selection of an open selection page (a shape deleted, hidden or re-minted
## under it) and re-ranks the rest. False when nothing is left.
func _prune_selection_source() -> bool:
	var src := _lb_session.source
	var faces: Array[int] = []
	for fid in src.face_ids:
		if _doc.faces.has(fid):
			faces.append(fid)
	var lines: Array[int] = []
	for lid in src.line_ids:
		if _doc.lines.has(lid):
			lines.append(lid)
	var fresh := OutlineSource.of_faces(_doc, faces, lines)
	if fresh.face_ids.is_empty() and fresh.line_ids.is_empty():
		return false
	_lb_session.source = fresh
	_lb_session.layer_id = fresh.host_layer(_doc)
	return true


## What the main button will do to the layer's border for the current draft.
func _lb_apply_mode(adds: bool) -> int:
	if adds:
		return LayerBorderPanel.ApplyMode.ADD
	if _lb_session.unchanged(_doc):
		return LayerBorderPanel.ApplyMode.UPDATE
	if _lb_session.paint_only(_doc):
		return LayerBorderPanel.ApplyMode.RECOLOR
	return LayerBorderPanel.ApplyMode.APPLY


## A refusal in the panel's report line. Nothing to wrap yet (an empty layer, every shape excluded) is NEUTRAL
## guidance -- what a border wraps and where the art is -- not an error; anything else (an instance layer,
## every piece under the minimum size) is the refusal itself in warning colour.
func _show_lb_refusal(id: int, draft: LayerBorderRecipe, why: String) -> void:
	var hint := LayerBorderText.empty_hint(_doc, id, draft)
	if hint.is_empty():
		_lb_panel.set_report(why, true)
	else:
		_lb_panel.set_report(hint)


## Re-plans the DRAFT and re-arms the ghost -- `LayerBorder.plan` is PURE, no document mutation, no history
## entry. Unasked (`force` false) only while `LayerBorderSession.auto_ok` says the layer is small and the
## last plan was fast; otherwise the ghost is dropped and the panel offers its Preview button (a huge imported
## layer's plan is minutes: it must never be a tick's side effect). Apply plans anyway, a deliberate wait. A
## layer with nothing to wrap never plans at all: no ghost, the button disabled, the reason in the report.
func _refresh_lb_preview(force: bool) -> void:
	if not _lb_session.is_open() or _doc == null or _lb_panel == null or not _lb_panel.visible:
		return
	var id := _lb_session.layer_id
	_lb_session.set_draft(_lb_panel.recipe())
	var draft := _lb_session.draft
	var selection := _lb_session.is_selection()
	var adds := selection or not LayerBorder.has_border(_doc, id)
	var mode := LayerBorderPanel.ApplyMode.CREATE if selection else _lb_apply_mode(adds)
	_lb_panel.set_style_state(not adds, _border_style_clip != null)
	var source := _lb_session.current_source()
	_lb_panel.set_scope(LayerBorderText.scope_line(source.scope(_doc, draft)))
	var cheap_why := source.refusal(_doc, draft)
	if not cheap_why.is_empty():
		_canvas.clear_shape_ghost()
		_lb_panel.set_preview_manual(false)
		_lb_panel.set_apply_mode(mode, false)
		if selection:
			_lb_panel.set_report(cheap_why, true)
		else:
			_show_lb_refusal(id, draft, cheap_why)
		DebugLog.verbose_line("[lborder] preview L%d refused: %s" % [id, cheap_why])
		return
	_lb_panel.set_apply_mode(mode, true)
	if not force and not _lb_session.auto_ok(_doc):
		_canvas.clear_shape_ghost()
		_lb_panel.set_preview_manual(true)
		_lb_panel.set_report("Not previewed: the art is big or the last plan was slow. Preview plans it (it may "
			+ "take a while); Apply always does.")
		return
	var p := _lb_session.plan(_doc)
	_lb_panel.set_preview_manual(_lb_session.last_ms > LayerBorderSession.PREVIEW_BUDGET_MS)
	var why: String = p["refusal"]
	if not why.is_empty():
		_canvas.clear_shape_ghost()
		_lb_panel.set_apply_mode(mode, false)
		_lb_panel.set_report(why, true)
		DebugLog.verbose_line("[lborder] preview L%d refused: %s" % [id, why])
		return
	_lb_panel.set_report(_lb_report(p, mode))
	var ghost := LayerBorderGhost.build(_doc, id, p)
	var rings: Array[PackedVector2Array] = ghost["rings"]
	var indices: Array[PackedInt32Array] = ghost["indices"]
	if rings.is_empty():
		_canvas.clear_shape_ghost()
	elif selection:
		_canvas.set_outline_selection_ghost(int(p["anchor"]), int(p["host"]), rings, ghost["colors"], indices)
	else:
		_canvas.set_layer_border_ghost(id, rings, ghost["colors"], indices, ghost["hidden"])
	DebugLog.verbose_line("[lborder] preview L%d %d outline(s) %.0fms" % [id, rings.size(), _lb_session.last_ms])


## The panel's one-line report of a plan: its shapes and outlines, how long it took, and what the main button
## (`mode`, a `LayerBorderPanel.ApplyMode`) will do to a border that is already there.
func _lb_report(p: Dictionary, mode: int) -> String:
	var groups: Dictionary[Vector2i, bool] = {}
	for r: Dictionary in (p["regions"] as Array):
		groups[Vector2i(int(r["ring"]), int(r["group"]))] = true
	var shapes := groups.size()
	var outlines := (p["regions"] as Array).size()
	var text := "%d shape%s, %d outline%s, %.0f ms" % [shapes, "" if shapes == 1 else "s", outlines,
		"" if outlines == 1 else "s", _lb_session.last_ms]
	match mode:
		LayerBorderPanel.ApplyMode.ADD:
			return text
		LayerBorderPanel.ApplyMode.UPDATE:
			return text + "\nUpdate regenerates the border from the current art (hand edits to it are lost)"
		LayerBorderPanel.ApplyMode.RECOLOR:
			return text + "\nColours only: hand edits to the border stay"
	return text + "\nApply regenerates the border (hand edits to it are lost)"


## The main button: refuses on the panel first (no undo step, the panel stays), then either recolours (only ring
## colours changed on a bordered layer: a hand-edited border survives) or generates through `_rebuild_layer_border`
## with the plan the preview already made -- Add, Update (the draft is the layer's recipe: regenerate from the
## art) and Apply alike, one undo step each.
func _on_lb_apply() -> void:
	if not _lb_session.is_open() or _doc == null:
		return
	if _lb_session.is_selection():
		_on_lb_apply_selection()
		return
	var id := _lb_session.layer_id
	var l := _doc.layers.get_layer(id)
	if l == null:
		_close_layer_border_panel()
		return
	_lb_session.set_draft(_lb_panel.recipe())
	if _lb_session.paint_only(_doc):
		var draft := _lb_session.draft.duplicate()
		_close_layer_border_panel()
		_ctx.begin_change()
		for k in draft.rings.size():
			if draft.rings[k].color != l.border.rings[k].color:
				LayerBorder.recolor_ring(_doc, id, k, draft.rings[k].color)
		_ctx.end_change()
		DebugLog.line("[lborder] apply L%d: recolored" % id)
		_status.set_action_result("Layer Border: recolored '%s'" % l.name)
		_refresh_layers()
		return
	var p := _lb_session.plan(_doc)
	var why: String = p["refusal"]
	if not why.is_empty():
		_show_lb_refusal(id, _lb_session.draft, why)
		_status.set_action_result("Layer Border: " + why)
		DebugLog.line("[lborder] apply L%d refused: %s" % [id, why])
		return
	var recipe := _lb_session.draft.duplicate()
	_close_layer_border_panel()
	_rebuild_layer_border(id, recipe, -1, p)
	DebugLog.line("[lborder] apply L%d" % id)


## The page's main button on a SELECTION: plan the draft, refuse on the page first (no undo step, the page stays), else
## close the page and mint (`_apply_selection_outline`, one undo step).
func _on_lb_apply_selection() -> void:
	_lb_session.set_draft(_lb_panel.recipe())
	var p := _lb_session.plan(_doc)
	var why: String = p["refusal"]
	if not why.is_empty():
		_lb_panel.set_report(why, true)
		_status.set_action_result("Outline Selection: " + why)
		DebugLog.line("[lborder] silhouette refused: %s" % why)
		return
	var recipe := _lb_session.draft.duplicate()
	_close_layer_border_panel()
	_apply_selection_outline(p, recipe)


## "Include all": every excluded shape of the layer family back in, ONE undo step.
func _on_lb_clear_exclusions() -> void:
	if not _lb_session.is_open() or _doc == null or _lb_session.is_selection():
		return
	var l := _doc.layers.get_layer(_lb_session.layer_id)
	if l == null:
		return
	_on_shapes_layer_border_excluded(LayerBorderContent.excluded_shapes(_doc, l.id, _lb_session.draft), false)


## A ring's swatch was pressed: the colour popup edits that ring of the DRAFT (live: every tick re-previews),
## and a cancel puts the colour back.
func _on_lb_ring_color_pressed(ring: int, at: Vector2) -> void:
	if not _lb_session.is_open():
		return
	var draft := _lb_panel.recipe()
	if ring < 0 or ring >= draft.rings.size():
		return
	_lb_color_ring = ring
	_lb_color_orig = draft.rings[ring].color
	_lb_color_popup.edit(_lb_color_orig, at)


func _on_lb_ring_color_previewed(c: Color) -> void:
	if _lb_color_ring != -1:
		_lb_panel.set_ring_color(_lb_color_ring, c)


## The -1 guard is load-bearing: the popup commits on a PENDING hide, and `_close_layer_border_panel` disarms
## this handler by clearing the ring before hiding it.
func _on_lb_ring_color_committed(c: Color) -> void:
	var ring := _lb_color_ring
	_lb_color_ring = -1
	if ring != -1:
		_lb_panel.set_ring_color(ring, c)


func _on_lb_ring_color_cancelled() -> void:
	if _lb_color_ring == -1:
		return
	_lb_panel.set_ring_color(_lb_color_ring, _lb_color_orig)
	_lb_color_ring = -1


## Layers panel "Border Color…" -- live-previews on every outline of the picked row's RING of the layer's
## border, commits as ONE undo step (the rewind idiom, RecolorSession.commit). Recolouring touches paint
## only, so hand-edited GEOMETRY survives it -- only Update/Apply regenerate.
func _on_layer_border_color_requested(seed_id: int, at: Vector2) -> void:
	var f := _doc.faces.get_face(seed_id)
	var l: LayerData = _doc.layers.get_layer(f.layer) if f != null else null
	if l == null:
		return
	var ring := clampi(LayerBorder.ring_of(_doc, f), 0, l.border.rings.size() - 1)
	_border_color_layer_id = f.layer
	_border_color_ring = ring
	_border_color_orig.clear()
	for fid in LayerBorder.border_faces(_doc, f.layer, ring):
		var bf := _doc.faces.get_face(fid)
		_border_color_orig[fid] = {"fill": bf.fill, "gradient": bf.gradient}
	_border_color_popup.edit(l.border.rings[ring].color, at)


func _on_layer_border_color_previewed(c: Color) -> void:
	if _border_color_layer_id == -1:
		return
	LayerBorder.set_ring_fills(_doc, _border_color_layer_id, _border_color_ring, c)
	_doc.emit_changed()  # canvas redraw only; no history, no dirty flag


## Same -1 guard as the width popup's (ColorEditPopup also commits on a PENDING hide). Rewinds the
## preview first so begin_change() snapshots the genuine pre-popup paint, then applies once.
func _on_layer_border_color_committed(c: Color) -> void:
	var id := _border_color_layer_id
	_border_color_layer_id = -1
	if id == -1:
		return
	var unchanged := true
	for fid in _border_color_orig:
		var o: Dictionary = _border_color_orig[fid]
		if o["gradient"] != null or (o["fill"] as Color) != c:
			unchanged = false
	_restore_layer_border_paint()
	var l := _doc.layers.get_layer(id)
	var ring := _border_color_ring
	if l == null or ring >= l.border.rings.size() or (unchanged and l.border.rings[ring].color == c):
		_doc.emit_changed()
		return  # a no-op costs no undo step
	_ctx.begin_change()
	LayerBorder.recolor_ring(_doc, id, ring, c)
	_ctx.end_change()
	DebugLog.line("[layers] layer border L%d ring %d recolored %s" % [id, ring, c.to_html(true)])


func _on_layer_border_color_cancelled() -> void:
	if _border_color_layer_id == -1:
		return
	_border_color_layer_id = -1
	_restore_layer_border_paint()
	_doc.emit_changed()


## Puts back every border face's paint exactly as the colour popup found it -- fill AND gradient,
## written straight onto the face: FaceStore.set_fill drops a gradient, which a hand-painted border
## may carry.
func _restore_layer_border_paint() -> void:
	for fid in _border_color_orig:
		var bf := _doc.faces.get_face(fid)
		if bf == null:
			continue
		var o: Dictionary = _border_color_orig[fid]
		bf.fill = o["fill"]
		bf.gradient = o["gradient"]
	_border_color_orig.clear()


## Layers panel "Mark as Tint Target"/"Remove Tint Target". Inert metadata with no on-canvas visual
## effect (hence no _doc.emit_changed()), consumed only by Atlas Export's color-variant bake -- but
## it IS persisted, so it is still its own undo step. See .claude/docs/CREATURE_COLOR_VARIANTS.md.
func _on_shape_tint_target_requested(seed_id: int, value: bool) -> void:
	_on_shapes_tint_target([seed_id], value)


func _on_shapes_tint_target(seed_ids: Array[int], value: bool) -> void:
	var changing: Array[int] = []
	for seed_id in seed_ids:
		var f := _doc.faces.get_face(seed_id)
		if f != null and f.tint_target != value:
			changing.append(seed_id)
	if changing.is_empty():
		return  # a no-op costs no undo step
	_ctx.record_change()
	for seed_id in changing:
		_doc.faces.set_tint_target(seed_id, value)
		DebugLog.line("[layers] tint_target seed=%d -> %s" % [seed_id, value])
	_mark_dirty()
	_refresh_layers()


## Layers panel shape-row side-tag menu -- see FaceData.side/side_v/side_r. `axis` is "h"/"v"/"r".
## Rejected (no-op, row flashes a warning) if the shape uses the parent-name pattern (own
## use_parent_name or its layer's force_children_names) and the candidate tags would collide with
## a sibling already using the pattern -- see TopologyOps.shape_uses_parent_name/
## parent_name_conflict.
func _on_shape_side_requested(seed_id: int, axis: String, side: String) -> void:
	var f := _doc.faces.get_face(seed_id)
	if f == null:
		return
	var side_h := f.side
	var side_v := f.side_v
	var side_r := f.side_r
	match axis:
		"h": side_h = side
		"v": side_v = side
		"r": side_r = side
	var layer := _doc.layers.get_layer(f.layer)
	var will_use_pattern := f.use_parent_name or (layer != null and layer.force_children_names)
	if will_use_pattern and TopologyOps.parent_name_conflict(_doc, f.layer, seed_id, side_h, side_v, side_r) != -1:
		DebugLog.line("[layers] side seed=%d axis=%s -> '%s' REJECTED -- would collide with a sibling's auto-name" % [seed_id, axis, side])
		_layers.flash_shape_warning(seed_id, "Would match another shape's auto-name here")
		return
	var current := ""
	match axis:
		"h": current = f.side
		"v": current = f.side_v
		"r": current = f.side_r
	if current == side:
		return  # a no-op costs no undo step
	_ctx.record_change()  # after the reject above -- a refused edit mutates nothing, so it pushes nothing
	match axis:
		"h": _doc.faces.set_side(seed_id, side)
		"v": _doc.faces.set_side_v(seed_id, side)
		"r": _doc.faces.set_side_r(seed_id, side)
	_mark_dirty()
	_refresh_layers()
	DebugLog.line("[layers] side seed=%d axis=%s -> '%s'" % [seed_id, axis, side])


## Layers panel shape-row "Use Parent Name" -- see FaceData.use_parent_name/
## TopologyOps.shape_uses_parent_name. Rejected (no-op, row flashes a warning) if turning it on
## would collide with a sibling already using the pattern.
func _on_shape_use_parent_name_requested(seed_id: int, value: bool) -> void:
	var f := _doc.faces.get_face(seed_id)
	if f == null:
		return
	if value and TopologyOps.parent_name_conflict(_doc, f.layer, seed_id, f.side, f.side_v, f.side_r) != -1:
		DebugLog.line("[layers] use_parent_name seed=%d REJECTED -- would collide with a sibling" % seed_id)
		_layers.flash_shape_warning(seed_id, "Would match another shape's auto-name here")
		return
	if f.use_parent_name == value:
		return  # a no-op costs no undo step
	_ctx.record_change()  # after the reject above -- a refused edit mutates nothing, so it pushes nothing
	_doc.faces.set_use_parent_name(seed_id, value)
	_mark_dirty()
	_refresh_layers()


## Layers panel layer-row "Auto-name Children" -- see LayerData.force_children_names/
## TopologyOps.shape_uses_parent_name. Rejected (no-op, row flashes a warning) if 2+ of this
## layer's own tagged shape children already share the same tags (they'd compose to the same name
## the instant every one of them starts using the pattern at once).
func _on_force_children_names_requested(id: int, value: bool) -> void:
	if value and TopologyOps.layer_force_children_names_conflicts(_doc, id):
		DebugLog.line("[layers] force_children_names l%d REJECTED -- sibling shapes share the same tags" % id)
		_layers.flash_layer_warning(id, "Two or more shapes here already share the same tags")
		return
	if _doc.layers.get_force_children_names(id) == value:
		return  # a no-op costs no undo step
	_ctx.record_change()  # after the reject above -- a refused edit mutates nothing, so it pushes nothing
	_doc.layers.set_force_children_names(id, value)
	_mark_dirty()
	_refresh_layers()


## Layers panel "Copy Painting" -- stashes fill/gradient(cloned)/pattern_recipe from this face into
## `_painting_clipboard`, a session-only field (never persisted, never part of the document). Not a
## mutation, so no _ctx.begin_change()/_mark_dirty() -- just pushes the "something's copied" flag
## down to the panel so it can enable "Paste Painting" next time its context menu builds.
func _on_shape_copy_painting_requested(seed_id: int) -> void:
	var f := _doc.faces.get_face(seed_id)
	if f == null:
		return
	_painting_clipboard = {
		"fill": f.fill,
		"gradient": f.gradient.clone() if f.gradient != null else null,
		"pattern_recipe": f.pattern_recipe,
	}
	_layers.has_painting_clipboard = true
	DebugLog.line("[layers] copied painting from seed=%d" % seed_id)


## Layers panel "Paste Painting" -- applies the fill/gradient/pattern_recipe stashed by
## _on_shape_copy_painting_requested onto this face. Unlike side/tint_target above, this is a real
## visual mutation, so it goes through _ctx.begin_change()/end_change() like PaintApply's
## apply_flat/apply_gradient, making it a normal undoable history entry.
func _on_shape_paste_painting_requested(seed_id: int) -> void:
	_on_shapes_paste_painting([seed_id])


func _on_shapes_paste_painting(seed_ids: Array[int]) -> void:
	var targets: Array[int] = []
	for seed_id in seed_ids:
		if _doc.faces.has(seed_id):
			targets.append(seed_id)
	if _painting_clipboard.is_empty() or targets.is_empty():
		return
	_ctx.begin_change()
	var g: FaceGradient = _painting_clipboard["gradient"]
	for seed_id in targets:
		if g != null:
			_doc.faces.set_gradient(seed_id, g.clone())
		else:
			_doc.faces.set_fill(seed_id, _painting_clipboard["fill"])
		_doc.faces.set_pattern(seed_id, _painting_clipboard["pattern_recipe"])
		DebugLog.line("[layers] pasted painting onto seed=%d" % seed_id)
	_ctx.end_change()
	_refresh_layers()


## Layers panel "Make Component"/"Remove Component" -- see ComponentOps.set_component_master /
## .claude/docs/COMPONENTS.md.
## The snapshot is taken up front but pushed only once set_component_master reports it actually
## mutated -- it refuses (false, without touching anything) when the layer can't become a component
## or still has live instances, and an unconditional push would leave a dead undo step behind a
## refusal. Same idiom as _on_layer_arrange_menu_action.
func _on_component_master_requested(id: int, value: bool) -> void:
	var snapshot := _ctx.make_entry()
	if not ComponentOps.set_component_master(_doc, id, value):
		return
	_history.push(snapshot)
	_mark_dirty()
	_refresh_layers()
	DebugLog.line("[components] component_master l%d -> %s" % [id, value])


## Layers panel "Add Instance" on a component-master row -- see ComponentOps.add_instance.
func _on_add_instance_requested(id: int) -> void:
	_ctx.begin_change()
	var new_id := ComponentOps.add_instance(_doc, id)
	_ctx.end_change()
	if new_id != -1:
		_set_active_layer(new_id)
		DebugLog.line("[components] added instance l%d of master l%d" % [new_id, id])
	_refresh_layers()


## Layers panel "Swap Horizontally" on an instance root row -- immediate one-click toggle of
## ComponentOps.set_instance_flip, no popup/preview state (position now moves via ordinary canvas
## drag/nudge, see EditTool._move_layer_instances / editor_shell._nudge).
func _on_instance_swap_horizontal_requested(id: int) -> void:
	var l := _doc.layers.get_layer(id)
	if l == null or l.instance_of == -1:
		return
	_ctx.begin_change()
	ComponentOps.set_instance_flip(_doc, id, not l.instance_flip_h)
	_ctx.end_change()
	_refresh_layers()


## Layers panel shape-row "Swap Horizontally" -- same immediate one-click idiom as
## _on_instance_swap_horizontal_requested above, for a Shape Instance.
func _on_shape_instance_swap_horizontal_requested(seed_id: int) -> void:
	var f := _doc.faces.get_face(seed_id)
	if f == null or f.instance_of == -1:
		return
	_ctx.begin_change()
	ShapeComponentOps.set_shape_instance_flip(_doc, seed_id, not f.instance_flip_h)
	_ctx.end_change()
	_refresh_layers()


## Layers panel "Allow Color Overrides"/"Lock Colors" on an instance root row -- see
## ComponentOps.set_instance_unlocked (locking discards any color overrides, reverting to the
## master's own colors on the next resync).
func _on_instance_unlocked_requested(id: int, value: bool) -> void:
	_ctx.begin_change()
	ComponentOps.set_instance_unlocked(_doc, id, value)
	_ctx.end_change()
	_refresh_layers()
	DebugLog.line("[components] instance_unlocked l%d -> %s" % [id, value])


## Layers panel "Detach from Component" on an instance root row -- see ComponentOps.detach_instance.
func _on_detach_instance_requested(id: int) -> void:
	_ctx.begin_change()
	ComponentOps.detach_instance(_doc, id)
	_ctx.end_change()
	_refresh_layers()
	DebugLog.line("[components] detached instance l%d" % id)


## Layers panel shape-row "Make Component"/"Remove Component" -- see
## ShapeComponentOps.set_shape_component_master / .claude/docs/COMPONENTS.md's "Shape
## Components" section.
## Snapshot up front, pushed only if the op reports it mutated -- see _on_component_master_requested.
func _on_shape_component_master_requested(seed_id: int, value: bool) -> void:
	var snapshot := _ctx.make_entry()
	if not ShapeComponentOps.set_shape_component_master(_doc, seed_id, value):
		return
	_history.push(snapshot)
	_mark_dirty()
	_refresh_layers()
	DebugLog.line("[components] shape_component_master seed=%d -> %s" % [seed_id, value])


## Layers panel shape-row "Add Instance" on a Shape Component row -- see
## ShapeComponentOps.add_shape_instance. Always lands on the master's own layer.
func _on_add_shape_instance_requested(seed_id: int) -> void:
	_ctx.begin_change()
	var new_id := ShapeComponentOps.add_shape_instance(_doc, seed_id)
	_ctx.end_change()
	if new_id != -1:
		DebugLog.line("[components] added shape instance seed=%d of master seed=%d" % [new_id, seed_id])
	_refresh_layers()


## Layers panel shape-row "Allow Color Overrides"/"Lock Colors" -- see
## ShapeComponentOps.set_shape_instance_unlocked (locking discards any color overrides,
## reverting to the master's own colors on the next resync).
func _on_shape_instance_unlocked_requested(seed_id: int, value: bool) -> void:
	_ctx.begin_change()
	ShapeComponentOps.set_shape_instance_unlocked(_doc, seed_id, value)
	_ctx.end_change()
	_refresh_layers()
	DebugLog.line("[components] shape_instance_unlocked seed=%d -> %s" % [seed_id, value])


## Layers panel shape-row "Detach from Component" -- see ShapeComponentOps.detach_shape_instance.
func _on_detach_shape_instance_requested(seed_id: int) -> void:
	_ctx.begin_change()
	ShapeComponentOps.detach_shape_instance(_doc, seed_id)
	_ctx.end_change()
	_refresh_layers()
	DebugLog.line("[components] detached shape instance seed=%d" % seed_id)


## ComponentDeleteDialog resolved "Delete Instances Too" -- cascades into every instance of every
## master `_on_layer_delete` was about to remove, then proceeds with the original delete, all as one
## undo step.
func _on_component_delete_cascade() -> void:
	var ids := _pending_delete_layer_ids
	var masters := _pending_delete_masters
	_pending_delete_layer_ids = []
	_pending_delete_masters = []
	if ids.is_empty():
		return
	_ctx.begin_change()
	for m in masters:
		for inst in ComponentOps.find_instances(_doc, m):
			TopologyOps.delete_layer(_doc, inst)
	_delete_layers(ids)
	_ctx.end_change()
	_after_layers_deleted(ids)
	DebugLog.line("[components] cascade-deleted l%s and their instances" % str(ids))


## ComponentDeleteDialog resolved "Detach Instances" -- freezes every instance of every master
## `_on_layer_delete` was about to remove into a plain independent layer first, then proceeds with
## the original delete, all as one undo step.
func _on_component_delete_detach() -> void:
	var ids := _pending_delete_layer_ids
	var masters := _pending_delete_masters
	_pending_delete_layer_ids = []
	_pending_delete_masters = []
	if ids.is_empty():
		return
	_ctx.begin_change()
	for m in masters:
		for inst in ComponentOps.find_instances(_doc, m):
			ComponentOps.detach_instance(_doc, inst)
	_delete_layers(ids)
	_ctx.end_change()
	_after_layers_deleted(ids)
	DebugLog.line("[components] deleted l%s, detached their instances" % str(ids))


func _on_component_delete_cancelled() -> void:
	_pending_delete_layer_ids = []
	_pending_delete_masters = []


## Live drag tick: repaint only. `ReferenceImage.opacity` IS persisted, so the gesture still needs an
## undo entry -- taken once on release by _on_ref_opacity_committed, rewind idiom and all, rather
## than once per tick. `_ref_opacity_orig` latches the pre-drag value on the first tick of a gesture.
func _on_ref_opacity(v: float) -> void:
	if _ref_opacity_orig < 0.0:
		_ref_opacity_orig = _doc.reference.opacity
	_doc.reference.opacity = v
	_doc.emit_changed()


## Drag released (or a click/keyboard jump with no drag at all) -- same rewind-then-push idiom as
## _on_layer_opacity_committed, so a whole slider drag lands as one undo step.
func _on_ref_opacity_committed(v: float) -> void:
	var orig := _ref_opacity_orig if _ref_opacity_orig >= 0.0 else _doc.reference.opacity
	_ref_opacity_orig = -1.0
	if _doc.reference.is_empty():
		return
	_doc.reference.opacity = orig
	if is_equal_approx(v, orig):
		_doc.emit_changed()
		return  # a no-op costs no undo step
	_ctx.record_change()
	_doc.reference.opacity = v
	_doc.emit_changed()
	_mark_dirty()


## Grows/shrinks the reference rect by REFERENCE_SCALE_STEP around its own center (the panel's ++/--
## buttons raise the step to the 10th power for a x10 jump instead), floored at ReferenceTool
## .MIN_SIZE so a shrink can't collapse it to nothing. One undo step per click — same category as
## ReferenceTool's own drag-resize (the opacity slider above needs a drag-release to know where its
## gesture ends; a button press is its own commit, so this one just pushes directly). When the
## panel's link-drawing toggle is on, also scales the whole document's geometry by the same factor
## around the same center (TopologyOps.scale_document_around, rounded to whole grid cells) as one
## combined undo step.
func _on_ref_scale(up: bool, big: bool, scale_drawing: bool) -> void:
	if _doc.reference.is_empty():
		return
	var rect := _doc.reference.rect
	var step := pow(REFERENCE_SCALE_STEP, 10.0) if big else REFERENCE_SCALE_STEP
	var factor := step if up else 1.0 / step
	var new_size := rect.size * factor
	if not up:
		new_size = Vector2(maxf(new_size.x, ReferenceTool.MIN_SIZE), maxf(new_size.y, ReferenceTool.MIN_SIZE))
	var center := rect.position + rect.size * 0.5
	_ctx.begin_change()
	_doc.reference.rect = Rect2(center - new_size * 0.5, new_size)
	if scale_drawing:
		TopologyOps.scale_document_around(_doc, center, factor)
	_ctx.end_change()


## Panel's Move toggle. Pressed on: switches to the Reference tool (if not already active) so a
## canvas drag moves/resizes the image, exactly like it always could -- this button is just a
## discoverable on-ramp into that, not a new capability. Pressed off (re-click): there's no pending
## state to apply (a drag already commits live, see ReferenceTool), so this just leaves the tool
## entirely, mirroring what Esc's "no gesture, no selection" step already does.
func _on_ref_move_toggled(on: bool) -> void:
	if not on:
		_tools.deactivate_all()
		_sync_reference_toggles()
		return
	if _doc.reference.is_empty():
		_reference.set_move_active(false)  # nothing to move -- revert the toggle
		return
	_on_toolbar(ToolBar.Btn.REFERENCE)
	_sync_reference_toggles()


## Panel's Crop toggle. Pressed on: switches to the Reference tool (if not already active) and
## starts its on-canvas crop-selection gesture. Pressed off (re-click): applies whatever selection
## is pending, same as Enter -- ReferenceTool.confirm() owns ctx.begin_change()/end_change() for
## that step directly and is a safe no-op if nothing was actually being cropped.
func _on_ref_crop_toggled(on: bool) -> void:
	if not on:
		_tools.reference_tool().confirm()
		_sync_reference_toggles()
		return
	if _doc.reference.is_empty():
		_reference.set_crop_active(false)  # nothing to crop -- revert the toggle
		return
	_on_toolbar(ToolBar.Btn.REFERENCE)
	_tools.reference_tool().start_crop()
	_sync_reference_toggles()


## Snaps the reference rect's top-left back to (0, 0), keeping its size -- useful after a crop,
## which never re-centers the placement (see ReferenceTool.confirm). Undo-tracked, same category as
## _on_ref_scale/_on_ref_clear, unlike the live-tweak opacity handler.
func _on_ref_move_to_origin() -> void:
	if _doc.reference.is_empty():
		return
	var rect := _doc.reference.rect
	if rect.position == Vector2.ZERO:
		return
	_ctx.begin_change()
	_doc.reference.rect = Rect2(Vector2.ZERO, rect.size)
	_ctx.end_change()


func _on_ref_clear() -> void:
	if _doc.reference.is_empty():
		return
	_ctx.begin_change()
	_doc.reference = ReferenceImage.new()
	_ctx.end_change()


func _refresh_reference() -> void:
	var ref := _doc.reference
	_reference.set_state(ref.opacity, not ref.is_empty())


## Compact "TOOL" or "TOOL/MODE" label for the session log's context line -- ADD includes the
## active shape type (cheap, ShapeTypes.label() already backs the tool's own [add] log line).
func _tool_context_label() -> String:
	var id := _tools.active_id()
	var label: String = _TOOL_ID_LABEL.get(id, "NONE")
	if id == ToolController.Id.EDIT:
		label += "/" + _EDIT_MODE_LABEL.get(_tools.edit_mode(), "?")
	elif id == ToolController.Id.ADD:
		label += "/" + ShapeTypes.label(_tools.add_tool().shape_type).to_upper()
	return label


func _refresh_tool_ui() -> void:
	DebugLog.set_context(_current_key, _tool_context_label(), _active_layer)
	_queue_selection_trail()  # the trail reads the selection in the new mode's unit
	var btn := _current_btn()
	if btn == -1:
		_toolbar.clear_active()
	else:
		_toolbar.set_active(btn)
		_mode_bar.set_active(btn)
	# Vertices only make sense as a topology-editing affordance -- show them solely in Edit
	# tool's Vertex mode; every other mode/tool (Edge/Face/Shape/Curve, Gradient, Add,
	# Line, Reference) just clutters the canvas with them.
	var show_vertices := _tools.active_id() == ToolController.Id.EDIT and _tools.edit_mode() == EditTool.Mode.VERTEX
	_canvas.set_show_vertices(show_vertices)
	# Decimal sub-grid overlay/drag-precision (see CLAUDE.md "Decimal (0.1) sub-grid") is capable in
	# every EditTool mode except Curve (its bend handles snap to 0.1 unconditionally by default, or
	# to an angle increment instead once ctx.curve_angle_snap is on -- either way the grid overlay
	# itself has nothing to show for that mode -- see EditTool._drag_handle).
	var edit_mode := _tools.edit_mode() if _tools.active_id() == ToolController.Id.EDIT else -1
	_canvas.set_decimal_grid_capable(edit_mode != -1 and edit_mode != EditTool.Mode.CURVE)
	# Stray geometry is marked red only where the user can act on a stray point or edge.
	_canvas.set_orphan_highlight_capable(edit_mode == EditTool.Mode.VERTEX or edit_mode == EditTool.Mode.EDGE)
	# Edges have no stroke of their own: the modes that pick them draw them as a wireframe.
	_canvas.set_show_edge_wire(edit_mode == EditTool.Mode.EDGE or edit_mode == EditTool.Mode.CURVE)
	_target_pick.set_picking(false)  # a tool/mode change ends an armed pick (the panel itself stays open)
	_canvas.clear_hover()
	# Curve handles are Curve mode's own overlay (EditTool.on_hover only ever sets them there) --
	# belt-and-suspenders clear here too, same spot vertices/hover already get reset on every
	# tool/mode change, so a stale handle from a HANDLE-drag interrupted mid-gesture can't survive
	# a mode switch or full deactivate.
	if not (_tools.active_id() == ToolController.Id.EDIT and _tools.edit_mode() == EditTool.Mode.CURVE):
		_canvas.clear_curve_handles()
	# Switching tools deactivates the old one, which exits any in-progress crop (ReferenceTool
	# .deactivate() -> _exit_crop()) -- keep the panel's Move/Crop toggles in sync either way.
	_sync_reference_toggles()
	var curve_mode_active := _tools.active_id() == ToolController.Id.EDIT and _tools.edit_mode() == EditTool.Mode.CURVE
	var gradient_tool_active := _tools.active_id() == ToolController.Id.GRADIENT
	# The chain-select row means something only where a double-click chain-select exists (Edge/Curve mode)
	# -- it no longer shows under the Gradient tool, where it did nothing. The handle-angle-snap row only
	# means something where a Snap Handle Angle checkbox exists to drive it (GradientSnapPanel /
	# CurveKindPanel). The strip shows while either row does.
	var chain_row := _mirror_curve_mode_active()
	var handle_row := curve_mode_active or gradient_tool_active
	_chain_angle_panel.set_chain_row_visible(chain_row)
	_chain_angle_panel.set_handle_row_visible(handle_row)
	_chain_angle_panel.visible = chain_row or handle_row
	_curve_kind_panel.visible = curve_mode_active
	if _curve_kind_panel.visible:
		_sync_curve_kind_panel()
		_curve_kind_panel.set_angle_snap(_ctx.curve_angle_snap)
		_curve_kind_panel.set_handle_grid(_ctx.curve_handle_decimal_grid)
	_gradient_snap_panel.visible = gradient_tool_active
	if _gradient_snap_panel.visible:
		_gradient_snap_panel.set_angle_snap(_ctx.gradient_angle_snap)
	_dup_scale_panel.visible = _tools.active_id() == ToolController.Id.DUP_SCALE
	if _dup_scale_panel.visible:
		_dup_scale_panel.set_decimal_grid(false)  # every activation resets ctx.dup_scale_free to false (ToolController.set_active) -- keep the checkbox in sync
	_refresh_mirror_shape_enabled()
	_refresh_flip_shape_enabled()
	_refresh_make_shape_enabled()
	_refresh_merge_vertices_enabled()
	_refresh_split_enabled()
	_refresh_hull_enabled()
	_refresh_bridge_enabled()
	_refresh_grow_enabled()
	_refresh_subtract_enabled()  # Face/Shape-mode gated, like Hull's
	_refresh_simplify_enabled()
	# The Outline section's scope follows the Edit mode, but only when the MODE changes (a selection change never flips
	# it), and only to a mode that has an opinion (`_outline_scope_for_mode`); that releases a held scope too.
	if _outline_panel != null and _outline_panel.visible and edit_mode != _outline_mode_seen:
		_outline_mode_seen = edit_mode
		if _outline_scope_for_mode(edit_mode) != -1:
			_outline_scope_held = false
			_apply_outline_scope_rule()
	_queue_target_replan()  # an open target-op panel reports "Switch to Face or Shape mode" outside its mode


## Recomputes ReferencePanel's Move/Crop toggle states from the Reference tool's actual state,
## rather than any single caller guessing what it should be -- both buttons only ever reflect
## ground truth, so callers can freely mix _on_toolbar (which itself fires this indirectly via
## _refresh_tool_ui) with a following call to this, in any order, and always end up correct. Move
## reads as "the tool is active and not specifically cropping" (dragging plainly moves/resizes),
## which stays true after an Esc/Enter that ends a crop without leaving the tool -- intentional,
## since dragging really does go back to plain move/resize at that point.
func _sync_reference_toggles() -> void:
	var ref_tool := _tools.reference_tool()
	var ref_active := _tools.active_id() == ToolController.Id.REFERENCE
	_reference.set_move_active(ref_active and not ref_tool.is_cropping())
	_reference.set_crop_active(ref_tool.is_cropping())


## Inverse of _on_toolbar's tables: which toolbar button represents the active tool (or, for the
## Edit tool, its active mode). Id.GRADIENT is no longer in _BTN_TO_TOOL (Flat/Gradient/Texture are
## momentary "Set to X" actions now, not toggled tools with a pressed state to reflect) — guarded
## explicitly rather than falling through to a bad find_key lookup.
func _current_btn() -> int:
	var id := _tools.active_id()
	if id == -1:
		return -1
	if id == ToolController.Id.EDIT:
		var mode_btn: int = _BTN_TO_MODE.find_key(_tools.edit_mode())
		return mode_btn
	if id == ToolController.Id.ADD:
		return _add_btn_for_shape()
	if id == ToolController.Id.GRADIENT:
		return -1
	var tool_btn: int = _BTN_TO_TOOL.find_key(id)
	return tool_btn


func _on_color_changed(c: Color) -> void:
	_ctx.color = c
	Settings.set_color(SettingsKeys.SECTION_UI, SettingsKeys.UI_PAINT_COLOR, c)
	_refresh_color_warning(c)
	_flat_recolor_session.preview(c)  # live feedback only, no undo step -- see _on_paint_color_committed; no-ops if the session's inactive (nothing flat-tinted currently selected)


## ColorBar.color_committed — a color choice is final (picker popup closed, or a history swatch was
## clicked). If the Flat accordion section is open, collapses whatever was just live-previewed into
## one undo step and re-begins the session over the same selection so the next drag can preview
## again (RecolorSession.commit() always ends the session, see recolor_session.gd) — then feeds the
## recent-colors history the same way PaintApply's own callers do, since this IS a paint action.
func _on_paint_color_committed(c: Color) -> void:
	_flat_recolor_session.commit(c)  # no-ops if the session's inactive
	_push_color_history(c)
	_flat_recolor_session.begin(_flat_faces_in_selection())


## Warns (non-blocking) when the paint color matches a registered texture marker within the same
## epsilon the game shader matches on — painting with it renders textured, not flat.
func _refresh_color_warning(c: Color) -> void:
	var hit: TextureRecipe = _tex_ws.library.recipe_for_color(c)
	_color_bar.set_color_warning("" if hit == null else
		"Matches texture “%s” — faces painted with it render textured." % hit.name)


## A color actually landed on the model via a "Set to X" action (Flat fill/stroke or Texture tint,
## not a gradient) — feeds the app-wide RecentColors history (ColorBar's strip mirrors it). Called
## by _apply_flat_to_selection/_apply_texture_to_selection.
func _push_color_history(c: Color) -> void:
	RecentColors.push(c)


func _on_layer_add() -> void:
	_ctx.begin_change()
	var id := _doc.layers.add()
	_ctx.end_change()
	_set_active_layer(id)
	_refresh_layers()


## Right-click "Add Sub-layer" on a top-level row -- LayersPanel already refuses to offer this item
## on a sub-layer row, so `_doc.layers.add_sub_layer`'s own one-level-only guard is just defense in
## depth here (its -1 return is checked, never surfaced to the user).
func _on_layer_add_sub(parent_id: int) -> void:
	_ctx.begin_change()
	var id := _doc.layers.add_sub_layer(parent_id)
	_ctx.end_change()
	if id != -1:
		_set_active_layer(id)
	_refresh_layers()


## Layers panel "Move > <layer>" / "Move > To Root" (right-click a layer row) -- reparents it under the
## chosen top-level layer, or un-nests it for -1 (TopologyOps.move_layer_to_parent).
func _on_layer_move_to_parent(layer_id: int, new_parent_id: int) -> void:
	_on_layers_move_to_parent([layer_id], new_parent_id)


## The Layers-panel multi-select twin: every layer of `ids` under `new_parent_id` (-1 = to root), one
## undo step. The refusal (`LayerStore.can_set_parent`, the rule the menu enabled the entry by) is
## checked BEFORE the step opens, so a batch of nothing pushes nothing.
func _on_layers_move_to_parent(ids: Array[int], new_parent_id: int) -> void:
	var movable: Array[int] = []
	for id in ids:
		if _doc.layers.can_set_parent(id, new_parent_id):
			movable.append(id)
	if movable.is_empty():
		return
	_ctx.begin_change()
	var moved := 0
	for id in movable:
		if TopologyOps.move_layer_to_parent(_doc, id, new_parent_id):
			moved += 1
	_ctx.end_change()
	_refresh_layers()
	_canvas.queue_redraw()
	DebugLog.line("[layers] moved %d layer(s) %s" % [moved, "to root" if new_parent_id == -1 else "into L%d" % new_parent_id])


## Deleting `id` cascades into its own sub-layers too (TopologyOps.delete_layer) -- the "always keep
## at least one layer" guard must therefore compare against however many layers this delete would
## actually remove (1 + `id`'s current sub-layer count), not just 1.
## Deleting `id` cascades into its own sub-layers (TopologyOps.delete_layer) -- if `id`, or any of
## those sub-layers, is a Component master with live instances, that would silently orphan them, so
## a ComponentDeleteDialog asks whether to cascade-delete the instances too or detach them first
## (see ComponentOps.masters_removed_by_layer_delete) instead of proceeding immediately.
func _on_layer_delete(id: int) -> void:
	_on_layers_delete([id])


## The Layers-panel multi-select twin (the panel already dropped a sub-layer whose parent is in
## `ids`): the same guards summed over the batch, one dialog for every master it would remove, one
## undo step.
func _on_layers_delete(ids: Array[int]) -> void:
	var remove_count := 0
	var masters: Array[int] = []
	for id in ids:
		if not _doc.layers.has(id):
			return
		remove_count += 1 + _doc.layers.children_of(id).size()
		for m in ComponentOps.masters_removed_by_layer_delete(_doc, id):
			if not masters.has(m):
				masters.append(m)
	if ids.is_empty() or _doc.layers.count() <= remove_count:
		return
	if not masters.is_empty():
		_pending_delete_layer_ids = ids
		_pending_delete_masters = masters
		_component_delete_dialog.open(masters.size(), ComponentOps.instances_of_any(_doc, masters).size())
		return
	_ctx.begin_change()
	_delete_layers(ids)
	_ctx.end_change()
	_after_layers_deleted(ids)


## Deletes `ids` still present -- a layer deleted by an earlier cascade (an instance, a sub-layer)
## is skipped.
func _delete_layers(ids: Array[int]) -> void:
	for id in ids:
		if _doc.layers.has(id):
			TopologyOps.delete_layer(_doc, id)


func _after_layers_deleted(ids: Array[int]) -> void:
	if not _doc.layers.has(_active_layer):
		_set_active_layer(_top_layer())
	_refresh_layers()
	if ids.size() > 1:
		DebugLog.line("[layers] deleted %d layers" % ids.size())


## Layers panel layer row click: marks it the active layer and keeps the live Edit mode (Layer mode
## only when none is live); the panel's own panel_selection_changed, emitted right after, selects the
## mode's handles of the layer (see _on_panel_selection_changed).
func _on_layer_select(id: int) -> void:
	_selection.clear()  # drop any stale selection so the panel's own focus scope actually shows
	_set_active_layer(id)
	_ensure_edit_mode(EditTool.Mode.LAYER)
	_deferred_refresh_layers()


## Hiding a layer is a real, persisted, EXPORTED edit (a hidden layer is missing from the baked
## atlas), so it gets its own undo step -- via record_change(), not the begin/end pair, because this
## fires mid-press on the row's eye icon and end_change()'s synchronous _refresh_layers() would free
## the row under the press. Compares the layer's OWN flag, not the parent-cascading is_visible().
func _on_layer_visibility(id: int, vis: bool) -> void:
	var l := _doc.layers.get_layer(id)
	if l == null or l.visible == vis:
		return  # a no-op costs no undo step
	_ctx.record_change()
	_doc.layers.set_visible(id, vis)
	_doc.emit_changed()
	_mark_dirty()


## Eye-toggling one layer row while it's part of a 2+ multi-select in the Layers panel applies `vis`
## to every selected layer at once, as ONE undo step -- the batch twin of _on_layer_visibility above.
## Skips a layer already matching `vis` (no-op layers cost nothing) and pushes only if at least one
## actually changed, same "a no-op costs no undo step" rule. Unlike the single-row toggle, this
## refreshes the panel explicitly (deferred, past the held mouse button) -- every OTHER selected
## row's own eye icon has to catch up too, not just the one under the mouse.
func _on_layer_visibility_batch(ids: Array[int], vis: bool) -> void:
	var changed := false
	for id in ids:
		var l := _doc.layers.get_layer(id)
		if l != null and l.visible != vis:
			if not changed:
				_ctx.record_change()
				changed = true
			_doc.layers.set_visible(id, vis)
	if changed:
		_doc.emit_changed()
		_mark_dirty()
		_deferred_refresh_layers()


## Ctrl+click on a Layers-panel eye (VisibilitySolo): the rows named stay visible, everything else hides,
## as ONE undo step -- record_change + emit_changed like every eye handler (the row is mid-press, so never
## begin/end_change's synchronous refresh). A solo that changes nothing costs no undo step. Every row's
## eye has to catch up, so the refresh is deferred past the held mouse button.
func _on_visibility_solo(layer_ids: Array[int], seed_ids: Array[int], line_ids: Array[int]) -> void:
	var plan := VisibilitySolo.plan(_doc, {"layers": layer_ids, "shapes": seed_ids, "lines": line_ids})
	if VisibilitySolo.is_empty(plan):
		return
	_ctx.record_change()
	VisibilitySolo.apply(_doc, plan)
	_doc.emit_changed()
	_mark_dirty()
	_deferred_refresh_layers()
	var hid_layers: Array[int] = plan["layers_hide"]
	var hid_shapes: Array[int] = plan["shapes_hide"]
	var hid_lines: Array[int] = plan["lines_hide"]
	var shown_layers: Array[int] = plan["layers_show"]
	var shown_shapes: Array[int] = plan["shapes_show"]
	var shown_lines: Array[int] = plan["lines_show"]
	DebugLog.line("[hide] solo keep=%d hid layers=%d shapes=%d lines=%d shown=%d" % [
		layer_ids.size() + seed_ids.size() + line_ids.size(), hid_layers.size(), hid_shapes.size(),
		hid_lines.size(), shown_layers.size() + shown_shapes.size() + shown_lines.size()])
	DebugLog.verbose_line("[hide] keep=%s hid=%s shown=%s" % [_solo_ids(layer_ids, seed_ids, line_ids),
		_solo_ids(hid_layers, hid_shapes, hid_lines), _solo_ids(shown_layers, shown_shapes, shown_lines)])


## `L1,L3 f4..9 ln2` -- the three id kinds of a solo in DebugLog's notation, `-` when there are none.
func _solo_ids(layers: Array[int], shapes: Array[int], lines: Array[int]) -> String:
	var parts := PackedStringArray()
	if not layers.is_empty():
		parts.append(DebugLog.ids("L", layers))
	if not shapes.is_empty():
		parts.append(DebugLog.ids("f", shapes))
	if not lines.is_empty():
		parts.append(DebugLog.ids("ln", lines))
	return " ".join(parts) if not parts.is_empty() else "-"


## Lock gates editing rather than rendering, but it is still persisted document state, so under
## whole-document snapshot history it must be an undo step too -- otherwise the next Ctrl+Z restores
## a snapshot predating the toggle and silently reverts it. See .claude/docs/UNDO.md.
func _on_layer_lock(id: int, locked: bool) -> void:
	var l := _doc.layers.get_layer(id)
	if l == null or l.locked == locked:
		return  # a no-op costs no undo step
	_ctx.record_change()
	_doc.layers.set_locked(id, locked)
	_doc.emit_changed()
	_mark_dirty()


func _on_layer_reorder(id: int, to_index: int) -> void:
	_ctx.begin_change()
	_doc.layers.reorder(id, to_index)
	_ctx.end_change()
	_refresh_layers()


## A sub-layer's "Z-index" menu pick: it moves to that position in the whole layer stack (it may leave its
## parent's region), one undo step. Refused BEFORE `begin_change` by the rule the move itself uses, so a
## no-op pushes no dead undo step.
func _on_layer_stack_z(id: int, z: int) -> void:
	if not _doc.layers.can_set_stack_z(id, z):
		return
	_ctx.begin_change()
	_doc.layers.set_stack_z(id, z)
	_ctx.end_change()
	_refresh_layers()
	DebugLog.line("[layers] z L%d -> %d/%d" % [id, z, _doc.layers.count()])


func _on_layer_rename(id: int, new_name: String) -> void:
	if new_name.strip_edges().is_empty():
		return
	var l := _doc.layers.get_layer(id)
	if l == null:
		return
	new_name = TopologyOps.dedupe_layer_sibling_name(_doc, l.parent_id, id, new_name, l.side, l.side_v, l.side_r)
	if l.name == new_name:
		return  # a no-op costs no undo step
	_ctx.record_change()
	_doc.layers.rename(id, new_name)
	_mark_dirty()
	_refresh_layers()


func _on_layer_select_all(id: int) -> void:
	_on_layers_select_all([id])


func _on_layers_select_all(ids: Array[int]) -> void:
	var vs := PackedInt32Array()
	var es := PackedInt32Array()
	var fs := PackedInt32Array()
	for id in ids:
		var comp := TopologyOps.layer_component(_doc, id)
		vs.append_array(PackedInt32Array(comp["vertices"]))
		es.append_array(PackedInt32Array(comp["edges"]))
		fs.append_array(PackedInt32Array(comp["faces"]))
	# ONE emission for every layer (see SelectionModel.add_sets) -- a per-id loop over a 298-shape
	# layer's ~7k ids overflowed Godot's message queue.
	_selection.select_sets(vs, es, fs, PackedInt32Array())
	_tools.set_edit_mode(EditTool.Mode.LAYER)


## Layers panel shape row click: joins the row into the panel's own multi-select (see
## LayersPanel.panel_selection_changed / _on_panel_selection_changed below, which actually resolves
## the canvas edit-focus AND mirrors the live mode's handles of it into `_selection`) and marks its
## layer active (unrelated "new shapes go here" concept). Keeps the live Edit mode; Shape mode only
## when none is live.
func _on_layer_shape_select(layer_id: int, _seed_id: int) -> void:
	_selection.clear()  # drop any stale selection so the panel's own focus scope actually shows
	_set_active_layer(layer_id)
	_ensure_edit_mode(EditTool.Mode.SHAPE)
	_deferred_refresh_layers()


## `_on_layer_shape_select`'s Line twin (.claude/docs/LINES.md) -- with no Edit mode live, Shape
## mode is the closest one to "select this whole standalone object", the same reasoning Picker.pick
## checks a Line's band right alongside a face.
func _on_layer_line_select(layer_id: int, _line_id: int) -> void:
	_selection.clear()
	_set_active_layer(layer_id)
	_ensure_edit_mode(EditTool.Mode.SHAPE)
	_deferred_refresh_layers()


## Layers panel shape row right-click -> "Select Vertices"/"Select Edges"/"Select Faces"/"Select
## Shape": picks one part of the shape AND switches the Edit mode to match (a plain click keeps the
## live mode instead, see _on_layer_shape_select above). `select_kind` is a
## `SelectionModel.Kind` to select just that part, or `LayersPanel.SELECT_ALL` for the whole
## connected component ("Select Shape"). Either way the toolbar's Edit mode switches to match, same
## as clicking the mode button directly would.
func _on_layer_shape_select_kind(seed_id: int, select_kind: int) -> void:
	_on_shapes_select_kind([seed_id], select_kind)


## The Layers-panel multi-select twin: the union of every shape's part, one selection emission.
func _on_shapes_select_kind(seed_ids: Array[int], select_kind: int) -> void:
	var none := PackedInt32Array()
	var cv := PackedInt32Array()
	var ce := PackedInt32Array()
	var cf := PackedInt32Array()
	for seed_id in seed_ids:
		var comp := TopologyOps.connected_component(_doc, SelectionModel.Kind.FACE, seed_id)
		cv.append_array(PackedInt32Array(comp["vertices"]))
		ce.append_array(PackedInt32Array(comp["edges"]))
		cf.append_array(PackedInt32Array(comp["faces"]))
	# One emission per pick, never one per id -- see SelectionModel.add_sets.
	match select_kind:
		SelectionModel.Kind.VERTEX:
			_selection.select_sets(cv, none, none, none)
			_tools.set_edit_mode(EditTool.Mode.VERTEX)
		SelectionModel.Kind.EDGE:
			_selection.select_sets(none, ce, none, none)
			_tools.set_edit_mode(EditTool.Mode.EDGE)
		SelectionModel.Kind.FACE:
			_selection.select_sets(none, none, cf, none)
			_tools.set_edit_mode(EditTool.Mode.FACE)
		_:  # LayersPanel.SELECT_ALL -- the whole shape/line, same as an on-canvas Shape-mode click
			_selection.select_sets(cv, ce, cf, none)
			_tools.set_edit_mode(EditTool.Mode.SHAPE)
	_refresh_layers()


## Hovering a Layers panel shape row: preview the same connected geometry on canvas (the same
## per-element hover styling CanvasView already draws, applied to the whole shape) without touching
## selection.
func _on_layer_shape_hover(seed_id: int) -> void:
	_canvas.set_hover_preview(TopologyOps.connected_component(_doc, SelectionModel.Kind.FACE, seed_id))


func _on_layer_shape_hover_cleared() -> void:
	_canvas.clear_hover_preview()


## The element under the canvas cursor changed: the Layers panel lights the row or tile of what it
## belongs to -- a face's shape unit (`compound_primary`: a compound part's primary --
## the unit a row shows) or a Line -- and unlights on anything else. The reverse of the row -> canvas
## preview above; draw-only on both sides, so the two can never feed each other.
func _on_canvas_hover_changed(kind: int, id: int) -> void:
	if _doc != null and not _doc.is_svg():
		if kind == SelectionModel.Kind.FACE and _doc.faces.get_face(id) != null:
			_layers.set_canvas_hover("shape", TopologyOps.compound_primary(_doc, id))
			return
		if kind == SelectionModel.Kind.LINE and _doc.lines.get_line(id) != null:
			_layers.set_canvas_hover("line", id)
			return
	_layers.set_canvas_hover("", -1)


## Hovering a layer or sub-layer row: preview every direct child shape's own connected geometry at
## once, unioned into one hover-preview set (same styling, just wider than a single shape row).
func _on_layer_hover(layer_id: int) -> void:
	var verts: Dictionary = {}
	var edges: Dictionary = {}
	var faces: Dictionary = {}
	var parts := TopologyOps.parts_by_primary(_doc)
	for shape in TopologyOps.layer_shapes(_doc, layer_id):
		if faces.has(shape["seed_id"]):
			continue  # already flooded as part of an earlier shape's component
		var comp := TopologyOps.connected_component_using(_doc, SelectionModel.Kind.FACE, shape["seed_id"], parts)
		for v in comp["vertices"]:
			verts[v] = true
		for e in comp["edges"]:
			edges[e] = true
		for f in comp["faces"]:
			faces[f] = true
	_canvas.set_hover_preview({"vertices": verts.keys(), "edges": edges.keys(), "faces": faces.keys()})


## Shape row eye toggle. A persisted, EXPORTED hide (the shape is missing from the baked atlas), so
## it is its own undo step -- via record_change(), since the row is mid-press here and
## end_change()'s synchronous _refresh_layers() would free it. `TopologyOps.set_shape_hidden`
## cascades to the shape's boundary edges; the whole-document snapshot covers that for free.
func _on_shape_visibility_set(seed_id: int, visible: bool) -> void:
	var f := _doc.faces.get_face(seed_id)
	if f == null or f.hidden == (not visible):
		return  # a no-op costs no undo step
	_ctx.record_change()
	TopologyOps.set_shape_hidden(_doc, seed_id, not visible)
	_doc.emit_changed()
	_mark_dirty()


## Eye-toggling one shape row while it's part of a 2+ multi-select applies `visible` to every
## selected shape at once, as ONE undo step -- the batch twin of _on_shape_visibility_set above.
## Always refreshes (deferred) -- every OTHER selected row's own eye icon has to catch up too, not just the
## one under the mouse.
func _on_shape_visibility_batch_set(seed_ids: Array[int], visible: bool) -> void:
	var changed := false
	for seed_id in seed_ids:
		var f := _doc.faces.get_face(seed_id)
		if f != null and f.hidden != (not visible):
			if not changed:
				_ctx.record_change()
				changed = true
			TopologyOps.set_shape_hidden(_doc, seed_id, not visible)
	if changed:
		_doc.emit_changed()
		_mark_dirty()
		_deferred_refresh_layers()


func _on_line_visibility_set(line_id: int, visible: bool) -> void:
	var l := _doc.lines.get_line(line_id)
	if l == null or l.hidden == (not visible):
		return  # a no-op costs no undo step
	_ctx.record_change()
	_doc.lines.set_hidden(line_id, not visible)
	_doc.emit_changed()
	_mark_dirty()


## Eye-toggling one Line row while it's part of a 2+ multi-select applies `visible` to every
## selected Line at once, as ONE undo step -- the batch twin of _on_line_visibility_set above.
func _on_line_visibility_batch_set(line_ids: Array[int], visible: bool) -> void:
	var changed := false
	for line_id in line_ids:
		var l := _doc.lines.get_line(line_id)
		if l != null and l.hidden != (not visible):
			if not changed:
				_ctx.record_change()
				changed = true
			_doc.lines.set_hidden(line_id, not visible)
	if changed:
		_doc.emit_changed()
		_mark_dirty()
		_deferred_refresh_layers()


## The snapshot is pushed BEFORE the use_parent_name clear below, so one Ctrl+Z restores both the
## old name and the flag this silently turned off.
func _on_shape_rename_requested(seed_id: int, new_name: String) -> void:
	if new_name.strip_edges().is_empty():
		return
	var f := _doc.faces.get_face(seed_id)
	if f == null or (f.name == new_name and not f.use_parent_name):
		return  # a no-op costs no undo step
	new_name = TopologyOps.dedupe_shape_sibling_name(_doc, f.layer, seed_id, new_name)
	_ctx.record_change()
	if _doc.faces.get_use_parent_name(seed_id):
		_doc.faces.set_use_parent_name(seed_id, false)  # a deliberate manual edit opts back out
	TopologyOps.set_shape_name(_doc, seed_id, new_name)
	_mark_dirty()
	_refresh_layers()


func _on_line_rename_requested(line_id: int, new_name: String) -> void:
	if new_name.strip_edges().is_empty():
		return
	var l := _doc.lines.get_line(line_id)
	if l == null or l.name == new_name:
		return  # a no-op costs no undo step
	_ctx.record_change()
	_doc.lines.set_name(line_id, new_name)
	_mark_dirty()
	_refresh_layers()


func _on_shape_reorder_requested(layer_id: int, seed_id: int, target_seed_id: int, before: bool) -> void:
	_ctx.begin_change()
	TopologyOps.reorder_shape(_doc, layer_id, seed_id, target_seed_id, before)
	_ctx.end_change()
	_refresh_layers()
	_canvas.queue_redraw()


## The layer a "Move to Layer" pick lands on. `LayerMenu.NEW_LAYER` mints a fresh top-level layer
## named like the "+" button's own (`layers.add()`, "Layer N") and makes it the active one, the way
## Group and Duplicate do for theirs; any other id is a real layer already and passes through. Call it
## INSIDE the caller's begin_change/end_change, so the layer and the move are ONE undo step, and only
## once the caller knows there is something to move -- a refused move must not leave an empty layer.
func _move_target(target_layer_id: int) -> int:
	if target_layer_id != LayerMenu.NEW_LAYER:
		return target_layer_id
	var id := _doc.layers.add()
	_set_active_layer(id)
	DebugLog.line("[layers] new L%d" % id)
	return id


## Layers panel: a shape row was dragged from a different layer and dropped directly on a layer row
## (not one of its shape children) -- moves the whole shape unit there.
func _on_shape_move_to_layer_requested(seed_id: int, target_layer_id: int) -> void:
	if ShapeComponentOps.is_shape_component(_doc, seed_id) or ShapeComponentOps.is_shape_instance(_doc, seed_id):
		_layers.flash_shape_warning(seed_id, "A Shape Component/Instance must stay on its own layer")
		return
	_ctx.begin_change()
	var moved := TopologyOps.move_shape_to_layer(_doc, seed_id, target_layer_id)
	_ctx.end_change()
	if moved:
		_refresh_layers()
		_canvas.queue_redraw()


func _on_line_move_to_layer_requested(line_id: int, target_layer_id: int) -> void:
	_ctx.begin_change()
	var moved := TopologyOps.move_line_to_layer(_doc, line_id, _move_target(target_layer_id))
	_ctx.end_change()
	if moved:
		_refresh_layers()
		_canvas.queue_redraw()


## The Line multi-select twin -- the panel already dropped Lines sitting on the target, so the one
## undo step is never dead.
func _on_lines_move_to_layer(line_ids: Array[int], target_layer_id: int) -> void:
	_ctx.begin_change()
	var target := _move_target(target_layer_id)
	var moved := 0
	for line_id in line_ids:
		if TopologyOps.move_line_to_layer(_doc, line_id, target):
			moved += 1
	_ctx.end_change()
	DebugLog.line("[layers] moved %d line(s) to L%d" % [moved, target])
	_refresh_layers()
	_canvas.queue_redraw()


## Open Path -- the Close Path inverse (.claude/docs/LINES.md), selects the resulting Line
## afterward, same "select the result" pattern _on_line_close_requested/_on_shape_created use.
## `edge_id` is the Layers panel's own resolved candidate (LayersPanel._open_path_edge_id) --
## re-checked here for the same staleness reason _on_line_close_requested documents.
func _on_shape_open_path_requested(seed_id: int, edge_id: int) -> void:
	if not TopologyOps.open_face_candidate(_doc, seed_id, edge_id):
		return
	var layer_id := _doc.faces.get_face(seed_id).layer
	_ctx.begin_change()
	var lid := TopologyOps.open_face(_doc, seed_id, edge_id)
	_ctx.end_change()
	if lid != -1:
		_pick_panel_row_whole(layer_id, {"line_id": lid}, true)
	_canvas.queue_redraw()
	DebugLog.line("[line] opened face=%d -> line=%d" % [seed_id, lid])


## Layers panel "Move to Layer > <layer>" (right-click, 1..N multi-selected shape rows) -- the
## menu counterpart of the drag-a-row-onto-a-layer path above, and the only path that moves more
## than one shape at a time. ONE undo step for the whole batch (a "New Layer" pick included: the
## layer is minted inside it, see _move_target); the panel has already dropped any shape that's
## already on the target, so this never pushes a dead step (see CLAUDE.md "Every persisted document
## mutation is an undo step"). A Shape Component/Instance is skipped with the same red row flash the
## single-shape path gives, since its geometry is resynced from its master's own layer every tick
## (see .claude/docs/COMPONENTS.md) -- and a batch of nothing else refuses BEFORE any layer exists.
func _on_shapes_move_to_layer_requested(seed_ids: Array[int], target_layer_id: int) -> void:
	var movable: Array[int] = []
	for seed_id in seed_ids:
		if ShapeComponentOps.is_shape_component(_doc, seed_id) or ShapeComponentOps.is_shape_instance(_doc, seed_id):
			_layers.flash_shape_warning(seed_id, "A Shape Component/Instance must stay on its own layer")
			continue
		movable.append(seed_id)
	if movable.is_empty():
		return
	_ctx.begin_change()
	var target := _move_target(target_layer_id)
	var moved := 0
	for seed_id in movable:
		if TopologyOps.move_shape_to_layer(_doc, seed_id, target):
			moved += 1
	_ctx.end_change()
	DebugLog.line("[layers] moved %d shape(s) to L%d" % [moved, target])
	_refresh_layers()
	_canvas.queue_redraw()


## Layers panel "Group" (multi-selected shape rows, right-click): creates a sub-layer and
## reassigns the selected shapes onto it, one undo step -- see CLAUDE.md "Groups are sub-layers".
## The new sub-layer inherits opacity/color-tag/delete/rename/reorder/merge-down for free (it's an
## ordinary LayerData entry).
func _on_group_requested(layer_id: int, member_ids: Array[int]) -> void:
	_ctx.begin_change()
	var sub_id := TopologyOps.create_group(_doc, layer_id, member_ids, "")
	_ctx.end_change()
	if sub_id != -1:
		_set_active_layer(sub_id)
		DebugLog.line("[layers] grouped %d shapes into sub-layer #%d" % [member_ids.size(), sub_id])
	_refresh_layers()


## LayersPanel's own multi-select (layers/shapes/groups/Lines) changed -- `PanelSelection.resolve`
## turns the rows into CanvasView's edit focus (empty when nothing's picked in the panel -- no
## restriction at all, so every handle in the document draws, see CanvasView._vertex_in_edit_scope)
## and the live Edit mode's own handles of those rows, mirrored into the REAL SelectionModel (Vertex
## mode: the rows' vertices, Layer mode: their whole layers, ...). Does NOT itself pick the Edit
## mode -- the row-click handler that fired first (_on_layer_select / _on_layer_shape_select /
## _on_layer_line_select) only forces one when no Edit mode is live (`_ensure_edit_mode`).
func _on_panel_selection_changed(shapes: Array) -> void:
	var r := PanelSelection.resolve(_doc, shapes, _panel_mirror_mode())
	var focus: Array[int] = r["focus"]
	_canvas.set_edit_focus(focus)
	# One select_sets() call, not a clear() + per-id add() loop -- each add() used to re-run the
	# whole nine-refresh _on_selection_changed cascade, so a multi-shape click cost one full refresh
	# PER id instead of one for the whole click. See SelectionModel.select_sets's own doc comment.
	_selection.select_sets(r["vertices"], r["edges"], r["faces"], r["lines"])
	# No explicit Layers panel refresh: select_sets() always emits `changed`, and
	# _on_selection_changed's _queue_layers_refresh() already rebuilds the panel once the button is
	# up (a sync refresh here would free the just-pressed row mid-press, killing drag -- see
	# _refresh_layers()'s own doc comment). A second one here rebuilt every row twice per click.


## The Edit mode a panel pick mirrors for: the live one, or Shape (the whole rows) when another
## tool is active or editing is toggled off.
func _panel_mirror_mode() -> int:
	return _tools.edit_mode() if _tools.active_id() == ToolController.Id.EDIT else EditTool.Mode.SHAPE


## A Layers-panel row click keeps whatever Edit mode is live; only with none (another tool active,
## or editing toggled off) does it switch to `fallback` -- Layer for a layer row, Shape for a
## shape/Line row.
func _ensure_edit_mode(fallback: int) -> void:
	if _tools.active_id() != ToolController.Id.EDIT:
		_tools.set_edit_mode(fallback)


func _on_layer_duplicate(id: int) -> void:
	_on_layers_duplicate([id])


## Each layer duplicated as a lone Duplicate would (directional naming and flip included), one undo
## step; the last copy becomes the active layer.
func _on_layers_duplicate(ids: Array[int]) -> void:
	_ctx.begin_change()
	var last := -1
	for id in ids:
		var new_id := TopologyOps.duplicate_layer(_doc, id)
		if new_id != -1:
			last = new_id
	_ctx.end_change()
	if last != -1:
		_set_active_layer(last)
	_refresh_layers()
	if ids.size() > 1:
		DebugLog.line("[layers] duplicated %d layers" % ids.size())


func _on_layer_merge_down(id: int) -> void:
	if _doc.layers.index_of(id) <= 0:
		return  # bottom-most (or unknown) — nothing below to merge into
	_ctx.begin_change()
	TopologyOps.merge_layer_down(_doc, id)
	_ctx.end_change()
	if not _doc.layers.has(_active_layer):
		_set_active_layer(_top_layer())
	_refresh_layers()


func _on_layer_move_selection(id: int) -> void:
	if _selection.is_empty():
		DebugLog.line("[layers] move selection to L%d: nothing selected" % id)
		return
	_ctx.begin_change()
	TopologyOps.move_selection_to_layer(_doc, _selection, id)
	_ctx.end_change()
	_refresh_layers()


func _on_layer_opacity_requested(id: int, at: Vector2) -> void:
	_on_layers_opacity_requested([id], at)


## The Layers-panel multi-select twin: the popup opens on `ids[0]`'s (the right-clicked row's) value
## and previews/commits the SAME opacity onto every layer -- one undo step for the session.
func _on_layers_opacity_requested(ids: Array[int], at: Vector2) -> void:
	_editing_opacity_layer_ids = ids
	_opacity_origs.clear()
	for id in ids:
		_opacity_origs[id] = _doc.layers.get_opacity(id)
	_opacity_popup.edit(_opacity_origs[ids[0]], at)


func _restore_opacity_origs() -> void:
	for id in _editing_opacity_layer_ids:
		if _doc.layers.has(id):
			_doc.layers.set_opacity(id, _opacity_origs[id])


func _on_layer_opacity_previewed(v: float) -> void:
	for id in _editing_opacity_layer_ids:
		_doc.layers.set_opacity(id, v)
	_doc.emit_changed()


## One undo step for the whole popup session, however many times the slider previewed. Same rewind
## idiom as RecolorSession.commit: the live preview already mutated the model, so wind back to the
## value the popup opened with, THEN push (so the snapshot is genuinely the pre-drag state), then
## apply the final value once.
##
## The empty-ids guard is load-bearing: LayerOpacityPopup emits opacity_committed on a PENDING result
## whenever it hides, so _cancel_live_sessions can disarm this handler by clearing the ids before
## hiding the popup out from under an undo.
func _on_layer_opacity_committed(v: float) -> void:
	if _editing_opacity_layer_ids.is_empty():
		return
	_restore_opacity_origs()
	var ids := _editing_opacity_layer_ids
	_editing_opacity_layer_ids = []
	var changing: Array[int] = []
	for id in ids:
		if _doc.layers.has(id) and not is_equal_approx(v, _opacity_origs[id]):
			changing.append(id)
	if changing.is_empty():
		_doc.emit_changed()
		return  # a no-op costs no undo step
	_ctx.record_change()
	for id in changing:
		_doc.layers.set_opacity(id, v)
	_doc.emit_changed()
	_mark_dirty()
	if ids.size() > 1:
		DebugLog.line("[layers] opacity x%d -> %.2f" % [changing.size(), v])


func _on_layer_opacity_cancelled() -> void:
	if _editing_opacity_layer_ids.is_empty():
		return
	_restore_opacity_origs()
	_doc.emit_changed()
	_editing_opacity_layer_ids = []


## Right-click a layer/shape row's own eye icon (LayersPanel.layer_preview_alpha_requested/
## shape_preview_alpha_requested) -- app-only viewing aid, distinct from the real, persisted,
## exported opacity handlers above. CanvasView is the seed-value source (LayersPanel has no public
## getters of its own, see its class doc). The popup is seeded from the right-clicked row (`ids[0]`);
## every slider tick then applies to all of `ids` (the row's multi-select).
func _on_layer_preview_alpha_requested(ids: Array[int], at: Vector2) -> void:
	_preview_alpha_target_kind = "layer"
	_preview_alpha_target_ids = ids
	_preview_alpha_popup.edit(_canvas.get_layer_preview_alpha(ids[0]), at)


func _on_shape_preview_alpha_requested(seed_ids: Array[int], at: Vector2) -> void:
	_preview_alpha_target_kind = "shape"
	_preview_alpha_target_ids = seed_ids
	_preview_alpha_popup.edit(_canvas.get_face_preview_alpha(seed_ids[0]), at)


## Every slider tick applies immediately and IS the final value -- no undo, no _doc.emit_changed()/
## _mark_dirty() (unlike _on_layer_opacity_previewed/_committed above), since this never touches the
## document at all.
##
func _on_preview_alpha_changed(v: float) -> void:
	for id in _preview_alpha_target_ids:
		if _preview_alpha_target_kind == "layer":
			_layers.set_layer_preview_alpha(id, v)
			_canvas.set_layer_preview_alpha(id, v)
		else:
			_set_shape_preview_alpha(id, v)


func _set_shape_preview_alpha(seed_id: int, v: float) -> void:
	_layers.set_shape_preview_alpha(seed_id, v)
	_canvas.set_face_preview_alpha(seed_id, v)
	# A compound shape's row dims every outline (.claude/docs/COMPOUND_SHAPES.md) -- a part is
	# canvas-only, it has no row of its own to update.
	if not TopologyOps.is_part_face(_doc, seed_id):
		for pid in TopologyOps.find_parts(_doc, seed_id):
			_canvas.set_face_preview_alpha(pid, v)


func _on_layer_color_tag_requested(id: int, at: Vector2) -> void:
	_on_layers_color_tag_requested([id], at)


## The popup opens on `ids[0]`'s (the right-clicked row's) tag; the commit tags every one of `ids`.
func _on_layers_color_tag_requested(ids: Array[int], at: Vector2) -> void:
	var current := _doc.layers.get_color_tag(ids[0])
	_editing_layer_tag_ids = ids
	_color_popup.edit(current if current.a > 0.0 else Color.WHITE, at)


func _on_layer_color_tag_cleared(id: int) -> void:
	_on_layers_color_tag_cleared([id])


func _on_layers_color_tag_cleared(ids: Array[int]) -> void:
	var tagged: Array[int] = []
	for id in ids:
		if _doc.layers.has(id) and _doc.layers.has_color_tag(id):
			tagged.append(id)
	if tagged.is_empty():
		return  # a no-op costs no undo step
	_ctx.record_change()
	for id in tagged:
		_doc.layers.set_color_tag(id, Color(0, 0, 0, 0))
	_mark_dirty()
	_refresh_layers()
	if ids.size() > 1:
		DebugLog.line("[layers] clear tag x%d" % tagged.size())


## Layers panel side-tag menu -- see LayerData.side/side_v/side_r. `axis` is "h"/"v"/"r".
func _on_layer_side_requested(id: int, axis: String, side: String) -> void:
	var current := ""
	match axis:
		"h": current = _doc.layers.get_side(id)
		"v": current = _doc.layers.get_side_v(id)
		"r": current = _doc.layers.get_side_r(id)
	if current == side:
		return  # a no-op costs no undo step
	_ctx.record_change()
	match axis:
		"h": _doc.layers.set_side(id, side)
		"v": _doc.layers.set_side_v(id, side)
		"r": _doc.layers.set_side_r(id, side)
	_mark_dirty()
	_refresh_layers()
	DebugLog.line("[layers] side l%d axis=%s -> '%s'" % [id, axis, side])


# --- Helpers ----------------------------------------------------------------
func _after_model_change() -> void:
	_mark_dirty()
	_refresh_orphans()
	# Undo/redo and every tool edit land here; an SVG document's dock has to repaint from the
	# restored tree just as the Layers dock does for a grid one.
	_refresh_svg_tree()
	if not _doc.layers.has(_active_layer):
		_set_active_layer(_top_layer())
	_refresh_layers()
	_refresh_status()
	_refresh_reference()
	_update_title()
	_refresh_mirror_shape_enabled()
	_refresh_flip_shape_enabled()
	_refresh_make_shape_enabled()
	_refresh_merge_vertices_enabled()
	_refresh_split_enabled()
	_refresh_hull_enabled()
	_refresh_bridge_enabled()
	_refresh_grow_enabled()
	_refresh_subtract_enabled()
	_refresh_simplify_enabled()
	_refresh_fit_enabled()
	_refresh_gradient_panel()
	_refresh_use_gradient_checkbox()
	_sync_curve_kind_panel()  # a right-click straighten / 0-key cycle / handle-drag promotion retypes edges without touching the selection
	_sync_outline_panel()  # a width/align/join edit made some other way (undo/redo, etc.) must not leave the panel showing stale state
	# Covers both a tool-driven SVG edit AND undo/redo (both land here via ctx.model_changed) -- the
	# scope's own colour/area/anchor data may have moved under the filter. record_change()-only dock
	# toggles (visibility/lock/rename) don't reach model_changed, but don't affect filter stats either.
	if _svg_filter_panel != null and _svg_filter_panel.visible:
		_refresh_svg_filter_stats()
	if _svg_colors_panel != null and _svg_colors_panel.visible:
		_refresh_svg_colors_stats()
	if _grid_filter_panel != null and _grid_filter_panel.visible:
		_refresh_grid_filter_stats()
	_target_pick.sync(_doc)  # before any panel re-plans: a cutter or target lost to undo/delete is dropped NOW
	if _subtract_panel != null and _subtract_panel.visible:
		# A geometry edit, or an undo/redo, may have invalidated the pending plan (every fid in it can
		# be stale) -- re-plan against whatever the document is now, same hook
		# _refresh_grid_filter_stats uses for the same reason.
		_refresh_subtract_preview()
	if _simplify_panel != null and _simplify_panel.visible:
		_refresh_simplify_preview()  # same hook, same reason
	if _fit_panel != null and _fit_panel.visible:
		_queue_fit_replan()  # coalesced -- see _queue_fit_replan
	# (The pick was synced above, before the Subtract re-plan: undo restores the id counter, so a stale id
	# could alias a shape minted in between.)
	if _target_panel != null and _target_panel.visible:
		_refresh_target_op()
	if _lb_panel != null and _lb_panel.visible:
		_queue_lb_replan()  # the art under the draft changed: the cached plan and the ghost are stale


func _selected_vertex_set() -> Dictionary:
	var vset: Dictionary = {}
	for vid in _selection.of_kind(SelectionModel.Kind.VERTEX):
		vset[vid] = true
	for eid in _selection.of_kind(SelectionModel.Kind.EDGE):
		var e := _doc.edges.get_edge(eid)
		if e != null:
			vset[e.a] = true
			vset[e.b] = true
	for fid in _selection.of_kind(SelectionModel.Kind.FACE):
		var f := _doc.faces.get_face(fid)
		if f != null:
			for v in f.loop:
				vset[int(v)] = true
	return vset


func _set_active_layer(id: int) -> void:
	_active_layer = id
	_ctx.active_layer = id
	var l := _doc.layers.get_layer(id)
	_status.set_active_layer(l.name if l != null else "")
	DebugLog.set_context(_current_key, _tool_context_label(), _active_layer)
	_queue_outline_layer_sync()
	_follow_active_layer_in_border_panel()


func _top_layer() -> int:
	var order := _doc.layers.order()
	return order[order.size() - 1] if not order.is_empty() else 0


func _refresh_layers() -> void:
	_layers.refresh(_doc, _active_layer, _selection.of_kind(SelectionModel.Kind.FACE),
		_selection.of_kind(SelectionModel.Kind.EDGE), _selection.of_kind(SelectionModel.Kind.VERTEX),
		_selection.of_kind(SelectionModel.Kind.LINE))


## `_refresh_layers()` frees and recreates every LayersPanel row. Calling it synchronously from a
## row's own PRESS handler (routed here via a signal emitted mid-press, e.g. shape_select_requested)
## destroys the very Control the engine's automatic drag-and-drop needs to stay alive
## (`Viewport.gui.mouse_focus`) long enough to see a subsequent drag-threshold motion and call
## `_get_drag_data` on it -- freed too early, no drag ever starts, silently. A single one-frame
## `call_deferred` isn't long enough either: a real press-and-HOLD-then-move gesture keeps the button
## down for many frames before crossing the drag threshold, so the row still gets freed mid-hold,
## before the drag ever starts.
##
## Re-checking via a self-requeuing `call_deferred` (tried first, reverted) is NOT safe here: Godot's
## `MessageQueue.flush()` drains messages a deferred call itself enqueues within that SAME flush pass,
## not the next real frame -- so a self-requeuing `call_deferred` spins synchronously for as long as
## the button stays down, hanging/crashing the app instead of waiting a frame. `await
## get_tree().process_frame` genuinely suspends until the next real process frame, so this coroutine
## polls at most once per actual frame and can't runaway. Fire-and-forget: GDScript runs a coroutine
## started without `await` in the background, so callers keep calling this like a plain function.
## See LayersPanel._deferred_refresh, the same fix on the panel's own internal selection handlers.
func _deferred_refresh_layers() -> void:
	_refresh_layers_once_mouse_released()


func _refresh_layers_once_mouse_released() -> void:
	while Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		await get_tree().process_frame
	_refresh_layers()


func _refresh_status() -> void:
	_status.set_zoom(_canvas.get_zoom())
	# SVG selection lives in _svg_selection, a SIBLING of the grid _selection (see SvgSelection's
	# own doc comment) -- reading the wrong one here left an SVG document permanently "selected 0".
	_status.set_selection_count(_svg_selection.count() if _doc.is_svg() else _selection.count())
	var bounds := ExportBounds.compute(_doc)
	_status.set_canvas_size(bounds.size, _doc.is_freeform())
	_status.set_reference_size(_doc.reference.rect.size)
	var l := _doc.layers.get_layer(_active_layer)
	_status.set_active_layer(l.name if l != null else "")
	_status.set_model_counts(_model_counts_text())


## "layers 3 · sub 7 · shapes 24" for a grid document (borders/parts excluded, see
## TopologyOps.document_counts), "nodes 142 · paths 96" for an SVG one.
func _model_counts_text() -> String:
	if _doc.is_svg():
		var c := _doc.svg.counts()
		return "nodes  %d · paths %d" % [int(c["nodes"]), int(c["paths"])]
	var c := TopologyOps.document_counts(_doc)
	return "layers  %d · sub %d · shapes %d" % [int(c["layers"]), int(c["sub_layers"]), int(c["shapes"])]


func _update_title() -> void:
	var mark := "*" if _doc_saver.dirty else ""
	var label := "%s%s" % [_doc.name, mark]
	_name_label.text = label
	var bounds := ExportBounds.compute(_doc)
	_size_label.text = "%d × %d%s" % [bounds.size.x, bounds.size.y, " (auto)" if _doc.is_freeform() else ""]
	var win := get_window()
	if win != null:
		win.title = "SVG Editor — " + label


func _file_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b


## Deferred until any held left mouse button releases -- refresh() frees and recreates every
## FileSystemPanel row (see FileSystemPanel.refresh()), and a file row's own press is what starts a
## category drag (see FileSystemPanel._Row._get_drag_data). Calling this synchronously from that same
## press (e.g. open_requested firing on mouse-DOWN, before any drag-threshold motion) would free the
## very Control the engine's drag machinery needs to stay alive to see that motion and start the drag
## -- same root cause, same fix, as LayersPanel._deferred_refresh/_refresh_once_mouse_released. Every
## existing call site already calls this as a plain fire-and-forget statement, so turning it into a
## coroutine changes nothing at the call sites.
func _refresh_filesystem() -> void:
	if _filesystem == null:
		return
	while Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		await get_tree().process_frame
	_filesystem.refresh(_store, _current_key)
	_filesystem.set_bin_count(_store.bin.size())


func _on_fs_rename(path: String, new_name: String) -> void:
	var new_key := _store.rename(path, new_name)
	if new_key.is_empty():
		DebugLog.line("[fs] rename FAILED %s -> %s" % [path, new_name])
		_refresh_filesystem()
		return
	if path == _current_key:
		_current_key = new_key
		_doc.name = SvgAssetKey.doc_name(new_key, _doc.is_svg())
		Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, new_key)
		_layers.rekey_asset(new_key)
		_update_title()
	elif _current_key.begins_with(path + "/"):
		# a folder containing the active asset was renamed — its key's prefix moved too
		_current_key = new_key + _current_key.substr(path.length())
		Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, _current_key)
		_layers.rekey_asset(_current_key)
	_mark_dirty()  # store keys changed — persist, and re-export under the new name(s)
	DebugLog.line("[fs] renamed %s -> %s" % [path, new_key])
	DebugLog.set_context(_current_key, _tool_context_label(), _active_layer)  # asset key may have changed
	_refresh_filesystem()


## Moves `key` (an asset, or every asset under a folder) into the Recycle Bin -- a blank one is
## deleted outright (AssetStore.trash). A store op, not a document mutation: no undo step.
func _on_fs_delete(key: String) -> void:
	var deletes_open := key == _current_key or _current_key.begins_with(key + "/")
	if deletes_open:
		# edits still inside the autosave debounce must reach the bin with the asset
		_store.serialize(_current_key, _doc)
	var result := _store.trash(key, TimeFormat.now_unix())
	var binned: Array[int] = result["binned"]
	var dropped: int = result["dropped"]
	if binned.is_empty() and dropped == 0:
		DebugLog.line("[fs] delete FAILED %s" % key)
		_refresh_filesystem()
		return
	DebugLog.line("[fs] deleted %s bin=%s dropped=%d" % [key, _bin_ids(binned), dropped])
	if deletes_open:
		# the outgoing doc's own key was just deleted -- the swap's internal _save() flush must not
		# reserialize + resurrect it under that (still current, not yet swapped) key
		_doc_saver.dirty = false
		_open_neighbor(key, _doc.render_category)
	_mark_dirty()
	_save()  # persist the removal now, not a debounce window later
	_refresh_filesystem()
	_refresh_recycle_bin()
	if not binned.is_empty():
		_filesystem.pulse_bin()
	_status.set_action_result(RecycleBinText.deleted(key, binned.size(), dropped))


func _on_recycle_bin_requested(anchor: Rect2) -> void:
	_recycle_bin_popup.set_entries(_store.bin)
	_recycle_bin_popup.open_near(anchor)
	DebugLog.line("[bin] open n=%d" % _store.bin.size())


## Puts bin entries `ids` (one asset, or a folder group) back in the store -- AssetStore.restore picks
## a free key for each -- and reveals + flashes the first one's row. The open document stays open
## unless `open` (the popup's "Restore and Open"). A store op: no undo step.
func _on_bin_restore(ids: Array[int], open: bool) -> void:
	var pairs: Array[PackedStringArray] = []
	for id in ids:
		var old_key := String(_store.bin.entry(id).get("key", ""))
		var key := _store.restore(id)
		if not key.is_empty():
			pairs.append(PackedStringArray([old_key, key]))
			DebugLog.verbose_line("[bin] restore #%d %s -> %s" % [id, old_key, key])
	if pairs.is_empty():
		DebugLog.line("[bin] restore FAILED %s" % _bin_ids(ids))
		_refresh_recycle_bin()
		return
	var first := pairs[0][1]
	if pairs.size() == 1:
		DebugLog.line("[bin] restored %s %s -> %s%s" % [_bin_ids(ids), pairs[0][0], first, " open" if open else ""])
	else:
		DebugLog.line("[bin] restored n=%d renamed=%d%s" % [pairs.size(), RecycleBinText.renamed_count(pairs), " open" if open else ""])
	_filesystem.reveal(first, true)
	_mark_dirty()  # back in the atlas on the next export
	_save()
	if open:
		_recycle_bin_popup.hide()
		_do_open(first)
	_refresh_filesystem()
	_refresh_recycle_bin()
	_status.set_action_result(RecycleBinText.restored(pairs))


## Permanently drops bin entries `ids` (the popup's two-click trash, or "Delete Forever"). The atlas
## never held them, so the export is not flagged.
func _on_bin_purge(ids: Array[int]) -> void:
	var keys := PackedStringArray()
	for id in ids:
		var key := String(_store.bin.entry(id).get("key", ""))
		if _store.bin.remove(id):
			keys.append(key)
			DebugLog.verbose_line("[bin] purge #%d %s" % [id, key])
	if keys.is_empty():
		DebugLog.line("[bin] purge FAILED %s" % _bin_ids(ids))
		_refresh_recycle_bin()
		return
	DebugLog.line("[bin] purged %s %s" % [_bin_ids(ids), keys[0]] if keys.size() == 1 else "[bin] purged n=%d" % keys.size())
	_persist_bin()
	_status.set_action_result(RecycleBinText.purged(keys))


## The popup's two-click "Empty Bin": every entry, for good.
func _on_bin_empty() -> void:
	var n := _store.bin.size()
	if n == 0:
		return
	_store.bin.clear()
	DebugLog.line("[bin] emptied n=%d" % n)
	_persist_bin()
	_status.set_action_result(RecycleBinText.emptied(n))


## Writes the store after a bin-only change (purge/empty) and refreshes the bin's views.
func _persist_bin() -> void:
	_doc_saver.mark_dirty()
	_save()
	_filesystem.set_bin_count(_store.bin.size())
	_refresh_recycle_bin()


## Rebuilds the Recycle Bin popup's rows while it is open.
func _refresh_recycle_bin() -> void:
	if _recycle_bin_popup != null and _recycle_bin_popup.visible:
		_recycle_bin_popup.set_entries(_store.bin)


static func _bin_ids(ids: Array[int]) -> String:
	if ids.is_empty():
		return "-"
	var parts: PackedStringArray = []
	for id in ids:
		parts.append("#%d" % id)
	return ",".join(parts)


## Opens the asset next to `anchor` (AssetStore.neighbor_key), minting a blank one only for an empty
## store. Minting a blank whenever the open asset went away refilled the Assets panel as fast as the
## user deleted: deleting "untitled" handed its freed key straight to a new blank "untitled".
func _open_neighbor(anchor: String, category: String) -> void:
	var key := _store.neighbor_key(anchor, category)
	if key.is_empty():
		_new_document()
	else:
		_do_open(key)


func _on_fs_duplicate(key: String) -> void:
	if key == _current_key:
		_save()  # flush the live doc's own edits first, so the copy isn't stale
	var new_key := _store.duplicate(key)
	if new_key.is_empty():
		DebugLog.line("[fs] duplicate FAILED %s" % key)
		return
	DebugLog.line("[fs] duplicated %s -> %s" % [key, new_key])
	_mark_dirty()
	_refresh_filesystem()


## Assets-column context menu, SVG rows only: writes a grid-kind CONVERSION of `key` as its grid TWIN --
## the same name without the hidden "_svg" ("x_svg" -> "x", or "x-2" when "x" is taken; see
## SvgGridPipeline / .claude/docs/SVG_ASSETS.md). Non-destructive -- the SVG asset is untouched -- and,
## like _on_fs_duplicate above, it does NOT switch the active document. The twin's row looks just like
## its source's, so it is revealed and flashed.
##
## Deliberately pushes NO undo entry: this writes a DIFFERENT AssetDocument than the open one, and
## putting a foreign document's JSON on the open document's history stack would make the next Ctrl+Z
## stamp that other asset over whatever is on screen -- the same rule _apply_render_category's
## non-current-document branch states.
func _on_fs_copy_as_grid(key: String) -> void:
	if key == _current_key:
		_save()  # flush the live doc's own edits first, so the conversion isn't stale
	var src := _store.materialize(key)
	if src == null or not src.is_svg():
		DebugLog.line("[svg2grid] FAILED %s -- not an SVG asset" % key)
		return
	var new_key := _convert_svg_asset(src, key)
	if new_key.is_empty():
		return
	if _filesystem != null:
		_filesystem.reveal(new_key, true)
	_mark_dirty()
	_refresh_filesystem()


## Runs `SvgGridPipeline` on the SVG asset `src` (stored at `key`) and writes the result as a fresh grid
## asset under the twin key (`SvgAssetKey.grid_twin`, numbered past a taken one). Returns that new key,
## or "" on failure (already logged). Shared by Copy as Grid and Paste as Grid. The conversion is
## faithful (no reduction -- that is Simplify's job, the user's call); its lossy spots (clip paths,
## raster nodes, paint order, sub-grid specks) come back as warnings/report rather than silent
## degrades -- one session-log line each.
func _convert_svg_asset(src: AssetDocument, key: String) -> String:
	var result := SvgGridPipeline.run(src)
	var doc: AssetDocument = result["doc"]
	var warnings: Array[String] = result["warnings"]
	if doc == null:
		DebugLog.line("[svg2grid] FAILED %s -- %s" % [key, ", ".join(warnings)])
		return ""
	var new_key := _store.unique_key(SvgAssetKey.grid_twin(key))
	doc.name = new_key.get_file()
	_store.serialize(new_key, doc)
	DebugLog.line("[svg2grid] %s -> %s (%s)" % [key, new_key, SvgGridPipeline.summary_line(result["report"])])
	for w in warnings:
		DebugLog.line("[svg2grid] warning: %s" % w)
	return new_key


## Assets-column context menu, SVG rows only: "Update Grid Asset" -- re-converts `key` into its
## existing grid twin (`AssetStore.grid_twin_of`: the grid asset under the same name), REPLACING it, so
## a changed SVG can be brought over without piling up "x-2", "x-3"... copies. Every edit made to the
## grid copy is lost and the write sits outside any undo history, so it only asks here
## (ReplaceGridDialog); `_replace_grid_asset` acts on Replace.
func _on_fs_update_grid(key: String) -> void:
	var grid_key := _store.grid_twin_of(key)
	if grid_key.is_empty():
		DebugLog.line("[svg2grid] update FAILED %s -- no grid asset %s to replace" % [key, SvgAssetKey.grid_twin(key)])
		return
	_replace_grid_dialog.open(key, grid_key)


## Converts SVG asset `key` again and writes the result over `grid_key`, keeping the old copy's game
## metadata (`SvgGridPipeline.keep_game_metadata`). Takes no undo entry, for the reason
## `_on_fs_copy_as_grid` gives; when `grid_key` is the open document it is re-adopted, which starts its
## history afresh -- its old history describes geometry that no longer exists.
func _replace_grid_asset(key: String, grid_key: String) -> void:
	if key == _current_key or grid_key == _current_key:
		_save()  # flush the live doc first, so an open SVG converts from its latest edits
	var src := _store.materialize(key)
	if src == null or not src.is_svg():
		DebugLog.line("[svg2grid] update FAILED %s -- not an SVG asset" % key)
		return
	var result := SvgGridPipeline.run(src)
	var doc: AssetDocument = result["doc"]
	var warnings: Array[String] = result["warnings"]
	if doc == null:
		DebugLog.line("[svg2grid] update FAILED %s -- %s" % [key, ", ".join(warnings)])
		return
	SvgGridPipeline.keep_game_metadata(_store.materialize(grid_key), doc)
	doc.name = grid_key.get_file()
	_store.serialize(grid_key, doc)
	DebugLog.line("[svg2grid] %s -> %s replaced (%s)" % [key, grid_key, SvgGridPipeline.summary_line(result["report"])])
	for w in warnings:
		DebugLog.line("[svg2grid] warning: %s" % w)
	if grid_key == _current_key:
		_doc_saver.dirty = false  # _adopt_document's own flush must not write the replaced doc back
		_adopt_document(_store.materialize(grid_key), grid_key)
	_mark_dirty()
	_refresh_filesystem()


## Reads `path`'s current render_category/creature_facing/color_variant_count/tile_period/
## terrain_family -- the live doc if it's the active asset, else a throwaway materialize() (a
## one-off/rare-event read, not a per-row hot loop, so no need for AssetStore's cheap list_tree
## peek). {"category": "", "facing": "", "variant_count": 0, "tile_period": 0, "terrain_family": ""}
## if `path` no longer exists.
func _read_render_category(path: String) -> Dictionary:
	if path == _current_key:
		return {"category": _doc.render_category, "facing": _doc.creature_facing, "variant_count": _doc.color_variant_count,
			"tile_period": _doc.tile_period, "terrain_family": _doc.terrain_family}
	var doc := _store.materialize(path)
	if doc == null:
		return {"category": "", "facing": "", "variant_count": 0, "tile_period": 0, "terrain_family": ""}
	return {"category": doc.render_category, "facing": doc.creature_facing, "variant_count": doc.color_variant_count,
		"tile_period": doc.tile_period, "terrain_family": doc.terrain_family}


## Opens RenderCategoryPopup seeded with `path`'s current fields.
func _on_fs_render_category_requested(path: String, at: Vector2) -> void:
	_editing_render_category_key = path
	var cur := _read_render_category(path)
	_render_category_popup.edit(String(cur["category"]), String(cur["facing"]), int(cur["variant_count"]),
		int(cur["tile_period"]), String(cur["terrain_family"]), at)


## A file row was dragged onto a different category section (see FileSystemPanel.
## render_category_drop_requested) -- the drag itself carries no facing/variant-count choice, so a
## drop landing in Creature preserves whatever facing/color_variant_count was already stored
## (possibly none) rather than inventing one; RenderCategoryPopup's own "never silently invent a
## facing the user didn't see highlighted" rule (see that file's _on_category_pressed) applies even
## harder here, since drag-drop shows no facing/variant UI at all. Leaving Creature always clears
## both -- they're only meaningful while categorized there.
func _on_fs_category_drop(path: String, category: String) -> void:
	var facing := ""
	var variant_count := 0
	var tile_period := 0
	var terrain_family := ""
	if category == AssetClassNaming.RENDER_CATEGORY_CREATURE:
		var cur := _read_render_category(path)
		facing = String(cur["facing"])
		variant_count = int(cur["variant_count"])
	elif category == AssetClassNaming.RENDER_CATEGORY_TERRAIN:
		var cur := _read_render_category(path)
		# A previous tile_period survives a drag-drop into Terrain (same "preserve whatever was
		# already stored" rule as Creature's facing/variant_count above); a period of 0 (never set,
		# or dropped from a non-terrain category) falls back to the popup's own default rather than
		# leaving 0 -- Atlas Export skips a terrain asset with no period entirely (see
		# AtlasExportCoordinator.run_export), so drag-drop alone should never silently create one.
		tile_period = int(cur["tile_period"]) if int(cur["tile_period"]) > 0 else RenderCategoryPopup._DEFAULT_PERIOD
		terrain_family = String(cur["terrain_family"])
	_apply_render_category(path, category, facing, variant_count, tile_period, terrain_family)


## Same persistence pattern as _on_fs_rename/_on_fs_delete/_on_fs_duplicate above: mutate the store
## directly (or the live doc), then _mark_dirty() -- the debounced flush writes the WHOLE store, so
## an out-of-band mutation to a non-active asset persists for free on the next tick even though
## _write_current only explicitly re-serializes _current_key. No _doc.emit_changed() -- this metadata
## has no on-canvas visual effect, same as the layer color-tag.
##
## ONLY the currently-open branch takes an undo entry. The else-branch edits a DIFFERENT
## AssetDocument, and pushing a foreign document's JSON onto the open document's stack would make
## the next Ctrl+Z stamp that other asset over whatever is on screen.
func _apply_render_category(path: String, category: String, facing: String, variant_count: int = 0,
		tile_period: int = 0, terrain_family: String = "") -> void:
	if path == _current_key:
		_ctx.record_change()
		_doc.render_category = category
		_doc.creature_facing = facing
		_doc.color_variant_count = variant_count
		_doc.tile_period = tile_period if category == AssetClassNaming.RENDER_CATEGORY_TERRAIN else _doc.tile_period
		_doc.terrain_family = terrain_family
	else:
		var doc := _store.materialize(path)
		if doc == null:
			DebugLog.line("[fs] render category FAILED -- %s no longer exists" % path)
			return
		doc.render_category = category
		doc.creature_facing = facing
		doc.color_variant_count = variant_count
		if category == AssetClassNaming.RENDER_CATEGORY_TERRAIN:
			doc.tile_period = tile_period
		doc.terrain_family = terrain_family
		_store.serialize(path, doc)
	_mark_dirty()
	DebugLog.line("[fs] render category -> %s: %s" % [path, category if not category.is_empty() else "(none)"])
	_refresh_filesystem()  # section/badge need to repaint immediately


func _on_render_category_committed(category: String, facing: String, variant_count: int,
		tile_period: int, terrain_family: String) -> void:
	var path := _editing_render_category_key
	_editing_render_category_key = ""
	if path.is_empty():
		return
	_apply_render_category(path, category, facing, variant_count, tile_period, terrain_family)


func _on_render_category_cancelled() -> void:
	_editing_render_category_key = ""


func _projects_dir() -> String:
	return Settings.get_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_PROJECTS_DIR, SettingsKeys.DEFAULT_PROJECTS_DIR)


func _store_path() -> String:
	return Settings.get_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_STORE_PATH, SettingsKeys.DEFAULT_STORE_PATH)


func _target_dir() -> String:
	return Settings.get_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, SettingsKeys.DEFAULT_ATLAS_TARGET_DIR)


func _ensure_dir(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		DirAccess.make_dir_recursive_absolute(path)
