class_name RecycleBinText
extends RefCounted
## The status-bar line each Recycle Bin action leaves (StatusBar.set_action_result) -- a delete or
## restore is otherwise silent, and a restore under a new name ("_restored") would go unnoticed. Pure.


## After an Assets-panel delete of `key` that binned `binned` assets and dropped `dropped` blanks.
static func deleted(key: String, binned: int, dropped: int) -> String:
	if binned == 0:
		return "Deleted %s (empty, not kept)" % key if dropped == 1 else "Deleted %d empty assets (not kept)" % dropped
	var what := key if binned == 1 and dropped == 0 else "%d asset%s" % [binned, "" if binned == 1 else "s"]
	var out := "Moved %s to the Recycle Bin" % what
	if dropped > 0:
		out += " (%d empty one%s deleted)" % [dropped, "" if dropped == 1 else "s"]
	return out


## After a restore: `pairs` = [old key, new key] per restored entry.
static func restored(pairs: Array[PackedStringArray]) -> String:
	if pairs.size() == 1:
		if pairs[0][0] == pairs[0][1]:
			return "Restored %s" % pairs[0][1]
		return "Restored %s as %s (name was taken)" % [pairs[0][0], pairs[0][1]]
	var renamed := renamed_count(pairs)
	var out := "Restored %d assets" % pairs.size()
	if renamed > 0:
		out += " (%d renamed, name was taken)" % renamed
	return out


## How many of `pairs` ([old key, new key]) came back under a different key.
static func renamed_count(pairs: Array[PackedStringArray]) -> int:
	var n := 0
	for p in pairs:
		if p[0] != p[1]:
			n += 1
	return n


## After a purge of `keys`.
static func purged(keys: PackedStringArray) -> String:
	if keys.size() == 1:
		return "Deleted %s forever" % keys[0]
	return "Deleted %d assets forever" % keys.size()


static func emptied(n: int) -> String:
	return "Emptied the Recycle Bin (%d asset%s deleted forever)" % [n, "" if n == 1 else "s"]
