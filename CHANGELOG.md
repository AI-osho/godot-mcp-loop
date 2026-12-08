# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.16.0] - 2026-12-08

2D observation and safer runs, from the real-agent trials. Still 56 MCP tools; existing calls behave as before.

### Added
- `game_in_view` works for 2D and UI nodes (any CanvasItem): where the origin lands with the current Camera2D, or its
  CanvasLayer for HUDs, plus `visible`; positions are in the project window's pixels, also in a headless game.
- `game_contacts` reads RigidBody2D contacts, CharacterBody2D/3D floor/wall/ceiling state with the collisions of the
  last `move_and_slide()` (tile `cell` on a TileMapLayer), and Area2D/3D overlapping bodies and areas.
- `game_run` `headless: true/false` overrides the project's Main Run Args for one launch without changing
  `project.godot`; a headless editor whose game exits before connecting now hints at `headless: true`.

### Changed
- `editor_quit` reports the open scenes with unsaved changes as `saved_scenes` (or `discarded_scenes` with
  `save: false`); unchanged scenes were and are not rewritten.
- `game_stop` reports `graceful` only when a graceful stop was requested (the tool never requests one).
- `node_add_tree` refusals explain the top-node rule (the first node must be Node2D or Control, bodies/cameras/layers go
  below it) and list the allowed classes; the description names them too. Messages stay fixed text.

### Fixed
- The Godot unit test for #68 no longer relies on the frame limiter, whose catch-up frames under load looked like the
  partial frame it guards against.

## [0.15.0] - 2026-12-08

Two gaps reported by the real-agent trial of 0.14.0. Still 56 MCP tools; existing calls behave as before.

### Added
- `game_ray` casts 2D rays: `[x, y]` points query the 2D physics world (pixels, y down), `exclude` takes a
  CollisionObject2D, and a TileMapLayer hit also returns the tile `cell` (computed from the hit point, so scaled layers
  and physics quadrants report the right cell). Mixed 2D/3D points are refused. Hit positions, normals and distances
  (2D and 3D) are rounded to 0.0001, so a floor at y = 160 reads 160 instead of float32's 159.99998.

### Fixed
- An inline `{"new": …, "properties": {…}}` resource (node_set, node_add, nested values) and `resource_edit`
  create/set now accept properties that exist only after another one is set, in any order — e.g. a ShaderMaterial's
  `shader_parameter/*` together with its `shader`. Before, they were refused unless set afterwards through an indexed
  path. A uniform the shader does not declare is still refused, with the declared names in the message.

## [0.14.0] - 2026-12-08

Four authoring tools for work that agents otherwise do by hand-editing .tscn/.tres text: animations, tile maps,
shaders and resource files. 56 MCP tools (0.13.0 had 52). Existing tools, samples and saved data are unchanged.

### Added
- `animation_edit`: list, read, create, update and delete AnimationPlayer animations; add or replace value tracks
  (keys decoded by the animated property's type, discrete updates for ints/bools/resources) and method tracks
  (method checked to exist); remove tracks. One undo step per change; animations stored in their own file or in an
  instanced scene are refused.
- `tilemap_edit`: TileMapLayer info, `setup` of a TileSet from an imported PNG grid (transparent cells skipped,
  optional full-cell collision), reading, painting (cell lists or rect fills), erasing and terrain painting, all
  validated against the TileSet first and undoable as one step.
- `shader_edit`: write `.gdshader` files compiled by the editor's own compiler before anything is written (errors with
  line numbers; works headless), check existing shaders, and apply a shader to a 2D/UI node or 3D mesh as a
  ShaderMaterial with uniform values decoded by type.
- `resource_edit`: create, read and change `.tres` files for engine Resource types or non-`@tool` project
  `class_name` resources; serialized by Godot, uid kept, open scenes refreshed, undoable.

