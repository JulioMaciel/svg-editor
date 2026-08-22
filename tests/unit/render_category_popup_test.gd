extends "res://tests/framework/node_test_case.gd"
## RenderCategoryPopup: edit() seeds the right button state; toggling a category re-clicks it off;
## Creature reveals the facing controls; only explicit Confirm commits -- Cancel AND simulated
## click-outside (hide() with no Confirm) both cancel, the deliberate deviation from ColorEditPopup's
## own "click-outside commits" behavior (see this popup's own class doc for why). No family field --
## a creature's grouping family is derived from its own asset name at codegen time, not edited here.


func _popup() -> RenderCategoryPopup:
	var p := RenderCategoryPopup.new()
	_mount(p)
	return p


func test_edit_seeds_category_and_shows_creature_box_only_for_creature() -> void:
	var p := _popup()
	p.edit(AssetClassNaming.RENDER_CATEGORY_CREATURE, "n")
	assert_true((p._category_buttons[AssetClassNaming.RENDER_CATEGORY_CREATURE] as Button).button_pressed)
	assert_true(p._creature_box.visible)
	assert_true((p._facing_buttons[AssetClassNaming.FACING_N] as Button).button_pressed)


func test_edit_seeds_variant_spin_value() -> void:
	var p := _popup()
	p.edit(AssetClassNaming.RENDER_CATEGORY_CREATURE, "n", 3)
	assert_eq(int(p._variant_spin.value), 3)


func test_edit_non_creature_hides_creature_box() -> void:
	var p := _popup()
	p.edit(AssetClassNaming.RENDER_CATEGORY_PROP, "")
	assert_false(p._creature_box.visible)
	assert_true((p._category_buttons[AssetClassNaming.RENDER_CATEGORY_PROP] as Button).button_pressed)


func test_confirm_emits_committed_with_chosen_category() -> void:
	var p := _popup()
	p.edit("", "")
	var got: Array = []
	p.committed.connect(func(cat: String, fac: String, vc: int) -> void: got.append([cat, fac, vc]))
	p._on_category_pressed(AssetClassNaming.RENDER_CATEGORY_PROP)
	p._on_confirm_pressed()
	assert_eq(got.size(), 1)
	assert_eq(String(got[0][0]), AssetClassNaming.RENDER_CATEGORY_PROP)
	assert_eq(String(got[0][1]), "")
	assert_eq(int(got[0][2]), 0)


func test_confirm_creature_emits_facing() -> void:
	var p := _popup()
	p.edit("", "")
	var got: Array = []
	p.committed.connect(func(cat: String, fac: String, vc: int) -> void: got.append([cat, fac, vc]))
	p._on_category_pressed(AssetClassNaming.RENDER_CATEGORY_CREATURE)
	p._on_facing_pressed(AssetClassNaming.FACING_E)
	p._on_confirm_pressed()
	assert_eq(got.size(), 1)
	assert_eq(String(got[0][0]), AssetClassNaming.RENDER_CATEGORY_CREATURE)
	assert_eq(String(got[0][1]), AssetClassNaming.FACING_E)
	assert_eq(int(got[0][2]), 1)  # default variant count


func test_confirm_creature_emits_variant_count() -> void:
	var p := _popup()
	p.edit(AssetClassNaming.RENDER_CATEGORY_CREATURE, AssetClassNaming.FACING_N, 5)
	var got: Array = []
	p.committed.connect(func(_cat: String, _fac: String, vc: int) -> void: got.append(vc))
	p._on_confirm_pressed()
	assert_eq(got, [5])


func test_clicking_already_selected_category_clears_it() -> void:
	var p := _popup()
	p.edit(AssetClassNaming.RENDER_CATEGORY_PROP, "")
	p._on_category_pressed(AssetClassNaming.RENDER_CATEGORY_PROP)
	var got: Array = []
	p.committed.connect(func(cat: String, _fac: String, _vc: int) -> void: got.append(cat))
	p._on_confirm_pressed()
	assert_eq(got, [""])


func test_cancel_button_emits_cancelled_not_committed() -> void:
	var p := _popup()
	p.edit(AssetClassNaming.RENDER_CATEGORY_PROP, "")
	# Single-element array capture -- GDScript lambdas capture plain locals BY VALUE, so a bare bool
	# reassigned inside the closure never reaches this outer scope (same idiom ColorEditPopup's own
	# test suite already uses for exactly this reason).
	var committed_fired := [false]
	var cancelled_fired := [false]
	p.committed.connect(func(_a: String, _b: String, _c: int) -> void: committed_fired[0] = true)
	p.cancelled.connect(func() -> void: cancelled_fired[0] = true)
	p._on_cancel_pressed()
	assert_false(committed_fired[0])
	assert_true(cancelled_fired[0])


## The deliberate deviation from ColorEditPopup: hide() with no Confirm pressed (simulating a
## click-outside dismissal) must cancel, not commit.
func test_hide_without_confirm_cancels_not_commits() -> void:
	var p := _popup()
	p.edit(AssetClassNaming.RENDER_CATEGORY_PROP, "")
	var committed_fired := [false]
	var cancelled_fired := [false]
	p.committed.connect(func(_a: String, _b: String, _c: int) -> void: committed_fired[0] = true)
	p.cancelled.connect(func() -> void: cancelled_fired[0] = true)
	p.hide()
	assert_false(committed_fired[0])
	assert_true(cancelled_fired[0])
