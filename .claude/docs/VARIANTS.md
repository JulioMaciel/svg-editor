# Variants — multi-canvas assets, per-entity palette, variant tags

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture map
and Standing decisions sections). Bundles three standing decisions that constantly cross-reference
each other: one entity (a creature, a piece of furniture) has several hand-drawn **variants**
(`DocumentCanvas`), each sharing that entity's **palette** of named colors, each optionally tagged
so the game can pick the right exported SVG for its real-time state.

## What it is

`AssetDocument` doesn't own one topology — it owns a collection of `DocumentCanvas` "parts," one
per facing/orientation/equip-state, each a complete independently-hand-drawn canvas (never derived
or assembled from another), each exported directly as its own `<canvas.name>.svg`. Two things ride
along per-entity across every one of a document's canvases: a `Palette` of named colors (so
recoloring a palette entry updates every variant using it in one step) and a `tags` dictionary at
both the file level and each canvas's own level (so the game can select the right exported SVG for
an entity's current facing/equip/damage state from a `variants.json` export manifest). The tag
*vocabulary* itself (`TagSchema`) is game-wide, mirroring Textures/Border styles.

## Standing decisions

**Multi-canvas assets — one project file holds every variant, not a separate `.svgart`/`.svg`
pair per variant; a canvas's own name IS its export identity, no separate Output/Transform
layer.** The real need: one entity (a creature, a piece of furniture) has several visual variants
driven by real-time game status (facing, damage state, equip state, ...) — each variant is its
own complete, independently hand-drawn canvas, never assembled or derived from another. Went
through two narrower designs first, both cut the same day the user actually tried them (see
`../../DEVLOG.md`): a first cut modeled equip states as baked Composite outputs merging multiple
canvases; a second cut kept a separate `ExportOutput`/`CanvasTransform` layer letting one canvas
export as several rotated/flipped variants. Both rejected on the same grounds — a mechanical
transform is never sufficient, the artist always draws the new form fresh, so there is no
scenario where an Output-as-distinct-from-Canvas indirection earns its complexity. `AssetDocument`
restructured from owning exactly one topology to owning a collection of `DocumentCanvas` "parts"
(see `../../CLAUDE.md` "Domain model"), each exported directly via `CanvasExporter` as its own
`<canvas.name>.svg`. **Zero call-site changes needed app-wide**: `AssetDocument`'s `vertices`/
`edges`/`faces`/`layers`/`reference`/`canvas_cells`/`px_per_cell`/`curved_faces`/`mirror_on`/
`preview_states` all became computed properties forwarding to whichever `DocumentCanvas` is active
(`active_canvas_id`) — every one of the ~290 pre-existing call sites across `features/`/`ui/`/
`main/` keeps compiling and editing exactly as if there were still only one canvas. Canvases are
referenced **by stable id, never array index** (same reason `LayerStore` separates id from
z-order). `AtlasExportCoordinator` (the one export path now, see `ATLAS_EXPORT.md`/
`PREVIEW_CRISP_EDGES.md`) wraps each selected canvas via `AssetDocument.wrap_canvas` before baking
it — `FaceBoundarySampler`/`PolygonSdf` present exactly the interface a wrapped single-canvas
document already provides, zero changes needed there either; `CanvasExporter.export_name` (a single
unnamed canvas, the common non-variant case, exports as the *document's* own name, not a
placeholder) is the one piece of that old per-canvas export machinery still shared, now just for
naming. Migration: `AssetDocument
.from_json` has exactly **one** real conditional (`d.has("canvases")`) — the one deliberate
exception to the "no explicit migration code, just `.get()` fallbacks" rule, since a
flat-vs-nested shape change genuinely isn't expressible as a per-key default; a legacy flat file
is fed straight into `DocumentCanvas.from_json` (a near-verbatim relocation of the old flat
`AssetDocument.from_json` body, so it still tolerates every older sub-version's missing keys
unchanged) as canvas id 0. A v12/v13 file's now-dropped `outputs`/`next_output_id` keys are simply
never read — nothing to migrate, the layer they described is gone. UI (`VariantsPanel`, "Variants"
dock) is deliberately minimal-viable — a power-user authoring feature, not the primary daily
workflow for the common single-canvas/no-variants case.

