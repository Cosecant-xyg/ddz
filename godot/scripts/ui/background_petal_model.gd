extends RefCounted
## 背景氛围纯模型：随机生成花絮、雪花、黑桃、红桃、梅花、方片及姿态参数。
## 想调整大小、颜色、形状变化、飘落速度和淡出窗口，优先改这里。

## 淡粉、柔粉、粉白、暖白；所有形状都只从这一组颜色里随机抽取。
const COLOR_PALETTE := [
	Color(1.0, 0.78, 0.86, 1.0),
	Color(1.0, 0.86, 0.91, 1.0),
	Color(1.0, 0.92, 0.95, 1.0),
	Color(0.99, 0.97, 0.94, 1.0),
]

const SHAPE_KINDS := ["fluff", "snowflake", "spade", "heart", "club", "diamond"]


static func make_petal(rng: RandomNumberGenerator, field_size: Vector2, index: int) -> Dictionary:
	var safe_size := Vector2(maxf(field_size.x, 160.0), maxf(field_size.y, 120.0))
	var size_scale := clampf(minf(safe_size.x / 1280.0, safe_size.y / 800.0), 0.7, 1.55)
	var shape_kind: String = SHAPE_KINDS[rng.randi_range(0, SHAPE_KINDS.size() - 1)]
	var length := 0.0
	var width := 0.0
	if shape_kind == "fluff":
		length = maxf(12.0, rng.randf_range(15.0, 38.0) * size_scale)
		width = length / rng.randf_range(5.2, 9.4)
	else:
		length = maxf(15.0, rng.randf_range(18.0, 34.0) * size_scale)
		width = length / rng.randf_range(2.0, 4.2)
	var duration := clampf(safe_size.y / 62.0, 8.0, 17.0) * rng.randf_range(0.86, 1.18)
	var fade_start := rng.randf_range(0.54, 0.63)
	var fade_end := rng.randf_range(0.78, 0.84)
	var start_x := rng.randf_range(-0.02, 1.02) * safe_size.x
	var start_y := rng.randf_range(-0.09, 0.02) * safe_size.y
	return {
		"index": index,
		"shapeKind": shape_kind,
		"shapeParams": _make_shape_params(rng, shape_kind),
		"length": length,
		"width": width,
		"curvature": rng.randf_range(-0.62, 0.62),
		"shapePower": rng.randf_range(1.15, 2.75),
		"color": COLOR_PALETTE[rng.randi_range(0, COLOR_PALETTE.size() - 1)],
		"alpha": rng.randf_range(0.56, 0.82),
		"duration": duration,
		"startX": start_x,
		"startY": start_y,
		"dropDistance": rng.randf_range(0.36, 0.58) * safe_size.y,
		"driftX": rng.randf_range(-0.10, 0.10) * safe_size.x,
		"swayAmplitude": rng.randf_range(10.0, 30.0) * size_scale,
		"swayFrequency": rng.randf_range(0.34, 0.58),
		"phase": rng.randf_range(0.0, TAU),
		"rotation": rng.randf_range(-0.78, 0.78),
		"rotationSpeed": rng.randf_range(-0.24, 0.24),
		"rotationWobble": rng.randf_range(0.08, 0.22),
		"fadeStart": fade_start,
		"fadeEnd": maxf(fade_end, fade_start + 0.15),
	}


