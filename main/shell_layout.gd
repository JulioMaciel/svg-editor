class_name ShellLayout
extends RefCounted
## Builds the shell's widget tree: the file bar, the Draw workspace's columns (Assets, toolbar, canvas + Context dock, Layers,
## Textures), the Textures workspace and the file dialogs. A friend of EditorShell: it assigns the shell's UI vars and hands each
## panel to its controller in the order that sets the dock page order. Wiring (`_wire_*`) stays in the shell.
## .claude/docs/SHELL_CONTROLLERS.md

enum View { DRAW, TEXTURES }

var _shell: EditorShell


func _init(owner: EditorShell) -> void:
	_shell = owner


## The draw workspace: Assets | tool column | canvas column (ModeBar on top, ContextDock under) | Paint column | Layers
## dock | Textures column. The Paint column is plain and always visible; Textures is a DockSection so its column collapses
## to its header.
func build_draw_view() -> HBoxContainer:
	var view := HBoxContainer.new()
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_theme_constant_override(&"separation", 0)

	build_files_column(view)

	_shell._toolbar = ToolBar.new()
	_shell._toolbar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_child(_shell._toolbar)

	build_canvas_column(view)
	attach_context_pages()

	_shell._paint.attach_ui(_shell._ctx, _shell._canvas, _shell._tex_ws)
	_shell._paint.toolbar_requested.connect(_shell._router.on_toolbar)
	view.add_child(_shell._paint.panel)

	build_layers_column(view)
	build_textures_column(view)

	return view


## The Assets list with the SVG-only actions pinned under it.
func build_files_column(view: HBoxContainer) -> void:
	var files_dock := build_dock_column(200)
	var files_vb := VBoxContainer.new()
	files_vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	files_dock.add_child(files_vb)
	_shell._filesystem = FileSystemPanel.new()
	_shell._filesystem.size_flags_vertical = Control.SIZE_EXPAND_FILL
	files_vb.add_child(_shell._filesystem)
	# SVG-only actions pinned under the asset list (hidden on a grid document, `_apply_document_kind`); shrink-to-content,
	# so expanding grows the column upward.
	_shell._svg_actions = SvgActionsPanel.new()
	_shell._svg_actions_section = DockSection.new("SVG", _shell._svg_actions, true, false)
	_shell._svg_actions_section.visible = false
	files_vb.add_child(_shell._svg_actions_section)
	view.add_child(files_dock)


## Mode bar on top, the canvas host under it and the Context dock under that.
func build_canvas_column(view: HBoxContainer) -> void:
	# The canvas column: the mode buttons on top, then the host (minimum height 0, so the window height never depends on it).
	# CanvasView paints its own background and re-fits itself on its own resize.
	# A MarginContainer overlaps its children, so the Trace workspace (added last, hidden until used) covers the whole
	# column -- mode bar, canvas and dock -- while it is open, and a hidden child adds nothing to the minimum size.
	_shell._canvas_panel = MarginContainer.new()
	_shell._canvas_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shell._canvas_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_child(_shell._canvas_panel)
	var canvas_col := VBoxContainer.new()
	canvas_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas_col.add_theme_constant_override(&"separation", 0)
	_shell._canvas_panel.add_child(canvas_col)

	# Joins the toolbar's own exclusive ButtonGroup (as PaintPanel does) so one tool stays active app-wide.
	_shell._mode_bar = ModeBar.new(_shell._toolbar.button_group())
	canvas_col.add_child(_shell._mode_bar)

	_shell._canvas_host = Control.new()
	_shell._canvas_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shell._canvas_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shell._canvas_host.clip_contents = true
	canvas_col.add_child(_shell._canvas_host)

	# Every contextual panel lives in this ONE dock under the canvas (CONTEXT_DOCK.md); it hides itself while none is showing.
	_shell._context_dock = ContextDock.new()
	canvas_col.add_child(_shell._context_dock)

	_shell._canvas = CanvasView.new()
	_shell._canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shell._canvas_host.add_child(_shell._canvas)
	var saved_cell_px := Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CANVAS_CELL_PX, SettingsKeys.DEFAULT_CANVAS_CELL_PX)
	_shell._canvas_cell_px = saved_cell_px if saved_cell_px > 0 else SettingsKeys.DEFAULT_CANVAS_CELL_PX
	_shell._canvas.set_base_cell_px(float(_shell._canvas_cell_px))
	_shell._canvas.set_texture_resolver(_shell._tex_ws.library, _shell._tex_ws.baker)
	_shell._view_prefs.apply()


