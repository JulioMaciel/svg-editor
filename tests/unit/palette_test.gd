extends "res://tests/framework/test_case.gd"
## Palette: add/remove/rename/get color, JSON round trip, texture/border id shortlist round trip.
## Cross-canvas re-resolve on edit lives on AssetDocument (see asset_document_test.gd), since only
## it can see every canvas — Palette itself just holds the entries.


func test_add_color_assigns_sequential_ids_and_default_name() -> void:
	var p := Palette.new()
	var a := p.add_color("", Color.RED)
	var b := p.add_color("", Color.BLUE)
	assert_eq(a.id, 0)
	assert_eq(b.id, 1)
	assert_eq(a.name, "Color 1")
	assert_eq(b.name, "Color 2")


func test_add_color_with_explicit_name() -> void:
	var p := Palette.new()
	var e := p.add_color("wood", Color.RED)
	assert_eq(e.name, "wood")


func test_get_color_returns_null_for_missing_id() -> void:
	var p := Palette.new()
	assert_null(p.get_color(99))
	assert_false(p.has_color(99))


func test_remove_color() -> void:
	var p := Palette.new()
	var e := p.add_color("wood", Color.RED)
	p.remove_color(e.id)
	assert_null(p.get_color(e.id))


func test_rename_color() -> void:
	var p := Palette.new()
	var e := p.add_color("wood", Color.RED)
	p.rename_color(e.id, "dark_wood")
	assert_eq(p.get_color(e.id).name, "dark_wood")


func test_set_color_updates_entry_only() -> void:
	var p := Palette.new()
	var e := p.add_color("wood", Color.RED)
	p.set_color(e.id, Color.GREEN)
	assert_eq(p.get_color(e.id).color, Color.GREEN)


func test_json_round_trip() -> void:
	var p := Palette.new()
	p.add_color("wood", Color(0.4, 0.2, 0.1, 1.0))
	p.add_color("trim", Color.BLUE)
	p.texture_recipe_ids = [3, 7]
	p.border_style_ids = [1]
	var p2 := Palette.new()
	p2.from_json(p.to_json())
	assert_eq(p2.colors.size(), 2)
	assert_eq(p2.colors[0].name, "wood")
	assert_eq(p2.colors[1].name, "trim")
	assert_eq(p2.texture_recipe_ids, [3, 7])
	assert_eq(p2.border_style_ids, [1])


func test_missing_keys_default_to_empty() -> void:
	var p := Palette.new()
	p.from_json({})
	assert_eq(p.colors.size(), 0)
	assert_eq(p.texture_recipe_ids.size(), 0)
	assert_eq(p.border_style_ids.size(), 0)
