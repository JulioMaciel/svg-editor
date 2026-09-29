extends "res://tests/framework/node_test_case.gd"
## LayersViewBar: the Layers panel's List / Grid toggle, tile Size and Cols -- persisted on commit.


func test_defaults_to_list_with_size_and_cols_hidden() -> void:
	var bar := LayersViewBar.new()
	_mount(bar)
	assert_false(bar.is_grid())
	assert_eq(bar.tile_size(), SettingsKeys.DEFAULT_LAYERS_TILE_SIZE)
	assert_eq(bar.columns(), 0)
	assert_false(bar.slider().visible)


func test_switching_to_grid_shows_the_controls_emits_and_persists() -> void:
	var bar := LayersViewBar.new()
	_mount(bar)
	var fired: Array[int] = []
	bar.changed.connect(func() -> void: fired.append(1))
	bar.set_mode(LayersViewBar.Mode.GRID)
	assert_true(bar.is_grid())
	assert_true(bar.slider().visible)
	assert_eq(fired.size(), 1)
	assert_eq(Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_VIEW_MODE, -1), LayersViewBar.Mode.GRID)
	bar.set_mode(LayersViewBar.Mode.GRID)
	assert_eq(fired.size(), 1)  # re-picking the current view is a no-op


func test_a_new_bar_restores_the_persisted_view() -> void:
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_VIEW_MODE, LayersViewBar.Mode.GRID)
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_SIZE, 80)
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_COLUMNS, 3)
	var bar := LayersViewBar.new()
	assert_true(bar.is_grid())
	assert_eq(bar.tile_size(), 80)
	assert_eq(bar.columns(), 3)
	bar.free()


## The wheel over the Size slider scrolls the dock instead: each notch would otherwise be a commit
## (three Settings disk saves).
func test_the_size_slider_ignores_the_wheel() -> void:
	var bar := LayersViewBar.new()
	_mount(bar)
	assert_false(bar.slider().scrollable)


## A fixed column count sizes tiles from the width, so the Size slider stops meaning anything.
func test_fixed_columns_grey_out_the_size_slider() -> void:
	var bar := LayersViewBar.new()
	_mount(bar)
	bar.set_mode(LayersViewBar.Mode.GRID)
	assert_true(bar.slider().editable)
	bar.set_columns(4)
	assert_eq(bar.columns(), 4)
	assert_false(bar.slider().editable)
	assert_eq(Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_COLUMNS, -1), 4)
	bar.set_columns(0)
	assert_true(bar.slider().editable)


## A slider drag reflows live but writes Settings (a disk save) only on release.
func test_a_size_drag_emits_live_and_persists_on_release() -> void:
	var bar := LayersViewBar.new()
	_mount(bar)
	bar.set_mode(LayersViewBar.Mode.GRID)
	var fired: Array[int] = []
	bar.changed.connect(func() -> void: fired.append(1))
	bar.slider().drag_started.emit()
	bar.slider().value = 100
	assert_eq(bar.tile_size(), 100)
	assert_eq(fired.size(), 1)
	assert_eq(Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_SIZE, -1), SettingsKeys.DEFAULT_LAYERS_TILE_SIZE)
	bar.slider().drag_ended.emit(true)
	assert_eq(Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_SIZE, -1), 100)


func test_the_relative_toggle_is_grid_only_and_persists() -> void:
	var bar := LayersViewBar.new()
	_mount(bar)
	assert_false(bar._rel_btn.visible)
	bar.set_mode(LayersViewBar.Mode.GRID)
	assert_true(bar._rel_btn.visible)
	var fired: Array[int] = []
	bar.changed.connect(func() -> void: fired.append(1))
	bar.set_relative(true)
	assert_true(bar.is_relative())
	assert_eq(fired.size(), 1)
	assert_true(Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_RELATIVE, false))


## Ctrl+wheel steps: Size on Auto, the column count when fixed -- live, committed once per burst.
func test_step_resizes_live_and_commits_once_per_burst() -> void:
	var bar := LayersViewBar.new()
	_mount(bar)
	bar.set_mode(LayersViewBar.Mode.GRID)
	var fired: Array[int] = []
	bar.changed.connect(func() -> void: fired.append(1))
	var before := bar.tile_size()
	bar.step(1)
	bar.step(1)
	assert_eq(bar.tile_size(), before + 2 * LayersViewBar.SIZE_STEP)
	assert_eq(fired.size(), 2)
	assert_true(bar.step_pending())
	assert_eq(Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_SIZE, -1), SettingsKeys.DEFAULT_LAYERS_TILE_SIZE)
	bar._step_timer.timeout.emit()
	assert_eq(Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_SIZE, -1), before + 2 * LayersViewBar.SIZE_STEP)
	bar.set_columns(4)
	bar.step(1)  # bigger tiles = one column fewer
	assert_eq(bar.columns(), 3)


func test_step_does_nothing_in_the_list_view() -> void:
	var bar := LayersViewBar.new()
	_mount(bar)
	var before := bar.tile_size()
	bar.step(1)
	assert_eq(bar.tile_size(), before)


func test_the_filter_and_expand_buttons_emit() -> void:
	var bar := LayersViewBar.new()
	_mount(bar)
	var texts: Array[String] = []
	var opens: Array[bool] = []
	bar.filter_changed.connect(func(t: String) -> void: texts.append(t))
	bar.expand_all_requested.connect(func(open: bool) -> void: opens.append(open))
	bar.set_filter("eye")
	assert_eq(texts, ["eye"])
	assert_eq(bar.filter_text(), "eye")
	bar.expand_all_requested.emit(true)
	assert_eq(opens, [true])
