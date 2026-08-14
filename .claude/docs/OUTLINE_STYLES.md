# Outline styles — named stroke TEMPLATE library + dash/cap/join/multi-line + hand-drawn rendering

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture map
and Standing decisions sections). Bundles three standing decisions that are really one rendering
pipeline: the named-style library, dash/cap/join/multi-line ("Textured Outlines"), and the
hand-drawn/sketchy stroke wobble.

## What it is

`OutlineStyle` is a named TEMPLATE in a game-wide library (color/width/roughness/bowing/
sketch_passes/dash/cap/join/multi-line) — never an id-link from an edge (`EdgeData` carries no
`style` field at all). Setting a shape's outline ("Set Outline" on its Layers-panel row) is a
**one-shot copy** of a template's fields onto that shape's edges (`TopologyOps.apply_outline_style`)
— editing the template afterward never touches that shape, and editing the shape's own outline
afterward never touches the template. This is a deliberate reversal (2026-08-05) of the feature's
original design, which id-linked edges to a template the same way Texturized colors link a face's
fill to a `TextureRecipe` (see "Outline redesign" below) — that live-link turned out to be more
machinery than wanted and genuinely confusing in practice. Two independent rendering effects layer
on top of an edge's own resolved fields regardless of where they came from: a geometric hand-drawn
wobble (`SketchStroke`) and, for dashed/multi-line edges, a real filled ribbon polygon
(`StrokeRibbon`/`DashSplitter`) so cap/join choices are actually visible.

## Outline redesign (2026-08-05)

Killed the live-link entirely and moved outline-setting off canvas selection onto a deliberate,
single-shape Layers-panel action:

- **`EdgeData.style` deleted outright.** No id-link, no "None"/-1 sentinel — an edge's `stroke`/
  `width`/etc are just its own literal values, same as any other geometry field. `OutlineStyle`
  stays a template's shape, just never referenced by id from a document.
- **Setting an outline = "Set Outline" on a shape's Layers-panel row (right-click), never canvas
  selection.** Opens `SetOutlinePopup` (a small single-click-to-confirm list of every library
  template, point-anchored at the click like `LayerOpacityPopup`) → picking one calls
  `TopologyOps.apply_outline_style(doc, edge_ids, style)` — a plain field copy, wrapped in one undo
  step by `editor_shell._on_outline_template_chosen`. "Remove Outline" (same menu, only shown when
  the shape has one) resets via `TopologyOps.clear_outline` instead. Both work uniformly on FACE
  and EDGE (Line) shape rows via `TopologyOps.shape_outline_edge_ids` (boundary for a FACE,
  standalone chain for an EDGE — the same kind-branch `set_shape_hidden`/`set_shape_outline_hidden`
  already use).
- **New shapes have no outline.** `AddShapeTool`/`editor_shell._on_make_shape_requested` pass
  `Color.TRANSPARENT, 0.0` instead of reading any "active style" off `ToolContext` — there is no
  more active-style concept, `ToolContext` lost all 12 of its outline-resolved fields
  (`outline_style`/`stroke_color`/`width`/`roughness`/.../`line_gap`). `LineTool` already had its
  own fixed black/thin default, independent of all this, and needed no change beyond a literal
  width-unit tweak (see below).
- **Editing an applied outline is reachable two ways, both landing on the same whole-shape editor**
  (`RawStrokeEditSession`/`LineToolController`, generalized from Lines-only to also cover a FACE's
  whole boundary at once — a face's boundary is one cohesive outline unit, same "shape" grouping
  used everywhere else in this codebase): middle-clicking any edge of the shape on canvas
  (`editor_shell._on_canvas_middle_clicked`'s EDGE branch now checks
  `TopologyOps.face_owning_boundary_edge` instead of the old `e.style != -1` check), or the
  Layers-panel row's "Edit Outline" context-menu item (reuses the existing `shape_whole_edit_requested`
  signal/handler, previously EDGE-kind-only for Lines' shift-click/dock-middle-click, now
  kind-agnostic via `TopologyOps.shape_outline_edge_ids`).
- **The Outline dock (`OutlinePanel`) is templates-only.** No more "active style"/"None" row/
  apply-to-selection — a single click (or double-click, no longer a distinguished gesture) on a
  template row just opens its editor. `OutlineStylesController` narrowed to pure template CRUD
  (add/edit/delete the library + drive the dock) — no `ToolContext` dependency anymore, since
  nothing it does ever touches a document.
- **Width became a float in grid-cell units** (was a raw, unscaled int "pixel-ish" value) — see the
  next section.
- **Copy/Paste Outline Style (2026-08-14) — same Layers-panel row menu, a format-painter shortcut
  that skips the template library entirely.** "Copy Outline Style" (shown next to "Edit Outline",
  only when the shape has one) snapshots the shape's own resolved fields via
  `TopologyOps.outline_style_from_edges` (first-edge-representative, same convention as
  `shape_outline_info`; includes the edge's own `EdgeGradient` stops if it has one, cloned into the
  snapshot's `gradient_stops`) into a plain `OutlineStyle` held on `editor_shell._outline_clipboard`
  — not a library entry, never persisted, survives an asset switch same as `_clipboard`. "Paste
  Outline Style" (always shown, greyed out while the clipboard is empty —
  `LayersPanel.set_outline_clipboard_available`) applies it via the exact same
  `TopologyOps.apply_outline_style` call "Set Outline" uses, so it's one undo step, no id-link, no
  new document field.

