class_name PreviewDefaults
extends RefCounted
## Pure helper: the 3 default Preview-dock rows for a document (render scale 1×/2×/4×) with each
## row's on-screen Zoom picked so all 3 land on the same target on-screen size regardless of the
## document's own export frame size — a small frame needs more Zoom to fill that box, a big one
## needs less. Used to seed a fresh document and to recover legacy files with no saved
## preview_states (see AssetDocument.from_json). Zoom is snapped to the nearest power-of-two
## PreviewPanel actually offers (1..16, see PreviewPanel.ZOOM_OPTIONS).

const SCALES: Array[int] = [1, 2, 4]
const TARGET_ON_SCREEN_PX := 256
const MIN_ZOOM := 1
const MAX_ZOOM := 16
## Pre-content bootstrap frame size — a brand-new freeform document has no geometry (and thus no
## computed ExportBounds) yet, so this just seeds a plausible initial Zoom until real content exists.
const DEFAULT_FRAME_CELLS := 32


static func states_for(frame_cells: int) -> Array[Dictionary]:
	var states: Array[Dictionary] = []
	for scale in SCALES:
		var native_px := maxi(1, frame_cells) * scale
		var raw_zoom := float(TARGET_ON_SCREEN_PX) / float(native_px)
		states.append({"zoom": _snap_zoom(raw_zoom), "rings": 0, "scale": scale})
	return states


static func _snap_zoom(raw: float) -> int:
	var clamped := clampf(raw, float(MIN_ZOOM), float(MAX_ZOOM))
	var power := roundi(log(clamped) / log(2.0))
	return 1 << clampi(power, 0, 4)
