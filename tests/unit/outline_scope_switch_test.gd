extends "res://tests/framework/node_test_case.gd"
## OutlineScopeSwitch -- the Shape | Layer switch of the Outline page's title bar: one lit button, `scope_picked` on a
## press, a silent `set_scope`. See .claude/docs/OUTLINE.md.


func _press(b: Button) -> void:
	b.button_pressed = true
	b.emit_signal("pressed")


func test_it_starts_on_the_scope_it_is_given() -> void:
	var s := OutlineScopeSwitch.new()
	_mount(s)
	assert_eq(s.scope(), OutlineScopeSwitch.Scope.SHAPE)
	assert_true(s.scope_button(OutlineScopeSwitch.Scope.SHAPE).button_pressed)
	assert_false(s.scope_button(OutlineScopeSwitch.Scope.LAYER).button_pressed)
	var l := OutlineScopeSwitch.new(OutlineScopeSwitch.Scope.LAYER)
	_mount(l)
	assert_eq(l.scope(), OutlineScopeSwitch.Scope.LAYER)
	assert_true(l.scope_button(OutlineScopeSwitch.Scope.LAYER).button_pressed)


func test_a_press_emits_scope_picked() -> void:
	var s := OutlineScopeSwitch.new()
	_mount(s)
	var got: Array[int] = []
	s.scope_picked.connect(func(v: int) -> void: got.append(v))
	_press(s.scope_button(OutlineScopeSwitch.Scope.LAYER))
	assert_eq(got, [OutlineScopeSwitch.Scope.LAYER])


func test_set_scope_lights_one_button_without_emitting() -> void:
	var s := OutlineScopeSwitch.new()
	_mount(s)
	var got: Array[int] = []
	s.scope_picked.connect(func(v: int) -> void: got.append(v))
	s.set_scope(OutlineScopeSwitch.Scope.LAYER)
	assert_empty(got)
	assert_eq(s.scope(), OutlineScopeSwitch.Scope.LAYER)
	assert_true(s.scope_button(OutlineScopeSwitch.Scope.LAYER).button_pressed)
	assert_false(s.scope_button(OutlineScopeSwitch.Scope.SHAPE).button_pressed)
	s.set_scope(OutlineScopeSwitch.Scope.SHAPE)
	assert_true(s.scope_button(OutlineScopeSwitch.Scope.SHAPE).button_pressed)
