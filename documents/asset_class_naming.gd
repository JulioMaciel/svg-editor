class_name AssetClassNaming
extends RefCounted
## Decodes the AssetStore virtual-path folder convention that drives generated-asset-class codegen
## (AssetClassWriter) — top-level folder = render category, and for creatures the next segment =
## family, the leaf = facing/variant (e.g. "creatures/wolf/n"). Pure String -> String/Dictionary
## helpers, no AssetStore/AtlasManifest coupling, so the convention itself is independently
## testable. See .claude/docs/GAME_ASSET_CLASSES.md.

const CATEGORY_STATIC := "static"
const CATEGORY_DYNAMIC := "dynamic"

const _STATIC_FOLDERS: Array[String] = ["props", "plants", "fx"]
const _WIND_FOLDER := "plants"
const _DYNAMIC_FOLDER := "creatures"


## "" (skip -- outside the known folder convention) / CATEGORY_STATIC / CATEGORY_DYNAMIC, from
## `source_path`'s top-level segment (an AssetStore virtual `/`-separated key, e.g. "props/rock_a").
static func category_for_path(source_path: String) -> String:
	var top := _top_segment(source_path)
	if top == _DYNAMIC_FOLDER:
		return CATEGORY_DYNAMIC
	if _STATIC_FOLDERS.has(top):
		return CATEGORY_STATIC
	return ""


## "wind" for a plants/-folder asset, else "base" -- a static-category concept only (a dynamic/
## creature asset never sways in place, so this is meaningless for it).
static func variant_for_category(source_path: String) -> String:
	return "wind" if _top_segment(source_path) == _WIND_FOLDER else "base"


## The generated StaticAssets inner-class name for a static-category asset -- PascalCase of
## everything after the top-level folder (e.g. "props/rock_a" -> "RockA").
static func static_class_name(source_path: String) -> String:
	return pascal_case(_strip_top_segment(source_path))


## "creatures/wolf/n" -> "wolf"; "creatures/wolf" (no facing segment) -> "wolf" too. "" if there's
## no family segment at all.
static func dynamic_family(source_path: String) -> String:
	var segs := _segments(source_path)
	return segs[1] if segs.size() >= 2 else ""


## "creatures/wolf/n" -> "n"; "creatures/wolf" (no facing segment) -> "default".
static func dynamic_member_key(source_path: String) -> String:
	var segs := _segments(source_path)
	return segs[2] if segs.size() >= 3 else "default"


## Sanitizes an arbitrary path/name fragment into a valid GDScript identifier in PascalCase --
## splits on '/', '_', '-', and whitespace, capitalizes each token, drops any character outside
## [A-Za-z0-9], and prefixes an underscore if the result would start with a digit or be empty (a
## GDScript identifier can't start with a digit).
static func pascal_case(raw: String) -> String:
	var tokens := raw.replace("/", " ").replace("_", " ").replace("-", " ").split(" ", false)
	var out := ""
	for t: String in tokens:
		var clean := _only_alnum(t)
		if clean.is_empty():
			continue
		out += clean.substr(0, 1).to_upper() + clean.substr(1)
	if out.is_empty():
		return "_Asset"
	if out.substr(0, 1) >= "0" and out.substr(0, 1) <= "9":
		out = "_" + out
	return out


static func _only_alnum(s: String) -> String:
	var out := ""
	for c: String in s:
		if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9"):
			out += c
	return out


static func _segments(source_path: String) -> PackedStringArray:
	return source_path.split("/", false)


static func _top_segment(source_path: String) -> String:
	var segs := _segments(source_path)
	return segs[0] if not segs.is_empty() else ""


static func _strip_top_segment(source_path: String) -> String:
	var segs := _segments(source_path)
	if segs.size() <= 1:
		return source_path
	var rest := PackedStringArray()
	for i in range(1, segs.size()):
		rest.append(segs[i])
	return "/".join(rest)
