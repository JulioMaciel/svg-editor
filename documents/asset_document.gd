class_name AssetDocument
extends RefCounted
## The editable asset model: the four SRP-split stores (vertices/edges/faces/layers) + metadata.
## Coordinator only — mutation logic lives in TopologyOps (pure). Emits `changed` so the canvas
## and panels refresh. The JSON form here is reused for BOTH file IO (DocumentIO) and undo
## snapshots — one serialization path; assets are small so deep-copying via JSON is cheap.

signal changed

## `kind` values. "" (not "grid") is the grid model, so every pre-52 file reads back correctly with
## a plain `.get("kind", "")` and no migration pass.
const KIND_GRID := ""
const KIND_SVG := "svg"

const FORMAT_VERSION := 55  # 55: grid-model Holes fully removed. FaceData lost `hole_of` (a second,
# transparent face cutting a cutout through its parent -- minted by the Layers panel's "Add Hole",
# SvgToGrid, Subtract's enclosed cutter and Layer Border's enclosed gaps), along with every cascade,
# "cutting" predicate, bridged canvas draw, bake/picker/filter branch and Layers-panel hole row that
# existed only for it (TopologyOps.add_hole/hole_to_shape/find_holes/cutting_holes_by_parent/
# holes_by_parent, CanvasView._draw_bridged_face_fill, FillTriangulator.with_holes, the old
# .claude/docs/HOLES.md). A face is one loop and nothing else: a region with a hole is now always
# split into hole-free pieces joined as ONE compound shape (RegionBool.split_holes, `part_of` -- see
# .claude/docs/COMPOUND_SHAPES.md "Holes become pieces"), which every former hole producer now does.
# The SVG kind keeps its own subpath holes, untouched. An old file's `hole_of` keys are read RAW by
# `from_json` (`_port_legacy_holes`) and handed to LegacyHolePort, which ports each holed parent to
# pieces -- approximate by design; the store file itself is rewritten only as each asset is next
# saved.
# 54: gained `lines` (LineStore) -- a standalone open path (LineData:
# `chain` of vertex ids, `layer`, `hidden`, `name`, a live-resolved stroke) as a FIFTH topology
# store, sibling to vertices/edges/faces/layers. Its geometry rides on the shared vertex/edge
# stores (chain vertices, chain-segment EdgeData) -- only the store holding the chain + stroke
# metadata is new. See CLAUDE.md's Line standing decision / .claude/docs/LINES.md. Written to the
# stored dict ONLY when doc.lines.count() > 0 (the same sparse convention `kind`/`svg` used at v52,
# below) -- a line-less document, i.e. every asset predating this bump, stays byte-identical, so no
# AssetStore.content_hash / Atlas Export cache entry shifts.
# 53: SvgNode gained `clip_subpaths` -- a clip-path resolved to real
# geometry in the node's own space, which SvgFlatten intersects its output against. Analytic rather
# than routed to the raster fallback on purpose: Figma wraps EVERY export in a root group clipped to
# the artboard rect, so treating a clip as "needs raster" would flag the whole document and throw
# away the crisp SDF for all of it, while intersecting against a clip that contains the art is a
# no-op. Sparse (written only when non-empty), so an unclipped SVG asset serializes identically to
# before, and a grid asset is untouched either way. See .claude/docs/SVG_ASSETS.md.
# 52: AssetDocument gained `kind` (String, default "" = the grid
# points/edges/faces model every existing asset uses) and `svg` (an SvgTree, null unless
# kind == "svg") -- a SECOND asset kind whose model is SVG-shaped (self-contained bezier subpaths
# with their own transform, fill AND stroke, nested groups) instead of shared integer-grid topology,
# for artwork imported from Figma/Illustrator rather than authored on the grid. See
# .claude/docs/SVG_ASSETS.md. Deliberately a field on AssetDocument rather than a second document
# class: `AssetDocument` appears as an explicit type annotation in 155 places across 30 production
# files, so forking it would mean widening every one of them to a shared base. An SVG doc simply
# leaves the four topology stores empty, so every existing consumer that walks `doc.faces` iterates
# zero times and degrades to "draws nothing" rather than breaking. Old files have neither key and
# read back as grid docs, same as every prior bump here.
# 51: AssetDocument gained `terrain_family` (String, default "") --
# an explicit opt-in grouping key for the new "terrain" render_category (AssetClassNaming
# .RENDER_CATEGORY_TERRAIN), read by AssetClassNaming.terrain_family_of when non-empty instead of
# falling back to the asset's own name -- see CLAUDE.md/TERRAINS.md. Old files default to "", same
# as every prior bump here. 50: FaceData gained `use_parent_name` (bool) and LayerData gained
# `force_children_names` (bool) -- opt a shape (or force ALL of a layer's direct shape children)
# into TopologyOps.shape_uses_parent_name's pattern: the shape's display name becomes "<owning
# layer's name> <side-tag suffix>" instead of a hand-typed name, only while the shape actually
# carries a side tag. Old files default both to false, same as every prior bump here.
# 49: LayerData and FaceData gained `side_v` ("", "top", "center",
# "bottom") and `side_r` ("", "inner", "outer") alongside the existing `side` (now explicitly the
# horizontal axis: "", "left", "center", "right") -- 3 independent axis tags instead of 1, so a
# layer/shape can carry a horizontal AND vertical AND radial tag at once (e.g. "top-left"). Old
# files have side_v/side_r "" on every layer/face, same as every prior bump here.
# 48: LayerData and FaceData gained `side` ("", "left", "right") -- an
# explicit Layers-panel side tag (context menu), shown as an icon instead of hand-typed "L"/"R"
# name text. TopologyOps.duplicate_layer/ComponentOps.add_instance prefer it over their old name-
# regex detection when set, falling back to that regex when "" -- old files have it "" on every
# layer/face, same as every prior bump here.
# 47: LayerData gained Component/Instance fields (`component_master`,
# `instance_of`, `instance_root`, `instance_offset`, `instance_flip_h`, `instance_unlocked`,
# `instance_layer_map`/`instance_vertex_map`/`instance_edge_map`, `instance_color_overrides`,
# `instance_vertex_color_overrides`) -- a reusable layer/sub-layer tree (a "Component") can now have
# one or more live-linked "Instance" copies elsewhere in the same asset, kept in sync with the
# master's topology every tool tick the same way a Border stays synced to its parent face
# (ComponentOps.resync_instances, hooked into ToolContext.end_change()/emit_live_change() alongside
# TopologyOps.resync_borders). An instance can be moved/flipped independently and, once unlocked, can
# override its own faces' flat-fill color and vertex-paint color without touching the master or any
# other instance -- textures/gradients always follow the master. See .claude/docs/COMPONENTS.md. An
# old file has none of these keys on any layer, falling back to "not a component, not an instance"
# for every layer -- purely additive, no migration needed, same as every prior bump here.
# 46: gained `color_variant_count` (document) and FaceData gained
# `tint_target` -- Atlas Export can now bake N color-variant siblings of a creature asset (e.g.
# randomized skin tone) when render_category == "creature", color_variant_count > 1, and at least
# one face is tagged tint_target (FaceStore.set_tint_target, Layers panel shape-row context menu);
# see .claude/docs/CREATURE_COLOR_VARIANTS.md. An old file has neither key, falling back to 0
# variants / no tagged faces -- purely additive, no migration needed, same as every prior bump here.
# 45: `creature_family` field REMOVED again, one bump after it was
# added -- codegen now derives a creature's grouping family straight from its own asset name
# (AssetClassNaming.creature_family_from_name: strips a trailing "_<facing>" suffix, matching the
# project's existing "facings share a filename prefix" naming convention, see CLAUDE.md) instead of
# a separate free-text field, since the two carried the same information and the field was one more
# thing to fill in by hand. An old file's now-dead `creature_family` key is simply never read again.
# 44: gained `render_category`/`creature_family`/`creature_facing` --
# explicit UI-driven fields (FileSystem dock's "Render Category…" popup, RenderCategoryPopup)
# backing Atlas Export's game-class codegen, replacing AssetClassNaming's old AssetStore virtual-
# path folder-convention parsing (category_for_path/variant_for_category/static_class_name/
# dynamic_family/dynamic_member_key, all REMOVED outright -- full cutover, no path fallback). render_
# category is one of "" (uncategorized -- skipped by codegen, same meaning the old "outside the known
# folder convention" skip had) / "prop" / "wind_plant" / "fx" / "creature" -- 4 distinct stored
# values even though codegen currently collapses prop+fx to the same "static/base" bucket, so a
# user's FX pick doesn't silently alias to Prop in the saved data. creature_facing is one of "" (unset) / "n"/"e"/"s"/
# "w" (a fixed 4-way picker, never free text). An old file has none of these keys, falling back to
# "" -- purely additive, no migration needed. Every asset's AssetStore.
# content_hash changes once on next save even for an untouched asset (it hashes the whole stored
# dict and these keys are now always present), so AtlasExportCoordinator's whole-asset export
# cache naturally misses once, batch-wide, on the very next export after upgrading -- harmless.
# 43: VertexStore gained an optional per-vertex `colors` map -- explicit
# paint overrides for mesh-vertex-color-style face fills (see CLAUDE.md "Vertex/edge color paint",
# .claude/docs/VERTEX_COLORS.md). Purely additive/sparse: an old file has no "colors" key at all,
# falling back to empty/no overrides -- every existing face renders/bakes byte-identical, no
# migration needed.
# 42: hand-painted texture became an independent overlay instead of a
# third paint-kind alternative -- FaceData.pattern_recipe no longer mutually exclusive with
# gradient/flat fill (FaceStore.set_fill/set_gradient/set_pattern each stopped clearing the other
# two, see CLAUDE.md "Hand-painted texture fill"). Pure semantic change, no field shape changed --
# an old file can never have both gradient and pattern_recipe set (the old code never allowed it),
# so it loads identically under the relaxed model; no migration needed.
# 41: Lines and Outlines fully removed. EdgeData lost `stroke`/`width`/
# `roughness`/`bowing`/`sketch_passes`/`dash_length`/`dash_gap`/`cap`/`join`/`line_count`/
# `line_gap`/`outline_hidden`/`gradient` outright -- an edge has no visible stroke of its own
# anymore (SketchStroke/DashSplitter/StrokeRibbon/EdgeGradient/EdgeGradientMath/EdgeJointGeometry
# deleted with it). Every visible border is now either a face's own fill, a ribbon-shape face (the
# reworked Add-Line tool, TopologyOps.add_line_shape), or a Border face (a live-linked, 1-unit-
# outward offset face painted behind its parent, TopologyOps.add_border/resync_borders, see
# .claude/docs/BORDER_SHAPES.md). FaceData gained `border_of` (-1: not a border) to mark that link.
# The whole OutlineStyle/OutlineStyleLibrary template system, LineTool's old open-polyline/
# standalone-edge model, RawStrokeEditSession, LineToolController, and Convert-to-Lines/Merge-Lines
# are gone too -- an old file's now-dead `stroke`/`width`/`style`/`group_id`-on-edge/etc keys are
# simply never read again, same convention every prior removal here used; no migration.
# 40: EdgeGradient gained `tip_fade` -- an optional, Butt-cap-only extra
# length-wise fade blending the width-band toward the gradient's own first stop at each sharp
# corner (see documents/edge_gradient.gd, CLAUDE.md's edge-gradient standing decision); OutlineStyle
# gained the matching `gradient_tip_fade` field for its own template gradients. An old file has no
# "tip_fade"/"gradient_tip_fade" key on any edge/style, falling back to false/no fade -- purely
# additive, no migration needed.
# 39: EdgeData gained `gradient` (nullable EdgeGradient) -- a
# linear-only stroke gradient with NO stored axis (always the edge's own shape's current bbox
# left-center -> right-center, recomputed live -- see CLAUDE.md's edge-gradient standing decision /
# .claude/docs/GRADIENTS.md), mirroring FaceData.gradient's own nullable-nested-object shape. An old
# file has no "gradient" key on any edge, falling back to null/flat-stroke-only -- purely additive,
# no migration needed, same convention every past additive field bump here has used.
# 38: Groups (GroupData/GroupStore, FaceData/EdgeData.group_id) were
# retired outright -- a "Group" is now literally a sub-layer (LayerData.parent_id, see CLAUDE.md
# "Groups are sub-layers"): multi-select "Group" creates a sub-layer and reassigns the selected
# shapes onto it, so it inherits opacity/color-tag/delete-cascade/rename/reorder/merge-down/full
# drag for free instead of the old Group's narrower id/name/layer_id/locked-only fields. Unlike
# most removals here, this one had real production data (this project's own library.svgartdb), so
# `from_json` actively migrates a legacy "groups" block + any face/edge "group_id" into a real
# sub-layer per group rather than silently dropping the keys -- see the migration block below.
# 37: EdgeData gained `extra_cp1`/`extra_cp2` -- optional extra "force"
# handles blended (arithmetic mean) with the existing cp1/cp2 slot, see CLAUDE.md "Multi-handle
# curved edges". An old file has neither key on any edge, falling back to no extras/today's exact
# single-handle behavior, no migration needed. 36: LayerData gained `parent_id` -- sub-layers (Layers panel, one level
# of nesting only, see LayerStore.add_sub_layer). An old file has no "parent_id" key on any layer,
# falling back to -1/top-level, no migration needed. 35: Preview dock feature removed outright -- `preview_states` no longer
# exists on this document (see CLAUDE.md's removal note); an old file's "preview_states"/
# "preview_zoom"/"preview_rings" keys are simply never read again. EdgeData.mirror_of was removed
# in the same pass (the Mirror Region tool/live "Mirror mode" was also removed outright) -- an old
# file's "mirror_of" key on any edge is likewise never read again. 34: Outline system redesign -- EdgeData.style (the live link to an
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
# scale_grid_down at the time -- since folded into the general-purpose TopologyOps.scale_target/
# scale_whole_document, see .claude/docs/SCALE.md); an old file's "vertex_elevated"
# key is simply never read again (same treatment as v20/v22's removals). 27: vertex positions became float (VertexStore, Vector2i -> Vector2)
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
## "" = the grid model (points/edges/faces on an integer grid) -- every asset authored before
## FORMAT_VERSION 52. "svg" = the SVG model, held in `svg` below, with the four topology stores left
## empty. See .claude/docs/SVG_ASSETS.md. Peeked straight off the raw stored dict by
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
## + stroke metadata a face has no room for.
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


