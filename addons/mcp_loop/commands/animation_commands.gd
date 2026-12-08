@tool
extends RefCounted
## animation.edit: list, read, create and change animations of an AnimationPlayer in the
## edited scene. Every change replaces the Animation in its library as one undoable step
## (do: the edited copy, undo: the original instance).

const Protocol = preload("res://addons/mcp_loop/bridge/protocol.gd")
const Codec = preload("res://addons/mcp_loop/util/value_codec.gd")

const MAX_KEYS := 1000
const MAX_LISTED_KEYS := 200
const MAX_LISTED_TRACKS := 100
const MAX_LENGTH := 3600.0
const LOOP := {"none": Animation.LOOP_NONE, "linear": Animation.LOOP_LINEAR, "pingpong": Animation.LOOP_PINGPONG}
const INTERPOLATION := {"nearest": Animation.INTERPOLATION_NEAREST, "linear": Animation.INTERPOLATION_LINEAR,
	"cubic": Animation.INTERPOLATION_CUBIC, "linear_angle": Animation.INTERPOLATION_LINEAR_ANGLE,
	"cubic_angle": Animation.INTERPOLATION_CUBIC_ANGLE}
const UPDATE := {"continuous": Animation.UPDATE_CONTINUOUS, "discrete": Animation.UPDATE_DISCRETE, "capture": Animation.UPDATE_CAPTURE}
const TRACK_TYPES := {Animation.TYPE_VALUE: "value", Animation.TYPE_POSITION_3D: "position_3d", Animation.TYPE_ROTATION_3D: "rotation_3d",
	Animation.TYPE_SCALE_3D: "scale_3d", Animation.TYPE_BLEND_SHAPE: "blend_shape", Animation.TYPE_METHOD: "method",
	Animation.TYPE_BEZIER: "bezier", Animation.TYPE_AUDIO: "audio", Animation.TYPE_ANIMATION: "animation"}
## Values of these types jump between keys; the editor uses discrete updates for them too.
const DISCRETE_TYPES := [TYPE_BOOL, TYPE_INT, TYPE_STRING, TYPE_STRING_NAME, TYPE_NODE_PATH, TYPE_OBJECT]

var ctx: RefCounted


func _init(context: RefCounted) -> void:
	ctx = context


func register(router: RefCounted) -> void:
	router.register("animation.edit", _animation)


func _animation(p: Dictionary) -> Dictionary:
	var root: Node = ctx.edited_root()
	if root == null:
		return ctx.no_scene_error()
	var found := _player(root, String(p.get("player", "")))
	if not found.ok:
		return found
	var player: AnimationPlayer = found.result.player
	var action := String(p.get("action", "list"))
	match action:
		"list":
			return _list(player)
		"get":
			return _get_animation(player, p)
		"create":
			return _create(root, player, p)
		"update", "delete", "set_track", "remove_track":
			return _change(root, player, action, p)
	return Protocol.err(Protocol.INVALID_PARAMS, "action must be list, get, create, update, delete, set_track or remove_track.")


func _player(root: Node, path: String) -> Dictionary:
	if path != "":
		var node: Node = ctx.resolve_node(path)
		if node == null:
			return ctx.node_not_found(path)
		if not node is AnimationPlayer:
			return Protocol.err(Protocol.INVALID_PARAMS, "%s is a %s, not an AnimationPlayer." % [ctx.rel_path(node), node.get_class()])
		return Protocol.ok({"player": node})
	var players: Array = []
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is AnimationPlayer:
			players.append(n)
		for c in n.get_children():
			if c.owner == root:
				stack.append(c)
	if players.size() == 1:
		return Protocol.ok({"player": players[0]})
	if players.is_empty():
		return Protocol.err(Protocol.NODE_NOT_FOUND, "The edited scene has no AnimationPlayer.", "Add one with node_add {\"type\": \"AnimationPlayer\"}, then create animations here.")
	return Protocol.err(Protocol.INVALID_PARAMS, "The scene has several AnimationPlayers; choose one with 'player'.",
		"Players: %s" % ", ".join(players.map(func(n: Node) -> String: return ctx.rel_path(n))))


