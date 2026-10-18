class_name AssetDocument
extends RefCounted
## The editable asset model: the SRP-split stores (vertices/edges/faces/layers/lines) + metadata.
## Coordinator only — mutation logic lives in TopologyOps (pure). Emits `changed` so the canvas
## and panels refresh. The JSON form here is reused for BOTH file IO (DocumentIO) and undo
## snapshots — one serialization path; assets are small so deep-copying via JSON is cheap.

signal changed

## `kind` values. "" (not "grid") is the grid model, so a grid document can leave `kind` out of its
## stored dict entirely (see `to_json`).
const KIND_GRID := ""
const KIND_SVG := "svg"

## Stamped on every save. Bump it whenever the stored shape changes, and migrate the stored assets
## once in the same change (CLAUDE.md "No legacy code") -- `from_json` only ever reads the current
## format. The per-version history lives in git.
const FORMAT_VERSION := 59

var name: String = "untitled"
## 0 = freeform/infinite canvas — export size is auto-computed from geometry (see ExportBounds).
## >0 = a fixed exact period in cells, for seamless-tileable assets (floor/wall textures) that need
## a known, game-aligned repeat size — export, the tiling ghost preview and the shape-drop clamp all
## use it.
var tile_period: int = 0
const MAX_TILE_PERIOD: int = 1024  ## loaded `tile_period` bound (real tiles are 8..256)
const MAX_PX_PER_CELL: int = 4096
const MAX_COLOR_VARIANTS: int = 64

var px_per_cell: int = SettingsKeys.DEFAULT_PX_PER_CELL
var curved_faces: bool = SettingsKeys.DEFAULT_CURVED_FACES
## "" (uncategorized -- skipped by Atlas Export's codegen) / "prop" / "wind_plant" / "fx" /
## "creature" -- set via the FileSystem dock's right-click "Render Category…" popup
## (RenderCategoryPopup). See AssetClassNaming's RENDER_CATEGORY_* consts.
var render_category: String = ""
## "" (unset) / "n"/"e"/"s"/"w" -- a fixed 4-way picker, never free text, only meaningful when
## render_category == "creature". A creature's grouping "family" (for codegen) is derived from its
## own asset `name` instead of a separate stored field -- see AssetClassNaming.creature_family_from_name.
var creature_facing: String = ""
## 0/1 = no color variants baked. >1 = how many color-variant siblings Atlas Export bakes for this
## asset (only meaningful when render_category == "creature" AND at least one face is tint_target --
## see FaceData.tint_target / .claude/docs/CREATURE_COLOR_VARIANTS.md).
var color_variant_count: int = 0
## "" = terrain family is implicit (the asset's own name). Non-empty -- an explicit grouping key so
## several terrain assets (e.g. "grass_a", "grass_b") bake as sibling variants of one game-side
## TerrainAssets row instead of each its own singleton (only meaningful when render_category ==
## "terrain") -- see AssetClassNaming.terrain_family_of, .claude/docs/TERRAINS.md.
var terrain_family: String = ""
## "" = the grid model (points/edges/faces on the 0.1 grid). "svg" = the SVG model, held in `svg`
## below, with the topology stores left empty. See .claude/docs/SVG_ASSETS.md. Peeked straight off the raw stored dict by
## AssetStore._walk, the same no-materialize idiom it already uses for `render_category`.
var kind: String = KIND_GRID
## The SVG node tree, non-null only while `kind == "svg"`. Metadata that is genuinely about the
## ASSET rather than the model -- name, render_category, tile_period, creature_facing,
## terrain_family, color_variant_count, px_per_cell, reference -- stays on this document and applies
## to both kinds, which is why Atlas Export needs no per-kind branch past its two geometry calls.
var svg: SvgTree = null


var vertices := VertexStore.new()
var edges := EdgeStore.new()
var faces := FaceStore.new()
var layers := LayerStore.new()
## Standalone open paths (Lines, .claude/docs/LINES.md) -- a fifth topology store. Each Line's own
## vertices/edges live in `vertices`/`edges` above like any face's; this store holds only the chain
## + outline metadata a face has no room for.
var lines := LineStore.new()
var reference := ReferenceImage.new()


