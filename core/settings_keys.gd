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
const SECTION_BORDER := &"border"
const SECTION_ATLAS := &"atlas"

# --- editor -----------------------------------------------------------------
const EDITOR_LAST_DOCUMENT := &"last_document"   # String — store key of the last opened asset
const EDITOR_ADD_SHAPE := &"add_shape"           # int (ShapeTypes.Type) — last shape picked for Add
const EDITOR_ADD_LIGHT_KIND := &"add_light_kind" # int (LightData.Kind) — last kind picked for Light
const EDITOR_CURVE_SNAP := &"curve_snap"         # bool — snap dragged handles to the grid
const EDITOR_VERTEX_HALF_SNAP := &"vertex_half_snap" # bool — allow vertex drags to land on half-cell positions
const EDITOR_BORDER_STYLE := &"border_style"     # int — last border style id picked as active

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
const UI_PREVIEW_NEAREST_FILTER := &"preview_nearest_filter" # bool — nearest-neighbor sampling for Preview dock tiles
const UI_PREVIEW_CRISP_EDGES := &"preview_crisp_edges" # bool — hard alpha-threshold pass for Preview dock tiles
const UI_VIEW_SHOW_GRID := &"view_show_grid"                   # bool — grid lines visible (View Options panel)
const UI_VIEW_SHOW_EDGES := &"view_show_edges"                 # bool — edge strokes visible (View Options panel)
const UI_VIEW_SHOW_VERTICES := &"view_show_vertices"           # bool — vertex handles visible; AND-gated with tool-driven auto-show
const UI_VIEW_SHOW_CURVE_HANDLES := &"view_show_curve_handles" # bool — bezier curve handles visible (View Options panel)
const UI_VIEW_SHOW_LIGHTS := &"view_show_lights"               # bool — light anchor dots/handles visible (View Options panel)

# --- debug ------------------------------------------------------------------
const DEBUG_LOG_ENABLED := &"log_enabled"        # bool — auto-logging on/off

# --- texture ------------------------------------------------------------------
const TEXTURE_LIBRARY_PATH := &"library_path"    # String — path to the texture_library.json
const TEXTURE_ACTIVE_RECIPE := &"active_recipe"  # int — last recipe id picked for painting
const TEXTURE_ACTIVE_PATTERN_RECIPE := &"active_pattern_recipe"  # int — last recipe id picked for the hand-painted texture link (independent of TEXTURE_ACTIVE_RECIPE — a user can have one active for each mode)
const TEXTURE_PANEL_COLUMNS := &"panel_columns"  # int — shared display columns (1 = list)
const TEXTURE_PANEL_SIZE := &"panel_size"        # int (TexturePanel.Size) — shared thumbnail size

# --- border -------------------------------------------------------------------
const BORDER_LIBRARY_PATH := &"library_path"     # String — path to the border_styles.json

# --- atlas ----------------------------------------------------------------------
const ATLAS_TARGET_DIR := &"target_dir"          # String — output dir for atlas pages + manifest
const ATLAS_PAGE_SIZE := &"page_size"            # int — max square atlas page dimension, px

# --- Project defaults (not keys; convenience for getters) -------------------
const DEFAULT_PROJECTS_DIR := "C:/Users/User/Documents/Godot/svg-editor/projects"
## The single asset store file (see AssetStore/AssetStoreIO) — replaced one-.svgart-file-per-asset.
const DEFAULT_STORE_PATH := "C:/Users/User/Documents/Godot/svg-editor/projects/library.svgartdb"
const DEFAULT_PX_PER_CELL := 16
const DEFAULT_PAINT_COLOR := Color(0.55, 0.7, 0.9, 1.0)
const DEFAULT_CANVAS_CELL_PX := 24
const DEFAULT_CURVE_SNAP := false
const DEFAULT_VERTEX_HALF_SNAP := false
const DEFAULT_CURVED_FACES := true
const DEFAULT_TILE_GRID_ENABLED := false
const DEFAULT_TILE_GRID_SCALE := 16
const DEFAULT_PREVIEW_NEAREST_FILTER := false
const DEFAULT_PREVIEW_CRISP_EDGES := false
const DEFAULT_VIEW_SHOW_GRID := true
const DEFAULT_VIEW_SHOW_EDGES := true
const DEFAULT_VIEW_SHOW_VERTICES := false
const DEFAULT_VIEW_SHOW_CURVE_HANDLES := true
const DEFAULT_VIEW_SHOW_LIGHTS := true
const DEFAULT_TEXTURE_LIBRARY_PATH := "C:/Users/User/Documents/Godot/stronghold/assets/textures/texture_library.json"
const DEFAULT_BORDER_LIBRARY_PATH := "C:/Users/User/Documents/Godot/stronghold/assets/textures/border_styles.json"
const DEFAULT_PREVIEW_ZOOM := 1
const DEFAULT_PREVIEW_RINGS := 0
const DEFAULT_PREVIEW_SCALE := 1
const DEFAULT_TEXTURE_PANEL_COLUMNS := 1          # list view
const DEFAULT_TEXTURE_PANEL_SIZE := 2             # TexturePanel.Size.LARGE
const DEFAULT_ATLAS_TARGET_DIR := "C:/Users/User/Documents/Godot/stronghold/assets/atlas"
const DEFAULT_ATLAS_PAGE_SIZE := 4096
