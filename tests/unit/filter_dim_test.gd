extends "res://tests/framework/test_case.gd"
## FilterDim.outside: Isolate dims the pinned scope's rows that are not kept.


func _rows(ids: Array[int]) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for id in ids:
		rows.append({"id": id})
	return rows


func test_outside_returns_the_rows_not_kept() -> void:
	var dim := FilterDim.outside(_rows([1, 2, 3, 4]), PackedInt32Array([2, 4]))
	assert_eq(dim, PackedInt32Array([1, 3]))


func test_keeping_everything_dims_nothing() -> void:
	assert_true(FilterDim.outside(_rows([1, 2]), PackedInt32Array([1, 2, 9])).is_empty())


func test_keeping_nothing_dims_every_row() -> void:
	assert_eq(FilterDim.outside(_rows([5, 6]), PackedInt32Array()), PackedInt32Array([5, 6]))
