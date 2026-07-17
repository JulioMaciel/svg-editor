extends "res://tests/framework/test_case.gd"
## MosaicAsset: plain fields + JSON round-trip.


func test_json_round_trip() -> void:
	var a := MosaicAsset.new(3, "Rubble", MosaicGrid.new(4, 5))
	a.grid.set_cell(1, 1, MosaicCell.new(MosaicCell.Shape.CIRCLE, 0.5, 0.5))
	var a2 := MosaicAsset.from_json(a.to_json())
	assert_eq(a2.id, 3)
	assert_eq(a2.name, "Rubble")
	assert_eq(a2.grid.width, 4)
	assert_eq(a2.grid.height, 5)
	assert_eq(a2.grid.cell(1, 1).shape, MosaicCell.Shape.CIRCLE)


func test_from_json_defaults_on_missing_fields() -> void:
	var a := MosaicAsset.from_json({})
	assert_eq(a.id, 0)
	assert_eq(a.name, "")
	assert_eq(a.grid.width, 8)
	assert_eq(a.grid.height, 8)


func test_default_grid_is_not_null() -> void:
	var a := MosaicAsset.new(1, "Test")
	assert_not_null(a.grid)
