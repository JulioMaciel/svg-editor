extends Control
## Top-level coordinator for the SVG asset editor — the only place that wires panels, tools,
## the document, and the canvas together (SRP: everything else stays decoupled). It owns the
## active AssetDocument. Phase-1 bootstrap only enables logging and shows a placeholder; the
## canvas and panels are mounted here in later steps.

func _ready() -> void:
	DebugLog.set_enabled(Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, true))
	DebugLog.line("[boot] svg-editor shell ready")
