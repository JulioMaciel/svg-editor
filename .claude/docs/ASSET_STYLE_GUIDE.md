# Asset style guide — generated assets

The house style every generated asset must hit, plus the shape vocabulary to build it from and the
rules learned from actual critique. **`/make-asset` reads this file at the start of every run.**

Procedure lives in `.claude/docs/ASSET_GENERATION.md`; this file is only *taste* — what a good asset
looks like. Keeping them apart is deliberate: the procedure is stable, this file grows.

---

## Style contract

> Top-down colony-sim creatures, oversized expressive head, compact limbless torso, no visible arms
> or legs, clean dark outline, flat colors, **richly detailed within the flat-fill vocabulary** —
> layered value planes, segmented masses, visible gear — readable at very small scale, adult visual
> style rather than childish proportions. No raster textures, no gradients.

"Flat" constrains the *technique*, not the amount of detail. A flat-fill asset can and should carry
a lot of it: see R3. The first pass of every family has come out too sparse.

The reference image supplies the **subject** — who or what this is, its palette, its distinguishing
features. It never supplies the rendering style, and it is never traced. A photorealistic, painterly
or highly-detailed reference still comes out as a flat, outlined, limbless silhouette. "Animals" in
the contract is not a restriction to animals: humanoids, monsters and livestock all get the same
treatment.

**"Adult proportions" is the rule most easily broken.** Oversized head does not mean baby. Keep the
jaw and brow definite, the eyes moderate and set low-ish, the neck implied rather than absent, and
the torso wide and squared rather than round and soft.

---

## Hard constraints

Technical, not aesthetic — breaking any of these produces a broken asset, not an ugly one.

- **Flat fills only. Never a gradient.** Beyond being off-style, a gradient silently cancels
  `tint_target` on the SVG side (`features/svg_flatten.gd:235`), so a gradient-filled creature
  exports with no color variants and no warning.
- **Closed subpaths only.** An unclosed path still strokes but contributes no fill polygon.
- **One dark outline.** `stroke` + `stroke-width` on the silhouette-defining shapes, with
  `stroke-linejoin="round"`. Not a separate outline path drawn behind.
- **No `text`, `image`, `use`, `mask`, `filter`, or `pattern` fills.** All are flagged
  `needs_raster` on import and contribute **zero** export geometry — the asset exports as a hole.
  `clip-path` is fine (resolved analytically), but there is no reason to use one here.
- **Paint order is document order.** A shape drawn later covers an earlier one. Ears, horns and
  tails must come *before* the head/torso they attach to only if they should tuck behind it —
  otherwise after. The probe asset got this wrong first: ears drawn before the head were swallowed
  by it down to small bumps.
- **Author in a `viewBox` and let `--px` divide it into cells.** The working recipe is
  `viewBox="0 0 64 64"` with `--px 16` → a 4×4-cell drawing. `ExportBounds` then adds one cell of
  slack on every side, so the exported frame is 6×6 cells. Run `asset_gen list` and match the cell
  footprint of an existing asset in the same category rather than guessing.
- **Give every meaningful shape an `id`.** `SvgImport` uses it as the node name, which is both what
  shows up in the SVG Nodes dock and what `--tint <names>` matches against.

---

## Shape vocabulary

Build from these; do not free-hand path data. Every snippet below is authored against a
`viewBox="0 0 64 64"`, and the numbers are the ones that survived a real bake. Tune the control
points, keep the structure.

```xml
<!-- Torso: wide, squared, limbless. Slight outward flare at the shoulders reads as "adult". -->
<path id="torso" d="M 20 44 C 20 38 44 38 44 44 L 45 56 C 45 59 19 59 19 56 Z"
      fill="{cloth}" stroke="{outline}" stroke-width="2.5" stroke-linejoin="round"/>

<!-- Head: oversized, taller than wide, flat-ish crown, definite jaw. THE load-bearing shape. -->
<path id="head" d="M 32 8 C 46 8 50 20 50 28 C 50 40 42 46 32 46 C 22 46 14 40 14 28 C 14 20 18 8 32 8 Z"
      fill="{skin}" stroke="{outline}" stroke-width="2.5" stroke-linejoin="round"/>

<!-- Ear / horn pair: mirrored about x=32. Draw AFTER the head to sit proud of it. -->
<path id="ear_l" d="M 16 18 C 12 8 22 8 24 16 Z"
      fill="{skin}" stroke="{outline}" stroke-width="2.5" stroke-linejoin="round"/>

<!-- Eye: a filled blob, no stroke, no pupil-in-white. Two flat dark shapes read best when tiny. -->
<path id="eye_l" d="M 24 26 C 27 26 27 32 24 32 C 21 32 21 26 24 26 Z" fill="{outline}"/>

<!-- Sparse shading: ONE unstroked shape, a darker tone of the fill it sits on, hugging one edge. -->
<path id="shade" d="M 32 46 C 42 46 50 40 50 28 C 50 38 44 46 32 46 Z" fill="{skin_dark}"/>
```

Palette slots, pulled from the reference: `{skin}`, `{skin_dark}` (same hue, ~20% darker),
`{cloth}`, `{hair}`, `{outline}` (near-black, tinted toward the subject's dominant hue — pure `#000`
reads cheap).

---

## Proportion targets

Checkable numbers, in fractions of the drawing's own height.

