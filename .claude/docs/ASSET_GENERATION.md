# Asset generation from a reference image

Turning a shared reference image into a game-ready asset, with a feedback loop that gets better over
time. Entry point: **`/make-asset <family>`** with a reference image in the conversation.

Two files split the job, and keeping them apart is the point:

- **`.claude/docs/ASSET_STYLE_GUIDE.md`** — *taste*. The style contract, the shape vocabulary, the
  proportion targets, and a growing `## Learned rules` section. This is the file that changes.
- **This file** — *procedure*. How a run works and what the tooling does. Stable.

The skill (`.claude/skills/make-asset/SKILL.md`) is a thin wrapper that reads both.

---

## Why this shape

Three things decide whether this works at all.

**An LLM cannot trace a photo into good bezier paths, and does not need to.** The house style is a
small vocabulary of flat, outlined blobs. The reference supplies subject, palette and proportion
cues; the agent *composes* primitives from the style guide. Free-hand path data from an image comes
out mushy every time — that is what the vocabulary exists to prevent.

**The agent must see its own output.** `AssetPreviewRenderer` reproduces the real export bake for a
single asset and composites it through `SdfComposite`, so a run can render a candidate to PNG and
look at it before spending the user's attention. This is what makes "readable at very small scale"
an actual check rather than an assertion, and it is why CLAUDE.md's ban on launching the EXE costs
nothing here.

**Learned taste belongs in data, not in the agent's own definition.** Critique appends numbered
rules to the style guide, which is version-controlled and hand-editable. The skill never rewrites
itself: a self-editing procedure file tangles taste with mechanics and drifts, and a bad lesson
cannot be reverted cleanly.

---

## The pipeline

```
reference image (in conversation)
      │
      ▼  compose from the style guide's shape vocabulary
   _gen/<family>_<x>.svg
      │
      ▼  asset_gen render          (no store write — the fast iterate loop)
   _gen/<family>_<x>.png ────► the agent LOOKS at it, self-critiques, revises
      │
      ▼  asset_gen import          (all N candidates)
   library.svgartdb: drafts/<family>/{a,b,c,d}_svg
      │
      ▼  user picks one, critiques
      ├──► fix + re-render
      └──► append the generalized lesson to ASSET_STYLE_GUIDE.md ## Learned rules
      │
      ▼  asset_gen promote
   library.svgartdb: creatures/<family>_s_svg   (category + facing + variants stamped here; name = <family>_s)
```

### Draft → promote, and why drafts carry no category

A draft is written with `render_category = ""` and no facing. Only `promote` stamps the game
metadata. This is not tidiness: `AssetClassNaming.creature_family_from_name` derives the codegen
family from the document *name*, so four categorized drafts named `viking_a…d` would emit four junk
creature families into the generated `DynamicAssets`. An uncategorized asset is silently skipped by
codegen (`atlas_export_coordinator.gd`), so drafts are inert until chosen.

### One facing per run

A reference image is one view. A run produces the south-facing asset only. The other three facings
are their own later runs derived from an approved `_s` — an agent inventing n/e/w has nothing to
check them against, and would produce three rejects per run.

---

## The tool

`tools/asset_gen.gd` + `.tscn`, wrapped by `tools/asset_gen.ps1`. A scene rather than `--script`,
matching `tests/run_tests.ps1` — `--script` does not load the project's autoloads.

| Command | Purpose |
|---|---|
| `render <svg> <out.png> [--px N] [--px-per-cell N] [--bg #rrggbb]` | File → picture, no store write. The iterate loop. |
| `import <svg> <key> [--px N] [--tint a,b] [--name X]` | SVG → SVG-kind `AssetDocument` → store, under `<key>_svg` (see "The hidden `_svg` key" below). Prints every import warning, the final key and the resulting export frame. |
| `preview <key> <out.png> [--px-per-cell N] [--bg #rrggbb]` | Render an asset already in the store — grid assets included. |
| `promote <src> <dst> [--category C] [--facing F] [--variants N] [--name X]` | Copy a draft to its real home and stamp game metadata. Validates category and facing against `AssetClassNaming`. An SVG draft lands under `<dst>_svg`. |
| `delete <key> [<key> ...]` | Reject cleanup. Permanent -- skips the editor's Recycle Bin (`RECYCLE_BIN.md`). |
| `list [prefix]` | Every asset with kind, category, facing and export frame — use it to match an existing asset's cell footprint. |
| `build <spec.json> <key> [--replace 1] [--preview out.png] [--px-per-cell N] [--bg #rrggbb]` | Grid asset from a piece spec (`PieceBuilder`, below). Refuses to overwrite a non-empty asset without `--replace 1`. |

