@tool
extends RefCounted
## shader.edit: write or check .gdshader files with the engine's own compiler, and apply a
## shader to a node as a ShaderMaterial with typed uniform values.

const Protocol = preload("res://addons/mcp_loop/bridge/protocol.gd")
const PathGuard = preload("res://addons/mcp_loop/util/path_guard.gd")
const Codec = preload("res://addons/mcp_loop/util/value_codec.gd")
const TextDiff = preload("res://addons/mcp_loop/util/text_diff.gd")
const TextEdits = preload("res://addons/mcp_loop/util/text_edits.gd")

const MAX_BYTES := 256 * 1024
const MAX_DIFF_LINES := 300
const EXTENSIONS := ["gdshader", "gdshaderinc"]
const MAX_PARAMS := 64

var ctx: RefCounted


func _init(context: RefCounted) -> void:
	ctx = context


func register(router: RefCounted) -> void:
	router.register("shader.edit", _shader)


func _shader(p: Dictionary) -> Dictionary:
	match String(p.get("action", "write")):
		"write":
			return _write(p)
		"check":
			return _check(p)
		"apply":
			return _apply(p)
	return Protocol.err(Protocol.INVALID_PARAMS, "action must be write, check or apply.")


## Compiles shader code with the running renderer (the headless dummy renderer compiles too)
## and returns {errors: [{line, message}], uniforms: [...], mode}.
func compile(code: String) -> Dictionary:
	var cursor: int = ctx.log_capture.cursor()
	var sh := Shader.new()
	sh.code = code
	var uniforms := sh.get_shader_uniform_list()
	var errors: Array = []
	var generic: Array = []
	for e: Dictionary in ctx.log_capture.read(cursor, "error").entries:
		if e.level == "shader_error":
			errors.append({"line": int(e.get("line", 0)), "message": String(e.message)})
		else:
			generic.append(String(e.message))
	if errors.is_empty() and not generic.is_empty() and generic.any(func(m: String) -> bool: return m.contains("hader")):
		errors.append({"line": 0, "message": "; ".join(generic)})
	return {"errors": errors, "uniforms": _encode_uniforms(uniforms) if errors.is_empty() else [], "mode": _mode_name(sh.get_mode())}


func _encode_uniforms(list: Array) -> Array:
	var out: Array = []
	for u: Dictionary in list:
		var entry := {"name": String(u.name), "type": type_string(int(u.type))}
		if int(u.type) == TYPE_OBJECT and String(u.get("hint_string", "")) != "":
			entry["type"] = String(u.hint_string)
		elif String(u.get("hint_string", "")) != "":
			entry["hint"] = String(u.hint_string)
		out.append(entry)
	return out


func _mode_name(mode: int) -> String:
	match mode:
		Shader.MODE_SPATIAL:
			return "spatial"
		Shader.MODE_CANVAS_ITEM:
			return "canvas_item"
		Shader.MODE_PARTICLES:
			return "particles"
		Shader.MODE_SKY:
			return "sky"
		Shader.MODE_FOG:
			return "fog"
	return "unknown"


func _compile_error(errors: Array, tool_hint: String) -> Dictionary:
	var lines: Array = errors.map(func(e: Dictionary) -> String: return ("line %d: %s" % [e.line, e.message]) if int(e.line) > 0 else String(e.message))
	return Protocol.err(Protocol.SCRIPT_PARSE_ERROR, "Shader does not compile: " + "; ".join(lines), tool_hint)


