class_name WindowStateController
extends Node
## The OS window's geometry and the canvas's zoom-to-fit around it: persisted size / position / maximized state, growing
## the window to the UI's minimum size, and the zoom fits that depend on the host's size. Reads the document through
## `ToolContext` at call time.

var _ctx: ToolContext
var _root_ui: Control
var _canvas_host: Control


func attach(ctx: ToolContext, root_ui: Control, canvas_host: Control) -> void:
	_ctx = ctx
	_root_ui = root_ui
	_canvas_host = canvas_host


## Reapplies the previous session's size / position, or the maximized state. Awaited from the shell's `_ready` so
## `schedule_startup_refit` only starts settling AFTER any grow-to-fit below landed (a freeform doc would otherwise frame
## against the still-small host and open over-zoomed).
func restore() -> void:
	var win := get_window()
	var maximized := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_MAXIMIZED, false)
	if maximized:
		win.mode = Window.MODE_MAXIMIZED
		await get_tree().process_frame  # let the maximize actually land before callers trust window/canvas size
		return
	var size := Settings.get_vector2i(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_SIZE, Vector2i.ZERO)
	if size.x > 0 and size.y > 0:
		win.size = size
	var position := Settings.get_vector2i(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_POSITION, Vector2i(-1, -1))
	if position.x >= 0 and position.y >= 0:
		win.position = onscreen_position(position, win.size, _screen_rects())
	await ensure_fits_ui()


## `pos` unchanged when a usable part of the window (a title-bar strip) lies on one of `screens`, else the window centered on
## the first screen -- a monitor that is gone since the last session must not leave the app opening off-screen, which looks
## like "it did not start".
static func onscreen_position(pos: Vector2i, size: Vector2i, screens: Array[Rect2i]) -> Vector2i:
	if screens.is_empty():
		return pos
	var strip := Rect2i(pos, Vector2i(maxi(size.x, 1), mini(maxi(size.y, 1), 48)))
	for s in screens:
		var hit := strip.intersection(s)
		if hit.size.x >= 96 and hit.size.y >= 24:
			return pos
	var first := screens[0]
	return first.position + Vector2i(maxi((first.size.x - size.x) / 2, 0), maxi((first.size.y - size.y) / 2, 0))


static func _screen_rects() -> Array[Rect2i]:
	var out: Array[Rect2i] = []
	for i in DisplayServer.get_screen_count():
		out.append(DisplayServer.screen_get_usable_rect(i))
	return out


## Persists the geometry for the next session. A maximized window stores only the flag: its reported size / position are
## the maximized geometry, not the windowed one to restore to.
func save() -> void:
	var win := get_window()
	var maximized := win.mode == Window.MODE_MAXIMIZED or win.mode == Window.MODE_FULLSCREEN
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_MAXIMIZED, maximized)
	if not maximized:
		Settings.set_vector2i(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_SIZE, win.size)
		Settings.set_vector2i(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_POSITION, win.position)


## Fits the zoom so a bounded (tile_period > 0) document's whole grid fills the canvas host, centered; a no-op for a
## freeform one (`CanvasView.fit_to_available`). Called when tile_period or the px-per-cell setting changes: neither
## resizes the host, so `CanvasView`'s own resize handling never fires for them.
func fit_zoom() -> void:
	_ctx.canvas.fit_to_available(_canvas_host.size)


## One more authoritative fit two idle frames after `_ready`, once restore / layout have settled (it also covers
## `restore`'s maximized early return). It re-frames a freeform doc too: the boot-time `frame_default_view` ran against a
## stale host size, and `fit_zoom` deliberately no-ops for freeform.
func schedule_startup_refit() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	fit_zoom()
	if _ctx.doc != null and _ctx.doc.is_freeform():
		_ctx.canvas.frame_default_view(_canvas_host.size)


## Grows (never shrinks) the window to the UI's combined minimum size -- never derived from tile_period, which only
## changes the zoom. A no-op when maximized / fullscreen; deferred one frame so layout has settled. Clamped to the screen's
## usable area: the Textures dock has no ScrollContainer, so its minimum height grows with the recipe count, and an
## unclamped window ended up a tall sliver mostly off-screen with a blank canvas.
func ensure_fits_ui() -> void:
	var win := get_window()
	if win.mode == Window.MODE_MAXIMIZED or win.mode == Window.MODE_FULLSCREEN:
		return
	await get_tree().process_frame
	var min_ui := _root_ui.get_combined_minimum_size()
	var screen_size := DisplayServer.screen_get_usable_rect(win.current_screen).size
	win.size.x = clampi(maxi(win.size.x, roundi(min_ui.x)), 400, maxi(400, screen_size.x))
	win.size.y = clampi(maxi(win.size.y, roundi(min_ui.y)), 400, maxi(400, screen_size.y))
