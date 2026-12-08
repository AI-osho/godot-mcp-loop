@tool
extends RefCounted
## tilemap.edit: inspect a TileMapLayer's TileSet, build a TileSet from a PNG grid, and read,
## paint, erase or terrain-connect cells. Cell changes are one undoable step each
## (the layer's tile_map_data before and after).

const Protocol = preload("res://addons/mcp_loop/bridge/protocol.gd")
const PathGuard = preload("res://addons/mcp_loop/util/path_guard.gd")

const MAX_CELLS := 4096
const MAX_RECT_CELLS := 65536
const MAX_LISTED_TILES := 256
const MAX_GRID_TILES := 4096

var ctx: RefCounted


func _init(context: RefCounted) -> void:
	ctx = context


func register(router: RefCounted) -> void:
	router.register("tilemap.edit", _tilemap)


func _tilemap(p: Dictionary) -> Dictionary:
	var root: Node = ctx.edited_root()
	if root == null:
		return ctx.no_scene_error()
	var found := _layer(root, String(p.get("layer", "")))
	if not found.ok:
		return found
	var layer: TileMapLayer = found.result.layer
	var action := String(p.get("action", "info"))
	if action == "info":
		return _info(layer)
	if action == "setup":
		return _setup(root, layer, p)
	if layer.tile_set == null:
		return Protocol.err(Protocol.INVALID_PARAMS, "%s has no TileSet yet." % ctx.rel_path(layer), "Create one from a PNG with action setup {texture, tile_size}.")
	match action:
		"get":
			return _get_cells(layer, p)
		"set", "erase", "terrain":
			return _paint(root, layer, action, p)
	return Protocol.err(Protocol.INVALID_PARAMS, "action must be info, setup, get, set, erase or terrain.")


func _layer(root: Node, path: String) -> Dictionary:
	if path != "":
		var node: Node = ctx.resolve_node(path)
		if node == null:
			return ctx.node_not_found(path)
		if node.get_class() == "TileMap":
			return Protocol.err(Protocol.INVALID_PARAMS, "%s is a TileMap, which Godot 4.3+ replaces with TileMapLayer nodes." % ctx.rel_path(node),
				"In the editor, select it and use the TileMap panel's \"Extract TileMap layers as individual TileMapLayer nodes\", or add a TileMapLayer.")
		if not node is TileMapLayer:
			return Protocol.err(Protocol.INVALID_PARAMS, "%s is a %s, not a TileMapLayer." % [ctx.rel_path(node), node.get_class()])
		return Protocol.ok({"layer": node})
	var layers: Array = []
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is TileMapLayer:
			layers.append(n)
		for c in n.get_children():
			if c.owner == root:
				stack.append(c)
	if layers.size() == 1:
		return Protocol.ok({"layer": layers[0]})
	if layers.is_empty():
		return Protocol.err(Protocol.NODE_NOT_FOUND, "The edited scene has no TileMapLayer.", "Add one with node_add {\"type\": \"TileMapLayer\"}.")
	return Protocol.err(Protocol.INVALID_PARAMS, "The scene has several TileMapLayers; choose one with 'layer'.",
		"Layers: %s" % ", ".join(layers.map(func(n: Node) -> String: return ctx.rel_path(n))))


static func _vec2i(v: Variant) -> Variant:
	if typeof(v) == TYPE_ARRAY and v.size() == 2 and typeof(v[0]) in [TYPE_INT, TYPE_FLOAT] and typeof(v[1]) in [TYPE_INT, TYPE_FLOAT] \
			and float(v[0]) == floor(float(v[0])) and float(v[1]) == floor(float(v[1])):
		return Vector2i(int(v[0]), int(v[1]))
	if typeof(v) == TYPE_DICTIONARY and v.has("x") and v.has("y"):
		return _vec2i([v.x, v.y])
	return null


static func _rect(v: Variant) -> Variant:
	if typeof(v) != TYPE_ARRAY or v.size() != 4:
		return null
	var a: Variant = _vec2i([v[0], v[1]])
	var b: Variant = _vec2i([v[2], v[3]])
	if a == null or b == null or b.x <= 0 or b.y <= 0:
		return null
	return Rect2i(a, b)


