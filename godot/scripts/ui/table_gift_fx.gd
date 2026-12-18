extends Control
## 一层绘制所有礼物。只保存相对落点，不引用会被快照替换的席位节点。

signal impact(item: String)

const MAX_ACTIVE := 12
const FLIGHT := 0.48
const BURST := 0.52
const SHELL := Color("#fff4db")
const PETAL := Color("#ff6289")
const GOLD := Color("#ffbc36")
const TOMATO := Color("#ff4933")
const SILVER := Color("#ddecff")
const DIAMOND := Color("#6aeaff")
const TINT := {
	"egg": SHELL, "flower": PETAL, "tomato": TOMATO,
	"silver": SILVER, "gold": GOLD, "diamond": DIAMOND,
}

var _active: Array[Dictionary] = []
var _recent: Array[String] = []


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	set_process(false)


func launch(event: Dictionary, source: Control, target: Control) -> void:
	var id := str(event.get("id", ""))
	var item := str(event.get("itemId", ""))
	if id.is_empty() or id in _recent or not TINT.has(item):
		return
	if not source or not target or source == target or size.x <= 0 or size.y <= 0:
		return
	_recent.append(id)
	if _recent.size() > 32:
		_recent.pop_front()
	if _active.size() >= MAX_ACTIVE:
		_active.pop_front()
	var inverse := get_global_transform().affine_inverse()
	_active.append({
		"start": (inverse * source.get_global_rect().get_center()) / size,
		"end": (inverse * target.get_global_rect().get_center()) / size,
		"item": item,
		"age": 0.0,
	})
	set_process(true)
	queue_redraw()


func reset() -> void:
	_active.clear()
	_recent.clear()
	set_process(false)
	queue_redraw()


func _process(delta: float) -> void:
	for index in range(_active.size() - 1, -1, -1):
		var gift := _active[index]
		var flying: bool = gift.age < FLIGHT
		gift.age += delta
		if flying and gift.age >= FLIGHT:
			impact.emit(gift.item)
		if gift.age >= FLIGHT + BURST:
			_active.remove_at(index)
	set_process(not _active.is_empty())
	queue_redraw()


func _draw() -> void:
	for gift in _active:
		var from: Vector2 = gift.start * size
		var to: Vector2 = gift.end * size
		var item: String = gift.item
		var t: float = gift.age / FLIGHT
		if t < 1.0:
			var height := minf(from.distance_to(to) * 0.24, 110.0)
			height = minf(height, maxf(0.0, minf(from.y, to.y) - 24.0))
			var offset := Vector2.UP * 4.0 * height
			for i in range(4, 0, -1):
				var prev := maxf(t - i * 0.035, 0.0)
				var trail := from.lerp(to, prev) + offset * prev * (1.0 - prev)
				draw_circle(trail, 6 - i, Color(TINT[item], 0.7 - 0.13 * i))
			var pos := from.lerp(to, t) + offset * t * (1.0 - t)
			_flight(pos, item, t)
		else:
			_impact(to, item, (gift.age - FLIGHT) / BURST)
		draw_set_transform(Vector2.ZERO)


func _flight(pos: Vector2, item: String, t: float) -> void:
	var angle := sin(t * TAU) * 0.35
	match item:
		"egg":
			draw_set_transform(pos, TAU * t, Vector2(0.78, 1))
			draw_circle(Vector2(1, 2), 19, Color("#3a261c88"), true, -1, true)
			draw_circle(Vector2.ZERO, 18, Color("#dcaa73"), true, -1, true)
			draw_circle(Vector2(-1, -1), 16, SHELL, true, -1, true)
			draw_circle(Vector2(-5, -7), 5, Color.WHITE, true, -1, true)
		"flower":
			_flower(pos, angle, 1.0, 1.0)
		"tomato":
			_tomato(pos, TAU * t)
		"silver", "gold":
			_ingot(pos, angle, 1.0, item == "gold", 1.0)
		"diamond":
			_diamond(pos, angle, 1.0, 1.0)


