@tool
extends RefCounted
## resource.edit: create, read and change .tres resource files (materials, themes, curves,
## gradients, label settings, style boxes, project class_name data resources ...).
## Files are serialized by Godot's own ResourceSaver and written through the undoable file path.

const Protocol = preload("res://addons/mcp_loop/bridge/protocol.gd")
const PathGuard = preload("res://addons/mcp_loop/util/path_guard.gd")
const Codec = preload("res://addons/mcp_loop/util/value_codec.gd")
const TextDiff = preload("res://addons/mcp_loop/util/text_diff.gd")

const MAX_BYTES := 1024 * 1024
const MAX_DIFF_LINES := 300
const MAX_PROPERTIES := 200
## Types with their own tools, or that carry code.
const REFUSED_TYPES := ["Script", "PackedScene", "GDExtension", "ShaderInclude", "Shader"]
const REFUSED_PROPERTIES := ["script", "resource_path", "resource_scene_unique_id"]
const SKIP_USAGE := PROPERTY_USAGE_GROUP | PROPERTY_USAGE_CATEGORY | PROPERTY_USAGE_SUBGROUP
const TEMP_DIR := "user://mcp_loop_tmp"

var ctx: RefCounted
var _uid_re := RegEx.create_from_string("uid=\"(uid://[a-z0-9]+)\"")


func _init(context: RefCounted) -> void:
	ctx = context


func register(router: RefCounted) -> void:
	router.register("resource.edit", _resource)


func _resource(p: Dictionary) -> Dictionary:
	match String(p.get("action", "")):
		"create":
			return _create(p)
		"get":
			return _get_resource(p)
		"set":
			return _set_resource(p)
	return Protocol.err(Protocol.INVALID_PARAMS, "action must be create, get or set.")


## A new instance of an engine Resource class, or of a project class_name Resource. Non-@tool
## scripts get the editor's placeholder instance (no game code runs), as in the Inspector.
func instantiate(type: String) -> Dictionary:
	if ClassDB.class_exists(type):
		if not ClassDB.is_parent_class(type, "Resource"):
			return {"ok": false, "error": "%s is not a Resource class." % type}
		for refused: String in REFUSED_TYPES:
			if type == refused or ClassDB.is_parent_class(type, refused):
				return {"ok": false, "error": "%s files are not created here: use script_write for scripts, scene_create for scenes, shader_edit for shaders." % type}
		if not ClassDB.can_instantiate(type):
			return {"ok": false, "error": "%s is abstract; use a concrete subclass (class_info lists a class's parents)." % type}
		return {"ok": true, "resource": ClassDB.instantiate(type)}
	for g: Dictionary in ProjectSettings.get_global_class_list():
		if String(g["class"]) != type:
			continue
		var script := load(String(g["path"])) as Script
		if script == null:
			return {"ok": false, "error": "Could not load the script of class_name %s (%s)." % [type, g["path"]]}
		var base := String(script.get_instance_base_type())
		if not ClassDB.is_parent_class(base, "Resource"):
			return {"ok": false, "error": "class_name %s extends %s, not Resource." % [type, base]}
		if script.is_tool():
			return {"ok": false, "error": "class_name %s is a @tool script: creating it would run its code in the editor." % type,
				"hint": "Create this resource in the Inspector, or remove @tool if the resource only holds data."}
		var res: Resource = ClassDB.instantiate(base)
		res.set_script(script)
		return {"ok": true, "resource": res}
	return {"ok": false, "error": "Unknown resource type '%s'." % type, "hint": "Use an engine class such as StandardMaterial3D, Theme, Curve, Gradient, LabelSettings or StyleBoxFlat, or a class_name that extends Resource."}


