import { z } from "zod";
import type { ForwardToolDef } from "./forward.js";
import { JsonValue, PropertyMap } from "./schemas.js";

const DRY_RUN = z.boolean().optional().describe("Preview only: validate and describe the change without applying it.");
const NODE_PATH = "Node path relative to the edited scene's root ('.' is the root).";
const CELL = z.array(z.number().int()).length(2);

/** Authoring tools for animations, tile maps, shaders and resource files (0.14.0). */
export const CONTENT_TOOLS: ForwardToolDef[] = [
  {
    name: "animation_edit",
    method: "animation.edit",
    title: "Edit AnimationPlayer animations",
    description:
      "List, read, create and change the animations of an AnimationPlayer in the edited scene. " +
      "create {animation, length, loop: none|linear|pingpong, autoplay}; update {animation, length/loop/step}; delete; " +
      "set_track {animation, path: \"Sprite2D:position\" (relative to the player's root node, usually its parent), keys: [{time, value}]} " +
      "adds or replaces a value track — values use the animated property's type (\"Sprite2D:position:x\" animates one component; " +
      "ints/bools/resources such as frame or texture default to discrete steps); type: \"method\" with keys [{time, method, args}] calls a function; " +
      "remove_track {animation, path}. Each change is one undoable step (edit_undo); save with scene_save. " +
      "Animations stored in their own files or in an instanced scene are refused. 'player' can be omitted when the scene has one AnimationPlayer.",
    input: {
      action: z.enum(["list", "get", "create", "update", "delete", "set_track", "remove_track"]).optional().describe("Default list."),
      player: z.string().optional().describe(`AnimationPlayer node. ${NODE_PATH} Optional when there is only one.`),
      animation: z.string().optional().describe("Animation name, e.g. \"walk\" (or \"library/walk\")."),
      length: z.number().optional().describe("Seconds (create/update)."),
      loop: z.enum(["none", "linear", "pingpong"]).optional().describe("Loop mode (create/update)."),
      step: z.number().optional().describe("Editor snapping step in seconds (create/update)."),
      autoplay: z.boolean().optional().describe("create: play this animation when the scene starts."),
      path: z.string().optional().describe("Track path: \"Node:property\" for value tracks, \"Node\" for method tracks."),
      type: z.enum(["value", "method"]).optional().describe("Track type for set_track (default value)."),
      keys: z
        .array(
          z
            .object({
              time: z.number().describe("Seconds from the start."),
              value: JsonValue.optional().describe("Value track: the property value at this time."),
              method: z.string().optional().describe("Method track: function to call."),
              args: z.array(JsonValue).optional().describe("Method track: call arguments."),
              transition: z.number().optional().describe("Easing curve to the next key (1 linear, <1 ease out, >1 ease in)."),
            })
            .strict(),
        )
        .max(1000)
        .optional()
        .describe("set_track: every key of the track (replaces existing keys)."),
      interpolation: z.enum(["nearest", "linear", "cubic", "linear_angle", "cubic_angle"]).optional(),
      update: z.enum(["continuous", "discrete", "capture"]).optional(),
      dry_run: DRY_RUN,
    },
  },
  {
    name: "tilemap_edit",
    method: "tilemap.edit",
    title: "Paint TileMapLayer cells",
    description:
      "Work with a TileMapLayer in the edited scene. info lists its TileSet (sources, atlas tiles, terrains) and used cells; " +
      "setup {texture: res:// PNG, tile_size: [w, h], collision} builds a TileSet whose tiles are the PNG's non-empty grid cells " +
      "(collision: true gives each tile a full-cell collision shape); get {rect} reads cells; " +
      "set paints cells: [{cell: [x, y], atlas: [col, row]}] or a rect [x, y, w, h] filled with one atlas tile; erase clears cells or a rect; " +
      "terrain {cells, terrain_set, terrain, mode: connect|path} paints with the TileSet's terrains (autotiling). " +
      "Cell coordinates are in tiles. Each change is one undoable step; save with scene_save. 'layer' can be omitted when the scene has one.",
    input: {
      action: z.enum(["info", "setup", "get", "set", "erase", "terrain"]).optional().describe("Default info."),
      layer: z.string().optional().describe(`TileMapLayer node. ${NODE_PATH} Optional when there is only one.`),
      texture: z.string().optional().describe("setup: res:// path of an imported PNG tile sheet."),
      tile_size: CELL.optional().describe("setup: tile width and height in pixels."),
      collision: z.boolean().optional().describe("setup: add a physics layer with a full-cell collision square on every tile."),
      replace: z.boolean().optional().describe("setup: replace an existing TileSet."),
      cells: z
        .array(
          z.union([
            CELL,
            z
              .object({ cell: CELL, atlas: CELL.optional(), source: z.number().int().optional(), alt: z.number().int().optional() })
              .strict(),
          ]),
        )
        .max(4096)
        .optional()
        .describe("Cells as [x, y], or {cell, atlas, source, alt} for set."),
      rect: z.array(z.number().int()).length(4).optional().describe("[x, y, width, height] in cells (get/set/erase)."),
      atlas: CELL.optional().describe("set: default atlas tile [column, row] for cells/rect without their own."),
      source: z.number().int().optional().describe("TileSet source id (optional when the TileSet has one source)."),
      alt: z.number().int().optional().describe("Alternative tile id (default 0)."),
      terrain_set: z.number().int().optional().describe("terrain: terrain set index (default 0)."),
      terrain: z.number().int().optional().describe("terrain: terrain index, or -1 to erase."),
      mode: z.enum(["connect", "path"]).optional().describe("terrain: connect fills an area, path follows the cells in order."),
      ignore_empty_terrains: z.boolean().optional(),
      dry_run: DRY_RUN,
    },
  },
  {
    name: "shader_edit",
    method: "shader.edit",
    title: "Write, check and apply shaders",
    description:
      "write {path: res://….gdshader, content or edits} compiles the shader with the editor's own compiler first; on errors nothing is written " +
      "and the errors come back with line numbers. Returns the shader's uniforms. .gdshaderinc include files are written without compiling. " +
      "check {path} compiles an existing file and lists its uniforms. apply {node, path, params} puts the shader on a 2D/UI node (material) or 3D mesh " +
      "(material_override) as a ShaderMaterial with uniform values ({\"res\": \"res://noise.png\"} for textures); without path it only changes params of the " +
      "node's existing shader material. write and apply are undoable (edit_undo); look at the result with screenshot.",
    input: {
      action: z.enum(["write", "check", "apply"]).optional().describe("Default write."),
      path: z.string().optional().describe("res:// path of the .gdshader (or .gdshaderinc for write)."),
      content: z.string().optional().describe("write: the whole file."),
      edits: z
        .array(z.object({ old: z.string().min(1), new: z.string(), replace_all: z.boolean().optional() }).strict())
        .min(1)
        .max(50)
        .optional()
        .describe("write: exact text replacements in the existing file (like script_edit)."),
      node: z.string().optional().describe(`apply: the node to shade. ${NODE_PATH}`),
      params: z.record(z.string(), JsonValue).optional().describe("apply: uniform name -> value."),
      dry_run: DRY_RUN,
    },
  },
  {
    name: "resource_edit",
    method: "resource.edit",
    title: "Create and edit .tres resources",
    description:
      "create {path: res://….tres, type, properties} makes a resource file — engine types such as StandardMaterial3D, ShaderMaterial, Theme, StyleBoxFlat, " +
      "LabelSettings, Curve, Gradient, Environment, AudioStreamRandomizer, or a project class_name that extends Resource (data such as items or stats; " +
      "@tool scripts are refused). get {path} returns its non-default values; set {path, properties} changes them and returns a diff. " +
      "Godot serializes the file; scenes using it see the new values. Undoable with edit_undo. " +
      "Property values use the same formats as node_set (nested resources as {\"new\": ...} or {\"res\": ...}).",
    input: {
      action: z.enum(["create", "get", "set"]).describe("What to do."),
      path: z.string().describe("res:// path ending in .tres."),
      type: z.string().optional().describe("create: Resource class or class_name."),
      properties: z
        .union([PropertyMap, z.array(z.string())])
        .optional()
        .describe("create/set: property -> value. get: optional list of property names."),
      dry_run: DRY_RUN,
    },
  },
];
