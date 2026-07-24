class_name LightData
extends RefCounted
## One authoring-time light (see CLAUDE.md "Lighting" / .claude/docs/LIGHTING.md) — baked
## permanently into the exported atlas color channel; never a game-runtime light. SUN is
## directional and affects the whole document uniformly (no position/radius — infinite distance).
## POINT is positioned on canvas with an inner/outer radius falloff, optionally scoped to one
## layer via `target_layer`. Plain data + JSON (de)serialization; no logic — see LightField for the
## actual bake math. Kind-irrelevant fields (e.g. `direction` on a POINT light) are always present
## but unused, same convention as FaceGradient's always-present p0/p1.

enum Kind { SUN, POINT }

var id: int
var name: String
var kind: int = Kind.POINT
var enabled: bool = true
var color: Color = Color.WHITE
var intensity: float = 1.0
var shadow_weight: float = 0.6  # 0 = shadows fully ignored, 1 = hard shadow (LightField lerps on this)
# POINT only:
var position: Vector2 = Vector2.ZERO  # absolute fractional grid-cell — same convention as
	# FaceGradient.p0 / ReferenceImage.rect.position: "a guide, not vertex-relative art geometry"
var inner_radius: float = 2.0
var outer_radius: float = 6.0
var target_layer: int = -1  # -1 = whole document, mirrors EdgeData.style's -1-unlinked convention
# SUN only:
var direction: float = -PI * 0.75  # radians the light travels toward


func _init(p_id: int = 0, p_name: String = "", p_kind: int = Kind.POINT) -> void:
	id = p_id
	name = p_name
	kind = p_kind


func to_json() -> Dictionary:
	return {
		"id": id, "name": name, "kind": kind, "enabled": enabled,
		"color": color.to_html(true), "intensity": intensity, "shadow_weight": shadow_weight,
		"position": [position.x, position.y], "inner_radius": inner_radius,
		"outer_radius": outer_radius, "target_layer": target_layer, "direction": direction,
	}


static func from_json(d: Dictionary) -> LightData:
	var l := LightData.new(int(d.get("id", 0)), String(d.get("name", "")), int(d.get("kind", Kind.POINT)))
	l.enabled = bool(d.get("enabled", true))
	l.color = Color.html(String(d.get("color", "ffffffff")))
	l.intensity = float(d.get("intensity", 1.0))
	l.shadow_weight = float(d.get("shadow_weight", 0.6))
	var pos_arr: Array = d.get("position", [0.0, 0.0])
	l.position = Vector2(float(pos_arr[0]), float(pos_arr[1]))
	l.inner_radius = float(d.get("inner_radius", 2.0))
	l.outer_radius = float(d.get("outer_radius", 6.0))
	l.target_layer = int(d.get("target_layer", -1))
	l.direction = float(d.get("direction", -PI * 0.75))
	return l
