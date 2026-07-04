class_name SvgWriter
extends RefCounted
## Writes a document's exported SVG to disk, creating the target directory if needed. Keeps the
## pure string building in SvgExporter; this is the only file-IO part of SVG export. Target path
## is typically inside stronghold's assets folder so Godot auto-imports it as a texture.

static func write(doc: AssetDocument, path: String, texture_library: TextureLibrary = null) -> Error:
	var dir := path.get_base_dir()
	if not dir.is_empty() and not DirAccess.dir_exists_absolute(dir):
		var err := DirAccess.make_dir_recursive_absolute(dir)
		if err != OK:
			return err
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(SvgExporter.to_svg(doc, texture_library))
	f.close()
	return OK