**Per-entity Palette — named colors (+ a curated texture/border-style shortlist) shared across
every canvas of one entity, so editing one definition updates every variant using it.** The
companion half of the point above: what should actually carry over between an entity's variants
isn't merged geometry, it's shared paint. Textures and Border styles already had this property
(game-wide libraries + an id link with a resolved-cache convention — see `TEXTURES.md`/
`BORDER_STYLES.md`); the gap was **Colors** — `FaceData.fill` was always a raw baked-in value, no
indirection. `documents/palette.gd` (`Palette`, mirrors `BorderStyleLibrary`'s id-keyed-collection
idiom) lives on `AssetDocument` itself — per-entity, not its own game-wide IO file, since a
palette's colors are specific to *this* entity's look, unlike Textures/Borders which are shared
game-wide — holding named `ColorEntry{id,name,color}` slots plus `texture_recipe_ids`/
`border_style_ids` (a curated shortlist into the existing game-wide libraries, a display filter,
not a new library). `FaceData.palette_color_id` (-1: unlinked) links a face's fill to an entry,
same resolved-cache convention as `EdgeData.style`; `FaceStore.link_palette_color`/
`unlink_palette_color` mirror `set_fill`/`clear_gradient`. `AssetDocument.set_palette_color(id,
color)` is the one genuinely new behavior — it walks **every canvas**, not just the active one,
re-resolving `fill` on every face linked to that entry, which is the whole point: edit the entity's
palette once, every variant (every `DocumentCanvas`) using that color updates together.
`remove_palette_color` unlinks (not deletes) every referencing face first, keeping its last
resolved `fill` — mirrors `BorderStylesController`'s detach-then-remove order for a deleted style.
`ToolContext.palette_color` (-1: none) is the currently-selected named color new flat paints link
to (`PaintTool`'s flat-fill branch calls `FaceStore.link_palette_color` instead of `set_fill` when
it's set); picking a raw color from the toolbar swatch clears it back to -1 (a manual color pick
severs the palette link). `ui/palette_panel.gd` (`PalettePanel`) mirrors `BordersPanel`'s row-list
shape (row click = set active + apply to selection) but skips its popup-editor override — a
palette entry only has name+color, so a dedicated swatch hit-rect (same idiom as `LayersPanel
._Row`'s eye/lock rects) opens the shared `ColorEditPopup` directly, with live-preview-while-
dragging re-resolving cross-canvas on every tick (a third `_editing_palette_color_id` sentinel
alongside the shell's existing gradient-stop/layer-tag ones demuxes `_color_popup`'s shared
commit/cancel signals). Lives in the Textures/Borders dock column (`textures_vb`) — the same
*kind* of thing as those two, just per-document instead of game-wide. The curated texture/border
shortlist's own UI (a checklist filtering `TexturePanel`/`BordersPanel` to just the entries this
entity uses) is a deferred fast-follow, not blocking — see `../../TODO.md`.

