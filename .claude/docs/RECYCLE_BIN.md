# Recycle Bin — deleted assets are kept until the user purges them

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base" — read on demand, only when
working on this feature; `CLAUDE.md` keeps a short invariant plus a pointer here).

## What it is

Deleting an asset in the Assets panel **moves** it into a Recycle Bin instead of erasing it. That
covers the hover trash (two clicks, armed tooltip "Click again to move … to the Recycle Bin") and the
context menu's **Move to Recycle Bin**.

A delete gives three pieces of feedback:
- The status bar says what happened (`RecycleBinText`).
- The footer's bin button pulses once.
- The button's count badge updates. The glyph is dimmed while the bin is empty, and the tooltip reads
  "Recycle Bin (N)".

That button, after `+ New` and `↺`, opens `RecycleBinPopup` beside itself, bottom-aligned with it.
The popup is a `PopupPanel` that closes on an outside click.

- **The list:** newest first, under day headers (**Today / Yesterday / This week / Older**,
  `TimeFormat.bucket`). It opens scrolled to the top.
- **Rows** are two lines: the asset name, then a dim `folder · time`. The time is `TimeFormat.short`:
  the clock under Today and Yesterday, `Mon 14:03` this week, `Sep 20 14:03` this year, or a date. The
  tooltip gives the full key and the full local timestamp.
- **A folder delete is one group row:** a chevron plus `props/`, with the second line
  `N assets · time`. A click expands it into indented child rows. The group's arrow, trash and menu
  act on every entry in it.
- **Hover** a row to see its drawing in the preview box on the right. Under the box is a caption with
  the full key, then `Grid|SVG · W×H cells`, the export frame. Hovering a group shows a note
  ("Expand to preview") and `Folder · N assets` instead.
- **Restore:** the hover-only arrow, or a double-click on the row.
- **Delete forever:** the row's trash takes two clicks (`PanelRow._trash_needs_confirm`, with the
  armed tooltip "Click again to delete … forever").
- **Right-click** offers Restore / **Restore and Open** / Delete Forever. A group offers Restore All
  (N) / Delete All Forever (N). Right-click plus a menu item is already two deliberate clicks, so the
  menu's Delete Forever asks nothing more.
- **Empty Bin** in the header also takes two clicks. The first turns it red with "Click again to
  empty" for `PanelRow.TRASH_ARM_SEC`.
- A dim hint line under the list names the gestures.
- **An empty bin** shows only "Recycle bin is empty": no preview box, no hint, and Empty Bin disabled.
- After a restore or purge the popup keeps its bottom edge in place, next to the button.

Nothing in the bin ever expires. An entry leaves only by restore or purge.

## Model and storage

- **`features/recycle_bin.gd` (`RecycleBin`, pure)** holds entries of the form
  `{"key", "deleted_at", "doc"}`:
  - `key` is the key the asset was stored under.
  - `deleted_at` is unix seconds, UTC.
  - `doc` is the raw `AssetDocument.to_json()` dict, exactly as the store held it.
  - A folder delete's entries also carry `"folder"` and a shared `"batch"`, the id of the batch's first
    entry, written by `add_batch`.
  - Ids are never reused, not even after `clear()`.
- **Listing:**
  - `list_recent()` sorts by `deleted_at` descending, with a tie putting the later id first.
  - `list_grouped()` folds a batch that still has 2+ entries into one unit, with its entries sorted by
    key. A batch down to one entry stands alone.
- **`AssetStore` owns the bin** (`store.bin`), and `AssetStoreIO` persists it in `library.svgartdb`:
  ```
  {"format_version": 1, "assets": {...}, "recycle_bin": {"next_id": N, "items": {"<id>": {"key", "deleted_at", "doc"[, "folder", "batch"]}}}}
  ```
  - A missing section is an empty bin, the same idea as a missing file being an empty store. The
    section is additive, so there is no format bump and no migration.
  - Because the bin lives inside the store, every tool that opens and saves the store keeps it,
    `tools/asset_gen.gd` included.
- Binned assets are not in `store.all_keys()`, so Atlas Export and the game-class codegen drop them
  with no change of their own. A restore calls `_mark_dirty()`, which flags the export as pending so
  the asset rejoins the atlas on the next export.

## Store operations (`features/asset_store.gd`)

- **`trash(key, now)`** accepts one asset (a lone entry), or a folder prefix (every asset under it, as
  one batch).
  - A **blank** asset is erased outright and counted as `dropped`. Blank means
    `AssetDocument.is_blank()`: no SVG node, or no grid vertex. Stray vertices and edges count as
    drawn work, and metadata or a reference image alone does not.
  - It returns `{"binned": ids, "dropped": n}`.