## `kind`/`svg` are written only for an SVG document, so a grid asset's stored dict -- and therefore
## its AssetStore.content_hash and its Atlas Export cache entry -- stays byte-identical to before
## FORMAT_VERSION 52. (Writing "kind": "" unconditionally would have invalidated every asset's
## export cache once, batch-wide; harmless per the v44 precedent above, but free to avoid here.)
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
	# Sparse, the v52 `kind`/`svg` precedent verbatim (see FORMAT_VERSION's own comment above): a
	# line-less document -- every asset predating this feature -- stays byte-identical.
	if lines.count() > 0:
		d["lines"] = lines.to_json()
	return d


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
	render_category = String(src.get("render_category", ""))
	creature_facing = String(src.get("creature_facing", ""))
	color_variant_count = int(src.get("color_variant_count", 0))
	terrain_family = String(src.get("terrain_family", ""))
	kind = String(src.get("kind", KIND_GRID))
	svg = null
	if kind == KIND_SVG:
		svg = SvgTree.new()
		svg.from_json(src.get("svg", {}))
	var vj: Dictionary = src.get("vertices", {})
	var ej: Dictionary = src.get("edges", {})
	var fj: Dictionary = src.get("faces", {})
	var lj: Dictionary = src.get("layers", {})
	vertices.from_json(vj)
	edges.from_json(ej)
	faces.from_json(fj)
	layers.from_json(lj)
	lines.from_json(src.get("lines", {}))
	if layers.count() == 0:
		layers.add()
	_migrate_legacy_groups(src.get("groups", {}), fj, ej)
	_port_legacy_holes(fj)
	reference = ReferenceImage.new()
	reference.from_json(src.get("reference", {}))


