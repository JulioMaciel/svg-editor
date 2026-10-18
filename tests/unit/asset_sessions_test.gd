extends "res://tests/framework/test_case.gd"
## AssetSessions: per-asset memory for one session (undo history, selection, camera), content-checked and capped.


func test_take_returns_what_was_stashed_once() -> void:
	var s := AssetSessions.new()
	s.stash("a", 7, {"zoom": 2.0})
	assert_eq(s.take("a", 7), {"zoom": 2.0})
	assert_true(s.take("a", 7).is_empty(), "taking removes it")


func test_changed_content_drops_the_state() -> void:
	var s := AssetSessions.new()
	s.stash("a", 7, {"zoom": 2.0})
	assert_true(s.take("a", 8).is_empty())
	assert_false(s.has("a"))


func test_only_the_most_recent_assets_are_kept() -> void:
	var s := AssetSessions.new()
	for i in AssetSessions.MAX_ASSETS + 2:
		s.stash("k%d" % i, i, {"i": i})
	assert_false(s.has("k0"))
	assert_false(s.has("k1"))
	assert_true(s.has("k2"))
	assert_true(s.has("k%d" % (AssetSessions.MAX_ASSETS + 1)))


func test_restashing_refreshes_recency() -> void:
	var s := AssetSessions.new()
	for i in AssetSessions.MAX_ASSETS:
		s.stash("k%d" % i, i, {})
	s.stash("k0", 0, {})  # k0 is now the newest
	s.stash("new", 99, {})
	assert_true(s.has("k0"))
	assert_false(s.has("k1"))
