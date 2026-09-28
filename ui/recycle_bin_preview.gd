class_name RecycleBinPreview
extends Control
## The Recycle Bin popup's hover preview: the hovered entry drawn the way the game shows it
## (AssetPreviewRenderer -- the export's own bake, never a canvas imitation), SIDE px square at most,
## over a two-line caption (name; kind + export frame in cells). The bake's main-thread half runs
## when a short hover debounce settles (sweeping across rows bakes nothing); the rest runs on a
## WorkerThreadPool task polled in _process, one at a time. Results are cached per bin id for the
## popup's life -- a bin entry never changes, so a preview never goes stale. A folder group shows a
## note in the box instead (`show_note`).

const SIDE := 128
const CAPTION_H := 34.0
## Output px per grid cell before the SIDE cap -- small assets still render large enough to read.
const PX_PER_CELL := 32
const HOVER_DELAY_SEC := 0.12
const BG := AssetPreviewRenderer.DEFAULT_BG

var _cache: Dictionary[int, ImageTexture] = {}
var _frames: Dictionary[int, Vector2i] = {}  # bin id -> export frame in cells, known once prepared
var _shown_id := -1  # the entry the box shows, or waits on
var _shown_doc: Dictionary = {}
var _title := ""
var _kind := ""  # "SVG" / "Grid" for an entry
var _subtitle := ""  # a note's second caption line
var _note := ""  # drawn in the box instead of an image (a folder group)
var _pending_id := -1  # the entry whose bake is running on a worker
var _pending_task := -1
var _pending_out: Array[Image] = []
var _debounce := Timer.new()


func _init() -> void:
	custom_minimum_size = Vector2(SIDE, SIDE + CAPTION_H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debounce.one_shot = true
	_debounce.timeout.connect(_start_bake)
	add_child(_debounce)
	set_process(false)


## Shows entry `id` (its raw AssetDocument.to_json() dict is `doc`) captioned `title`, baking it
## after the hover debounce unless it is cached or already baking.
func show_entry(id: int, doc: Dictionary, title: String) -> void:
	_shown_id = id
	_shown_doc = doc
	_title = title
	_kind = "SVG" if String(doc.get("kind", "")) == AssetDocument.KIND_SVG else "Grid"
	_note = ""
	_subtitle = ""
	if not _cache.has(id) and _pending_id != id and _debounce.is_inside_tree():
		_debounce.start(HOVER_DELAY_SEC)
	queue_redraw()


## No image: `note` in the box, captioned `title` / `subtitle` -- a folder group's row.
func show_note(title: String, subtitle: String, note: String) -> void:
	_shown_id = -1
	_shown_doc = {}
	_debounce.stop()
	_title = title
	_subtitle = subtitle
	_note = note
	queue_redraw()


func clear() -> void:
	_shown_id = -1
	_shown_doc = {}
	_title = ""
	_subtitle = ""
	_note = ""
	_debounce.stop()
	queue_redraw()


## Drops cached previews of entries no longer in the bin (`live` = the bin's ids).
func prune(live: Array[int]) -> void:
	for id: int in _cache.keys():
		if not live.has(id):
			_cache.erase(id)
	for id: int in _frames.keys():
		if not live.has(id):
			_frames.erase(id)
	if _shown_id != -1 and not live.has(_shown_id):
		clear()


func has_preview(id: int) -> bool:
	return _cache.has(id)


func shown_id() -> int:
	return _shown_id


## The two caption lines as drawn: the title, then "SVG · 12×9 cells" (the frame once known) for an
## entry or the subtitle for a note.
func caption() -> PackedStringArray:
	if _title.is_empty():
		return PackedStringArray(["", ""])
	if _shown_id == -1:
		return PackedStringArray([_title, _subtitle])
	var second := _kind
	if _frames.has(_shown_id):
		var f: Vector2i = _frames[_shown_id]
		second += "  ·  %d×%d cells" % [f.x, f.y]
	return PackedStringArray([_title, second])


func _start_bake() -> void:
	if _shown_id == -1 or _cache.has(_shown_id) or _pending_task != -1:
		return  # one bake at a time: _process starts the shown entry's once the running one lands
	var doc := AssetDocument.new()
	doc.from_json(_shown_doc)
	var prepared := AssetPreviewRenderer.prepare_render(doc, PX_PER_CELL, SIDE)
	var bounds: Rect2i = (prepared["job"] as Dictionary)["bounds"]
	_frames[_shown_id] = bounds.size
	_pending_id = _shown_id
	var out: Array[Image] = []
	_pending_out = out
	_pending_task = WorkerThreadPool.add_task(func() -> void:
		out.append(AssetPreviewRenderer.finish_render(prepared, BG)))
	set_process(true)
	queue_redraw()  # the caption's frame size is known now


func _process(_delta: float) -> void:
	if _pending_task == -1 or not WorkerThreadPool.is_task_completed(_pending_task):
		return
	_land_pending()
	set_process(false)
	_start_bake()  # the hover moved to an uncached entry while that one baked
	queue_redraw()


func _land_pending() -> void:
	WorkerThreadPool.wait_for_task_completion(_pending_task)
	_pending_task = -1
	if not _pending_out.is_empty():
		_cache[_pending_id] = ImageTexture.create_from_image(_pending_out[0])
	_pending_id = -1


func _notification(what: int) -> void:
	# A worker task must be joined before the control that owns its output goes away.
	if (what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_PREDELETE) and _pending_task != -1:
		_land_pending()


func _draw() -> void:
	var box := Rect2(0.0, 0.0, SIDE, SIDE)
	draw_rect(box, ThemeProvider.COLOR_CANVAS_BG)
	var font := get_theme_default_font()
	if _cache.has(_shown_id):
		var tex: ImageTexture = _cache[_shown_id]
		var ts := Vector2(tex.get_size())
		var f := minf(box.size.x / ts.x, box.size.y / ts.y)
		draw_texture_rect(tex, Rect2((box.size - ts * f) * 0.5, ts * f), false)
	elif font != null:
		var hint := _note if not _note.is_empty() else ("Hover an asset" if _shown_id == -1 else "…")
		draw_string(font, Vector2(0.0, box.size.y * 0.5 + 5.0), hint, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 12,
			ThemeProvider.COLOR_KEYCAP_TEXT)
	draw_rect(box, ThemeProvider.COLOR_ISLAND_BORDER, false, 1.0)
	if font == null:
		return
	var lines := caption()
	draw_string(font, Vector2(0.0, SIDE + 15.0), PanelRow.ellipsized(font, lines[0], SIDE, 12),
		HORIZONTAL_ALIGNMENT_LEFT, SIDE, 12, ThemeProvider.COLOR_TEXT_BRIGHT)
	draw_string(font, Vector2(0.0, SIDE + 30.0), PanelRow.ellipsized(font, lines[1], SIDE, 11),
		HORIZONTAL_ALIGNMENT_LEFT, SIDE, 11, ThemeProvider.COLOR_KEYCAP_TEXT)
