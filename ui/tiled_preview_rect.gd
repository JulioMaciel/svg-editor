class_name TiledPreviewRect
extends Control
## A swatch showing a baked pattern tiled 2x2 (so a seamless repeat reads clearly at thumbnail
## size) — falls back to a flat fallback-color fill until the first bake lands. Shared by
## TexturePanel's recipe-list rows and TextureNodeUI's per-node graph previews.

var texture: Texture2D
var fallback := Color.BLACK


func _init(thumb_size: int = 32) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(thumb_size, thumb_size)


func set_texture(t: Texture2D) -> void:
	texture = t
	queue_redraw()


func _draw() -> void:
	if texture == null:
		draw_rect(Rect2(Vector2.ZERO, size), fallback)
		return
	var half := size / 2.0
	for j in 2:
		for i in 2:
			draw_texture_rect(texture, Rect2(Vector2(i, j) * half, half), false)
