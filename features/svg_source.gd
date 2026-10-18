class_name SvgSource
extends RefCounted
## Where an SVG asset's markup comes from: the OS clipboard (Paste SVG) or a file on disk (Open SVG). Each reader
## returns {"tree": SvgTree, "warnings": PackedStringArray}, or {} (already logged) when there is nothing to draw.
## Pure of editor state -- the shell mints, adopts and saves. .claude/docs/SVG_ASSETS.md


## SVG markup off the OS clipboard, parsed at `px_per_cell`.
static func from_clipboard(px_per_cell: int) -> Dictionary:
	var text := DisplayServer.clipboard_get()
	if text.strip_edges().is_empty():
		DebugLog.line("[svg] paste: clipboard empty")
		return {}
	return _parse(text, px_per_cell, "paste: nothing drawable (%s)")


## An .svg file read from disk, parsed at `px_per_cell`.
static func from_file(path: String, px_per_cell: int) -> Dictionary:
	if not FileAccess.file_exists(path):
		DebugLog.line("[svg] open FAILED (not found) %s" % path)
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text.strip_edges().is_empty():
		DebugLog.line("[svg] open FAILED (empty/unreadable) %s" % path)
		return {}
	return _parse(text, px_per_cell, "open: nothing drawable in %s (%%s)" % path)


## The name base for an opened file: the sanitized filename without extension ("untitled" if nothing is left);
## `_mint_key` numbers collisions.
static func key_base(path: String) -> String:
	var base := path.get_file().get_basename().validate_filename()
	return base if not base.is_empty() else "untitled"


static func _parse(text: String, px_per_cell: int, empty_fmt: String) -> Dictionary:
	var result := SvgImport.parse(text, px_per_cell)
	var tree: SvgTree = result["tree"]
	var warnings: PackedStringArray = result["warnings"]
	if tree.draw_list(true).is_empty():
		DebugLog.line("[svg] " + empty_fmt % ", ".join(warnings))
		return {}
	return {"tree": tree, "warnings": warnings}