## Hands every operation page and options strip to the Context dock (CONTEXT_DOCK.md).
func attach_context_pages() -> void:
	_shell._curve.attach_ui(_shell._context_dock, _shell._ctx)
	_shell._svg_filter.attach_ui(_shell._context_dock, _shell._toolbar, _shell._ctx)
	_shell._grid_filter.attach_ui(_shell._context_dock, _shell._toolbar, _shell._ctx)
	_shell._simplify.attach_ui(_shell._context_dock, _shell._toolbar, _shell._ctx, _shell._op_scope)
	_shell._fit.attach_ui(_shell._context_dock, _shell._toolbar, _shell._ctx)
	_shell._trace.attach_ui(_shell._canvas_panel)
	_shell._focus.attach_ui(_shell._canvas_panel, _shell._ctx, _shell._layers_svc, _shell._tex_ws.library, _shell._tex_ws.baker, _shell._canvas_cell_px)
	_shell._outline.attach_ui(_shell._context_dock, _shell._ctx, _shell._op_scope)
	_shell._subtract.attach_ui(_shell._context_dock, _shell._toolbar, _shell._ctx, _shell._op_scope, _shell._target_pick)
	_shell._target_ops.attach_ui(_shell._context_dock, _shell._toolbar, _shell._ctx, _shell._op_scope, _shell._target_pick)
	_shell._svg_colors.attach_ui(_shell._context_dock, _shell._toolbar, _shell._ctx)


## The Layers dock column: Layers and SVG Nodes sections.
func build_layers_column(view: HBoxContainer) -> void:
	# Right dock: collapsible DockSections, each remembering its state via Settings.
	_shell._layers_col = build_dock_column(250)
	view.add_child(_shell._layers_col)
	# The grip lives inside the column (hidden with it by the ribbon toggle); dragging it sets the
	# column's width floor, which the Layers grid view reflows to (.claude/docs/LAYERS_PANEL.md).
	var right_hb := HBoxContainer.new()
	right_hb.add_theme_constant_override(&"separation", 0)
	_shell._layers_col.add_child(right_hb)
	right_hb.add_child(DockResizeHandle.new(_shell._layers_col, 250.0, "layers"))
	var right_vb := VBoxContainer.new()
	right_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_hb.add_child(right_vb)
	_shell._layers = LayersPanel.new()
	_shell._layers.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shell._grid_layers_section = DockSection.new("Layers", _shell._layers, true, true)
	right_vb.add_child(_shell._grid_layers_section)
	# The SVG kind's node tree shares this column, one section swapped for the other by
	# _apply_document_kind -- the two models have nothing in common to merge into one panel.
	_shell._svg_layers_section = DockSection.new("SVG Nodes", _shell._svg_tree.attach_ui(_shell._ctx), true, true)
	_shell._svg_layers_section.visible = false
	right_vb.add_child(_shell._svg_layers_section)


## The Textures column: recipe list and Reference image.
func build_textures_column(view: HBoxContainer) -> void:
	# Textures keeps its own column (it wants the width for thumbnails) as a DockSection, so the column collapses to its
	# header; Reference image sits at its bottom.
	_shell._textures_col = build_dock_column(160)  # floor only — width otherwise auto-fits content
	view.add_child(_shell._textures_col)
	var textures_vb := VBoxContainer.new()
	_shell._textures_col.add_child(textures_vb)
	# "Paint as Texture" trigger sits above the recipe list.
	textures_vb.add_child(_shell._paint.texture_bar)
	_shell._textures = TexturePanel.new()
	_shell._textures.embedded = true
	textures_vb.add_child(DockSection.new("Textures", _shell._textures, true, true, "textures_column"))
	_shell._ref.attach_ui(_shell._ctx)
	_shell._ref.toolbar_requested.connect(_shell._router.on_toolbar)
	textures_vb.add_child(DockSection.new("Reference image", _shell._ref.panel, false))