func _flower(pos: Vector2, angle: float, scale_factor: float, opacity: float) -> void:
	draw_set_transform(pos, angle, Vector2.ONE * scale_factor)
	draw_line(Vector2.ZERO, Vector2(0, 24), Color(Color("#63cf80"), opacity), 4, true)
	draw_line(Vector2(0, 20), Vector2(11, 13), Color(Color("#a4ee83"), opacity), 6, true)
	for i in 6:
		var p := Vector2.from_angle(i * TAU / 6) * 10.0 + Vector2.UP * 6.0
		draw_circle(p, 8, Color(Color("#b72a57"), opacity), true, -1, true)
		draw_circle(p + Vector2.UP, 7, Color(PETAL, opacity), true, -1, true)
	draw_circle(Vector2.UP * 6, 7, Color(GOLD, opacity), true, -1, true)
	draw_circle(Vector2(-2, -8), 3, Color(SHELL, opacity))


func _impact(pos: Vector2, item: String, t: float) -> void:
	var progress := 1.0 - (1.0 - t) * (1.0 - t)
	var alpha := 1.0 - smoothstep(0.48, 1.0, t)
	var tint: Color = TINT[item]
	draw_arc(pos, 19 + 40 * progress, 0, TAU, 32, Color(tint, 1 - progress), 2, true)
	for i in 10:
		var dir := Vector2.from_angle(TAU * i / 10 + 0.2)
		var point := pos + dir * (13 + (30 + i % 3 * 9) * progress)
		point.y += 34 * t * t
		match item:
			"tomato":
				draw_circle(point, 6 - 4 * t, Color(TOMATO, alpha), true, -1, true)
				draw_circle(point - dir * 6, 2, Color(GOLD, alpha))
			"silver", "gold":
				if i % 2 == 0:
					draw_circle(point, 6, Color(tint.darkened(0.4), alpha))
					draw_circle(point + Vector2.UP, 5, Color(tint, alpha))
					draw_line(point - dir * 3, point + dir * 3, Color(Color.WHITE, alpha), 1.6, true)
				else:
					_glint(point, 7 * sin(PI * t), Color(tint, alpha))
			"diamond":
				if i % 2 == 0:
					_glint(point, 9 * sin(PI * t), Color(Color.WHITE, alpha))
				else:
					var side := dir.orthogonal() * 3.5
					draw_colored_polygon([point + dir * 7, point + side, point - dir * 6, point - side], Color(tint, alpha))
			_:
				draw_circle(point, 5 - 3 * t, Color(GOLD if i % 3 == 0 else tint, alpha))
	match item:
		"flower":
			_flower(pos + Vector2.UP * 15 * t, 0.18 * t, 1.0 + 0.6 * sin(PI * t), alpha)
		"egg", "tomato":
			_splash(pos, item == "tomato", progress, alpha)
		"silver", "gold":
			_ingot(pos + Vector2.UP * 14 * sin(PI * t), 0, 1.4 - 0.3 * progress, item == "gold", alpha)
		"diamond":
			_diamond(pos, 0, 1.0 + 0.55 * sin(PI * t), alpha)


func _splash(pos: Vector2, tomato: bool, progress: float, alpha: float) -> void:
	draw_set_transform(pos, 0, Vector2(1.25, 0.86) * (0.65 + 0.5 * progress))
	for i in 7:
		var p := Vector2.from_angle(TAU * i / 7) * (11 + i % 2 * 4)
		draw_circle(p, 13, Color(TOMATO if tomato else SHELL, alpha), true, -1, true)
	if tomato:
		draw_circle(Vector2.ZERO, 16, Color(Color("#c62418"), alpha), true, -1, true)
		for index in 8:
			var seed_pos := Vector2.from_angle(index * TAU / 8) * (8 + index % 3 * 3)
			draw_line(seed_pos, seed_pos * 1.35, Color(GOLD, alpha), 2.4, true)
	else:
		draw_circle(Vector2.ZERO, 12, Color(GOLD, alpha), true, -1, true)
		draw_circle(Vector2(-4, -4), 4, Color(Color.WHITE, alpha * 0.8))