static func _make_shape_params(rng: RandomNumberGenerator, shape_kind: String) -> Dictionary:
	match shape_kind:
		"fluff":
			return {
				"curvature": rng.randf_range(-1.0, 1.0),
				"taper": rng.randf_range(0.8, 2.7),
				"twist": rng.randf_range(-0.32, 0.32),
				"tipBias": rng.randf_range(-0.16, 0.16),
				"split": rng.randf_range(0.0, 0.24),
			}
		"snowflake":
			return {
				"branches": rng.randi_range(3, 6),
				"branchLength": rng.randf_range(0.25, 0.48),
				"branchAngle": rng.randf_range(0.48, 0.92),
				"lineWidth": rng.randf_range(0.65, 1.35),
				"asymmetry": rng.randf_range(-0.12, 0.12),
				"coreRadius": rng.randf_range(0.05, 0.12),
				"tipFork": rng.randf_range(0.0, 0.26),
			}
		"spade":
			return {
				"shoulderWidth": rng.randf_range(0.38, 0.58),
				"waistWidth": rng.randf_range(0.12, 0.28),
				"tipLength": rng.randf_range(0.34, 0.54),
				"stemLength": rng.randf_range(0.18, 0.32),
				"stemWidth": rng.randf_range(0.08, 0.17),
				"bias": rng.randf_range(-0.12, 0.12),
			}
		"heart":
			return {
				"lobeWidth": rng.randf_range(0.40, 0.58),
				"lobeHeight": rng.randf_range(0.18, 0.34),
				"cleft": rng.randf_range(0.08, 0.22),
				"tipLength": rng.randf_range(0.28, 0.46),
				"asymmetry": rng.randf_range(-0.18, 0.18),
				"lean": rng.randf_range(-0.14, 0.14),
			}
		"club":
			return {
				"lobeRadius": rng.randf_range(0.20, 0.31),
				"lobeSpread": rng.randf_range(0.18, 0.30),
				"topOffset": rng.randf_range(0.20, 0.34),
				"stemLength": rng.randf_range(0.20, 0.34),
				"stemWidth": rng.randf_range(0.08, 0.17),
				"asymmetry": rng.randf_range(-0.12, 0.12),
			}
		_:
			return {
				"waistWidth": rng.randf_range(0.38, 0.62),
				"topLength": rng.randf_range(0.30, 0.46),
				"bottomLength": rng.randf_range(0.28, 0.46),
				"skew": rng.randf_range(-0.16, 0.16),
				"ridgeInset": rng.randf_range(0.18, 0.34),
				"ridgeAlpha": rng.randf_range(0.16, 0.34),
			}


static func shape_geometry(petal: Dictionary, outline_segments: int = 24) -> Dictionary:
	var length := maxf(float(petal.get("length", 20.0)), 2.0)
	var width := maxf(float(petal.get("width", 4.0)), 1.0)
	var kind := str(petal.get("shapeKind", "fluff"))
	var params: Dictionary = petal.get("shapeParams", {})
	var geometry := {
		"polygons": [],
		"lines": [],
		"highlights": [],
		"strokeWidth": 1.0,
	}
	if kind == "snowflake":
		geometry["lines"] = _snowflake_lines(params, length, width)
		geometry["strokeWidth"] = maxf(0.6, float(params.get("lineWidth", 1.0)))
		return geometry

	var outline := PackedVector2Array()
	match kind:
		"spade":
			outline = _spade_outline(params, length, width)
		"heart":
			outline = _heart_outline(params, length, width)
		"club":
			for polygon in _club_polygons(params, length, width):
				geometry["polygons"].append(polygon)
			return geometry
		"diamond":
			outline = _diamond_outline(params, length, width)
		_:
			outline = _fluff_outline(petal, params, length, width, outline_segments)
	if not outline.is_empty():
		geometry["polygons"].append(outline)
		var highlight := _fluff_highlight(petal, outline, kind)
		if not highlight.is_empty():
			geometry["highlights"].append(highlight)
	return geometry


static func _fluff_outline(
	petal: Dictionary,
	params: Dictionary,
	length: float,
	width: float,
	outline_segments: int = 12,
) -> PackedVector2Array:
	var segments := clampi(outline_segments, 8, 32)
	var half_length := length * 0.5
	var curvature := float(params.get("curvature", petal.get("curvature", 0.0)))
	var taper := maxf(float(params.get("taper", petal.get("shapePower", 1.8))), 0.3)
	var twist := float(params.get("twist", 0.0))
	var tip_bias := float(params.get("tipBias", 0.0))
	var split := clampf(float(params.get("split", 0.0)), 0.0, 0.4)
	var bend := curvature * width * 2.2
	var top_edge := PackedVector2Array()
	var bottom_edge := PackedVector2Array()
	for step in range(segments + 1):
		var t := float(step) / float(segments)
		var taper_factor := pow(maxf(sin(PI * t), 0.0), taper)
		var half_width := maxf(
			width * 0.5 * taper_factor * (1.0 + tip_bias * (t - 0.5)),
			width * 0.025
		)
		if split > 0.0 and step > 0 and step < segments:
			half_width *= 1.0 - split * exp(-pow((t - 0.5) / 0.12, 2.0))
		var x := lerpf(-half_length, half_length, t)
		var center_y := sin(PI * t) * bend + sin(TAU * t) * twist * width
		top_edge.append(Vector2(x, center_y - half_width))
		bottom_edge.append(Vector2(x, center_y + half_width))
	var polygon := PackedVector2Array()
	for point in top_edge:
		polygon.append(point)
	for index in range(bottom_edge.size() - 1, -1, -1):
		polygon.append(bottom_edge[index])
	return polygon


