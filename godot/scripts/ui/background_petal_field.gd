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
@export_range(6, 18, 1) var outline_segments := 10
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
		var local_points := _petal_polygon(
			float(petal.get("length", 20.0)),
			float(petal.get("width", 3.0)),
			float(petal.get("curvature", 0.0)),
			float(petal.get("shapePower", 1.8)))
		var world_points := PackedVector2Array()
		var origin: Vector2 = pose.get("position", Vector2.ZERO)
		var rotation := float(pose.get("rotation", 0.0))
		var cosine := cos(rotation)
		var sine := sin(rotation)
		for local in local_points:
			world_points.append(Vector2(
				local.x * cosine - local.y * sine + origin.x,
				local.x * sine + local.y * cosine + origin.y))
		draw_colored_polygon(world_points, draw_color)
		_draw_petal_highlight(world_points, draw_color, local_points.size())


func _petal_polygon(length: float, width: float, curvature: float, shape_power: float) -> PackedVector2Array:
	var segments := maxi(outline_segments, 6)
	var half_length := length * 0.5
	var bend := curvature * width * 2.5
	var top_edge := PackedVector2Array()
	var bottom_edge := PackedVector2Array()
	for step in range(segments + 1):
		var t := float(step) / float(segments)
		var taper := pow(maxf(sin(PI * t), 0.0), maxf(shape_power, 0.1))
		var half_width := width * 0.5 * taper
		var x := lerpf(-half_length, half_length, t)
		var center_y := sin(PI * t) * bend
		top_edge.append(Vector2(x, center_y - half_width))
		bottom_edge.append(Vector2(x, center_y + half_width))
	var polygon := PackedVector2Array()
	for point in top_edge:
		polygon.append(point)
	for index in range(bottom_edge.size() - 1, -1, -1):
		polygon.append(bottom_edge[index])
	return polygon


func _draw_petal_highlight(world_points: PackedVector2Array, color: Color, point_count: int) -> void:
	if world_points.is_empty() or point_count < 4:
		return
	var half := point_count / 2
	var vein := PackedVector2Array()
	for offset in 5:
		var t := float(offset) / 4.0
		var index := clampi(roundi(lerpf(1.0, half - 2.0, t)), 0, half - 1)
		# 上边缘与下边缘对应点取中线，提亮一条很淡的纤维感高光。
		var lower_index := point_count - 1 - index
		vein.append((world_points[index] + world_points[lower_index]) * 0.5)
	if vein.size() >= 2:
		var highlight := color
		highlight.a = minf(color.a * 0.34, 0.28)
		draw_polyline(vein, highlight, 0.8, true)
