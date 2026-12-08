import type { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { connectClient, textOf } from "../helpers.js";
import { startHeadlessEditor, type GodotHarness } from "./godot-harness.js";

const WAVE = `shader_type canvas_item;
uniform float amount : hint_range(0.0, 1.0) = 0.5;
uniform vec4 tint : source_color = vec4(1.0);

void fragment() {
\tCOLOR = texture(TEXTURE, UV) * tint;
\tCOLOR.a *= amount;
}
`;

const BROKEN = `shader_type canvas_item;
void fragment() {
\tCOLOR = vec4(undefined_x);
}
`;

const SPATIAL = `shader_type spatial;
void fragment() {
\tALBEDO = vec3(1.0, 0.0, 0.0);
}
`;

describe("e2e: animation, tilemap, shader and resource tools", () => {
  let h: GodotHarness;
  let client: Client;

  async function ok(name: string, args: Record<string, unknown> = {}): Promise<any> {
    const res = await client.callTool({ name, arguments: args });
    if (res.isError) throw new Error(`${name} failed: ${textOf(res)}`);
    return JSON.parse(textOf(res));
  }
  async function fails(name: string, args: Record<string, unknown>): Promise<string> {
    const res = await client.callTool({ name, arguments: args });
    expect(res.isError, `${name} should fail: ${textOf(res)}`).toBe(true);
    return textOf(res);
  }
  const file = (rel: string) => join(h.projectPath, rel);
  const read = (rel: string) => readFileSync(file(rel), "utf8");

  beforeAll(async () => {
    // Games started by the 2D game_ray test run headless too (CI has no display for this job).
    h = await startHeadlessEditor({ projectGodotExtra: ["[editor]", "", 'run/main_run_args="--headless"', ""].join("\n") });
    client = await connectClient(h.conn);
  });
  afterAll(async () => {
    await client?.close();
    await h?.stop();
  });

  describe("shader_edit", () => {
    it("writes a shader that compiles and lists its uniforms", async () => {
      const r = await ok("shader_edit", { action: "write", path: "res://fx/wave.gdshader", content: WAVE });
      expect(r.created).toBe(true);
      expect(r.mode).toBe("canvas_item");
      expect(r.uniforms.map((u: any) => u.name)).toEqual(["amount", "tint"]);
      expect(r.uniforms[0].type).toBe("float");
      expect(read("fx/wave.gdshader")).toBe(WAVE);
    });

    it("refuses code that does not compile and writes nothing", async () => {
      const msg = await fails("shader_edit", { action: "write", path: "res://fx/broken.gdshader", content: BROKEN });
      expect(msg).toContain("SCRIPT_PARSE_ERROR");
      expect(msg).toContain("line 3");
      expect(msg).toContain("undefined_x");
      expect(existsSync(file("fx/broken.gdshader"))).toBe(false);
      // An edit that breaks an existing shader leaves the file as it was.
      expect(await fails("shader_edit", { action: "write", path: "res://fx/wave.gdshader", edits: [{ old: "* tint", new: "* nope" }] })).toContain("nope");
      expect(read("fx/wave.gdshader")).toBe(WAVE);
    });

    it("edits a shader by replacement and checks an existing file", async () => {
      const r = await ok("shader_edit", { action: "write", path: "res://fx/wave.gdshader", edits: [{ old: "= 0.5;", new: "= 0.75;" }] });
      expect(r.diff).toContain("+uniform float amount : hint_range(0.0, 1.0) = 0.75;");
      const c = await ok("shader_edit", { action: "check", path: "res://fx/wave.gdshader" });
      expect(c.ok).toBe(true);
      expect(c.errors).toEqual([]);
      expect(c.uniforms).toHaveLength(2);
    });

    it("applies the shader to a 2D node with typed uniform values, saved with the scene and undoable", async () => {
      await ok("scene_create", { path: "res://fx/fx_scene.tscn", root_type: "Node2D", root_name: "Fx" });
      await ok("node_add", { type: "Sprite2D", name: "Glow" });
      await ok("node_add", { type: "MeshInstance3D", name: "Cube" });
      const r = await ok("shader_edit", { action: "apply", node: "Glow", path: "res://fx/wave.gdshader", params: { amount: 0.25, tint: "#ff0000" } });
      expect(r.property).toBe("material");
      expect(r.params.amount).toBe(0.25);
      expect(await fails("shader_edit", { action: "apply", node: "Glow", params: { nope: 1 } })).toContain("Unknown uniform 'nope'");
      expect(await fails("shader_edit", { action: "apply", node: "Cube", path: "res://fx/wave.gdshader" })).toContain("shader_type spatial");
      await ok("shader_edit", { action: "write", path: "res://fx/red.gdshader", content: SPATIAL });
      const cube = await ok("shader_edit", { action: "apply", node: "Cube", path: "res://fx/red.gdshader" });
      expect(cube.property).toBe("material_override");
      await ok("edit_undo");
      const glow = await ok("node_get", { path: "Glow", properties: ["material"] });
      expect(glow.properties.material).not.toBeNull();
      await ok("scene_save");
      const tscn = read("fx/fx_scene.tscn");
      expect(tscn).toContain('type="ShaderMaterial"');
      expect(tscn).toContain("shader_parameter/amount = 0.25");
      expect(tscn).not.toContain("material_override");
    });

    it("builds an inline ShaderMaterial whose uniform values come before the shader", async () => {
      await ok("scene_open", { path: "res://fx/fx_scene.tscn" });
      await ok("node_add", { type: "Sprite2D", name: "Inline" });
      // shader_parameter/* exist only once the shader is set; the key order must not matter.
      const r = await ok("node_set", { path: "Inline", properties: { material: { new: "ShaderMaterial", properties: {
        "shader_parameter/amount": 0.125, "shader_parameter/tint": "#00ff00", shader: { res: "res://fx/wave.gdshader" } } } } });
      expect(r.changes.material.after.properties["shader_parameter/amount"]).toBe(0.125);
      const bad = await fails("node_set", { path: "Inline", properties: { material: { new: "ShaderMaterial", properties: {
        "shader_parameter/glow": 1, shader: { res: "res://fx/wave.gdshader" } } } } });
      expect(bad).toContain("shader_parameter/glow");
      expect(bad).toContain("shader_parameter/amount");
      await ok("scene_save");
      expect(read("fx/fx_scene.tscn")).toContain("shader_parameter/amount = 0.125");
    });

    it("undoes a shader write", async () => {
      await ok("shader_edit", { action: "write", path: "res://fx/tmp.gdshader", content: SPATIAL });
      expect(existsSync(file("fx/tmp.gdshader"))).toBe(true);
      await ok("edit_undo");
      expect(existsSync(file("fx/tmp.gdshader"))).toBe(false);
    });
  });

  describe("resource_edit", () => {
    it("creates an engine resource file with a uid, reads it and changes it with a diff", async () => {
      const r = await ok("resource_edit", { action: "create", path: "res://mats/hot.tres", type: "StandardMaterial3D", properties: { albedo_color: "#ff8000", metallic: 0.5 } });
      expect(r.type).toBe("StandardMaterial3D");
      const text = read("mats/hot.tres");
      expect(text).toMatch(/^\[gd_resource type="StandardMaterial3D" format=3 uid="uid:\/\/[a-z0-9]+"\]/);
      expect(text).toContain("metallic = 0.5");
      const uid = /uid="(uid:\/\/[a-z0-9]+)"/.exec(text)![1];
      const got = await ok("resource_edit", { action: "get", path: "res://mats/hot.tres" });
      expect(got.properties.metallic).toBe(0.5);
      const set = await ok("resource_edit", { action: "set", path: "res://mats/hot.tres", properties: { roughness: 0.2 } });
      expect(set.changes.roughness).toEqual({ before: 1, after: expect.closeTo(0.2, 5) });
      expect(set.diff).toContain("+roughness = 0.2");
      const after = read("mats/hot.tres");
      expect(after).toContain(`uid="${uid}"`);
      expect(after).toContain("metallic = 0.5");
      await ok("edit_undo");
      expect(read("mats/hot.tres")).toBe(text);
    });

    it("creates a ShaderMaterial file with uniform values in one call", async () => {
      const r = await ok("resource_edit", { action: "create", path: "res://mats/wave.tres", type: "ShaderMaterial",
        properties: { "shader_parameter/amount": 0.3, shader: { res: "res://fx/wave.gdshader" } } });
      expect(r.properties["shader_parameter/amount"]).toBeCloseTo(0.3, 5);
      expect(read("mats/wave.tres")).toContain("shader_parameter/amount = 0.3");
      expect(await fails("resource_edit", { action: "create", path: "res://mats/wave2.tres", type: "ShaderMaterial",
        properties: { "shader_parameter/amount": 0.3 } })).toContain("give \"shader\" in the same");
      expect(existsSync(file("mats/wave2.tres"))).toBe(false);
    });

    it("creates a project class_name data resource without running its code", async () => {
      await ok("script_write", {
        path: "res://data/item_data.gd",
        content: 'class_name ItemData\nextends Resource\n\n@export var title: String = ""\n@export var price: int = 1\n\nfunc _init() -> void:\n\tprint("ITEMDATA_INIT_RAN")\n',
      });
      const r = await ok("resource_edit", { action: "create", path: "res://data/sword.tres", type: "ItemData", properties: { title: "Sword", price: 30 } });
      expect(r.type).toBe("ItemData");
      const text = read("data/sword.tres");
      expect(text).toContain('script_class="ItemData"');
      expect(text).toContain("price = 30");
      expect(text).toContain('title = "Sword"');
      const logs = await ok("logs_read", { source: "editor", limit: 2000 });
      expect(JSON.stringify(logs)).not.toContain("ITEMDATA_INIT_RAN");
      const got = await ok("resource_edit", { action: "get", path: "res://data/sword.tres" });
      expect(got.properties).toMatchObject({ title: "Sword", price: 30 });
    });

    it("refuses code-carrying types, @tool class_names, existing files and other formats", async () => {
      expect(await fails("resource_edit", { action: "create", path: "res://x/a.tres", type: "GDScript" })).toContain("script_write");
      expect(await fails("resource_edit", { action: "create", path: "res://x/a.tres", type: "PackedScene" })).toContain("scene_create");
      expect(await fails("resource_edit", { action: "create", path: "res://x/a.res", type: "Curve" })).toContain("PATH_FORBIDDEN");
      expect(await fails("resource_edit", { action: "create", path: "res://mats/hot.tres", type: "Curve" })).toContain("ALREADY_EXISTS");
      expect(await fails("resource_edit", { action: "create", path: "res://x/a.tres", type: "Curve", properties: { script: null } })).toContain("not a data property");
      await ok("script_write", { path: "res://data/tool_data.gd", content: "@tool\nclass_name ToolData\nextends Resource\n" });
      expect(await fails("resource_edit", { action: "create", path: "res://x/t.tres", type: "ToolData" })).toContain("@tool");
      expect(existsSync(file("x"))).toBe(false);
    });
  });

  describe("animation_edit", () => {
    it("creates an animation with value and method tracks, saved with the scene", async () => {
      await ok("scene_create", { path: "res://anim/hero.tscn", root_type: "Node2D", root_name: "Hero" });
      await ok("node_add", { type: "Sprite2D", name: "Body" });
      expect(await fails("animation_edit", { action: "list" })).toContain("no AnimationPlayer");
      await ok("node_add", { type: "AnimationPlayer", name: "Anim" });
      const c = await ok("animation_edit", { action: "create", animation: "walk", length: 1.0, loop: "linear", autoplay: true });
      expect(c.created).toBe(true);
      const t = await ok("animation_edit", {
        action: "set_track",
        animation: "walk",
        path: "Body:position",
        keys: [
          { time: 0, value: [0, 0] },
          { time: 0.5, value: { x: 32, y: 0 } },
        ],
      });
      expect(t.track).toMatchObject({ index: 0, type: "value", keys: 2, replaced: false });
      await ok("animation_edit", { action: "set_track", animation: "walk", path: "Body:frame", keys: [{ time: 0, value: 0 }, { time: 0.5, value: 1 }] });
      await ok("animation_edit", { action: "set_track", animation: "walk", path: "Body", type: "method", keys: [{ time: 0.9, method: "show" }] });
      const g = await ok("animation_edit", { action: "get", animation: "walk" });
      expect(g.loop).toBe("linear");
      expect(g.tracks.map((x: any) => x.path)).toEqual(["Body:position", "Body:frame", "Body"]);
      expect(g.tracks[0].keys[1].value).toEqual([32, 0]);
      expect(g.tracks[1].update).toBe("discrete");
      expect(g.tracks[2].keys[0].method).toBe("show");
      const list = await ok("animation_edit", { action: "list" });
      expect(list.autoplay).toBe("walk");
      expect(list.animations).toEqual([{ name: "walk", length: 1, loop: "linear", tracks: 3 }]);
      await ok("scene_save");
      const tscn = read("anim/hero.tscn");
      expect(tscn).toContain('type="Animation"');
      expect(tscn).toContain('NodePath("Body:position")');
      expect(tscn).toContain('autoplay = &"walk"');
    });

    it("validates paths, values and key times without changing anything", async () => {
      expect(await fails("animation_edit", { action: "set_track", animation: "walk", path: "Nope:position", keys: [{ time: 0, value: [0, 0] }] })).toContain("No node at 'Nope'");
      expect(await fails("animation_edit", { action: "set_track", animation: "walk", path: "Body:nope", keys: [{ time: 0, value: 1 }] })).toContain("Unknown property 'nope'");
      expect(await fails("animation_edit", { action: "set_track", animation: "walk", path: "Body:position", keys: [{ time: 3, value: [0, 0] }] })).toContain("Lengthen it");
      expect(await fails("animation_edit", { action: "set_track", animation: "walk", path: "Body", type: "method", keys: [{ time: 0, method: "no_such_fn" }] })).toContain("no method");
      expect(await fails("animation_edit", { action: "create", animation: "walk" })).toContain("ALREADY_EXISTS");
      expect(await fails("animation_edit", { action: "get", animation: "run" })).toContain("Animations: walk");
      const g = await ok("animation_edit", { action: "get", animation: "walk" });
      expect(g.tracks).toHaveLength(3);
    });

    it("replaces a track, updates settings and undoes each step", async () => {
      const r = await ok("animation_edit", { action: "set_track", animation: "walk", path: "Body:position", keys: [{ time: 0, value: [5, 5] }] });
      expect(r.track.replaced).toBe(true);
      await ok("animation_edit", { action: "update", animation: "walk", length: 2, loop: "pingpong" });
      let g = await ok("animation_edit", { action: "get", animation: "walk" });
      expect(g).toMatchObject({ length: 2, loop: "pingpong" });
      expect(g.tracks[0].keys).toHaveLength(1);
      await ok("edit_undo", { steps: 2 });
      g = await ok("animation_edit", { action: "get", animation: "walk" });
      expect(g).toMatchObject({ length: 1, loop: "linear" });
      expect(g.tracks[0].keys).toHaveLength(2);
      await ok("animation_edit", { action: "remove_track", animation: "walk", path: "Body:frame" });
      g = await ok("animation_edit", { action: "get", animation: "walk" });
      expect(g.tracks.map((x: any) => x.path)).toEqual(["Body:position", "Body"]);
      await ok("animation_edit", { action: "delete", animation: "walk" });
      expect((await ok("animation_edit", { action: "list" })).animations).toEqual([]);
      await ok("edit_undo");
      expect((await ok("animation_edit", { action: "list" })).animations).toHaveLength(1);
    });
  });

  describe("tilemap_edit", () => {
    it("builds a TileSet from a PNG and paints, reads and erases cells with undo", async () => {
      await ok("image_write", { path: "res://tiles/sheet.png", palette: { g: "#30a040", b: "#806040" }, rows: ["ggbb..", "ggbb..", "ggbb.."], scale: 1 });
      await ok("scene_create", { path: "res://tiles/level.tscn", root_type: "Node2D", root_name: "Level" });
      await ok("node_add", { type: "TileMapLayer", name: "Ground" });
      const empty = await ok("tilemap_edit", { action: "info" });
      expect(empty.tile_set).toBeNull();
      expect(await fails("tilemap_edit", { action: "set", rect: [0, 0, 2, 1], atlas: [0, 0] })).toContain("action setup");
      const s = await ok("tilemap_edit", { action: "setup", texture: "res://tiles/sheet.png", tile_size: [2, 3], collision: true });
      expect(s.tiles).toBe(2); // the third, transparent column is skipped
      expect(s.atlas).toEqual([[0, 0], [1, 0]]);
      const info = await ok("tilemap_edit", { action: "info" });
      expect(info.tile_set.physics_layers).toBe(1);
      expect(info.tile_set.sources[0].tiles).toEqual([{ atlas: [0, 0], collision: true }, { atlas: [1, 0], collision: true }]);
      const painted = await ok("tilemap_edit", { action: "set", rect: [0, 0, 4, 1], atlas: [0, 0] });
      expect(painted.used_cells_after).toBe(4);
      await ok("tilemap_edit", { action: "set", cells: [{ cell: [1, 1], atlas: [1, 0] }] });
      expect(await fails("tilemap_edit", { action: "set", cells: [{ cell: [9, 9], atlas: [2, 0] }] })).toContain("no tile at atlas");
      const got = await ok("tilemap_edit", { action: "get" });
      expect(got.count).toBe(5);
      expect(got.cells[4]).toEqual({ cell: [1, 1], source: 0, atlas: [1, 0] });
      await ok("tilemap_edit", { action: "erase", cells: [[0, 0]] });
      expect((await ok("tilemap_edit", { action: "get" })).count).toBe(4);
      await ok("edit_undo");
      expect((await ok("tilemap_edit", { action: "get" })).count).toBe(5);
      expect(await fails("tilemap_edit", { action: "terrain", cells: [[0, 0]], terrain: 0 })).toContain("terrain set");
      await ok("scene_save");
      const tscn = read("tiles/level.tscn");
      expect(tscn).toContain('type="TileSetAtlasSource"');
      expect(tscn).toContain("tile_map_data = PackedByteArray(");
      expect(tscn).toContain("physics_layer_0");
    });

    it("casts a 2D game_ray onto the painted tiles of the running scene", async () => {
      await ok("game_run", { scene: "res://tiles/level.tscn" });
      try {
        // Tile collision bodies are built on the game's first frames.
        let hit: any = null;
        for (let i = 0; i < 20 && !hit?.hit; i++) {
          hit = await ok("game_ray", { from: [3, -10], to: [3, 20] });
          if (!hit.hit) await new Promise((r) => setTimeout(r, 100));
        }
        expect(hit).toMatchObject({ hit: true, dimension: 2, collider_type: "TileMapLayer", cell: [1, 0] });
        expect(hit.collider).toMatch(/\/Ground$/);
        expect(hit.position[1]).toBeCloseTo(0, 3);
        expect(hit.normal).toEqual([0, -1]);
        const miss = await ok("game_ray", { from: [30, -10], to: [30, 20] });
        expect(miss.hit).toBe(false);
        expect(await fails("game_ray", { from: [0, 0], to: [0, 1, 2] })).toContain("both be 2D points");
      } finally {
        await ok("game_stop");
      }
    });
  });
});
