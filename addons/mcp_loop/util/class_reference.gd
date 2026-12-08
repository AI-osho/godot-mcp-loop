@tool
extends RefCounted
## Engine API lookup for agents: the methods, properties, signals and constants of an engine
## class or a project `class_name`, as the running Godot build reports them. Read-only.

const Protocol = preload("res://addons/mcp_loop/bridge/protocol.gd")

const LIMIT := 300
const SKIP_USAGE := PROPERTY_USAGE_CATEGORY | PROPERTY_USAGE_GROUP | PROPERTY_USAGE_SUBGROUP | PROPERTY_USAGE_INTERNAL


static func describe(p: Dictionary) -> Dictionary:
	var name := String(p.get("class", "")).strip_edges()
	var filter := String(p.get("filter", "")).strip_edges().to_lower()
	var inherited := bool(p.get("inherited", false))
	if name.is_empty():
		return Protocol.err(Protocol.INVALID_PARAMS, "class is required.", "For example \"CharacterBody2D\" or a class_name from the project.")
	var global := _global_class(name)
	var script: Script = null
	var native := name
	if not global.is_empty():
		script = ResourceLoader.load(String(global.path), "Script") as Script
		if script == null:
			return Protocol.err(Protocol.INTERNAL, "The script of class_name %s (%s) could not be loaded." % [name, global.path], "Fix its errors with script_read / logs_read first.")
		native = String(script.get_instance_base_type())
	elif not ClassDB.class_exists(name):
		return Protocol.err(Protocol.INVALID_PARAMS, "No engine class or class_name called \"%s\"." % name, _suggest(name))
	var out := {"class": name, "kind": "script" if script != null else "engine", "inherits": _chain(script, native)}
	if script != null:
		out["path"] = String(global.path)
	var methods: Array = []
	var properties: Array = []
	var signals: Array = []
	var constants := {}
	if script != null:
		for m: Dictionary in script.get_script_method_list():
			methods.append(method_text(m))
		for prop: Dictionary in script.get_script_property_list():
			if not (int(prop.get("usage", 0)) & SKIP_USAGE):
				properties.append("%s: %s" % [prop.name, type_text(prop)])
		for s: Dictionary in script.get_script_signal_list():
			signals.append(signal_text(s))
		var map: Dictionary = script.get_script_constant_map()
		for k in map:
			if typeof(map[k]) in [TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_BOOL]:
				constants[String(k)] = map[k]
	if script == null or inherited:
		var own_only := not inherited
		for m: Dictionary in ClassDB.class_get_method_list(native, own_only):
			methods.append(method_text(m))
		for prop: Dictionary in ClassDB.class_get_property_list(native, own_only):
			if not (int(prop.get("usage", 0)) & SKIP_USAGE):
				properties.append("%s: %s" % [prop.name, type_text(prop)])
		for s: Dictionary in ClassDB.class_get_signal_list(native, own_only):
			signals.append(signal_text(s))
		for c: String in ClassDB.class_get_integer_constant_list(native, own_only):
			constants[c] = ClassDB.class_get_integer_constant(native, c)
	var truncated := false
	for pair in [["methods", methods], ["properties", properties], ["signals", signals]]:
		var list: Array = _unique(pair[1]).filter(func(t: String) -> bool: return filter.is_empty() or t.to_lower().contains(filter))
		list.sort()
		if list.size() > LIMIT:
			list.resize(LIMIT)
			truncated = true
		out[pair[0]] = list
	var kept := {}
	for k: String in constants:
		if filter.is_empty() or k.to_lower().contains(filter):
			if kept.size() >= LIMIT:
				truncated = true
				break
			kept[k] = constants[k]
	out["constants"] = kept
	if truncated:
		out["truncated"] = true
		out["hint"] = "Lists stop at %d entries; pass filter to narrow them." % LIMIT
	if not inherited and not (out.inherits as Array).is_empty():
		out["note"] = "Only members declared by %s itself; pass inherited: true to include those of %s." % [name, ", ".join(out.inherits)]
	return Protocol.ok(out)


static func _global_class(name: String) -> Dictionary:
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		if String(entry.get("class", "")) == name:
			return entry
	return {}


static func _chain(script: Script, native: String) -> Array:
	var chain: Array = []
	if script != null:
		var base := script.get_base_script()
		while base != null:
			var global_name := String(base.get_global_name())
			chain.append(global_name if not global_name.is_empty() else base.resource_path)
			base = base.get_base_script()
		chain.append(String(native))
	var cls := ClassDB.get_parent_class(native)
	while not cls.is_empty():
		chain.append(String(cls))
		cls = ClassDB.get_parent_class(cls)
	return chain


static func _suggest(name: String) -> String:
	var names: Array = Array(ClassDB.get_class_list())
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		names.append(String(entry.get("class", "")))
	var low := name.to_lower()
	var scored: Array = []
	for n: String in names:
		var score := n.to_lower().similarity(low)
		if n.to_lower().contains(low) or low.contains(n.to_lower()):
			score += 0.3
		if score > 0.45:
			scored.append([score, n])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var best: Array = scored.slice(0, 6).map(func(x: Array) -> String: return x[1])
	return "Did you mean: %s?" % ", ".join(best) if not best.is_empty() else "Class names are case-sensitive, e.g. CharacterBody2D."


static func _unique(list: Array) -> Array:
	var seen := {}
	var out: Array = []
	for item in list:
		if not seen.has(item):
			seen[item] = true
			out.append(item)
	return out


static func type_text(info: Dictionary) -> String:
	var t := int(info.get("type", TYPE_NIL))
	var cls := String(info.get("class_name", ""))
	var usage := int(info.get("usage", 0))
	if t == TYPE_NIL:
		return "Variant" if usage & PROPERTY_USAGE_NIL_IS_VARIANT else "void"
	if t == TYPE_OBJECT:
		return cls if not cls.is_empty() else "Object"
	if t == TYPE_INT and usage & (PROPERTY_USAGE_CLASS_IS_ENUM | PROPERTY_USAGE_CLASS_IS_BITFIELD) and not cls.is_empty():
		return cls
	if t == TYPE_ARRAY and int(info.get("hint", 0)) == PROPERTY_HINT_ARRAY_TYPE and not String(info.get("hint_string", "")).is_empty():
		return "Array[%s]" % info.hint_string
	return type_string(t)


static func method_text(m: Dictionary) -> String:
	var args: Array = m.get("args", [])
	var defaults: Array = m.get("default_args", [])
	var first_default := args.size() - defaults.size()
	var parts: Array = []
	for i in args.size():
		var a: Dictionary = args[i]
		var text := "%s: %s" % [a.get("name", "arg%d" % i), type_text(a)]
		if i >= first_default:
			text += " = %s" % var_to_str(defaults[i - first_default])
		parts.append(text)
	var flags := int(m.get("flags", 0))
	if flags & METHOD_FLAG_VARARG:
		parts.append("...")
	var prefix := "static " if flags & METHOD_FLAG_STATIC else ""
	return "%s%s(%s) -> %s" % [prefix, m.get("name", ""), ", ".join(parts), type_text(m.get("return", {}))]


static func signal_text(s: Dictionary) -> String:
	var parts: Array = []
	for a: Dictionary in s.get("args", []):
		parts.append("%s: %s" % [a.get("name", ""), type_text(a)])
	return "%s(%s)" % [s.get("name", ""), ", ".join(parts)]