static func _fluff_highlight(petal: Dictionary, outline: PackedVector2Array, kind: String) -> PackedVector2Array:
	if kind != "fluff" or outline.size() < 8:
		return PackedVector2Array()
	var half := outline.size() / 2
	var vein := PackedVector2Array()
	for offset in 5:
		var t := float(offset) / 4.0
		var index := clampi(roundi(lerpf(1.0, half - 2.0, t)), 0, half - 1)
		var lower_index := outline.size() - 1 - index
		vein.append((outline[index] + outline[lower_index]) * 0.5)
	return vein


static func _snowflake_lines(params: Dictionary, length: float, width: float) -> Array:
	var branches := clampi(int(params.get("branches", 5)), 3, 6)
	var branch_length := clampf(float(params.get("branchLength", 0.34)), 0.15, 0.55)
	var branch_angle := clampf(float(params.get("branchAngle", 0.7)), 0.35, 1.1)
	var asymmetry := clampf(float(params.get("asymmetry", 0.0)), -0.2, 0.2)
	var core_radius := clampf(float(params.get("coreRadius", 0.08)), 0.03, 0.16)
	var tip_fork := clampf(float(params.get("tipFork", 0.1)), 0.0, 0.35)
	var half_len := length * 0.5
	var lines: Array = []
	for index in branches:
		var angle := PI * float(index) / float(branches) + asymmetry * 0.35
		var axis := Vector2(cos(angle), sin(angle))
		var side := Vector2(-axis.y, axis.x)
		var outer := axis * half_len
		lines.append(PackedVector2Array([-outer, outer]))
		for sign_value in [-1.0, 1.0]:
			var sign_float := float(sign_value)
			var base: Vector2 = axis * (half_len * 0.58)
			var tip: Vector2 = base + side * (half_len * branch_length * sign_float)
			lines.append(PackedVector2Array([base, tip]))
			if tip_fork > 0.0:
				var fork_base: Vector2 = base + side * (half_len * branch_length * 0.52 * sign_float)
				var fork_tip: Vector2 = fork_base + axis * (half_len * tip_fork * 0.55)
				lines.append(PackedVector2Array([fork_base, fork_tip]))
	if core_radius > 0.0:
		var core := PackedVector2Array()
		for step in 8:
			var angle := TAU * float(step) / 8.0
			core.append(Vector2(cos(angle), sin(angle)) * core_radius * width)
		if not core.is_empty():
			core.append(core[0])
		lines.append(core)
	return lines


static func _spade_outline(params: Dictionary, length: float, width: float) -> PackedVector2Array:
	var half_l := length * 0.5
	var shoulder := clampf(float(params.get("shoulderWidth", 0.48)), 0.3, 0.64) * width
	var waist := clampf(float(params.get("waistWidth", 0.2)), 0.1, 0.32) * width
	var tip_len := clampf(float(params.get("tipLength", 0.42)), 0.25, 0.58)
	var stem_len := clampf(float(params.get("stemLength", 0.24)), 0.12, 0.4)
	var stem_w := clampf(float(params.get("stemWidth", 0.12)), 0.05, 0.2) * width
	var bias := clampf(float(params.get("bias", 0.0)), -0.18, 0.18)
	var pts := PackedVector2Array()
	# 从顶部尖端向右肩、右腰、右侧柄底，再镜像回左侧。
	pts.append(Vector2(bias * half_l * 0.3, -half_l))
	pts.append(Vector2(shoulder, -half_l * (0.22 + tip_len * 0.25)))
	pts.append(Vector2(shoulder * 0.82, half_l * 0.02))
	pts.append(Vector2(waist, half_l * 0.22))
	pts.append(Vector2(stem_w, half_l * (1.0 - stem_len) + stem_w))
	pts.append(Vector2(stem_w * 0.8, half_l))
	pts.append(Vector2(-stem_w * 0.8, half_l))
	pts.append(Vector2(-stem_w, half_l * (1.0 - stem_len) + stem_w))
	pts.append(Vector2(-waist, half_l * 0.22))
	pts.append(Vector2(-shoulder * 0.82, half_l * 0.02))
	pts.append(Vector2(-shoulder, -half_l * (0.22 + tip_len * 0.25)))
	return pts


