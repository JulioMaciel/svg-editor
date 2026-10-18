# The Context dock — one bottom panel for every contextual panel

Until 2026-10-04 the canvas was overlaid by 14 floating cards in four corners (the Mode buttons top-centre,
six exclusive "top-left" op panels, a bottom-left trio, a bottom-right angle panel, the SVG pair). Each one
hand-anchored itself (`anchor_*` helpers with host-height clamps and three documented "cached minimum size"
regressions), covered art, and leaned on a cross-close function for exclusivity. They now all live in ONE docked
panel under the canvas, and the Mode buttons are a flat strip above it. User request, 2026-10-04; it follows the
user's own direction (Paint column and View Options left the canvas the same way; the Outline went to the dock on 2026-10-07,
back from the Paint column where it had lived since 2026-10-03).

## Layout

```
canvas column (VBox, between the ToolBar and the Paint column)   ShellLayout.build_canvas_column
┌─ ModeBar ──────────────────────────┐  ~60 px; hidden for SVG docs
├─ _canvas_host (CanvasView) ────────┤  expand-fill, clip_contents (the only clip in the app)
├─ ContextDock: Operation page ──────┤  ContextPage, fixed height, one at a time
└─ ContextDock: Options strips ──────┘  ContextStrips, side by side
```

- **`ContextDock`** (`ui/context_dock.gd`): PanelContainer, PURE LAYOUT. `add_page(page)` / `add_strip(strip)`
  re-parent a panel; the dock hides itself while nothing in it is visible (zero canvas height when idle) and
  shows a rule between the lanes only while both are open. It follows each child's OWN `visible` -- never
  `is_visible_in_tree()`, which also flips when an ancestor hides (a Draw -> Textures workspace switch) and when
  the dock hides itself.
- **The shell stays the only coordinator.** It still shows a panel by setting `panel.visible = true`, still
  reads `panel.visible` ~300 times (Esc cascade, replans, closers), and still enforces exclusivity and teardown
  (`_close_op_pages`, each closer disarming ghosts/picks only while its own page is visible). The dock never
  closes anything.
- **`ContextPage`** (`ui/context_page.gd`, extends VBoxContainer): an operation page.
  `title bar (title · context line · badge · X)` over `body = Controls | Readout | Actions`.
  - *Controls*: section columns in a both-axis scroll (`add_section`, `add_group` for self-hiding facets).
  - *Readout*: wrapped report labels (`_readout_label`), vertical scroll, 240 px (`set_readout_width` narrows it for a
    dense page: Layer Outline gives 80 px back to its controls).
  - *Actions*: Cancel above the primary, which hugs the bottom-right (`_add_apply_cancel`, `_add_action`).
  - The scaffold the panels used to copy-paste (header, footer, `_dim_label`, `_small_button`, `_range_row`)
    lives here. Panels keep their own public signals/test seams (`apply_button()`, `report_text()`, ...).
- **`ContextStrip`** (`ui/context_strip.gd`, extends HFlowContainer): one tool-scoped options row (icon buttons,
  checkboxes, a gesture hint). It wraps onto a second row only on a narrow canvas.

**A page has a FIXED height** (`title bar + body_height`: `COMPACT_BODY_H` 104 for the one-or-two-row ops,
`TALL_BODY_H` 200 for the dense forms). Overflow scrolls INSIDE a zone -- all three zones are scrolls, so their
minimum height is zero. Otherwise a wrapping report line would resize the canvas under the user's cursor
mid-drag. Pinned by a test per page (`..._height_ignores_...`) and by `context_page_test.gd`.

## Which panel is what

