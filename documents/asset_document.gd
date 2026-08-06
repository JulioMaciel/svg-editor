class_name AssetDocument
extends RefCounted
## The editable asset model: the four SRP-split stores (vertices/edges/faces/layers) + metadata.
## Coordinator only — mutation logic lives in TopologyOps (pure). Emits `changed` so the canvas
## and panels refresh. The JSON form here is reused for BOTH file IO (DocumentIO) and undo
## snapshots — one serialization path; assets are small so deep-copying via JSON is cheap.

signal changed

const FORMAT_VERSION := 34  # 34: Outline system redesign -- EdgeData.style (the live link to an
# OutlineStyle) is removed outright; a template is now applied as a one-shot field copy ("Set
# Outline" on a Layers-panel shape row, see TopologyOps.apply_outline_style), never a live link, so
# there's nothing left to link. An old file's "style" key is simply never read again. EdgeData.width/
# OutlineStyle.width also changed meaning, from raw int pixels to a float in grid-cell units (see
# CLAUDE.md "Outline styles") -- this is a genuine SEMANTIC reinterpretation, not just an additive/
# ignorable key (same class of change as v27's vertex-position float-widening): an old integer width
# parses back fine numerically but renders very differently now (test assets only, no migration
# needed, per standing project convention). 33: EdgeData gained `outline_hidden` -- the Layers panel's shape rows
# got a second, narrower per-shape draw toggle next to the existing eye (TopologyOps
# .set_shape_outline_hidden): hides just the boundary/chain edges' stroke, keeping the face's fill
# (and picking) untouched, unlike the existing hide which suppresses the whole shape. An old file
# has no "outline_hidden" key on any edge, falls back to false/outline-visible, no migration code
# needed. 32: GroupData gained `locked` -- a Group row can now be locked, same
# gating Picker already gives a locked layer (see CLAUDE.md "Line groups"); an old file has no
# "locked" key on any group, falls back to false/unlocked, no migration code needed. 31: FaceData gained `group_id` too -- Groups now accept FACE members
# (shapes) alongside EDGE members (lines), mixed freely, same field/idiom as EdgeData's own
# `group_id` from v30 (see CLAUDE.md "Line groups"). An old file has no "group_id" key on any face,
# falls back to -1/ungrouped, no migration code needed. 30: EdgeData gained `group_id`, and the document gained a `groups`
# (GroupStore) table -- a Layers panel Group, a layer child holding multiple standalone lines (see
# CLAUDE.md "Line groups"). An old file has no "group_id" key (falls back to -1/ungrouped) and no
# "groups" key (falls back to an empty store). 29: FaceData/EdgeData gained `hidden`/`name` -- the Layers panel's
# shape rows got their own eye toggle (editor-only draw/pick hide, TopologyOps.set_shape_hidden)
# and rename (TopologyOps.set_shape_name); an old file has neither key, so it falls back to
# visible/unhidden + the auto "Shape N" label, same as a freshly-created face/edge. 28: vertex_elevated removed -- half-cell snap's one-way doc-coordinate
# doubling was replaced by bidirectional Grid Scale Up/Down buttons (TopologyOps.scale_grid_up/
# scale_grid_down, see CLAUDE.md "Grid resolution scale"); an old file's "vertex_elevated" key is
# simply never read again (same treatment as v20/v22's removals). 27: vertex positions became float (VertexStore, Vector2i -> Vector2)
# -- Duplicate & Scale's Free mode can now place genuinely off-grid vertices; every other tool
# still only ever writes whole-integer values. A type widening of an existing key, not a new one --
# old integer-valued JSON parses back identically (float(5) == 5.0), no migration code needed, but
# a real behavior change unlike every other bump below, so flagged explicitly here. See CLAUDE.md
# "Vertices stay integer grid coords, always". 26: the Lighting feature (authoring-time directional
# lights baked into the exported atlas) was fully removed -- `lights` (LightStore) no longer exists
# on this document; an old file's "lights" key is simply never read again (same treatment v20's mirror_on
# removal and v22's mirror_region removal already got). 25: added `lights` (LightStore) -- a
# document-level list of directional authoring-time lights (removed again at 26, above).
# 24: FaceData gained an explicit pattern_recipe id-link (hand-painted
# texture fill -- an id into the game-wide TextureLibrary, tinted by fill, baked into export; see
# CLAUDE.md "Texturized colors") -- an old file has no "pattern_recipe" key, so it falls back to
# -1 (unlinked), same as a freshly-created face. 23: FaceStore/EdgeStore gained an explicit "order" array (paint
# z-order within a layer, for per-shape bring-to-front/send-to-back/forward/backward) -- an old
# file has no "order" key, so it falls back to dict insertion order (its de-facto order already).
# 22: mirror_region removed from the persisted format entirely -- Mirror
# mode's region is now transient session state (ToolContext.mirror_region), never saved; an old
# file's mirror_region key is simply never read again (same treatment as v20's mirror_on removal).
# 21: vertex_elevated added (see CLAUDE.md "Half-cell vertex snap") -- old files default to false,
# i.e. their native (un-doubled) coordinate space, unchanged. 20: mirror_on removed -- mirror is on
# exactly when mirror_region is valid, no separate flag (see mirror_active()); an old file's
# mirror_on key is simply never read again. 19: mirror_region (Rect2i, grid cells) added -- old
# files default to an empty/undrawn region. 18: canvas_cells -> tile_period (0 = freeform/infinite
# canvas, export bbox-derived from geometry; >0 = fixed exact period, byte-identical to the old
# fixed-canvas export). Deliberately NOT migrated from legacy canvas_cells — every pre-existing file
# reopens freeform; a real tile asset needs tile_period re-declared once via SettingsDialog.

