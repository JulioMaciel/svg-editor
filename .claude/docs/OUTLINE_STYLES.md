# Outline styles — named stroke library + dash/cap/join/multi-line + hand-drawn rendering

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture map
and Standing decisions sections). Bundles three standing decisions that are really one rendering
pipeline: the named-style library, dash/cap/join/multi-line ("Textured Outlines"), and the
hand-drawn/sketchy stroke wobble.

## What it is

`EdgeData.style` links an edge to a game-wide `OutlineStyle` (color/width/roughness/bowing/
sketch_passes/dash/cap/join/multi-line) the same way Texturized colors link a face's fill to a
`TextureRecipe` — a named library + resolved-cache-on-the-entity convention, not a one-shot preset.
Applying a style resolves all of its fields onto the target edge(s) as a normal undo step; editing
the style itself is library-level (like a texture recipe re-bake) and re-resolves live onto every
linked edge. Two independent rendering effects layer on top of the resolved fields: a geometric
hand-drawn wobble (`SketchStroke`) and, for dashed/multi-line styles, a real filled ribbon polygon
(`StrokeRibbon`/`DashSplitter`) so cap/join choices are actually visible.

## Standing decisions

**Outline styles = a named library, reference-linked from edges — not a one-shot preset.** Modeled
directly on Texturized colors (game-wide library + dock + live link — see `TEXTURES.md`).
`EdgeData.style` (-1: unlinked) is the link; `stroke`/`width`/`roughness`/`bowing`/`sketch_passes`/
`dash_length`/`dash_gap`/`cap`/`join`/`line_count`/`line_gap` are always the resolved cache, so
rendering/export read them unchanged. A face/shape's "outline" is its boundary edges' style — no
separate per-face field, since the shared-vertex model already means adjacent faces share an edge
and its outline (`TopologyOps.boundary_edge_ids` maps a face → its edges). Applying a style to a
selection (`OutlineApplySession`, mirrors `RecolorSession`) sets `style` and copies all of the
style's resolved fields onto every targeted edge as one undo step. Editing a style itself
(`ColorEditPopup.edit_outline`, opened via the Outline dock's double-click or middle-clicking a
styled edge) is library-level, not a document undo step (same as a texture recipe re-bake) — it
re-resolves the new fields onto every edge linking to that style (`OutlineStylesController
._resolve_to_edges`), live during the popup's drag-preview and landed on commit. An edge with
`style == -1` (e.g. loaded from a pre-this-feature document) falls back to the old plain
color-only recolor on middle-click — there's no style definition to live-edit. The library is
**game-wide**, not per-document (`OutlineStyleLibraryIO`'s own `outline_styles.json`,
Settings-configured path), and always seeds one default style (`seed_default_if_empty`) so
there's something to paint with. See `../../DEVLOG.md` 2026-06-29. **Deleting a style lives on the
editor popup, not the dock row** (`ColorEditPopup`'s "Delete style" button, `outline_delete_requested`
→ `OutlineStylesController._on_delete_from_popup` → the existing `_on_delete_requested` unlink-then-
remove logic, unchanged). `OutlinePanel._Row` originally had its own hover-reveal ✕ (a real
overlapping `Button` toggling `.visible`) — reproducibly flickered and ate clicks, because
changing `.visible` on a child that occludes the cursor mid-hover retriggers Godot's
topmost-control recompute, ping-ponging `mouse_entered`/`mouse_exited` on the row forever. First
fix attempt (fade via `modulate.a` instead of `.visible`, since alpha doesn't affect hit-testing)
killed the flicker but the user still found it unreliable in practice, so the button was removed
from the row entirely rather than debugged further — delete now only reachable from inside the
style editor popup (already a deliberate, double-click-to-open surface, so no accidental-click
guard/two-click-confirm is needed there, unlike the old row). If a future dock-row hover-delete is
ever added again, follow `PanelRow`'s pattern (`ui/panel_row.gd`, used by `LayersPanel`/
`FileSystemPanel`) — a hand-drawn glyph + manual `Rect2.has_point` hit-test in `_gui_input`, no
overlapping `Control` at all — rather than a real overlapping `Button`.

