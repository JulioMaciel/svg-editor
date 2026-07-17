# Atlas Export — batch-bakes Variants across files into shared atlas pages

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture map
and Standing decisions sections).

## What it is

Bakes selected Variants across many `.svgart` files into shared atlas pages + a JSON manifest, so
the game can render with far fewer drawcalls than one texture per sprite. Additive, not a
replacement for the existing per-canvas `CanvasExporter`/`SvgExporter` SVG export or the runtime
`ShaderCodegen.library_shader` marker-substitution shader (see `TEXTURES.md`) — both stay exactly
as they are for whatever already depends on them. The insight that unblocked the design: the
runtime shader and the atlas solve two *orthogonal* problems (procedural-pattern substitution vs.
drawcall batching via a shared texture+material), not sequential steps of one pipeline — so Atlas
Export instead bakes every selected canvas fully to real pixels at export time, needing zero
runtime shader in the shipped atlas.

## Standing decision

**Atlas Export — bakes selected Variants across many `.svgart` files into shared atlas pages + a
JSON manifest, so the game can render with far fewer drawcalls than one texture per sprite.**
Additive, not a replacement for the existing per-canvas `CanvasExporter`/`SvgExporter` SVG export
or the runtime `ShaderCodegen.library_shader` marker-substitution shader — both stay exactly as
they are for whatever already depends on them. The insight that unblocked the design: the runtime
shader and the atlas solve two *orthogonal* problems (procedural-pattern substitution vs.
drawcall batching via a shared texture+material), not sequential steps of one pipeline — so Atlas
Export instead **bakes every selected canvas fully to real pixels at export time**
(`features/canvas_baker.gd` `CanvasBaker`, reusing `GamePreviewRenderer`'s offscreen SubViewport/
ShaderMaterial marker-substitution pass, but at the canvas's actual `canvas_cells * px_per_cell`
export resolution rather than that renderer's own low-resolution preview-scale convention), so the
shipped atlas needs **zero runtime shader** — gradients/borders were already baked via plain SVG
rasterization, only Texturized-colors' procedural fills needed this treatment. Packing is a pure
shelf/row bin packer (`documents/atlas_packer.gd` `AtlasPacker` — `Item`/`Placement`/`Result`,
descending-height sort, each item's own pixel content inset by a small padding+edge-extend gutter
to guard against texture-filter bleed at region edges) across one or more **size-capped** pages
rather than one monolithic atlas (GPU max texture dimension is a real ceiling — a naive "whole
game, one drawcall" reading of "atlas" overclaims; realistically it is one drawcall **per
page/material**, still a large win over per-sprite drawcalls). `documents/atlas_writer.gd`
`AtlasWriter` composes baked Images into page Images (pure CPU blit) and writes them as PNGs;
`documents/atlas_manifest.gd` `AtlasManifest` writes `atlas_manifest.json` — a JSON manifest (not
a generated `.gd` script, matching `VariantManifest`/`TextureExport`'s existing JSON precedent),
nesting `VariantManifest`'s `{filename: tags}` shape one level deeper
(`assets.<name>.variants.<variant>.{tags,page,rect}`) since this spans multiple source files, not
one document's own canvases (see `VARIANTS.md` for `VariantManifest` itself). Two collision
guards: an asset-name collision (two different source files resolving to the same name)
auto-suffixes and logs rather than silently overwriting; an item whose reserved footprint cannot
fit any page at all is skipped (never clipped/overflowed) and reported. `main
/atlas_export_coordinator.gd` `AtlasExportCoordinator` is the batch pipeline coordinator (same
downward-calls/upward-signals shape as `TextureWorkspace`/`BorderStylesController`) — the **first
feature to load multiple `AssetDocument`s at once** (`DocumentIO.open` fresh per selected file,
discarded after use), deliberately never touching the shell's active document;
`_open_atlas_export()` flushes the pending autosave first in case the active document is among the
selection. `ui/atlas_export_dialog.gd` `AtlasExportDialog` is the selection UI (flat file
checklist, lazy per-file load only on check, optional per-tag-key filter row, page-size/target-dir
footer with a cheap size-only pack estimate) — deliberately minimal-viable, same stance as
`VariantsPanel`/`TagAssignPopup` (see `VARIANTS.md`). Reachable via the toolbar's gear "More" menu
(`ToolBar.MoreMenu.ATLAS_EXPORT`), alongside Canvas Size and Keyboard Shortcuts.

## File map

Data (`documents/`):
- `AtlasPacker` — pure shelf/row bin packing (`Item`/`Placement`/`Result`).
- `AtlasManifest` — multi-asset `atlas_manifest.json` builder/writer, nests `VariantManifest`'s
  shape one level deeper.
- `AtlasWriter` — composes baked per-canvas Images into padded/edge-extended atlas page Images,
  writes them as PNGs.

Feature (`features/`):
- `CanvasBaker` — bakes one `DocumentCanvas` to a final flat `Image`, reusing
  `GamePreviewRenderer`'s offscreen SubViewport/ShaderMaterial marker-substitution pass at the
  canvas's actual export resolution.
- `ProjectBrowser.list_all_files` — recursive-all variant of `list_tree` with no `expanded` param,
  enumerating every `.svgart` file for the file picker (the base `ProjectBrowser` is core, see
  `../../CLAUDE.md`).

UI (`ui/`):
- `AtlasExportDialog` — file/variant checklist with lazy per-file load only on check, an optional
  per-tag-key filter row, and a page-size/target-dir footer with a cheap size-only pack estimate.
- `ToolBar.MoreMenu` — "Atlas Export…" entry alongside Canvas Size and Keyboard Shortcuts.

Coordinator (`main/`):
- `AtlasExportCoordinator` — owns the Atlas Export batch pipeline; the first coordinator to load
  multiple `AssetDocument`s at once, one per selected file, never touching the shell's own active
  document. Held by `editor_shell.gd`.

## Related precedent this feature borrows from

- `TEXTURES.md` "Texturized colors" — the orthogonal-problems framing (procedural substitution vs.
  drawcall batching) that motivated *not* reusing this feature's baking approach for Shader Tiles
  (see `SHADER_TILES.md`); also the offscreen-SubViewport bake idiom `CanvasBaker` reuses.
- `VARIANTS.md` — `VariantManifest`'s `{filename: tags}` shape, nested one level deeper here.
