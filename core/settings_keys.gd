class_name SettingsKeys
## Centralized StringName constants for every Settings section/key, plus a few project
## default values. Never hardcode a settings string elsewhere (see CLAUDE.md
## "No Hardcoded Strings").

# --- Sections ---------------------------------------------------------------
const SECTION_EDITOR := &"editor"
const SECTION_UI := &"ui"
const SECTION_GRID := &"grid"
const SECTION_EXPORT := &"export"
const SECTION_DEBUG := &"debug"
const SECTION_INPUT := &"input"               # keyboard bindings; keys are ShortcutActions ids (dynamic)
const SECTION_TEXTURE := &"texture"
const SECTION_ATLAS := &"atlas"

# --- editor -----------------------------------------------------------------
const EDITOR_LAST_DOCUMENT := &"last_document"   # String — store key of the last opened asset
const EDITOR_BOOT_PENDING := &"boot_pending"       # bool — set while the last asset is opening; still set next launch = that open crashed or hung
const EDITOR_ADD_SHAPE := &"add_shape"           # int (ShapeTypes.Type) — last shape picked for Add
const EDITOR_STORE_PATH := &"store_path"         # String — override for AssetStoreIO's store file (tests only; real app uses DEFAULT_STORE_PATH)
const EDITOR_PROJECTS_DIR := &"projects_dir"     # String — override for the projects dir (tests only; real app uses DEFAULT_PROJECTS_DIR)
const EDITOR_LAST_SVG_DIR := &"last_svg_dir"     # String — dir the Open-SVG file picker reopens in
const EDITOR_LAST_IMAGE_DIR := &"last_image_dir"  # String — dir the Trace Image "Open..." file picker reopens in

# --- grid -------------------------------------------------------------------
const GRID_PX_PER_CELL := &"px_per_cell"         # int — exported pixels per grid cell

# --- export -----------------------------------------------------------------
const EXPORT_CURVED_FACES := &"curved_faces"     # bool — default for new docs: faces follow curved edges

# --- ui ---------------------------------------------------------------------
const UI_PAINT_COLOR := &"paint_color"           # Color — current paint color
const UI_RECENT_COLORS := &"recent_colors"       # PackedStringArray — recent-colors history (8-char rgba hex, most-recent-first)
const UI_GRADIENT_KIND := &"gradient_kind"       # int (FaceGradient.Kind) — which kind (Linear/Radial) the Gradient brush paints next
const UI_CANVAS_CELL_PX := &"canvas_cell_px"     # int — on-screen px per grid cell (zoom base)
const UI_WINDOW_SIZE := &"window_size"           # Vector2i — main window size (windowed mode)
const UI_WINDOW_POSITION := &"window_position"   # Vector2i — main window position (windowed mode)
const UI_WINDOW_MAXIMIZED := &"window_maximized" # bool — main window was maximized at last close
const UI_DOCK_EXPANDED_PREFIX := "dock_expanded_" # + section slug — bool per collapsible DockSection
const UI_DOCK_COLUMN_VISIBLE_PREFIX := "dock_column_visible_" # + column slug — bool, whole-column ribbon hide (independent of DockSection's own collapse)
const UI_TILE_GRID_ENABLED := &"tile_grid_enabled"  # bool — show the Tile Grid boundary overlay
const UI_TILE_GRID_SCALE := &"tile_grid_scale"      # int — highlighted tile size in cells (TileGrid.SCALES)