## One dock column's outer panel: a width floor and full-height stretch, shared by every column.
func build_dock_column(min_width: float) -> PanelContainer:
	var col := PanelContainer.new()
	col.custom_minimum_size = Vector2(min_width, 0)
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return col


## Applies each column's persisted visibility to itself and its ribbon button, once `_build_draw_view` has built the
## columns (the buttons come earlier, from `_build_file_bar`).
func wire_dock_column_toggles() -> void:
	var layers_shown := Settings.get_bool(SettingsKeys.SECTION_UI, StringName(SettingsKeys.UI_DOCK_COLUMN_VISIBLE_PREFIX + "layers"), true)
	_shell._layers_col.visible = layers_shown
	_shell._layers_col_btn.button_pressed = layers_shown
	# Textures defaults OFF (Layers stays on) — new-install starting state; any prior choice
	# a user already made is still respected via Settings.
	var textures_shown := Settings.get_bool(SettingsKeys.SECTION_UI, StringName(SettingsKeys.UI_DOCK_COLUMN_VISIBLE_PREFIX + "textures"), false)
	_shell._textures_col.visible = textures_shown
	_shell._textures_col_btn.button_pressed = textures_shown


func set_dock_column_visible(col: PanelContainer, shown: bool, slug: String) -> void:
	col.visible = shown
	Settings.set_bool(SettingsKeys.SECTION_UI, StringName(SettingsKeys.UI_DOCK_COLUMN_VISIBLE_PREFIX + slug), shown)


func on_layers_col_toggled() -> void:
	set_dock_column_visible(_shell._layers_col, _shell._layers_col_btn.button_pressed, "layers")


func on_textures_col_toggled() -> void:
	set_dock_column_visible(_shell._textures_col, _shell._textures_col_btn.button_pressed, "textures")


## The Textures workspace (ribbon-toggled): a node-graph editor for the active recipe plus its own recipe-list dock. Edits
## autosave into the game-wide TextureLibrary (TextureGraphEditor).
func build_textures_view() -> HBoxContainer:
	var view := HBoxContainer.new()
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_theme_constant_override(&"separation", 0)

	_shell._texture_graph = TextureGraphEditor.new()
	view.add_child(_shell._texture_graph)

	var right := build_dock_column(250)
	view.add_child(right)
	var right_vb := VBoxContainer.new()
	right.add_child(right_vb)
	_shell._textures_dock = TexturePanel.new()
	_shell._textures_dock.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vb.add_child(_shell._textures_dock)

	# Live preview of the recipe being edited, pinned below the recipe list — moved out of the graph
	# editor's header bar (see TextureGraphEditor.get_preview_control) so the toolbar stays compact.
	right_vb.add_child(ThemeProvider.make_divider())
	right_vb.add_child(ThemeProvider.make_header("Preview"))
	var preview_host := CenterContainer.new()
	preview_host.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	preview_host.add_child(_shell._texture_graph.get_preview_control())
	right_vb.add_child(preview_host)

	return view