## "lib/name" or "name" (the default library "").
static func split_name(full: String) -> Array:
	var slash := full.find("/")
	if slash < 0:
		return ["", full]
	return [full.substr(0, slash), full.substr(slash + 1)]


static func valid_animation_name(name: String) -> bool:
	if name == "" or name.length() > 128:
		return false
	for c in ["/", ":", ",", "[", "]", "\n", "\r", "\t"]:
		if name.contains(c):
			return false
	return true


## True when `res` is saved with `root`'s scene (built in) — not in its own file and not in
## another scene that is instanced here.
func _owned_by_scene(res: Resource, root: Node) -> bool:
	var path := res.resource_path
	if path == "":
		return true
	var cut := path.find("::")
	return cut >= 0 and path.substr(0, cut) == root.scene_file_path


func _not_owned(res: Resource, what: String) -> Dictionary:
	var file := res.resource_path.get_slice("::", 0)
	return Protocol.err(Protocol.INVALID_PARAMS, "This %s is saved in %s, not in the edited scene; changing it here would change every scene that uses it." % [what, file],
		"Open that file's scene to edit it, or create a new animation in this scene.")


func _loop_name(mode: int) -> String:
	for k in LOOP:
		if LOOP[k] == mode:
			return k
	return "none"


func _list(player: AnimationPlayer) -> Dictionary:
	var out: Array = []
	for lib_name: StringName in player.get_animation_library_list():
		var lib := player.get_animation_library(lib_name)
		for anim_name: StringName in lib.get_animation_list():
			var anim := lib.get_animation(anim_name)
			var full := String(anim_name) if String(lib_name) == "" else "%s/%s" % [lib_name, anim_name]
			out.append({"name": full, "length": anim.length, "loop": _loop_name(anim.loop_mode), "tracks": anim.get_track_count()})
	return Protocol.ok({"player": ctx.rel_path(player), "root_node": String(player.root_node), "autoplay": String(player.autoplay), "animations": out})


func _get_animation(player: AnimationPlayer, p: Dictionary) -> Dictionary:
	var full := String(p.get("animation", ""))
	if not player.has_animation(full):
		return _missing(player, full)
	var anim := player.get_animation(full)
	var tracks: Array = []
	for i in mini(anim.get_track_count(), MAX_LISTED_TRACKS):
		var type := anim.track_get_type(i)
		var t := {"index": i, "type": TRACK_TYPES.get(type, str(type)), "path": String(anim.track_get_path(i))}
		if type == Animation.TYPE_VALUE:
			t["update"] = UPDATE.find_key(anim.value_track_get_update_mode(i))
		if type in [Animation.TYPE_VALUE, Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D, Animation.TYPE_BLEND_SHAPE]:
			t["interpolation"] = INTERPOLATION.find_key(anim.track_get_interpolation_type(i))
		var keys: Array = []
		var count := anim.track_get_key_count(i)
		for k in mini(count, MAX_LISTED_KEYS):
			var key := {"time": snappedf(anim.track_get_key_time(i, k), 0.0001)}
			if type == Animation.TYPE_METHOD:
				key["method"] = String(anim.method_track_get_name(i, k))
				key["args"] = Codec.encode(anim.method_track_get_params(i, k))
			else:
				key["value"] = Codec.encode(anim.track_get_key_value(i, k))
			if not is_equal_approx(anim.track_get_key_transition(i, k), 1.0):
				key["transition"] = anim.track_get_key_transition(i, k)
			keys.append(key)
		t["keys"] = keys
		if count > MAX_LISTED_KEYS:
			t["keys_total"] = count
		tracks.append(t)
	var out := {"name": full, "length": snappedf(anim.length, 0.0001), "loop": _loop_name(anim.loop_mode), "step": snappedf(anim.step, 0.0001), "tracks": tracks}
	if anim.get_track_count() > MAX_LISTED_TRACKS:
		out["tracks_total"] = anim.get_track_count()
	return Protocol.ok(out)


