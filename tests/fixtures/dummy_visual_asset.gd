## Test fixture standing in for a real, per-export-generated visual_asset.gd (see
## documents/asset_class_writer.gd / documents/asset_class_writer_test.gd) -- StaticAssets'/
## DynamicAssets' generated spawn_immutable/spawn_shader_move/spawn_vx/spawn_mesh_move methods
## (2026-08-23) reference it via a same-file `const _VisualAsset := preload(visual_asset_res_path)`,
## same idiom as `_render_common.gd`'s `dummy_render_common.gd` fixture above -- NOT a `class_name`
## (a global class_name declared inside a purely in-memory `GDScript.new()+reload()`'d script is
## never registered project-wide, so it wouldn't help an isolated reload() of static_assets.gd/
## dynamic_assets.gd anyway, and would instead collide with the real generated visual_asset.gd's own
## `class_name Visual_asset` when THAT gets reload()'d standalone by its own test). Minimal shape:
## one `none`-sentinel enum + 1-line getter per Visual_asset category, same as the real generator's
## own zero-row output.
extends RefCounted

enum Static { none }
enum Shader_move { none }
enum Mesh_move { none }
enum VX { none }

static func get_immutable_path(s: Static) -> StringName:
	return StringName(Static.find_key(s))

static func get_shader_move_path(sm: Shader_move) -> StringName:
	return StringName(Shader_move.find_key(sm))

static func get_mesh_move_path(mm: Mesh_move) -> StringName:
	return StringName(Mesh_move.find_key(mm))

static func get_vx_path(v: VX) -> StringName:
	return StringName(VX.find_key(v))
