class_name LightData
extends RefCounted
## One authoring-time directional light (see CLAUDE.md "Lighting" / .claude/docs/LIGHTING.md) —
## baked permanently into the exported atlas color channel; never a game-runtime light. Directional:
## affects the whole document (or one `target_layer`) uniformly from a fixed `direction`, no
## position/radius -- infinite distance, like sunlight. Plain data + JSON (de)serialization; no
## logic -- see LightField for the actual bake math.

var id: int
var name: String
var enabled: bool = true
var color: Color = Color.WHITE
var intensity: float = 1.0
var shadow_weight: float = 0.6  # 0 = shadows fully ignored, 1 = hard shadow (LightField lerps on this)
var target_layer: int = -1  # -1 = whole document, mirrors EdgeData.style's -1-unlinked convention
var direction: float = -PI * 0.75  # radians the light travels toward


func _init(p_id: int = 0, p_name: String = "") -> void:
	id = p_id
	name = p_name


func to_json() -> Dictionary:
	return {
		"id": id, "name": name, "enabled": enabled,
		"color": color.to_html(true), "intensity": intensity, "shadow_weight": shadow_weight,
		"target_layer": target_layer, "direction": direction,
	}


static func from_json(d: Dictionary) -> LightData:
	var l := LightData.new(int(d.get("id", 0)), String(d.get("name", "")))
	l.enabled = bool(d.get("enabled", true))
	l.color = Color.html(String(d.get("color", "ffffffff")))
	l.intensity = float(d.get("intensity", 1.0))
	l.shadow_weight = float(d.get("shadow_weight", 0.6))
	l.target_layer = int(d.get("target_layer", -1))
	l.direction = float(d.get("direction", -PI * 0.75))
	return l
