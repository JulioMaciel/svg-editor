extends "res://tests/framework/settings_test_case.gd"
## ShortcutMap: resolve key->action, conflict detection, rebind/reset, override-only
## persistence round-trip, and a guard that every ShortcutActions id has an editor_shell handler.

const _SAVE := KEY_S | KEY_MASK_CTRL
const _SAVE_AS := KEY_S | KEY_MASK_CTRL | KEY_MASK_SHIFT


# Deliberately mouse-only by default (no keybinding) -- see CLAUDE.md "Add tool's shapes are 5
# dedicated buttons" / DEVLOG for the shortcuts-removed-entirely-from-toolbar-buttons pass.
const _MOUSE_ONLY: Array[StringName] = [
	ShortcutActions.TOOL_ADD_TRIANGLE, ShortcutActions.TOOL_ADD_DIAMOND,
	ShortcutActions.TOOL_ADD_HEXAGON, ShortcutActions.TOOL_ADD_OCTAGON, ShortcutActions.TOOL_ADD_CIRCLE,
	ShortcutActions.TOOL_ADD_CAPSULE,
	ShortcutActions.TOOL_REFERENCE,
	ShortcutActions.SEL_SPLIT_FACE,
	ShortcutActions.SEL_MAKE_HOLE,
	ShortcutActions.SEL_RELEASE_HOLE,
	ShortcutActions.SEL_HULL_SHAPES,
	ShortcutActions.SEL_BRIDGE_SHAPES,
	ShortcutActions.SEL_GROW_SHAPES,
	ShortcutActions.MIRROR_SHAPE_LEFT_TO_RIGHT, ShortcutActions.MIRROR_SHAPE_RIGHT_TO_LEFT,
	ShortcutActions.MIRROR_SHAPE_TOP_TO_BOTTOM, ShortcutActions.MIRROR_SHAPE_BOTTOM_TO_TOP,
	ShortcutActions.FLIP_SHAPE_HORIZONTAL, ShortcutActions.FLIP_SHAPE_VERTICAL,
	ShortcutActions.MIRROR_CURVE_LEFT_TO_RIGHT, ShortcutActions.MIRROR_CURVE_RIGHT_TO_LEFT,
	ShortcutActions.MIRROR_CURVE_TOP_TO_BOTTOM, ShortcutActions.MIRROR_CURVE_BOTTOM_TO_TOP,
	ShortcutActions.TOOL_DUP_SCALE,
	ShortcutActions.VIEW_SHOW_TILE_GRID, ShortcutActions.VIEW_GRADIENT_ANGLE_SNAP,
]


func test_defaults_present_for_every_action() -> void:
	var sm := ShortcutMap.new()
	for action in ShortcutActions.order():
		if action in _MOUSE_ONLY:
			assert_true(sm.combos_for(action).is_empty(), "%s expected a mouse-only (empty) default" % action)
		else:
			assert_not_empty(sm.combos_for(action), "no default combo for %s" % action)


## Real bug (DEVLOG 2026-08-11 (8)): fast-nudge's Shift+WASD reused NUDGE_RIGHT's plain-D binding
## with Shift checked only at runtime inside _nudge -- but SEL_MAKE_SHAPE's own default was already
## Shift+D, an EXACT combo match that always wins dispatch (ShortcutMap.resolve is exact-combo,
## first-registered-wins), so Shift+D silently never reached _nudge at all: it built a new face out
## of whatever vertices happened to be selected instead of nudging them, corrupting geometry when
## that selection wasn't a single coherent shape. Guards every action's compiled-in DEFAULT combo is
## collision-free against every other action's -- the interactive rebind UI's own conflict() check
## (test_conflict_detection above) only guards a user's rebind, never the shipped defaults.
func test_defaults_have_no_cross_action_combo_collisions() -> void:
	var seen: Dictionary[int, StringName] = {}
	for action in ShortcutActions.defaults():
		for combo in ShortcutActions.defaults()[action]:
			var owner: StringName = seen.get(combo, &"")
			assert_true(owner == &"" or owner == action,
				"combo %d bound to both %s and %s" % [combo, owner, action])
			seen[combo] = action


