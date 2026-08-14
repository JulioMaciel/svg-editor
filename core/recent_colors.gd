extends Node
## Autoload: the app-wide "Recent colors" history, shared by every `ColorPicker` in the app (not
## just the Paint column's `ColorBar`, which used to be the sole owner). Persisted straight through
## to `Settings` on every push -- no in-memory cache, so `settings_test_case`'s per-test config
## swap (see `Settings.use_config_for_test`) isolates this too, same as any other `Settings`-backed
## read. `ColorBar`'s history strip is the one visible reader; `changed` lets it (or anything else)
## refresh after a push made from elsewhere (`ColorPickerExtras`' small "+" button, see
## `ui/color_picker_extras.gd`).

signal changed

const MAX_HISTORY := 8


func history() -> PackedStringArray:
	return Settings.get_string_array(SettingsKeys.SECTION_UI, SettingsKeys.UI_RECENT_COLORS, PackedStringArray())


## Records `c` as just-used: moves it to the front if already present, otherwise inserts at the
## front, then truncates to MAX_HISTORY.
func push(c: Color) -> void:
	var hex := c.to_html(true)
	var hist := history()
	var idx := hist.find(hex)
	if idx != -1:
		hist.remove_at(idx)
	hist.insert(0, hex)
	if hist.size() > MAX_HISTORY:
		hist = hist.slice(0, MAX_HISTORY)
	Settings.set_string_array(SettingsKeys.SECTION_UI, SettingsKeys.UI_RECENT_COLORS, hist)
	changed.emit()