static func _heart_outline(params: Dictionary, length: float, width: float) -> PackedVector2Array:
	var half_l := length * 0.5
	var half_w := clampf(float(params.get("lobeWidth", 0.5)), 0.34, 0.62) * width
	var lobe_h := clampf(float(params.get("lobeHeight", 0.25)), 0.14, 0.36)
	var cleft := clampf(float(params.get("cleft", 0.15)), 0.06, 0.25)
	var asymmetry := clampf(float(params.get("asymmetry", 0.0)), -0.22, 0.22)
	var lean := clampf(float(params.get("lean", 0.0)), -0.18, 0.18)
	var raw := PackedVector2Array()
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	# 经典心形参数曲线：从顶部凹口出发，沿右瓣到尖端，再回到左瓣，不会自相交。
	for step in 48:
		var angle := TAU * float(step) / 48.0
		var sine := sin(angle)
		var x := 16.0 * sine * sine * sine
		var y := -(13.0 * cos(angle) - 5.0 * cos(2.0 * angle) \
			- 2.0 * cos(3.0 * angle) - cos(4.0 * angle))
		if y < 0.0:
			y *= 0.86 + lobe_h * 0.62
			var center_weight := pow(maxf(1.0 - absf(x) / 13.0, 0.0), 2.0)
			y += cleft * 4.0 * center_weight
		raw.append(Vector2(x, y))
		min_x = minf(min_x, x)
		max_x = maxf(max_x, x)
		min_y = minf(min_y, y)
		max_y = maxf(max_y, y)
	var half_range := maxf((max_y - min_y) * 0.5, 0.001)
	var y_center := (min_y + max_y) * 0.5
	var half_x_range := maxf(maxf(absf(min_x), absf(max_x)), 0.001)
	var pts := PackedVector2Array()
	for point in raw:
		var nx := point.x / half_x_range
		var ny := (point.y - y_center) / half_range
		if nx >= 0.0:
			nx *= 1.0 + asymmetry
		else:
			nx *= 1.0 - asymmetry
		nx += lean * ny
		pts.append(Vector2(nx * half_w, ny * half_l))
	return pts

static func _club_polygons(params: Dictionary, length: float, width: float) -> Array:
	var half_l := length * 0.5
	var radius := clampf(float(params.get("lobeRadius", 0.25)), 0.18, 0.34) * width
	var spread := clampf(float(params.get("lobeSpread", 0.24)), 0.12, 0.34) * width
	var stem_len := clampf(float(params.get("stemLength", 0.28)), 0.16, 0.4)
	var stem_w := clampf(float(params.get("stemWidth", 0.12)), 0.05, 0.2) * width
	var asymmetry := clampf(float(params.get("asymmetry", 0.0)), -0.16, 0.16)
	var top_center := Vector2(asymmetry * radius * 0.35, -half_l * 0.42)
	var left_center := Vector2(-spread + asymmetry * radius * 0.16, -half_l * 0.04)
	var right_center := Vector2(spread + asymmetry * radius * 0.16, -half_l * 0.04)
	# 用连接片和三片圆叶求并集，得到单一、无重叠的梅花轮廓。
	var merged := PackedVector2Array([
		Vector2(-radius * 0.72, -half_l * 0.40),
		Vector2(radius * 0.72, -half_l * 0.40),
		Vector2(radius * 1.02, half_l * 0.08),
		Vector2(-radius * 1.02, half_l * 0.08),
	])
	for part in [
		_circle_polygon(top_center, radius, 14),
		_circle_polygon(left_center, radius, 14),
		_circle_polygon(right_center, radius, 14),
		PackedVector2Array([
			Vector2(stem_w * 0.72, half_l * 0.02),
			Vector2(stem_w * 1.05, half_l * (1.0 - stem_len) + stem_w),
			Vector2(stem_w * 0.72, half_l),
			Vector2(-stem_w * 0.72, half_l),
			Vector2(-stem_w * 1.05, half_l * (1.0 - stem_len) + stem_w),
			Vector2(-stem_w * 0.72, half_l * 0.02),
		]),
	]:
		merged = _merge_polygon_union(merged, part)
	if merged.is_empty():
		return [_diamond_outline(params, length, width)]
	return [merged]