func _init() -> void:
	if layers.count() == 0:
		layers.add()  # a document always has at least one layer


## True for an SVG-model document. Guarded on `svg != null` as well as the tag so a malformed entry
## (kind set, tree missing) degrades to a harmless empty grid doc instead of null-dereferencing
## everywhere downstream.
func is_svg() -> bool:
	return kind == KIND_SVG and svg != null


## Switches this document to the SVG model, creating an empty tree. Callers own the undo push.
func make_svg() -> void:
	kind = KIND_SVG
	if svg == null:
		svg = SvgTree.new()


func emit_changed() -> void:
	changed.emit()


## `kind`/`svg` are written only for an SVG document and `lines` only when there is one, so adding
## either never shifts an untouched asset's stored dict (its AssetStore.content_hash, and so its Atlas
## Export cache entry).
func to_json() -> Dictionary:
	var d := {
		"version": FORMAT_VERSION,
		"name": name,
		"tile_period": tile_period,
		"px_per_cell": px_per_cell,
		"curved_faces": curved_faces,
		"render_category": render_category,
		"creature_facing": creature_facing,
		"color_variant_count": color_variant_count,
		"terrain_family": terrain_family,
		"vertices": vertices.to_json(),
		"edges": edges.to_json(),
		"faces": faces.to_json(),
		"layers": layers.to_json(),
		"reference": reference.to_json(),
	}
	if kind != KIND_GRID:
		d["kind"] = kind
		d["svg"] = svg.to_json() if svg != null else {}
	if lines.count() > 0:
		d["lines"] = lines.to_json()
	return d


## Reads a current-format document (see FORMAT_VERSION). A key no field reads is ignored.
func from_json(d: Dictionary) -> void:
	name = String(d.get("name", "untitled"))
	# Bounded at the file boundary: a damaged value must not become a per-frame freeze (tile_period), a divide by zero
	# (px_per_cell) or a thousand colour bakes (color_variant_count).
	tile_period = clampi(int(d.get("tile_period", 0)), 0, MAX_TILE_PERIOD)
	px_per_cell = clampi(int(d.get("px_per_cell", SettingsKeys.DEFAULT_PX_PER_CELL)), 1, MAX_PX_PER_CELL)
	curved_faces = bool(d.get("curved_faces", false))
	render_category = String(d.get("render_category", ""))
	creature_facing = String(d.get("creature_facing", ""))
	color_variant_count = clampi(int(d.get("color_variant_count", 0)), 0, MAX_COLOR_VARIANTS)
	terrain_family = String(d.get("terrain_family", ""))
	kind = String(d.get("kind", KIND_GRID))
	svg = null
	if kind == KIND_SVG:
		svg = SvgTree.new()
		svg.from_json(d.get("svg", {}))
	vertices.from_json(d.get("vertices", {}))
	edges.from_json(d.get("edges", {}))
	faces.from_json(d.get("faces", {}))
	layers.from_json(d.get("layers", {}))
	lines.from_json(d.get("lines", {}))
	if layers.count() == 0:
		layers.add()
	reference = ReferenceImage.new()
	reference.from_json(d.get("reference", {}))


## Deep snapshot for undo/redo (reuses the JSON form — simplest correct path for small assets).
func snapshot() -> Dictionary:
	return to_json()


func restore(snap: Dictionary) -> void:
	from_json(snap)


func is_freeform() -> bool:
	return tile_period <= 0


## True when nothing is drawn: no SVG node for an SVG asset, no vertex for a grid one (so stray
## vertices/edges still count as work). Metadata and the reference image are ignored. The one
## definition of an "empty asset" -- a blank is deleted outright instead of going to the Recycle Bin
## (AssetStore.trash, .claude/docs/RECYCLE_BIN.md).
func is_blank() -> bool:
	if is_svg():
		return svg.is_empty()
	return vertices.size() == 0
