extends "res://tests/godot/test_case.gd"

const ClassReference = preload("res://addons/mcp_loop/util/class_reference.gd")
const Protocol = preload("res://addons/mcp_loop/bridge/protocol.gd")


func test_engine_class_own_members() -> void:
	var r := ClassReference.describe({"class": "CharacterBody2D"})
	assert_eq(r.ok, true, JSON.stringify(r))
	assert_eq(r.result.kind, "engine")
	assert_eq(r.result.inherits.slice(0, 2), ["PhysicsBody2D", "CollisionObject2D"])
	assert_true(r.result.methods.has("move_and_slide() -> bool"), str(r.result.methods.slice(0, 5)))
	assert_true(r.result.properties.has("velocity: Vector2"))
	assert_false(r.result.methods.has("add_child(node: Node, force_readable_name: bool = false, internal: int = 0) -> void"), "Node members need inherited")


func test_inherited_and_filter() -> void:
	var r := ClassReference.describe({"class": "Timer", "filter": "timeout", "inherited": true})
	assert_eq(r.result.signals, ["timeout()"])
	r = ClassReference.describe({"class": "Area2D", "filter": "body_entered"})
	assert_eq(r.result.signals, ["body_entered(body: Node2D)"])


func test_signatures_show_defaults_and_static() -> void:
	var r := ClassReference.describe({"class": "Node", "filter": "add_child"})
	assert_string_contains(str(r.result.methods), "add_child(node: Node, force_readable_name: bool = false")
	r = ClassReference.describe({"class": "ResourceLoader", "filter": "exists"})
	assert_string_contains(str(r.result.methods), "exists(path: String")


func test_unknown_class_suggests() -> void:
	var r := ClassReference.describe({"class": "CharacterBody"})
	assert_error_code(r, Protocol.INVALID_PARAMS)
	assert_string_contains(str(r.error), "CharacterBody2D")
	assert_error_code(ClassReference.describe({}), Protocol.INVALID_PARAMS)