func _info(layer: TileMapLayer) -> Dictionary:
	var out := {"layer": ctx.rel_path(layer), "used_cells": layer.get_used_cells().size()}
	var used := layer.get_used_rect()
	out["used_rect"] = [used.position.x, used.position.y, used.size.x, used.size.y]
	var ts := layer.tile_set
	if ts == null:
		out["tile_set"] = null
		out["hint"] = "Create a TileSet from a PNG grid with action setup {texture, tile_size}."
		return Protocol.ok(out)
	var sources: Array = []
	for i in ts.get_source_count():
		var id := ts.get_source_id(i)
		var src := ts.get_source(id)
		var s := {"id": id, "type": src.get_class()}
		if src is TileSetAtlasSource:
			var atlas := src as TileSetAtlasSource
			s["texture"] = atlas.texture.resource_path if atlas.texture != null else null
			s["region_size"] = [atlas.texture_region_size.x, atlas.texture_region_size.y]
			var tiles: Array = []
			for t in atlas.get_tiles_count():
				if tiles.size() >= MAX_LISTED_TILES:
					s["tiles_total"] = atlas.get_tiles_count()
					break
				var coords := atlas.get_tile_id(t)
				var entry := {"atlas": [coords.x, coords.y]}
				var size := atlas.get_tile_size_in_atlas(coords)
				if size != Vector2i.ONE:
					entry["size"] = [size.x, size.y]
				var alts := atlas.get_alternative_tiles_count(coords)
				if alts > 1:
					entry["alternatives"] = alts
				var data := atlas.get_tile_data(coords, 0)
				for layer_i in ts.get_physics_layers_count():
					if data.get_collision_polygons_count(layer_i) > 0:
						entry["collision"] = true
						break
				tiles.append(entry)
			s["tiles"] = tiles
		sources.append(s)
	var terrains: Array = []
	for set_i in ts.get_terrain_sets_count():
		var names: Array = []
		for t in ts.get_terrains_count(set_i):
			names.append({"terrain": t, "name": ts.get_terrain_name(set_i, t)})
		terrains.append({"terrain_set": set_i, "terrains": names})
	out["tile_set"] = {"tile_size": [ts.tile_size.x, ts.tile_size.y], "sources": sources, "terrain_sets": terrains,
		"physics_layers": ts.get_physics_layers_count(), "file": ts.resource_path if not ts.resource_path.contains("::") else ""}
	return Protocol.ok(out)


## A TileSet with one atlas source: every non-empty grid cell of the PNG becomes a tile;
## `collision: true` adds a physics layer with a full-cell collision square on each tile.
func _setup(root: Node, layer: TileMapLayer, p: Dictionary) -> Dictionary:
	if layer.tile_set != null and not p.get("replace", false):
		return Protocol.err(Protocol.ALREADY_EXISTS, "%s already has a TileSet." % ctx.rel_path(layer), "Pass replace: true to replace it (undoable), or paint with the existing one.")
	var tex_path := PathGuard.normalize(String(p.get("texture", "")))
	var reason := PathGuard.check_read(tex_path)
	if reason != "":
		return Protocol.err(Protocol.PATH_FORBIDDEN, reason)
	if not ResourceLoader.exists(tex_path):
		return Protocol.err(Protocol.FILE_NOT_FOUND, "Texture not found (or not imported yet): %s" % tex_path)
	var tex := load(tex_path) as Texture2D
	if tex == null:
		return Protocol.err(Protocol.INVALID_PARAMS, "%s is not a texture." % tex_path)
	var size_v: Variant = _vec2i(p.get("tile_size"))
	if size_v == null or size_v.x < 1 or size_v.y < 1 or size_v.x > 1024 or size_v.y > 1024:
		return Protocol.err(Protocol.INVALID_PARAMS, "tile_size must be [width, height] in pixels (1-1024).")
	var size: Vector2i = size_v
	var cols := tex.get_width() / size.x
	var rows := tex.get_height() / size.y
	if cols < 1 or rows < 1:
		return Protocol.err(Protocol.INVALID_PARAMS, "The texture (%dx%d) is smaller than one tile." % [tex.get_width(), tex.get_height()])
	if cols * rows > MAX_GRID_TILES:
		return Protocol.err(Protocol.INVALID_PARAMS, "The grid has %d cells; at most %d are supported." % [cols * rows, MAX_GRID_TILES])
	var img := tex.get_image()
	if img != null and img.is_compressed():
		img = img.duplicate()
		img.decompress()
	var ts := TileSet.new()
	ts.tile_size = size
	var collision: bool = p.get("collision", false)
	if collision:
		ts.add_physics_layer()
	var atlas := TileSetAtlasSource.new()
	atlas.texture = tex
	atlas.texture_region_size = size
	var created: Array = []
	for y in rows:
		for x in cols:
			var region := Rect2i(x * size.x, y * size.y, size.x, size.y)
			if img != null and img.get_region(region).is_invisible():
				continue
			atlas.create_tile(Vector2i(x, y))
			created.append([x, y])
	if created.is_empty():
		return Protocol.err(Protocol.INVALID_PARAMS, "Every %dx%d cell of %s is transparent." % [size.x, size.y, tex_path])
	var source_id := ts.add_source(atlas)
	if collision:
		var hw := size.x / 2.0
		var hh := size.y / 2.0
		for c: Array in created:
			var data := atlas.get_tile_data(Vector2i(c[0], c[1]), 0)
			data.add_collision_polygon(0)
			data.set_collision_polygon_points(0, 0, PackedVector2Array([Vector2(-hw, -hh), Vector2(hw, -hh), Vector2(hw, hh), Vector2(-hw, hh)]))
	var info := {"layer": ctx.rel_path(layer), "source": source_id, "tile_size": [size.x, size.y], "tiles": created.size(),
		"grid": [cols, rows], "collision": collision, "atlas": created.slice(0, MAX_LISTED_TILES)}
	if p.get("dry_run", false):
		info["dry_run"] = true
		return Protocol.ok(info)
	var old := layer.tile_set
	ctx.commit("tileset for %s" % layer.name, root, func(ur: EditorUndoRedoManager) -> void:
		ur.add_do_property(layer, "tile_set", ts)
		ur.add_undo_property(layer, "tile_set", old))
	return Protocol.ok(info)


