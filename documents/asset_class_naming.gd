class_name AssetClassNaming
extends RefCounted
## Decodes an asset's stored `render_category`/`creature_facing` (`AssetDocument` fields, set via
## the FileSystem dock's "Render Category…" popup, `RenderCategoryPopup`) into `AssetClassWriter`'s
## two codegen buckets (`CATEGORY_STATIC`/`CATEGORY_DYNAMIC`) + the wind-vs-base static variant, plus
## `const_case` identifier sanitization shared by static-row/creature-family-name generation AND
## `VisualAssets`'s enum member names. Replaces the original folder-path-convention decoder outright (full cutover, no path
## fallback — see CLAUDE.md's Standing decision and .claude/docs/GAME_ASSET_CLASSES.md). A creature's
## grouping "family" has no field of its own — `creature_family_from_name` derives it from the
## asset's own name instead (see that function's own doc comment).

const CATEGORY_STATIC := "static"
const CATEGORY_DYNAMIC := "dynamic"
const CATEGORY_TERRAIN := "terrain"

## Stored `AssetDocument.render_category` values -- 5 distinct choices even though `codegen_variant`
## currently collapses PROP and FX to the same "base" bucket, so a user's FX pick doesn't silently
## alias to Prop in the saved data if FX ever gets its own codegen treatment later.
const RENDER_CATEGORY_PROP := "prop"
const RENDER_CATEGORY_WIND_PLANT := "wind_plant"
const RENDER_CATEGORY_FX := "fx"
const RENDER_CATEGORY_CREATURE := "creature"
## A seamless-tileable terrain patch (AssetDocument.tile_period > 0 required, enforced at export --
## see .claude/docs/TERRAINS.md) -- baked with wrapped-seam geometry, clipped-tile game codegen
## (TerrainAssets), never a "wind"/"base" variant split (terrain never sways in place).
const RENDER_CATEGORY_TERRAIN := "terrain"
const RENDER_CATEGORIES: Array[String] = [RENDER_CATEGORY_PROP, RENDER_CATEGORY_WIND_PLANT, RENDER_CATEGORY_FX, RENDER_CATEGORY_CREATURE, RENDER_CATEGORY_TERRAIN]

## Stored `AssetDocument.creature_facing` values -- a fixed 4-way picker, never free text.
const FACING_N := "n"
const FACING_E := "e"
const FACING_S := "s"
const FACING_W := "w"
const FACINGS: Array[String] = [FACING_N, FACING_E, FACING_S, FACING_W]


## "" (uncategorized -- skipped by codegen) / CATEGORY_STATIC / CATEGORY_DYNAMIC / CATEGORY_TERRAIN, from a stored
## `render_category` value.
static func codegen_category(render_category: String) -> String:
	if render_category == RENDER_CATEGORY_CREATURE:
		return CATEGORY_DYNAMIC
	if render_category == RENDER_CATEGORY_TERRAIN:
		return CATEGORY_TERRAIN
	if render_category == RENDER_CATEGORY_PROP or render_category == RENDER_CATEGORY_FX or render_category == RENDER_CATEGORY_WIND_PLANT:
		return CATEGORY_STATIC
	return ""


## "wind" only for RENDER_CATEGORY_WIND_PLANT -- Prop and FX both currently render identically
## ("base"); static-category concept only (a creature never sways in place).
static func codegen_variant(render_category: String) -> String:
	return "wind" if render_category == RENDER_CATEGORY_WIND_PLANT else "base"


## Derives a creature's grouping "family" from its own asset name -- strips a trailing "_<facing>"
## suffix (case-insensitive) if the name ends with exactly that, matching the project's existing
## "a creature facing... each get their own file, sharing a filename prefix" naming convention (see
## CLAUDE.md's domain model). "wolf_n" + facing "n" -> "wolf"; a name that doesn't carry the facing
## suffix (or has no facing set) is returned unchanged, so it still codegens (as its own singleton
## family) instead of erroring.
static func creature_family_from_name(asset_name: String, facing: String) -> String:
	if facing.is_empty():
		return asset_name
	var suffix := "_" + facing
	if asset_name.length() > suffix.length() and asset_name.to_lower().ends_with(suffix.to_lower()):
		return asset_name.substr(0, asset_name.length() - suffix.length())
	return asset_name