| Measure | Target |
|---|---|
| Head height | 50–60% of total. Below 45% stops reading as the style; above 65% turns childish. |
| Head width | 55–75% of total width — narrower than the shoulders, never wider. |
| Torso height | 30–40% of total, flaring wider than the head at the shoulders. |
| Eye vertical position | 55–65% down the head, never centred (centred reads as an infant). |
| Eye spacing | 0.9–1.2 eye-widths of clear space between the two. |
| Outline width | ~4% of the drawing's width (2.5 on a 64-unit viewBox). Constant across the asset. |
| Distinct fills | 10–15 for a creature or humanoid — see R3. Each material gets 2–3 value steps. |
| Shape count | 40+ paths for a creature or humanoid. Under 25 reads as under-detailed. |

---

## Variation axes

The N candidates must be four different **rendering languages**, not one drawing at four sets of
proportions — see R4. State which language each candidate is speaking. Head:body ratio, palette
temperature and silhouette complexity are *secondary* knobs; varying only those produces four
near-identical assets.

1. **Rounded storybook** — soft curves throughout, warm palette, detail carried by *object count*:
   segmented braids with ties, belt layers, rivets, blush, catchlights, a nose shadow.
2. **Faceted / angular** — every path a straight-edged polygon, no curves at all. Gear-forward:
   stacked armor plates, rivets, a gorget, mail. Cool steel palette. Polygonal eyes.
3. **Painterly value** — thinnest outline, softest forms, detail carried by *value* rather than
   object count: 3+ overlapping shading planes per form (brow plane, temple, cheek, jaw, jaw-deep).
4. **Bold-line graphic** — heaviest outline, deliberately reduced palette, detail carried by carved
   strand/segment marks in a darker tone **of the fill, never in the outline color** (R7).

---

## Self-check list

Run against the **rendered PNG at game scale**, not the SVG source, before showing anything.

1. Is the silhouette readable as the intended subject at 32px per cell, squinting?
2. Do the eyes survive at that size, or have they closed up into one dark smudge?
3. Any limbs, hands or feet visible? There must be none.
4. Is the outline continuous — no gaps where two shapes meet at a shallow angle?
5. Is every fill flat, and are there ≤7 of them?
6. Do the proportions hit the table above?
7. Did any shape vanish? A shape that disappeared was either overpainted by a later one or is a
   `needs_raster` element that exports as nothing.
8. Does the asset sit clear of the frame edge with visible slack on all four sides?

---

## Learned rules

Appended from real critique, newest last. Each rule is numbered, dated, and carries the feedback
that produced it. Delete any rule that stops being true — `git revert` is the undo.

R1. Draw ears, horns and tails **after** the head/torso mass if they should be visible; drawn
    before, the mass overpaints them down to nubs. (2026-09-07 — first probe bake, ears nearly
    disappeared.)

R2. A shading shape needs real value separation from the fill beneath it (~20% darker minimum), or
    it renders as invisible at tile scale. (2026-09-07 — first probe bake, the `shade` path was
    present but unreadable.)

R3. **A creature or humanoid carries 10–15 distinct fills and 40+ paths.** Give every material 2–3
    value steps (skin / skin-shade / skin-highlight, hair / hair-dark / hair-light), and give the
    face real structure: eye socket, sclera, iris, pupil, lid, catchlight, brow, nose shadow,
    nostrils, mouth, lower lip. Check by counting: under 25 paths or under 10 fills means go back.
    (2026-09-07 — "i know i asked for minimalist style, but what you made are too much simple. you
    need to considerable increase the details.")

R4. **The N candidates differ by rendering language, not by proportion.** Rounded vs faceted vs
    painterly-value vs bold-line, per the Variation axes section. Checkable: if two candidates could
    be described by the same sentence with different numbers in it, they are the same candidate.
    (2026-09-07 — "the variations have their style too similar to each other")

R5. A mass built of repeated units — a braid, a fur mantle, a stack of plates — is **one stroked
    silhouette with unstroked darker divider shapes laid inside it**, never a row of separate
    stroked lobes. Separate stroked lobes bake as detached floating objects. (2026-09-07 — the first
    detailed viking pass drew four stroked braid lobes and three stroked fur lobes per side; they
    read as sausages and claws.)

R6. **Interior detail carries no stroke.** Straps, belts, buckles, rivets, mail, folds and shading
    planes are fill-only; only silhouette-defining shapes get the outline. A 4%-of-width stroke on
    both edges of a 5%-of-width strap consumes the strap entirely. (2026-09-07 — the first bake's
    whole torso came out solid black.)

R7. **A black detail shape must never touch a black outline stroke.** Keep carved notches, slashes
    and slots in the interior of a fill, or use a dark tone *of that fill* instead of the outline
    color. Adjacent blacks merge into one unreadable mass. (2026-09-07 — the bold-line candidate at
    stroke 7 lost its hair cap, both eyes and the whole belt to merging.)

R8. **Eyes need internal structure and must be wider than tall.** Socket, sclera, iris, pupil, a
    heavy upper lid and a catchlight — six shapes, not one dark blob. A circular dark blob reads as
    an infant however good the rest of the proportions are. Keep the 0.9–1.2 eye-widths of spacing.
    (2026-09-07 — round dot-eyes made the first detailed pass read as a toddler.)