func test_resolve_default_keys() -> void:
	var sm := ShortcutMap.new()
	assert_eq(sm.resolve(KEY_G), ShortcutActions.TOOL_PAINT)
	assert_eq(sm.resolve(KEY_1), ShortcutActions.MODE_VERTEX)
	assert_eq(sm.resolve(KEY_1 | KEY_MASK_ALT), ShortcutActions.VIEW_SHOW_VERTICES)  # Alt distinguishes it from MODE_VERTEX
	assert_eq(sm.resolve(KEY_2 | KEY_MASK_ALT), ShortcutActions.VIEW_SHOW_EDGES)
	assert_eq(sm.resolve(KEY_5 | KEY_MASK_ALT), ShortcutActions.VIEW_SHOW_CURVE_HANDLES)
	assert_eq(sm.resolve(_SAVE), ShortcutActions.FILE_SAVE)
	assert_eq(sm.resolve(_SAVE_AS), ShortcutActions.FILE_SAVE_AS)  # modifiers distinguish it
	assert_eq(sm.resolve(KEY_X), &"")  # unbound


func test_conflict_detection() -> void:
	var sm := ShortcutMap.new()
	assert_eq(sm.conflict(KEY_G, &""), ShortcutActions.TOOL_PAINT)
	assert_eq(sm.conflict(KEY_G, ShortcutActions.TOOL_PAINT), &"")  # excluded owner = no conflict
	assert_eq(sm.conflict(KEY_X, &""), &"")  # free key


func test_rebind_replaces_combos() -> void:
	var sm := ShortcutMap.new()
	sm.rebind(ShortcutActions.MODE_VERTEX, PackedInt32Array([KEY_Q]))
	assert_eq(sm.combos_for(ShortcutActions.MODE_VERTEX), [KEY_Q])
	assert_eq(sm.resolve(KEY_Q), ShortcutActions.MODE_VERTEX)
	assert_eq(sm.resolve(KEY_1), &"")  # old binding gone


func test_reset_and_reset_all() -> void:
	var sm := ShortcutMap.new()
	sm.rebind(ShortcutActions.FILE_SAVE, PackedInt32Array([KEY_W | KEY_MASK_CTRL]))
	sm.reset(ShortcutActions.FILE_SAVE)
	assert_eq(sm.combos_for(ShortcutActions.FILE_SAVE), [_SAVE])
	sm.rebind(ShortcutActions.TOOL_ADD_SQUARE, PackedInt32Array([KEY_Z]))
	sm.reset_all()
	assert_eq(sm.combos_for(ShortcutActions.TOOL_ADD_SQUARE), [KEY_Q])


func test_display_strings() -> void:
	var sm := ShortcutMap.new()
	assert_eq(sm.display_strings(ShortcutActions.FILE_SAVE), PackedStringArray(["Ctrl+S"]))
	assert_eq(sm.display_strings(ShortcutActions.TOOL_PAINT), PackedStringArray(["G"]))


func test_persistence_round_trip_overrides_only() -> void:
	var sm := ShortcutMap.new()
	sm.rebind(ShortcutActions.FILE_SAVE, PackedInt32Array([KEY_W | KEY_MASK_CTRL]))
	sm.save()
	var loaded := ShortcutMap.new()
	loaded.load()
	assert_eq(loaded.combos_for(ShortcutActions.FILE_SAVE), [KEY_W | KEY_MASK_CTRL])
	assert_eq(loaded.combos_for(ShortcutActions.FILE_OPEN), [KEY_O | KEY_MASK_CTRL])  # untouched = default


func test_reset_clears_persisted_override() -> void:
	var sm := ShortcutMap.new()
	sm.rebind(ShortcutActions.FILE_SAVE, PackedInt32Array([KEY_W | KEY_MASK_CTRL]))
	sm.save()
	sm.reset(ShortcutActions.FILE_SAVE)
	sm.save()
	var loaded := ShortcutMap.new()
	loaded.load()
	assert_eq(loaded.combos_for(ShortcutActions.FILE_SAVE), [_SAVE])  # default restored


