class_name AtomicFile
extends RefCounted
## Crash-safe text writes. A plain `FileAccess.open(path, WRITE)` empties the file first, so a crash, a full disk or a lock
## mid-write leaves a truncated library that fails to parse on the next launch. Here the text goes to `<path>.tmp`, is
## checked (write result + stream error), and only then swapped over `path`; the previous good file can be kept as `<path>.bak`.

const TMP_SUFFIX := ".tmp"
const BACKUP_SUFFIX := ".bak"


## Writes `text` to `path` atomically. `keep_backup` leaves the file it replaced beside it as `<path>.bak`.
## Returns OK, or the error that stopped it (`path` is then unchanged).
static func write_text(path: String, text: String, keep_backup: bool = false) -> Error:
	var tmp := path + TMP_SUFFIX
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	var stored := f.store_string(text)
	f.flush()
	var stream_err := f.get_error()
	f.close()
	if not stored or stream_err != OK:
		DirAccess.remove_absolute(tmp)
		return stream_err if stream_err != OK else ERR_FILE_CANT_WRITE
	var bak := path + BACKUP_SUFFIX
	var had_old := FileAccess.file_exists(path)
	if keep_backup and had_old:
		if FileAccess.file_exists(bak):
			DirAccess.remove_absolute(bak)
		var moved := DirAccess.rename_absolute(path, bak)
		if moved != OK:
			DirAccess.remove_absolute(tmp)
			return moved
	elif had_old:
		var cleared := DirAccess.remove_absolute(path)
		if cleared != OK:
			DirAccess.remove_absolute(tmp)
			return cleared
	var swapped := DirAccess.rename_absolute(tmp, path)
	if swapped != OK:
		if keep_backup and had_old:
			DirAccess.rename_absolute(bak, path)  # put the old file back
		DirAccess.remove_absolute(tmp)
		return swapped
	return OK