const UI_VIEW_SHOW_GRID := &"view_show_grid"                   # bool — grid lines visible (View Options panel)
const UI_VIEW_SHOW_EDGES := &"view_show_edges"                 # bool — edge outlines visible (View Options panel)
const UI_VIEW_SHOW_VERTICES := &"view_show_vertices"           # bool — vertex handles visible; AND-gated with tool-driven auto-show
const UI_VIEW_SHOW_CURVE_HANDLES := &"view_show_curve_handles" # bool — bezier curve handles visible (View Options panel)
const UI_VIEW_GRADIENT_ANGLE_SNAP := &"view_gradient_angle_snap" # bool — gradient p1 handle drag snaps to a fixed increment (GradientSnapPanel)
const UI_CURVE_ANGLE_SNAP := &"curve_angle_snap"               # bool — curve bend handle drag snaps to a fixed increment (CurveKindPanel), opt-in
const UI_CURVE_HANDLE_DECIMAL_GRID := &"curve_handle_decimal_grid" # bool — curve bend handle drag rounds to the nearest 0.1 cell (CurveKindPanel), on by default
const UI_HANDLE_ANGLE_SNAP_DEG := &"handle_angle_snap_deg"     # int — the shared increment both of the above snap to (the bottom dock's angle picker)
const UI_GRADIENT_HANDLES_TRANSPARENT := &"gradient_handles_transparent"               # bool — gradient axis handles rest fully invisible instead of dimmed (Gradient panel checkbox)
const UI_GRADIENT_HANDLES_TRANSPARENT_ON_APPROACH := &"gradient_handles_transparent_on_approach" # bool — cursor approach no longer solidifies the handles, they stay at rest alpha (Gradient panel checkbox)
const UI_GRADIENT_USE_GRADIENT := &"gradient_use_gradient"     # bool — boot-time-only default for the Gradient header's "Use Gradient" checkbox; real state always follows the selected shape(s)
const UI_LAYERS_PANEL_STATE := &"layers_panel_state"           # Dictionary — asset key -> LayersPanel expand/select state, see LayersPanel.set_asset_key
const UI_LAYERS_VIEW_MODE := &"layers_view_mode"               # int — LayersViewBar.Mode: shape rows (LIST) or thumbnail tiles (GRID), see .claude/docs/LAYERS_PANEL.md "Grid view"
const UI_LAYERS_TILE_SIZE := &"layers_tile_size"               # int px — grid view's target tile side (used while Columns = Auto, see TileFlow)
const UI_LAYERS_TILE_COLUMNS := &"layers_tile_columns"         # int — grid view's tiles per row, 0 = Auto
const UI_LAYERS_TILE_RELATIVE := &"layers_tile_relative"       # bool — grid view's relative scale: a layer's tiles share one scale (its largest unit fills its tile)
const UI_DOCK_WIDTH_PREFIX := "dock_width_"                    # + column slug — int px, a dock column's dragged width (DockResizeHandle)
const UI_CHAIN_SELECT_ANGLE_DEG := &"chain_select_angle_deg"   # int — EditTool double-click chain-select corner-turn threshold (ChainSelectAnglePanel)
const UI_CURVE_DEFAULT_KIND := &"curve_default_kind"           # int — EdgeData.CurveKind a fresh bend settles into (CurveKindPanel); only QUAD/CUBIC are ever stored
const UI_VIEW_SHOW_DECIMAL_GRID := &"view_show_decimal_grid"   # bool — 0.1-cell decimal sub-grid overlay + snap visible (View Options panel)
const UI_VIEW_SHOW_SEAMS := &"view_show_seams"                 # bool — compound seams at full strength in the edge wireframe; off dims them (View Options panel)
const UI_HULL_DELETES := &"hull_deletes"                       # bool — Hull's sticky right-click mode: replace the originals (default true) or keep them under a backdrop hull (TOPOLOGY_OPS.md "Hull")
const UI_GROW_DELETES := &"grow_deletes"                      # bool — Grow's sticky right-click mode: also delete the shapes it grows over (TOPOLOGY_OPS.md "Grow")
const UI_SIMPLIFY_STRENGTH := &"simplify_strength"            # int — grid Simplify's last APPLIED strength (0..100 %), seeded into ShapeSimplifyPanel on a fresh open; default ShapeSimplify.DEFAULT_STRENGTH, see .claude/docs/SIMPLIFY.md
const UI_SUBTRACT_MIN_AREA_MILLI := &"subtract_min_area_milli"        # int — Subtract's last APPLIED min area * 1000 (SUBTRACT.md); seeds the slider on open
const UI_SUBTRACT_Z_MIN_AREA_MILLI := &"subtract_z_min_area_milli"    # int — the same for Subtract Z (its own floor)
const UI_FIT_DETAIL := &"fit_detail"                                  # int — Fit Canvas's last APPLIED detail (0..100), seeds the "amt" slider on open
const UI_TRACE_COLORS := &"trace_colors"                       # int — Trace Image's last colour count (RASTER_TRACE.md), seeded into TraceImagePanel on open
const UI_TRACE_SMOOTH_MILLI := &"trace_smooth_milli"           # int — Trace Image's smoothness (fit tolerance, working px) * 1000 (Settings has no float getter/setter)
const UI_TRACE_MIN_AREA := &"trace_min_area"                   # int — Trace Image's min detail: components under this many working px merge away
const UI_TRACE_DROP_BG := &"trace_drop_bg"                     # bool — Trace Image drops the border-touching background colour (default true)
const UI_TRACE_SIDE := &"trace_side"                           # int — Trace Image's working size: the longest side the image is traced at, px (256 / 384 / 512)
const UI_OUTLINE_DEFAULT_WIDTH_MILLI := &"outline_default_width_milli" # int — ctx.outline_default_width * 1000 (Settings has no float getter/setter), sticky across ShapeOutlinePanel opens; grid cells (units), see .claude/docs/SHAPE_OUTLINES.md
const UI_OUTLINE_DEFAULT_ALIGN := &"outline_default_align"       # int — FaceData.OutlineAlign a fresh Outline starts as (ShapeOutlinePanel)
const UI_OUTLINE_DEFAULT_JOIN := &"outline_default_join"         # int — FaceData.OutlineJoin a fresh Outline starts as (ShapeOutlinePanel)
const UI_OUTLINE_DEFAULT_COLOR := &"outline_default_color"       # Color — a fresh Outline's colour (ShapeOutlinePanel)
const UI_LINE_DEFAULT_WIDTH_MILLI := &"line_default_width_milli" # int — ctx.line_default_width * 1000, sticky across LineTool sessions (grid cells), see .claude/docs/LINES.md
const UI_LINE_DEFAULT_JOIN := &"line_default_join"             # int — FaceData.OutlineJoin a fresh Line starts as
const UI_LINE_DEFAULT_CAP := &"line_default_cap"               # int — LineData.LineCap a fresh Line starts as
const UI_LINE_DEFAULT_COLOR := &"line_default_color"           # Color — a fresh Line's colour

