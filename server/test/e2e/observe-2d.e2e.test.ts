import { readFileSync } from "node:fs";
import { join } from "node:path";
import type { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";
import { connectClient, jsonOf, textOf } from "../helpers.js";
import { startHeadlessEditor, type GodotHarness } from "./godot-harness.js";

/** A character walking onto a floor, a ball, a pickup area, a camera and a HUD: the 2D observations. */
const HERO = `extends CharacterBody2D

func _physics_process(delta: float) -> void:
	velocity.y += 980.0 * delta
	move_and_slide()
`;

const SCENE = `[gd_scene format=3]

[ext_resource type="Script" path="res://hero.gd" id="hero"]

[sub_resource type="RectangleShape2D" id="floor_shape"]
size = Vector2(800, 20)

[sub_resource type="RectangleShape2D" id="hero_shape"]
size = Vector2(16, 16)

[sub_resource type="CircleShape2D" id="ball_shape"]
radius = 8.0

[sub_resource type="RectangleShape2D" id="pickup_shape"]
size = Vector2(40, 40)

[node name="Main" type="Node2D"]

[node name="Floor" type="StaticBody2D" parent="."]
position = Vector2(0, 100)

[node name="Shape" type="CollisionShape2D" parent="Floor"]
shape = SubResource("floor_shape")

[node name="Hero" type="CharacterBody2D" parent="."]
position = Vector2(0, 60)
script = ExtResource("hero")

[node name="Shape" type="CollisionShape2D" parent="Hero"]
shape = SubResource("hero_shape")

[node name="Ball" type="RigidBody2D" parent="."]
position = Vector2(100, 70)
contact_monitor = true
max_contacts_reported = 4

[node name="Shape" type="CollisionShape2D" parent="Ball"]
shape = SubResource("ball_shape")

[node name="Pickup" type="Area2D" parent="."]
position = Vector2(0, 80)

[node name="Shape" type="CollisionShape2D" parent="Pickup"]
shape = SubResource("pickup_shape")

[node name="Camera" type="Camera2D" parent="."]

[node name="Far" type="Node2D" parent="."]
position = Vector2(3000, 0)

[node name="Hud" type="CanvasLayer" parent="."]

[node name="Score" type="Label" parent="Hud"]
offset_left = 10.0
offset_top = 20.0
text = "0"
`;

describe("e2e: 2D observation (in view, contacts) and headless game runs", () => {
  let h: GodotHarness;
  let client: Client;

  async function call(name: string, args: Record<string, unknown> = {}): Promise<any> {
    const res = await client.callTool({ name, arguments: args });
    if (res.isError) throw new Error(`${name}: ${textOf(res)}`);
    return jsonOf(res);
  }
  async function until<T>(read: () => Promise<T>, ok: (v: T) => boolean): Promise<T> {
    let v = await read();
    for (let i = 0; i < 40 && !ok(v); i++) {
      await new Promise((r) => setTimeout(r, 100));
      v = await read();
    }
    return v;
  }

  beforeAll(async () => {
    // No --headless in Main Run Args: game_run { headless: true } must supply it for this launch only.
    h = await startHeadlessEditor({
      extraFiles: { "scene.tscn": SCENE, "hero.gd": HERO },
      applicationExtra: ['run/main_scene="res://scene.tscn"'],
    });
    client = await connectClient(h.conn);
  }, 120_000);
  afterEach(async () => {
    await client?.callTool({ name: "game_stop", arguments: {} }).catch(() => undefined);
  });
  afterAll(async () => {
    await client?.close();
    await h?.stop();
  });

  it("runs the game headless on request without changing project.godot", async () => {
    const before = readFileSync(join(h.projectPath, "project.godot"), "utf8");
    const run = await call("game_run", { headless: true });
    expect(run.display).toBe("headless");
    expect(readFileSync(join(h.projectPath, "project.godot"), "utf8")).toBe(before);
    expect(before).not.toContain("main_run_args");
    const stop = await call("game_stop");
    expect(stop.stopped).toBe(true);
    expect(stop).not.toHaveProperty("graceful");
    // Recording needs frames: the bridge refuses a headless movie run (scenario_run records through it).
    await expect(h.conn.call("game.run", { headless: true, movie: { fps: 10 } })).rejects.toThrow(/cannot record a movie/);
  });

  it("tells where 2D and HUD nodes land on screen", async () => {
    await call("game_run", { headless: true });
    const hero = await call("game_in_view", { node: "Hero" });
    expect(hero).toMatchObject({ dimension: 2, in_view: true, visible: true, camera: expect.stringMatching(/\/Camera$/) });
    expect(hero.screen[0]).toBeCloseTo(hero.viewport[0] / 2, 3);
    const far = await call("game_in_view", { node: "Far" });
    expect(far.in_view).toBe(false);
    const score = await call("game_in_view", { node: "Hud/Score" });
    expect(score).toMatchObject({ in_view: true, screen: [10, 20], camera: null, canvas_layer: expect.stringMatching(/\/Hud$/) });
  });

  it("reads what a character, a rigid body and an area touch", async () => {
    await call("game_run", { headless: true });
    const hero = await until(() => call("game_contacts", { node: "Hero" }), (r: any) => r.on_floor === true);
    expect(hero).toMatchObject({ dimension: 2, on_floor: true, floor_normal: [0, -1] });
    expect(hero.collisions[0].collider).toMatch(/\/Floor$/);
    const ball = await until(() => call("game_contacts", { node: "Ball" }), (r: any) => r.contacts.length > 0);
    expect(ball.contacts[0].collider).toMatch(/\/Floor$/);
    const pickup = await call("game_contacts", { node: "Pickup" });
    expect(pickup.dimension).toBe(2);
    expect(pickup.bodies.some((b: string) => b.endsWith("/Hero"))).toBe(true);
    const floor = await client.callTool({ name: "game_contacts", arguments: { node: "Floor" } });
    expect(floor.isError).toBe(true);
    expect(textOf(floor)).toContain("game_ray");
  });
});
