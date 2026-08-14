class_name TextureNodeUI
extends GraphNode
## One GraphNode built from a TextureGraph node entry + its TextureNodeTypes def: an output row
## (slot 0, right port), one row per input port (left port), then one row per param (an editable
## widget, no port). Row index == GraphEdit slot index, fixed order [output, input.., param..] —
## TextureGraphEditor relies on that order to map a connection's `to_port`/`from_port` back to a
## named input.

signal param_changed(node_id: int, param_name: StringName, value: Variant)

const PORT_COLORS := {
	TextureNodeTypes.PortType.FLOAT: Color(1.0, 0.88, 0.4),
	TextureNodeTypes.PortType.VEC2: Color(0.54, 0.71, 0.97),
	TextureNodeTypes.PortType.VEC4: Color(1.0, 0.5, 0.7),
}

var node_id: int = -1


const THUMB_SIZE := 64

var _thumb: TiledPreviewRect


func _init(entry: TextureGraph.NodeEntry) -> void:
	node_id = entry.id
	name = "n%d" % entry.id
	position_offset = entry.position
	var def := TextureNodeTypes.get_def(entry.type)
	title = def.label if def != null else String(entry.type)
	if def == null:
		return
	if def.description != "":
		tooltip_text = def.description

	# Row 0 (slot 0) holds both the "out" label and a live preview thumbnail of this node's own
	# output — kept in the existing output row rather than a new row above it, so every other
	# row's slot index (== child index, per this class's own port-mapping contract) stays put.
	var out_row := HBoxContainer.new()
	var out_label := Label.new()
	out_label.text = "out"
	out_row.add_child(out_label)
	_thumb = TiledPreviewRect.new(THUMB_SIZE)
	out_row.add_child(_thumb)
	add_child(out_row)
	set_slot(0, false, 0, Color.WHITE, true, def.output_type, _port_color(def.output_type))

	for input_def in def.inputs:
		var lbl := Label.new()
		lbl.text = String(input_def.name)
		add_child(lbl)
		var row := get_child_count() - 1
		set_slot(row, true, input_def.port_type, _port_color(input_def.port_type), false, 0, Color.WHITE)

	for pd in def.params:
		add_child(_make_param_row(pd, entry.params.get(pd.name, pd.default)))


## Pushes a freshly baked per-node preview texture into this node's thumbnail.
func set_preview(tex: Texture2D) -> void:
	_thumb.set_texture(tex)


static func _port_color(port_type: int) -> Color:
	return PORT_COLORS.get(port_type, Color.WHITE)


func _make_param_row(pd: TextureNodeTypes.ParamDef, value: Variant) -> Control:
	var row := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = String(pd.name)
	lbl.custom_minimum_size = Vector2(50, 0)
	if pd.description != "":
		lbl.tooltip_text = pd.description
	row.add_child(lbl)
	if pd.param_type == TextureNodeTypes.PortType.VEC4:
		var btn := ColorPickerButton.new()
		btn.color = value
		ColorPickerExtras.setup(btn.get_picker())
		btn.custom_minimum_size = Vector2(60, 0)
		btn.color_changed.connect(func(c: Color) -> void: param_changed.emit(node_id, pd.name, c))
		row.add_child(btn)
	else:
		# Slider for quick drag-to-explore, small SpinBox alongside for exact entry — kept in sync
		# both ways with a re-entrancy guard so neither's value_changed re-triggers the other.
		var slider := HSlider.new()
		slider.min_value = pd.min_value
		slider.max_value = pd.max_value
		slider.step = pd.step
		slider.value = value
		slider.custom_minimum_size = Vector2(80, 0)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var spin := SpinBox.new()
		spin.min_value = pd.min_value
		spin.max_value = pd.max_value
		spin.step = pd.step
		spin.value = value
		spin.custom_minimum_size = Vector2(56, 0)
		# A single-element array, not a bare bool: GDScript lambdas capture locals by value at
		# creation time, so two separate closures each get their own copy of a bare `var` — only a
		# shared reference type (Array/Dictionary/Object) lets both sides see the same flag.
		var syncing := [false]
		slider.value_changed.connect(func(v: float) -> void:
			if syncing[0]:
				return
			syncing[0] = true
			spin.value = v
			syncing[0] = false
			param_changed.emit(node_id, pd.name, v))
		spin.value_changed.connect(func(v: float) -> void:
			if syncing[0]:
				return
			syncing[0] = true
			slider.value = v
			syncing[0] = false
			param_changed.emit(node_id, pd.name, v))
		row.add_child(slider)
		row.add_child(spin)
	return row