- **`restore(id)`** re-inserts the entry under `free_key(old key)`:
  - The old key itself is used when it is free: no asset, no folder, and no ancestor that is now an
    asset (a key is never both an asset and a folder).
  - Otherwise the first free `_restored`, `_restored2`, … sibling is used. An SVG asset keeps its
    hidden `_svg` last (`x_restored_svg`; `free_key(wanted, svg)` — `SVG_ASSETS.md` "The hidden `_svg`
    suffix").
  - If an ancestor has become an asset, the basename moves to the root.
  - A key that changed also rewrites the stored `name` to its new basename (an SVG asset's, without
    the hidden suffix: `SvgAssetKey.doc_name`).
  - The bin and its status line show the REAL key (`maga5.5_svg`), which is what tells an SVG asset
    from a same-named grid twin there.
- **`delete(key)`** stays permanent. The editor no longer calls it for a user delete. It is kept for
  `asset_gen delete`: rejected draft candidates (`drafts/<family>/a..d`) are agent scratch and would
  flood the bin (user decision, 2026-09-28).

## Shell (`main/controllers/asset_library_controller.gd`)

- **`AssetLibraryController.on_delete`** handles an asset that is open, or a folder that holds the open asset:
  1. It first `serialize`s the live document, so edits still inside the autosave debounce reach the
     bin with it.
  2. It moves the key to the bin with `trash`.
  3. It then does what it always did: `saver.dirty = false`, `open_neighbor`, `dirtied`, and
     an immediate `_save`.
  4. Finally it calls `pulse_bin` and sets the status line.
- **`on_bin_restore(ids, open)`** handles one entry or a whole group.
  - It **reveals and flashes** the first restored row (`FileSystemPanel.reveal(key, true)`, which uses
    `PanelRow.flash_highlight`).
  - It **does not switch** the open document (user decision, 2026-09-28), unless `open` is set by
    "Restore and Open". That closes the popup and opens the asset.
  - A restore under a new name is called out on the status bar.
- **`on_bin_purge(ids)`** and **`on_bin_empty`** save the store (`_persist_bin`) without flagging
  the export, because the atlas never held those assets.
- None of these are undo steps. They are store operations, like rename, delete and duplicate
  (`UNDO.md`).
- Log lines (`SESSION_LOG.md` "Toolbar coverage"):
  - `[fs] deleted <key> bin=#a,#b dropped=N` (`bin=-` when nothing was binned)
  - `[bin] open n=N`
  - `[bin] restored #id <old> -> <key>[ open]`, or `[bin] restored n=N renamed=R[ open]` for a group,
    with a per-entry `[bin] restore #id …` at verbose
  - `[bin] purged #id <key>`, or `[bin] purged n=N` with a per-entry `[bin] purge #id …` at verbose
  - `[bin] emptied n=N`
  - `FAILED` variants of the above

## Hover preview (`ui/recycle_bin_preview.gd`)

- The preview is the game's own look: `AssetPreviewRenderer`, which is Atlas Export's bake plus
  `SdfComposite`, capped at `SIDE = 128` px. It is never a canvas imitation, and it works for both
  asset kinds.
- `AssetPreviewRenderer.render` is split into `prepare_render` and `finish_render`, and `render` is the
  two halves run together, so they cannot drift.
  - `prepare_render` runs on the main thread. It is `AtlasBake.prepare` plus the output size. Its
    `bounds` also feeds the caption's `W×H cells`.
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
  (`bucket`, `short`, `full`)
- `ui/recycle_bin_popup.gd` (`_DayHeader`, `_BinRow`), `ui/recycle_bin_preview.gd`,
  `ui/recycle_bin_text.gd`
- `ui/filesystem_panel.gd`: the footer button with `_BinGlyph`, `recycle_bin_requested`,
  `set_bin_count`, `pulse_bin`, and `reveal(path, flash)`
- `ui/panel_row.gd`: `draw_trash_glyph`, `ellipsized`, `flash_highlight`, and the `_name_baseline` /
  `_armed_tooltip` hooks
- Tests: `recycle_bin_test`, `recycle_bin_popup_test`, `recycle_bin_text_test`, `time_format_test`,
  and the Recycle Bin sections of `asset_store_test`, `asset_store_io_test`, `asset_document_test`,
  `asset_preview_renderer_test`, `panel_row_test`, `filesystem_panel_test` and `editor_shell_test`.

## Standing decision

**Deleting an asset moves it to the Recycle Bin (2026-09-28, user request).**
- A user delete always goes through `AssetStore.trash`. The bin lives in `library.svgartdb`'s
  `recycle_bin` section, owned by the store, so no tool that saves the store can lose it.
- A blank asset (`AssetDocument.is_blank`, the one definition) skips the bin.
- **Nothing in the bin is ever deleted by time.** An entry leaves only through the user's restore or a
  permanent delete. Every permanent delete takes two deliberate clicks: the row trash, Empty Bin, or
  right-click plus Delete Forever.
- `asset_gen delete` stays permanent, because draft rejection is agent scratch.
- A restore never overwrites: it takes a free key (`free_key`), says so when the name changed, and
  does not switch the open document unless the user picks Restore and Open.
- The hover preview is the export's own bake (`AssetPreviewRenderer`), run half on a worker, never a
  second renderer.
