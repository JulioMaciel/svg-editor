# Stroke — a real painted band along a face's own boundary

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture
map and Standing decisions sections).

## What it is

A real band painted along a face's OWN boundary, with arbitrary float width, three alignments
(INSIDE/CENTER/OUTSIDE), and three joins (MITER/ROUND/BEVEL). **It is a property, not geometry** — no
face, vertex or edge is created for it, so it isn't capped, doesn't lock the parent's vertex count,
doesn't freeze when a vertex is inserted, and needs no per-tick resync pass. A stroke can't be
hand-edited vertex-by-vertex — it's always exactly what `width`/`align`/`join` resolve to.

**The retired per-shape Border** (2026-10-06, the Outline merge): the grid kind used to carry a second
outline affordance, a derived *face* offset one cell outward and re-derived every tool tick
(`border_of` / `resync_borders`). It was retired into this feature — **Add Outline** (an OUTSIDE stroke,
the Outline page's button and the Layers shape menu's item) does its job live, with none of its
limits (it blocked Split/Grow/Bridge/Simplify/Fit, locked the parent's vertex count, and offset by a naive
miter). A one-time migration turned the 11 stored Borders (2 assets) into ordinary shapes named
`<parent> outline` — same fill, same loop, same z-slot, so every render stayed pixel-identical; they just stop
following their parent (the 2 instance Borders became static). The store carries `FORMAT_VERSION` 56 and no
`border_of`/`border_offsets`/`border_width`/`border_authored` keys; a stale key is ignored on load and never
written back.

## Data model

Four fields on `FaceData` (`documents/face_data.gd`):

```gdscript
var stroke_width: float = 0.0     # 0 = no stroke. Grid cells, arbitrary float.
var stroke_color: Color = Color.BLACK
var stroke_align: int = StrokeAlign.CENTER    # enum: INSIDE, CENTER, OUTSIDE
var stroke_join: int = StrokeJoin.MITER       # enum: MITER, ROUND, BEVEL
```

`FaceData.has_stroke()` gates on both width AND alpha (`stroke_width > 0.0 and stroke_color.a > 0.0`),
so a fully transparent stroke costs no Clipper work anywhere in the pipeline. `FaceStore` gets the
matching setters (`set_stroke`, `set_stroke_width/_color/_align/_join`, `clear_stroke`, `has_stroke`),
all in `set_fill`'s guarded shape.

**The field default is `CENTER`, but a FRESH stroke grows `OUTSIDE`.** The two are different things:
`stroke_align = CENTER` (and `to_json` omitting it at CENTER) is the *stored-data* convention — an absent
key IS CENTER in every document already in `library.svgartdb`, so flipping it would silently re-align
every existing stroke. What a stroke *starts as* is the sticky default (`ctx.stroke_default_align`,
factory OUTSIDE), stamped when a face's width first rises above 0 — see "Sticky defaults".

**Stroke is a THIRD independent axis**, alongside TINT (fill/gradient) and TEXTURE (pattern_recipe) —
`FaceData`'s own header comment describes all three. None of the three clear each other: a face can be
gradient-filled, pattern-linked, AND stroked, all at once, exactly like the SVG kind's `SvgNode`
already carries fill and stroke together.

Serialization follows the established omit-when-default convention: `stroke_color`/`_align`/`_join`
are nested inside the `stroke_width > 0.0` guard in `to_json`, so a strokeless face serializes
byte-identically to a pre-feature document — no `FORMAT_VERSION` bump needed, and no existing asset's
content hash or export-cache entry shifted.

## The shared resolver — `features/face_stroke.gd`

This is the single most important piece: `CanvasView`'s draw path and `StrokeBoundarySampler`'s export
bake both call `FaceStroke.resolve(ring, width, align, join)` on their OWN already-sampled boundary
ring, so a preview and its bake can never disagree about what a band looks like — the same discipline
`SvgFlatten.node_geometry` already enforces for the SVG kind's own stroke. The SAME file gained a
sibling, `resolve_open(pts, width, join, cap)`, for a Line's own OPEN chain (no align, no winding
normalization, `>= 2` points not `>= 3`) — see `.claude/docs/LINES.md`.

