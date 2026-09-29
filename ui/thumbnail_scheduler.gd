class_name ThumbnailScheduler
extends Node
## Builds the Layers panel's thumbnails a few milliseconds per frame instead of all at once: the first
## grid view of a large asset used to block for ~230 ms building every shape before a single tile drew.
## The panel queues each unit whose cached art is missing or stale (`request_shape` / `request_line`)
## and keeps drawing the stale art, or a placeholder, meanwhile; `_process` builds within
## BUDGET_USEC per frame -- at least one unit, so a huge one still lands -- units whose item is on
## screen first, then the rest; each landing reports `built(kind, id, thumb)` and the panel updates
## every picture of that unit (its tile or row icon, its layer's composite).
##
## Reads the document when it builds, not when it was asked: a unit edited again before its turn is
## built once, as it is then. A unit whose face / Line is gone by then is dropped.

## A unit landed. `kind` is "shape" or "line"; `thumb` is the ShapeThumbnail result.
signal built(kind: String, id: int, thumb: Dictionary)

const BUDGET_USEC := 4000

var _cache: ShapeThumbnail.Cache
var _doc: AssetDocument
## Returns the on-screen area (global rect) whose items build first; an empty rect = no preference.
var _visible_area := Callable()
## "S:<seed>" / "L:<line>" -> {"kind", "id", "members", "item"} -- `item` is a WeakRef to the Control
## showing it (or null: a layer icon's unit), for the on-screen check.
var _queue: Dictionary[String, Dictionary] = {}


func _init() -> void:
	set_process(false)


func setup(cache: ShapeThumbnail.Cache, visible_area: Callable) -> void:
	_cache = cache
	_visible_area = visible_area


## Queues shape unit `seed_id` (members `member_ids`) of `doc`, shown by `item` (may be null).
func request_shape(doc: AssetDocument, seed_id: int, member_ids: Array[int], item: Control) -> void:
	_doc = doc
	_queue["S:%d" % seed_id] = {"kind": "shape", "id": seed_id, "members": member_ids.duplicate(), "item": _ref(item)}
	set_process(true)


func request_line(doc: AssetDocument, line_id: int, item: Control) -> void:
	_doc = doc
	_queue["L:%d" % line_id] = {"kind": "line", "id": line_id, "members": [] as Array[int], "item": _ref(item)}
	set_process(true)


func is_queued(kind: String, id: int) -> bool:
	return _queue.has(("S:%d" if kind == "shape" else "L:%d") % id)


func pending() -> int:
	return _queue.size()


## Forgets every request (another asset was adopted).
func cancel_all() -> void:
	_queue.clear()
	set_process(false)


## Builds everything queued right now -- tests, and anything that must see final art synchronously.
func flush() -> void:
	_run(-1)


func _process(_delta: float) -> void:
	_run(BUDGET_USEC)


## Builds queued units until `budget_usec` is spent (at least one); -1 = everything.
func _run(budget_usec: int) -> void:
	if _queue.is_empty() or _cache == null or _doc == null:
		_queue.clear()
		set_process(false)
		return
	var start := Time.get_ticks_usec()
	var memo: Dictionary = {}
	for key in _ordered_keys():
		var req: Dictionary = _queue[key]
		_queue.erase(key)
		_build(req, memo)
		if budget_usec >= 0 and Time.get_ticks_usec() - start >= budget_usec:
			break
	if _queue.is_empty():
		set_process(false)


func _build(req: Dictionary, memo: Dictionary) -> void:
	var id: int = req["id"]
	var thumb: Dictionary
	if req["kind"] == "shape":
		if _doc.faces.get_face(id) == null:
			return
		thumb = _cache.build(_doc, id, req["members"], memo)
	else:
		if _doc.lines.get_line(id) == null:
			return
		thumb = _cache.build_line(_doc, id)
	built.emit(String(req["kind"]), id, thumb)


## Weak, so a row freed before its unit's turn is simply not "on screen" -- never dereferenced.
static func _ref(item: Control) -> WeakRef:
	return weakref(item) if item != null else null


## Queue keys, those whose item is on screen first (queue order otherwise).
func _ordered_keys() -> Array[String]:
	var area := Rect2()
	if _visible_area.is_valid():
		area = _visible_area.call()
	var front: Array[String] = []
	var back: Array[String] = []
	for key in _queue:
		var ref: WeakRef = _queue[key].get("item")
		var item: Control = ref.get_ref() as Control if ref != null else null
		if area.has_area() and item != null and item.is_inside_tree() and item.get_global_rect().intersects(area):
			front.append(key)
		else:
			back.append(key)
	front.append_array(back)
	return front
