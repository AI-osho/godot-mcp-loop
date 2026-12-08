import type { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { z } from "zod";
import type { GodotConnection } from "../connection.js";
import { CONTENT_TOOLS } from "./content.js";
import { FILE_TOOLS } from "./files.js";
import { registerForwardTool, type ForwardToolDef } from "./forward.js";
import { PropertyMap } from "./schemas.js";

const VALUE_FORMATS =
  "Value formats: Vector2/3 as [x, y(, z)] or {x, y}; Color as '#rrggbb', '#rrggbbaa', a name like 'red', or [r, g, b, a] in 0..1; " +
  "NodePath/StringName as strings; Rect2 as [x, y, w, h]; resources as {\"res\": \"res://path\"} for a file, or " +
  "{\"new\": \"RectangleShape2D\", \"properties\": {\"size\": [32, 48]}} to create an embedded one (shapes, materials, styles; not scripts); null clears. " +
  "Nested fields can be set with Godot's indexed syntax, e.g. \"position:x\". Native scene_file_path/resource_path identities and indexed Script/non-Resource Object references are not generic property edits.";

const NODE_PATH =
  "Node path relative to the edited scene's root; '.' is the root itself (e.g. 'Player/Sprite2D').";

const DRY_RUN = z.boolean().optional().describe("Preview only: validate and describe the change without applying it.");

export const EDITING_TOOLS: ForwardToolDef[] = [
  {
    name: "project_info",
    method: "project.info",
    title: "Project info",
    description:
      "Project overview: name, main scene, autoloads, input actions and their events (Godot's built-in ui_* actions are hidden unless include_builtin_actions), " +
      "and (optionally) a file list filtered by a glob.",
    input: {
      include_builtin_actions: z.boolean().optional().describe("Also list Godot's built-in ui_* actions (about 90)."),
      glob: z.string().optional().describe("If set, list res:// files matching this glob, e.g. '*.tscn' or 'scripts/**/*.gd'."),
      max_files: z.number().int().min(1).max(2000).optional().describe("Cap on listed files (default 200)."),
    },
    readOnly: true,
  },
  {
    name: "scene_open",
    method: "scene.open",
    title: "Open scene",
    description: "Open a scene in the editor and make it the edited scene. Subsequent node_* tools operate on it.",
    input: { path: z.string().describe("res:// path of a .tscn/.scn file.") },
  },
  {
    name: "scene_create",
    method: "scene.create",
    title: "Create scene",
    description: "Create a new scene file with a single root node and open it. Fails if the file already exists.",
    input: {
      path: z.string().describe("res:// path ending in .tscn, e.g. 'res://levels/level_1.tscn'. Folders are created."),
      root_type: z.string().describe("Root node class, e.g. 'Node2D', 'Node3D', 'Control', 'CharacterBody2D'."),
      root_name: z.string().optional().describe("Root node name (default: file name in PascalCase)."),
      dry_run: DRY_RUN,
    },
  },
  {
    name: "scene_save",
    method: "scene.save",
    title: "Save scene",
    description: "Save the currently edited scene to disk.",
    input: {},
  },
  {
    name: "scene_tree",
    method: "scene.tree",
    title: "Scene tree",
    description:
      "Node hierarchy of the edited scene: name, class, relative path, attached script and instanced scene for each node.",
    input: {
      path: z.string().optional().describe(`Subtree root. ${NODE_PATH} Default '.'.`),
      depth: z.number().int().min(0).max(64).optional().describe("Max depth below the subtree root (default 10)."),
    },
    readOnly: true,
  },
  {
    name: "node_add",
    method: "node.add",
    title: "Add node",
    description:
      "Add a node to the edited scene (undoable). Provide either 'type' (a class like 'Sprite2D') or 'scene' (a res:// .tscn to instance). " +
      `Initial properties are validated before anything is changed. ${VALUE_FORMATS}`,
    input: {
      parent: z.string().optional().describe(`Parent node. ${NODE_PATH} Default '.'.`),
      type: z.string().optional().describe("Node class to create."),
      scene: z.string().optional().describe("res:// path of a scene to instance instead of 'type'."),
      name: z.string().optional().describe("Node name (made unique among siblings if taken)."),
      properties: PropertyMap.optional().describe("Initial property values."),
      dry_run: DRY_RUN,
    },
  },
  {
    name: "node_delete",
    method: "node.delete",
    title: "Delete node",
    description: "Delete a node and its children from the edited scene (undoable with edit_undo). The scene root cannot be deleted.",
    input: { path: z.string().describe(NODE_PATH), dry_run: DRY_RUN },
    destructive: true,
  },
  {
    name: "node_get",
    method: "node.get",
    title: "Get node properties",
    description:
      "Read properties of a node in the edited scene. By default returns only properties that differ from the class default plus script variables.",
    input: {
      path: z.string().describe(NODE_PATH),
      properties: z.array(z.string()).optional().describe("Only these properties (supports 'position:x')."),
      changed_only: z.boolean().optional().describe("When no list is given: only non-default values (default true)."),
    },
    readOnly: true,
  },
  {
    name: "node_set",
    method: "node.set",
    title: "Set node properties",
    description:
      `Set one or more properties on a node as a single undoable action. All values are validated first; nothing changes if any is invalid. Returns before/after values. ${VALUE_FORMATS}`,
    input: {
      path: z.string().describe(NODE_PATH),
      properties: PropertyMap.describe("Property name -> new value."),
      dry_run: DRY_RUN,
    },
  },
  {
    name: "signal_connect",
    method: "signal.connect",
    title: "Connect signals in the edited scene",
    description:
      "List, add or remove signal connections saved with the edited scene (the scene file's [connection] entries). " +
      "connect checks that the signal exists, that the target node has the method (in its script or engine class) and that the " +
      "method takes no more required arguments than the signal passes; add the method with script_edit first. " +
      "connect/disconnect are undoable with edit_undo; save with scene_save. list returns every saved connection, or those of `path`.",
    input: {
      action: z.enum(["connect", "disconnect", "list"]).optional().describe("Default connect."),
      path: z.string().optional().describe(`${NODE_PATH} The node that emits the signal (for list: optional filter).`),
      signal: z.string().optional().describe("Signal name, e.g. \"timeout\" or \"body_entered\"."),
      target: z.string().optional().describe(`${NODE_PATH} The node whose method is called.`),
      method: z.string().optional().describe("Method on the target, e.g. \"_on_timer_timeout\"."),
      dry_run: DRY_RUN,
    },
  },
  {
    name: "class_info",
    method: "class.info",
    title: "Look up an engine class or class_name",
    description:
      "Methods (with argument types and defaults), properties, signals and constants of an engine class or a project class_name, " +
      "as the connected Godot build reports them — check real API names and signatures instead of guessing. " +
      "By default only the class's own members (the inheritance chain is listed); inherited: true adds the parents' members. " +
      "filter keeps entries whose text contains it (case-insensitive). Read-only.",
    input: {
      class: z.string().describe("Engine class (e.g. \"CharacterBody2D\") or a class_name declared in the project."),
      filter: z.string().optional().describe("Substring to keep, e.g. \"velocity\" or \"collision\"."),
      inherited: z.boolean().optional().describe("Include members of parent classes (default false)."),
    },
    readOnly: true,
  },
  {
    name: "script_read",
    method: "script.read",
    title: "Read script",
    description: "Read a text resource inside the project (GDScript, shader, .tscn, .cfg ...).",
    input: { path: z.string().describe("res:// path.") },
    readOnly: true,
  },
  {
    name: "script_write",
    method: "script.write",
    title: "Write script",
    description:
      "Create or overwrite a GDScript (.gd) file. The code is compiled first; on errors nothing is written and the errors (with line numbers) are returned. " +
      "Returns a unified diff for changed files and a one-line summary for new ones. Undoable with edit_undo. " +
      "For small changes to an existing file prefer script_edit.",
    input: {
      path: z.string().describe("res:// path ending in .gd."),
      content: z.string().describe("Full new file content."),
      dry_run: DRY_RUN,
    },
  },
  {
    name: "script_edit",
    method: "script.edit",
    title: "Edit script",
    description:
      "Change part of an existing GDScript file by exact text replacement, without resending the whole file. " +
      "Each edit's 'old' must match exactly once (including indentation; GDScript uses tabs) unless replace_all is set; edits apply in order. " +
      "The result is compiled first; on errors or a non-matching edit nothing is written. Returns a unified diff. Undoable with edit_undo.",
    input: {
      path: z.string().describe("res:// path of an existing .gd file."),
      edits: z
        .array(
          z.object({
            old: z.string().min(1).describe("Exact text to replace (copy it from script_read)."),
            new: z.string().describe("Replacement text."),
            replace_all: z.boolean().optional().describe("Replace every occurrence instead of requiring a unique match."),
          }),
        )
        .min(1)
        .max(50),
      dry_run: DRY_RUN,
    },
  },
  {
    name: "script_attach",
    method: "script.attach",
    title: "Attach script",
    description: "Attach an existing script to a node in the edited scene (undoable). Pass script=null to detach.",
    input: {
      node: z.string().describe(NODE_PATH),
      script: z.string().nullable().describe("res:// path of the script, or null to detach."),
      dry_run: DRY_RUN,
    },
  },
  {
    name: "edit_undo",
    method: "edit.undo",
    title: "Undo AI edits",
    description:
      "Undo the most recent edits made through this MCP server (node, property, script changes), newest first. " +
      "Stops without touching anything if a human made a later edit in the same history.",
    input: { steps: z.number().int().min(1).max(50).optional().describe("How many actions to undo (default 1).") },
    destructive: true,
  },
];

export function registerEditingTools(server: McpServer, conn: GodotConnection): void {
  for (const def of [...EDITING_TOOLS, ...FILE_TOOLS, ...CONTENT_TOOLS]) registerForwardTool(server, conn, def);
}