func _get_cells(layer: TileMapLayer, p: Dictionary) -> Dictionary:
	var rect: Variant = layer.get_used_rect()
	if p.has("rect"):
		rect = _rect(p.rect)
		if rect == null:
			return Protocol.err(Protocol.INVALID_PARAMS, "rect must be [x, y, width, height] in cells.")
	var cells: Array = []
	var total := 0
	for cell: Vector2i in layer.get_used_cells():
		if not (rect as Rect2i).has_point(cell):
			continue
		total += 1
		if cells.size() < MAX_CELLS:
			var coords := layer.get_cell_atlas_coords(cell)
			var entry := {"cell": [cell.x, cell.y], "source": layer.get_cell_source_id(cell), "atlas": [coords.x, coords.y]}
			var alt := layer.get_cell_alternative_tile(cell)
			if alt != 0:
				entry["alt"] = alt
			cells.append(entry)
	cells.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.cell[1] < b.cell[1] or (a.cell[1] == b.cell[1] and a.cell[0] < b.cell[0]))
	var r: Rect2i = rect
	var out := {"layer": ctx.rel_path(layer), "rect": [r.position.x, r.position.y, r.size.x, r.size.y], "cells": cells, "count": total}
	if total > cells.size():
		out["truncated"] = true
	return Protocol.ok(out)


## Positions from 'cells' ([[x, y], ...] or [{cell: [x, y], ...}]) and/or 'rect'.
func _positions(p: Dictionary) -> Dictionary:
	var out: Array = []
	if p.has("rect"):
		var r: Variant = _rect(p.rect)
		if r == null:
			return {"ok": false, "error": "rect must be [x, y, width, height] in cells."}
		if r.size.x * r.size.y > MAX_RECT_CELLS:
			return {"ok": false, "error": "rect covers %d cells; at most %d per call." % [r.size.x * r.size.y, MAX_RECT_CELLS]}
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				out.append({"cell": Vector2i(x, y)})
	var cells: Variant = p.get("cells", [])
	if typeof(cells) != TYPE_ARRAY or cells.size() > MAX_CELLS:
		return {"ok": false, "error": "'cells' must be a list of at most %d cells." % MAX_CELLS}
	for c: Variant in cells:
		var entry := {}
		var pos: Variant = _vec2i(c)
		if pos == null and typeof(c) == TYPE_DICTIONARY:
			pos = _vec2i(c.get("cell"))
			entry = c
		if pos == null:
			return {"ok": false, "error": "Cells are [x, y] or {\"cell\": [x, y], \"atlas\": [ax, ay]}; got %s." % JSON.stringify(c)}
		entry = entry.duplicate()
		entry["cell"] = pos
		out.append(entry)
	if out.is_empty():
		return {"ok": false, "error": "Give 'cells' or 'rect'."}
	return {"ok": true, "positions": out}


