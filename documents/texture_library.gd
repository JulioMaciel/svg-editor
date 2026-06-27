class_name TextureLibrary
extends RefCounted
## Collection of TextureRecipes, keyed by stable int id, with a marker-color lookup — a face's
## flat `fill` resolves to a recipe through this (see CLAUDE.md "Texturized colors"). Enforces
## marker colors stay distinct (MIN_MARKER_DISTANCE, with margin over ShaderCodegen.EPSILON) since
## the game shader matches by color within a tolerance; two close markers would visually collide.
## Game-wide, not per-document — see TextureLibraryIO for its standalone JSON file.

const MIN_MARKER_DISTANCE := 0.08  # must clear ShaderCodegen.EPSILON with margin

var _recipes: Dictionary[int, TextureRecipe] = {}
var _next_id: int = 1


func add(name: String, marker_color: Color, tiling: float = 32.0) -> int:
	var id := _next_id
	_next_id += 1
	_recipes[id] = TextureRecipe.new(id, name, marker_color, tiling)
	return id


func remove(id: int) -> void:
	_recipes.erase(id)


## Overwrites the recipe stored under `recipe.id` — a no-op if that id isn't present. Editing now
## happens live on the stored recipe object itself (see TextureGraphEditor), so this is mostly
## used by tests and bulk replacements rather than the normal edit path.
func replace(recipe: TextureRecipe) -> void:
	if _recipes.has(recipe.id):
		_recipes[recipe.id] = recipe


func get_recipe(id: int) -> TextureRecipe:
	return _recipes.get(id)


func recipes() -> Array[TextureRecipe]:
	var out: Array[TextureRecipe] = []
	for id in _recipes:
		out.append(_recipes[id])
	return out


func ids() -> Array[int]:
	var out: Array[int] = []
	for id in _recipes:
		out.append(int(id))
	return out


func size() -> int:
	return _recipes.size()


## The recipe whose marker color matches `c` within `eps`, or null if `c` is just a flat color.
func recipe_for_color(c: Color, eps: float = 0.02) -> TextureRecipe:
	for id in _recipes:
		var r: TextureRecipe = _recipes[id]
		if _color_distance(r.marker_color, c) < eps:
			return r
	return null


## True if `c` is far enough from every other registered marker color to be used as a new marker
## (or as an ordinary flat paint color without colliding with a texture).
func is_marker_available(c: Color, ignore_id: int = -1) -> bool:
	for id in _recipes:
		if id == ignore_id:
			continue
		var r: TextureRecipe = _recipes[id]
		if _color_distance(r.marker_color, c) < MIN_MARKER_DISTANCE:
			return false
	return true


static func _color_distance(a: Color, b: Color) -> float:
	return sqrt(pow(a.r - b.r, 2) + pow(a.g - b.g, 2) + pow(a.b - b.b, 2) + pow(a.a - b.a, 2))


func to_json() -> Dictionary:
	var items: Array = []
	for id in _recipes:
		items.append(_recipes[id].to_json())
	return {"version": 1, "next_id": _next_id, "recipes": items}


func from_json(d: Dictionary) -> void:
	_recipes.clear()
	_next_id = int(d.get("next_id", 1))
	var items: Array = d.get("recipes", [])
	for item in items:
		var r := TextureRecipe.from_json(item)
		_recipes[r.id] = r