# --- debug ------------------------------------------------------------------
const DEBUG_LOG_ENABLED := &"log_enabled"        # bool — auto-logging on/off
const DEBUG_VERBOSE_LOG_ENABLED := &"verbose_log_enabled" # bool — extra-detail logging on top of log_enabled, off by default

# --- texture ------------------------------------------------------------------
const TEXTURE_LIBRARY_PATH := &"library_path"    # String — path to the texture_library.json
const TEXTURE_ACTIVE_PATTERN_RECIPE := &"active_pattern_recipe"  # int — last recipe id armed for the hand-painted texture link (Textures column's own top trigger, see ui/texture_apply_bar.gd)
const TEXTURE_PANEL_COLUMNS := &"panel_columns"  # int — shared display columns (1 = list)
const TEXTURE_PANEL_SIZE := &"panel_size"        # int (TexturePanel.Size) — shared thumbnail size

# --- atlas ----------------------------------------------------------------------
const ATLAS_TARGET_DIR := &"target_dir"          # String — output dir for atlas pages + manifest
const ATLAS_PAGE_SIZE := &"page_size"            # int — max square atlas page dimension, px
const ATLAS_RES_PATH_PREFIX := &"res_path_prefix" # String — res://-relative mount point of ATLAS_TARGET_DIR as seen from inside the GAME project; baked into generated static_assets.gd/dynamic_assets.gd's preload() paths (see AssetClassWriter) since it can't be derived from the absolute target_dir

# --- Project defaults (not keys; convenience for getters) -------------------
const DEFAULT_PROJECTS_DIR := "C:/Users/User/Documents/Godot/svg-editor/projects"
## The single asset store file (see AssetStore/AssetStoreIO).
const DEFAULT_STORE_PATH := "C:/Users/User/Documents/Godot/svg-editor/projects/library.svgartdb"
const DEFAULT_PX_PER_CELL := 16
const DEFAULT_PAINT_COLOR := Color(0.55, 0.7, 0.9, 1.0)
const DEFAULT_CANVAS_CELL_PX := 24
const DEFAULT_CURVED_FACES := true
const DEFAULT_TILE_GRID_ENABLED := false
const DEFAULT_TILE_GRID_SCALE := 16

