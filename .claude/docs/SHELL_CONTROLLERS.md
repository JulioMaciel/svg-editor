# Shell controllers

`main/editor_shell.gd` stays the ONLY coordinator (CLAUDE.md); every feature that used to live inside it as
a cluster of `_on_*` handlers is a **controller Node** in `main/controllers/`, a child of the shell. Started
2026-10-07 to cut the shell's size (it was 8.9k lines / 421 KB) and the token cost of reading it.

## Where things live

| Controller | Owns |
|---|---|
| `SvgFilterController` | SVG toolbar Filter page: pinned scope, criteria → SVG selection, Isolate |
| `SvgColorsController` | SVG toolbar Colors page: similar-colour groups, Repaint (one undo step) |
| `GridFilterController` | grid toolbar Filter page: pinned scope, criteria → FACE bucket, Isolate |
| `SvgTreeController` | SVG Nodes dock: visibility, lock, rename, delete, raise/lower, group, ungroup, ungroup all, hover; `after_change` is the tail of every SVG edit |
| `AssetLibraryController` | Assets column store ops: filesystem refresh, rename / delete / duplicate, Copy as Grid / Update Grid, Recycle Bin popup, render-category editor; owns `bin_popup`, `replace_dialog`, `render_popup` |
| `SubtractController` | Subtract + Subtract Z page: picked cutter, plan → ghost, Apply (one undo step), `z_mode` |
| `SimplifyController` | Simplify page: scope (selection / layer rows / whole asset), live-preview budget, sticky strength |
| `FitController` | Fit Canvas page: whole-asset resize to a power-of-two frame, ghost, Apply |
| `TargetOpController` | Grow / Hull / Bridge page (shared target pick page): gates, open/close/Apply, sticky delete modes; the pick routing stays in the shell |
| `ShapeOpsController` | Mirror Shape (popup + hover ghost), Flip Shape, Mirror Edge Curves, Make Shape, Split: each one undo step, refusal before `begin_change`; Select by Color (`SelectByColor`): adds the other visible shapes sharing a selected SOLID fill (exact 8-bit color; gradient / texture / vertex-colored faces neither lend nor match), a selection change with no undo step |
| `HolesController` | Make Hole / Release Hole on grid shapes (`FaceHoles`): the toolbar pair (`refresh_enabled`), the Layers panel shape menu (`connect_layers` → `make_hole_for` / `release_holes_for`), the shortcuts via the shell's kind router; each one undo step, plan checked before `begin_change`, every outcome / refusal on the status line. The SVG kind's twin is `SvgTreeController.make_hole` / `release_holes` (`HOLES.md`) |
| `OutlineController` | Outline mode + its page: `scope`, `sync_mode`/`leave_mode`, the middle-click layer climb, the Layers-panel outline wiring (`connect_layers`); owns `ShapeOutlineFace` (live width/colour/align/join/cap, Add/Remove/Expand, `OutlineEditSession`) and `LayerOutlineFace` (draft, ghost, Apply/Recolor/Remove, Wrap = Selection, style clipboard). Hub hooks: `on_document_swapping` (first), `on_document_kind_changed`, `on_page_opening`, `handle_escape`, `cancel_live_edit` + `close_layer_face_for_restore`, `refresh_wrap_count` (early) / `on_selection_changed`, `sync_panel`, `queue_replan`, `follow_active_layer` |
| `LayerRowsController` | The Layers panel's LAYER rows and panel-wide interaction (`connect_layers`): add / add sub-layer / reparent / delete (ComponentDeleteDialog cascade-detach-cancel flow) / reorder / stack Z / rename / duplicate / merge down, eye / lock / solo, opacity + preview-alpha popups (`cancel_live_popups` is the `_cancel_live_sessions` hook), layer colour tags (the one `ColorEditPopup`), side tag, auto-name children, hover previews, panel multi-select mirror (`on_panel_selection_changed`). Plural handlers take `Array[int]`; the panel's singular signals reach them through lambdas |
| `ShapeRowsController` | The Layers panel's SHAPE and LINE rows (`connect_layers`): row click (`on_select`) and "Select ..." picks, eye, rename, reorder, move to layer, group, duplicate, delete, Close / Open Path, tint target, side tags, Use Parent Name, Copy / Paste Painting (`clear_painting_clipboard` on a document switch). Plural handlers take `Array[int]` |
| `ComponentsController` | The panel's Component / Instance items for layers and shapes: Make / Remove Component (snapshot up front, pushed only if the op mutated), Add Instance, Swap Horizontally, Allow Color Overrides / Lock Colors, Detach. The delete flow that detaches / cascades instances is `LayerRowsController`'s |
| `PaintController` | The Paint column (`attach_ui` builds `ColorBar`, `GradientPanel`, `PaintPanel`, the Textures column's `TextureApplyBar`; the shell parents `panel` / `texture_bar`): apply flat / gradient / texture / vertex colour (`apply_*`, one undo step each), the Paint key (`paint_key`, double-tap = Gradient), the live Flat recolour + gradient stop-edit sessions, the "Use Gradient" checkbox, the gradient panel's target following the selection. Hub hooks: `on_selection_changed`, `resync_flat_recolor`, `on_model_changed`, `cancel_live`, `on_document_swapping`; `toolbar_requested` routes panel buttons + the Paint key to `_on_toolbar`; `tools` is set in `_setup_tools` |
| `CurveController` | The handle / curve options strips of the Context dock (`attach_ui(dock, ctx)` builds + adopts them in the old order, chain-select gauge last): Curve-mode kind picker with Mirror Ends / Match Vertices / Copy / Paste, Gradient Snap Handle Angle, Dup Scale Decimal Grid, the chain-select + handle-angle gauges, and the ctx snap prefs they persist. Hooks: `refresh_strips(chain_row)` from `_refresh_tool_ui`, `sync_kind_panel` from the selection / model hubs, `toggle_gradient_angle_snap` (dispatch); `tools` is set in `_setup_tools` |
| `ReferenceController` | The tracing reference image (`attach_ui` builds `panel`, the shell wraps it in a DockSection): paste from the clipboard (`paste_image`), opacity (live ticks repaint, one undo step on release), scale (optionally with the drawing), Move / Crop toggles into the Reference tool, move to origin, clear. Hooks: `refresh` (document / model changes), `sync_toggles` (tool UI, confirm, Esc), `cancel_live`; `toolbar_requested` + `dirtied` go up; `tools` is set in `_setup_tools` |
| `FocusBenchController` | The Focus Bench workspace (`attach_ui(_canvas_panel)` builds `FocusBench`, two `CanvasView`s + tabs): `opening` closes Trace + the dock pages and hides the toolbar, `closed` restores it; the shell forwards keys to `handle_key` while `is_open()` and closes it on every document switch (`FOCUS_BENCH.md`) |
| `TraceImageController` | The Trace workspace (`attach_ui(_canvas_panel)` builds `TraceWorkspace` + an image `FileDialog`): clipboard / file / drop images, the one worker job, knobs, Accept → `apply_requested`; `opening` closes the dock pages; the shell forwards every key to `handle_key` while `is_open()` (`RASTER_TRACE.md`) |
| `CanvasMenusController` | The canvas gestures that open a menu or hit the cursor shape (`attach_ui(ctx, svc, shortcuts)` builds the arrange / "Move to Layer" / Layer-arrange popups): `on_secondary` (Face/Shape arrange menu, Layer z-order menu; inert in Outline mode), `hide_at_cursor` / `hide_pick` (middle-click hide, one `record_change` step), `eyedrop_at_cursor` (Alt+middle-click). Picks go up as `action_requested` (shell `_run_action` -> `_dispatch`), `color_picked`, `dirtied`. The middle-click router `_on_canvas_middle_clicked` (Alt / Outline climb / Curve kind cycle / hide) stays in the shell |
| `WindowStateController` | The OS window and the zoom fits around it (`attach(ctx, root_ui, canvas_host)`): `restore` (awaited from `_ready`; saved size / position or maximized, then grow-to-fit), `save` (on close; a maximized window stores only the flag), `fit_zoom` (bounded docs; the shell calls it when tile_period / px-per-cell change), `schedule_startup_refit`, `ensure_fits_ui` (grows, never shrinks, clamped to the screen) |
| `SessionLogController` | The editor side of the session log (`attach(ctx, saver, status, layers)`): `sync_context` (the `>> ctx` line), `queue_trail` (deferred, coalesced Verbose `[sel]` trail; the shell calls it from `_on_selection_changed` / `_refresh_tool_ui`), `on_verbose_log_toggled` / `on_debug_log_changed`, `on_log_to_clipboard` (flush save, `SelectionReport`, clipboard). The shell pushes `orphans` after each scan |
| `EditCommandsController` | The canvas selection commands the keys and arrange menu share through `_dispatch` (`attach(ctx, svc)`): `delete_selected` (grid or SVG nodes), `apply_order_op`, `nudge` (a run of taps = one undo step; `on_selection_changed` breaks the run), the in-process shape / layer clipboard (`copy_selection`, `paste`, `on_layer_copy`, `duplicate_selection`), `copy_as_svg`. Signals up: `svg_changed`, `image_paste_requested` (empty clipboard -> the reference image paste) |
| `SettingsController` | The Settings dialog (`attach_ui(ctx, shortcuts)` builds `dialog`; `open()`): per-document fields (tile period, px per cell, curved faces: one undo step each, none for a no-op), app-wide Settings writes (canvas cell px, atlas page size / target dir / res path prefix) and the shortcuts editor (`on_rebind`, `on_reset_shortcut(s)`). Signals `dirtied`, `status_refresh_requested`, `fit_zoom_requested`, `canvas_cell_px_changed`, `shortcuts_changed` |

(`LayersService` (`features/layers_service.gd`) is what the Layers-panel handler controllers share: `refresh` / `refresh_deferred` (repaint the panel; the deferred one waits for the mouse button), `set_active`, `top_layer`, `ensure_edit_mode`, `panel_mirror_mode`, `move_target`, `pick_row_whole`.)

(`FilterDim.outside` in `features/` is the shared Isolate dim set. `OpScope` (`features/op_scope.gd`) is what the grid op pages share: mode gates, `whole_asset_fallback`, `face_label`, `plan_outcome`, `select_shapes`; `CoalescedCall` is the flag + `call_deferred` pair behind every `queue_replan`.) Add a row here with each extraction.

## The contract

- **Construction**: `var _x := XController.new()` on the shell, `add_child` in `_add_controllers()` (before
  `_build_ui`). The controller builds its OWN panel in `attach_ui(dock, toolbar, ctx)` (called where the panel
  used to be built, so dock page order is unchanged) and connects its panel and toolbar signals there.
- **State**: reads the document, selection, canvas and history through the `ToolContext` it was handed
  (`_ctx.doc`, `.selection`, `.svg_selection`, `.canvas`, `begin_change`/`end_change`/`record_change`).
  Public vars for what tests and the shell inspect (`panel`, `rows`, `scope_ids`, …).
- **Downward only**: a controller calls panels, the toolbar and the context. It never references another
  controller or the shell. Everything shell-level goes UP as a signal (`page_opening`, `status_message`,
  `svg_changed`, `layers_refresh_requested`, `edit_mode_requested`, …) and the shell wires it in `_wire_controllers`
  (cross-controller wiring such as `_svg_filter.page_opening → _svg_colors.close` lives there too).
- **Shell build layout**: `_build_ui` (layout + status/export + dialogs) → `_build_popups` → `_wire_canvas` / `_wire_controllers` /
  `_wire_panels` / `_wire_assets`; `ShellLayout.build_draw_view` (`main/shell_layout.gd`, a friend) → one builder per column (`build_files_column`,
  `build_canvas_column`, `attach_context_pages`, `build_layers_column`, `build_textures_column`). A new
  controller adds its `attach_ui` in the column that hosts it and its signal wiring in `_wire_controllers`.
- **Shell friends** (`main/shell_*.gd`, RefCounted built `new(shell)` as a member var, reading and assigning the shell's privates; not Nodes, no signals of their own): `ShellLayout` `_layout` (widget tree: file bar, columns, textures view, dialogs; keep the `attach_ui` order), `ShellViewPrefs` `_view_prefs` (persisted View settings, tile grid, Center View, tiling), `ShellSvgImport` `_svg_import` (Paste SVG / Paste as Grid / Open SVG / Trace result / new SVG asset; `PASTED_BASE`, `TRACED_BASE`), `ShellDispatch` `_dispatcher` (`build()` = the shortcut table), `ShellToolRouter` `_router` (`on_toolbar`, the `BTN_TO_*` tables, Add-shape / Dup+Scale hand-backs). A feature with its own state and panel is a controller; a slice of shell glue is a friend.
- **Hubs stay in the shell**, explicit, synchronous and in the same order as before: `_after_model_change`,
  `_on_selection_changed`, `_refresh_tool_ui`, `_refresh_for_document`/`_apply_document_kind`, `_on_escape`,
  `_cancel_live_sessions`, `_close_op_pages`. A hub calls a controller's hook (`on_model_changed()`,
  `close()`, …); tests depend on the fan-out being synchronous (a toolbar button's disabled state flips the
  instant `_selection` changes), so never defer it.
- **No forwarders** in the shell for moved handlers: tests and docs address the controller
  (`shell._svg_filter.on_toggled(...)`).
- **Tests**: one suite per controller (`tests/unit/<controller>_test.gd`) on `tests/framework/shell_test_case.gd`
  (mounts a real shell with the store pointed at a throwaway path; `_svg_shell()` is the SVG variant).
  `editor_shell_test.gd` keeps only the cross-feature coordination.

## Standing decision

New feature UI logic goes in a controller, never back into `editor_shell.gd`; the shell only builds, wires and
fans out. A controller that needs the shell takes a signal, not a reference.
