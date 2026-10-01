class_name SvgAssetKey
extends RefCounted
## The hidden "_svg" suffix of an SVG asset's store key (.claude/docs/SVG_ASSETS.md "The hidden _svg
## suffix"). An SVG-kind asset is stored under "<dir>/<name>_svg" while its AssetDocument.name -- what the
## Assets panel, the file bar and Atlas Export show -- is the plain "<name>", so it can share that name with
## its Copy-as-Grid twin, a grid asset stored under "<dir>/<name>". Pure string rules with no store access;
## AssetStore applies them kind-aware, and every site that mints, renames, duplicates or restores an SVG
## asset goes through them rather than gluing strings.

const SUFFIX := "_svg"


## The file part an SVG asset called `name` is stored under.
static func stored(name: String) -> String:
	return name + SUFFIX


## `stored_name` without one trailing SUFFIX. A name that is nothing but the suffix is left whole, so
## `shown` never returns an empty name.
static func shown(stored_name: String) -> String:
	if stored_name.length() > SUFFIX.length() and stored_name.ends_with(SUFFIX):
		return stored_name.substr(0, stored_name.length() - SUFFIX.length())
	return stored_name


## The AssetDocument.name of an asset stored under `key`: its file part, minus the hidden suffix when
## the asset is the SVG kind.
static func doc_name(key: String, svg: bool) -> String:
	var file := key.get_file()
	return shown(file) if svg else file


## The key Copy as Grid wants for SVG asset `svg_key`: the same folder, the shown name. A key without the
## suffix maps to itself -- the caller treats that as "taken" and numbers past it.
static func grid_twin(svg_key: String) -> String:
	var shown_file := shown(svg_key.get_file())
	var dir := svg_key.get_base_dir()
	return shown_file if dir.is_empty() else dir + "/" + shown_file


## `key` with SUFFIX on its file part unless it already ends with it. For keys typed on the asset_gen
## command line; the editor itself always mints through `stored` from a shown name.
static func ensure(key: String) -> String:
	var file := key.get_file()
	if file.length() > SUFFIX.length() and file.ends_with(SUFFIX):
		return key
	return key + SUFFIX
