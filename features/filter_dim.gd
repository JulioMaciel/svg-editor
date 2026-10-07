class_name FilterDim
extends RefCounted
## Isolate's dim set for the Filter / Colors pages: the pinned scope's row ids that are NOT in `keep`
## (matched, or suggested). App-only canvas view state -- no document field, no undo entry.


static func outside(rows: Array[Dictionary], keep: PackedInt32Array) -> PackedInt32Array:
	var keep_set: Dictionary[int, bool] = {}
	for id in keep:
		keep_set[id] = true
	var dim := PackedInt32Array()
	for row in rows:
		var id := int(row["id"])
		if not keep_set.has(id):
			dim.append(id)
	return dim
