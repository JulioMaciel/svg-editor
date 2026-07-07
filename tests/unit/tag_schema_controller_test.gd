extends "res://tests/framework/node_test_case.gd"
## TagSchemaController: mutations reach the schema, emit the right cascade signals, and destructive
## edits (delete/rename) flush the autosave immediately rather than waiting on the debounce timer.
## Uses an isolated Settings config (node_test_case) AND a throwaway schema path (never the real
## stronghold tag_schema.json).

const _TEST_PATH := "user://test_tag_schema_controller.json"


func after_test() -> void:
	if FileAccess.file_exists(_TEST_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_TEST_PATH))
	super.after_test()


func _make() -> Dictionary:
	Settings.set_string(SettingsKeys.SECTION_TAGS, SettingsKeys.TAG_SCHEMA_PATH, _TEST_PATH)
	var panel := TagsPanel.new()
	_mount(panel)
	var popup_host := Node.new()
	_mount(popup_host)
	var ctl := TagSchemaController.new(1000.0)
	_mount(ctl)
	ctl.setup(panel, popup_host)
	return {"ctl": ctl, "panel": panel}


func test_setup_populates_empty_schema() -> void:
	var s := _make()
	var ctl: TagSchemaController = s["ctl"]
	assert_not_null(ctl.schema)
	assert_empty(ctl.schema.keys())


func test_new_key_adds_and_opens_editor() -> void:
	var s := _make()
	var ctl: TagSchemaController = s["ctl"]
	ctl._new_key()
	assert_eq(ctl.schema.keys().size(), 1)


func test_open_editor_ignores_unknown_key() -> void:
	var s := _make()
	var ctl: TagSchemaController = s["ctl"]
	ctl.open_editor("missing")  # must not crash
	assert_eq(ctl._editing_key, "")


func test_delete_key_emits_signal_and_flushes_immediately() -> void:
	var s := _make()
	var ctl: TagSchemaController = s["ctl"]
	ctl.schema.add_key("facing")
	var seen: Array[String] = []
	ctl.key_removed.connect(func(k: String) -> void: seen.append(k))
	ctl._on_key_delete_requested("facing")
	assert_false(ctl.schema.has_key("facing"))
	assert_eq(seen, ["facing"])
	assert_true(FileAccess.file_exists(_TEST_PATH))  # flushed now, not waiting on the 1000s debounce


func test_rename_key_emits_signal_and_flushes_immediately() -> void:
	var s := _make()
	var ctl: TagSchemaController = s["ctl"]
	ctl.schema.add_key("facing")
	var seen: Array = []
	ctl.key_renamed.connect(func(old_key: String, new_key: String) -> void: seen.append([old_key, new_key]))
	ctl._on_key_rename_requested("facing", "direction")
	assert_true(ctl.schema.has_key("direction"))
	assert_eq(seen, [["facing", "direction"]])
	assert_true(FileAccess.file_exists(_TEST_PATH))


func test_rename_key_rejecting_duplicate_does_not_emit() -> void:
	var s := _make()
	var ctl: TagSchemaController = s["ctl"]
	ctl.schema.add_key("facing")
	ctl.schema.add_key("equip")
	var seen: Array = []
	ctl.key_renamed.connect(func(_a: String, _b: String) -> void: seen.append(true))
	ctl._on_key_rename_requested("facing", "equip")
	assert_true(ctl.schema.has_key("facing"))
	assert_empty(seen)


func test_add_value_reflects_in_schema() -> void:
	var s := _make()
	var ctl: TagSchemaController = s["ctl"]
	ctl.schema.add_key("facing")
	ctl.open_editor("facing")
	ctl._on_value_add_requested("north")
	assert_has(Array(ctl.schema.values_for("facing")), "north")


func test_delete_value_emits_signal_and_flushes_immediately() -> void:
	var s := _make()
	var ctl: TagSchemaController = s["ctl"]
	ctl.schema.add_key("facing")
	ctl.schema.add_value("facing", "north")
	ctl.open_editor("facing")
	var seen: Array = []
	ctl.value_removed.connect(func(key: String, value: String) -> void: seen.append([key, value]))
	ctl._on_value_delete_requested("north")
	assert_false(ctl.schema.values_for("facing").has("north"))
	assert_eq(seen, [["facing", "north"]])
	assert_true(FileAccess.file_exists(_TEST_PATH))


func test_add_value_for_key_reflects_in_schema_and_refreshes_panel() -> void:
	var s := _make()
	var ctl: TagSchemaController = s["ctl"]
	var panel: TagsPanel = s["panel"]
	ctl.schema.add_key("facing")
	assert_true(ctl.add_value_for_key("facing", "north"))
	assert_has(Array(ctl.schema.values_for("facing")), "north")
	assert_eq(panel._list.get_child_count(), 1)  # panel.refresh() ran


func test_add_value_for_key_rejects_duplicate_without_side_effects() -> void:
	var s := _make()
	var ctl: TagSchemaController = s["ctl"]
	ctl.schema.add_key("facing")
	ctl.schema.add_value("facing", "north")
	assert_false(ctl.add_value_for_key("facing", "north"))
	assert_eq(ctl.schema.values_for("facing").size(), 1)


func test_add_key_with_value_creates_key_and_value_and_refreshes_panel() -> void:
	var s := _make()
	var ctl: TagSchemaController = s["ctl"]
	var panel: TagsPanel = s["panel"]
	assert_true(ctl.add_key_with_value("equip", "sword"))
	assert_has(Array(ctl.schema.keys()), "equip")
	assert_has(Array(ctl.schema.values_for("equip")), "sword")
	assert_eq(panel._list.get_child_count(), 1)  # panel.refresh() ran


func test_add_key_with_value_allows_empty_value() -> void:
	var s := _make()
	var ctl: TagSchemaController = s["ctl"]
	assert_true(ctl.add_key_with_value("equip", ""))
	assert_has(Array(ctl.schema.keys()), "equip")
	assert_empty(ctl.schema.values_for("equip"))


func test_add_key_with_value_rejects_duplicate_key_without_side_effects() -> void:
	var s := _make()
	var ctl: TagSchemaController = s["ctl"]
	ctl.schema.add_key("equip")
	assert_false(ctl.add_key_with_value("equip", "sword"))
	assert_empty(ctl.schema.values_for("equip"))


func test_value_rename_requested_emits_signal_and_flushes_immediately() -> void:
	var s := _make()
	var ctl: TagSchemaController = s["ctl"]
	ctl.schema.add_key("facing")
	ctl.schema.add_value("facing", "north")
	ctl.open_editor("facing")
	var seen: Array = []
	ctl.value_renamed.connect(func(key: String, old_value: String, new_value: String) -> void: seen.append([key, old_value, new_value]))
	ctl._on_value_rename_requested("north", "up")
	assert_has(Array(ctl.schema.values_for("facing")), "up")
	assert_eq(seen, [["facing", "north", "up"]])
	assert_true(FileAccess.file_exists(_TEST_PATH))


func test_value_rename_requested_rejecting_duplicate_does_not_emit() -> void:
	var s := _make()
	var ctl: TagSchemaController = s["ctl"]
	ctl.schema.add_key("facing")
	ctl.schema.add_value("facing", "north")
	ctl.schema.add_value("facing", "south")
	ctl.open_editor("facing")
	var seen: Array = []
	ctl.value_renamed.connect(func(_k: String, _o: String, _n: String) -> void: seen.append(true))
	ctl._on_value_rename_requested("north", "south")
	assert_has(Array(ctl.schema.values_for("facing")), "north")
	assert_empty(seen)
