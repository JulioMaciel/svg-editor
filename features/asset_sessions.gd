class_name AssetSessions
extends RefCounted
## What the editor remembers about an asset between two visits within ONE session: its undo history, its selection / edit
## focus / active layer, its Edit mode and its camera. Stashed when another asset takes over, handed back when the asset is
## reopened -- so A -> B -> A does not lose A's undo or put the camera back at the default framing. Nothing is persisted.
##
## Only the last MAX_ASSETS assets are kept (each history holds whole-document snapshots). A visit is only restored
## while the asset still has the content it left with (`AssetStore.content_hash`): a rename, replace, restore from the
## bin or anything else that rewrote it drops the stale state instead of undoing into the wrong art.

const MAX_ASSETS := 5

var _by_key: Dictionary[String, Dictionary] = {}
var _recent: Array[String] = []  # oldest first


## Remembers `state` (an opaque Dictionary owned by the caller) for `key`, which then holds `content_hash`.
func stash(key: String, content_hash: int, state: Dictionary) -> void:
	_by_key[key] = {"hash": content_hash, "state": state}
	_recent.erase(key)
	_recent.append(key)
	while _recent.size() > MAX_ASSETS:
		_by_key.erase(_recent.pop_front())


## Removes and returns what was stashed for `key`, or {} when nothing was or its content has changed since.
func take(key: String, content_hash: int) -> Dictionary:
	var entry: Dictionary = _by_key.get(key, {})
	_by_key.erase(key)
	_recent.erase(key)
	if entry.is_empty() or int(entry["hash"]) != content_hash:
		return {}
	return entry["state"]


func has(key: String) -> bool:
	return _by_key.has(key)