**Variant tags — a curated, project-wide key/value vocabulary, so the game can pick the right
exported SVG for an entity's real-time state** (facing, equip, damage...). Unlike Palette
(per-entity, lives on `AssetDocument`), the vocabulary itself is game-wide — mirrors Textures/
Border styles (`documents/tag_schema.gd` (`TagSchema`), `TagSchemaIO`'s own `tag_schema.json`,
`main/tag_schema_controller.gd` (`TagSchemaController`) + its own `Autosaver`), because the *set
of possible facings/equip states* is shared across every asset, unlike a palette's colors which
are specific to one entity's look. Tags are assigned at **two levels of one file**, not just the
variant: `AssetDocument.tags` (file-wide defaults — "this whole asset is a `category:creature`")
and each `DocumentCanvas`'s own `tags` (per-variant specifics driven by runtime state — "this
facing is `facing:north`"), both `Dictionary` (String -> String) — a key links to the schema by
plain string match, not id — the vocabulary is small/human-curated, and the key needs to travel
verbatim into the export manifest anyway. A canvas's own tag value overrides the file-wide one on
a shared key (`AtlasExportCoordinator._on_export_requested`'s merge, `doc.tags.duplicate();
merge(canvas.tags, true)`); a canvas that never sets a key simply inherits the file-wide value.
This two-level split (not just
per-variant) was added same-day after the first cut shipped variant-only tags and the user
clarified their original ask already meant both levels — "set to each file art and optionally to
each variant." `TagAssignPopup` (`ui/tag_assign_popup.gd`) is reused for both: opened from a
`VariantsPanel` row's tag glyph for one canvas's own tags (passed the file's `AssetDocument.tags`
as `inherited_tags`, so an unset key's value pill shows what's inherited instead of nothing being
selected — see the "Tags Redesign direction 1a" addendum below for the pill-picker mechanics), or
from a pinned "File" row at the top of the Variants list (same `_Row` control as a variant row,
just no rename/delete — see `PanelRow._show_trash()`) for `AssetDocument.tags` itself (no
`inherited_tags` — nothing sits above the file level). `AssetDocument.FORMAT_VERSION` bumped
14->15 for the per-variant field, then 15->16 for the file-wide one, both plain `.get()`-fallback
defaults `{}`, no migration needed. Removing/renaming a schema key or value doesn't touch the
document directly —
`TagSchemaController` never holds a document reference at all, unlike `BorderStylesController` —
it only emits `key_removed`/`key_renamed`/`value_removed`, and the shell cascades into
`AssetDocument.strip_tag_key`/`strip_tag_value`/`rename_tag_key` (mirrors
`set_palette_color`/`remove_palette_color`'s cross-canvas walk, and now also strip/migrate the
file-wide `AssetDocument.tags` alongside every canvas's own). Schema management
(`ui/tags_panel.gd`, `TagsPanel` — a docked list, no "active" concept unlike Borders/Textures
since nothing is "painted with" a tag; key rename is the row's own inline `PanelRow` rename, not
a popup field — a key's *values* are `TagKeyEditPopup`'s whole job) is a deliberately separate
surface from per-variant assignment (`ui/tag_assign_popup.gd`'s `TagAssignPopup`, opened from a
small tag-glyph on a `VariantsPanel` row, read-only over the schema) — same split as
Borders/Textures keeping their dock apart from their apply/paint-with action, rejected a single
combined popup for the same reason the Textured-Borders texture-swatch-in-`ColorEditPopup`
experiment was cut same-day (2026-07-04, see `BORDER_STYLES.md`): more surface area than the
feature needs. A `VariantsPanel` row's tag summary is never folded into `_name`/rename — the row's
`_name` must stay the bare variant name, since `PanelRow`'s inline rename reads/writes `_name`
directly and folding a tag summary into it would corrupt the actual name on the next rename; the
full summary is still in the row's tooltip, alongside an always-visible inline
`key:value, key:value` chip (see the UX-redesign paragraph below for why tooltip-only wasn't
enough). Export: `AtlasExportCoordinator` carries each canvas's *merged* (file-wide + own) tags
straight into that variant's `AtlasManifest.Entry.tags`, folded into `atlas_manifest.json` alongside
its `page`/`rect` — no separate `variants.json` pass anymore (the old `VariantManifest`/
`documents/variant_manifest.gd` was removed once Atlas Export became the only export path, see
`ATLAS_EXPORT.md`/`PREVIEW_CRISP_EDGES.md`; nothing is lost, the tag data just lives one place now).
Tag
assignment/removal-cascade are metadata edits, not undo steps — same treatment as canvas rename/
layer visibility — but do explicitly mark the document's `Autosaver` dirty directly
(`_doc_saver.mark_dirty()`), the same way `_on_grid_cells_changed`/`_on_curved_faces_changed` do
for non-undo document-field edits: plain `doc.emit_changed()` alone only triggers `CanvasView`'s
redraw (`ui/canvas_view.gd`'s `_doc.changed.connect(queue_redraw)` is the *only* listener), not
autosave — confirmed while building this feature, see `../../DEVLOG.md` 2026-07-06.
**UX redesign (2026-07-07)** closed three gaps found by re-reading the feature end to end:
(1) *Discoverability* — `TagsPanel`'s `DockSection` moved out of the Textures column into
`right_vb`, directly under Variants (was a totally different dock column from where assignment
actually happens), and now defaults expanded (was collapsed); `VariantsPanel` row's tag-glyph dot
now always draws (hollow when untagged, filled once tagged) instead of only when already tagged,
so the click target reads as an affordance instead of being invisible on an untagged row — same
"always draw, vary the fill" idiom `PalettePanel`'s swatch already used. (2) *Assignment speed* —
`TagAssignPopup` gained one narrow bridge: each key's dropdown carries a trailing "+ New value…"
sentinel that swaps to an inline `LineEdit`, committing via `TagSchemaController
.add_value_for_key` and a new `refresh()` (rebuilds rows without repositioning the popup) —
closes the old 4-popup round trip for a never-before-used value, without merging schema
management into the assign popup (that combination stays rejected, same grounds as the
Textured-Borders experiment above). Bulk/multi-canvas assignment stayed deliberately out of
scope — `VariantsPanel` has no multi-select machinery to build on, and the new bridge already
kills the dominant real case; see `../../TODO.md` for the deferred shape. (3) *Visibility* — both
`VariantsPanel` and `TagsPanel` rows now draw inline always-visible summaries (a capped
`key:value` chip; up to 3 value badges + "+N" overflow, or a dim "no values yet" placeholder)
instead of tooltip-only, reusing `ThemeProvider.COLOR_KEYCAP_BG`/`COLOR_KEYCAP_TEXT` (the same
badge idiom as a toolbar shortcut keycap) rather than inventing new theme colors; `PanelRow`
gained a `_right_reserved_w()` hook so the shared name-ellipsis calculation accounts for a
subclass's own right-side glyphs (this also fixed a pre-existing overlap bug — `VariantsPanel`'s
tag-glyph column was never subtracted from the available name width before). Separately, while
tracing the delete/rename cascades, found renaming a tag **value** was delete-then-re-add only
(`TagKeyEditPopup` had add+delete, no rename) and `AssetDocument.strip_tag_value` unconditionally
erases the assignment everywhere it's used — so a value typo fix silently unassigned every
variant using it, project-wide. Fixed with a real migrating path mirroring key rename exactly:
`TagSchema.rename_value` + `AssetDocument.rename_tag_value` (migrates matching assignments,
leaves other values alone) + `TagSchemaController.value_renamed`/`_on_value_rename_requested` +
inline double-click-to-rename on `TagKeyEditPopup`'s value rows (mirrors `PanelRow
.begin_rename`'s Enter/blur-commits, Escape-cancels contract, even though those rows are plain
`HBoxContainer`s, not `PanelRow` itself).
**Tags Redesign direction "1a" (2026-07-07, same day)**: sourced from a claude.ai/design
brainstorm doc (`Tags Redesign.dc.html`) sketching three unpicked directions on top of the UX
redesign above; user picked "1a — Polished." Two more changes, both still UI-only: (1) the
separate `VariantsPanel` footer "File Tags…" button is gone — the file's own tags are now a
pinned row at the top of the Variants list, the same `_Row` control as a variant row (`PanelRow`
gained `_show_trash()`, mirroring `_rename_enabled()`, so this one row can opt out of both).
(2) `TagAssignPopup` dropped its per-key `OptionButton` for an `HFlowContainer` of flat `Button`
pills — click a value to assign it, click the assigned one again to clear (replaces the old
"(none)" entry), a "↺ inherit" link next to any key holding its own override, reusing
`VariantsPanel`'s own ●/○ marker-glyph idiom for own/inherited pill state. The existing inline
"+ New value…" bridge moved from an `OptionButton` sentinel to a trailing "+" pill; a new
"+ New tag type…" row at the bottom (two inline `LineEdit`s: key + optional first value) lets a
brand-new key be created without leaving the popup (`new_key_requested` →
`TagSchemaController.add_key_with_value`, mirrors `add_value_for_key`'s shape). Popup content now
scrolls (`ScrollContainer`, matching the design doc's own `overflow:auto`) since pill rows can
wrap to more than one line. Directions 1b (merge Tag Types vocabulary into the same panel, with
per-key usage dots) and 1c (kill the popup, inline accordion per row) were sketched but not
picked — `TagsPanel` needed no changes for 1a, its value-badge/inline-rename shape already
matched. See `../../DEVLOG.md` 2026-07-07 for the full writeup.

## File map

Data (`documents/`):
- `DocumentCanvas` — one independent topology/"part"; a collection of these, held by
  `AssetDocument`, replaces the old single-topology model (see `../../CLAUDE.md` "Domain model").
- `CanvasExporter` — just `export_name(doc, canvas)` now, the shared per-canvas naming rule Atlas
  Export keys off of; the old `export_all()` (flat `<canvas.name>.svg` disk write) is gone, see
  `ATLAS_EXPORT.md`/`PREVIEW_CRISP_EDGES.md` for the one export path that replaced it.
- `Palette` — per-entity named colors + curated texture/border-style shortlist.
  `AssetDocument.palette`, `FaceData.palette_color_id`.
- `TagSchema` — key -> allowed values vocabulary, key is its own identity. `TagSchemaIO` — editor's
  own `tag_schema.json`. Game-wide, unlike `AssetDocument.tags`/`DocumentCanvas.tags`/`Palette`.

UI (`ui/`):
- `VariantsPanel` (dock title "Variants" — the user-facing term for `DocumentCanvas`) — one row
  per canvas — a canvas's own name IS its export identity; same `PanelRow` idiom as
  `LayersPanel`/`FileSystemPanel`: hover-trash, double-click rename (renames the export too), plain
  click selects/switches; footer "+ Add Variant" and "Export All"; a pinned "File" row at the top
  (no rename/delete) carries the file-wide tag editor.
- `PalettePanel` — one row per entity `Palette.ColorEntry` — swatch hit-rect opens `ColorEditPopup`
  for the RGBA, plain click sets active + applies to selection, hover-trash deletes, double-click
  renames inline; footer "+ Add Color"; lives in the Textures/Borders dock column.
- `TagsPanel` — schema management (docked list, no "active" concept); key rename is the row's own
  inline `PanelRow` rename; a key's values are `TagKeyEditPopup`'s job (add/rename/delete).
- `TagAssignPopup` — per-variant/per-file tag assignment, `HFlowContainer` of flat pill `Button`s
  (see "Tags Redesign direction 1a" above).

Coordinator (`main/`):
- `TagSchemaController` — the game-wide tag vocabulary + its `Autosaver` + the `TagsPanel` dock +
  its own `TagKeyEditPopup` — simpler than `TextureWorkspace`/`BorderStylesController`, it never
  touches `ToolContext`/`AssetDocument` directly, just emits `key_removed`/`key_renamed`/
  `value_removed`/`value_renamed` for the shell to cascade into the open document's canvases.
  Held by `editor_shell.gd`. Palette editing itself has no separate coordinator — it's thin wiring
  directly in the shell (`_on_palette_color_selected`/`_on_palette_swatch_edit_requested`/etc.),
  since `Palette` lives on `AssetDocument` itself with no game-wide library/autosave to own.

## Related precedent this feature borrows from

- `TEXTURES.md` / `BORDER_STYLES.md` — the game-wide-library + `Autosaver` + dock convention
  `TagSchema`/`TagSchemaController` follows; Palette deliberately does *not* follow it (per-entity,
  not game-wide) — see "Per-entity Palette" above for why.