## Standing decisions

**Deleting a style lives on the
editor popup, not the dock row** (`ColorEditPopup`'s "Delete style" button, `outline_delete_requested`
→ `OutlineStylesController._on_delete_from_popup` → `_on_delete_requested`, which now just removes
the library entry — nothing left to unlink, see "Outline redesign" above). `OutlinePanel._Row`
originally had its own hover-reveal ✕ (a real overlapping `Button` toggling `.visible`) —
reproducibly flickered and ate clicks, because changing `.visible` on a child that occludes the
cursor mid-hover retriggers Godot's topmost-control recompute, ping-ponging `mouse_entered`/
`mouse_exited` on the row forever. First fix attempt (fade via `modulate.a` instead of `.visible`,
since alpha doesn't affect hit-testing) killed the flicker but the user still found it unreliable
in practice, so the button was removed from the row entirely rather than debugged further — delete
now only reachable from inside the style editor popup (already a deliberate click-to-open surface,
so no accidental-click guard/two-click-confirm is needed there, unlike the old row). If a future
dock-row hover-delete is ever added again, follow `PanelRow`'s pattern (`ui/panel_row.gd`, used by
`LayersPanel`/`FileSystemPanel`) — a hand-drawn glyph + manual `Rect2.has_point` hit-test in
`_gui_input`, no overlapping `Control` at all — rather than a real overlapping `Button`.

