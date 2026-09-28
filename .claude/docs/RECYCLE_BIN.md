# Recycle Bin — deleted assets are kept until the user purges them

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base" — read on demand, only when
working on this feature; `CLAUDE.md` keeps a short invariant plus a pointer here).

## What it is

Deleting an asset in the Assets panel (the hover trash, two clicks, or the context menu's Delete)
**moves** it into a Recycle Bin instead of erasing it. The Assets panel footer's trash button (after
`+ New` and `↺`) opens `RecycleBinPopup` beside it, a `PopupPanel` that closes on an outside click:

- Every deleted asset is one row, **most recently deleted first**. The row shows the full key, like
  `props/chair`, and the deletion time: `today 14:03`, `yesterday 09:12`, `Sep 20 14:03`, or
  `2025-09-20` for an earlier year.
- The tooltip gives the full local timestamp.
- **Hover** a row to see its drawing in the preview box on the right.
- The hover-only **restore arrow** (↶) puts the asset back in one click.
- The **trash** purges the entry for good. Like the Assets panel's own trash, it takes two clicks
  (`PanelRow._trash_needs_confirm`).

Nothing in the bin ever expires. An entry leaves only by restore or purge.

## Model and storage

- `features/recycle_bin.gd` (`RecycleBin`, pure) holds entries of the form
  `{"key", "deleted_at", "doc"}`:
  - `key` is the key the asset was stored under.
  - `deleted_at` is unix seconds, UTC.
  - `doc` is the raw `AssetDocument.to_json()` dict, exactly as the store held it.
- Ids are never reused.
- `list_recent()` sorts by `deleted_at` descending. A tie, as when a folder's assets are deleted
  together, puts the later id first.
- **`AssetStore` owns the bin** (`store.bin`), and `AssetStoreIO` persists it in `library.svgartdb`:
  ```
  {"format_version": 1, "assets": {...}, "recycle_bin": {"next_id": N, "items": {"<id>": {"key", "deleted_at", "doc"}}}}
  ```
  - A missing section is an empty bin, the same idea as a missing file being an empty store. The
    section is additive, so there is no format bump and no migration.
  - Because the bin lives inside the store, every tool that opens and saves the store keeps it,
    `tools/asset_gen.gd` included.
- Binned assets are not in `store.all_keys()`, so Atlas Export and the game-class codegen drop them
  with no change of their own. A restore calls `_mark_dirty()`, which flags the export as pending so
  the asset rejoins the atlas on the next export.

## Store operations (`features/asset_store.gd`)

- **`trash(key, now)`** accepts one asset, or a folder prefix (every asset under it, same rule as
  `delete`).
  - A **blank** asset is erased outright and counted as `dropped`. Blank means
    `AssetDocument.is_blank()`: no SVG node, or no grid vertex. Stray vertices and edges count as
    drawn work, and metadata or a reference image alone does not.
  - Every other asset goes into the bin.
  - It returns `{"binned": ids, "dropped": n}`.
- **`restore(id)`** re-inserts the entry under `free_key(old key)`:
  - The old key itself is used when it is free: no asset, no folder, and no ancestor that is now an
    asset (a key is never both an asset and a folder).
  - Otherwise the first free `_restored`, `_restored2`, … sibling is used.
  - If an ancestor has become an asset, the basename moves to the root.
  - A key that changed also rewrites the stored `name` to its new basename.
- **`delete(key)`** stays permanent. The editor no longer calls it for a user delete. It is kept for
  `asset_gen delete`: rejected draft candidates (`drafts/<family>/a..d`) are agent scratch and would
  flood the bin (user decision, 2026-09-28).

## Shell (`main/editor_shell.gd`)

- `_on_fs_delete` handles an asset that is open, or a folder that holds the open asset:
  1. It first `serialize`s the live document, so edits still inside the autosave debounce reach the
     bin with it.
  2. It moves the key to the bin with `trash`.
  3. It then does what it always did: `_doc_saver.dirty = false`, `_open_neighbor`, `_mark_dirty`, and
     an immediate `_save`.
