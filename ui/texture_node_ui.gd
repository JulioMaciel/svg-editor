class_name TextureNodeUI
extends GraphNode
## One GraphNode built from a TextureGraph node entry + its TextureNodeTypes def: an output row
## (slot 0, right port), one row per input port (left port), then one row per param (an editable
## widget, no port). Row index == GraphEdit slot index, fixed order [output, input.., param..] —
## TextureEditorDialog relies on that order to map a connection's `to_port`/`from_port` back to a
## named input.

signal param_changed(node_id: int, param_name: StringName, value: Variant)

const PORT_COLORS := {
	TextureNodeTypes.PortType.FLOAT: Color(1.0, 0.88, 0.4),
	TextureNodeTypes.PortType.VEC2: Color(0.54, 0.71, 0.97),
	TextureNodeTypes.PortType.VEC4: Color(1.0, 0.5, 0.7),
}

var node_id: int = -1


func _init(entry: TextureGraph.NodeEntry) -> void:
	node_id = entry.id
	name = "n%d" % entry.id
	position_offset = entry.position
	var def := TextureNodeTypes.get_def(entry.type)
	title = def.label if def != null else String(entry.type)
	if def == null:
		return

	var out_label := Label.new()
	out_label.text = "out"
	out_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(out_label)
	set_slot(0, false, 0, Color.WHITE, true, def.output_type, _port_color(def.output_type))

	for input_def in def.inputs:
		var lbl := Label.new()
		lbl.text = String(input_def.name)
		add_child(lbl)
		var row := get_child_count() - 1
		set_slot(row, true, input_def.port_type, _port_color(input_def.port_type), false, 0, Color.WHITE)

	for pd in def.params:
		add_child(_make_param_row(pd, entry.params.get(pd.name, pd.default)))


static func _port_color(port_type: int) -> Color:
	return PORT_COLORS.get(port_type, Color.WHITE)


func _make_param_row(pd: TextureNodeTypes.ParamDef, value: Variant) -> Control:
	var row := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = String(pd.name)
	lbl.custom_minimum_size = Vector2(50, 0)
	row.add_child(lbl)
	if pd.param_type == TextureNodeTypes.PortType.VEC4:
		var btn := ColorPickerButton.new()
		btn.color = value
		btn.edit_alpha = true
		btn.custom_minimum_size = Vector2(60, 0)
		btn.color_changed.connect(func(c: Color) -> void: param_changed.emit(node_id, pd.name, c))
		row.add_child(btn)
	else:
		var spin := SpinBox.new()
		spin.min_value = -1000.0
		spin.max_value = 1000.0
		spin.step = 0.01
		spin.value = value
		spin.custom_minimum_size = Vector2(70, 0)
		spin.value_changed.connect(func(v: float) -> void: param_changed.emit(node_id, pd.name, v))
		row.add_child(spin)
	return row
