class_name TagSchemaController
extends Node
## Owns the game-wide TagSchema + its debounced autosave + the docked TagsPanel + its value-editor
## popup (TagKeyEditPopup) — mirrors BorderStylesController/TextureWorkspace's shape, but simpler:
## nothing here resolves onto ToolContext (tags have no "active/paint-with" concept), and this
## controller never touches AssetDocument at all — key/value removal and rename emit signals so the
## shell (which owns the document) can cascade the change into the currently open document's
## variants (AssetDocument.strip_tag_key/strip_tag_value/rename_tag_key). See CLAUDE.md
## "Variant tags".

signal key_removed(key: String)
signal key_renamed(old_key: String, new_key: String)
signal value_removed(key: String, value: String)
signal value_renamed(key: String, old_value: String, new_value: String)

var schema: TagSchema

var _saver: Autosaver
var _panel: TagsPanel
var _popup: TagKeyEditPopup
var _editing_key := ""


func _init(autosave_delay_sec: float) -> void:
	schema = TagSchemaIO.open(_schema_path())
	_saver = Autosaver.new(_save_schema, autosave_delay_sec)
	add_child(_saver)


## Wires the Tags dock + the controller's own popup (parented under `popup_host`). Call once the
## dock exists.
func setup(panel: TagsPanel, popup_host: Node) -> void:
	_panel = panel
	_popup = TagKeyEditPopup.new()
	popup_host.add_child(_popup)
	_popup.value_add_requested.connect(_on_value_add_requested)
	_popup.value_delete_requested.connect(_on_value_delete_requested)
	_popup.value_rename_requested.connect(_on_value_rename_requested)
	panel.refresh(schema)
	panel.key_edit_requested.connect(open_editor)
	panel.key_delete_requested.connect(_on_key_delete_requested)
	panel.key_rename_requested.connect(_on_key_rename_requested)
	panel.new_key_requested.connect(_new_key)


## Force any pending debounced schema write now (window close).
func flush() -> void:
	_saver.flush()


func open_editor(key: String, at: Vector2 = Vector2(-1, -1)) -> void:
	if not schema.has_key(key):
		return
	_editing_key = key
	_popup.edit(key, schema.values_for(key), at)


## "+ New tag key": adds a blank key straight into the (game-wide) schema and opens it for value
## editing — no clone/Save step, mirrors BorderStylesController._new_style's flow.
func _new_key() -> void:
	var key := _free_key_name()
	schema.add_key(key)
	_saver.mark_dirty()
	_panel.refresh(schema)
	open_editor(key)


func _on_key_delete_requested(key: String) -> void:
	schema.remove_key(key)
	_saver.mark_dirty()
	_saver.flush()
	_panel.refresh(schema)
	key_removed.emit(key)


func _on_key_rename_requested(old_key: String, new_key: String) -> void:
	if schema.rename_key(old_key, new_key):
		if _editing_key == old_key:
			_editing_key = new_key
		_saver.mark_dirty()
		_saver.flush()
		key_renamed.emit(old_key, new_key)
	_panel.refresh(schema)  # also rolls back the row's optimistic rename display on failure


func _on_value_add_requested(value: String) -> void:
	if schema.add_value(_editing_key, value):
		_saver.mark_dirty()
		_popup.refresh_values(schema.values_for(_editing_key))
		_panel.refresh(schema)


func _on_value_delete_requested(value: String) -> void:
	schema.remove_value(_editing_key, value)
	_saver.mark_dirty()
	_saver.flush()
	_popup.refresh_values(schema.values_for(_editing_key))
	_panel.refresh(schema)
	value_removed.emit(_editing_key, value)


## Adds `value` to `key`'s allowed values directly — the fast bridge from TagAssignPopup's own
## inline "+ New value…" row, so assigning a brand-new value never requires leaving that popup.
## Doesn't touch _editing_key — TagKeyEditPopup may not even be open right now — but keeps it in
## sync if it happens to already be open on this same key.
func add_value_for_key(key: String, value: String) -> bool:
	if not schema.add_value(key, value):
		return false
	_saver.mark_dirty()
	_panel.refresh(schema)
	if _editing_key == key:
		_popup.refresh_values(schema.values_for(key))
	return true


## Adds a brand-new key (+ optional first value) directly — the bridge from TagAssignPopup's own
## "+ New tag type…" row, so creating a type never requires leaving that popup or opening the Tags
## dock. False (no-op) if `key` is empty/already taken (TagSchema.add_key's own contract).
func add_key_with_value(key: String, value: String) -> bool:
	if not schema.add_key(key):
		return false
	if not value.is_empty():
		schema.add_value(key, value)
	_saver.mark_dirty()
	_panel.refresh(schema)
	return true


func _on_value_rename_requested(old_value: String, new_value: String) -> void:
	if schema.rename_value(_editing_key, old_value, new_value):
		_saver.mark_dirty()
		_saver.flush()
		value_renamed.emit(_editing_key, old_value, new_value)
	_popup.refresh_values(schema.values_for(_editing_key))  # rolls back optimistic display on failure
	_panel.refresh(schema)


func _save_schema() -> bool:
	return TagSchemaIO.save(schema, _schema_path()) == OK


func _schema_path() -> String:
	return Settings.get_string(SettingsKeys.SECTION_TAGS, SettingsKeys.TAG_SCHEMA_PATH, SettingsKeys.DEFAULT_TAG_SCHEMA_PATH)


func _free_key_name() -> String:
	var base := "key"
	if not schema.has_key(base):
		return base
	var n := 2
	while schema.has_key("%s_%d" % [base, n]):
		n += 1
	return "%s_%d" % [base, n]