func _write(p: Dictionary) -> Dictionary:
	var path := PathGuard.normalize(String(p.get("path", "")))
	var reason := PathGuard.check_write(path, EXTENSIONS)
	if reason != "":
		return Protocol.err(Protocol.PATH_FORBIDDEN, reason)
	var content: Variant = p.get("content")
	var edits: Variant = p.get("edits")
	if (content == null) == (edits == null):
		return Protocol.err(Protocol.INVALID_PARAMS, "Give exactly one of 'content' (whole file) or 'edits' (replacements).")
	var exists := FileAccess.file_exists(path)
	var old := ""
	if exists:
		var snapshot: Dictionary = ctx.file_ops.snapshot_bytes(path)
		if not snapshot.ok:
			return snapshot
		old = snapshot.result.bytes.get_string_from_utf8()
	var replacements := 0
	if edits != null:
		if not exists:
			return Protocol.err(Protocol.FILE_NOT_FOUND, "File not found: %s" % path, "Create a new shader with 'content'.")
		var edited := TextEdits.apply(old, edits)
		if not edited.ok:
			return Protocol.err(Protocol.INVALID_PARAMS, edited.error, edited.get("hint", "Nothing was written."))
		content = edited.content
		replacements = edited.replacements
	if typeof(content) != TYPE_STRING:
		return Protocol.err(Protocol.INVALID_PARAMS, "'content' must be a string.")
	if String(content).to_utf8_buffer().size() > MAX_BYTES:
		return Protocol.err(Protocol.INVALID_PARAMS, "Shader is larger than 256 KB.")
	var result := {"path": path, "created": not exists}
	if path.get_extension().to_lower() == "gdshader":
		var compiled := compile(content)
		if not compiled.errors.is_empty():
			return _compile_error(compiled.errors, "Nothing was written. Fix the code and call shader_edit again.")
		result["mode"] = compiled.mode
		result["uniforms"] = compiled.uniforms
	else:
		result["note"] = "Shader includes are compiled as part of the shaders that #include them; run action check on those."
	if exists:
		var diff := TextDiff.unified(old, content, path)
		var diff_lines := diff.split("\n")
		if diff_lines.size() > MAX_DIFF_LINES:
			diff = "\n".join(diff_lines.slice(0, MAX_DIFF_LINES)) + "\n... (%d more diff lines)" % (diff_lines.size() - MAX_DIFF_LINES)
		result["diff"] = diff
	else:
		result["summary"] = "created %s (%d lines)" % [path, String(content).count("\n") + (0 if String(content).ends_with("\n") or content == "" else 1)]
	if edits != null:
		result["replacements"] = replacements
	if p.get("dry_run", false):
		result["dry_run"] = true
		return Protocol.ok(result)
	if exists and old == content:
		result["unchanged"] = true
		return Protocol.ok(result)
	var saved: Dictionary = ctx.commit_file("write %s" % path, "write_text", [path, content],
		"write_text" if exists else "remove_file", [path, old] if exists else [path])
	if not saved.ok:
		return saved
	return Protocol.ok(result)


func _check(p: Dictionary) -> Dictionary:
	var path := PathGuard.normalize(String(p.get("path", "")))
	var reason := PathGuard.check_read(path)
	if reason != "":
		return Protocol.err(Protocol.PATH_FORBIDDEN, reason)
	if not path.get_extension().to_lower() in EXTENSIONS:
		return Protocol.err(Protocol.INVALID_PARAMS, "check expects a .gdshader or .gdshaderinc file.")
	if not FileAccess.file_exists(path):
		return Protocol.err(Protocol.FILE_NOT_FOUND, "File not found: %s" % path)
	var snapshot: Dictionary = ctx.file_ops.snapshot_bytes(path)
	if not snapshot.ok:
		return snapshot
	if snapshot.result.bytes.size() > MAX_BYTES:
		return Protocol.err(Protocol.INVALID_PARAMS, "Shader is larger than 256 KB.")
	if path.get_extension().to_lower() != "gdshader":
		return Protocol.ok({"path": path, "ok": true, "note": "Shader includes are compiled as part of the shaders that #include them; check those."})
	var compiled := compile(snapshot.result.bytes.get_string_from_utf8())
	return Protocol.ok({"path": path, "ok": compiled.errors.is_empty(), "errors": compiled.errors, "mode": compiled.mode, "uniforms": compiled.uniforms})


