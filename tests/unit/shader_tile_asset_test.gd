extends "res://tests/framework/test_case.gd"
## ShaderTileAsset: plain fields + JSON round-trip.


func test_json_round_trip() -> void:
	var a := ShaderTileAsset.new(3, "Rubble", ShaderTileGrid.new(4, 5), true)
	a.grid.set_cell(1, 1, ShaderTileCell.new(ShaderTileCell.Shape.CIRCLE, 0.5, 0.5))
	var a2 := ShaderTileAsset.from_json(a.to_json())
	assert_eq(a2.id, 3)
	assert_eq(a2.name, "Rubble")
	assert_eq(a2.grid.width, 4)
	assert_eq(a2.grid.height, 5)
	assert_eq(a2.grid.cell(1, 1).shape, ShaderTileCell.Shape.CIRCLE)
	assert_true(a2.tiling)


func test_json_round_trip_non_tiling() -> void:
	var a := ShaderTileAsset.new(1, "Creature", ShaderTileGrid.new(4, 4), false)
	var a2 := ShaderTileAsset.from_json(a.to_json())
	assert_false(a2.tiling)


func test_from_json_defaults_on_missing_fields() -> void:
	var a := ShaderTileAsset.from_json({})
	assert_eq(a.id, 0)
	assert_eq(a.name, "")
	assert_eq(a.grid.width, 8)
	assert_eq(a.grid.height, 8)


func test_from_json_defaults_tiling_true_for_legacy_files() -> void:
	var a := ShaderTileAsset.from_json({})
	assert_true(a.tiling)


func test_default_grid_is_not_null() -> void:
	var a := ShaderTileAsset.new(1, "Test")
	assert_not_null(a.grid)


func test_default_tiling_is_false() -> void:
	var a := ShaderTileAsset.new(1, "Test")
	assert_false(a.tiling)