```gdscript
static func resolve(ring: PackedVector2Array, width: float, align: int, join: int) -> Dictionary
    # -> {"outers": Array[PackedVector2Array], "holes": Array}
```

Index-parallel, exactly `SvgFlatten.split_outers_and_holes`' own contract (`holes[i]` is the array of
hole rings belonging to `outers[i]`). Plural on purpose: a pinched or self-crossing loop can
legitimately resolve to several disjoint bands.

**Winding is normalized once**, at the top of `resolve`, against `TopologyOps.signed_area`'s own
convention (screen Y-down: clockwise loops are positive — this repo's canonical grid winding):

```gdscript
var r := ring.duplicate()
if TopologyOps.signed_area(r) < 0.0:
    r.reverse()
```

Per-alignment Clipper calls:

| Align | Calls |
|---|---|
| CENTER | `RegionBool.offset_polyline(r, width * 0.5, join, Geometry2D.END_JOINED, detail)` — `SvgFlatten._append_stroke`'s own closed-subpath call, plus the `detail` below |
| INSIDE | `RegionBool.offset_polygon(r, -width, join, detail)`, then the result subtracted from `[r]` via `Geometry2D.clip_polygons` |
| OUTSIDE | `RegionBool.offset_polygon(r, +width, join, detail)`, then `r` subtracted from that |

**True round corners** (2026-10-06, the Outline merge; bumped `AtlasManifest.VERSION` 13 → 14, one full re-bake).
Clipper flattens an arc to a fixed ~0.25-unit tolerance (never finer than a quarter of the offset), so a ROUND-joined
stroke a fraction of a cell wide rounded a sharp corner off as a one-segment CHAMFER. `FaceStroke._detail(width) =
RegionBool.arc_detail(clampf(width * 0.1, 0.001, RingRefit.DEFAULT_TOL))` — exactly the Layer Outline's rule at its
default Smoothness (`LayerOutline.fit_tol`; a test pins the equality) — and `RegionBool.offset_polygon` /
`offset_polyline` offset in a `detail`-times scaled space (ring and offset multiplied, the result divided back),
dividing that tolerance by `detail`. Only a ROUND join (or a ROUND end cap, for a Line) has arcs: **MITER and BEVEL
take the plain `Geometry2D` call, byte for byte** (pinned by a test). `resolve`, `resolve_open` and `resolve_many`
all use it, so canvas, bake and the Fit ghost agree for free, and the canvas cache key is unchanged (the detail
is a function of the width, already in it). `tools/bench_stroke.gd` measures the cost on the real store.

All three route through `SvgFlatten.split_outers_and_holes` — never a fourth copy of ring
classification anywhere in the codebase.

**Why INSIDE/OUTSIDE are a boolean difference, not an asymmetric offset:** `offset_polyline` cannot
produce an asymmetric band at all. The difference form additionally guarantees the band's shared edge
is bit-for-bit the same ring the fill was triangulated from, so no hairline seam can ever open between
fill and stroke at any zoom. And Clipper's difference degrades cleanly at a concave corner sharper than
the width — where `TopologyOps._inset_loop` (the naive miter offset the retired Border used)
self-intersects with no miter-limit or bevel fallback. **`FaceStroke.resolve` deliberately does not reuse
`_inset_loop`** — that weakness is not tolerable for an arbitrary-width stroke.

### Degenerate cases

| Case | Behaviour |
|---|---|
| `width <= 0` (the default) | empty return, before any Clipper call — a strokeless document pays zero Clipper cost anywhere |
| `ring.size() < 3` | empty return |
| **INSIDE wider than the shape's own half-thickness** | `offset_polygon(-width)` returns no inner ring to subtract, so the difference accumulator is left as the untouched input ring → **the stroke fills the whole face**, the correct Figma behaviour (not emptiness) |
| A 3-point COLLINEAR ring (zero area — not a shape `TopologyOps` would ever actually produce) | Clipper's honest answer is a real thin band around the line, not nothing; `resolve` does not special-case this |
| Clipper returns 0 or >2 rings (a pinched/self-crossing loop) | the plural return shape carries whatever comes back; the only hard requirement is no NaN and every ring ≥3 points |

`outward_reach(width, align)` is the analytic (no-Clipper-call) twin: INSIDE → 0, CENTER → `width/2`,
OUTSIDE → `width`. It drives `ExportBounds`' padding (below). A `JOIN_MITER` corner sharper than a
right angle reaches further along an axis (Clipper's fixed miter limit of 2: up to 2x the offset at a
60-degree corner, squared off past that); `FaceStroke.corner_tips` gives those points exactly and
`ExportBounds._stroke_tips` merges them into the frame (2026-09-26 -- the one-cell slack it used to
rely on clipped a wide stroke's spike).

**The one fact this file could not verify by reading code alone** — `Geometry2D.offset_polygon`'s
delta sign for this repo's winding convention — is pinned by `face_stroke_test.gd
::test_outside_grows_area` (OUTSIDE must grow total area). It passed on the first real run; if it ever
regresses, the fix is the single winding-normalization line above.

### A compound's pieces stroke as ONE shape — `resolve_many`

The members of one compound shape sharing one identical stroke — notably a shape split around a hole
(`RegionBool.split_holes`), whose pieces share cut lines — are grouped by `CompoundStroke.plan` and
resolved together by `FaceStroke.resolve_many`: the band follows their UNION's boundary, so no cut
line is stroked. It is drawn and baked once, at the group's frontmost member (the anchor); the other
members draw no stroke. `resolve_many` of a single ring is `resolve`, so a lone face is untouched.
Full detail in `COMPOUND_SHAPES.md` "Stroking a compound".

## Canvas draw — `ui/canvas_view.gd`

Drawn in `_draw_faces_and_edges`'s per-face body, immediately **after** the fill (`_draw_face_fill`)
and **before** the hover/selection outlines:

```gdscript
if f.has_stroke():
    _draw_face_stroke(f, fid, face_dim)
```

Stroke-over-fill is Figma's default and matches `SvgFlatten.node_geometry`'s own append order.

**A separate cache, `_stroke_poly_cache`** — deliberately not a slot in `_face_poly_cache`, because
`_face_points`/`_face_poly_cache` is traced by hover,
the selection outline, and boundary-edge drawing, all of which must keep tracing the face's own plain
loop; and a stroke entry has a fundamentally different shape (N bands, each with its own points/index
array) that doesn't fit the `{sig, world, idx, screen, view}` single-polygon record. Each `world[i]` is
`SvgFlatten.bridged_polygon(outers[i], holes[i])` — the keyhole bridge is DRAW-ONLY (the bake subtracts
holes analytically instead, see below) and never reaches the export. `_build_stroke_entry` falls back
to `SvgFlatten.planarize` for a band whose bridged polygon fails to triangulate (self-crossing), the
same one-shot recovery `_build_svg_entry` already uses for an SVG node.

**`_stroke_signature(f)` = `_face_signature(f)` plus exactly three floats**: `stroke_width`,
`float(stroke_align)`, `float(stroke_join)`. **`stroke_color` is deliberately excluded** — it's applied
at submit time in `_draw_face_stroke`, not baked into the cached geometry, so a live colour-picker drag
re-uses the cached bands at zero Clipper/triangulation cost. `_face_signature` itself is never touched
— adding stroke fields there would re-triangulate the FILL on every tick of a width drag, for nothing.

A holed face's stroke resolves from its own outer boundary (`_face_world_points(f)`), never from the
bridged polygon — feeding a zero-width bridge slit to Clipper would offset it into a real, visible
notch. So a holed face is stroked around its outer boundary only; the hole is its own `FaceData` and,
if it has its own stroke, draws it around its own rim for free through the same per-face branch.

Preview alpha and layer opacity reuse the same `face_dim` the fill just used
(`layer_opacity * preview_alpha * filter_dim`) — the shape-level preview-alpha rule is documented as
fill-only *because* a boundary edge can be shared between two adjacent faces; a stroke is never
shared, so it sits on the fill side of that line. A stroke needs no preview-alpha cascade either, since it is
never a separate face.

Housekeeping mirrors `_face_poly_cache` exactly: `_prune_stroke_poly_cache()`
alongside the other two prunes, `.clear()` alongside the other two on document switch, and a
`view_stroke_points(f, fid)` test seam going through the real cache.

## Export — `features/stroke_boundary_sampler.gd`, `features/export_bounds.gd`

Inside `StrokeBoundarySampler.build`'s per-face loop, right after a face's own fill entry:

```gdscript
if f.has_stroke():
    if _append_stroke(doc, f, offset, polygons, holes, colors, paint, pattern_recipe_ids, tint_target):
        any_holes = true
```

`_append_stroke` mirrors `SvgFlatten._append_stroke`: resolve via `FaceStroke.resolve`, then append
each band as its own index-parallel entry (`colors = f.stroke_color`, `paint` invalid, `pattern_recipe
= -1`, `tint_target = false`). Appending right after the parent is what makes stroke paint OVER fill —
`PolygonSdf.nearest_polygon_index` resolves topmost-containing-wins by higher index, the same order the
canvas already draws in.

**The inner ring MUST travel as `PolygonSdf`'s per-shape `holes` entry.** A CENTER or INSIDE band is a
real annulus; without its hole, the bake treats it as a solid disc — the shape fills with stroke
colour AND the baked silhouette reads solid where it should show the parent's own coverage underneath.
`holes` is already threaded end to end from `AtlasExportCoordinator` through `PolygonSdf.bake`/
`bake_color`, so nothing downstream of `atlas_export_coordinator.gd:208` changes.

**The easiest bug to introduce here:** `build`'s return line collapses `holes` to `[]` when its own
`any_holes` flag is false. A stroke's own hole-bearing bands MUST set that flag too, or the entire
`holes` array — including any unrelated band's own entry — gets discarded and every stroked
shape bakes as a solid disc. Covered by `stroke_boundary_sampler_test.gd
::test_stroked_face_emits_a_second_entry_right_after_its_own`.

`ExportBounds._padding_cells(doc, visible_edges)` — a seam that already existed with both params
unused — now returns `SLACK_CELLS + _max_stroke_reach(doc)`, one linear pass over the same
visible/non-hidden walk, taking the max of `FaceStroke.outward_reach` across every stroked face. No
Clipper call, since `outward_reach` is analytic. A wide OUTSIDE stroke visibly grows the export region
(and the status bar's displayed region) — intended, not a regression. The old header comment claiming
"edges have no stroke width of their own anymore, no extra padding needed" was true when written and
is now wrong; it has been rewritten.

## UI — toolbar toggle + the Outline page's Shape face (bottom dock)

**Button**: `ToolButton.Glyph.STROKE` (appended at the end of the enum, never inserted — a thick outer
ring + thin inner ring, reading as "a shape with a fat painted outline"), labelled **Outline**. Built inline
in `ToolBar._ready()`, outside `_add()` so it never joins the exclusive tool-mode `_group` — a
**persistent toggle** that never unpresses the live edit mode, the same construction as the grid Filter
button beside it. Pressing it opens the **Outline page of the bottom ContextDock** (2026-10-07: it lived in the Paint
column, after Vertex Color, from 2026-10-03; the user moved it back under the canvas) on its Shape or Layer face
(`OUTLINE.md`); unpressing (or its X) closes it. Keyboard: `ShortcutActions.SEL_STROKE` (the id is kept — persisted
bindings — only its description reads "Toggle the Outline page").

**Enablement — one shared predicate, `TopologyOps.stroke_candidate_faces`**, used by every apply handler
(and, until the Outline merge's later phases, the toolbar's `_refresh_outline_enabled()`), so a button can
never be enabled on a face the op would then refuse. It accepts a Shape Component MASTER (its stroke
propagates to instances) and a face on a Component MASTER layer, but **refuses a Shape Component INSTANCE**
(its whole paint, stroke included, is rewritten from its master on every `end_change()`,
`ShapeComponentOps._resync_one_shape_instance`) **and a face on a Component INSTANCE layer**
(`ComponentOps.is_instance` — `ComponentOps._resync_one_instance` mirrors the master layer's stroke onto it,
unconditionally, so a cleared stroke clears too). A direct stroke there would be silently reverted the next
tick; refusing it up front is why the Add/Remove Outline buttons and menu items follow the same rule
(`TopologyOps.outline_add_targets` / `outline_remove_targets`: per shape, every compound member, skipping
Layer Outline shapes).

Legal = Face or Shape mode with 1+ eligible face selected (`_outline_mode_active()` +
`_stroke_targets()`), wired into all four staleness-prone refresh sites: `_refresh_for_document`,
`_on_selection_changed`, `_refresh_tool_ui`, `_after_model_change`.

**`ui/shape_outline_panel.gd`** (`ShapeOutlinePanel`, a `ContextPage` — the Shape face of the Outline dock page; it was the floating
top-left `StrokePanel` until 2026-10-03, then a Paint-column section until 2026-10-07) — built entirely in `_init()` (the
shell seeds it while still detached during boot, same reason `CurveKindPanel` is) and adopted by the dock
(`_context_dock.add_page`). Its own `visible` is the open/closed state. Title bar "Outline" + the Shape | Layer switch +
close; fixed `TALL_BODY_H` height like the Layer face. Controls: width `SpinBox` (**in export pixels** — see "Width in pixels" below) · align radio row (icon-only,
`ButtonGroup.allow_unpress = true`) · join radio row (same) · **cap radio row (same template — a Line's own
half of this panel, see `.claude/docs/LINES.md`; `set_align_enabled`/`set_cap_enabled` grey out a whole row,
disabled while the current targets are lines/faces respectively)** · a colour swatch that opens a DEDICATED
`ColorEditPopup` instance (`_stroke_color_popup`, NOT the shell's `_color_popup`, which is wired
one-purpose to the layer colour-tag editor) · **Add Outline** (a face with no stroke gets an OUTSIDE band at
the sticky width/align/join/colour, one undo step — the old Border's role, live) · Remove Outline (face-only —
a strokeless Line is invisible everywhere, see LineData's own class doc).

**A dock page.** It is one face of the Outline page, so it IS one of the mutually exclusive pages (`_close_op_pages`):
opening Filter/Subtract/Simplify/Fit/a target-op panel closes it and un-presses the toolbar toggle, and opening it closes
them. The shell also closes it on a document-kind switch (`_apply_document_kind`, after `_stroke_edit.cancel()`). The readout
carries the selection summary and the reason **Expand to Shapes** is off; the Add / Remove / Expand buttons are the Actions
column. No Apply / Cancel (the edits are live), so Esc does not close it.

**Mixed selection**: align/join show every button up (`common_stroke_align`/`_join` return -1 for a
mixed set — the same "nothing definite to show" contract `common_curve_kind` already established).
A face with no stroke counts as the sticky align in `common_stroke_align` (its `unstroked_align`
argument), since that is what its first band will be. Width/colour show the FIRST selected face's own
value — this codebase has no separate mixed-value indicator anywhere else either
(`RecolorSession.seed_color`'s own precedent), so Stroke doesn't invent one.

**Width in pixels** (2026-10-06, the Outline merge). A face's `stroke_width` stays **grid cells** (so
`scale_whole_document` keeps a stroke's export-px width invariant), but the width spin shows and takes **export
pixels**: `ShapeOutlinePanel.set_px_per_cell(ppc)` sets the conversion, `set_width(cells)` shows `cells * ppc`, and
`width_previewed` / `width_committed` still emit cells (so `StrokeEditSession` and the handlers are untouched).
The spin's step is 0.01 (seeding a stored width must never snap it), its arrows step 0.25 and its cap is 64
cells' worth of px. The shell pushes `_doc.px_per_cell` on every sync (`_push_outline_scale`, which also covers
open, document switch, undo/redo and a Settings px-per-cell change, `_on_px_per_cell_changed`). A 5 px outline is
5/16 of a cell at 16 px/cell and 5/8 at 8.

**Sticky defaults** — `ctx.stroke_default_width_px/_align/_join/_color`, the exact 3-touch-point pattern
`curve_default_kind` established: field on `ToolContext`, key + factory default in
`core/settings_keys.gd`'s `SECTION_UI` block (width as a `UI_STROKE_DEFAULT_WIDTH_PX_MILLI` int, Settings having
no float accessor; **factory 5 px**, the Layer Outline's own default — the old cell-valued
`stroke_default_width_milli` / `line_default_width_milli` keys were dropped with no conversion, so a saved sticky
width reset to 5 px once), loaded at boot, written on every
commit (`ToolContext.px_to_cells` converts at use: a fresh outline, the seed of a stroke-less face, a new Line). One click on Width/Align/Join/Colour does two things at once: applies to the current selection
AND becomes the sticky default — `CurveKindPanel`'s own "one click, two jobs" idiom. With nothing
selected the panel shows those defaults.

**Align is the one default a fresh stroke actually starts from** (user request, 2026-10-02: *a new stroke
grows OUTSIDE; Inside and Center — both ways — are one click away*). A face with no stroke
(`stroke_width <= 0`) has no alignment of its own: `StrokeEditSession._set_face_width` stamps
`ctx.stroke_default_align` onto it the moment its width first rises above 0 (live preview and commit
alike, so the preview already grows the right way and the whole fresh stroke is ONE undo step). A face
that already has a stroke keeps its own through any width edit. Consequences wired to the same rule:
the align row reads the sticky default for a stroke-less selection (`common_stroke_align`'s
`unstroked_align`), and an align pick with only stroke-less faces selected moves just the default —
`any_face_of_other_stroke_align` ignores them, so no dead undo step. Factory default:
`SettingsKeys.DEFAULT_STROKE_DEFAULT_ALIGN` / `ToolContext.stroke_default_align` = OUTSIDE (a saved
`stroke_default_align` in `settings.cfg` — the user's own earlier pick — wins over it).
`SvgToGrid` and Close Path still write CENTER explicitly: those strokes are faithful conversions of a
centred source, not fresh ones. Width, join and colour defaults are NOT stamped onto a fresh stroke (it
starts at the face's own BLACK/MITER and whatever width is typed) — see Known gaps.

## Undo contract

| Handler | Contract |
|---|---|
| Align/Join pick, Remove Stroke | `begin_change()` + `end_change()`, with a READ-ONLY pre-check first (`TopologyOps.any_face_of_other_stroke_align/_join`, `any_face_has_stroke`) so a no-op re-click or an already-strokeless Remove pushes no undo step — `_on_curve_kind_picked`'s exact idiom. An align pick over stroke-less faces only moves the sticky default (no step) |
| Width/Colour live drag | `preview_width`/`preview_color` mutate + `doc.emit_changed()` only, no history — a `StrokeEditSession` (`features/stroke_edit_session.gd`) tick |
| Width/Colour release | `commit_width`/`commit_color` — the rewind idiom (`_restore(); begin_change(); apply(); end_change()`), collapsing the whole drag into ONE undo step, same shape `RecolorSession.commit` uses |

`StrokeEditSession` extends `RecolorSession`'s single-axis idea to two independently
previewable/committable axes (width, colour) with **separate per-axis dirty flags** (`_dirty_width`/
`_dirty_color`) rather than one shared flag — a shared flag would let a colour commit silently consume
a pending, uncommitted width preview's dirty bit (or the reverse). `flush()` is the resync-on-
selection-change entry point (`editor_shell._resync_stroke_edit`, mirroring `_resync_flat_recolor`):
it commits whichever ONE axis (if any) is actually mid-drag, using that axis's own last-previewed
value, since a caller resyncing on every selection change can't know which control the user was
dragging and shouldn't have to guess. Added to `_cancel_live_sessions()` (cancel, not flush, before
undo/redo replaces the document) and to `_apply_document_kind` (cancel before a document switch, not
the panel-close path's own commit-on-close flush — a live drag must be ABANDONED, never committed,
once the document underneath it is about to be swapped, since `_faces`' snapshot holds face ids from
the OLD document that would otherwise silently mismatch the new one's).

## Interaction rulings

| Area | Ruling |
|---|---|
| `split_face` | new half inherits the whole stroke, alongside fill/gradient/pattern/tint_target/hidden/part_of — a stroke is paint, not identity |
| `hull_faces` | the FRONTMOST candidate donates its stroke, alongside fill/gradient/layer — the established "topmost wins" rule |
| `duplicate_layer`, `commit_duplicate_scaled` | both carry the stroke onto the copy; `commit_duplicate_scaled` additionally SCALES `stroke_width` by the same factor it scales curve control offsets by (a spatial quantity) |
| `ClipboardOps.paste_selection` | carries the stroke — `FaceData.from_json` already parses it, no id remap needed (a stroke references nothing) |
| `ShapeComponentOps._resync_one_shape_instance` | syncs master → instance UNCONDITIONALLY, like `pattern_recipe` — no per-instance override exists (unlike fill's `instance_fill_override`); `stroke_candidate_faces` refuses a direct edit on the instance for exactly this reason |
| `SvgToGrid._emit_stroke` | A filled+stroked SVG node's stroke converts to a real `FaceData.stroke_*` property (exact width, exact colour, mapped join, always `StrokeAlign.CENTER` — SVG strokes always are) rather than the old fixed-1-cell Border. Applies to a hole subpath's own face too (an SVG stroke paints every subpath of a node, hole rims included). The one remaining gap: a node with `paint_order = STROKE_FILL` still warns, since a grid Stroke always paints over its own face's fill. See `.claude/docs/SVG_ASSETS.md`'s "Curves survive; two other things do not" |


## Known gaps

- No gradient or textured stroke paint (flat colour only) — `paint` is always an invalid `Callable`
  for a stroke entry, `pattern_recipe_ids` always `-1`.
- No per-instance stroke override (see the interaction table above).
- A fresh stroke (a face's first width above 0, or Add Outline) is stamped with the sticky align, join and colour,
  and the width/colour rows read the sticky defaults for a stroke-less selection (`StrokeEditSession.seed_width` /
  `seed_color`).
- Remove Stroke then re-adding a width gives the sticky align, not the removed stroke's: `clear_stroke`
  keeps align in memory, but a fresh band re-seeds it (colour/join do come back).
- No dash pattern — no `Geometry2D` call dashes a polyline; a real chopping pass before the offset
  call, not attempted. Caps ARE designed now: a Line (`.claude/docs/LINES.md`) is the "open path"
  case this doc used to say never existed, with its own `stroke_cap` and `FaceStroke.resolve_open`.
- A holed face's own stroke never reaches around the hole it cuts; only the hole's OWN stroke (if it
  has one) paints its rim.
- `Geometry2D` exposes no miter-limit knob (Clipper's default 2 applies); the grid kind's frame
  holds the spikes exactly (`FaceStroke.corner_tips`), the SVG kind's bounds come from its real
  flattened bands already.
- Grid Filter DOES have a stroke criterion (presence + colour, `.claude/docs/FILTER.md`) —
  no width axis, since a bulk width edit is what this panel is already for once presence/colour has
  selected the right faces.

## Standing decision (moved from CLAUDE.md, 2026-09-26)

The full text CLAUDE.md carried before it was condensed; CLAUDE.md now keeps a one-to-three-line
invariant pointing here.

**A Stroke is a face PROPERTY, resolved at draw/bake time by ONE shared function.**
`FaceData.stroke_width` (0 = none), `stroke_color`, `stroke_align` (INSIDE/CENTER/OUTSIDE) and
`stroke_join` (MITER/ROUND/BEVEL) paint a real band along a face's own boundary — no second face, no
derived vertices, nothing for `delete_shape`/`connected_component` to know about. (It replaced the per-shape
Border, a derived face re-derived every tick — retired 2026-10-06.)
**`FaceStroke.resolve(ring, width, align, join)` is the only implementation** — `CanvasView
._draw_faces_and_edges` and `StrokeBoundarySampler.build` both call it on their own already-sampled
boundary ring, so a preview and its export can never disagree about a band, the same discipline
`SvgFlatten.node_geometry` already enforces for the SVG kind. CENTER is `offset_polyline
(..., END_JOINED)`, `SvgFlatten._append_stroke`'s own call (a ROUND join's arcs refined, "True round corners"); INSIDE/OUTSIDE are a boolean
difference against the face's own polygon (`offset_polygon(±width)` then `clip_polygons`), **not**
`TopologyOps._inset_loop` — that naive miter offset self-intersects at a concave corner sharper than
the offset and has no bevel/round fallback, the precise weakness an arbitrary-width stroke would
expose. Rings come back classified by `SvgFlatten.split_outers_and_holes`, never a fourth copy of that
logic, and the resolver returns MANY bands (a pinched or self-crossing loop legitimately makes
several), each with its own holes. Three consequences that are easy to break: a band is an annulus,
so its inner ring MUST travel as `PolygonSdf`'s per-shape `holes` entry or the bake fills the shape
solid with stroke colour — and `StrokeBoundarySampler`'s `any_holes` flag must be set from a stroke
too, or the whole `holes` list is collapsed away at return; the canvas caches resolved bands in a
THIRD cache (`_stroke_poly_cache`, keyed by `_face_signature` plus width/align/join but deliberately
NOT colour, so a colour drag re-uses the geometry) rather than in `_face_poly_cache`, whose points the
selection outline and hover highlight still trace; and an OUTSIDE or CENTER stroke reaches past every
vertex, so `ExportBounds._padding_cells` now adds the document's widest outward reach on top of
`SLACK_CELLS` — the header comment claiming no padding was needed was rewritten. The toolbar button
(labelled **Outline**) is a persistent toggle behind a shared predicate (`TopologyOps.stroke_candidate_faces` —
Face/Shape mode, 1+ eligible face, refusing a Shape Component instance whose paint is rewritten every
tick); it opens the Outline page (`ShapeOutlinePanel`, the Shape face) in the bottom dock — one of the mutually exclusive op
pages (2026-10-07; a Paint-column section 2026-10-03..07, before that the floating top-left `StrokePanel`). **A fresh stroke grows OUTSIDE** (2026-10-02): a face with
no stroke has no alignment of its own, so `StrokeEditSession` stamps the sticky `ctx.stroke_default_align`
(factory OUTSIDE) as its width first rises above 0, while the stored-data convention stays "absent
`stroke_align` = CENTER" (changing that would silently re-align every stroke already in the library). **A compound's pieces sharing one identical stroke are
stroked as ONE shape** — a shape split around a hole would otherwise stroke its cut lines.
`CompoundStroke.plan(doc)` is the one grouping (one pass, only stroked visible parts, ~76µs on the
biggest real asset — it runs every redraw; `group_members` applies the same rule to ONE compound, and
with `include_hidden` to a hidden one — the Layers grid thumbnail shows a shape as it looks visible,
LAYERS_PANEL.md "Grid view"): each group's band is `FaceStroke.resolve_many` over every
member's ring (their union, fused by `FUSE_EPS` so a float-noise seam still closes, then Minkowski
INSIDE/CENTER/OUTSIDE per region), drawn/baked ONCE at the group's ANCHOR — its frontmost member, so
the band paints over every member's fill — and the other members draw no stroke. `CanvasView`
(cached in the anchor's `_stroke_poly_cache` slot, keyed by every member's signature; a culled anchor
still draws it), `StrokeBoundarySampler` and FitCanvas's ghost all read the same plan. A member with a
different stroke strokes itself. Full detail in `.claude/docs/STROKES.md`.