## v54-and-earlier files may carry a "hole_of" key on some face entries of `fj` (grid-model Holes,
## removed at FORMAT_VERSION 55). FaceData no longer reads it, so it is collected here from the raw
## dicts -- `_migrate_legacy_groups`' precedent -- and each holed parent is ported to compound pieces by
## LegacyHolePort. A no-op for every file without the key, which is every file this version writes.
func _port_legacy_holes(fj: Dictionary) -> void:
	var links: Dictionary[int, int] = {}
	var f_items: Dictionary = fj.get("items", {})
	for fkey in f_items:
		var fd: Dictionary = f_items[fkey]
		if fd.has("hole_of"):
			links[int(fkey)] = int(fd["hole_of"])
	if not links.is_empty():
		LegacyHolePort.run(self, links)


## v37-and-earlier files may carry a "groups" block (the since-retired GroupData/GroupStore, see
## FORMAT_VERSION 38) plus a "group_id" key on some face/edge entries in `fj`/`ej` (the raw JSON
## dicts `from_json` already parsed `faces`/`edges` from -- read here directly rather than off the
## now-fieldless FaceData/EdgeData, since those no longer carry group_id at all). Reconstructs each
## legacy group as a real sub-layer of its `layer_id` (name + locked carried over) and reassigns
## every member face/edge onto it -- a genuine reconstruction, not a dropped/ignored key, since this
## project's own library.svgartdb has real Group data that would otherwise silently ungroup.
##
## A FACE member's own boundary edges must move too, even though the legacy format never stamped
## THEM with group_id (only the face's own id was ever the membership marker, see the removed
## GroupData's own doc comment) -- `faces`/`edges` are already-populated live stores by this point
## (from_json calls this after both `faces.from_json`/`edges.from_json`), so the boundary can be
## found the same way `TopologyOps.boundary_edge_ids` does: walk the face's own loop, look up each
## consecutive vertex pair. Real bug found in this project's own library.svgartdb: without this, a
## migrated face's fill moved to the new sub-layer but its stroke/curve edges stayed behind on the
## original layer, showing up there as bogus standalone "Line N" rows -- and deleting one of those
## silently broke the migrated shape's outline, since it was the same edge entity either way.
func _migrate_legacy_groups(groups_json: Dictionary, fj: Dictionary, ej: Dictionary) -> void:
	var group_items: Dictionary = groups_json.get("items", {})
	if group_items.is_empty():
		return
	var group_to_sublayer: Dictionary = {}
	for gkey in group_items:
		var g: Dictionary = group_items[gkey]
		var parent_layer := int(g.get("layer_id", 0))
		if not layers.has(parent_layer):
			continue
		var new_id := layers.add_sub_layer(parent_layer, String(g.get("name", "")))
		if new_id == -1:
			continue
		layers.set_locked(new_id, bool(g.get("locked", false)))
		group_to_sublayer[int(gkey)] = new_id
	var f_items: Dictionary = fj.get("items", {})
	for fkey in f_items:
		var fd: Dictionary = f_items[fkey]
		if fd.has("group_id") and group_to_sublayer.has(int(fd["group_id"])):
			var target := int(group_to_sublayer[int(fd["group_id"])])
			var fid := int(fkey)
			faces.set_layer(fid, target)
			var loop := faces.get_face(fid).loop
			for i in loop.size():
				var eid := edges.find_between(int(loop[i]), int(loop[(i + 1) % loop.size()]))
				if eid != -1:
					edges.set_layer(eid, target)
	var e_items: Dictionary = ej.get("items", {})
	for ekey in e_items:
		var ed: Dictionary = e_items[ekey]
		if ed.has("group_id") and group_to_sublayer.has(int(ed["group_id"])):
			edges.set_layer(int(ekey), int(group_to_sublayer[int(ed["group_id"])]))


## Deep snapshot for undo/redo (reuses the JSON form — simplest correct path for small assets).
func snapshot() -> Dictionary:
	return to_json()


func restore(snap: Dictionary) -> void:
	from_json(snap)


func is_freeform() -> bool:
	return tile_period <= 0
