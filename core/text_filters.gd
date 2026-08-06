class_name TextFilters
extends RefCounted

## Live-transforms '-' to '_' as the user types. Bind a LineEdit to its own
## text_changed signal: `le.text_changed.connect(TextFilters.dash_to_underscore.bind(le))`.
static func dash_to_underscore(new_text: String, le: LineEdit) -> void:
	if not new_text.contains("-"):
		return
	var caret: int = le.caret_column
	le.text = new_text.replace("-", "_")
	le.caret_column = caret
