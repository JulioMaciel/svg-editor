class_name AtlasExportProgressDialog
extends PopupPanel
## Visible progress window for Atlas Export (AtlasExportCoordinator.run_export) — opened by
## editor_shell right before the export `await`, replacing the compact status-bar bar as the primary
## way to watch a run that can take minutes on a large asset store. Two bars (overall batch % via
## `export_progress`, current-phase % via `export_phase_progress`) plus a scrolling, per-item
## timestamped log (`export_item_logged`) — the log is what actually lets a slow run be diagnosed
## (which asset, which phase), not just watched. Pure view: editor_shell owns wiring the coordinator's
## three signals to this dialog's own setters/`log_line`; this file never touches AssetStore/
## AtlasExportCoordinator directly.

const LOG_SIZE := Vector2(400, 300)

var _overall_label := Label.new()
var _overall_bar := ProgressBar.new()
var _phase_label := Label.new()
var _phase_bar := ProgressBar.new()
var _log := TextEdit.new()
var _close_btn := Button.new()

var _start_msec := 0


func _ready() -> void:
	wrap_controls = false
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in [&"margin_left", &"margin_right", &"margin_top", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 14)
	add_child(margin)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override(&"separation", 6)
	margin.add_child(vb)

	var title := Label.new()
	title.text = "Exporting atlas..."
	title.add_theme_font_size_override(&"font_size", 18)
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	vb.add_child(title)

	vb.add_child(_spacer(4))
	vb.add_child(_overall_label)
	_overall_bar.custom_minimum_size = Vector2(0, 28)
	_overall_bar.show_percentage = false
	vb.add_child(_overall_bar)

	vb.add_child(_spacer(4))
	vb.add_child(_phase_label)
	_phase_bar.custom_minimum_size = Vector2(0, 18)
	_phase_bar.show_percentage = false
	vb.add_child(_phase_bar)

	vb.add_child(_spacer(6))
	var log_label := Label.new()
	log_label.text = "Log"
	log_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	vb.add_child(log_label)
	_log.custom_minimum_size = LOG_SIZE
	_log.editable = false
	_log.context_menu_enabled = true  # copy-out for bug reports
	_log.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	vb.add_child(_log)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	vb.add_child(_spacer(4))
	vb.add_child(btn_row)
	_close_btn.text = "Close"
	_close_btn.pressed.connect(hide)
	btn_row.add_child(_close_btn)

	_style_bars()


func _spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


func _style_bars() -> void:
	var fg := StyleBoxFlat.new()
	fg.bg_color = ThemeProvider.COLOR_ACCENT
	fg.set_corner_radius_all(4)
	var fg_phase := StyleBoxFlat.new()
	fg_phase.bg_color = Color(ThemeProvider.COLOR_ACCENT, 0.65)
	fg_phase.set_corner_radius_all(3)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1.0, 1.0, 1.0, 0.08)
	bg.set_corner_radius_all(4)
	_overall_bar.add_theme_stylebox_override(&"fill", fg)
	_overall_bar.add_theme_stylebox_override(&"background", bg)
	_phase_bar.add_theme_stylebox_override(&"fill", fg_phase)
	_phase_bar.add_theme_stylebox_override(&"background", bg)


## Shows the dialog and resets it for a fresh run — call right before starting run_export so
## log_line's timestamps read as seconds-since-export-started.
func open() -> void:
	_start_msec = Time.get_ticks_msec()
	_log.text = ""
	_overall_bar.max_value = 1.0
	_overall_bar.value = 0.0
	_phase_bar.max_value = 1.0
	_phase_bar.value = 0.0
	_overall_label.text = "Overall   0%"
	_phase_label.text = "Preparing..."
	_close_btn.disabled = true
	var want := Vector2i(460, 580)
	var room := get_tree().root.size
	popup_centered(Vector2i(mini(want.x, room.x), mini(want.y, room.y)))
	# A run can take minutes -- don't let an OS focus-loss (Alt+Tab to check something else) auto-
	# close it the way a transient dropdown/context-menu popup normally would (see SettingsDialog.open
	# for the same fix).
	if get_flag(Window.FLAG_POPUP):
		set_flag(Window.FLAG_POPUP, false)


## Wired to AtlasExportCoordinator.export_progress (the whole-batch counter).
func set_overall_progress(done: int, total: int) -> void:
	var pct := 100 if total <= 0 else roundi(100.0 * done / total)
	_overall_bar.max_value = maxf(total, 1)
	_overall_bar.value = done
	_overall_label.text = "Overall   %d%%   (%d / %d)" % [pct, done, maxi(total, 0)]


## Wired to AtlasExportCoordinator.export_phase_progress (the current prep/bake/write step only).
func set_phase_progress(phase: String, done: int, total: int) -> void:
	var pct := 100 if total <= 0 else roundi(100.0 * done / total)
	_phase_bar.max_value = maxf(total, 1)
	_phase_bar.value = done
	_phase_label.text = "%s   %d%%   (%d / %d)" % [_phase_title(phase), pct, done, maxi(total, 0)]


func _phase_title(phase: String) -> String:
	match phase:
		"prep": return "Preparing"
		"bake": return "Baking"
		"write": return "Writing"
		_: return phase.capitalize()


## Wired to AtlasExportCoordinator.export_item_logged — stamps its own elapsed time (seconds since
## open()) rather than trusting the coordinator's internal timing, and auto-scrolls to the newest line.
func log_line(message: String) -> void:
	var elapsed := (Time.get_ticks_msec() - _start_msec) / 1000.0
	_log.text += "[%7.1fs]  %s\n" % [elapsed, message]
	_log.set_caret_line(_log.get_line_count() - 1)
	_log.scroll_vertical = _log.get_line_count()


## Called once run_export's await resolves (success or failure) — unlocks Close; deliberately
## doesn't auto-hide, so the user can read the final log/summary at their own pace.
func finish() -> void:
	_close_btn.disabled = false