**Textured Outlines = dash/cap/join/multi-line strokes on edges.** Closes the "dashed/dotted
strokes" item `OutlineStyle` was left extensible for. Two pure geometry modules, both
zero-dependency like `SketchStroke` (`features/dash_splitter.gd` / `features/stroke_ribbon.gd`):
`DashSplitter.split(base, dash_length, dash_gap)` walks a polyline by cumulative arc length into
"on"/"off" runs (0/0 = solid, unchanged fast path); `StrokeRibbon` turns a centerline into either
a cheap per-point-normal `offset()` (the `line_count` multi-line/double-stroke fan-out) or a
fillable `build_polygon(base, width, cap, join)` — two offset side rails + join geometry at
interior bends (`Join.MITER` falls back to `Join.BEVEL` past `MITER_LIMIT` or on a near-180°
reversal) + cap geometry at both ends (`Cap.BUTT`/`ROUND`/`SQUARE`). `CanvasView
._edge_needs_ribbon(e)` (dashed or multi-line) gates the more expensive ribbon draw path
(`_draw_ribbon_edge`) — every pre-existing document/style (solid, single-line) keeps the exact
old fast path (`draw_line`/sketchy loop), zero behavior change. Once in the ribbon path, cap/join
render as a real filled polygon (`build_polygon`), not a plain `draw_polyline` — cap/join have no
visual meaning on a bare polyline (Godot's own line draw has no cap/join control), so this is the
only place they're actually visible; `OutlinePanel`'s row preview and `ColorEditPopup`'s
`_StylePreview` mirror this exactly, so a Cap/Join choice always shows *somewhere* in-app, not
only in the exported SVG. Export mirrors the geometry: `SvgExporter._ribbon_edge_svg` walks the
identical `SketchStroke.passes → StrokeRibbon.offset ×line_count → DashSplitter.split` sequence
and emits one plain stroked `<path>` per "on" run (`stroke-linecap` set from `e.cap`; no
`stroke-linejoin`/`stroke-dasharray` attribute — dashing is real split geometry, not a CSS
dasharray). Deferred (see `../../TODO.md`): a solid (non-dashed/non-multi-line) curved or sketchy edge
with a non-default `join` exports correctly but won't visibly change in the live canvas preview
(the ribbon path isn't triggered for join alone — only dash/multi-line trigger it); cross-edge
corner joins (two separate `EdgeData` records meeting at a shared vertex are never fused into one
ribbon); only a 2-number `(dash_length, dash_gap)` pair is modeled, not SVG's full
arbitrary-dash-array generality. See `../../DEVLOG.md` 2026-07-04 (3). **Procedural texture patterns on
outlines (reusing Texturized colors' marker-color-match pipeline) shipped in that same entry, then
were removed the same day** (2026-07-04 (5)) — an outline becoming texturable purely because its
resolved `stroke` color happened to match a registered `TextureLibrary` marker, with a
texture-recipe swatch row in `ColorEditPopup`'s outline editor to pick one, turned out to be more
surface area than the feature was worth: an extra picker row nobody asked for twice, plus the
fixed-width popup's `ScrollContainer` picking up a spurious horizontal scrollbar once that row's
swatches overflowed it. `CanvasView._edge_needs_ribbon`/`_draw_ribbon_edge` and
`SvgExporter._edge_svg`/`_ribbon_edge_svg` no longer reference `TextureLibrary`/`TextureRecipe` at
all for edges (`SvgExporter.to_svg`/`SvgWriter.write` dropped their now-dead `texture_library`
param entirely); textured *faces* are a separate, unaffected feature (still `TextureLibrary`/
`TextureBaker`, see `TEXTURES.md`) — only the edge/outline linkage was cut.

**Hand-drawn ("sketchy") outline lines are geometric, not a shader.** `OutlineStyle` carries
`roughness`/`bowing`/`sketch_passes`; pure `features/sketch_stroke.gd` (`SketchStroke.passes`)
perturbs a base world/grid-cell polyline — a straight chord, or an already-sampled curve via
`EdgeData.sample` — into 1+ wobbled polylines, seeded by edge id so a redraw never "swims" and a
style's look is reproducible. `CanvasView._draw_sketchy_edge` and
`SvgExporter._sketchy_edge_svg` both call it over the *same* base points (the latter via a shared
`_edge_world_points`-style helper) so on-screen preview and the exported `<path>` (multi-subpath,
one per pass) match exactly; because it's plain perturbed geometry rather than SVG metadata, it
survives Godot's thorvg rasterization into the game texture like any other stroke. Face *fills*
stay smooth — only edge strokes go sketchy. See `../../DEVLOG.md` 2026-06-29. **Mirror mode's slave edge
is the exception to "seeded by edge id" — but only live, on-screen**: `EdgeData.mirror_of` (see
`../../CLAUDE.md` "Mirror mode") makes `CanvasView` render it as the master's own computed wobble,
reflected, instead of an independently seeded one — see `../../DEVLOG.md` 2026-07-03 (8). Since
2026-07-20, Mirror mode's region is transient session state (`ToolContext.mirror_region`), no longer
persisted to the document, so `SvgExporter` — which can run standalone/headless via Atlas Export with
no editor session — lost the axis it needs to reflect against; a former slave edge now exports its
own independently-seeded wobble like any ordinary edge (accepted regression, see `../../DEVLOG.md`
2026-07-20).

## File map

Data (`documents/`):
- `OutlineStyle` — id/name/color/width/roughness/bowing/sketch_passes/dash_length/dash_gap/cap/
  join/line_count/line_gap.
- `OutlineStyleLibrary` — id-keyed collection, `seed_default_if_empty`.
- `OutlineStyleLibraryIO` — editor's own `outline_styles.json`.

Feature (`features/`):
- `OutlineApplySession` — live preview-on-drag apply of a style to a selection, commit/cancel, one
  undo step (mirrors `RecolorSession`); faces expand to their boundary edges via
  `TopologyOps.boundary_edge_ids`.
- `SketchStroke` — pure hand-drawn wobble (see "Hand-drawn" above).
- `DashSplitter` / `StrokeRibbon` — pure dash-splitting / cap-join-aware ribbon geometry (see
  "Textured Outlines" above).

UI (`ui/`):
- `OutlinePanel` — one row per `OutlineStyle`, full-row line-preview drawn at the style's own
  color/width/dash/cap/join/multi-line — no name shown, no delete control on the row itself;
  double-click opens the style editor; "New style…" button; a row click sets the active style for
  new shapes *and* applies it to the current selection in one undo step.
- `ColorEditPopup.edit_outline(name, color, width, roughness, bowing, passes, dash_length,
  dash_gap, cap, join, line_count, line_gap, at)` — a second popup mode alongside the plain
  `edit(color)` recolor mode: adds a name field, width spinbox, cap/join segmented-button rows, a
  dash-preset dropdown (Solid/Dashed/Dotted/Custom) + length/gap spinboxes, a line-count/gap row,
  a live `_StylePreview` (a synthetic bent sample run through the same offset/dash/ribbon pipeline
  as `CanvasView._draw_ribbon_edge`, so cap/join is visible even though a real straight edge has
  no interior bend to show it on), and a "Delete style" button (danger-colored, single click,
  `outline_delete_requested`) — resolves to `outline_committed`/`outline_cancelled` instead of
  `color_committed`/`edit_cancelled`.
- `CanvasView` — a dashed/multi-line edge takes `_edge_needs_ribbon`/`_draw_ribbon_edge`'s cap/
  join-aware ribbon-polygon path rather than the plain/sketchy fast path; edge stroke width =
  `e.width * zoom`, selected/hover are a floor on top, not a fixed override.

Coordinator (`main/`):
- `OutlineStylesController` — outline-style library + its `Autosaver` + active-style resolution into
  `ToolContext` + apply-to-selection + live style editing through its own `ColorEditPopup`
  (`setup()` also takes the shell's `TextureWorkspace.library`/`.baker`, a holdover from the
  removed texture-swatch-picker experiment above); signal `document_dirtied`. Held by
  `editor_shell.gd`.

## Related precedent this feature borrows from

- `TEXTURES.md` "Texturized colors" — the game-wide-library + id-link + resolved-cache convention
  `OutlineStyleLibrary`/style-linking follows; also the "library edit, no undo" precedent.
