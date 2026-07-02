class_name GradientBaker
extends RefCounted
## Builds a small GradientTexture2D per gradient-filled face, cached by content hash so a face's
## texture only rebuilds when its stops/kind actually change. Unlike TextureBaker's procedural
## recipes, GradientTexture2D builds its Image natively -- no SubViewport/shader bake pipeline
## needed. That build is still deferred a frame internally, so `changed` is forwarded from the
## texture's own signal for a caller to redraw on.

signal changed

const BAKE_SIZE := 128

var _cache: Dictionary[int, Dictionary] = {}  # face_id -> {"hash": int, "texture": GradientTexture2D}


## The cached bake for `face_id`'s gradient, building a fresh one if `fg`'s content changed.
func get_texture(face_id: int, fg: FaceGradient) -> GradientTexture2D:
	var h := hash(JSON.stringify(fg.to_json()))
	var entry: Dictionary = _cache.get(face_id, {})
	if entry.get("hash", -1) == h:
		return entry.get("texture")
	var tex := GradientTexture2D.new()
	tex.gradient = fg.to_gradient()
	tex.width = BAKE_SIZE
	tex.height = BAKE_SIZE
	match fg.kind:
		FaceGradient.Kind.RADIAL:
			tex.fill = GradientTexture2D.FILL_RADIAL
			tex.fill_from = Vector2(0.5, 0.5)
			tex.fill_to = Vector2(1.0, 0.5)
		_:
			tex.fill = GradientTexture2D.FILL_LINEAR
			tex.fill_from = Vector2(0.0, 0.5)
			tex.fill_to = Vector2(1.0, 0.5)
	tex.changed.connect(func() -> void: changed.emit())
	_cache[face_id] = {"hash": h, "texture": tex}
	return tex


func invalidate(face_id: int) -> void:
	_cache.erase(face_id)
