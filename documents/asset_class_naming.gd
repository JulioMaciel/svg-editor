class_name AssetClassNaming
extends RefCounted
## Decodes an asset's stored `render_category`/`creature_family`/`creature_facing`
## (`AssetDocument` fields, set via the FileSystem dock's "Render Category…" popup,
## `RenderCategoryPopup`) into `AssetClassWriter`'s two codegen buckets (`CATEGORY_STATIC`/
## `CATEGORY_DYNAMIC`) + the wind-vs-base static variant, plus `pascal_case` identifier sanitization
## shared by both class-name and creature-family-name generation. Replaces the original folder-path-
## convention decoder outright (full cutover, no path fallback — see CLAUDE.md's Standing decision
## and .claude/docs/GAME_ASSET_CLASSES.md).

const CATEGORY_STATIC := "static"
const CATEGORY_DYNAMIC := "dynamic"

## Stored `AssetDocument.render_category` values -- 4 distinct choices even though `codegen_variant`
## currently collapses PROP and FX to the same "base" bucket, so a user's FX pick doesn't silently
## alias to Prop in the saved data if FX ever gets its own codegen treatment later.
const RENDER_CATEGORY_PROP := "prop"
const RENDER_CATEGORY_WIND_PLANT := "wind_plant"
const RENDER_CATEGORY_FX := "fx"
const RENDER_CATEGORY_CREATURE := "creature"
const RENDER_CATEGORIES: Array[String] = [RENDER_CATEGORY_PROP, RENDER_CATEGORY_WIND_PLANT, RENDER_CATEGORY_FX, RENDER_CATEGORY_CREATURE]

## Stored `AssetDocument.creature_facing` values -- a fixed 4-way picker, never free text.
const FACING_N := "n"
const FACING_E := "e"
const FACING_S := "s"
const FACING_W := "w"
const FACINGS: Array[String] = [FACING_N, FACING_E, FACING_S, FACING_W]


## "" (uncategorized -- skipped by codegen) / CATEGORY_STATIC / CATEGORY_DYNAMIC, from a stored
## `render_category` value.
static func codegen_category(render_category: String) -> String:
	if render_category == RENDER_CATEGORY_CREATURE:
		return CATEGORY_DYNAMIC
	if render_category == RENDER_CATEGORY_PROP or render_category == RENDER_CATEGORY_FX or render_category == RENDER_CATEGORY_WIND_PLANT:
		return CATEGORY_STATIC
	return ""


## "wind" only for RENDER_CATEGORY_WIND_PLANT -- Prop and FX both currently render identically
## ("base"); static-category concept only (a creature never sways in place).
static func codegen_variant(render_category: String) -> String:
	return "wind" if render_category == RENDER_CATEGORY_WIND_PLANT else "base"


## Sanitizes an arbitrary name/text fragment into a valid GDScript identifier in PascalCase --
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