func _apply_properties(res: Resource, props: Variant) -> Dictionary:
	if props == null:
		return {"ok": true, "changes": {}}
	if typeof(props) != TYPE_DICTIONARY or props.size() > MAX_PROPERTIES:
		return {"ok": false, "error": Protocol.err(Protocol.INVALID_PARAMS, "'properties' must be an object with at most %d entries." % MAX_PROPERTIES)}
	for key in props:
		if String(key).split(":")[0] in REFUSED_PROPERTIES:
			return {"ok": false, "error": Protocol.err(Protocol.INVALID_PARAMS, "'%s' is not a data property; the type is chosen with 'type' and the file with 'path'." % key)}
	# Some properties exist only after others are set (a ShaderMaterial's shader_parameter/*
	# appear once its shader is set), so apply in rounds; `res` is a private copy until saved.
	var pending: Dictionary = props
	var changes := {}
	while not pending.is_empty():
		var ready := {}
		var later := {}
		for key in pending:
			if ctx._find_property(res, String(key).split(":")[0]).is_empty():
				later[key] = pending[key]
			else:
				ready[key] = pending[key]
		var hint := ""
		if ready.is_empty():
			# Nothing more can be placed: let the decoder name the unknown properties.
			ready = later
			later = {}
			hint = Codec.dependent_hint(res, String(ready.keys()[0]))
		var decoded: Dictionary = ctx.decode_properties(res, ready)
		if not decoded.ok:
			return {"ok": false, "error": Protocol.err(Protocol.INVALID_PARAMS, "Invalid properties: " + " ".join(decoded.errors) + hint,
				"Nothing was written. resource_edit action get shows current values; class_info lists a class's properties.")}
		var merge_errors: Array = []
		var values: Dictionary = ctx.merge_indexed(res, decoded.values, merge_errors)
		if not merge_errors.is_empty():
			return {"ok": false, "error": ctx.invalid_properties(merge_errors)}
		for k in decoded.values:
			changes[k] = {"before": Codec.encode(res.get_indexed(NodePath(k)))}
		for base in values:
			res.set(base, values[base])
		pending = later
	for k in changes:
		changes[k]["after"] = Codec.encode(res.get_indexed(NodePath(k)))
	return {"ok": true, "changes": changes}


## Godot's text serialization of `res`, saved to a temporary user:// file and read back.
func serialize(res: Resource) -> Dictionary:
	var dir := ProjectSettings.globalize_path(TEMP_DIR)
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return Protocol.err(Protocol.INTERNAL, "Could not create a temporary folder for serialization.")
	var tmp := TEMP_DIR.path_join("res-%s.tres" % Crypto.new().generate_random_bytes(8).hex_encode())
	var error := ResourceSaver.save(res, tmp)
	if error != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
		return Protocol.err(Protocol.INTERNAL, "Godot could not serialize the resource: %s." % error_string(error))
	var text := FileAccess.get_file_as_string(tmp)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	if text == "" or text.to_utf8_buffer().size() > MAX_BYTES:
		return Protocol.err(Protocol.INVALID_PARAMS, "The serialized resource is empty or larger than 1 MB.")
	return Protocol.ok({"text": text})


## Puts `uid` into the [gd_resource ...] header so an edited file keeps its identity.
func with_uid(text: String, uid: String) -> String:
	var end := text.find("]")
	if uid == "" or end < 0 or not text.begins_with("[gd_resource"):
		return text
	var header := text.substr(0, end)
	var m := _uid_re.search(header)
	if m != null:
		header = header.substr(0, m.get_start()) + "uid=\"%s\"" % uid + header.substr(m.get_end())
	else:
		header += " uid=\"%s\"" % uid
	return header + text.substr(end)


func header_uid(text: String) -> String:
	var end := text.find("]")
	if end < 0:
		return ""
	var m := _uid_re.search(text.substr(0, end))
	return m.get_string(1) if m != null else ""


func _check_path(path: String) -> String:
	var reason := PathGuard.check_write(path, ["tres"])
	if reason != "":
		return reason
	return ""


func _create(p: Dictionary) -> Dictionary:
	var path := PathGuard.normalize(String(p.get("path", "")))
	var reason := _check_path(path)
	if reason != "":
		return Protocol.err(Protocol.PATH_FORBIDDEN, reason)
	if FileAccess.file_exists(path):
		return Protocol.err(Protocol.ALREADY_EXISTS, "%s already exists." % path, "Change it with action set, or choose another path.")
	var made := instantiate(String(p.get("type", "")))
	if not made.ok:
		return Protocol.err(Protocol.INVALID_PARAMS, made.error, made.get("hint", ""))
	var res: Resource = made.resource
	var applied := _apply_properties(res, p.get("properties"))
	if not applied.ok:
		return applied.error
	var serialized := serialize(res)
	if not serialized.ok:
		return serialized
	var text := with_uid(serialized.result.text, ResourceUID.id_to_text(ResourceUID.create_id()))
	var result := {"path": path, "type": _type_name(res), "created": true, "properties": _values_of(applied.changes),
		"summary": "created %s (%d lines)" % [path, text.count("\n")]}
	if p.get("dry_run", false):
		result["dry_run"] = true
		result["content"] = text
		return Protocol.ok(result)
	var saved: Dictionary = ctx.commit_file("create %s" % path, "write_text", [path, text], "remove_file", [path])
	if not saved.ok:
		return saved
	return Protocol.ok(result)


