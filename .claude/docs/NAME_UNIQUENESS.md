# Full-path name uniqueness

No two shape elements on an asset may resolve to the same **full path** — the layer chain down to
the element's own name (e.g. `Body/Arm/Left`). On a collision, the LATER element gets an
auto-appended suffix: `_2`, `_3`, ... (the bare name always wins first; suffixing starts at `2`,
never `1`; no zero-padding — `_002` would just be unnecessary width for what's almost always a
single digit).

## Why full-path uniqueness was never actually broken by default

Layer nesting is capped at exactly one level (`LayerStore.add_sub_layer` refuses to nest a
sub-layer under another sub-layer), so a path is at most `[layer] / [sub-layer] / [shape]`. Two
"fallback" (never explicitly named) elements were already guaranteed unique at every level, purely
by how their display text is derived:

- An unnamed layer falls back to `"Layer %d" % (id + 1)` — the globally unique layer id
  (`LayerStore.add`/`add_sub_layer`).
- An unnamed shape falls back to `"Shape %d"`, a **per-layer positional index**
  (`ui/layers_panel.gd`'s `_add_shape_rows`).

So a real collision only ever comes from two elements sharing the same **explicit, non-empty
name** — that's the one thing this feature enforces. Two exceptions to "explicit name only" exist
and are covered below: layer side tags, and the parent-name pattern. (Grid Holes, and their literal
`"hole"` fallback carve-out, were removed at FORMAT_VERSION 55.)

## The shared algorithm

`TopologyOps.unique_child_name(taken: PackedStringArray, base_name: String) -> String` is the one
suffix primitive: returns `base_name` if free, else the first free `base_name_N` (starting at
`N=2`, filling a gap rather than always jumping past the highest existing suffix — if `_2` is
taken but `_3` is free, the next collision lands on `_3`).

Two sibling-group wrappers around it, one per element kind, each scoped to the group that
determines the FULL PATH (not the whole document — see "Scope" below), and each only ever renaming
the ONE element being created/renamed, never a pre-existing untouched sibling:

- **`TopologyOps.dedupe_layer_sibling_name(doc, parent_id, exclude_layer_id, candidate_name, side, side_v, side_r)`**
  — sibling set = `doc.layers.children_of(parent_id)` for a sub-layer, or every top-level layer
  (`parent_id == -1`) for a root layer. Only non-empty sibling names participate, AND only a
  sibling carrying the exact same `(side, side_v, side_r)` tag tuple counts as a real collision —
  see "The layer side-tag carve-out" below.
- **`TopologyOps.dedupe_shape_sibling_name(doc, layer_id, exclude_seed_id, candidate_name)`** —
  sibling set = `doc.faces.ids_in_layer(layer_id)`, excluding Border faces (capped at 1 per shape,
  never ambiguous), compound parts (no row of their own), and any face where
  `TopologyOps.shape_uses_parent_name(doc, f)` is true — see "The parent-name-pattern carve-out".
  Only non-empty sibling `.name` values participate.

## Displaying a full path

`ElementPaths` (`features/element_paths.gd`) renders the path text: `layer_path` for the layer chain,
`shape_path` / `line_path` down to the element, side tags as a `[top-left]` suffix. Its
`shape_display_name` is the one shape-row naming rule (Border → "border", parent-name pattern →
layer name, else name, else "Shape N"); `LayersPanel._make_shape_row` calls it, so the panel and the
"Log to Clipboard" report (SESSION_LOG.md) cannot drift.

## Scope: per asset document, not the whole library

Uniqueness is enforced per document, matching the standing decision that a document is the unit of
identity everywhere else in this codebase (undo, export, the atlas cache). Two different assets can
reuse the same full path independently.

## The parent-name-pattern carve-out

Per the "Parent-name pattern" standing decision in CLAUDE.md, 2+ shapes using
`FaceData.use_parent_name` (or a layer's `force_children_names`) are **meant** to show identical
text — the owning layer's own name — distinguished only by a side badge next to the name, never by
the text itself. `TopologyOps.parent_name_conflict` / `layer_force_children_names_conflicts`
already guard THAT tuple (rejecting a change that would make two such siblings carry the identical
`(side, side_v, side_r)` tuple). `dedupe_shape_sibling_name` therefore excludes any
`shape_uses_parent_name` shape from its comparison set entirely — this feature must never fight
that existing, intentional mechanism.

## The layer side-tag carve-out

Layers get the same badge-based pairing (`ui/layers_panel.gd`'s `_Row` also calls
`_draw_side_badge`), used by the "Directional duplicate naming" standing decision — duplicating a
layer tagged `left` produces a sibling tagged `right` with the SAME name text (e.g. `"eye"`(left) /
`"eye"`(right)), intentionally. Unlike shapes, layers had **no existing tag-tuple collision guard
at all** before this feature. `dedupe_layer_sibling_name` closes that gap directly: two siblings
only collide when their name AND their full `(side, side_v, side_r)` tuple both match — most
commonly two UNTAGGED siblings sharing a name, or two siblings tagged identically. This is exactly
the shape the original suspected bug had: the shipped `human` asset has two `"ear"`, two `"eye"`,
and two `"eyebrown"` sub-layer pairs. Running the migration (below) against it confirmed all three
pairs are already correctly tagged left/right — the intentional pattern, not the bug — so it
renamed nothing there; a genuinely untagged duplicate pair would be renamed. A tagged pair with
different tags is left alone.


## Where this is wired in (ongoing enforcement)

- **Layer rename** (`editor_shell._on_layer_rename`) and **shape rename**
  (`editor_shell._on_shape_rename_requested`, which skips a Border by
  `border_of`) run the proposed name through the matching wrapper before writing.
- **`TopologyOps.duplicate_layer`** runs its computed `new_name` (either the directional-opposite
  swap, or the plain `"<name> copy"` fallback) through `dedupe_layer_sibling_name` before creating
  the new layer — fixes "duplicate a plain layer twice" (`"Body copy"` → `"Body copy_2"`).
- **`TopologyOps.commit_duplicate_scaled`** (the ordinary shape-duplicate op) already had its own
  pre-existing whole-document dedupe, `_incremented_shape_name` — this feature only changed its
  suffix FORMAT (previously `"Chair 2"`, `"Chair 3"` with a space; now `"Chair_2"`, `"Chair_3"` with
  an underscore, delegating to the same `unique_child_name` primitive) so every duplicate-name fix
  in the app uses one
  consistent convention. Its scope (whole document, not just the shape's own layer) was left
  unchanged — broader than strictly required by "full path," but a safe superset, and narrowing it
  would have been an unrelated behavior change.

### Moving a shape or layer between layers

A move changes WHICH layer a shape sits on — i.e. its full path's prefix — so it can introduce a
fresh collision that neither shape's own rename ever anticipated (two shapes both plainly named
"Wing", never renamed while colliding, ending up in the same layer via a move). Every place a
shape's own `.layer` field changes calls the shared `TopologyOps._dedupe_shape_name_after_layer_change
(doc, seed_id, new_layer)` right after the reassignment:

- `move_shape_to_layer` (and by extension `create_group`, built on it) — once per face in the
  moved shape's own connected component (its Border is cascaded to the same layer too, but
  never dedupe-checked themselves, see below).
- `move_selection_to_layer` — once per selected face.
- `merge_layer_down` — once per face reassigned from the removed layer into the one below it.

Same carve-outs as a rename: a Border is never compared (capped at 1, never ambiguous), and a
shape using the parent-name pattern is skipped entirely.

`move_layer_to_parent` (a layer reparent, e.g. dragging a sub-layer under a different top-level
layer) gets the same treatment one level up: after `LayerStore.set_parent` succeeds, the
reparented layer's own name is re-run through `dedupe_layer_sibling_name` against its NEW
sibling set (the destination's existing children -- or the top-level layers, for the Move menu's
"To Root", `new_parent_id == -1`), the exact same call `duplicate_layer` already makes.

**SVG → grid conversion** (`SvgToGrid._name_shape`, 2026-09-26): every shape a conversion mints —
one per separate outline — takes its path's name through `dedupe_shape_sibling_name`, so a path's
several outlines and an import full of paths all called "path" land as `path`, `path_2`, ... — every
outline used to carry the node's name verbatim.

**Deliberately NOT covered — Shape Component instances.** `ComponentOps`'s per-tick instance
resync (`inst_f.name = mf.name`) copies the master's name onto every instance unconditionally,
every tick, regardless of which layer the instance lives on — instances are a LIVE-MIRRORED clone
by design (COMPONENTS.md), not a "moved" shape, and are meant to carry the identical name to their
master. Deduping an instance's name would be immediately overwritten by the next resync tick and
would fight that contract, so this feature leaves it alone.

**Copy/paste never needed a fix.** `ClipboardOps.paste_selection` doesn't copy `.name` onto a
pasted face at all — a pasted shape always comes up blank-named regardless of source, so it can
never collide on arrival (only a later, already-dedupe-checked rename could name it).

## Known gaps

- **Two older, unrelated numeric-suffix idioms still exist and were deliberately left alone**:
  `AssetClassWriter._unique_name` / `AtlasExportCoordinator._unique_asset_name` disambiguate
  whole-ASSET codegen class names (coincidentally the same `_2`, `_3`, ... shape this feature
  ended up using too, once the leading zero was dropped — not a deliberate unification, just the
  same obvious scheme independently), and `AssetStore._suffixed_key` (`copy2`, `copy3`, ...)
  disambiguates asset-store document KEYS on whole-document duplication and Recycle Bin restores (an
  SVG asset's hidden `_svg` suffix stays last: `x_copy_svg`, `SVG_ASSETS.md`). Neither operates on a
  shape/layer's own name inside one document, so they're a different concern and weren't touched.
- A coincidental collision between an explicit custom name and another shape's positional "Shape N"
  fallback text is not fixed (fallback text is never compared) — vanishingly unlikely, and fixing
  it would mean writing a real name onto a shape the user never named.

## Standing decision (moved from CLAUDE.md, 2026-09-26)

The full text CLAUDE.md carried before it was condensed; CLAUDE.md now keeps a one-to-three-line
invariant pointing here.

**Full-path name uniqueness.** No two shape elements on an asset may resolve to the same full path
— its layer chain (max one level of nesting) down to its own name, e.g. `Body/Arm/Left`. A
collision auto-suffixes the LATER element with `_2`, `_3`, ... via the one shared primitive,
`TopologyOps.unique_child_name` (no zero-padding — a plain `_2` beats a wider `_002` for what's
almost always a single digit); the bare name always wins first, and a gap in the
existing suffixes is filled before a new one is appended past the highest. An unnamed layer/shape's
own fallback text ("Layer N" by global id, "Shape N" by per-layer position) is already unique by
construction, so only an EXPLICIT, non-empty name ever collides (compound parts have no row and
are excluded). Two existing patterns are deliberately
NOT touched by this, because both already show identical text between siblings ON PURPOSE,
distinguished by a badge rather than the text itself: a shape using the "Parent-name pattern" (its
own `parent_name_conflict` tag-tuple check already governs it) is excluded from
`TopologyOps.dedupe_shape_sibling_name`'s comparison entirely, and a "Directional duplicate naming"
tagged layer pair (e.g. `"eye"`(left) / `"eye"`(right)) only collides against a sibling sharing its
exact `(side, side_v, side_r)` tuple too — only untagged siblings sharing a name (or two siblings
tagged identically) are a genuine collision; running the one-time migration below against the
shipped `human` asset confirmed its two `"ear"`/two `"eye"`/two `"eyebrown"` sub-layer pairs are
each correctly left/right-tagged already, so it fixed nothing there — a real bug would look exactly
like that pair but untagged. Wired into `editor_shell._on_layer_rename`/`_on_shape_rename_requested`,
and `TopologyOps.duplicate_layer`'s `"<name> copy"` fallback;
`TopologyOps.commit_duplicate_scaled`'s own pre-existing whole-document shape-name dedupe
(`_incremented_shape_name`) got its suffix separator unified to `_N` too (was `" N"`, a bare
space) without changing its broader scope. A MOVE is the other way a full path changes:
`TopologyOps._dedupe_shape_name_after_layer_change` re-checks a shape after `move_shape_to_layer`/
`move_selection_to_layer`/`merge_layer_down` reassign its `.layer` field, and
`move_layer_to_parent` re-checks a reparented layer's name against its new sibling set the same way
`duplicate_layer` does. Component instances (live-mirrored, always carrying their master's name
every tick, see COMPONENTS.md) and copy/paste (never copies `.name` onto the pasted face at all)
are deliberately left out — neither can produce a real collision. The stored assets were brought
into line once, when the rule landed.
Full detail in `.claude/docs/NAME_UNIQUENESS.md`.