func test_persistence_round_trip_full_unbind() -> void:
	var sm := ShortcutMap.new()
	sm.rebind(ShortcutActions.FILE_SAVE, PackedInt32Array())
	sm.save()
	var loaded := ShortcutMap.new()
	loaded.load()
	assert_true(loaded.combos_for(ShortcutActions.FILE_SAVE).is_empty())  # stays unbound, doesn't fall back to default
	assert_eq(loaded.resolve(_SAVE), &"")


func test_shell_dispatch_covers_every_action() -> void:
	var shell: Object = load("res://main/editor_shell.gd").new()
	var dispatch: Dictionary = shell._dispatcher.build()
	for action in ShortcutActions.order():
		assert_true(dispatch.has(action), "no dispatch handler for %s" % action)
	assert_eq(dispatch.size(), ShortcutActions.order().size())
	# Orphan member Labels (never added to a tree without _ready) — free explicitly.
	shell._name_label.free()
	shell._size_label.free()
	shell.free()


## Outline mode (key 0) owns the non-numpad 0; the curve-kind cycle it displaced moved to Shift+0.
func test_zero_is_outline_mode_and_shift_zero_cycles_the_curve_kind() -> void:
	var sm := ShortcutMap.new()
	assert_eq(sm.resolve(KEY_0), ShortcutActions.MODE_OUTLINE)
	assert_eq(sm.resolve(KEY_0 | KEY_MASK_SHIFT), ShortcutActions.CURVE_CYCLE_KIND)
	assert_eq(sm.resolve(KEY_KP_0), &"")  # the numpad 0 stays free
	assert_eq(ShortcutActions.label(ShortcutActions.MODE_OUTLINE), "Outline mode")
	assert_eq(ShortcutActions.category(ShortcutActions.MODE_OUTLINE), "Tools")
	assert_true(ShortcutActions.order().has(ShortcutActions.MODE_OUTLINE))
	assert_false(ShortcutActions.order().has(&"layer_outline"))  # the old toggle ids are gone
	assert_false(ShortcutActions.order().has(&"sel_outline"))


func test_outline_mode_key_survives_a_rebind_round_trip() -> void:
	var sm := ShortcutMap.new()
	sm.rebind(ShortcutActions.MODE_OUTLINE, PackedInt32Array([KEY_L | KEY_MASK_ALT]))
	sm.save()
	var sm2 := ShortcutMap.new()
	sm2.load()
	assert_eq(sm2.resolve(KEY_L | KEY_MASK_ALT), ShortcutActions.MODE_OUTLINE)
	assert_eq(sm2.resolve(KEY_0), &"")


func test_standard_editor_keys_are_bound_by_default() -> void:
	var sm := ShortcutMap.new()
	assert_eq(sm.resolve(KEY_A | KEY_MASK_CTRL), ShortcutActions.SEL_ALL)
	assert_eq(sm.resolve(KEY_F), ShortcutActions.VIEW_FRAME_SELECTION)
	assert_eq(sm.resolve(KEY_0 | KEY_MASK_CTRL), ShortcutActions.VIEW_FIT)
	assert_eq(sm.resolve(KEY_EQUAL | KEY_MASK_CTRL), ShortcutActions.VIEW_ZOOM_IN)
	assert_eq(sm.resolve(KEY_MINUS | KEY_MASK_CTRL), ShortcutActions.VIEW_ZOOM_OUT)
	assert_eq(sm.resolve(KEY_4 | KEY_MASK_ALT), ShortcutActions.VIEW_SHOW_GRID)
	assert_eq(sm.resolve(KEY_6 | KEY_MASK_ALT), ShortcutActions.VIEW_SHOW_SEAMS)
	assert_eq(sm.resolve(KEY_LEFT), ShortcutActions.NUDGE_LEFT)
	assert_eq(sm.resolve(KEY_DOWN | KEY_MASK_SHIFT), ShortcutActions.NUDGE_DOWN)
	assert_eq(sm.resolve(KEY_KP_ENTER), ShortcutActions.GESTURE_CONFIRM)