const DEFAULT_VIEW_SHOW_GRID := true
const DEFAULT_VIEW_SHOW_EDGES := true
const DEFAULT_VIEW_SHOW_VERTICES := false
const DEFAULT_VIEW_SHOW_CURVE_HANDLES := true
const DEFAULT_VIEW_GRADIENT_ANGLE_SNAP := true
const DEFAULT_CURVE_ANGLE_SNAP := false           # opt-in -- curve handles have always snapped unconditionally to the decimal grid, see CLAUDE.md "Decimal (0.1) sub-grid"
const DEFAULT_CURVE_HANDLE_DECIMAL_GRID := true   # the long-standing unconditional behavior, now a CurveKindPanel checkbox the user can turn off for free handle placement
const DEFAULT_HANDLE_ANGLE_SNAP_DEG := 15         # matches the fixed step gradient angle snap always used before this became adjustable
const DEFAULT_VIEW_SHOW_DECIMAL_GRID := true
const DEFAULT_VIEW_SHOW_SEAMS := false  # dimmed: the wireframe reads as the shapes' outlines
const DEFAULT_GRADIENT_HANDLES_TRANSPARENT := false
const DEFAULT_GRADIENT_HANDLES_TRANSPARENT_ON_APPROACH := false
const DEFAULT_GRADIENT_USE_GRADIENT := false
const DEFAULT_CHAIN_SELECT_ANGLE_DEG := 45
const DEFAULT_CURVE_DEFAULT_KIND := 1             # EdgeData.CurveKind.QUAD — the single-midpoint-handle bend every drag has always produced
const DEFAULT_OUTLINE_DEFAULT_WIDTH_MILLI := 300  # 0.3 cells -- the Layer Outline's own default width
const DEFAULT_TRACE_COLORS := 12  # Trace Image (RASTER_TRACE.md): flat cartoon art reads best around a dozen colours
const DEFAULT_TRACE_SMOOTH_MILLI := 750  # 0.75 working px of fit tolerance
const DEFAULT_TRACE_MIN_AREA := 6  # working px; smaller components merge into a neighbour
const DEFAULT_TRACE_SIDE := 384  # the longest side the image is traced at
const DEFAULT_OUTLINE_DEFAULT_ALIGN := 2           # FaceData.OutlineAlign.OUTSIDE -- a fresh outline grows outward until the user picks otherwise
const DEFAULT_OUTLINE_DEFAULT_JOIN := 0            # FaceData.OutlineJoin.MITER
const DEFAULT_OUTLINE_DEFAULT_COLOR := Color.BLACK
const DEFAULT_LINE_DEFAULT_WIDTH_MILLI := 300    # 0.3 cells
const DEFAULT_LINE_DEFAULT_JOIN := 0              # FaceData.OutlineJoin.MITER
const DEFAULT_LINE_DEFAULT_CAP := 0               # LineData.LineCap.BUTT
const DEFAULT_LINE_DEFAULT_COLOR := Color.BLACK
const DEFAULT_TEXTURE_LIBRARY_PATH := "C:/Users/User/Documents/Godot/stronghold/assets/textures/texture_library.json"
const DEFAULT_LAYERS_VIEW_MODE := 0               # LayersViewBar.Mode.LIST
const DEFAULT_LAYERS_TILE_SIZE := 56
const DEFAULT_LAYERS_TILE_COLUMNS := 0            # Auto
const DEFAULT_TEXTURE_PANEL_COLUMNS := 1          # list view
const DEFAULT_TEXTURE_PANEL_SIZE := 2             # TexturePanel.Size.LARGE
const DEFAULT_ATLAS_TARGET_DIR := "C:/Users/User/Documents/Godot/stronghold/assets/atlas"
const DEFAULT_ATLAS_PAGE_SIZE := 4096
const DEFAULT_ATLAS_RES_PATH_PREFIX := "res://assets/atlas/"
