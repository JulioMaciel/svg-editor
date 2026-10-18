# Raster trace — Trace Image (a picture becomes a new grid asset)

**Assets column → "+ New" → Trace Image…** (also Ctrl+Alt+V / the file bar's **Paste as Grid** when the clipboard holds an
image and no SVG text) opens the **Trace workspace**: a full-panel surface that covers the whole canvas panel (mode bar,
canvas and Context dock) and stays until the user presses **Accept** (or Cancel / Esc). It shows the picture beside a live
trace, with the knobs in a sidebar; **Accept** stores the traced `SvgTree` as `traced_svg` and its grid conversion as
`traced`, and opens `traced` — exactly the pair Paste as Grid mints for SVG markup (`SVG_ASSETS.md`). It replaces the manual
PNG → vectorizer.ai → SVG → Paste as Grid chain for **flat cartoon art**; it is a fast offline drafting path, not a
vectorizer.ai replacement for hero art.

## Where it sits

```
clipboard Image
  -> RasterQuantize.prepare / run     features/raster_quantize.gd   palette + per-pixel labels
  -> RasterContour.trace_levels       features/raster_contour.gd    pixel-lattice rings, one level per paint rank
  -> RasterRingFit.fit                features/raster_ring_fit.gd   ring -> smooth closed SvgSubpath (BezierFit)
  -> RasterTrace.plan                 features/raster_trace.gd      one SvgTree, one EVENODD PATH per colour
  -> SvgGridPipeline.run              (UNCHANGED, faithful)         the grid twin
```

The first four steps are PURE (`RefCounted`, no node, no autoload) and run on a `WorkerThreadPool` task
(`TraceImageController.run_job`). **Tracing is lossy, so it runs BEFORE `SvgGridPipeline` and its tree is stored as the
`_svg` source; it is never a step inside the pipeline** (the pipeline stays faithful — `SVG_ASSETS.md`).

## The algorithm

1. **Quantize** (`RasterQuantize`). Long side capped at the working size (256 / 384 / 512, default 384; Lanczos). An image
   whose alpha is everywhere zero is treated as opaque (a PNG some tools save with dead alpha). The palette comes from
   **interior pixels only** — a pixel whose 4 neighbours are within `FLAT_TOL` (12, L1 in 0..255) — bucketed to 5 bits per
   channel, so anti-aliased blends never become palette entries. Weighted deterministic k-means (≤ 12 iterations, farthest-point
   init), close centres merged (`MERGE_DIST`). EVERY pixel then takes its nearest centre. Alpha under 128 = transparent
   (label -1). **Drop background**: the label covering ≥ 35 % of the border becomes -1 (pieces of it inside the art stay).
   Finally one pass merges 4-connected components that are tiny (`min_area`) or thin (2·area/perimeter < 1.25) into the
   neighbour they share the longest border with — the anti-aliasing slivers.
2. **Stack** (`RasterTrace._paint_order`). Colours are ranked by pixel area, LARGEST FIRST = rank 0 = the bottom layer
   (the body sits under the details, an outline-coloured silhouette under the fill). Layer L's mask is every pixel with rank ≥ L:
   its own colour PLUS everything painted above it. So the picture is pixel-exact when stacked and **there are no cracks by
   construction** — a visible seam is traced once, by the upper layer, and the lower one extends underneath it. Subtract Z
   (`SUBTRACT.md`) trims the hidden overdraw afterwards if it is unwanted.
3. **Contour** (`RasterContour.trace_levels`). Boundary walking on the pixel-CORNER lattice, inside on the left (y down).
   A "hug" rule at a checkerboard corner keeps diagonal neighbours apart (LA outside → turn left; RA inside → turn right;
   else straight). Directed-edge keys `vertex*4 + dir`. Outer rings have negative shoelace area; holes the opposite sign —
   the PATH is EVENODD, so a hole is just another subpath and the grid conversion makes it a hole ring of the face (`HOLES.md`).
4. **Ring fit** (`RasterRingFit.fit`). A pixel boundary is a staircase and `BezierFit` pins every 90° anchor as a corner, so a
   raw fit returns the staircase. The ring is split at its REAL corners (a turn between two straight runs of ≥ `CORNER_RUN` = 4 px),
   each piece is [1 2 1]/4 low-passed with its ends fixed (`2 + round(smooth*3)` passes), Douglas-Peucker decimated
   (`DECIMATE_SHARE` 0.2 of the tolerance — the fit is ~25× cheaper on what survives), then `BezierFit.fit_subpath` at
   tolerance `max(smooth, 0.2)` px. A ring with no real corner (a circle) is filtered cyclically and fitted closed.
5. **Emit**. ONE root GROUP `Traced`, one PATH per colour layer named `c%02d_<hex>`, fill = the palette colour. Coordinates
   are working px × `prep.scale / px_per_cell` = grid cells at the ORIGINAL image's size.

## Knobs (TraceWorkspace sidebar; app-only, sticky in Settings — `SettingsKeys.UI_TRACE_*`)