func _missing(player: AnimationPlayer, full: String) -> Dictionary:
	return Protocol.err(Protocol.INVALID_PARAMS, "No animation \"%s\" in %s." % [full, ctx.rel_path(player)],
		"Animations: %s. Create one with action create." % ", ".join(Array(player.get_animation_list()).map(func(n: StringName) -> String: return String(n))))


func _apply_settings(anim: Animation, p: Dictionary) -> String:
	if p.has("length"):
		var length := float(p.length)
		if length <= 0.0 or length > MAX_LENGTH:
			return "length must be between 0 and %d seconds." % int(MAX_LENGTH)
		anim.length = length
	if p.has("loop"):
		if not LOOP.has(String(p.loop)):
			return "loop must be none, linear or pingpong."
		anim.loop_mode = LOOP[String(p.loop)]
	if p.has("step"):
		var step := float(p.step)
		if step < 0.0 or step > 10.0:
			return "step must be between 0 and 10 seconds."
		anim.step = step
	return ""


func _create(root: Node, player: AnimationPlayer, p: Dictionary) -> Dictionary:
	var full := String(p.get("animation", ""))
	var parts := split_name(full)
	if not valid_animation_name(parts[1]) or (parts[0] != "" and not valid_animation_name(parts[0])):
		return Protocol.err(Protocol.INVALID_PARAMS, "Invalid animation name \"%s\" (no / : , [ ] inside a name; \"library/name\" picks a library)." % full)
	if player.has_animation(full):
		return Protocol.err(Protocol.ALREADY_EXISTS, "Animation \"%s\" already exists." % full, "Change it with update or set_track.")
	var anim := Animation.new()
	anim.length = 1.0
	var bad := _apply_settings(anim, p)
	if bad != "":
		return Protocol.err(Protocol.INVALID_PARAMS, bad)
	var lib: AnimationLibrary = null
	var new_lib := false
	if player.has_animation_library(parts[0]):
		lib = player.get_animation_library(parts[0])
		if not _owned_by_scene(lib, root):
			return _not_owned(lib, "animation library")
	else:
		lib = AnimationLibrary.new()
		new_lib = true
	var autoplay: bool = p.get("autoplay", false)
	var old_autoplay := String(player.autoplay)
	var info := {"player": ctx.rel_path(player), "animation": full, "length": anim.length, "loop": _loop_name(anim.loop_mode), "created": true}
	if autoplay:
		info["autoplay"] = true
	if p.get("dry_run", false):
		info["dry_run"] = true
		return Protocol.ok(info)
	ctx.commit("create animation %s" % full, root, func(ur: EditorUndoRedoManager) -> void:
		if new_lib:
			ur.add_do_method(lib, "add_animation", parts[1], anim)
			ur.add_do_method(player, "add_animation_library", parts[0], lib)
			ur.add_undo_method(player, "remove_animation_library", parts[0])
		else:
			ur.add_do_method(lib, "add_animation", parts[1], anim)
			ur.add_undo_method(lib, "remove_animation", parts[1])
		if autoplay:
			ur.add_do_property(player, "autoplay", full)
			ur.add_undo_property(player, "autoplay", old_autoplay))
	return Protocol.ok(info)