func _load_fresh(path: String) -> Dictionary:
	var reason := PathGuard.check_read(path)
	if reason != "":
		return Protocol.err(Protocol.PATH_FORBIDDEN, reason)
	if path.get_extension().to_lower() != "tres":
		return Protocol.err(Protocol.INVALID_PARAMS, "resource_edit works on text resources (.tres).", "Binary .res files and other formats are not edited here.")
	if not FileAccess.file_exists(path):
		return Protocol.err(Protocol.FILE_NOT_FOUND, "File not found: %s" % path, "Create it with action create.")
	var res := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if res == null:
		return Protocol.err(Protocol.INVALID_PARAMS, "Godot could not load %s." % path, "Check the file with script_read; logs_read shows the loader's error.")
	return Protocol.ok({"resource": res})


func _get_resource(p: Dictionary) -> Dictionary:
	var path := PathGuard.normalize(String(p.get("path", "")))
	var loaded := _load_fresh(path)
	if not loaded.ok:
		return loaded
	var res: Resource = loaded.result.resource
	var out := {}
	var names: Variant = p.get("properties", null)
	if typeof(names) == TYPE_ARRAY and not names.is_empty():
		for k in names:
			var key := String(k)
			if ctx._find_property(res, key.split(":")[0]).is_empty():
				return Protocol.err(Protocol.INVALID_PARAMS, "%s has no property '%s'." % [_type_name(res), key])
			out[key] = Codec.encode(res.get_indexed(NodePath(key)))
	else:
		var cls := res.get_class()
		for info: Dictionary in res.get_property_list():
			if info.usage & SKIP_USAGE or not (info.usage & PROPERTY_USAGE_STORAGE):
				continue
			var name := String(info.name)
			if name == "script" or name.begins_with("resource_"):
				continue
			var value: Variant = res.get(name)
			var is_script_var: bool = info.usage & PROPERTY_USAGE_SCRIPT_VARIABLE
			if not is_script_var:
				var def: Variant = ClassDB.class_get_property_default_value(cls, name)
				if typeof(def) == typeof(value) and def == value:
					continue
			out[name] = Codec.encode(value)
			if out.size() >= MAX_PROPERTIES:
				break
	return Protocol.ok({"path": path, "type": _type_name(res), "base_type": res.get_class(), "properties": out})


func _set_resource(p: Dictionary) -> Dictionary:
	var path := PathGuard.normalize(String(p.get("path", "")))
	var reason := _check_path(path)
	if reason != "":
		return Protocol.err(Protocol.PATH_FORBIDDEN, reason)
	var props: Variant = p.get("properties")
	if typeof(props) != TYPE_DICTIONARY or props.is_empty():
		return Protocol.err(Protocol.INVALID_PARAMS, "'properties' must be a non-empty object.")
	var loaded := _load_fresh(path)
	if not loaded.ok:
		return loaded
	var res: Resource = loaded.result.resource
	if res.get_script() != null and (res.get_script() as Script).is_tool():
		return Protocol.err(Protocol.INVALID_PARAMS, "%s uses a @tool script; editing it here would run that code in the editor." % path, "Edit it in the Inspector.")
	var snapshot: Dictionary = ctx.file_ops.snapshot_bytes(path)
	if not snapshot.ok:
		return snapshot
	var old: String = snapshot.result.bytes.get_string_from_utf8()
	var applied := _apply_properties(res, props)
	if not applied.ok:
		return applied.error
	var serialized := serialize(res)
	if not serialized.ok:
		return serialized
	var text := with_uid(serialized.result.text, header_uid(old))
	var result := {"path": path, "type": _type_name(res), "changes": applied.changes}
	var diff := TextDiff.unified(old, text, path)
	var diff_lines := diff.split("\n")
	if diff_lines.size() > MAX_DIFF_LINES:
		diff = "\n".join(diff_lines.slice(0, MAX_DIFF_LINES)) + "\n... (%d more diff lines)" % (diff_lines.size() - MAX_DIFF_LINES)
	result["diff"] = diff
	if p.get("dry_run", false):
		result["dry_run"] = true
		return Protocol.ok(result)
	if old == text:
		result["unchanged"] = true
		return Protocol.ok(result)
	var saved: Dictionary = ctx.commit_file("set %s" % path, "write_text", [path, text], "write_text", [path, old])
	if not saved.ok:
		return saved
	return Protocol.ok(result)


func _type_name(res: Resource) -> String:
	var script := res.get_script() as Script
	if script != null and String(script.get_global_name()) != "":
		return String(script.get_global_name())
	return res.get_class()


func _values_of(changes: Dictionary) -> Dictionary:
	var out := {}
	for k in changes:
		out[k] = changes[k].after
	return out