`--px-per-cell` is the **output** scale (pixels per grid cell), independent of the bake density; it
never changes the geometry, only how large the picture is. 32 is roughly game scale, 128–256 is for
inspecting curve quality.

**The hidden `_svg` key.** An SVG-kind asset's store key ends with `_svg` (`SvgAssetKey`,
`SVG_ASSETS.md` "The hidden `_svg` suffix"); the editor's Assets panel shows it without, and its
`AssetDocument.name` — what Atlas Export and the game see — never carries it. `import` and `promote`
(an SVG draft) append it to the key they are given unless it is already there, default `doc.name` to
the shown name, and print the final key (`drafts/viking/a_svg`, `creatures/viking_s_svg` with name
`viking_s`, so the codegen family still derives from the `_s` facing suffix). Every other command
(`preview`, `delete`, `list`, `to-grid`, `promote`'s source) takes the literal key. `to-grid` names its
two PNGs after the shown name (`<name>_svg.png`, `<name>_grid.png`).

`--tint <names>` sets `SvgNode.tint_target` on nodes matched by name (which `SvgImport` takes from
each element's `id`), opting them into baked creature color variants. It warns on a name that
matched nothing, and refuses a node carrying a gradient — a gradient silently cancels tinting
downstream (`features/svg_flatten.gd:235`), which would otherwise fail invisibly.

### Rendering

`AssetPreviewRenderer.render(doc, px_per_cell, bg)` runs the real bake: `ExportBounds.compute` →
`AtlasBoundarySampler.build` → `PolygonSdf.bake` + `bake_color` → `SdfComposite.compose`. It only
touches the two seam calls both asset kinds answer identically, so it renders a grid asset as
happily as an SVG one.

`SdfComposite` holds the CPU mirror of the shipped crisp-edge shader, shared with
`tools/sim_game_shader.gd` (which used to carry its own copy). That math is hand-synced against
`GamePreviewRenderer._ATLAS_COMMON_SRC` — **keep it to one copy**.

---

## Grid piece assets (`PieceBuilder`)

A hand-authored route to a **grid** asset: no reference pipeline, no SVG intermediate, no draft. The spec
is the editable source of a character and of its variants. `features/piece_builder.gd` is pure (it fills an
`AssetDocument`); `tools/asset_gen.gd build` stores it. Tests: `tests/unit/piece_builder_test.gd`.

**Spec** (JSON; every coordinate in reference pixels):
- `frame` `{origin: [x, y], scale: N}`: cell = (px − origin) / scale, default scale 16. Pick `origin.x` so the symmetry axis lands on x = 0.
- `palette` `{slot: "#rrggbb"}`: a fill or outline written `"@slot"` resolves through it. A bad colour warns and draws magenta.
- `layers`, bottom → top: `{name, parent?, pair?, shapes}`. A parent is listed before its children; one level of nesting. `pair: true` makes the layer the LEFT half of a symmetric piece: a component master plus a live instance flipped about x = 0 (same name, side `right`). Author only the left half; a master reaching past x = 0 warns.
- shape `{name, d, fill, outline?: {px, color?}}`: `d` is SVG path data. The first subpath is the outer ring; each further closed subpath is a hole. `outline.px` becomes cells (`px / scale`), CENTER align, ROUND join, colour `@outline` by default. An outline is a face property, never a separate face.

**What the build does to the geometry.** Corners snap to the 0.1 grid. Each curved side becomes a CUBIC edge whose handles are exact offsets from the snapped endpoints. A side the snap collapses is dropped. A two-corner lens is padded to three corners, as `SvgGridPipeline` does. A bad piece (no path data, under 3 corners, unknown slot) is skipped and reported; the rest still builds.

**Command**: `tools\asset_gen.ps1 build <spec.json> <key> [--replace 1] [--preview out.png] [--px-per-cell N] [--bg #rrggbb]`
- Keeps an existing key's `px_per_cell`.
- Refuses to overwrite an asset that already has shapes unless `--replace 1`, so an editor edit since the last build never vanishes silently.
- Prints each warning, then the layer / shape / vertex counts and the export frame. The same spec gives an identical document (tested).
- Writes the store: close the editor or reopen the store first (Gotchas).

**Haiku piece map.** Spec `_gen/haiku_portrait.json` (git-ignored, so it is the local source of truth); store entry `haiku`: 30 layers, 83 shapes, export frame 52 × 90. `[pair]` = component master + mirror.

| Layer | Shapes |
|---|---|
| `outfit` (group) | |
| `tunic` | tunic, tunic_shade, undershirt |
| `neck` | neck, neck_shade, chest |
| `sleeve` [pair] | sleeve, sleeve_shade, sleeve_band |
| `belt` | belt, belt_dark, buckle |
| `belt_cords` | belt_cord_a/b, tassel_a/b |
| `herb` | herb_stem, herb_leaf_a–d |
| `cape` [pair] | cape, cape_fold, cape_hi |
| `cape_tie` | knot |
| `cape_cord` [pair] | cape_cord, cape_cord_tassel |
| `necklace` | necklace_cord, necklace_ring (holed) |
| `rune_pendant` | chain, tag, stone_shade, rune_bar, rune_cross |
| `head` (group) | |
| `hood` | hood_shell, hood_rim, hood_fold |
| `hair_back` | hair_back |
| `hair_side` [pair] | hair_side (scalloped, outlined), hair_side_hi, hair_div_0–7 (unstroked dividers) |
| `ear` [pair] | ear, ear_inner |
| `face` | face (outlined), face_shade |
| `eye` [pair] | eye, eye_lid |
| `brow` [pair] | brow |
| `nose` | nose |
| `mouth` | mouth, mouth_lower |
| `fringe` | fringe, fringe_hi |

**Making a variant.**
- *Restyle or reshape a piece*: edit its `fill`, a palette slot or its `d` in the spec, then rebuild with `--replace 1`. That regenerates the whole asset, so hand edits made in the editor since the last build are lost. The guard exists for this.
- *A second character*: build a spec to a new key (`haiku_b`). `--replace` is not needed for a new key.
- *Move one piece to another asset*: `ClipboardOps.copy_layer` / `paste_layer` carry a layer's shapes as a doc-independent blob. The blob has no layer nesting and no component link, so the pasted layer is plain geometry: re-parent it and re-pair it by hand in the editor.
- A built asset has `render_category` and facing left empty (draft state), as with SVG drafts. The editor sets them.

## Gotchas

**Close the editor, or reopen the store in it, around a run.** The app holds the whole store in
memory and rewrites `library.svgartdb` wholesale on save, so an editor save after a tool write
silently clobbers the drafts. There is no locking.

**A store write float-ifies the whole file.** `AssetStoreIO.open` parses through `JSON`, which turns
every integer into a float, and `save` writes them back as `1.0` rather than `1`. This is
pre-existing app behavior, not the tool's — the committed store already contains a mix — but it
means the first write after a long gap produces a large, meaningless diff in `library.svgartdb`. It
is idempotent: once float-ified, later writes are quiet.

**An empty argument cannot reach the tool through the `.ps1`.** `Start-Process -ArgumentList`
rejects an array containing an empty string, so the wrapper drops empty arguments. Every command
treats a missing and an empty argument identically, so nothing is lost.

---

## Explicitly out of scope

- **SVG → grid conversion.** Generated assets are SVG-kind, so they are edited with the three SVG
  tools, not the grid ones — no Border, Mirror Shape, Curve panel or vertex colors. Converting an
  approved asset into grid topology is a real feature and its own plan (already listed as a known
  gap in `SVG_ASSETS.md`).
- **The n/e/w facings**, per above.
- **Raster auto-tracing** of the reference. Composition from the shape vocabulary is the approach. (The user-facing Trace Image page, a pasted PNG traced into a grid asset, is a separate feature: `RASTER_TRACE.md`.)
- **In-app UI.** This is headless tooling plus two docs and a skill; nothing in the editor changed.

## Standing decision (moved from CLAUDE.md, 2026-09-26)

The full text CLAUDE.md carried before it was condensed; CLAUDE.md now keeps a one-to-three-line
invariant pointing here.

**Generated assets land as uncategorized SVG drafts; only promotion stamps game metadata.**
`/make-asset` composes an asset from a reference image (see `.claude/docs/ASSET_GENERATION.md`) and
writes every candidate into `library.svgartdb` under `drafts/<family>/` with `render_category = ""`
and no facing. The category/facing/variant fields are set only by `asset_gen promote`, once the user
has picked one. Not tidiness: `AssetClassNaming.creature_family_from_name` derives the codegen family
from the document NAME, so four categorized drafts named `viking_a…d` would emit four junk creature
families into the generated `DynamicAssets`; an uncategorized asset is silently skipped by codegen,
which makes a draft inert until chosen. Two more rules hold the loop together. (1) **Taste lives in
`ASSET_STYLE_GUIDE.md`, procedure in the skill** — user critique appends numbered, dated, *checkable*
rules to that doc's `## Learned rules`, and the skill file itself is never rewritten from feedback; a
self-editing procedure tangles the two and cannot be reverted cleanly. (2) **The agent looks at a
rendered PNG, never at the EXE** — `AssetPreviewRenderer` makes "readable at very small scale" an
actual check, which is what lets the no-launch rule above cost nothing.