### Fixed
- `game_perf` sampling starts on a frame boundary: a request handled during a physics step no longer records a
  partial ~0.02 ms first frame that skewed min/avg/fps_avg (#68).

### Changed
- `game_perf` samples also report `draw_calls_avg` and `draw_calls_max` over the sampled frames, and the description
  explains that the snapshot's draw calls describe one frame (0 when nothing visible was drawn, as in #68's blinking
  scene) and that `fps` covers the last second (#68).

## [0.13.0] - 2026-12-08

Three tools that answer questions agents otherwise guess at: the real engine API, saved signal wiring and runtime
performance. 52 MCP tools (0.12.0 had 49). Existing tools, samples and saved data are unchanged.

### Added
- `class_info`: methods with argument types and defaults, properties, signals and constants of an engine class or a
  project `class_name`, read from the connected Godot build (own members by default, `inherited`, `filter`).
- `signal_connect`: list, connect and disconnect signal connections saved with the edited scene. Connecting checks the
  signal, the target method (script or engine class) and its required argument count; undoable, saved by `scene_save`.
- `game_perf`: performance monitors of the running game (FPS, process/physics time, node and orphan counts, memory,
  draw calls, physics bodies, custom monitors) and optional frame-time sampling over up to 600 frames.

### Changed
- Dependencies: MCP SDK 1.32.2 (hono 4.13.24, @hono/node-server 2.1.11, cross-spawn 7.1.2), ws 8.23.1, vitest 5.1.2;
  GitHub Actions setup-node 7.2.0 and setup-python 7.1.0. Clears the open hono/@hono/node-server/cross-spawn advisories.
- Tests that run the real artwork worker are skipped on machines without Pillow 13.0.0, with one note, instead of
  failing; CI still runs them all.

## [0.12.0] - 2026-11-04

Bounded 2D/UI scene construction, six uniformly presented sample games, and clearer installation/documentation.
The minimal platformer remains an internal compatibility fixture. Existing game rules and source artwork are retained.

### Added
- `node_add_tree` (available since 0.12.0): strict, bounded, parent-first native 2D/UI subtree construction for an explicitly
  selected empty Node2D/Control scene. Preview is non-mutating; apply is one undo action; saving stays separate.
- Shared packaged property/limit policy, selected embedded shapes/styles and imported PNG references, with English/
  Japanese guides and a typed example in the bundled agent skill. No Python dependency is required by this tool.
- Addon-free standalone copies of platformer, blocks, shooter, action and RPG, alongside the existing Marble sample.
  A single-authority generator preserves the original resource paths, input actions, rules and assets.
- New Tower Defense sample 灯畑の番人: one map, two tower roles, three waves, original artwork/SFX, and three replayable
  `node_add_tree` plans (13/30/11 added nodes). Ordinary start/win/loss/retry/pause/quit checks remain separate from fixtures.
- English/Japanese architecture, getting-started, sample catalog and upgrade-comparison guides; per-game play,
  design and upgrade notes. Public 0.11.0 (48 tools) is distinguished from 0.12.0 (49 tools, six showcased games and a
  retained internal compatibility fixture).

### Changed
- Curate the README/gallery/sample guide to six equally presented games; remove the minimal platformer from the showcase while retaining its code, tests, default scene and CLI compatibility.
- Align repository/package/registry/plugin descriptions with editing, execution, observation and test capabilities; use the selected installer executable rather than a version-label registry fallback in setup guidance.
- Sample CLI output puts addon-free play first, including the one-time import a fresh copy needs before its first run.
  Optional MCP setup uses the exact selected distribution's installer,
  rather than silently directing a source sample to a different public package. The installer's client advice also
  names that exact executable; a matching version label is not treated as proof of matching registry content.
- Add cold standalone startup and ordinary TD mouse-route checks to the existing windowed sample test job.

### Fixed
- Configure the TD sample's own logical canvas as well as physical window size, so repository integration retains 960×640
  mouse/layout coordinates without changing the root project's main scene or other games.
- Use path-only relocated texture references when fresh integrated imports receive new UIDs, avoiding stale standalone
  texture-UID warnings on gameplay/results/retry scenes. The standalone original assets and gameplay remain unchanged.

### Security
- Validate the complete plan on both server and addon before detached allocation or commit; refuse scripts, custom
  classes, scene instances, unsupported properties, protected paths and over-budget inputs.
- Check bounded PNG metadata, current source checksums and confined import remaps before texture loading; never
  repair imports or silently use an unrestricted policy. Preserve human edits and report ambiguous dispatched state
  explicitly without automatic replay or rollback.

## [0.11.0] - 2026-11-02

### Added
- Read-only `doctor <project> [--json] [--artwork]` CLI with static installation checks, stable diagnostic codes,
  actionable hints and explicit runtime-not-checked output. It never launches the editor or connects/repairs.
- Bounded metadata inspection, conservative ambiguous-setting classification, fixed trusted version probes,
  and opt-in Python/Pillow checks; English/Japanese usage and safety guides.

### Security
- Refuse Unicode syntax whitespace instead of normalizing different native keys/values into a false installation
  pass. Preserve quoted Unicode and handle a leading project BOM separately from ConfigFile addon metadata.
- Keep diagnosis on the standalone CLI branch, with no project code loading, bridge contact or automatic repair;
  native literal-decoder/ProjectSettings regressions and actual installed-package checks cover the new command.

## [0.10.0] - 2026-11-01

### Added
- Optional 2D artwork-production workflow: strict production briefs, approved external GPT Image 2 medium
  requests, real PNG receipts with requested/reported quality separation, deterministic crop/key/fit/common-scale
  and RGBA atlas builds, image-block previews and source/code/output change detection.
- `asset_scene_add` places validated artwork as standard Sprite2D/AnimatedSprite2D/SpriteFrames under one
  undoable group, with explicit anchors, scale, drawing order and frames; refuses target/name changes during import.
- Fixed Python/Pillow helper included in the npm payload (`Pillow==13.0.0`, Python 3.11+, optional to existing tools),
  with bounded JSON/PNG input, no executable recipes, no automatic dependency installation or image API/auth code.
- English/Japanese artwork-production guides and updated agent workflow. Artwork previews, native screenshots,
  automated input checks, human acceptance and unverified model/billing/rights claims are kept distinct.
- Separate original-manifest checksums, encoded PNG byte-limit checks before publication, fixed Pillow startup
  checks and environment-sensitive verification; production JSON uses exclusive atomic publication rather than
  writing partial bytes to its final revision name.

### Security
- Bound every exact text-replacement intermediate before allocation; stream native path lookup with a 4096-entry
  fail-closed limit. Reject invalid indexed builtin members before native access, preserving shared Resource copies.
- Reject artwork-path reparse metadata and resolved escapes; atomically publish build directories without replacing
  a concurrent empty-directory claimant. Unsupported no-replace platforms fail closed.
- Bind preview decoding to verified byte generations and capture artwork scene/parent identity before the earlier
  worker wait, not only during native import.
- Pin the optional artwork runtime to Pillow 13.0.0 / Python 3.11+; refuse oversized intermediate pose geometry,
  per-frame PNG area and aggregate retained selections before allocation/publication.
- Require screenshot baseline `.png` paths in both schema and writer; an update refuses an existing non-PNG file.
- Bind owned-editor readiness/quit to the authenticated connection's PID/port/token identity, not merely a separate
  session-file PID, and recheck the session after reconnect awaits. Missing owned PIDs fail closed.
- Recheck physical path containment for scenario/evidence/baseline/export I/O, including linked output companions,
  ownership manifests, hard-linked leaf files, and delayed file undo. Internal session, movie, test and launcher
  paths now have explicit checks rather than relying on the public file guard.
- Refuse installer/sample destinations inside the running package by filesystem identity, including native Unicode
  aliases, and destructive destinations containing the running package or loose-checkout copy sources.
- Reject copied or hard-linked session files that could connect the wrong project; validate connection metadata.
- Bound PNG inflation/dimensions, scenario structure/recursive aliases, test-log reads (last 64 KiB) and JUnit input
  (8 MiB). These are per-input limits, not an aggregate memory/disk quota.
- Mark `game_wait_for` as non-read-only: method conditions can change state. Clarify that project loading, callbacks,
  `dry_run` validation, test runners and exports are not an OS sandbox.
- Revalidate every open scene's native save destination before save/play/quit, including inactive scenes; refuse
  generic edits of native scene/resource path identities. Project-settings undo refuses changed paths without
  consuming the pending action.
- Reject argv values Godot reinterprets (`%20`, edge whitespace, control characters and option-like export presets)
  before launching or making output folders. Ordinary Unicode names and interior spaces remain supported.
- Prepare indexed Resource previews on copies; refuse indexed Script/non-Resource Object edits. Mask real `@tool`
  annotation tokens even after an inline annotation without changing strings, comments or locations.
- Cap all non-active WebSocket states together and forcibly close withheld handshakes; retain the authenticated client.
- Bound project-controlled Node reads, shrink movie frames before retaining samples, bound portrait dimensions and
  cap encoded GIFs at 64 MiB. None of these is an overall process-memory or disk quota.
- Update transitive `body-parser` to 2.4.0 and `fast-uri` to 3.1.9 for newly published advisories, with lockfile
  regression tests; pin the staged-publishing npm CLI to 12.2.1 rather than resolving `npm@latest`.

### Fixed
- Synchronize the two short-lived shooter regression checkpoints with explicit pause/physics stepping rather than
  remote-call latency; preserve every original condition and gameplay rule, and independently verify the20/120-tick lifetimes.
- Serialize simulation step/input/pause and game run/stop/quit lifecycles. Refuse paused inline timed edits before
  side effects; correlate launched children with their own hello and avoid force-stopping a successor game.
- Use monotonic minimum wall waits for ordinary millisecond input without changing Movie Maker's fixed-step clock.
- Refuse a passing test-run verdict when native Godot errors were logged, even with exit zero and successful JUnit.
- Validate generated artwork requests against the same schema used by registration before publishing a revision.
- Make explicit `assert_no_errors` fail when log acquisition fails or returns a malformed envelope; unavailable
  logs are not a verified empty error log. Preserve best-effort final diagnostics separately.
- Pass the selected project to visual checks in folder/list scenario runs, just as for a single scenario.
- Bind relative Godot executable candidates to the discovery working directory before validation/spawn. Handle
  asynchronous spawn errors without an unhandled process event; failed no-PID launches release their ownership entry.
- Refuse file/script/image replacement when the original cannot be read for its undo snapshot, rather than recording
  an empty original. Keep failed inverse recovery ahead of older edits after unobserved native redo/undo cycles.
- Reject incomplete or structurally malformed JUnit XML before accepting partial passing cases, including with
  process exit zero; retain supported GUT/GdUnit4 reports and single-suite roots.
- Report failed file/script/image/settings/input saves instead of successful edit metadata. Check file inverse I/O
  before consuming native undo; retain failed and native-redone recovery entries, preserve original errors and
  partial-step results, snapshot mutable input settings, and refuse reentrant file/history operations. PNG sidecars
  are checked before removal and orphan metadata is not overwritten; paired removal remains non-atomic.
- Never pass a test runner that exits nonzero, even when its JUnit report claims success. The server also rejects a
  stale addon's contradictory success flag and displays the process exit code in failed summaries.
- Retain editor process ownership after readiness timeout, refuse concurrent/repeated spawn while it is alive, and
  match readiness/quit to its PID. Pin the entire editor-launch request through its final status reply.
- Remove only session metadata matching a successful publication fingerprint. Correlate runtime responses with live
  pending requests, native sessions and run generations; discard late/unsolicited replies and foreign callbacks.
- Refuse changed main/current scene selection after launch/restart waits and recheck physical paths and open-scene
  save destinations at native play. Keep valid main-scene UIDs intact rather than converting them into argv filenames.
- Count inline scenario object keys in the UTF-8 text budget. Enforce colour-specific PNG `tRNS` lengths and forbid
  redundant transparency chunks on alpha images while preserving supported grayscale, RGB and indexed transparency.
- Confirm direct-child exit after termination requests instead of reporting an unobserved successful stop.
  Failed editor shutdown retains ownership; an unconfirmed test-runner stop retains `BUSY` until exit is observed.
  Export timeouts retain partial diagnostics and remain bounded when descendants inherit output pipes.
- Keep synthetic action holds across application focus changes in both `game_input` and `game_step`, while preserving
  input callbacks and explicit/timed/tap release. Native focus-loss tests include a raw-event negative control.
- Finish `hold_frames` / `wait_frames` after game-node physics callbacks, not at the frame-start signal: a one-frame
  hold was released before the RPG could see it. The exact-count regression also exercises physics catch-up at 10 fps.
- Keep project selection pinned through multi-step scenarios/evidence, exports and editor startup/shutdown; concurrent
  project switches return `BUSY`, and failed operations release the pin. A native save refusal does not force-kill an editor.

See `SECURITY-AUDIT.md` for the qualification scope and remaining limits. The earlier unpublished 0.9.3 work below
is included in 0.10.0; npm's preceding public version was 0.9.2.

## [0.9.3] - 2026-10-20 (unpublished; included in 0.10.0)

### Security
- The Claude Code plugin launched the MCP server as `godot-mcp-loop@latest`, so every editor session re-resolved npm
  and would run whatever had been published most recently — including a bad or compromised release. It now pins this
  plugin's exact version, and a test fails if `@latest` comes back.
- `godot-mcp-loop sample` refuses a destination inside the installed package (it would have written into
  `node_modules`, where the next install would delete it, and could overwrite the package's own files).

### Changed
- `SECURITY-AUDIT.md` gains a re-audit of everything added since 0.8.0: export invocation, release workflow, plugin
  launch, `sample`, the bundled sample's contents, and the 0.8.0 path fixes re-checked at HEAD.

## [0.9.2] - 2026-10-20

### Fixed
- The 3D sample is actually inside the npm package now. 0.9.1 added `samples` to `files`, but `files` is relative to
  `server/`, and the bundler did not copy the folder there — so `godot-mcp-loop sample` had nothing to list. The
  bundler now copies `samples/` like the addon and the skill, and a test follows both halves of the rule.

## [0.9.1] - 2026-10-20

### Added
- The 3D sample ships with the package: `godot-mcp-loop sample marble-3d <dir>` copies the standalone Marble Run project
  (its own `project.godot`, scenes, scripts, seven scenarios, `README.md` and `DESIGN.md`), and `sample` alone lists
  what is bundled. `examples/marble` is generated from `samples/marble-3d` by `scripts/sync-marble-example.mjs`, with a
  test that fails when the copy drifts.
- Reason-focused comments in every Marble Run script, and `DESIGN.md`: why the course is a staircase (0.54 m drop over
  3 m versus a 1.6 m jump), grounded-only braking, the total-velocity speed cap, the `exp` camera smoothing, the wall
  ray's exclusion, the input lock, and why the coin, goal and checkpoint only report.

## [0.9.0] - 2026-10-20

### Added
- Claude Code plugin (`.claude-plugin/plugin.json` + `marketplace.json`): one-step install
  (`/plugin install godot-mcp-loop --marketplace AI-osho/godot-mcp-loop`) that registers the `godot-loop` MCP server
  (asking for the project path once) and ships the agent skill. `claude plugin validate` passes.
- The 3D sample now ships with the package: `godot-mcp-loop sample marble-3d <dir>` copies the standalone Marble Run
  project (scenes, scripts, seven scenarios, its own project.godot and input actions) into a folder, and `sample` alone
  lists what is bundled.
- `server.json` and `mcpName` prepare the package for the official MCP Registry (name `io.github.AI-osho/godot-mcp-loop`);
  a test keeps the manifest's version and name in step with `server/package.json`.
- README (en/ja): a five-minute tour (install → connect → one change and one check → record with `movie`) and the
  Marble Run recording at the top of the samples.
- `project_export`: build the project with one of its `export_presets.cfg` presets (`--export-release`, headless, fixed
  argument list, no shell). The output is confined to `res://build/` — `res://build/<preset>/` by default, `index.html`
  for Web — so an export can never overwrite the project. Reports the files written with their sizes and the log tail;
  `dry_run` shows the command; a missing template set fails with `TEMPLATES_MISSING` and the menu path to install them.

## [0.8.1] - 2026-10-20

### Fixed
- Scenario evidence can no longer be written into `addons/mcp_loop/`: `save_to: "res://addons/mcp_loop/…"` used to write
  PNGs and reports into the addon, where a script runs in the editor. Found by the new mutation test; other addons stay
  writable, matching the addon's own rule.

### Security
- Two property tests generate spellings of protected paths (case flips, doubled slashes, `./`) — about 1,400 per run —
  and require every one that still resolves to be refused. They fail against the pre-fix code by design, and found the
  evidence hole above.

## [0.8.0] - 2026-10-20

### Security
- Path sandbox: letter-case variants of protected folders are refused. `res://.GIT/config` used to read `.git/config`
  and `res://Addons/mcp_loop/x.gd` used to write into the addon on macOS and Windows, which resolve names
  case-insensitively (audit finding 1, [SECURITY-AUDIT.md](SECURITY-AUDIT.md)).
- Every tool rejects undeclared arguments, not only the forwarded ones (audit finding 2).
- Server-side path resolution applies the same case-insensitive rule (scenario evidence and scenario files), so
  `save_to: "res://.GODOT/…"` can no longer write into the real `.godot/`.
- A version mismatch between the addon and the server is logged when the connection opens, not only reported by
  `godot_status`.
- Release tags `v*` are protected against deletion and force-updates by the `protect-release-tags` ruleset (finding 3).
- `docs/security.md` documents the canonicalisation rule and the trust boundary for projects you did not write.

### Fixed
- `game_input` refuses steps that need physics frames while the game is paused (it used to wait the real time and change
  nothing), pointing at `game_step` instead.
- `scenario_run` runs a numbered folder in natural order (`2_movement.yaml` before `10_chaos.yaml`); it sorted names as
  plain strings before.
- `input_action_set` reports an action that already matches as `unchanged` and leaves project.godot alone; when it does
  write, the result says that Godot rewrites the file in its canonical form (blank lines between actions are dropped).

### Added
- `examples/marble`: the first 3D sample — a marble that rolls down a ramp, jumps 3 m and 2 m gaps, crosses a beam and
  reaches the goal with 10 coins, two checkpoints and three lives. Its course is a staircase (each landing 0.6 m higher),
  so a gap cannot be crossed by rolling off the edge; `7_gap_needs_jump.yaml` checks both that forward alone falls and
  that a jump at speed lands.
- `game_in_view` (is a Node3D inside the camera's view, and where on screen), `game_ray` (cast a world-space ray:
  hit, position, normal, distance, collider, with `exclude` / `collision_mask` / areas) and `game_contacts` (a
  RigidBody3D's contact points and the bodies they touch) — the 3D observations that used to need a screenshot or a
  hand-written probe. A child RayCast3D rotates with its body; `game_ray` uses world axes.
- `Transform3D`, `Basis`, `Quaternion`, `AABB` and `Plane` read and write as JSON objects/arrays instead of Godot
  literal strings: `{origin, basis: {x, y, z}}`, `{x, y, z}`, `[x, y, z, w]`, `{position, size}`, `{normal, d}` —
  including sub-properties such as `transform:origin:y` and `aabb:size:z` in `game_query`, `game_set`, conditions and
  records.
- `record` takes `method` / `args` (`game_input` and scenario input), so a method's return value can be sampled:
  `{node: ".", method: "summary", properties: ["ball_pos:2"]}`.
- `game_ui_audit`: walk the Control tree of the running game and report layout problems (no size, outside the
  viewport, extending beyond the parent panel, clipped text, overlapping labels) with rects, anchors and text — a HUD
  can be checked without reading a screenshot.
- `match_screenshot` scenario step: compare the screen with a baseline PNG kept in the project (written on the first
  run, `update: true` to refresh). On a mismatch the report carries a red diff image and the step fails; `region`,
  `ignore`, `tolerance` and `pixel_tolerance` tune the comparison.
- Screenshots of the running game are scaled to the project's viewport size (`normalize: "none"` keeps the window
  size), and the result text gives the window size when it differed. Repeated captures of the same screen used to
  differ in size (1150×647 and 960×540 for one project), which made baseline comparisons impossible.
- `project_info` reports the viewport size and stretch mode.
- `scenario_run` `movie.from_step` / `movie.to_step`: keep only that section of the recording in the GIF, contact
  sheet and `frames/`. The whole run is still recorded and the server cuts the frames afterwards; contact labels keep
  the time from the start of the recording.
- `project_setting_set`: change the main scene, viewport and window size, stretch mode/aspect, project name or
  `max_fps` from a fixed list of keys (other keys are refused). Undoable; the editor window and a running game apply
  them when they start.
- `game_input` accepts `pause_at_end: true`: the game is left paused when the sequence finishes, so the next call
  reads the state the input produced instead of a later one (the game keeps running between calls).
- `script_write` / `script_edit` report the `class_name` they registered and wait until the editor's global class
  list contains it, so a script that uses a type written moments earlier compiles right away.

### Fixed
- Every tool now rejects an undeclared argument. Only the forwarded tools did (they share one registration helper);
  `godot_status`, `project_list`, `project_connect`, `editor_launch`, `editor_quit`, `screenshot`, `scenario_run` and
  `test_run` used plain shapes, so the SDK silently dropped unknown keys.
- A script that used a `class_name` declared by a just-written script failed with "Could not find type" until the
  editor was restarted. The tools now scan and wait for the class; when that does not help, the parse error hints at
  restarting the editor.
- An argument a tool does not declare (for example `method` on `game_query`) is rejected with `Unrecognized key`
  instead of being silently dropped.
- `game_step` reports `stepped_frames`, and the reference says `physics_frame` is the engine's total counter — it
  keeps increasing while the game is paused, so it is not the number of frames stepped.

## [0.7.0] - 2026-10-19

One registration for many projects, an agent that can open and close the editor, Movie Maker recordings with a GIF
and a contact sheet, and the sample games' scenarios in CI (which found two runtime bugs fixed here).

### Added
- `project_connect` / `project_list`: one server registration for many projects (#12). Start the server with
  `--projects-root <folder>` (repeatable, or `GODOT_PROJECTS_ROOT`) and the agent can list the Godot projects below it
  (name, addon installed, editor running) and point the running server at another one; the following tool calls work
  on it. Targets must contain `project.godot` and resolve inside a root (symbolic links included, not `.godot/` or
  `.git/`). Without `--projects-root` nothing changes (`PROJECT_SWITCH_DISABLED`). `godot_status` shows
  `projects_roots`; the `GODOT_NOT_RUNNING` hint mentions switching when it is enabled. A connect still in flight for
  the previous project is discarded.
- `editor_launch` / `editor_quit`: the agent can open the Godot editor on the current project and close it again.
  Godot is the server's new `--godot <path>` / `GODOT_BIN`, else the first Godot 4.5+ on `PATH` or in the usual install
  folders (checked with `--version`). The editor starts detached with a fixed argument list (`[--headless] -e --path
  <project>`), no shell, output in `res://.godot/mcp_loop/editor.log`; the tool waits until the bridge answers and
  returns the `godot_status` fields. It refuses projects without the addon installed and enabled, and reports an
  editor that exits early with the end of its log. `editor_quit` closes only editors this server opened: stops the
  game, saves the open scenes (new bridge method `editor.quit`), waits for the process, SIGTERM after `timeout_ms`.
- `scenario_run` `movie`: records the run with Godot's Movie Maker (fixed frame rate) and saves `movie.gif` and
  `contact.png` — evenly spaced, labelled frames in one image, also returned to the agent so it can see the motion —
  with the evidence (`save_to`); `frames: true` keeps every frame. Options `fps`, `gif`, `gif_fps`, `max_width`,
  `contact_sheet`. The addon sets the Movie Maker settings only for that launch, the frames go to
  `res://.godot/mcp_loop/movie/`, and the game is asked to quit by itself at the end (`game.stop {graceful: true}`, new
  runtime command `quit`). GIF and PNG encoding are built in (no new dependencies). Needs a game window
  (`RENDERING_UNAVAILABLE` when the game runs headless).
- Test: every tool is listed in `docs/tools.md` and the three READMEs.
- CI job "samples": the 19 regression scenarios of the sample games (platformer, Falling Blocks, shooter, side-scroller,
  RPG) and two Movie Maker recordings run against a real editor with the games in a window (xvfb, software OpenGL);
  the screenshots, reports and GIFs are kept as the `sample-evidence` artifact for a visual check.
- Release automation: pushing tag `vX.Y.Z` runs `.github/workflows/release.yml` — checks that the tag, the package,
  the addon and the CHANGELOG agree, builds the addon zip, the npm tarball and `SHA256SUMS.txt`
  (`scripts/release-artifacts.sh`), creates the GitHub release with notes from the CHANGELOG, and stages exactly that
  tarball on npm with trusted publishing (no token); a maintainer approves it with 2FA. `docs/releasing.md`.

### Fixed
- `screenshot` with `target: "editor"` no longer hangs (30 s `TIMEOUT`) when the editor is idle in the background: in
  low-processor mode it draws only on changes, so the addon now requests a redraw (and forces one after 2 s).
- Commands sent to a running game no longer run in the middle of the game's own code. GDScript polls the debugger
  every few thousand executed lines, and the runtime agent handled requests right there, so e.g. a `game_call` that
  freed enemies could run inside the game's loop over those enemies ("previously freed" errors, found by the new CI
  job). Requests are now queued and handled at the next deferred-call flush, between callbacks.
- Recording a movie on a slow machine: `wait_for` timeouts count game time while recording (like waits and holds), a
  scenario's `wait_ms` waits in the game instead of in the server, and the editor's and server's safety timeouts get
  ten times more room — before, a game rendering slower than real time hit timeouts early.

## [0.6.0] - 2026-10-18

Agent workflow and distribution, from reviewing Claude-Code-Game-Studios and Coding-Solo/godot-mcp (#13–#16).

### Added
- Agent skill `.claude/skills/godot-mcp-loop` (Agent Skills format): the edit → run → observe → judge loop,
  deterministic checks, scenario patterns, test hooks and pixel art. Its YAML and JSON examples are validated
  against the real schemas in the test suite.
- `scripts/new-game.sh`: creates a new Godot project with the addon enabled, the agent skill, `AGENTS.md` /
  `CLAUDE.md`, a `scenarios/` folder and an initial commit; optionally registers the MCP server with Claude Code.
- `AGENTS.md` / `CLAUDE.md` for agents working on this repository.
- `scenario_run` `save_to`: keeps the evidence as files in a project folder — every screenshot as `NN-label.png`,
  `report.md` (summary and images) and `report.json`; a folder run gets one subfolder per scenario and `summary.md`.
  The folder gets a `.gdignore`; a re-run replaces only its own files; checked before the game starts (#13).
- `scripts/new-game.sh` adds `PROGRESS.md` and Claude Code project settings: a `SessionStart` hook prints
  `PROGRESS.md`, the last commits and uncommitted changes into the agent's context (startup, resume, `/clear`, after
  compaction; under Claude Code's 10,000 character limit), the godot-loop tools are allowed, destructive shell commands
  and reading the session token are denied. `qa/evidence/` is ignored by git (#14).
- `test_run`: runs the project's GUT or GdUnit4 unit tests in a separate headless Godot process started by the editor
  (its own executable, no shell, only the framework's runner script), with a timeout, and returns pass/fail counts,
  each failing test with its message and the log's error lines, parsed from the JUnit report. `path` (folder or test
  script), `test` (GUT), `framework` when both are installed. Error codes `TEST_FRAMEWORK_NOT_FOUND` and `BUSY` (#15).
- npm package with the addon and the agent skill bundled: `npx -y godot-mcp-loop@<version> --project <dir>` starts the
  server, and `npx godot-mcp-loop install-addon <dir> [--skill] [--force] [--no-enable]` copies the addon of the same
  version into a project and enables it in `project.godot` (keeps other plugins; refuses symbolic links; another
  version needs `--force`). `server/README.md` for the npm page (#16).

## [0.5.0] - 2026-10-18

Tool improvements from the RPG generation trial (#6–#9).

### Added
- `game_step` takes `press` / `release` / `tap` lists of actions, sent just before the first stepped frame like real
  input — the game sees them in that frame as `Input.is_action_just_pressed()` and as input events; `tap` lasts one
  frame. Scenario steps: `step: {frames, press?, release?, tap?}` (#6). (Godot counts a press made during a physics
  frame as "just pressed" only from the next frame, so the input is sent between frames.)
- Conditions can check a method's return value: `{node, method, args?, property?, op, value}` where `property` is a
  path inside the result (e.g. `summary().state`). Works in `game_wait_for`, scenario `wait_for` / `assert` and inline
  steps (#7).
- `scenario_run` runs a folder (`path` to a directory) or a list (`paths`) and returns one summary with the details of
  failures; `stop_on_failure` ends the batch early (#8).
- `record.per: "physics"` samples once per physics frame and adds the frame index (#9).
- `scenario_run` with a folder or list sends a progress notification after each scenario, so clients that reset their
  timeout on progress can run long batches.

### Changed
- Development dependencies: TypeScript 7 (emitted JavaScript identical to 5.9); `@types/node` on Node 22, the oldest
  line the test toolchain accepts (Node 20 is still tested in CI); CI actions updated (checkout 7, setup-node 7,
  cache 6), still pinned to commit SHAs.
- The RPG sample's movement scenario drives frame-exact moves with `step: {frames: 1, tap: [...]}` and checks
  `summary()` directly, instead of a `start_move()` test hook.

## [0.4.1] - 2026-10-18

### Added
- Fourth advanced sample: an NES-style RPG, "星剣のルカ" (`examples/rpg/`), generated by DeepSeek V4.1 Flash with an
  original story, cast and monsters — title, prologue, grid movement, NPC dialogue, random encounters, front-view
  battles, a boss and an ending; six scenarios. Four small fixes after review (hold to keep walking, three cosmetic
  overlaps).
- The falling-block puzzle sample is now `examples/blocks/` ("Falling Blocks"), named generically.
- `SECURITY.md` and Dependabot configuration (npm, GitHub Actions).
- The server package now ships its `LICENSE`.

### Security
- Godot literals given as strings are parsed only when they are a flat literal of the expected type. Godot's
  `str_to_var` constructs objects (`Object(...)`) while parsing, so such strings could create (and leak) objects and
  bypass the "no inline scripts" rule.
- The MCP server now refuses `.godot/` and `.git/` when reading project files (`scenario_run`, `file_write`
  validation), matching the addon; previously `res://.godot/mcp_loop/session.json` was readable through it.
- The `project_info` file listing no longer follows symbolic links (paths outside the project; endless recursion on
  a link loop).
- CI: actions pinned to commit SHAs, checkout without persisted credentials, job timeouts.

## [0.4.0] - 2026-10-18

Improvements from the vertical-shooter and side-scroller generation trials, and three advanced samples.

### Added
- Advanced samples in `examples/`: a falling-block puzzle, a vertical shooter and a side-scroller, each generated end to end by an AI
  agent through godot-mcp-loop (Claude Opus 5.5 and DeepSeek V4.1 Flash) and verified independently.
- Frame-based input timing: `hold_frames` / `wait_frames` count physics frames, so tests of logic in
  `_physics_process` don't depend on wall-clock time (a momentary stall made a "hold 2.5 s" test fail once).
- Inline `set` / `call` / `assert` / `wait_for` steps inside `game_input` (and scenario `input`): they run inside the
  game between inputs with no time passing; a failing step aborts the sequence and releases held input.
- `record.expect`: checks on the recording summary (`{property, stat: min|max|first|last|min_at_ms|max_at_ms, op, value}`),
  failing with `ASSERTION_FAILED` and the actual value. Scenario `input` accepts `{steps, record}`.
- Relative waits: `op: changed | increased | decreased` compare with the value seen when waiting starts.
- `image_write` `mirror: x | y | xy` (with `mirror_overlap`) completes symmetric sprites from a half or quarter.
- `game_pause` / `game_step` (and scenario `pause:` / `step:`): freeze the game while inspecting or setting it up across calls,
  then run exactly N physics frames — requested in both the shooter and the side-scroller trials.
- `tolerance` and `message` on `game_wait_for` / scenario `wait_for` / `assert`.
- `image_write` palette entries may be `null` or `"transparent"`; a flat `frames` list gets an error showing the expected shape.

### Fixed
- `input_action_set` stored events for "keyboard only" (device 16); they now match all devices (-1) like actions
  made in the editor.
- The first `image_write` into a new folder logged "Can't find file … during file reimport" in the editor.
- Responses containing control characters (e.g. colored log lines) timed out: Godot's `JSON.stringify` leaves them
  unescaped, which the server's JSON parser rejected. The server now escapes them and parses again; captured logs
  drop terminal color codes.

## [0.3.0] - 2026-10-17

Tool improvements from the falling-block puzzle generation trial (Claude Code built a complete game; these remove the friction it reported).

### Added
- `game_set` / `game_call`: change state in the running game (members, array elements, dictionary keys; values
  converted to the existing type; all-or-nothing) and call methods (arguments converted to declared types,
  coroutines awaited). Scenario steps `set` and `call` do the same, so test setups no longer need extra scenes.
- Scenario `repeat: {times, steps}` (nestable, up to 10 000 expanded steps). Reported as one step; a failure names
  the iteration and inner step.
- `script_edit`: partial edits by exact text replacement (unique match or `replace_all`, applied in order),
  compile-checked and undoable like `script_write`. In the trial the model bypassed the editor for small fixes because
  every change needed the whole file.
- `image_write`: pixel-art PNGs from text (palette of single characters + rows; frames become a horizontal sprite
  sheet; nearest-neighbour scaling), imported immediately so they can be used as textures; undoable.
- `file_write`: text files (.yaml/.yml/.json/.md/.txt/.csv) by whole content or exact edits; YAML syntax is checked
  before writing, scenario files are validated (warnings), JSON must parse; undoable.
- `input_action_set`: add, replace or remove input actions (keys by physical position, mouse and joypad buttons) in
  project.godot; undoable.
- `game_input` `record.mode: "changes"` keeps samples only when a value changes.
- Indexed property paths everywhere values are read (`items:3`, `items:-1`, `stats:hp`, `area:size:x`) with errors
  that explain the problem (index out of range with size, missing key with the available keys, unknown member).

### Changed
- `scenario_run` returns only the summary by default (each step with what it checked and the observed value or query
  result, the first game errors, screenshot labels); `report: "full"` adds the JSON report.
- `project_info` hides Godot's ~90 built-in `ui_*` input actions unless `include_builtin_actions` is set.
- `script_write` returns a one-line summary for new files instead of a diff of every line; diffs are capped at 300 lines.

### Performance
- The editor throttles its main loop to 100 ms per iteration while its window is in the background, and every bridge
  hop waited for an iteration: an editor call took ~100 ms and a game round trip ~300 ms. While requests are active
  (and for 30 s after), the addon now shortens the loop sleep to 5 ms, then restores the editor's own value.
  Measured: editor call 100 → 5 ms, game round trip 300 → 38 ms, for about +2 % CPU while active.

### Changed
- `game_input` `record` documentation: min/max are computed over every recorded frame; only the returned sample list
  is thinned to 50. In both re-trials the model raised `interval_ms` believing recording itself was capped at 50,
  which made the apex measurement slightly less precise.

## [0.2.1] - 2026-10-17

### Added
- `godot_status` reports `server_version` and a `warning` when the addon and the MCP server versions differ — found
  in the re-trial, where a stale server process kept running after an update and new tools silently looked missing.

## [0.2.0] - 2026-10-17

Fixes and additions from the first hands-on trial with Claude Code.

### Fixed
- The MCP server never reconnected after it had once found the editor not running: a synchronous
  session-file error left a failed connection attempt cached. It now reconnects as soon as the editor is back.
- Numbers sent as strings (`"2"`) made `game_wait_for` fail (`compares numbers only`). Value parameters now declare
  their JSON types, and the addon also accepts numeric/JSON strings in comparisons and property values.
- Scenario failure screenshots were labelled with a 0-based step number; they now match the 1-based summary.
- The not-running hint said Godot 4.4+; the addon needs 4.5+.

### Added
- Embedded resources: `{"new": "RectangleShape2D", "properties": {"size": [32, 48]}}` in `node_add` / `node_set`
  (any concrete `Resource` class except scripts, nesting allowed). `node_get` returns embedded resources in the same form.
- `game_input` `record` option: samples node properties every frame during the input sequence and returns
  min/max with timestamps, so brief states (the top of a jump) can be measured in one call.
- Scenario step results carry `target` (what was checked, e.g. `Player.position:y >= 370`), and the summary shows it
  with the observed value.
- One-time checks (`timeout_ms: 0`, scenario `assert`) fail with `ASSERTION_FAILED` and the actual value instead of
  `TIMEOUT ... within 0 ms`.

## [0.1.0] - 2026-10-17

First private preview.

### Added
- Godot 4 editor addon with a localhost-only, token-authenticated WebSocket bridge (protocol v1).
- MCP server (stdio) with 22 tools:
  - status: `godot_status`, `project_info`
  - editing (undoable, `dry_run`, validated): `scene_open`, `scene_create`, `scene_save`, `scene_tree`,
    `node_add`, `node_delete`, `node_get`, `node_set`, `script_read`, `script_write` (compile-checked, diff),
    `script_attach`, `edit_undo` (only reverts MCP edits)
  - run & observe: `game_run`, `game_stop`, `game_query`, `game_input`, `game_wait_for`, `logs_read`, `screenshot`
  - judge: `scenario_run` (YAML/JSON scenarios with per-step report, failure screenshot, game errors)
- In-game runtime (`MCPLoopRuntime` autoload) over Godot's debugger channel; inactive in exported builds.
- Automatic continue on debugger breaks caused by script errors (opt out with `pause_on_error`).
- Platformer example with passing and intentionally failing scenarios.
- Tests: GDScript unit tests, TypeScript unit tests, end-to-end tests against a real headless editor and game; CI on Linux.