| Knob | Range / default | Effect |
|---|---|---|
| Preset | Simple / Balanced / Detailed | sets Colours + Smoothness + Speck size at once (6 · 1.25 · 12 / 12 · 0.75 · 6 / 20 · 0.5 · 3); reads as pressed while the three sliders sit on it |
| Colours | 2–24 / 12 | k of the palette = how many stacked shapes |
| Smoothness | 0.25–2.0 px / 0.75 | fit tolerance AND filter strength; higher = rounder |
| Speck size | 1–40 px² / 6 | components under it (or thinner than ~1 px) merge away |
| Remove background | on | the border-flood colour becomes transparent |
| Working size | 256 / 384 / 512 / 384 | longest side the image is traced at; bigger = finer detail, slower |

Moving a knob marks the shown result stale and re-traces; **Accept stays disabled while a job runs, with no image, or when
the trace was refused** (`TraceImageController.is_busy`). A knob stores no undo step (app-only state); creating the pair is
not an undo step either (a new asset, like Paste as Grid — a bad trace goes to the Recycle Bin). **Reset** returns to Balanced.

## The workspace

`TraceWorkspace` (`ui/trace_workspace.gd`) is a plain `Control` (min size 0, so a wide bar can never widen the window) holding
a full-rect panel: a TOP bar (title, source info, Paste, Open…, the four view modes, Fit, 1:1, zoom %), a SIDEBAR
(presets, sliders each with a help line, Remove background, Working size, Reset, and the **Result** section: summary, palette
swatches, warning, refusal reason), the STAGE (`TraceView`, or the empty-state box) and a BOTTOM bar (key hints, Cancel,
**Accept** in the accent style). `TraceImageController.attach_ui(host)` adds it LAST under the shell's `_canvas_panel`, a
`MarginContainer` that stacks its children: that is what makes it cover the canvas column without ever growing the window
(a hidden child adds nothing to a container's minimum size).

`TraceView` (`ui/trace_view.gd`) is the stage. Four layouts — **Side by side** (1), **Slider** (2, a draggable divider: original
left, trace right), **Original** (3), **Traced** (4) — share ONE zoom / pan (wheel zooms about the cursor, drag or middle-drag
pans, double-click fits, magnify/pan gestures work), so a detail lines up in both. Fit leaves a 6 % margin; the source switches
to nearest-neighbour filtering at ≥ 2× so pixels stay crisp. The traced art is drawn by `ThumbnailPainter.draw_art` and is
**aligned to the source by mapping `FlatArt.bounds()` to `report["content"]`** (the opaque extent in source px, from the layer-0
rings × `prep.scale`), because the grid conversion rescales and re-centres the art. A "tracing…" overlay shows while a job runs.

`TraceImageController` (`main/controllers/`, `SHELL_CONTROLLERS.md`) owns the workspace, the image and ONE worker job at a
time, polled in `_process` (the pattern of `ui/recycle_bin_preview.gd`). A job = quantize → plan → `SvgGridPipeline.run` →
`FlatArt.from_doc`; the preview is that `FlatArt`, the cheap stand-in the Layers thumbnails use — **not**
`AssetPreviewRenderer` (5–8 s per render, far too slow for a knob drag). So the preview is the GRID twin: what it shows is
what Accept opens. `RasterQuantize.Prepared` (the slow, knob-free part, ~120 ms) is cached per working size for the life of
the open image; a job of an earlier image never feeds that cache (`_image_gen`).

Results carry the stamp (`_stamp`) of the knobs they were made for; a landed result with an older stamp is dropped and the
next job starts at once. Closing bumps the stamp, so a late result is ignored; the task is joined on `_exit_tree`.

**Image sources**: the clipboard (`Ctrl+V` inside the workspace, the Paste button, or implicitly when it is opened from New /
Ctrl+Alt+V), **Open…** (a `FileDialog`, png / jpg / webp / bmp / tga, last folder in `EDITOR_LAST_IMAGE_DIR`) and **dropping an
image file on the window** (`files_dropped`, connected only while open). A new image replaces the current one; a refused
file says why on the status line. With no image the stage shows an empty-state box with Paste / Open….

**Ownership / keys**: the workspace is NOT an op page — `_close_op_pages` never closes it (it survives asset switches, so a
refinement is never lost to an accidental click on the Assets column); opening it closes the dock's op pages and the target
pick (`opening` → `_on_trace_opening`). While open it owns the keyboard: `EditorShell._unhandled_key_input` forwards every
key to `TraceImageController.handle_key` and swallows it (so no global shortcut — undo, delete, the canvas Ctrl+V reference
paste — can touch the document behind it). Keys: **Esc** cancel, **Enter** accept, **Ctrl/Cmd+V** paste, **F** fit, **1–4**
view mode. Nothing is minted before Accept.

## Performance (384 px flat art, GDScript)

`prepare` ≈ 120 ms; plan ≈ 0.5–0.9 s (ring fit ≈ 450 ms, contour ≈ 55 ms, merge ≈ 58 ms); the grid conversion 160–700 ms.
`_gen/viking_a.png` at 8 / 12 / 16 colours → 8 / 12 / 16 shapes, 231 / 335 / 698 grid faces, 0 orphans.

## Quality vs. vectorizer.ai (expect these)

- Curves are slightly less perfect; small sharp corners (under a few px) come out rounded.
- Detail under ~2 working px is lost or merged. Raise the working size or lower Min detail to keep more.
- A drawn dark outline becomes a dark silhouette SHAPE under the fills, not the Outline property (`OUTLINE.md`).
- Strengths: the result is already in the house style (10–15 flat fills); grid Simplify / Filter / Fit clean it afterwards.

## What was deliberately NOT built

- **Cutouts mode** (every enclosed region a hole in its parent). Dropped: the stacked cumulative-mask design is simpler,
  crack-free and pixel-exact; Subtract Z gets the same result when wanted.
- **The planar-partition design** (one fit per shared boundary chain). Dropped for the same reason.
- **The vectorizer.ai API client.** Offline and free was the requirement.
- A **landing into the open asset** (like Paste SVG's Ctrl+Shift+V). New asset only.
- Tracing inside `SvgGridPipeline`, or ANY raster step in `/make-asset` (`ASSET_GENERATION.md`: its "no raster auto-tracing"
  is about the generator, which composes from the shape vocabulary; this page is a separate, user-driven feature).

## A BezierFit fix this feature needed

`BezierFit._generate_bezier` could return a runaway handle (a rounded bar end gave a 16-cell handle on a 5-cell chord, up
to 151× in the wild) when the least-squares system was near-singular; it inflated `SvgToGrid.world_bounds` and so changed the
conversion scale (1.0 instead of 4.0). `MAX_HANDLE_RATIO` (2.0 × the chord) now falls back to the chord/3 handles; regression
test `bezier_fit_test.gd test_a_rounded_bar_end_never_produces_a_runaway_handle`. Shared module: every `BezierFit` user
(Subtract's refit, Layer Outline, the SVG import fit) gets the cap.

## Logging (`SESSION_LOG.md` "Toolbar coverage")

`[trace] open px/cell=N`, `[trace] image WxH from <clipboard|file name|drop>`, `[trace] plan colors=.. shapes=.. rings=..
anchors=.. faces=.. ms=..`, `[trace] refused <why>` (also on the status line), `[trace] apply colors=.. shapes=.. rings=..
anchors=.. faces=..`, `[trace] cancel`, `[trace] paste: no image on the clipboard`, `[trace] paste: clipboard image
unreadable`, `[trace] file refused (not an image): <name>`, `[trace] file FAILED to load: <name>`; verbose `[trace] params
colors=.. smooth=.. min=.. bg=.. side=..`. The apply is followed by the usual `[svg] pasted N node(s) as grid source
traced_svg` and `[svg2grid] …`.

## Tests

`tests/unit/raster_trace_test.gd` (quantize, contour, ring fit, plan, the grid round trip, a window becoming a hole, IoU
coverage), `tests/unit/trace_image_controller_test.gd` (job, `content` rect, image sources, stale results, knobs,
persistence, accept / cancel, keys), `tests/unit/trace_view_test.gd` (zoom about the cursor, shared pan, the four layouts,
the divider), `tests/unit/trace_workspace_test.gd` (presets, knobs, readout, empty state), `editor_shell_test.gd` (the New
entry, the canvas-panel cover, dock pages closing, key swallowing, surviving a document switch, the `traced` pair, Esc).
Tests build synthetic `Image`s — nothing reads the OS clipboard (the headless runner has none; `ShellSvgImport.land_as_grid` and
`TraceImageController.open_image` are the seams).

## Standing decision

- **Raster tracing is lossy and runs BEFORE `SvgGridPipeline`**; its `SvgTree` is stored as the `<base>_svg` source (base
  `traced`), the grid conversion beside it. Never put tracing inside the pipeline, never trace in `/make-asset`.
- **Stacked, pixel-exact layering** (largest colour area = bottom rank, layer L = pixels of rank ≥ L): no cracks by
  construction, no Cutouts mode. Holes appear only where the art has a real transparent window.
- **One pure job drives preview AND Accept** (`TraceImageController.run_job`): the preview is the grid twin's `FlatArt`.
  Accept waits for a current, non-refused result.
- **The Trace workspace covers the whole canvas panel until Accept / Cancel** (user request, 2026-10-11): it is a child of
  `_canvas_panel`, not a Context-dock page — never move it back to the dock, never let `_close_op_pages` close it, and keep it
  the sole owner of the keyboard while open.
- **New asset only**, from "+ New" → Trace Image… or Ctrl+Alt+V with an image on the clipboard and no SVG text. Drawable SVG
  text keeps the existing path.
- Tracing runs off the main thread; its modules touch no node and no autoload (keep it so).