func _apply(p: Dictionary) -> Dictionary:
	var root: Node = ctx.edited_root()
	if root == null:
		return ctx.no_scene_error()
	var node_path := String(p.get("node", ""))
	var node: Node = ctx.resolve_node(node_path)
	if node == null:
		return ctx.node_not_found(node_path)
	var prop := ""
	if node is CanvasItem:
		prop = "material"
	elif node is GeometryInstance3D:
		prop = "material_override"
	else:
		return Protocol.err(Protocol.INVALID_PARAMS, "%s is a %s; shaders apply to CanvasItem (2D/UI) or GeometryInstance3D (3D mesh) nodes." % [ctx.rel_path(node), node.get_class()])
	var old: Variant = node.get(prop)
	var path := PathGuard.normalize(String(p.get("path", "")))
	var mat: ShaderMaterial
	if path == "":
		if not (old is ShaderMaterial) or (old as ShaderMaterial).shader == null:
			return Protocol.err(Protocol.INVALID_PARAMS, "Give 'path' (a .gdshader): %s has no shader material yet." % ctx.rel_path(node))
		mat = (old as ShaderMaterial).duplicate()
	else:
		var reason := PathGuard.check_read(path)
		if reason != "":
			return Protocol.err(Protocol.PATH_FORBIDDEN, reason)
		if path.get_extension().to_lower() != "gdshader" or not ResourceLoader.exists(path):
			return Protocol.err(Protocol.FILE_NOT_FOUND, "Shader not found: %s" % path, "Write it first with shader_edit action write.")
		var sh := load(path) as Shader
		if sh == null:
			return Protocol.err(Protocol.INVALID_PARAMS, "%s is not a shader." % path)
		var compiled := compile(sh.code)
		if not compiled.errors.is_empty():
			return _compile_error(compiled.errors, "Nothing was changed. Fix the shader with shader_edit action write.")
		var wanted := "canvas_item" if prop == "material" else "spatial"
		if compiled.mode != wanted:
			return Protocol.err(Protocol.INVALID_PARAMS, "%s is a %s shader; %s needs shader_type %s." % [path, compiled.mode, ctx.rel_path(node), wanted])
		if old is ShaderMaterial and (old as ShaderMaterial).shader == sh:
			mat = (old as ShaderMaterial).duplicate()
		else:
			mat = ShaderMaterial.new()
			mat.shader = sh
	var params: Variant = p.get("params", {})
	if typeof(params) != TYPE_DICTIONARY or params.size() > MAX_PARAMS:
		return Protocol.err(Protocol.INVALID_PARAMS, "'params' must be an object with at most %d uniforms." % MAX_PARAMS)
	var uniforms := {}
	for u: Dictionary in mat.shader.get_shader_uniform_list():
		uniforms[String(u.name)] = u
	var applied := {}
	var errors: Array = []
	for key in params:
		var name := String(key)
		if not uniforms.has(name):
			errors.append("Unknown uniform '%s' (uniforms: %s)." % [name, ", ".join(uniforms.keys())])
			continue
		var u: Dictionary = uniforms[name]
		var r := Codec.decode(params[key], int(u.type))
		if not r.ok:
			errors.append("%s: %s" % [name, r.error])
			continue
		if int(u.type) == TYPE_OBJECT and r.value != null and not (r.value is Texture):
			errors.append("%s: expected a texture like {\"res\": \"res://icon.png\"}." % name)
			continue
		mat.set_shader_parameter(name, r.value)
		applied[name] = Codec.encode(r.value)
	if not errors.is_empty():
		return Protocol.err(Protocol.INVALID_PARAMS, "Invalid params: " + " ".join(errors), "Nothing was changed. shader_edit action check lists the uniforms.")
	var result := {"node": ctx.rel_path(node), "property": prop, "shader": mat.shader.resource_path, "params": applied,
		"uniforms": _encode_uniforms(mat.shader.get_shader_uniform_list())}
	if p.get("dry_run", false):
		result["dry_run"] = true
		return Protocol.ok(result)
	ctx.commit("shader on %s" % node.name, root, func(ur: EditorUndoRedoManager) -> void:
		ur.add_do_property(node, prop, mat)
		ur.add_undo_property(node, prop, old))
	return Protocol.ok(result)