func _tomato(pos: Vector2, angle: float) -> void:
	draw_set_transform(pos, angle, Vector2(1.1, 0.94))
	draw_circle(Vector2(0, 2), 18, Color("#901d24"), true, -1, true)
	draw_circle(Vector2.ZERO, 17, TOMATO, true, -1, true)
	draw_circle(Vector2(-4, -3), 12, Color("#ff6840"), true, -1, true)
	draw_arc(Vector2(-3, 0), 10, 3.45, 4.22, 9, Color("#ffeac8"), 3.5, true)
	var stem := Vector2(0, -14)
	for i in 5:
		var dir := Vector2.from_angle(i * TAU / 5)
		var side := dir.orthogonal() * 4
		draw_colored_polygon([stem + side, stem + dir * Vector2(13, 8), stem - side], Color("#65bb49"))
	draw_line(stem, Vector2(3, -23), Color("#b9de6d"), 3, true)


func _glint(p: Vector2, radius: float, tint: Color) -> void:
	draw_line(p + Vector2.UP * radius, p + Vector2.DOWN * radius, tint, 2.1, true)
	draw_line(p + Vector2.LEFT * radius * 0.7, p + Vector2.RIGHT * radius * 0.7, tint, 2.1, true)
	draw_circle(p, radius * 0.32, tint)


func _ingot(pos: Vector2, angle: float, zoom: float, gold: bool, alpha: float) -> void:
	draw_set_transform(pos, angle, Vector2.ONE * zoom)
	var metal := Color(GOLD if gold else SILVER, alpha)
	var shade := Color(Color("#bc6209") if gold else Color("#607696"), alpha)
	var light := Color(Color("#fff6a9") if gold else Color("#ffffff"), alpha)
	var rim := PackedVector2Array([Vector2(-23,-9), Vector2(23,-9), Vector2(14,12),
		Vector2(8,15), Vector2(-8,15), Vector2(-14,12)])
	draw_colored_polygon(rim, shade)
	draw_colored_polygon([Vector2(-22,-9), Vector2(22,-9), Vector2(10,11), Vector2(-10,11)], metal)
	draw_set_transform(pos, angle, Vector2(zoom, zoom * 0.45))
	draw_circle(Vector2(0,-14), 23, light, true, -1, true)
	draw_circle(Vector2(0,-14), 19, shade, true, -1, true)
	draw_set_transform(pos, angle, Vector2.ONE * zoom)
	draw_circle(Vector2(0,-7), 12, metal, true, -1, true)
	draw_arc(Vector2(0,-7), 10, 3.6, 4.85, 10, light, 3, true)
	_glint(Vector2(14,-12), 7, light)


func _diamond(pos: Vector2, angle: float, zoom: float, alpha: float) -> void:
	draw_set_transform(pos, angle, Vector2.ONE * zoom)
	var left := Vector2(-22,-5)
	var right := Vector2(22,-5)
	var top_l := Vector2(-12,-16)
	var top_r := Vector2(12,-16)
	var bottom := Vector2(0,21)
	var mid_l := Vector2(-9,-5)
	var mid_r := Vector2(9,-5)
	var ice := Color(DIAMOND, alpha)
	var light := Color(Color("#defdff"), alpha)
	draw_colored_polygon([left, top_l, top_r, right], ice)
	draw_colored_polygon([top_l, mid_l, mid_r, top_r], light)
	draw_colored_polygon([left, mid_l, bottom], Color(Color("#318bcf"), alpha))
	draw_colored_polygon([mid_l, mid_r, bottom], ice)
	draw_colored_polygon([mid_r, right, bottom], Color(Color("#4472cb"), alpha))
	draw_polyline([left, top_l, top_r, right, bottom, left, right], light, 1.6, true)
	draw_polyline([mid_l, bottom, mid_r], light, 1.2, true)
	_glint(Vector2(-11,-12), 8, Color(Color.WHITE, alpha))