func build_file_bar() -> PanelContainer:
	var bar := PanelContainer.new()
	var hb := HBoxContainer.new()
	bar.add_child(hb)

	var view_group := ButtonGroup.new()
	_shell._draw_btn = view_button("Draw", view_group, func() -> void: set_view(View.DRAW))
	_shell._draw_btn.button_pressed = true
	hb.add_child(_shell._draw_btn)
	_shell._tex_btn = view_button("Textures", view_group, func() -> void: set_view(View.TEXTURES))
	hb.add_child(_shell._tex_btn)
	hb.add_child(VSeparator.new())

	hb.add_child(file_button("New", _shell._new))
	hb.add_child(file_button("Import", _shell._open))
	hb.add_child(file_button("Open SVG", _shell._open_svg))
	hb.add_child(file_button("Paste as Grid", _shell._svg_import.paste_as_grid))
	hb.add_child(file_button("Save Copy", _shell._save_as))

	# Splitter separates the file actions above from Settings -- opens the single Settings popup
	# (General/Atlas Export/Display/Keyboard Shortcuts, each an expandable DockSection).
	hb.add_child(VSeparator.new())
	hb.add_child(file_button("Settings", _shell._settings.open))

	# Whole-column show / hide for the draw workspace's docks, centered by an expand-fill spacer either side; wired by
	# `_wire_dock_column_toggles` once the columns exist.
	hb.add_child(VSeparator.new())
	var col_spacer := Control.new()
	col_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(col_spacer)
	# Shared width floor: the pressed accent stylebox pads more than the normal one, so a button sized while unpressed
	# (Textures defaults to hidden) would clip its label once pressed.
	_shell._layers_col_btn = view_button("Layers", null, on_layers_col_toggled)
	_shell._layers_col_btn.custom_minimum_size.x = 92.0
	hb.add_child(_shell._layers_col_btn)
	_shell._textures_col_btn = view_button("Textures", null, on_textures_col_toggled)
	_shell._textures_col_btn.custom_minimum_size.x = 92.0
	hb.add_child(_shell._textures_col_btn)

	# Name + size sit at the far right; the size chip reads the document's computed export bounds (`_update_title`), never
	# the filename.
	var name_box := HBoxContainer.new()
	name_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_box.alignment = BoxContainer.ALIGNMENT_END
	name_box.add_theme_constant_override(&"separation", 8)
	_shell._size_label.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	name_box.add_child(_shell._size_label)
	name_box.add_child(_shell._name_label)
	hb.add_child(name_box)
	return bar


## A ribbon workspace-switch toggle — accent-highlighted when active, like ToolBar's tool buttons.
func view_button(text: String, group: ButtonGroup, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_group = group
	b.focus_mode = Control.FOCUS_NONE
	# Pad the accent style to match a normal button's text inset, so the active toggle's label keeps
	# the same width/position as the inactive one (no jump, no clipped "Draw" -> "Dra").
	var active := ThemeProvider.make_tool_active_style()
	active.content_margin_left = 10.0
	active.content_margin_right = 10.0
	active.content_margin_top = 4.0
	active.content_margin_bottom = 4.0
	b.add_theme_stylebox_override(&"pressed", active)
	b.add_theme_stylebox_override(&"hover_pressed", active)
	b.pressed.connect(cb)
	return b


## Switches between the Draw workspace and the Textures workspace; entering Textures with nothing loaded auto-loads the
## first library entry.
func set_view(view: int) -> void:
	_shell._draw_view.visible = view == View.DRAW
	_shell._textures_view.visible = view == View.TEXTURES
	_shell._draw_btn.button_pressed = view == View.DRAW
	_shell._tex_btn.button_pressed = view == View.TEXTURES
	if view == View.TEXTURES and not _shell._tex_ws.has_open_recipe() and _shell._tex_ws.library.size() > 0:
		_shell._tex_ws.edit_recipe(_shell._tex_ws.library.ids()[0])


func build_dialogs() -> void:
	var proj_filter := PackedStringArray(["*.svgart ; SVG Editor project"])
	_shell._save_dialog = make_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, "Save a copy", proj_filter)
	_shell._save_dialog.file_selected.connect(_shell._on_save_path)
	_shell._open_dialog = make_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, "Import .svgart file", proj_filter)
	_shell._open_dialog.file_selected.connect(_shell._on_open_path)
	var svg_filter := PackedStringArray(["*.svg ; Scalable Vector Graphics"])
	_shell._svg_open_dialog = make_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, "Open SVG file", svg_filter)
	_shell._svg_open_dialog.file_selected.connect(_shell._svg_import.open_path)


func make_file_dialog(mode: FileDialog.FileMode, title: String, filters: PackedStringArray) -> FileDialog:
	var fd := FileDialog.new()
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.file_mode = mode
	fd.title = title
	fd.filters = filters
	fd.use_native_dialog = false
	fd.size = Vector2i(900, 600)
	_shell.add_child(fd)
	return fd


func file_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b
