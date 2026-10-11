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
