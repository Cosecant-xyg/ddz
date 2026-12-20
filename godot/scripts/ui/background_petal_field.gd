extends Control
## 背景花絮绘制层：负责偶尔生成、推进寿命、淡出清理与轻量自绘。
## 外观规则在 background_petal_model.gd；这里保留数量、频率、透明度和绘制细节的调节项。

const PetalModel = preload("res://scripts/ui/background_petal_model.gd")

## 同时存在的最多花絮数。想让画面更安静可调到 3～5。
@export_range(0, 24, 1) var max_petals := 8
## 两次随机生成之间的秒数范围（越短越频繁）。
@export_range(0.1, 15.0, 0.1) var spawn_interval_min := 1.2
@export_range(0.1, 20.0, 0.1) var spawn_interval_max := 3.4
## 场景刚出现时先放几条，避免背景空空等待。
@export_range(0, 12, 1) var initial_spawn_count := 2
## 整个花絮层的额外透明度倍率。
@export_range(0.0, 1.5, 0.05) var opacity_scale := 0.88
## 绘制轮廓的细分段数；越高越圆滑，但只建议在 8～16 之间微调。
@export_range(6, 24, 1) var outline_segments := 10
## 固定为 0 时每次启动随机取种；调试观感时可填写固定整数。
@export var random_seed := 0

var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _petals: Array[Dictionary] = []
var _spawn_timer := 0.0
var _next_index := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if random_seed != 0:
		rng.seed = random_seed
	reset_field()
	if initial_spawn_count > 0:
		call_deferred("_spawn_initial_petals")


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		set_process(is_visible_in_tree())


func reset_field() -> void:
	_petals.clear()
	_next_index = 0
	_spawn_timer = _next_spawn_delay()
	queue_redraw()


func spawn_petal() -> Dictionary:
	if max_petals <= 0 or _petals.size() >= max_petals:
		return {}
	var petal := PetalModel.make_petal(rng, size, _next_index)
	_next_index += 1
	petal["elapsed"] = 0.0
	_petals.append(petal)
	queue_redraw()
	return petal


func get_petal_count() -> int:
	return _petals.size()


func _spawn_initial_petals() -> void:
	if not is_inside_tree() or size.x < 8.0 or size.y < 8.0:
		return
	for _index in initial_spawn_count:
		if _petals.size() >= max_petals:
			break
		spawn_petal()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var changed := false
	for index in range(_petals.size() - 1, -1, -1):
		var petal: Dictionary = _petals[index]
		var elapsed := float(petal.get("elapsed", 0.0)) + maxf(delta, 0.0)
		var duration := maxf(float(petal.get("duration", 1.0)), 0.001)
		if elapsed >= duration:
			_petals.remove_at(index)
		else:
			petal["elapsed"] = elapsed
		changed = true
	# 大跨度 delta（切回窗口、调试暂停）只用于推进和清理，不在这一帧补生成。
	if delta > 0.5:
		if changed:
			queue_redraw()
		return
	_spawn_timer -= maxf(delta, 0.0)
	while _spawn_timer <= 0.0 and _petals.size() < max_petals:
		spawn_petal()
		_spawn_timer += _next_spawn_delay()
	if changed or not _petals.is_empty():
		queue_redraw()


func _next_spawn_delay() -> float:
	var low := minf(spawn_interval_min, spawn_interval_max)
	var high := maxf(spawn_interval_min, spawn_interval_max)
	return rng.randf_range(maxf(low, 0.05), maxf(high, 0.1))


func _draw() -> void:
	if _petals.is_empty() or size.x <= 0.0 or size.y <= 0.0:
		return
	for petal in _petals:
		var elapsed := float(petal.get("elapsed", 0.0))
		var pose := PetalModel.pose_at(petal, size, elapsed)
		var draw_color: Color = pose.get("color", Color.WHITE)
		draw_color.a = clampf(float(pose.get("alpha", 0.0)) * opacity_scale, 0.0, 1.0)
		if draw_color.a <= 0.004:
			continue
		var geometry := PetalModel.shape_geometry(petal, outline_segments)
		var origin: Vector2 = pose.get("position", Vector2.ZERO)
		var rotation := float(pose.get("rotation", 0.0))
		var stroke_width := maxf(float(geometry.get("strokeWidth", 1.0)), 0.55)
		for polygon in geometry.get("polygons", []):
			var world_points := _transform_points(polygon, origin, rotation)
			_fill_polygon(world_points, draw_color)
		for line in geometry.get("lines", []):
			var world_line := _transform_points(line, origin, rotation)
			if world_line.size() >= 2:
				draw_polyline(world_line, draw_color, stroke_width, true)
		var highlight_color := draw_color
		highlight_color.a = minf(draw_color.a * 0.34, 0.28)
		for highlight in geometry.get("highlights", []):
			var world_highlight := _transform_points(highlight, origin, rotation)
			if world_highlight.size() >= 2:
				draw_polyline(world_highlight, highlight_color, 0.8, true)


func _transform_points(points: PackedVector2Array, origin: Vector2, rotation: float) -> PackedVector2Array:
	var transformed := PackedVector2Array()
	var cosine := cos(rotation)
	var sine := sin(rotation)
	for point in points:
		transformed.append(Vector2(
			point.x * cosine - point.y * sine + origin.x,
			point.x * sine + point.y * cosine + origin.y
		))
	return transformed


func _fill_polygon(points: PackedVector2Array, color: Color) -> void:
	var clean := _dedupe_polygon(points)
	if clean.size() < 3:
		return
	# 复杂花瓣和梅花轮廓先做规范化三角化；若仍失败则退回轮廓绘制，避免引擎报错。
	if Geometry2D.is_polygon_clockwise(clean):
		var reversed := PackedVector2Array()
		for index in range(clean.size() - 1, -1, -1):
			reversed.append(clean[index])
		clean = reversed
	var indices := Geometry2D.triangulate_polygon(clean)
	if not indices.is_empty():
		var triangle_colors := PackedColorArray([color, color, color])
		for index in range(0, indices.size(), 3):
			var a: Vector2 = clean[indices[index]]
			var b: Vector2 = clean[indices[index + 1]]
			var c: Vector2 = clean[indices[index + 2]]
			if absf((b - a).cross(c - a)) <= 0.0001:
				continue
			# 直接绘制已三角化的面，避免 draw_colored_polygon 再次三角化时报错。
			draw_primitive(
				PackedVector2Array([a, b, c]),
				triangle_colors,
				PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
			)
		return
	draw_polyline(clean, color, 1.1, true)


func _dedupe_polygon(points: PackedVector2Array) -> PackedVector2Array:
	var clean := PackedVector2Array()
	for point in points:
		if clean.is_empty() or clean[clean.size() - 1].distance_squared_to(point) > 0.000001:
			clean.append(point)
	if clean.size() > 1 and clean[0].distance_squared_to(clean[clean.size() - 1]) <= 0.000001:
		clean.remove_at(clean.size() - 1)
	return clean