## A creature atlas entry's family: its asset name minus any "__v<N>" colour-variant suffix
## (AtlasExportCoordinator names variant siblings that way -- stripped via the typed `variant_index`,
## not a string guess) and then its facing suffix (`creature_family_from_name`).
static func creature_family_of_entry(asset_name: String, variant_index: int, facing: String) -> String:
	var base_name := asset_name
	if variant_index != -1:
		base_name = base_name.trim_suffix("__v%d" % variant_index)
	return creature_family_from_name(base_name, facing)


## The group an atlas entry must share ONE page with -- "" for none. A creature family and a terrain
## family each render through one material bound to one page (AssetClassWriter), so AtlasPacker
## keeps each family's members together; anything else packs freely.
static func page_group(render_category: String, asset_name: String, variant_index: int, facing: String,
		terrain_family: String) -> String:
	match codegen_category(render_category):
		CATEGORY_DYNAMIC:
			var family := creature_family_of_entry(asset_name, variant_index, facing)
			return "" if family.is_empty() else "creature:" + family
		CATEGORY_TERRAIN:
			return "terrain:" + terrain_family_of(asset_name, terrain_family)
	return ""


## Derives a terrain asset's grouping "family" -- unlike creature_family_from_name, this is an
## EXPLICIT stored field (AssetDocument.terrain_family), not a name-suffix guess: a creature's
## facing suffix ("_n"/"_e"/"_s"/"_w") is a hard, unambiguous convention to strip, but a terrain
## name like "grass_2" has no equivalent unambiguous separator -- guessing would risk silently
## merging two unrelated single-tile terrains into one family. Returns terrain_family when set,
## else asset_name unchanged (so it still codegens, as its own singleton family).
static func terrain_family_of(asset_name: String, terrain_family: String) -> String:
	return terrain_family if not terrain_family.is_empty() else asset_name


## Sanitizes an arbitrary name/text fragment into a valid GDScript identifier in CONSTANT_CASE --
## splits on '/', '_', '-', and whitespace, uppercases each token and joins with '_', drops any
## character outside [A-Za-z0-9], and prefixes an underscore if the result would start with a digit
## or be empty (a GDScript identifier can't start with a digit). Used both for `AssetClassWriter`'s
## per-asset/family `_ROWS` StringName keys (`static_assets.gd`/`dynamic_assets.gd` -- one per static
## asset / creature family, no per-asset/family CLASS, see AssetClassWriter's own doc comment for the
## Renderer/Data split) and for `VisualAssets`'s enum member names (`visual_assets.gd`) -- the SAME
## sanitized string is used as both, by design: `VisualAssets`'s getters read a path straight back off
## the enum member's own name via reflection (`EnumType.find_key(member)`), so there's no separate
## per-asset path table to keep in sync (see GAME_ASSET_CLASSES.md's "VisualAssets" section).
## Godot's default `CONSTANT_CASE` for consts/enum values -- exported enum values/identifiers read
## uppercase throughout, matching the rest of the generated files' PascalCase classes/enum types.
static func const_case(raw: String) -> String:
	var tokens := raw.replace("/", " ").replace("_", " ").replace("-", " ").split(" ", false)
	var parts := PackedStringArray()
	for t: String in tokens:
		var clean := _only_alnum(t)
		if clean.is_empty():
			continue
		parts.append(clean.to_upper())
	if parts.is_empty():
		return "_ASSET"
	var out := "_".join(parts)
	if out.substr(0, 1) >= "0" and out.substr(0, 1) <= "9":
		out = "_" + out
	return out


static func _only_alnum(s: String) -> String:
	var out := ""
	for c: String in s:
		if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9"):
			out += c
	return out
