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
const SECTION_TAGS := &"tags"
const SECTION_ATLAS := &"atlas"
const SECTION_SHADER_TILE := &"shader_tile"

# --- editor -----------------------------------------------------------------
const EDITOR_LAST_DOCUMENT := &"last_document"   # String — path of the last opened .svgart
const EDITOR_ADD_SHAPE := &"add_shape"           # int (ShapeTypes.Type) — last shape picked for Add
const EDITOR_CURVE_SNAP := &"curve_snap"         # bool — snap dragged handles to the grid
const EDITOR_BORDER_STYLE := &"border_style"     # int — last border style id picked as active

# --- grid -------------------------------------------------------------------
const GRID_DEFAULT_CELLS := &"default_cells"     # int — new-canvas size in cells (square)
const GRID_PX_PER_CELL := &"px_per_cell"         # int — exported pixels per grid cell

# --- export -----------------------------------------------------------------
const EXPORT_TARGET_DIR := &"target_dir"         # String — base folder for SVG export
const EXPORT_LAST_SUBFOLDER := &"last_subfolder" # String — last chosen asset subfolder
const EXPORT_CURVED_FACES := &"curved_faces"     # bool — default for new docs: faces follow curved edges

# --- ui ---------------------------------------------------------------------
const UI_PAINT_COLOR := &"paint_color"           # Color — current paint color
const UI_GRADIENT_TEMPLATE := &"gradient_template" # Dictionary — FaceGradient.to_json() of the "paint next" template
const UI_CANVAS_CELL_PX := &"canvas_cell_px"     # int — on-screen px per grid cell (zoom base)
const UI_WINDOW_SIZE := &"window_size"           # Vector2i — main window size (windowed mode)
const UI_WINDOW_POSITION := &"window_position"   # Vector2i — main window position (windowed mode)
const UI_WINDOW_MAXIMIZED := &"window_maximized" # bool — main window was maximized at last close
const UI_DOCK_EXPANDED_PREFIX := "dock_expanded_" # + section slug — bool per collapsible DockSection
const UI_TILE_GRID_ENABLED := &"tile_grid_enabled"  # bool — show the Tile Grid boundary overlay
const UI_TILE_GRID_SCALE := &"tile_grid_scale"      # int — highlighted tile size in cells (TileGrid.SCALES)
const UI_PREVIEW_NEAREST_FILTER := &"preview_nearest_filter" # bool — nearest-neighbor sampling for Preview dock tiles
const UI_PREVIEW_CRISP_EDGES := &"preview_crisp_edges" # bool — hard alpha-threshold pass for Preview dock tiles

# --- debug ------------------------------------------------------------------
const DEBUG_LOG_ENABLED := &"log_enabled"        # bool — auto-logging on/off

# --- texture ------------------------------------------------------------------
const TEXTURE_LIBRARY_PATH := &"library_path"    # String — path to the texture_library.json
const TEXTURE_ACTIVE_RECIPE := &"active_recipe"  # int — last recipe id picked for painting
const TEXTURE_PANEL_COLUMNS := &"panel_columns"  # int — shared display columns (1 = list)
const TEXTURE_PANEL_SIZE := &"panel_size"        # int (TexturePanel.Size) — shared thumbnail size

# --- border -------------------------------------------------------------------
const BORDER_LIBRARY_PATH := &"library_path"     # String — path to the border_styles.json

# --- tags ---------------------------------------------------------------------
const TAG_SCHEMA_PATH := &"schema_path"          # String — path to the tag_schema.json

# --- atlas ----------------------------------------------------------------------
const ATLAS_TARGET_DIR := &"target_dir"          # String — output dir for atlas pages + manifest
const ATLAS_PAGE_SIZE := &"page_size"            # int — max square atlas page dimension, px

# --- shader tile --------------------------------------------------------------
const SHADER_TILE_LIBRARY_PATH := &"library_path"     # String — path to the shader_tile_library.json

# --- Project defaults (not keys; convenience for getters) -------------------
const DEFAULT_TARGET_DIR := "C:/Users/User/Documents/Godot/stronghold/assets"
const DEFAULT_PROJECTS_DIR := "C:/Users/User/Documents/Godot/svg-editor/projects"
const DEFAULT_GRID_CELLS := 32
const DEFAULT_PX_PER_CELL := 16
const DEFAULT_PAINT_COLOR := Color(0.55, 0.7, 0.9, 1.0)
const DEFAULT_CANVAS_CELL_PX := 24
const DEFAULT_CURVE_SNAP := false
const DEFAULT_CURVED_FACES := true
const DEFAULT_TILE_GRID_ENABLED := false
const DEFAULT_TILE_GRID_SCALE := 16
const DEFAULT_PREVIEW_NEAREST_FILTER := false
const DEFAULT_PREVIEW_CRISP_EDGES := false
const DEFAULT_TEXTURE_LIBRARY_PATH := "C:/Users/User/Documents/Godot/stronghold/assets/textures/texture_library.json"
const DEFAULT_BORDER_LIBRARY_PATH := "C:/Users/User/Documents/Godot/stronghold/assets/textures/border_styles.json"
const DEFAULT_TAG_SCHEMA_PATH := "C:/Users/User/Documents/Godot/stronghold/assets/textures/tag_schema.json"
const DEFAULT_PREVIEW_ZOOM := 1
const DEFAULT_PREVIEW_RINGS := 0
const DEFAULT_PREVIEW_SCALE := 1
const DEFAULT_TEXTURE_PANEL_COLUMNS := 1          # list view
const DEFAULT_TEXTURE_PANEL_SIZE := 2             # TexturePanel.Size.LARGE
const DEFAULT_ATLAS_TARGET_DIR := "C:/Users/User/Documents/Godot/stronghold/assets/atlas"
const DEFAULT_ATLAS_PAGE_SIZE := 4096
const DEFAULT_SHADER_TILE_LIBRARY_PATH := "C:/Users/User/Documents/Godot/stronghold/assets/textures/shader_tile_library.json"