**Textured Outlines = dash/cap/join/multi-line strokes on edges.** Closes the "dashed/dotted
strokes" item `OutlineStyle` was left extensible for. Two pure geometry modules, both
zero-dependency like `SketchStroke` (`features/dash_splitter.gd` / `features/stroke_ribbon.gd`):
`DashSplitter.split(base, dash_length, dash_gap)` walks a polyline by cumulative arc length into
"on"/"off" runs (0/0 = solid, unchanged fast path); `StrokeRibbon` turns a centerline into either
a cheap per-point-normal `offset()` (the `line_count` multi-line/double-stroke fan-out) or a
fillable `build_polygon(base, width, cap, join)` — two offset side rails + join geometry at
interior bends (`Join.MITER` falls back to `Join.BEVEL` past `MITER_LIMIT` or on a near-180°
reversal) + cap geometry at both ends (`Cap.BUTT`/`ROUND`/`SQUARE`). `CanvasView
._edge_needs_ribbon(e)` gates the more expensive ribbon draw path (`_draw_ribbon_edge`) — dashed,
multi-line, or cap/join not both `BUTT`/`MITER` (Godot's `draw_line`/`draw_polyline` have no cap/
join control at all, so their native flat-quad rendering only actually matches `BUTT` cap +
`MITER` join; **`EdgeData`'s own default is `ROUND`/`ROUND`, so the overwhelming majority of edges
in every asset take the ribbon path** — fixed 2026-08-09, see `../../DEVLOG.md`, reversing an
earlier (2026-08-01) version of this check that treated `ROUND`/`ROUND` as the "no extra draw
needed" case and silently rendered every default-styled edge butt-capped, leaving a visible gap at
any shared vertex between two edges meeting at a sharp/reflex angle). Once in the ribbon path,
cap/join render as a real filled polygon (`build_polygon`), not a plain `draw_polyline` — cap/join
have no visual meaning on a bare polyline (Godot's own line draw has no cap/join control), so this
is the only place they're actually visible; `OutlinePanel`'s row preview and `ColorEditPopup`'s
`_StylePreview` mirror this exactly, so a Cap/Join choice always shows *somewhere* in-app, not
only in the exported SVG. Export mirrors the geometry: `SvgExporter._ribbon_edge_svg` walks the
identical `SketchStroke.passes → StrokeRibbon.offset ×line_count → DashSplitter.split` sequence
and emits one plain stroked `<path>` per "on" run (`stroke-linecap` set from `e.cap`; no
`stroke-linejoin`/`stroke-dasharray` attribute — dashing is real split geometry, not a CSS
dasharray). Cross-edge corner joins (two separate `EdgeData` records meeting at a shared vertex)
are still never fused into one ribbon — but a `ROUND` cap draws a full disc at each edge's own
endpoint, which in practice covers the joint regardless of angle, so this is no longer visible for
the common (default) case; `BUTT`/`SQUARE` caps can still show a gap at a sharp/reflex shared
vertex, matching what the exported SVG's own per-edge `<line>`/`<path>` elements would render too.
Still deferred (see `../../TODO.md`): only a 2-number `(dash_length, dash_gap)` pair is modeled,
not SVG's full arbitrary-dash-array generality. See `../../DEVLOG.md` 2026-07-04 (3). **Procedural texture patterns on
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
- `OutlineStyle` — id/name/color/width (grid-cell units)/roughness/bowing/sketch_passes/
  dash_length/dash_gap/cap/join/line_count/line_gap. A template's own shape — never referenced by
  id from `EdgeData`.
- `OutlineStyleLibrary` — id-keyed collection, `seed_default_if_empty`.
- `OutlineStyleLibraryIO` — editor's own `outline_styles.json`.

Feature (`features/`):
- `TopologyOps.apply_outline_style(doc, edge_ids, style)` / `clear_outline(doc, edge_ids)` — the
  one-shot "Set Outline"/"Remove Outline" field copies (no session/undo-step machinery of their
  own — the caller, `editor_shell`, wraps each in `ctx.begin_change()`/`end_change()`).
- `TopologyOps.shape_outline_edge_ids(doc, kind, seed_id)` — boundary for a FACE, standalone chain
  for an EDGE; `TopologyOps.face_owning_boundary_edge(doc, edge_id)` — the face a boundary edge
  belongs to, or -1 (sibling to `is_standalone_edge`, which is now implemented in terms of it).
- `RawStrokeEditSession` — live preview-on-drag literal-field edit of one or more edges, commit/
  cancel, one undo step (mirrors `RecolorSession`) — see `LINE_GROUPS.md`, now also the whole-shape
  outline editor for a FACE's boundary, not just standalone Lines.
- `SketchStroke` — pure hand-drawn wobble (see "Hand-drawn" above).
- `DashSplitter` / `StrokeRibbon` — pure dash-splitting / cap-join-aware ribbon geometry (see
  "Textured Outlines" above).

UI (`ui/`):
- `OutlinePanel` — one row per `OutlineStyle`, full-row line-preview drawn at the style's own
  color/width/dash/cap/join/multi-line — no name shown, no delete control on the row itself;
  templates-only: a click (single or double, no longer distinguished) just opens the style editor.
  "New style…" button.
- `SetOutlinePopup` — the "Set Outline" template picker: reuses `OutlinePanel._Row` outright for
  its rows (same swatch/hover/click), point-anchored at the triggering click
  (`LayerOpacityPopup`'s `open`/`_popup_sized` idiom). Owned by `editor_shell.gd`.
- `ColorEditPopup.edit_outline(name, color, width, roughness, bowing, passes, dash_length,
  dash_gap, cap, join, line_count, line_gap, at)` — a second popup mode alongside the plain
  `edit(color)` recolor mode: adds a name field, a width `HSlider` (0.0-2.0, step 0.1, grid-cell
  units), cap/join segmented-button rows, a dash-preset dropdown (Solid/Dashed/Dotted/Custom;
  presets scale off an effective-px width, `slider value * _DASH_WIDTH_SCALE`, since dash_length/
  dash_gap themselves stayed in their old unit) + length/gap spinboxes, a line-count/gap row, a
  live `_StylePreview` (a synthetic bent sample run through the same offset/dash/ribbon pipeline as
  `CanvasView._draw_ribbon_edge`, so cap/join is visible even though a real straight edge has no
  interior bend to show it on — its own `width` field scales by a local `CELL_PX` constant), and a
  "Delete style" button (danger-colored, single click, `outline_delete_requested`) — resolves to
  `outline_committed`/`outline_cancelled` instead of `color_committed`/`edit_cancelled`.
  `edit_segment(...)` is the same controls minus the name field/Delete button, used by
  `LineToolController` for the per-shape raw-stroke editor (never a named library entry).
- `CanvasView` — a dashed/multi-line edge takes `_edge_needs_ribbon`/`_draw_ribbon_edge`'s cap/
  join-aware ribbon-polygon path rather than the plain/sketchy fast path; edge stroke width =
  `e.width * _base_cell_px * zoom` (`e.width` is grid-cell units), selected/hover are a floor on
  top, not a fixed override. `edges_visible()` is NOT tool-mode-gated (see `../../CLAUDE.md`'s
  `CanvasView` bullet, 2026-08-05) — an edge's stroke is part of the exported art, always drawn
  regardless of tool/mode, gated only by the manual View Options "Edges" pref.

Coordinator (`main/`):
- `OutlineStylesController` — pure template CRUD: the library + its `Autosaver` + the Outline
  dock's editor popup (add/edit/delete). No `ToolContext`, no active-style resolution, no
  apply-to-selection — none of that exists anymore. Held by `editor_shell.gd`.
- `LineToolController` — owns the per-shape raw-stroke editor popup (`edit_segment` mode) driving
  `RawStrokeEditSession`; `editor_shell` routes both the middle-click/shift-click Line gestures and
  the generalized FACE-boundary middle-click / "Edit Outline" menu item into it. See `LINE_GROUPS.md`.

## Related precedent this feature borrows from

- `TEXTURES.md` "Texturized colors" — the game-wide-library + "library edit, no undo" precedent
  `OutlineStyleLibrary`/`OutlineStylesController` still follow. The id-link + resolved-cache
  convention `OutlineStyle` originally also borrowed from Texturized colors was reversed by the
  2026-08-05 redesign above — Texturized colors itself is unaffected, still fully live-linked.