func _tile(ts: TileSet, spec: Dictionary, defaults: Dictionary) -> Dictionary:
	var source := int(spec.get("source", defaults.get("source", -1)))
	if source == -1 and ts.get_source_count() == 1:
		source = ts.get_source_id(0)
	if not ts.has_source(source):
		return {"ok": false, "error": "TileSet has no source %d (sources: %s)." % [source, ", ".join(range(ts.get_source_count()).map(func(i: int) -> String: return str(ts.get_source_id(i))))]}
	var src := ts.get_source(source)
	var atlas: Variant = _vec2i(spec.get("atlas", defaults.get("atlas")))
	if atlas == null:
		if src is TileSetScenesCollectionSource:
			atlas = Vector2i.ZERO
		else:
			return {"ok": false, "error": "Give 'atlas': [column, row] of the tile in the atlas (tilemap_edit action info lists them)."}
	var alt := int(spec.get("alt", defaults.get("alt", 0)))
	if not src.has_tile(atlas) or not src.has_alternative_tile(atlas, alt):
		return {"ok": false, "error": "Source %d has no tile at atlas %s with alternative %d." % [source, atlas, alt]}
	return {"ok": true, "source": source, "atlas": atlas, "alt": alt}


func _paint(root: Node, layer: TileMapLayer, action: String, p: Dictionary) -> Dictionary:
	var ts := layer.tile_set
	var got := _positions(p)
	if not got.ok:
		return Protocol.err(Protocol.INVALID_PARAMS, got.error)
	var positions: Array = got.positions
	if positions.size() > MAX_RECT_CELLS:
		return Protocol.err(Protocol.INVALID_PARAMS, "At most %d cells per call." % MAX_RECT_CELLS)
	var defaults := {}
	for k in ["source", "atlas", "alt"]:
		if p.has(k):
			defaults[k] = p[k]
	var plan: Array = []
	if action == "set":
		var cache := {}
		for entry: Dictionary in positions:
			var key := JSON.stringify([entry.get("source", defaults.get("source")), entry.get("atlas", defaults.get("atlas")), entry.get("alt", defaults.get("alt"))])
			if not cache.has(key):
				cache[key] = _tile(ts, entry, defaults)
			var tile: Dictionary = cache[key]
			if not tile.ok:
				return Protocol.err(Protocol.INVALID_PARAMS, tile.error, "Nothing was painted.")
			plan.append([entry.cell, tile.source, tile.atlas, tile.alt])
	elif action == "terrain":
		var terrain_set := int(p.get("terrain_set", 0))
		var terrain := int(p.get("terrain", -1))
		if terrain_set < 0 or terrain_set >= ts.get_terrain_sets_count():
			return Protocol.err(Protocol.INVALID_PARAMS, "The TileSet has %d terrain set(s); terrain_set %d does not exist." % [ts.get_terrain_sets_count(), terrain_set],
				"Terrains are set up in the TileSet editor (Terrains tab and each tile's terrain bits).")
		if terrain < -1 or terrain >= ts.get_terrains_count(terrain_set):
			return Protocol.err(Protocol.INVALID_PARAMS, "terrain must be -1 (erase) or 0 to %d." % (ts.get_terrains_count(terrain_set) - 1))
		var mode := String(p.get("mode", "connect"))
		if mode != "connect" and mode != "path":
			return Protocol.err(Protocol.INVALID_PARAMS, "mode must be connect or path.")
	var old := layer.tile_map_data
	var before := layer.get_used_cells().size()
	match action:
		"set":
			for step: Array in plan:
				layer.set_cell(step[0], step[1], step[2], step[3])
		"erase":
			for entry: Dictionary in positions:
				layer.erase_cell(entry.cell)
		"terrain":
			var cells: Array[Vector2i] = []
			for entry: Dictionary in positions:
				cells.append(entry.cell)
			if String(p.get("mode", "connect")) == "path":
				layer.set_cells_terrain_path(cells, int(p.get("terrain_set", 0)), int(p.get("terrain", -1)), p.get("ignore_empty_terrains", true))
			else:
				layer.set_cells_terrain_connect(cells, int(p.get("terrain_set", 0)), int(p.get("terrain", -1)), p.get("ignore_empty_terrains", true))
	var after_count := layer.get_used_cells().size()
	var new := layer.tile_map_data
	layer.tile_map_data = old
	var info := {"layer": ctx.rel_path(layer), "action": action, "cells": positions.size(), "used_cells_before": before, "used_cells_after": after_count}
	if new == old:
		info["unchanged"] = true
		return Protocol.ok(info)
	if p.get("dry_run", false):
		info["dry_run"] = true
		return Protocol.ok(info)
	ctx.commit("%s cells on %s" % [action, layer.name], root, func(ur: EditorUndoRedoManager) -> void:
		ur.add_do_property(layer, "tile_map_data", new)
		ur.add_undo_property(layer, "tile_map_data", old))
	return Protocol.ok(info)