| Panel | Lane | Shown while |
|---|---|---|
| `ShapeSimplifyPanel`, `ShapeSubtractPanel` (also Z), `TargetPickPanel` (Grow/Hull/Bridge), `FitCanvasPanel` | compact page | their toolbar toggle |
| `ShapeOutlinePanel` (the Outline's **Shape face**: a shape's live outline) | tall page | **Outline mode** (Mode bar, key 0) on the Shape scope; applies live, no draft; read-only until the selection has an outline |
| `LayerOutlinePanel` (the Outline's **Layer face**; also the selection silhouette's page, `open_selection`, frozen on its shapes) | tall page | Outline mode on the Layer scope (the page's switch, the row badge / menu); follows the active layer; stays open after Apply / Cancel / Remove |
| `GridFilterPanel` | tall page | the grid toolbar's Filter |
| `SvgFilterPanel`, `SvgColorsPanel` | tall page | the SVG toolbar's Filter / Colors (never together) |
| `CurveKindPanel` | strip | Edit tool in Curve mode |
| `DupScalePanel` | strip | the Dup Scale tool |
| `GradientSnapPanel` | strip | the Gradient tool |
| `ChainSelectAnglePanel` | strip, last (right end) | chain row: Edge/Curve mode; handle row: Curve mode / Gradient tool |

The Outline is ONE identity with two faces: both panels are titled "Outline", carry the same Shape | Layer switch in the
title bar (`OutlineScopeSwitch`, added with `ContextPage.add_title_control`), have the SAME `TALL_BODY_H` height (so a flip never
resizes the canvas) and are shown one at a time by the shell (`OutlineController.show_face`) while Outline mode is active (`OutlineController.sync_mode`);
`_close_op_pages` treats either as `keep` for the other. `OUTLINE.md`.

Not in the dock: View Options (the toolbar's bottom grid).

Real co-visibility, which is why there are two lanes: the Outline's Layer face open, then key 5 (Curve mode) = a tall page
over the Curve strip and the angle pickers. The dock stacks them (page above, strips below, a rule between).

## Canvas resize

A page opening or closing changes `_canvas_host`'s height, and so does the Mode strip (a grid <-> SVG switch).

- **Freeform docs (the default)**: `CanvasView._notification(RESIZED)` -> `fit_to_available` is a no-op, so the
  world point at the canvas's top-left stays pinned and the lost height is cropped off the bottom. That pin is a
  standing rule (`INFINITE_CANVAS.md`, `canvas_view_test.gd`), not centre-pinned on purpose. A freshly
  "contain"-framed asset has no margin, so a dock opening crops its bottom edge; the toolbar's Center button
  recovers.
- **Bounded docs (`tile_period > 0`, terrain)**: `fit_to_available` re-fits and recentres on every resize, so
  opening a page can re-zoom a tile. On a tall window the fit is width-bound, so it rarely changes. Not fixed;
  add a one-shot "keep zoom" flag on CanvasView if it ever bothers.
- `_apply_document_kind` re-frames the canvas after layout settles when the Mode strip flipped (the framing
  `_refresh_for_document` just did read the OLD host height).

## Gotchas learned building it

- **A script subclass's `_init()` must call `super()` first.** GDScript does not run a script base class's
  `_init()` for you (the page's `_controls` was null). `ContextStrip` takes its title: `super("Curve")`.
- **A container dock's MINIMUM sizes count** (floating overlays under a plain Control had zero layout impact).
  Controls scroll with a zero minimum, Readout/Actions have small fixed widths, strips wrap, and an options
  strip's checkboxes are separate flow children (a row of two would force the strip wider than a narrow canvas).
  `WindowStateController.ensure_fits_ui` runs only at boot/open and only grows the window.
- The page base owns `set_context(text)` / `context_label()`; the panels that already had `set_scope(rows, label)`
  keep it (Grid/SVG Filter, SVG Colors) and put the scope line in the title bar via `set_context`.
- `assert_eq` on nodes whose scripts hold typed arrays/dictionaries of script classes (ModeBar, ContextDock)
  logs "Failed to encode a path to a custom script": compare with `assert_true(a == b)` in tests.
- Carried over from the filters: chips live in a fixed-column GridContainer (never an HFlowContainer); a rebuild
  must `remove_child` BEFORE `queue_free`.

## Keyboard contract for pages (2026-10-18)

- **Enter** on the canvas presses the open page's primary button when it is shown and enabled (`ContextDock.apply_open_page`,
  from `GESTURE_CONFIRM`; KP Enter too); with no page open or Apply disabled it falls through to the tool gesture.
- **Esc** closes every page: Subtract / Simplify / Fit / target-op cancel, then the Layer Outline draft revert, and the Grid
  Filter / SVG Filter / SVG Colors pages close (before Esc would clear the selection they made).
- A page's Apply that takes seconds runs through `ShellBusy.run` (status "X: working...", busy cursor, one frame, then the
  op; headless runs at once). A new slow op wraps its `apply` the same way.
- **"Processing" pill** (2026-10-18): `ShellBusy.run` also shows `StatusBar.set_busy` ("Processing: X...", the shell wires `ShellBusy.indicator`)
  for the length of the op; a second call while busy says "Still busy: X" instead of vanishing. An op whose cost scales with item count
  uses `ShellBusy.run_sized(..., items)`: under `MIN_ITEMS` (150) it runs inline with no pill. A caller with no message channel passes
  `Signal()`. The UI cannot animate inside a synchronous op -- the pill is the one frame drawn before the freeze.
  Wrapped: Copy as Grid, Update Grid Asset, Paste SVG / Paste as Grid, Mirror (sized), plus the original Fit / Simplify / Subtract / target ops / Layer Outline.

## Not built (candidates)

A vertical resize grip on the dock's top edge (`DockResizeHandle` would take an axis and a
`UI_DOCK_HEIGHT_PREFIX` key), a collapse-to-title chevron, a compact one-line Mode strip. Also noted, not part of
this change: the left ToolBar is ~1200 px tall with no scroll, so on a screen under ~1280 px the bottom of the
window (status bar, and now the dock) is already below the fold.

## Standing decision (CLAUDE.md "The Context dock")

Every contextual panel lives in the bottom dock -- never floating over the art, never hand-anchored. Operation
pages (fixed height, one at a time) sit over options strips (tool-scoped, several at once); the dock is pure
layout and follows each panel's own `visible`; the shell stays the only coordinator and `_close_op_pages` the
only exclusivity. A new contextual panel extends `ContextPage` or `ContextStrip` and is adopted with
`add_page` / `add_strip`.