func _change(root: Node, player: AnimationPlayer, action: String, p: Dictionary) -> Dictionary:
	var full := String(p.get("animation", ""))
	if not player.has_animation(full):
		return _missing(player, full)
	var parts := split_name(full)
	var lib := player.get_animation_library(parts[0])
	if lib == null:
		return _missing(player, full)
	if not _owned_by_scene(lib, root):
		return _not_owned(lib, "animation library")
	var anim := lib.get_animation(parts[1])
	if not _owned_by_scene(anim, root):
		return _not_owned(anim, "animation")
	var info := {"player": ctx.rel_path(player), "animation": full}
	if action == "delete":
		info["deleted"] = true
		if p.get("dry_run", false):
			info["dry_run"] = true
			return Protocol.ok(info)
		var old_autoplay := String(player.autoplay)
		ctx.commit("delete animation %s" % full, root, func(ur: EditorUndoRedoManager) -> void:
			ur.add_do_method(lib, "remove_animation", parts[1])
			ur.add_undo_method(lib, "add_animation", parts[1], anim)
			if old_autoplay == full:
				ur.add_do_property(player, "autoplay", "")
				ur.add_undo_property(player, "autoplay", old_autoplay))
		return Protocol.ok(info)
	var copy := anim.duplicate(true) as Animation
	var built: Dictionary
	match action:
		"update":
			var bad := _apply_settings(copy, p)
			if bad != "":
				return Protocol.err(Protocol.INVALID_PARAMS, bad)
			built = Protocol.ok({"length": snappedf(copy.length, 0.0001), "loop": _loop_name(copy.loop_mode), "step": snappedf(copy.step, 0.0001)})
		"set_track":
			built = _set_track(root, player, copy, p)
		"remove_track":
			built = _remove_track(copy, p)
	if not built.ok:
		return built
	info.merge(built.result)
	if p.get("dry_run", false):
		info["dry_run"] = true
		return Protocol.ok(info)
	ctx.commit("%s %s" % [action, full], root, func(ur: EditorUndoRedoManager) -> void:
		ur.add_do_method(lib, "add_animation", parts[1], copy)
		ur.add_undo_method(lib, "add_animation", parts[1], anim))
	return Protocol.ok(info)


## Node that track paths are relative to (AnimationPlayer.root_node, normally its parent).
func _track_base(root: Node, player: AnimationPlayer) -> Node:
	var base := player.get_node_or_null(player.root_node)
	if base == null or not (base == root or root.is_ancestor_of(base)):
		return null
	return base


