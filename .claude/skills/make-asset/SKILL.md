---
name: make-asset
description: Turn a reference image into game-ready assets in this project's house style. Composes flat, outlined, limbless top-down creature art from a shape vocabulary, renders each candidate headlessly at game scale, self-critiques, and writes the candidates into the asset library as drafts. Use when the user shares a reference image and asks for an asset, a creature, a character or a sprite from it, or invokes /make-asset.
---

# Make an asset from a reference image

Usage: `/make-asset <family>` with a reference image in the conversation (pasted, or a file path).

Read `.claude/docs/ASSET_STYLE_GUIDE.md` **first, every run** — it holds the style contract, the
shape vocabulary, the proportion targets and the `## Learned rules` accumulated from past critique.
`.claude/docs/ASSET_GENERATION.md` has the pipeline's design and the tool's full argument list.

## Procedure

1. **Read the style guide.** Including every learned rule. They override the base vocabulary.
2. **Look at the reference.** Extract the *subject*: palette (name the hex values), distinguishing
   features, proportions. The reference is never traced and never supplies the rendering style.
3. **Check the target size.** `tools\asset_gen.ps1 list ""` — match the cell footprint of an
   existing asset in the same category rather than guessing.
4. **State the plan in one short block** before drawing: the palette slots you resolved, the target
   proportions, and which variation axis each of the N candidates explores. Default N = 4.
5. **Write N SVGs** to `_gen/<family>_<a..d>.svg`, composed from the shape vocabulary. Give every
   meaningful shape an `id` — it becomes the node name and is what `--tint` matches.
6. **Render each**: `tools\asset_gen.ps1 render _gen/<family>_a.svg _gen/<family>_a.png --px-per-cell 32`.
   Add a second render at `--px-per-cell 160` for any candidate whose curve quality is in doubt.
7. **Look at every PNG** and run the style guide's self-check list against it. Revise and re-render
   what fails — at most two rounds, then show what you have.
8. **Import all N**: `tools\asset_gen.ps1 import _gen/<family>_a.svg drafts/<family>/a`. Add
   `--tint <ids>` for the skin/fur nodes if the family will need color variants. Drafts deliberately
   carry no render category or facing. An SVG asset's store key ends with a hidden `_svg`: the import
   stores `drafts/<family>/a_svg` and prints it — use that literal key from here on.
9. **Report**: the store keys (`drafts/<family>/a_svg`…), the PNG paths, one line per candidate saying
   which axis it explored and what you think is weakest about it. Tell the user to reopen the store in
   the editor if it was already open.

## On the user's critique

- Apply it to the chosen candidate and re-render so they can see the result.
- **Generalize the lesson and append it** to `## Learned rules` in the style guide: numbered, dated,
  with the feedback that produced it in parentheses. A rule must be checkable — "head ≥ 55% of total
  height", not "make the head bigger". Skip the append when the feedback is specific to this one
  subject and would not apply to the next asset.
- Never edit this file from feedback. Procedure is stable; taste lives in the style guide.
- When the user approves one:
  `tools\asset_gen.ps1 promote drafts/<family>/b_svg creatures/<family>_s --category creature --facing s`
  (stored as `creatures/<family>_s_svg`; the asset's name — what the game sees — stays `<family>_s`)
  then `tools\asset_gen.ps1 delete` the rejected drafts (`drafts/<family>/a_svg`…).

## Rules

- **One facing per run** (south). Do not invent n/e/w — there is nothing to check them against.
- **Close the editor, or reopen the store in it, around a run.** The app rewrites
  `library.svgartdb` wholesale on save and will clobber the drafts otherwise.
- Never launch `build\svg-editor.exe` for a visual check. The rendered PNG is the check — that is
  what `asset_gen render` exists for.
- `_gen/` is git-ignored scratch. Leave the SVGs there; they are the source for the next revision.