static func _circle_polygon(center: Vector2, radius: float, segments: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	for step in segments:
		var angle := TAU * float(step) / float(segments)
		points.append(center + Vector2(cos(angle), sin(angle)) * radius)
	return points


static func _merge_polygon_union(base: PackedVector2Array, addition: PackedVector2Array) -> PackedVector2Array:
	var merged := Geometry2D.merge_polygons(base, addition)
	if merged.is_empty():
		return base
	var largest: PackedVector2Array = merged[0]
	for polygon in merged:
		if polygon.size() > largest.size():
			largest = polygon
	return largest

static func _diamond_outline(params: Dictionary, length: float, width: float) -> PackedVector2Array:
	var half_l := length * 0.5
	var waist := clampf(float(params.get("waistWidth", 0.5)), 0.3, 0.68) * width
	var top_len := clampf(float(params.get("topLength", 0.38)), 0.22, 0.54) * half_l
	var bottom_len := clampf(float(params.get("bottomLength", 0.38)), 0.22, 0.54) * half_l
	var skew := clampf(float(params.get("skew", 0.0)), -0.2, 0.2) * half_l
	return PackedVector2Array([
		Vector2(skew * 0.35, -half_l),
		Vector2(waist * 0.72, -half_l + top_len),
		Vector2(waist, 0.0),
		Vector2(waist * 0.72, half_l - bottom_len),
		Vector2(-skew * 0.35, half_l),
		Vector2(-waist * 0.72, half_l - bottom_len),
		Vector2(-waist, 0.0),
		Vector2(-waist * 0.72, -half_l + top_len),
	])


static func pose_at(petal: Dictionary, field_size: Vector2, elapsed: float) -> Dictionary:
	var duration := maxf(float(petal.get("duration", 1.0)), 0.001)
	var progress := clampf(elapsed / duration, 0.0, 1.0)
	var phase := float(petal.get("phase", 0.0))
	var sway_frequency := float(petal.get("swayFrequency", 0.45))
	var sway_amplitude := float(petal.get("swayAmplitude", 0.0))
	# 下落采用轻微加速的缓动，横向叠加缓慢摆幅和少量风漂移。
	var fall_progress := progress * (0.94 + 0.06 * progress)
	var settle := 0.58 + 0.42 * sin(PI * progress)
	var sway := sin(TAU * sway_frequency * elapsed + phase) * sway_amplitude * settle
	var x := float(petal.get("startX", field_size.x * 0.5)) \
		+ float(petal.get("driftX", 0.0)) * progress + sway
	var y := float(petal.get("startY", -20.0)) \
		+ float(petal.get("dropDistance", field_size.y * 0.42)) * fall_progress
	var start_alpha := float(petal.get("alpha", 0.72))
	var fade_start := float(petal.get("fadeStart", 0.58))
	var fade_end := maxf(float(petal.get("fadeEnd", 0.82)), fade_start + 0.01)
	var alpha := start_alpha
	if progress > fade_start:
		var fade_progress := clampf((progress - fade_start) / (fade_end - fade_start), 0.0, 1.0)
		alpha = start_alpha * pow(1.0 - fade_progress, 1.35)
	var rotation := float(petal.get("rotation", 0.0)) \
		+ float(petal.get("rotationSpeed", 0.0)) * elapsed \
		+ sin(TAU * sway_frequency * elapsed + phase + PI * 0.5) \
			* float(petal.get("rotationWobble", 0.12))
	return {
		"position": Vector2(x, y),
		"rotation": rotation,
		"alpha": clampf(alpha, 0.0, 1.0),
		"color": petal.get("color", Color.WHITE),
	}