func _set_track(root: Node, player: AnimationPlayer, anim: Animation, p: Dictionary) -> Dictionary:
	var path := String(p.get("path", ""))
	var kind := String(p.get("type", "value"))
	if kind != "value" and kind != "method":
		return Protocol.err(Protocol.INVALID_PARAMS, "type must be value or method.")
	var keys: Variant = p.get("keys", [])
	if typeof(keys) != TYPE_ARRAY or keys.is_empty() or keys.size() > MAX_KEYS:
		return Protocol.err(Protocol.INVALID_PARAMS, "'keys' must be a list of 1 to %d keys." % MAX_KEYS)
	var base := _track_base(root, player)
	if base == null:
		return Protocol.err(Protocol.INVALID_PARAMS, "The player's root_node (%s) is not in the edited scene." % player.root_node)
	var np := NodePath(path)
	var node_part := NodePath(np.get_concatenated_names())
	var prop := String(np.get_concatenated_subnames())
	var target := base.get_node_or_null(node_part) if np.get_name_count() > 0 else base
	if path == "" or target == null or not (target == root or root.is_ancestor_of(target)):
		return Protocol.err(Protocol.NODE_NOT_FOUND, "No node at '%s' relative to the player's root node %s." % [node_part, ctx.rel_path(base)],
			"Track paths look like \"Sprite2D:position\" or \"Body/Arm:rotation\" (relative to %s)." % ctx.rel_path(base))
	var type := Animation.TYPE_VALUE if kind == "value" else Animation.TYPE_METHOD
	if kind == "value" and prop == "":
		return Protocol.err(Protocol.INVALID_PARAMS, "A value track path needs a property after ':', e.g. \"%s:position\"." % node_part)
	if kind == "method" and prop != "":
		return Protocol.err(Protocol.INVALID_PARAMS, "A method track path is a node path without ':property'.")
	var decoded_keys: Array = []
	var value_type := TYPE_NIL
	for k: Variant in keys:
		if typeof(k) != TYPE_DICTIONARY or not k.has("time"):
			return Protocol.err(Protocol.INVALID_PARAMS, "Each key is an object with 'time' and 'value' (or 'method' and 'args').")
		var time := float(k.time)
		if time < 0.0 or time > anim.length + 0.0001:
			return Protocol.err(Protocol.INVALID_PARAMS, "Key time %s is outside the animation (0 to %s s)." % [k.time, anim.length],
				"Lengthen it first with action update {length}.")
		var transition := float(k.get("transition", 1.0))
		if kind == "value":
			if not k.has("value"):
				return Protocol.err(Protocol.INVALID_PARAMS, "Value keys need 'value'.")
			var d: Dictionary = ctx.decode_properties(target, {prop: k.value})
			if not d.ok:
				return Protocol.err(Protocol.INVALID_PARAMS, "Key at %ss: %s" % [k.time, " ".join(d.errors)], "node_get shows the property's current value and type.")
			value_type = typeof(d.values[prop])
			decoded_keys.append([time, d.values[prop], transition])
		else:
			var method := String(k.get("method", ""))
			if not method.is_valid_identifier():
				return Protocol.err(Protocol.INVALID_PARAMS, "Method keys need 'method' (a function name).")
			if not _has_method(target, method):
				return Protocol.err(Protocol.INVALID_PARAMS, "%s has no method \"%s\"." % [ctx.rel_path(target), method], "Add it to the node's script with script_edit first.")
			var args: Variant = k.get("args", [])
			if typeof(args) != TYPE_ARRAY or args.size() > 16:
				return Protocol.err(Protocol.INVALID_PARAMS, "'args' must be a list of at most 16 values.")
			decoded_keys.append([time, {"method": StringName(method), "args": args}, transition])
	var index := anim.find_track(np, type)
	var replaced := index >= 0
	if replaced:
		while anim.track_get_key_count(index) > 0:
			anim.track_remove_key(index, 0)
	else:
		index = anim.add_track(type)
		anim.track_set_path(index, np)
	if kind == "value":
		var discrete := value_type in DISCRETE_TYPES
		var update := String(p.get("update", "discrete" if discrete else "continuous"))
		var interpolation := String(p.get("interpolation", "nearest" if discrete else "linear"))
		if not UPDATE.has(update):
			return Protocol.err(Protocol.INVALID_PARAMS, "update must be continuous, discrete or capture.")
		if not INTERPOLATION.has(interpolation):
			return Protocol.err(Protocol.INVALID_PARAMS, "interpolation must be nearest, linear, cubic, linear_angle or cubic_angle.")
		anim.value_track_set_update_mode(index, UPDATE[update])
		anim.track_set_interpolation_type(index, INTERPOLATION[interpolation])
	for key: Array in decoded_keys:
		anim.track_insert_key(index, key[0], key[1], key[2])
	return Protocol.ok({"track": {"index": index, "type": kind, "path": path, "keys": anim.track_get_key_count(index), "replaced": replaced}})


func _remove_track(anim: Animation, p: Dictionary) -> Dictionary:
	var path := NodePath(String(p.get("path", "")))
	for i in anim.get_track_count():
		if anim.track_get_path(i) == path:
			anim.remove_track(i)
			return Protocol.ok({"removed_track": String(path)})
	var paths: Array = []
	for i in anim.get_track_count():
		paths.append(String(anim.track_get_path(i)))
	return Protocol.err(Protocol.INVALID_PARAMS, "No track \"%s\"." % path, "Tracks: %s" % ", ".join(paths))


func _has_method(target: Node, method: String) -> bool:
	var script: Script = target.get_script()
	while script != null:
		for m: Dictionary in script.get_script_method_list():
			if String(m.name) == method:
				return true
		script = script.get_base_script()
	return ClassDB.class_has_method(target.get_class(), method)
