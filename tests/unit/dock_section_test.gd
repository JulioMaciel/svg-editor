extends "res://tests/framework/node_test_case.gd"
## DockSection: expand/collapse toggling content visibility, header arrow text, size-flag
## propagation for expand_when_open sections, Settings persistence + restore, toggled emission.


func _section(title := "Layers", default_expanded := true, expand_when_open := false) -> DockSection:
	var content := Control.new()
	content.name = "Content"
	var s := DockSection.new(title, content, default_expanded, expand_when_open)
	_mount(s)
	return s


func _content_of(s: DockSection) -> Control:
	return s.get_node("Content")


func test_default_expanded_shows_content() -> void:
	var s := _section()
	assert_true(s.is_expanded())
	assert_true(_content_of(s).visible)


func test_default_collapsed_hides_content() -> void:
	var s := _section("Preview", false)
	assert_false(s.is_expanded())
	assert_false(_content_of(s).visible)


func test_set_expanded_toggles_content_and_arrow() -> void:
	var s := _section()
	s.set_expanded(false)
	assert_false(_content_of(s).visible)
	assert_contains(s._header.text, "▸")
	s.set_expanded(true)
	assert_true(_content_of(s).visible)
	assert_contains(s._header.text, "▾")


func test_expand_when_open_drives_size_flags() -> void:
	var s := _section("Layers", true, true)
	assert_eq(s.size_flags_vertical, Control.SIZE_EXPAND_FILL)
	s.set_expanded(false)
	assert_eq(s.size_flags_vertical, Control.SIZE_SHRINK_BEGIN)


func test_state_persists_across_instances() -> void:
	var s := _section("Textures", true)
	s.set_expanded(false)
	var again := _section("Textures", true)  # default says expanded, but Settings remembers collapsed
	assert_false(again.is_expanded())


func test_toggled_emitted_on_header_press() -> void:
	var s := _section()
	var got: Array = []
	s.toggled.connect(func(on: bool) -> void: got.append(on))
	s._header.pressed.emit()
	assert_eq(got, [false])


func test_add_header_control_appends_to_header_row_without_touching_text() -> void:
	var s := _section()
	var extra := CheckBox.new()
	s.add_header_control(extra)
	assert_true(extra in s._header_row.get_children())
	assert_contains(s._header.text, "Layers")


func test_set_subtitle_appends_to_header_and_clears() -> void:
	var s := _section("Borders")
	s.set_subtitle("Outline")
	assert_contains(s._header.text, "Borders — Outline")
	s.set_subtitle("")
	assert_false(s._header.text.contains("—"))
	assert_contains(s._header.text, "Borders")


func test_set_subtitle_matching_title_shows_bare_title() -> void:
	var s := _section("Outline")
	s.set_subtitle("Outline")
	assert_false(s._header.text.contains("—"))
	assert_contains(s._header.text, "Outline")