- `_on_recycle_bin_requested`, `_on_bin_restore` and `_on_bin_purge` handle the popup's signals.
  - A restore **reveals** the row (section and folders expanded, scrolled into view) but **does not
    switch** the open document, the same as Duplicate (user decision, 2026-09-28).
  - A purge saves the store but does not flag the export, because the atlas never held the asset.
- None of these are undo steps. They are store operations, like rename, delete and duplicate
  (`UNDO.md`).
- Log lines (`SESSION_LOG.md` "Toolbar coverage"):
  - `[fs] deleted <key> bin=#a,#b dropped=N` (`bin=-` when nothing was binned)
  - `[bin] open n=N`
  - `[bin] restored #id <old> -> <key>`
  - `[bin] purged #id <key>`
  - `FAILED` variants of the above

## Hover preview (`ui/recycle_bin_preview.gd`)

- The preview is the game's own look: `AssetPreviewRenderer`, which is Atlas Export's bake plus
  `SdfComposite`, capped at `SIDE = 128` px. It is never a canvas imitation, and it works for both
  asset kinds.
- `AssetPreviewRenderer.render` is split into `prepare_render` and `finish_render`, and `render` is the
  two halves run together, so they cannot drift.
  - `prepare_render` runs on the main thread. It is `AtlasBake.prepare` plus the output size.
  - `finish_render` is worker-safe. It is `AtlasBake.bake` plus the composite.
- **Sequence:**
  1. A hover starts a 0.12 s debounce, so sweeping across rows bakes nothing.
  2. When the debounce fires, the preview prepares on the main thread.
  3. `finish_render` then runs as a `WorkerThreadPool` task, polled in `_process`. This is the same
     idiom `AtlasExportCoordinator` uses.
- Only one bake runs at a time. If the hover has moved on when it lands, the newly hovered entry bakes
  next.
- Results are cached per bin id for the popup's life. An entry never changes, so its preview never
  goes stale. `prune` drops the previews of entries that have left the bin.
- A pending task is joined on exit-tree or predelete.

## Files

- `features/recycle_bin.gd`, `features/asset_store.gd` (`bin`, `trash`, `restore`, `free_key`),
  `documents/asset_store_io.gd`, `documents/asset_document.gd` (`is_blank`)
- `features/asset_preview_renderer.gd` (`prepare_render` / `finish_render`), `core/time_format.gd`
- `ui/recycle_bin_popup.gd` (`_BinRow`), `ui/recycle_bin_preview.gd`, `ui/filesystem_panel.gd`
  (footer button, `recycle_bin_requested`, `set_bin_count`), `ui/panel_row.gd`
  (`draw_trash_glyph`)
- Tests: `recycle_bin_test`, `recycle_bin_popup_test`, `time_format_test`, and the Recycle Bin
  sections of `asset_store_test`, `asset_store_io_test`, `asset_document_test`,
  `asset_preview_renderer_test`, `filesystem_panel_test` and `editor_shell_test`.

## Standing decision

**Deleting an asset moves it to the Recycle Bin (2026-09-28, user request).**
- A user delete always goes through `AssetStore.trash`. The bin lives in `library.svgartdb`'s
  `recycle_bin` section, owned by the store, so no tool that saves the store can lose it.
- A blank asset (`AssetDocument.is_blank`, the one definition) skips the bin.
- **Nothing in the bin is ever deleted by time.** An entry leaves only through the user's restore or
  two-click purge.
- `asset_gen delete` stays permanent, because draft rejection is agent scratch.
- A restore never overwrites: it takes a free key (`free_key`) and does not switch the open document.
- The hover preview is the export's own bake (`AssetPreviewRenderer`), run half on a worker, never a
  second renderer.