var name: String = "untitled"
## 0 = freeform/infinite canvas — export size is auto-computed from geometry (see ExportBounds).
## >0 = a fixed exact period in cells, for seamless-tileable assets (floor/wall textures) that need
## a known, game-aligned repeat size — export/tiling-ghost-preview/shape-drop-clamp all use it
## exactly like the old fixed canvas_cells did.
var tile_period: int = 0
var px_per_cell: int = SettingsKeys.DEFAULT_PX_PER_CELL
var curved_faces: bool = SettingsKeys.DEFAULT_CURVED_FACES
## One {zoom:int, rings:int} entry per open Preview-dock row — see ui/preview_dock.gd. Always at
## least one entry; from_json seeds a single legacy entry from older single-preview files.
var preview_states: Array[Dictionary] = PreviewDefaults.states_for(PreviewDefaults.DEFAULT_FRAME_CELLS)

var vertices := VertexStore.new()
var edges := EdgeStore.new()
var faces := FaceStore.new()
var layers := LayerStore.new()
var groups := GroupStore.new()
var reference := ReferenceImage.new()


func _init() -> void:
	if layers.count() == 0:
		layers.add()  # a document always has at least one layer


func emit_changed() -> void:
	changed.emit()


func to_json() -> Dictionary:
	return {
		"version": FORMAT_VERSION,
		"name": name,
		"tile_period": tile_period,
		"px_per_cell": px_per_cell,
		"curved_faces": curved_faces,
		"preview_states": preview_states,
		"vertices": vertices.to_json(),
		"edges": edges.to_json(),
		"faces": faces.to_json(),
		"layers": layers.to_json(),
		"groups": groups.to_json(),
		"reference": reference.to_json(),
	}


## A FORMAT_VERSION 12-16 file (the since-removed multi-canvas "Variants" feature) nests its real
## shape one level under "canvases" — flatten canvas 0 only; any further canvases are silently
## dropped (multi-canvas support is gone, re-author them as separate files instead). `tags`/
## `palette` keys from that era are also just ignored here, whether at the top level or inside a
## canvas entry.
func from_json(d: Dictionary) -> void:
	var src: Dictionary = d
	if d.has("canvases"):
		var raw: Array = d.get("canvases", [])
		if raw.size() > 0:
			src = raw[0]
	name = String(d.get("name", "untitled"))
	tile_period = int(src.get("tile_period", 0))  # legacy canvas_cells is intentionally NOT migrated — every pre-existing file reopens freeform; a real tile asset needs tile_period re-declared once via SettingsDialog
	px_per_cell = int(src.get("px_per_cell", SettingsKeys.DEFAULT_PX_PER_CELL))
	curved_faces = bool(src.get("curved_faces", false))  # pre-curve files never bowed their fill
	if src.has("preview_states"):
		var raw_states: Array = src.get("preview_states", [])
		var loaded_states: Array[Dictionary] = []
		for s: Dictionary in raw_states:
			loaded_states.append(s)
		preview_states = loaded_states if loaded_states.size() > 0 else PreviewDefaults.states_for(tile_period if tile_period > 0 else PreviewDefaults.DEFAULT_FRAME_CELLS)
	elif src.has("preview_zoom") or src.has("preview_rings"):
		# pre-multi-preview files (FORMAT_VERSION < 7) had a single scalar zoom/rings pair
		preview_states = [{
			"zoom": int(src.get("preview_zoom", SettingsKeys.DEFAULT_PREVIEW_ZOOM)),
			"rings": int(src.get("preview_rings", SettingsKeys.DEFAULT_PREVIEW_RINGS)),
		}]
	else:
		preview_states = PreviewDefaults.states_for(tile_period if tile_period > 0 else PreviewDefaults.DEFAULT_FRAME_CELLS)
	var vj: Dictionary = src.get("vertices", {})
	var ej: Dictionary = src.get("edges", {})
	var fj: Dictionary = src.get("faces", {})
	var lj: Dictionary = src.get("layers", {})
	vertices.from_json(vj)
	edges.from_json(ej)
	faces.from_json(fj)
	layers.from_json(lj)
	if layers.count() == 0:
		layers.add()
	groups.from_json(src.get("groups", {}))
	reference = ReferenceImage.new()
	reference.from_json(src.get("reference", {}))


## Deep snapshot for undo/redo (reuses the JSON form — simplest correct path for small assets).
func snapshot() -> Dictionary:
	return to_json()


func restore(snap: Dictionary) -> void:
	from_json(snap)


func is_freeform() -> bool:
	return tile_period <= 0
