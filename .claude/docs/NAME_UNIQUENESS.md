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
and are covered below: layer side tags, and Holes.

## The shared algorithm

`TopologyOps.unique_child_name(taken: PackedStringArray, base_name: String) -> String` is the one
suffix primitive: returns `base_name` if free, else the first free `base_name_N` (starting at
`N=2`, filling a gap rather than always jumping past the highest existing suffix — if `_2` is
taken but `_3` is free, the next collision lands on `_3`).

Three sibling-group wrappers around it, one per element kind, each scoped to the group that
determines the FULL PATH (not the whole document — see "Scope" below), and each only ever renaming
the ONE element being created/renamed, never a pre-existing untouched sibling:

- **`TopologyOps.dedupe_layer_sibling_name(doc, parent_id, exclude_layer_id, candidate_name, side, side_v, side_r)`**
  — sibling set = `doc.layers.children_of(parent_id)` for a sub-layer, or every top-level layer
  (`parent_id == -1`) for a root layer. Only non-empty sibling names participate, AND only a
  sibling carrying the exact same `(side, side_v, side_r)` tag tuple counts as a real collision —
  see "The layer side-tag carve-out" below.
- **`TopologyOps.dedupe_shape_sibling_name(doc, layer_id, exclude_seed_id, candidate_name)`** —
  sibling set = `doc.faces.ids_in_layer(layer_id)`, excluding Border faces (capped at 1 per shape,
  never ambiguous), Hole faces (see the next bullet), and any face where
  `TopologyOps.shape_uses_parent_name(doc, f)` is true — see "The parent-name-pattern carve-out".
  Only non-empty sibling `.name` values participate.
- **`TopologyOps.dedupe_hole_sibling_name(doc, parent_face_id, exclude_hole_id, candidate_name)`**
  — sibling set = `TopologyOps.find_holes(doc, parent_face_id)`. Unlike the other two, an **empty
  name participates as the literal `"hole"`** — see "The Hole carve-out".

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

## The Hole carve-out

Multiple Holes per shape are supported (unlike Border, capped at 1), and an unnamed Hole's fallback
is the **literal constant `"hole"`**, not positionally indexed — so 2+ unnamed Holes under the same
parent shape genuinely collide today. `dedupe_hole_sibling_name` treats an empty candidate/sibling
name as the literal text `"hole"` for comparison purposes, but returns the caller's ORIGINAL
(possibly blank) candidate unchanged when there's no collision — so the first Hole under a parent
stays blank (still displays "hole"), and only a real second+ collision produces a written
`"hole_2"`-shaped name. `TopologyOps.add_hole` calls this automatically on every new Hole.

## Where this is wired in (ongoing enforcement)

- **Layer rename** (`editor_shell._on_layer_rename`) and **shape rename**
  (`editor_shell._on_shape_rename_requested`, which branches to the hole/shape wrapper by
  `hole_of`/`border_of`) run the proposed name through the matching wrapper before writing.
- **`TopologyOps.duplicate_layer`** runs its computed `new_name` (either the directional-opposite
  swap, or the plain `"<name> copy"` fallback) through `dedupe_layer_sibling_name` before creating
  the new layer — fixes "duplicate a plain layer twice" (`"Body copy"` → `"Body copy_2"`).
- **`TopologyOps.add_hole`** runs the new Hole's name through `dedupe_hole_sibling_name`
  immediately.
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
  moved shape's own connected component (Border/Holes are cascaded to the same layer too, but
  never dedupe-checked themselves, see below).
- `move_selection_to_layer` — once per selected face.
- `merge_layer_down` — once per face reassigned from the removed layer into the one below it.
- `ungroup` — once per member moving from the dissolved sub-layer back to its parent.

Same carve-outs as a rename: a Border is never compared (capped at 1, never ambiguous), and a
shape using the parent-name pattern is skipped entirely. **A Hole is deliberately NOT re-checked
on a move**: its sibling scope is `hole_of` (its own PARENT face), which a plain layer move never
changes — a Hole cascades to the SAME new layer as its parent (see `move_shape_to_layer`), so its
actual sibling set (the parent's other holes) is untouched by the move itself.

`move_layer_to_parent` (a layer reparent, e.g. dragging a sub-layer under a different top-level
layer) gets the same treatment one level up: after `LayerStore.set_parent` succeeds, the
reparented layer's own name is re-run through `dedupe_layer_sibling_name` against its NEW
sibling set (the destination's existing children), the exact same call `duplicate_layer` already
makes.

**Deliberately NOT covered — Shape Component instances.** `ComponentOps`'s per-tick instance
resync (`inst_f.name = mf.name`) copies the master's name onto every instance unconditionally,
every tick, regardless of which layer the instance lives on — instances are a LIVE-MIRRORED clone
by design (COMPONENTS.md), not a "moved" shape, and are meant to carry the identical name to their
master. Deduping an instance's name would be immediately overwritten by the next resync tick and
would fight that contract, so this feature leaves it alone.

**Copy/paste never needed a fix.** `ClipboardOps.paste_selection` doesn't copy `.name` onto a
pasted face at all — a pasted shape always comes up blank-named regardless of source, so it can
never collide on arrival (only a later, already-dedupe-checked rename could name it).

## Migration

`tools/dedupe_names.gd` (`Godot... --headless --script res://tools/dedupe_names.gd`) is a one-time
pass applying the exact same three wrapper functions to every asset already in
`library.svgartdb`, in the same order (top-level layers → each layer's sub-layers → each layer's
shapes → each shape's holes), printing an audit line per rename actually applied. Same gotcha as
`tools/asset_gen.gd`: close the editor first, or its own next save clobbers the store wholesale.

## Known gaps

- **Two older, unrelated numeric-suffix idioms still exist and were deliberately left alone**:
  `AssetClassWriter._unique_name` / `AtlasExportCoordinator._unique_asset_name` disambiguate
  whole-ASSET codegen class names (coincidentally the same `_2`, `_3`, ... shape this feature
  ended up using too, once the leading zero was dropped — not a deliberate unification, just the
  same obvious scheme independently), and `AssetStore._suffixed_key` (`copy2`, `copy3`, ...)
  disambiguates asset-store document KEYS on whole-document duplication. Neither operates on a
  shape/layer's own name inside one document, so they're a different concern and weren't touched.
- A coincidental collision between an explicit custom name and another shape's positional "Shape N"
  fallback text is not fixed (fallback text is never compared) — vanishingly unlikely, and fixing
  it would mean writing a real name onto a shape the user never named.
